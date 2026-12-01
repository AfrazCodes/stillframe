// Opt-in live test: records the selected display using the actual Recorder code.
// Requires existing Screen Recording permission. No microphone is captured.
import AppKit
import AVFoundation

@main struct LiveZoomCheck {
    @MainActor static func main() async throws {
        guard CGPreflightScreenCaptureAccess() else { throw RecorderError(message: "Grant screen capture permission before this opt-in test.") }
        _ = NSApplication.shared
        let recorder = Recorder()
        let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/diagnostics", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        recorder.folder = folder
        recorder.keepFullScreen = true
        recorder.showCursor = true
        await recorder.start()
        for _ in 0..<100 {
            if recorder.phase != .preparing { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard recorder.phase == .recording else { throw RecorderError(message: recorder.errorMessage ?? "Did not start recording") }
        print("LIVE TEST RECORDING: 15 seconds, full display + separately drawn pointer")
        fflush(stdout)
        try await Task.sleep(for: .seconds(15))
        await recorder.stop()
        guard let file = recorder.lastRecording else { throw RecorderError(message: recorder.errorMessage ?? "Recording did not finish") }
        print("Saved: \(file.path)")
        let asset = AVURLAsset(url: file)
        let duration = try await asset.load(.duration).seconds
        print("Duration: \(duration)")
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: 1728, height: 1117)
        for (i, second) in [1.0, 5.0, 10.0, 14.0].enumerated() {
            let image = try await generator.image(at: CMTime(seconds: second, preferredTimescale: 600)).image
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("verified-frame-\(i).png"))
        }
    }
}
