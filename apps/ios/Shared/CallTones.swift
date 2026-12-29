import AVFoundation
import Foundation

/// Communicator chirps (v0.100.37, Glenn: a tad
/// TNG badge-like; original synthesized tones, no
/// sample, same on iPhone, Watch, and Mac): open is
/// a quick bright ascending double-chirp with pitch
/// glide, close is the descending variant. ~0.25 s,
/// sine + soft harmonics, not harsh. The Settings
/// toggle silences both; the ambient audio session
/// means the silent switch is respected on iPhone.
enum CallTones {
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "gus.call.tones") as? Bool ?? true
    }

    private static var player: AVAudioPlayer?

    static func playOpen() { play([(1_760, 2_093, 0.09), (0, 0, 0.03), (2_093, 2_637, 0.11)]) }
    static func playClose() { play([(2_093, 1_760, 0.09), (0, 0, 0.03), (1_568, 1_318, 0.11)]) }

    /// Segments are (startHz, endHz, seconds); a
    /// zero segment is a silent gap between chirps.
    private static func play(_ segments: [(Double, Double, Double)]) {
        guard enabled else { return }
        let sampleRate = 22_050
        let seconds = segments.reduce(0) { $0 + $1.2 }
        let frames = Int(Double(sampleRate) * seconds)
        var samples = Data(capacity: frames * 2)
        var phase = 0.0
        for segment in segments {
            let segmentFrames = Int(Double(sampleRate) * segment.2)
            for offset in 0..<segmentFrames {
                let progress = Double(offset) / Double(max(1, segmentFrames))
                let frequency = segment.0 + (segment.1 - segment.0) * progress
                phase += 2 * .pi * frequency / Double(sampleRate)
                let envelope = sin(.pi * progress)
                let tone = sin(phase) + 0.25 * sin(2 * phase) + 0.08 * sin(3 * phase)
                let value = Int16(max(-1, min(1, tone / 1.33)) * envelope * 0.5 * 32_767)
                withUnsafeBytes(of: value.littleEndian) {
                    samples.append(contentsOf: $0)
                }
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
