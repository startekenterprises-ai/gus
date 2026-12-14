import AVFoundation
import Foundation

/// Call tones (v0.92.19, Glenn's spec — same on
/// iPhone, Watch, and Mac): opening a voice call
/// plays two tones back to back, once each — 1500 Hz
/// then 2200 Hz; closing plays a single 700 Hz tone.
/// Synthesized in code, no audio asset, nothing
/// copyrighted. The Settings toggle silences both;
/// the ambient audio session means the silent switch
/// is respected on iPhone.
enum CallTones {
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "gus.call.tones") as? Bool ?? true
    }

    private static var player: AVAudioPlayer?

    static func playOpen() { play([1_500, 2_200]) }
    static func playClose() { play([700]) }

    private static func play(_ frequencies: [Double]) {
        guard enabled else { return }
        let sampleRate = 22_050
        let toneSeconds = 0.12
        let frames = Int(Double(sampleRate) * toneSeconds) * frequencies.count
        var samples = Data(capacity: frames * 2)
        for frame in 0..<frames {
            let t = Double(frame) / Double(sampleRate)
            let index = min(frequencies.count - 1, Int(t / toneSeconds))
            let toneFrame = frame % Int(Double(sampleRate) * toneSeconds)
            let envelope = sin(.pi * Double(toneFrame)
                / (Double(sampleRate) * toneSeconds))
            let value = Int16(sin(2 * .pi * frequencies[index] * t)
                * envelope * 0.35 * 32_767)
            withUnsafeBytes(of: value.littleEndian) {
                samples.append(contentsOf: $0)
            }
        }
        var wav = Data()
        func append32(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        func append16(_ value: UInt16) {
            withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        wav.append(Data("RIFF".utf8)); append32(UInt32(36 + samples.count))
        wav.append(Data("WAVEfmt ".utf8)); append32(16); append16(1); append16(1)
        append32(UInt32(sampleRate)); append32(UInt32(sampleRate * 2))
        append16(2); append16(16)
        wav.append(Data("data".utf8)); append32(UInt32(samples.count))
        wav.append(samples)
        player = try? AVAudioPlayer(data: wav)
        player?.play()
    }
}
