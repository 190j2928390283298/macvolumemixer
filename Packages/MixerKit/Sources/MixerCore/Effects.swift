import Foundation

public enum EffectKind: Int, Codable, CaseIterable, Sendable {
    case eq, reverb, delay, distortion

    public var title: String {
        switch self {
        case .eq: "Equaliser"
        case .reverb: "Reverb"
        case .delay: "Delay"
        case .distortion: "Distortion"
        }
    }
}

public struct EQBandSetting: Codable, Equatable, Sendable {
    public var frequency: Double
    public var gain: Double
    public var q: Double

    public init(frequency: Double, gain: Double = 0, q: Double = 1.2) {
        self.frequency = frequency
        self.gain = gain
        self.q = q
    }

    public static let classicFrequencies: [Double] = [60, 170, 310, 600, 1000, 3000, 6000, 12000, 14000, 16000]
}

public struct EQSettings: Codable, Equatable, Sendable {
    public var enabled = false
    public var preamp = 0.0
    public var mix = 1.0
    public var bands: [EQBandSetting] = EQBandSetting.classicFrequencies.map { EQBandSetting(frequency: $0) }

    public init() {}

    public static func preset(_ gains: [Double]) -> EQSettings {
        var settings = EQSettings()
        settings.enabled = true
        for (index, gain) in gains.enumerated() where index < settings.bands.count {
            settings.bands[index].gain = gain
        }
        // Leave headroom for the biggest boost.
        settings.preamp = -max(0, (gains.max() ?? 0) / 2)
        return settings
    }

    public static let presets: [(name: String, value: EQSettings)] = [
        ("Flat", preset([0, 0, 0, 0, 0, 0, 0, 0, 0, 0])),
        ("Bass Boost", preset([9, 7, 4, 1, 0, 0, 0, 0, 0, 0])),
        ("Rock", preset([6, 4, -3, -5, -2, 2, 5, 7, 7, 7])),
        ("Pop", preset([-2, 3, 5, 5, 3, 0, -1, -1, -1, -1])),
        ("Vocal", preset([-3, -2, 0, 3, 5, 5, 3, 1, 0, -1])),
        ("Dance", preset([8, 6, 2, 0, 0, -3, -4, -4, 0, 0])),
        ("Telephone", preset([-12, -12, -6, 3, 6, 4, -8, -12, -12, -12])),
        ("Night Mode", preset([-6, -4, 0, 1, 2, 2, 0, -2, -3, -4])),
    ]
}

public struct ReverbSettings: Codable, Equatable, Sendable {
    public var enabled = false
    public var room = 0.5
    public var decay = 1.8
    public var damping = 0.4
    public var preDelay = 20.0
    public var mix = 0.25

    public init() {}
}

public enum NoteDivision: String, Codable, CaseIterable, Sendable {
    case quarter = "1/4", dottedEighth = "1/8.", eighth = "1/8", tripletEighth = "1/8T", sixteenth = "1/16"

    /// Length in beats (quarter notes).
    public var beats: Double {
        switch self {
        case .quarter: 1
        case .dottedEighth: 0.75
        case .eighth: 0.5
        case .tripletEighth: 1.0 / 3.0
        case .sixteenth: 0.25
        }
    }
}

public struct DelaySettings: Codable, Equatable, Sendable {
    public var enabled = false
    public var time = 320.0
    public var feedback = 0.35
    public var mix = 0.25
    public var synced = false
    public var bpm = 120.0
    public var division = NoteDivision.eighth

    public init() {}

    /// The delay actually applied, in milliseconds.
    public var effectiveTime: Double {
        let value = synced ? 60_000 / min(max(bpm, 40), 240) * division.beats : time
        return min(max(value, 1), 2000)
    }
}

public enum DistortionMode: Int, Codable, CaseIterable, Sendable {
    case soft, hard, fold, crush

    public var title: String {
        switch self {
        case .soft: "Warm"
        case .hard: "Clip"
        case .fold: "Fold"
        case .crush: "Crush"
        }
    }
}

public struct DistortionSettings: Codable, Equatable, Sendable {
    public var enabled = false
    public var mode = DistortionMode.soft
    public var drive = 0.35
    public var tone = 0.6
    public var level = 0.7
    public var mix = 1.0

    public init() {}
}

/// The whole effects rack of one application.
public struct EffectRack: Codable, Equatable, Sendable {
    public var bypass = false
    public var order: [EffectKind] = EffectKind.allCases
    public var eq = EQSettings()
    public var reverb = ReverbSettings()
    public var delay = DelaySettings()
    public var distortion = DistortionSettings()

    public init() {}

    public func isEnabled(_ kind: EffectKind) -> Bool {
        switch kind {
        case .eq: eq.enabled
        case .reverb: reverb.enabled
        case .delay: delay.enabled
        case .distortion: distortion.enabled
        }
    }

    public mutating func setEnabled(_ kind: EffectKind, _ value: Bool) {
        switch kind {
        case .eq: eq.enabled = value
        case .reverb: reverb.enabled = value
        case .delay: delay.enabled = value
        case .distortion: distortion.enabled = value
        }
    }

    /// True when the app's audio has to be processed.
    public var isActive: Bool { !bypass && EffectKind.allCases.contains { isEnabled($0) } }

    /// Moves an effect one step earlier (-1) or later (+1) in the chain.
    public mutating func move(_ kind: EffectKind, by offset: Int) {
        normaliseOrder()
        guard let from = order.firstIndex(of: kind) else { return }
        let to = min(max(from + offset, 0), order.count - 1)
        order.remove(at: from)
        order.insert(kind, at: to)
    }

    public mutating func reset(_ kind: EffectKind) {
        switch kind {
        case .eq: eq = EQSettings()
        case .reverb: reverb = ReverbSettings()
        case .delay: delay = DelaySettings()
        case .distortion: distortion = DistortionSettings()
        }
    }

    /// Guards against hand-edited or damaged preferences.
    public mutating func normaliseOrder() {
        var seen: [EffectKind] = []
        for kind in order + EffectKind.allCases where !seen.contains(kind) { seen.append(kind) }
        order = seen
        if eq.bands.count != EQBandSetting.classicFrequencies.count { eq = EQSettings() }
    }

    public static let factoryPresets: [(name: String, value: EffectRack)] = {
        var cathedral = EffectRack()
        cathedral.reverb.enabled = true
        cathedral.reverb.room = 1
        cathedral.reverb.decay = 5.5
        cathedral.reverb.preDelay = 45
        cathedral.reverb.mix = 0.45

        var echo = EffectRack()
        echo.delay.enabled = true
        echo.delay.time = 380
        echo.delay.feedback = 0.55
        echo.delay.mix = 0.35

        var radio = EffectRack()
        radio.eq = EQSettings.presets.first { $0.name == "Telephone" }!.value
        radio.distortion.enabled = true
        radio.distortion.drive = 0.3
        radio.distortion.mix = 0.6

        var chip = EffectRack()
        chip.distortion.enabled = true
        chip.distortion.mode = .crush
        chip.distortion.drive = 0.65
        chip.distortion.tone = 0.9

        return [("Cathedral", cathedral), ("Echo Chamber", echo), ("AM Radio", radio), ("8-Bit", chip)]
    }()
}

/// Named effect racks that the user saved, kept separately for each application.
/// Used from the main thread only.
public final class PresetStore {
    private static let key = "effectPresets"
    private let defaults: UserDefaults
    private var presets: [String: [String: EffectRack]] = [:]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([String: [String: EffectRack]].self, from: data) {
            presets = decoded
        }
    }

    public func names(for app: String) -> [String] {
        (presets[app] ?? [:]).keys.sorted()
    }

    public func preset(_ name: String, for app: String) -> EffectRack? {
        guard var rack = presets[app]?[name] else { return nil }
        rack.normaliseOrder()
        return rack
    }

    /// Saves under the next free "My Preset n" name and returns it.
    @discardableResult
    public func save(_ rack: EffectRack, for app: String) -> String {
        var number = 1
        while presets[app]?["My Preset \(number)"] != nil { number += 1 }
        let name = "My Preset \(number)"
        presets[app, default: [:]][name] = rack
        persist()
        return name
    }

    public func delete(_ name: String, for app: String) {
        presets[app]?[name] = nil
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(presets) { defaults.set(data, forKey: Self.key) }
    }
}
