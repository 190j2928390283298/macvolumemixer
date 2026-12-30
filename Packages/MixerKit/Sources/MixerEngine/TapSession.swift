import MixerCore
import RealtimeAudio

struct TapError: Error {
    let status: Int32

    var description: String {
        let bytes = withUnsafeBytes(of: UInt32(bitPattern: status).bigEndian) { Array($0) }
        if bytes.allSatisfy({ $0 >= 32 && $0 < 127 }) {
            return "'\(String(decoding: bytes, as: UTF8.self))' (\(status))"
        }
        return "\(status)"
    }
}

/// Owns one native session; releasing it restores the app's normal audio.
final class TapSession {
    let processIDs: Set<UInt32>
    let mode: CaptureMode
    private let handle: OpaquePointer
    private(set) var isRunning = false
    private var rack = EffectRack()

    init(processIDs: [UInt32], device: UInt32, mode: CaptureMode) throws {
        var created: OpaquePointer?
        let status = mx_session_create(processIDs, UInt32(processIDs.count), device, mode == .control, &created)
        guard status == 0, let created else { throw TapError(status: status) }
        self.handle = created
        self.processIDs = Set(processIDs)
        self.mode = mode
    }

    func setGain(_ gain: Float) {
        mx_session_set_gain(handle, gain)
    }

    /// Only this session's audio goes through these effects.
    func setEffects(_ new: EffectRack) {
        guard mode == .control, new != rack else { return }
        var parameters = new.parameters
        if mx_session_set_effects(handle, &parameters) { rack = new }
    }

    func spectrum(bands: Int) -> [Float] {
        var values = [Float](repeating: 0, count: bands)
        values.withUnsafeMutableBufferPointer { buffer in
            mx_session_spectrum(handle, buffer.baseAddress, UInt32(buffer.count))
        }
        return values
    }

    func setRunning(_ run: Bool) throws {
        guard run != isRunning else { return }
        let status = run ? mx_session_start(handle) : mx_session_stop(handle)
        guard status == 0 else { throw TapError(status: status) }
        isRunning = run
    }

    func takePeak() -> Float { mx_session_take_peak(handle) }
    func takeSignal() -> Bool { mx_session_take_signal(handle) }

    deinit {
        mx_session_destroy(handle)
    }
}
