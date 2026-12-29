import AppKit

/// The Typewriter's key and bell sounds, made in code when first needed. There are no recordings.
@MainActor
enum KeySounds {
    private static let keys = (0..<4).compactMap { NSSound(data: wav(key(seed: UInt64($0 + 1)))) }
    private static let bell = NSSound(data: wav(ring()))
    private static var next = 0

    static func strike() {
        guard !keys.isEmpty else { return }
        next = (next + 1) % keys.count
        play(keys[next], volume: 0.35)
    }

    static func ringBell() { play(bell, volume: 0.25) }

    private static func play(_ sound: NSSound?, volume: Float) {
        guard let sound else { return }
        if sound.isPlaying { sound.stop() }
        sound.volume = volume
        sound.play()
    }

    static let sampleRate = 22_050.0

    /// A hard click with a low thump under it. Each seed sounds slightly different.
    static func key(seed: UInt64) -> [Double] {
        var state = seed &* 0x9E37_79B9_7F4A_7C15
        return (0..<Int(sampleRate * 0.06)).map { index in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let noise = Double(state >> 33) / Double(UInt32.max >> 1) * 2 - 1
            let time = Double(index) / sampleRate
            return noise * exp(-time * 220) * 0.7 + sin(2 * .pi * (150 + Double(seed) * 12) * time) * exp(-time * 70) * 0.3
        }
    }

    static func ring() -> [Double] {
        (0..<Int(sampleRate * 0.7)).map { index in
            let time = Double(index) / sampleRate
            return (sin(2 * .pi * 2_093 * time) * 0.6 + sin(2 * .pi * 5_210 * time) * 0.25) * exp(-time * 7)
        }
    }

    /// 16-bit mono WAV.
    static func wav(_ samples: [Double]) -> Data {
        func bytes<Value: FixedWidthInteger>(_ value: Value) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        let size = UInt32(samples.count * 2)
        let rate = UInt32(sampleRate)
        var data = Data("RIFF".utf8) + bytes(36 + size) + Data("WAVEfmt ".utf8)
        data +=
            bytes(UInt32(16)) + bytes(UInt16(1)) + bytes(UInt16(1)) + bytes(rate) + bytes(rate * 2) + bytes(UInt16(2)) + bytes(UInt16(16))
        data += Data("data".utf8) + bytes(size)
        for sample in samples { data += bytes(Int16(min(max(sample, -1), 1) * 32_000)) }
        return data
    }
}
