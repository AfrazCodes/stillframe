import AppKit
import AVFoundation

// Resolution presets preserve the display aspect ratio and never upscale.
enum RecordingQuality: String, CaseIterable, Identifiable {
    case full = "Native resolution", fourK = "Up to 4K", hd = "Up to 1080p"
    var id: String { rawValue }
    func dimensions(width: Int, height: Int) -> (Int, Int) {
        let limit: Double = self == .full ? Double(max(width, height)) : (self == .fourK ? 3840 : 1920)
        let ratio = min(1, limit / Double(max(width, height)))
        return (max(2, Int(Double(width) * ratio) / 2 * 2), max(2, Int(Double(height) * ratio) / 2 * 2))
    }
}

struct DisplayChoice: Identifiable {
    let id: CGDirectDisplayID
    let name: String
    let width: Int
    let height: Int
}

struct RecorderError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
