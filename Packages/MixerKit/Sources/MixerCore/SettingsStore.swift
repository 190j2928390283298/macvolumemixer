import Foundation

/// Persists per-app volumes. Not thread safe: owned by the engine queue.
public final class SettingsStore {
    private enum Key {
        static let settings = "appSettings"
        static let known = "knownApps"
        static let remember = "rememberVolumes"
        static let autoDetect = "autoDetectApps"
        static let effects = "appEffects"
        static let rememberEffects = "rememberEffects"
    }

    private let defaults: UserDefaults
    private var settings: [String: AppVolumeSetting] = [:]
    private var racks: [String: EffectRack] = [:]
    public private(set) var knownApps: Set<String>

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [Key.remember: true, Key.autoDetect: true, Key.rememberEffects: true])
        knownApps = Set(defaults.stringArray(forKey: Key.known) ?? [])
        if defaults.bool(forKey: Key.remember), let data = defaults.data(forKey: Key.settings),
           let decoded = try? JSONDecoder().decode([String: AppVolumeSetting].self, from: data) {
            settings = decoded
        }
        if defaults.bool(forKey: Key.rememberEffects), let data = defaults.data(forKey: Key.effects),
           let decoded = try? JSONDecoder().decode([String: EffectRack].self, from: data) {
            racks = decoded.mapValues { rack in
                var rack = rack
                rack.normaliseOrder()
                return rack
            }
        }
    }

    public var rememberEffects: Bool {
        get { defaults.bool(forKey: Key.rememberEffects) }
        set {
            defaults.set(newValue, forKey: Key.rememberEffects)
            if newValue { saveEffects() } else { defaults.removeObject(forKey: Key.effects) }
        }
    }

    public func effects(for id: String) -> EffectRack {
        racks[id] ?? EffectRack()
    }

    public func setEffects(_ rack: EffectRack, for id: String) {
        racks[id] = rack == EffectRack() ? nil : rack
        saveEffects()
    }

    public func resetAllEffects() {
        racks = [:]
        saveEffects()
    }

    private func saveEffects() {
        guard rememberEffects, let data = try? JSONEncoder().encode(racks) else { return }
        defaults.set(data, forKey: Key.effects)
    }

    public var rememberVolumes: Bool {
        get { defaults.bool(forKey: Key.remember) }
        set {
            defaults.set(newValue, forKey: Key.remember)
            if newValue { save() } else { defaults.removeObject(forKey: Key.settings) }
        }
    }

    public var autoDetectApps: Bool {
        get { defaults.bool(forKey: Key.autoDetect) }
        set { defaults.set(newValue, forKey: Key.autoDetect) }
    }

    public func setting(for id: String) -> AppVolumeSetting {
        settings[id] ?? AppVolumeSetting()
    }

    public func update(_ id: String, _ change: (inout AppVolumeSetting) -> Void) {
        var value = setting(for: id)
        change(&value)
        value = AppVolumeSetting(volume: value.volume, isMuted: value.isMuted)
        settings[id] = value.isDefault ? nil : value
        save()
    }

    public func remember(app id: String) {
        guard knownApps.insert(id).inserted else { return }
        defaults.set(knownApps.sorted(), forKey: Key.known)
    }

    public func resetAllVolumes() {
        settings = [:]
        save()
    }

    private func save() {
        guard rememberVolumes, let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Key.settings)
    }
}
