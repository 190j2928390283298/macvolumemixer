import MixerCore
import RealtimeAudio

/// Converts the app's effect settings into the plain C structure the DSP reads.
extension EffectRack {
    var parameters: MXEffectParams {
        var rack = self
        rack.normaliseOrder()

        var p = MXEffectParams()
        mx_params_default(&p)
        p.bypass = rack.bypass ? 1 : 0

        withUnsafeMutableBytes(of: &p.order) { raw in
            let order = raw.bindMemory(to: UInt32.self)
            for (index, kind) in rack.order.enumerated() where index < order.count {
                order[index] = UInt32(kind.rawValue)
            }
        }
        withUnsafeMutableBytes(of: &p.enabled) { raw in
            let enabled = raw.bindMemory(to: UInt32.self)
            for kind in EffectKind.allCases where kind.rawValue < enabled.count {
                enabled[kind.rawValue] = rack.isEnabled(kind) ? 1 : 0
            }
        }
        withUnsafeMutableBytes(of: &p.bands) { raw in
            let bands = raw.bindMemory(to: MXEQBand.self)
            for (index, band) in rack.eq.bands.enumerated() where index < bands.count {
                bands[index] = MXEQBand(frequency: Float(band.frequency), gain_db: Float(band.gain), q: Float(band.q))
            }
        }
        p.eq_preamp_db = Float(rack.eq.preamp)
        p.eq_mix = Float(rack.eq.mix)

        p.reverb_room = Float(rack.reverb.room)
        p.reverb_decay_s = Float(rack.reverb.decay)
        p.reverb_damping = Float(rack.reverb.damping)
        p.reverb_predelay_ms = Float(rack.reverb.preDelay)
        p.reverb_mix = Float(rack.reverb.mix)

        p.delay_ms = Float(rack.delay.effectiveTime)
        p.delay_feedback = Float(rack.delay.feedback)
        p.delay_mix = Float(rack.delay.mix)

        p.dist_mode = UInt32(rack.distortion.mode.rawValue)
        p.dist_drive = Float(rack.distortion.drive)
        p.dist_tone = Float(rack.distortion.tone)
        p.dist_level = Float(rack.distortion.level)
        p.dist_mix = Float(rack.distortion.mix)
        return p
    }
}

public enum EffectMath {
    /// EQ response in decibels, computed by the same code that filters the audio.
    public static func eqResponse(_ rack: EffectRack, at frequencies: [Double]) -> [Double] {
        var parameters = rack.parameters
        return frequencies.map { Double(mx_eq_response_db(&parameters, 48_000, Float($0))) }
    }
}
