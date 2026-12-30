import Foundation

/// Writes a quiet 440 Hz mono WAV for the audio test.
enum ToneFile {
    static func write(seconds: Int) throws -> URL {
        let rate = 44_100
        let count = rate * seconds
        var data = Data()

        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + count * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))             // PCM
        append(UInt16(1))             // mono
        append(UInt32(rate))
        append(UInt32(rate * 2))      // bytes per second
        append(UInt16(2))             // block alignment
        append(UInt16(16))            // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(count * 2))
        for i in 0..<count {
            let sample = sin(2 * Double.pi * 440 * Double(i) / Double(rate))
            append(Int16(sample * 0.2 * Double(Int16.max)))
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("volume-mixer-test.wav")
        try data.write(to: url)
        return url
    }
}
