import Foundation
import AppKit
import CoreImage
@preconcurrency import AVFoundation
import ScreenCaptureKit

/// Encodes SCStream sample buffers locally, without attaching SCRecordingOutput.
/// All mutable writer state belongs to `queue`, including finalization and cancellation.
final class StreamMovieWriter: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "Stillframe.movie-writer", qos: .userInitiated)
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let system: AVAssetWriterInput?
    private let microphone: AVAssetWriterInput?
    private let finalURL: URL
    private let workingURL: URL
    private let frameDuration: CMTime
    private let onStart: @Sendable () -> Void
    private let onFailure: @Sendable (Error) -> Void
    private var startTime: CMTime?
    private var lastVideo: CMSampleBuffer?
    private var lastRawVideo: CMSampleBuffer?
    private let pointerRenderer: PointerRenderer?
    private var pointer: PointerSnapshot?
    private var lastPTS: [SCStreamOutputType: CMTime] = [:]
    private var failure: Error?
    private var closed = false

    init(url: URL, width: Int, height: Int, fps: Int, hevc: Bool,
         systemAudio: Bool, microphoneAudio: Bool, overlayPointer: Bool = false,
         onStart: @escaping @Sendable () -> Void,
         onFailure: @escaping @Sendable (Error) -> Void) throws {
        pointerRenderer = overlayPointer ? try PointerRenderer(width: width, height: height) : nil
        finalURL = url
        // Two source tracks are mixed to one AAC track before delivering the MP4.
        workingURL = systemAudio && microphoneAudio
            ? url.deletingPathExtension().appendingPathExtension("capture.mov") : url
        frameDuration = CMTime(value: 1, timescale: Int32(fps))
        self.onStart = onStart
        self.onFailure = onFailure
        writer = try AVAssetWriter(outputURL: workingURL, fileType: systemAudio && microphoneAudio ? .mov : .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: hevc ? AVVideoCodecType.hevc : .h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(8_000_000, min(100_000_000, width * height * fps / (hevc ? 7 : 4))),
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalKey: fps * 2
            ]
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw RecorderError(message: "The selected resolution and codec cannot be encoded. Try 4K or H.264.")
        }
        video = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        video.expectsMediaDataInRealTime = true
        func audioInput() -> AVAssetWriterInput {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192000
            ])
            input.expectsMediaDataInRealTime = true
            return input
        }
        system = systemAudio ? audioInput() : nil
        microphone = microphoneAudio ? audioInput() : nil
        super.init()
        for input in [video, system, microphone].compactMap({ $0 }) {
            guard writer.canAdd(input) else { throw RecorderError(message: "Cannot create the requested video/audio tracks.") }
            writer.add(input)
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        // SCStream delivers every output on this writer's serial queue.
        if type == .screen {
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let status = attachments.first?[.status] as? Int,
                  status == SCFrameStatus.complete.rawValue else { return }
        }
        append(sample, type: type)
    }

    /// Also used by the synthetic media integration test, on `queue`.
    func append(_ sample: CMSampleBuffer, type: SCStreamOutputType) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !closed, failure == nil, sample.isValid, CMSampleBufferDataIsReady(sample) else { return }
        let pts = sample.presentationTimeStamp
        guard pts.isValid, pts.isNumeric else { return }
        if startTime == nil {
            guard type == .screen else { return } // Discard pre-roll audio, not video.
            guard writer.startWriting() else { report(writer.error ?? RecorderError(message: "Cannot start the video encoder.")); return }
            writer.startSession(atSourceTime: pts)
            startTime = pts
        }
        guard let startTime, pts >= startTime else { return }
        if let previous = lastPTS[type], pts <= previous { return }
        let input: AVAssetWriterInput?
        switch type {
        case .screen: input = video
        case .audio: input = system
        case .microphone: input = microphone
        @unknown default: return
        }
        guard let input else { return }
        guard input.isReadyForMoreMediaData else {
            if writer.status == .failed { report(writer.error ?? RecorderError(message: "The media encoder stopped.")) }
            // Do not silently discard narration when the encoder cannot keep up.
            else if type != .screen { report(RecorderError(message: "Audio encoding could not keep up. Try a lower resolution or frame rate.")) }
            return
        }
        let encodedSample: CMSampleBuffer
        do {
            if type == .screen {
                lastRawVideo = sample
                encodedSample = try pointerRenderer?.render(sample, pointer: pointer) ?? sample
            } else { encodedSample = sample }
        } catch { report(error); return }
        guard input.append(encodedSample) else { report(writer.error ?? RecorderError(message: "Could not encode a media sample.")); return }
        lastPTS[type] = pts
        if type == .screen {
            let first = lastVideo == nil
            lastVideo = encodedSample
            if first { onStart() }
        }
    }

    func updatePointer(_ pointer: PointerSnapshot?, at time: CMTime = CMClockGetTime(CMClockGetHostTimeClock())) {
        queue.async {
            guard !self.closed, self.failure == nil, self.pointerRenderer != nil else { return }
            self.pointer = pointer
            // Cursor-only movement need not produce a complete SCStream frame when
            // system cursor capture is off. Recompose the last clean desktop frame.
            guard let raw = self.lastRawVideo,
                  let previous = self.lastPTS[.screen], time - previous >= self.frameDuration else { return }
            var timing = CMSampleTimingInfo(duration: self.frameDuration, presentationTimeStamp: time, decodeTimeStamp: .invalid)
            var copy: CMSampleBuffer?
            if CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: raw, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &copy) == noErr, let copy {
                self.append(copy, type: .screen)
            }
        }
    }

    func finish(at stopTime: CMTime = CMClockGetTime(CMClockGetHostTimeClock())) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                guard !self.closed else { continuation.resume(throwing: self.failure ?? RecorderError(message: "The recording has already closed.")); return }
                self.closed = true
                if let failure = self.failure { continuation.resume(throwing: failure); return }
                guard self.startTime != nil, let last = self.lastVideo else {
                    self.writer.cancelWriting()
                    continuation.resume(throwing: RecorderError(message: "No screen frames arrived. Check screen recording permission and try again."))
                    return
                }
                let end = max(stopTime, last.presentationTimeStamp + self.frameDuration)
                // SCStream can stop emitting complete frames on a static desktop.
                // Repeat the last frame at stop time so silent/static recordings keep their duration.
                let finalPTS = end - self.frameDuration
                if finalPTS > last.presentationTimeStamp, self.video.isReadyForMoreMediaData {
                    var timing = CMSampleTimingInfo(duration: self.frameDuration, presentationTimeStamp: finalPTS, decodeTimeStamp: .invalid)
                    var copy: CMSampleBuffer?
                    if CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: last, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &copy) == noErr,
                       let copy, !self.video.append(copy) {
                        self.failure = self.writer.error ?? RecorderError(message: "Could not finish the last video frame.")
                    }
                }
                self.writer.endSession(atSourceTime: end)
                [self.video, self.system, self.microphone].compactMap { $0 }.forEach { $0.markAsFinished() }
                self.writer.finishWriting {
                    if self.writer.status == .completed, self.failure == nil { continuation.resume() }
                    else { continuation.resume(throwing: self.failure ?? self.writer.error ?? RecorderError(message: "Could not finish saving the video.")) }
                }
            }
        }
        if workingURL != finalURL { try await mixAudioAndRemux() }
    }

    func cancel() {
        queue.async {
            guard !self.closed else { return }
            self.closed = true
            if self.writer.status == .writing || self.writer.status == .unknown { self.writer.cancelWriting() }
        }
    }

    private func report(_ error: Error) {
        guard failure == nil else { return }
        failure = error
        onFailure(error)
    }

    private func mixAudioAndRemux() async throws {
        let source = AVURLAsset(url: workingURL)
        let sourceAudio = try await source.loadTracks(withMediaType: .audio)
        guard !sourceAudio.isEmpty else { throw RecorderError(message: "No audio tracks were captured. The intermediate video remains in the selected folder.") }
        let audioComposition = AVMutableComposition()
        var parameters: [AVAudioMixInputParameters] = []
        for track in sourceAudio {
            guard let target = audioComposition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw RecorderError(message: "Could not prepare the audio mix.") }
            let range = try await track.load(.timeRange)
            try target.insertTimeRange(range, of: track, at: range.start)
            let volume = AVMutableAudioMixInputParameters(track: target)
            volume.setVolume(sourceAudio.count > 1 ? 0.5 : 1, at: .zero)
            parameters.append(volume)
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = parameters
        let mixedURL = finalURL.deletingPathExtension().appendingPathExtension("mixed.m4a")
        guard let audioExport = AVAssetExportSession(asset: audioComposition, presetName: AVAssetExportPresetAppleM4A) else { throw RecorderError(message: "Could not create the audio mixer.") }
        audioExport.audioMix = mix
        try await audioExport.export(to: mixedURL, as: .m4a)
        // Copy the encoded video, preserving its native resolution and quality.
        let result = AVMutableComposition()
        for track in try await source.loadTracks(withMediaType: .video) {
            guard let target = result.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw RecorderError(message: "Could not prepare the final video.") }
            let range = try await track.load(.timeRange)
            try target.insertTimeRange(range, of: track, at: range.start)
            target.preferredTransform = try await track.load(.preferredTransform)
        }
        let audioAsset = AVURLAsset(url: mixedURL)
        for track in try await audioAsset.loadTracks(withMediaType: .audio) {
            guard let target = result.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw RecorderError(message: "Could not prepare final audio.") }
            let range = try await track.load(.timeRange)
            try target.insertTimeRange(range, of: track, at: range.start)
        }
        guard let export = AVAssetExportSession(asset: result, presetName: AVAssetExportPresetPassthrough) else { throw RecorderError(message: "Could not assemble the final MP4.") }
        try await export.export(to: finalURL, as: .mp4)
        // Only remove intermediate files created for this recording after successful export.
        try? FileManager.default.removeItem(at: workingURL)
        try? FileManager.default.removeItem(at: mixedURL)
    }
}

/// A pointer image and position in the unzoomed display's Quartz coordinate space.
struct PointerSnapshot: @unchecked Sendable {
    let image: CGImage
    let size: CGSize
    let hotSpot: CGPoint
    let location: CGPoint
    let displayBounds: CGRect

    @MainActor static func current(displayBounds: CGRect) -> PointerSnapshot? {
        guard let location = CGEvent(source: nil)?.location, displayBounds.contains(location) else { return nil }
        let cursor = NSCursor.currentSystem ?? .arrow
        guard let image = cursor.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return PointerSnapshot(image: image, size: cursor.image.size, hotSpot: cursor.hotSpot, location: location, displayBounds: displayBounds)
    }

    func imageRect(pixelWidth: Int, pixelHeight: Int) -> CGRect {
        let sx = CGFloat(pixelWidth) / displayBounds.width
        let sy = CGFloat(pixelHeight) / displayBounds.height
        return CGRect(x: (location.x - displayBounds.minX - hotSpot.x) * sx,
                      y: CGFloat(pixelHeight) - (location.y - displayBounds.minY - hotSpot.y + size.height) * sy,
                      width: size.width * sx, height: size.height * sy)
    }
}

private final class PointerRenderer {
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let pool: CVPixelBufferPool
    private let width: Int
    private let height: Int
    init(width: Int, height: Int) throws {
        self.width = width
        self.height = height
        var pool: CVPixelBufferPool?
        let result = CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, [
            kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ] as CFDictionary, &pool)
        guard result == kCVReturnSuccess, let pool else { throw RecorderError(message: "Could not allocate pointer rendering buffers.") }
        self.pool = pool
    }
    func render(_ sample: CMSampleBuffer, pointer: PointerSnapshot?) throws -> CMSampleBuffer {
        guard let pointer, let source = sample.imageBuffer else { return sample }
        var pixel: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixel) == kCVReturnSuccess, let pixel else { throw RecorderError(message: "Could not allocate a video frame.") }
        let rect = pointer.imageRect(pixelWidth: width, pixelHeight: height)
        let cursor = CIImage(cgImage: pointer.image)
            .transformed(by: CGAffineTransform(scaleX: rect.width / CGFloat(pointer.image.width), y: rect.height / CGFloat(pointer.image.height)))
            .transformed(by: CGAffineTransform(translationX: rect.minX, y: rect.minY))
        let composed = cursor.composited(over: CIImage(cvPixelBuffer: source))
        CVBufferPropagateAttachments(source, pixel)
        context.render(composed, to: pixel, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixel, formatDescriptionOut: &format) == noErr, let format else { throw RecorderError(message: "Could not describe a video frame.") }
        var timing = CMSampleTimingInfo(duration: sample.duration, presentationTimeStamp: sample.presentationTimeStamp, decodeTimeStamp: .invalid)
        var result: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixel, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &result) == noErr, let result else { throw RecorderError(message: "Could not compose the pointer frame.") }
        return result
    }
}
