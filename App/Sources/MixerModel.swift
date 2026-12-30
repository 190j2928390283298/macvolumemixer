import AppKit
import MixerCore
import MixerEngine
import Observation
import ServiceManagement
import os

/// UI state. All audio work happens in AudioMixerEngine.
@MainActor
@Observable
final class MixerModel {
    private(set) var snapshot = MixerSnapshot()
    private(set) var levels: [String: Float] = [:]
    private(set) var launchAtLogin = false
    private(set) var loginItemMessage: String?
    private(set) var testMessage: String?
    private(set) var isTesting = false

    var rememberVolumes: Bool {
        didSet { engine.setRememberVolumes(rememberVolumes) }
    }
    var autoDetect: Bool {
        didSet { engine.setAutoDetect(autoDetect) }
    }
    var startMinimised: Bool {
        didSet { UserDefaults.standard.set(startMinimised, forKey: "startMinimised") }
    }

    @ObservationIgnored var openMixer: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}

    @ObservationIgnored private let engine = AudioMixerEngine()
    /// Sliders being dragged keep their local value until released.
    @ObservationIgnored private var editing: Set<String> = []
    @ObservationIgnored private var visibleViews: Set<String> = []
    @ObservationIgnored private let log = Logger(subsystem: "com.volumemixer", category: "ui")

    static let masterID = "master.output"

    init() {
        let store = SettingsStore()
        rememberVolumes = store.rememberVolumes
        autoDetect = store.autoDetectApps
        startMinimised = UserDefaults.standard.bool(forKey: "startMinimised")
    }

    func start() {
        engine.onSnapshot = { [weak self] snapshot in
            MainActor.assumeIsolated { self?.apply(snapshot) }
        }
        engine.onLevels = { [weak self] levels in
            MainActor.assumeIsolated { self?.levels = levels }
        }
        refreshLoginItem()
        engine.start()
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
