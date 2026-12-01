import Foundation

@main struct ResolutionChecks {
    static func main() {
        let cases = [(5120, 2880), (3024, 1964), (1920, 1080), (1080, 1920), (6016, 3384), (1513, 983)]
        for (w, h) in cases {
            for quality in RecordingQuality.allCases {
                let (x, y) = quality.dimensions(width: w, height: h)
                precondition(x % 2 == 0 && y % 2 == 0, "Encoder dimensions must be even")
                precondition(x <= w && y <= h, "Never upscale")
                precondition(abs(Double(x) / Double(y) - Double(w) / Double(h)) < 0.004, "Preserve aspect ratio")
                if quality == .fourK { precondition(max(x, y) <= 3840) }
                if quality == .hd { precondition(max(x, y) <= 1920) }
            }
        }
        let native = RecordingQuality.full.dimensions(width: 3024, height: 1964)
        precondition(native.0 == 3024 && native.1 == 1964, "Preserve native Retina pixels")
        print("Passed 19 resolution cases: Retina, 5K/6K, portrait, odd sizes, and no upscaling.")
    }
}
