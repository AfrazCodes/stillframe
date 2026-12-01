import AppKit
@preconcurrency import AVFoundation
import ScreenCaptureKit
import SwiftUI

@MainActor
final class Recorder: NSObject, ObservableObject {
    enum Phase { case idle, preparing, recording, finishing }
    @Published var phase: Phase = .idle
    @Published var displays: [DisplayChoice] = []
    @Published var displayID: CGDirectDisplayID = CGMainDisplayID()
    @Published var microphones: [AVCaptureDevice] = []
    @Published var microphoneID = ""
    @Published var systemAudio = false
    @Published var keepFullScreen = true
    @Published var quality: RecordingQuality = .full
    @Published var fps = 30
    @Published var showCursor = true
    @Published var hevc = true
    @Published var folder: URL?
    @Published var lastRecording: URL?
    @Published var errorMessage: String?
    @Published var startedAt: Date?
    @Published var status = "Ready when you are"
    private var stream: SCStream?
    private var recordingOutput: SCRecordingOutput?
    private var movieWriter: StreamMovieWriter?
    private var recordingID = UUID()
    private var pointerTask: Task<Void, Never>?
    private var outputURL: URL?
    private var scopedFolder: URL?
    var busy: Bool { phase != .idle }

    override init() {
        super.init()
        refreshDevices()
        if let data = UserDefaults.standard.data(forKey: "saveFolder") {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale), url.startAccessingSecurityScopedResource() {
                scopedFolder = url
                folder = url
                if stale { saveBookmark(url) }
            }
        }
    }

    func refreshDevices() {
        guard !busy else { return }
        displays = NSScreen.screens.compactMap { screen in
            guard let value = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let id = value.uint32Value
            let mode = CGDisplayCopyDisplayMode(id)
            return DisplayChoice(id: id, name: screen.localizedName, width: mode?.pixelWidth ?? CGDisplayPixelsWide(id), height: mode?.pixelHeight ?? CGDisplayPixelsHigh(id))
        }
        if !displays.contains(where: { $0.id == displayID }), let first = displays.first { displayID = first.id }
        microphones = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
        if !microphoneID.isEmpty && !microphones.contains(where: { $0.uniqueID == microphoneID }) { microphoneID = "" }
    }

    func chooseFolder() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose where recordings are saved"
        panel.prompt = "Save recordings here"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder ?? FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        if panel.runModal() == .OK, let url = panel.url {
            scopedFolder?.stopAccessingSecurityScopedResource()
            scopedFolder = url.startAccessingSecurityScopedResource() ? url : nil
            folder = url
            saveBookmark(url)
        }
    }

    private func saveBookmark(_ url: URL) {
        do { UserDefaults.standard.set(try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil), forKey: "saveFolder") }
        catch { errorMessage = "The folder works for this session, but could not be remembered: \(error.localizedDescription)" }
    }

    func start() async {
        guard !busy else { return }
        if folder == nil { chooseFolder() }
        guard let folder else { return }
        phase = .preparing
        status = "Preparing recording…"
        errorMessage = nil
        lastRecording = nil
        do {
            if !microphoneID.isEmpty {
                let allowed = await AVCaptureDevice.requestAccess(for: .audio)
                guard allowed else { throw RecorderError(message: "Microphone access is off. Enable Stillframe in System Settings → Privacy & Security → Microphone, or select No microphone.") }
            }
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let ext = "mp4"
            let url = folder.appendingPathComponent("Stillframe \(formatter.string(from: Date())) \(UUID().uuidString.prefix(6)).\(ext)")
            outputURL = url
            try await startModern(url)
        } catch {
            fail(error)
        }
    }

    private func startModern(_ url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }), let choice = displays.first(where: { $0.id == displayID }) else {
            throw RecorderError(message: "That display is no longer connected. Refresh the displays and try again.")
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        let (width, height) = quality.dimensions(width: choice.width, height: choice.height)
        config.width = width
        config.height = height
        config.captureResolution = .best
        config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(fps))
        // On the tested macOS version, SCK cursor inclusion also includes the
        // Accessibility Zoom transform. Keep this OFF for a stable full desktop;
        // the writer overlays the pointer in unzoomed coordinates instead.
        config.showsCursor = keepFullScreen ? false : showCursor
        if keepFullScreen && showCursor {
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.colorSpaceName = CGColorSpace.sRGB
        }
        config.capturesAudio = systemAudio
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = !microphoneID.isEmpty
        if !microphoneID.isEmpty { config.microphoneCaptureDeviceID = microphoneID }
        config.sampleRate = 48000
        config.channelCount = 2
        config.queueDepth = 6
        // Both modes use the same full-display filter. The experiment isolates
        // sample-buffer streaming versus the system direct-recording output.
        let capture = SCStream(filter: filter, configuration: config, delegate: self)
        stream = capture
        if keepFullScreen {
            let id = UUID()
            recordingID = id
            let encoder = try StreamMovieWriter(
                url: url, width: width, height: height, fps: fps, hevc: hevc,
                systemAudio: systemAudio, microphoneAudio: !microphoneID.isEmpty, overlayPointer: showCursor,
                onStart: { [weak self] in
                    Task { @MainActor in
                        guard let self, self.recordingID == id, self.movieWriter != nil else { return }
                        self.didStart()
                    }
                },
                onFailure: { [weak self] error in
                    Task { @MainActor in
                        guard let self, self.recordingID == id, self.movieWriter != nil else { return }
                        self.fail(error)
                    }
                })
            movieWriter = encoder
            if showCursor {
                let bounds = CGDisplayBounds(displayID)
                let interval = Duration.nanoseconds(1_000_000_000 / Int64(fps))
                encoder.updatePointer(PointerSnapshot.current(displayBounds: bounds))
                pointerTask = Task { @MainActor [weak encoder] in
                    while !Task.isCancelled {
                        guard let encoder else { return }
                        encoder.updatePointer(PointerSnapshot.current(displayBounds: bounds))
                        do { try await Task.sleep(for: interval) } catch { return }
                    }
                }
            }
            try capture.addStreamOutput(encoder, type: .screen, sampleHandlerQueue: encoder.queue)
            if systemAudio { try capture.addStreamOutput(encoder, type: .audio, sampleHandlerQueue: encoder.queue) }
            if !microphoneID.isEmpty { try capture.addStreamOutput(encoder, type: .microphone, sampleHandlerQueue: encoder.queue) }
        } else {
            let outputConfig = SCRecordingOutputConfiguration()
            outputConfig.outputURL = url
            outputConfig.outputFileType = .mp4
            outputConfig.videoCodecType = hevc ? .hevc : .h264
            guard outputConfig.availableVideoCodecTypes.contains(outputConfig.videoCodecType) else {
                throw RecorderError(message: "This Mac does not support the selected codec. Try H.264.")
            }
            let output = SCRecordingOutput(configuration: outputConfig, delegate: self)
            recordingOutput = output
            try capture.addRecordingOutput(output)
        }
        try await capture.startCapture()
        Task { @MainActor [weak self, weak capture] in
            try? await Task.sleep(for: .seconds(10))
            guard let self, let capture, self.stream === capture, self.phase == .preparing else { return }
            self.fail(RecorderError(message: "No video arrived within 10 seconds. Check permission and retry."))
        }
    }

    func stop() async {
        guard phase == .recording else { return }
        pointerTask?.cancel()
        pointerTask = nil
        phase = .finishing
        status = "Finishing your video…"
        if let stream {
            let encoder = movieWriter
            let stopTime = CMClockGetTime(CMClockGetHostTimeClock())
            do {
                try await stream.stopCapture()
                if let encoder {
                    try await encoder.finish(at: stopTime)
                    guard self.movieWriter === encoder else { return }
                    didFinish()
                }
            } catch { if self.stream === stream { fail(error) } }
        }
    }

    private func didStart() {
        guard phase == .preparing else { return }
        phase = .recording
        startedAt = Date()
        status = "Recording locally"
    }

    private func didFinish() {
        guard busy else { return }
        lastRecording = outputURL
        status = "Recording saved"
        cleanUp()
    }

    private func fail(_ error: Error) {
        errorMessage = "\(error.localizedDescription)\nIf screen access was denied, enable Stillframe in System Settings → Privacy & Security → Screen & System Audio Recording."
        status = "Recording could not be completed"
        // Do not claim a partially written file is a successfully saved video.
        let capture = stream
        cleanUp()
        if let capture { Task { try? await capture.stopCapture() } }
    }

    private func cleanUp() {
        pointerTask?.cancel()
        pointerTask = nil
        movieWriter?.cancel()
        movieWriter = nil
        recordingID = UUID()
        stream = nil
        recordingOutput = nil
        outputURL = nil
        startedAt = nil
        phase = .idle
    }

    func revealRecording() {
        if let lastRecording { NSWorkspace.shared.activateFileViewerSelecting([lastRecording]) }
    }

    func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(url) }
    }
}

extension Recorder: SCRecordingOutputDelegate, SCStreamDelegate {
    nonisolated func recordingOutputDidStartRecording(_ output: SCRecordingOutput) {
        Task { @MainActor in guard self.recordingOutput === output else { return }; self.didStart() }
    }
    nonisolated func recordingOutputDidFinishRecording(_ output: SCRecordingOutput) {
        Task { @MainActor in guard self.recordingOutput === output else { return }; self.didFinish() }
    }
    nonisolated func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in guard self.recordingOutput === output else { return }; self.fail(error) }
    }
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in guard self.stream === stream else { return }; self.fail(error) }
    }
}
