import Foundation
import AppKit
@preconcurrency import AVFoundation
@preconcurrency import CoreMedia
import ScreenCaptureKit

@main struct StreamMovieWriterChecks {
    static func video(at time: Double) throws -> CMSampleBuffer {
        var pixel: CVPixelBuffer?
        precondition(CVPixelBufferCreate(kCFAllocatorDefault, 640, 360, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pixel) == kCVReturnSuccess)
        let buffer = pixel!
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer), 64, CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: CMTime(seconds: 0.1, preferredTimescale: 600), presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 600), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        precondition(CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescription: format!, sampleTiming: &timing, sampleBufferOut: &sample) == noErr)
        return sample!
    }
    static func audio(at time: Double, frequency: Double) throws -> CMSampleBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
        buffer.frameLength = 4800
        for i in 0..<4800 { buffer.floatChannelData![0][i] = Float(0.2 * sin(2 * .pi * frequency * Double(i) / 48000)) }
        var description: CMAudioFormatDescription?
        precondition(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: format.streamDescription, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description) == noErr)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48000), presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 48000), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        precondition(CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: description, sampleCount: 4800, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample) == noErr)
        precondition(CMSampleBufferSetDataBufferFromAudioBufferList(sample!, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: buffer.audioBufferList) == noErr)
        CMSampleBufferSetDataReady(sample!)
        return sample!
    }
    static func enqueue(_ encoder: StreamMovieWriter, _ sample: CMSampleBuffer, _ type: SCStreamOutputType) async {
        await withCheckedContinuation { continuation in
            encoder.queue.async { encoder.append(sample, type: type); continuation.resume() }
        }
    }
    static func verifyTones(_ asset: AVAsset, frequencies: [Double]) async throws {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: tracks[0], outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1
        ])
        reader.add(output)
        precondition(reader.startReading())
        var sums = frequencies.map { _ in (0.0, 0.0) }
        var count = 0
        while let sample = output.copyNextSampleBuffer(), let block = sample.dataBuffer {
            let size = CMBlockBufferGetDataLength(block)
            var data = [Float](repeating: 0, count: size / 4)
            let result = data.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: size, destination: $0.baseAddress!) }
            precondition(result == noErr)
            for value in data {
                for (i, f) in frequencies.enumerated() {
                    let angle = 2 * Double.pi * f * Double(count) / 48000
                    sums[i].0 += Double(value) * sin(angle)
                    sums[i].1 += Double(value) * cos(angle)
                }
                count += 1
            }
        }
        precondition(reader.status == .completed && count > 100000)
        for (i, f) in frequencies.enumerated() {
            let magnitude = hypot(sums[i].0, sums[i].1) / Double(count)
            precondition(magnitude > 0.015, "Missing \(f) Hz source in delivered audio: \(magnitude)")
        }
    }
    static func pointer(x: CGFloat) -> PointerSnapshot {
        let context = CGContext(data: nil, width: 10, height: 20, bitsPerComponent: 8, bytesPerRow: 40,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 10, height: 20))
        return PointerSnapshot(image: context.makeImage()!, size: CGSize(width: 10, height: 20),
                               hotSpot: CGPoint(x: 2, y: 3), location: CGPoint(x: x, y: 280),
                               displayBounds: CGRect(x: -500, y: 200, width: 320, height: 180))
    }
    static func verifyPointer(_ asset: AVAsset) async throws {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for (time, expectedX) in [(1.0, 196), (4.0, 396)] {
            let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
            let context = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 640 * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: 640, height: 360))
            let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
            var xs: [Int] = [], ys: [Int] = []
            for y in 0..<360 { for x in 0..<640 {
                let i = (y * 640 + x) * 4
                if bytes[i] > 170 && bytes[i+1] < 90 && bytes[i+2] < 90 { xs.append(x); ys.append(y) }
            }}
            precondition(!xs.isEmpty, "Pointer missing")
            precondition(abs(xs.min()! - expectedX) <= 2 && abs(xs.max()! - (expectedX + 19)) <= 2, "Pointer position/scale or ghost image incorrect")
            precondition(abs(ys.max()! - ys.min()! - 39) <= 3, "Pointer height incorrect")
        }
    }
    static func main() async throws {
        let root = URL(fileURLWithPath: "build/checks/media-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (name, sys, mic, hevc) in [("silent", false, false, true), ("microphone", false, true, false), ("mixed", true, true, true), ("pointer", false, false, true)] {
            let url = root.appendingPathComponent("\(name).mp4")
            let encoder = try StreamMovieWriter(url: url, width: 640, height: 360, fps: 10, hevc: hevc, systemAudio: sys, microphoneAudio: mic, overlayPointer: name == "pointer", onStart: {}, onFailure: { fatalError("Writer failure: \($0)") })
            if name == "pointer" { encoder.updatePointer(pointer(x: -400), at: CMTime(seconds: 5000, preferredTimescale: 600)) }
            // An initial large host timestamp must not become hours of empty video.
            if mic { await enqueue(encoder, try audio(at: 4999.9, frequency: 880), .microphone) }
            for i in 0..<30 {
                let time = 5000 + Double(i) / 10
                await enqueue(encoder, try video(at: time), .screen)
                if sys { await enqueue(encoder, try audio(at: time, frequency: 440), .audio) }
                if mic { await enqueue(encoder, try audio(at: time, frequency: 880), .microphone) }
                try await Task.sleep(for: .milliseconds(30))
            }
            if name == "pointer" {
                encoder.updatePointer(pointer(x: -300), at: CMTime(seconds: 5003, preferredTimescale: 600))
            }
            // Two static seconds with no further screen frames must still be saved.
            try await encoder.finish(at: CMTime(seconds: 5005, preferredTimescale: 600))
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration).seconds
            precondition(abs(duration - 5) < 0.15, "Bad timeline duration: \(duration)")
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            precondition(videoTracks.count == 1 && audioTracks.count == (mic || sys ? 1 : 0))
            let size = try await videoTracks[0].load(.naturalSize)
            precondition(size.width == 640 && size.height == 360)
            let descriptions = try await videoTracks[0].load(.formatDescriptions)
            precondition(CMFormatDescriptionGetMediaSubType(descriptions[0]) == (hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264))
            if name == "pointer" { try await verifyPointer(asset) }
            if mic { try await verifyTones(asset, frequencies: sys ? [440, 880] : [880]) }
            if sys { precondition(!FileManager.default.fileExists(atPath: url.deletingPathExtension().appendingPathExtension("capture.mov").path)) }
            print("PASS \(name): 5-second timeline, native dimensions, expected codec, \(audioTracks.count) audio track(s)")
        }
        let empty = try StreamMovieWriter(url: root.appendingPathComponent("empty.mp4"), width: 640, height: 360, fps: 30, hevc: false, systemAudio: false, microphoneAudio: false, onStart: {}, onFailure: { _ in })
        do { try await empty.finish(); fatalError("Empty capture should fail") }
        catch { print("PASS empty recording rejected: \(error.localizedDescription)") }
        print("Media fixtures: \(root.path)")
    }
}
