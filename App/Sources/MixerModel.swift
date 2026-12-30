import AppKit
import MixerCore
import MixerEngine
import Observation
import ServiceManagement
import os

/// Live levels, kept apart from the rest of the state so only animated views redraw.
@MainActor
@Observable
final class MeterModel {
    private(set) var apps: [String: AppMeter] = [:]
    private(set) var level: Float = 0
    private(set) var bands = [Float](repeating: 0, count: AppMeter.bandCount)

    /// Fast attack, gentle fall, like a hardware meter.
    func update(_ new: [String: AppMeter]) {
        var next: [String: AppMeter] = [:]
        for (id, meter) in new {
            var value = meter
            if let old = apps[id] {
                value.level = max(meter.level, old.level * 0.82)
                value.bands = zip(meter.bands, old.bands).map { max($0, $1 * 0.82) }
            }
            if value.level < 0.001 { value.level = 0 }
            value.bands = value.bands.map { $0 < 0.01 ? 0 : $0 }
            next[id] = value
        }
        guard next != apps else { return }      // silence costs no redraws
        apps = next
        level = next.values.map(\.level).max() ?? 0
        bands = next.values.reduce(into: [Float](repeating: 0, count: AppMeter.bandCount)) { total, meter in
            total = zip(total, meter.bands).map { max($0, $1) }
        }
    }

    func meter(_ id: String) -> AppMeter { apps[id] ?? AppMeter() }
}

/// UI state. All audio work happens in AudioMixerEngine.
@MainActor
@Observable
final class MixerModel {
    private(set) var snapshot = MixerSnapshot()
    /// Effect racks edited this session; the engine's copy is used until then.
    private(set) var racks: [String: EffectRack] = [:]
    /// The app whose effects rack is on screen.
    var openEffects: String?
    private(set) var presetRevision = 0

    let visual: VisualSettings
    let backdrop = BackdropStore()
    let motion: WindowMotion
    let meters = MeterModel()
    @ObservationIgnored let mixerMenus = MenuHost()
    @ObservationIgnored let menuBarMenus = MenuHost()
    @ObservationIgnored let settingsMenus = MenuHost()
    @ObservationIgnored private let presets = PresetStore()
    @ObservationIgnored private var sentVisuals: (Bool, Bool)?
    @ObservationIgnored private var remembered: [String: MixerApp] = [:]
    private(set) var launchAtLogin = false
    private(set) var loginItemMessage: String?
    private(set) var testMessage: String?
    private(set) var isTesting = false

    var rememberVolumes: Bool {
        didSet { engine.setRememberVolumes(rememberVolumes) }
    }
    var rememberEffects: Bool {
        didSet { engine.setRememberEffects(rememberEffects) }
    }
    var autoDetect: Bool {
        didSet { engine.setAutoDetect(autoDetect) }
    }
    var startMinimised: Bool {
        didSet { UserDefaults.standard.set(startMinimised, forKey: "startMinimised") }
    }

    @ObservationIgnored var openMixer: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var closeMixer: () -> Void = {}
    @ObservationIgnored var minimiseMixer: () -> Void = {}

    @ObservationIgnored private let engine = AudioMixerEngine()
    /// Sliders being dragged keep their local value until released.
    @ObservationIgnored private var editing: Set<String> = []
    @ObservationIgnored private var visibleViews: Set<String> = []
    @ObservationIgnored private let log = Logger(subsystem: "com.volumemixer", category: "ui")

    static let masterID = "master.output"

    init() {
        let store = SettingsStore()
        let visual = VisualSettings()
        self.visual = visual
        motion = WindowMotion(settings: visual)
        rememberVolumes = store.rememberVolumes
        rememberEffects = store.rememberEffects
        autoDetect = store.autoDetectApps
        startMinimised = UserDefaults.standard.bool(forKey: "startMinimised")
    }

    func start() {
        engine.onSnapshot = { [weak self] snapshot in
            MainActor.assumeIsolated { self?.apply(snapshot) }
        }
        engine.onMeters = { [weak self] new in
            MainActor.assumeIsolated { self?.meters.update(new) }
        }
        visual.onChange = { [weak self] in self?.applyVisualSettings() }
        motion.isBusy = { [weak self] in self?.mixerMenus.menu != nil }
        Sparks.enabled = { [weak self] in
            guard let visual = self?.visual, visual.showSparks else { return 0 }
            return visual.motionAmount
        }
        refreshLoginItem()
        engine.start()
        applyVisualSettings()
    }

    func shutdown() {
        engine.shutdown()
    }

    private func apply(_ new: MixerSnapshot) {
        var merged = new
        for index in merged.apps.indices where editing.contains(merged.apps[index].id) {
            if let current = snapshot.apps.first(where: { $0.id == merged.apps[index].id }) {
                merged.apps[index].volume = current.volume
            }
        }
        if editing.contains(Self.masterID) { merged.masterVolume = snapshot.masterVolume }
        for app in merged.apps { remembered[app.id] = app }
        snapshot = merged
    }

    func setViewVisible(_ name: String, _ visible: Bool) {
        if visible { visibleViews.insert(name) } else { visibleViews.remove(name) }
        engine.setUIVisible(!visibleViews.isEmpty)
    }

    func setEditing(_ id: String, _ isEditing: Bool) {
        if isEditing { editing.insert(id) } else { editing.remove(id) }
    }

    func setVolume(_ volume: Double, for id: String) {
        if let index = snapshot.apps.firstIndex(where: { $0.id == id }) {
            snapshot.apps[index].volume = volume
            snapshot.apps[index].isMuted = false
        }
        engine.setVolume(volume, for: id)
    }

    func toggleMute(_ app: MixerApp) {
        if let index = snapshot.apps.firstIndex(where: { $0.id == app.id }) {
            snapshot.apps[index].isMuted = !app.isMuted
        }
        engine.setMuted(!app.isMuted, for: app.id)
    }

    func setMasterVolume(_ volume: Double) {
        snapshot.masterVolume = volume
        engine.setMasterVolume(volume)
    }

    func toggleMasterMute() {
        engine.setMasterMuted(!(snapshot.masterMuted ?? false))
    }

    func selectOutput(_ id: UInt32) { engine.selectOutputDevice(id) }
    func addApp(_ id: String) { engine.addApp(id) }
    func resetVolumes() { engine.resetVolumes() }
    func retryCapture() { engine.retry() }

    // MARK: - Looks

    var skin: Skin { Skin.named(visual.skinID) }

    func cycleSkin() {
        let ids = Skin.allIDs
        let index = ids.firstIndex(of: visual.skinID) ?? 0
        visual.skinID = ids[(index + 1) % ids.count]
    }

    /// Keeps an open effects rack on screen after its app goes quiet.
    func lastSeen(_ id: String) -> MixerApp? {
        remembered[id]
    }

    private func applyVisualSettings() {
        let wanted = (visual.visualisers, visual.listenToAll)
        if sentVisuals == nil || sentVisuals! != wanted {
            sentVisuals = wanted
            engine.setVisuals(enabled: wanted.0, listenToAll: wanted.1)
        }
        motion.settingsChanged()
    }

    func chooseBackground() {
        if backdrop.choose() { visual.background = .custom }
    }

    func restoreDefaultBackground() {
        backdrop.remove()
        visual.background = .skin
        visual.backgroundX = 0
        visual.backgroundY = 0
        visual.backgroundDim = 0
    }

    // MARK: - Effects

    func rack(for app: MixerApp) -> EffectRack {
        racks[app.id] ?? app.effects
    }

    func updateRack(_ app: MixerApp, _ change: (inout EffectRack) -> Void) {
        var rack = rack(for: app)
        change(&rack)
        racks[app.id] = rack
        engine.setEffects(rack, for: app.id)
    }

    func resetAllEffects() {
        racks = [:]
        remembered = [:]
        openEffects = nil
        for index in snapshot.apps.indices { snapshot.apps[index].effects = EffectRack() }
        engine.resetEffects()
    }

    func presetNames(for app: MixerApp) -> [String] {
        _ = presetRevision      // so menus and labels update after saving or deleting
        return presets.names(for: app.id)
    }

    func savePreset(for app: MixerApp) -> String {
        let name = presets.save(rack(for: app), for: app.id)
        presetRevision += 1
        return name
    }

    func rackPreset(_ name: String, for app: MixerApp) -> EffectRack? {
        presets.preset(name, for: app.id)
    }

    func recallPreset(_ name: String, for app: MixerApp) {
        guard let saved = presets.preset(name, for: app.id) else { return }
        updateRack(app) { $0 = saved }
    }

    func deletePreset(_ name: String, for app: MixerApp) {
        presets.delete(name, for: app.id)
        presetRevision += 1
    }

    func runAudioTest() {
        isTesting = true
        testMessage = "Playing a test tone…"
        engine.runAudioTest { [weak self] message in
            MainActor.assumeIsolated {
                self?.testMessage = message
                self?.isTesting = false
            }
        }
    }

    func copyDiagnostics() {
        let result = testMessage
        engine.diagnostics { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text + "\nAudio test: \(result ?? "not run")", forType: .string)
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Launch at login

    func refreshLoginItem() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled
        loginItemMessage = status == .requiresApproval
            ? "Allow Volume Mixer in System Settings › General › Login Items."
            : nil
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLoginItem()
        } catch {
            log.error("Login item change failed: \(error.localizedDescription, privacy: .public)")
            refreshLoginItem()
            loginItemMessage = "Couldn't change the login item: \(error.localizedDescription)"
        }
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
