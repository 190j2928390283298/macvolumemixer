import AppKit
import CoreAudio
import MixerCore
import os

/// The control plane. Every mutable property is confined to `queue`;
/// results are delivered to the callbacks on the main queue.
public final class AudioMixerEngine {
    public var onSnapshot: ((MixerSnapshot) -> Void)?
    public var onMeters: (([String: AppMeter]) -> Void)?

    private let queue = DispatchQueue(label: "com.volumemixer.engine", qos: .userInitiated)
    private let log = Logger(subsystem: "com.volumemixer", category: "engine")
    private let store: SettingsStore
    private let scanner = ProcessScanner()

    private var planner = SessionPlanner()
    private var monitor = CaptureMonitor()
    private var presence = PresenceTracker()

    private var sessions: [String: TapSession] = [:]
    private var failures: [String: (processIDs: Set<UInt32>, at: TimeInterval)] = [:]
    private var errorMessage: String?
    private var groups: [AppGroup] = []
    private var lastPublished: MixerSnapshot?

    private var timer: DispatchSourceTimer?
    private var systemListeners: [HALListener] = []
    private var deviceListeners: [HALListener] = []
    private var processListeners: [AudioObjectID: [HALListener]] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []

    private var device: AudioObjectID?
    private var deviceFormat = ""
    private var uiVisible = false
    private var visualsEnabled = true
    private var listenToAll = true
    private var tick = 0
    private var refreshScheduled = false
    private var isTesting = false
    private var isStopped = false

    public init(defaults: UserDefaults = .standard) {
        store = SettingsStore(defaults: defaults)
    }

    // MARK: - Lifecycle

    public func start() {
        queue.async { [self] in
            installSystemListeners()
            deviceChanged()
            startTimer()
            refresh()
        }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak self] _ in
                self?.queue.async { self?.sessions.removeAll() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
                self?.queue.asyncAfter(deadline: .now() + 1) { self?.rebuildEverything() }
            },
        ]
    }

    /// Releases every tap before returning, so all apps go back to normal.
    public func shutdown() {
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        queue.sync {
            isStopped = true
            timer?.cancel()
            timer = nil
            sessions.removeAll()
            systemListeners = []
            deviceListeners = []
            processListeners = [:]
        }
    }

    public func setUIVisible(_ visible: Bool) {
        queue.async { [self] in
            guard uiVisible != visible else { return }
            uiVisible = visible
            updateTimerRate()
            if visible { lastPublished = nil }
            refresh()
        }
    }

    /// `listenToAll` also taps untouched apps (without muting them) so their visualisers move.
    public func setVisuals(enabled: Bool, listenToAll: Bool) {
        queue.async { [self] in
            visualsEnabled = enabled
            self.listenToAll = listenToAll
            updateTimerRate()
            if !enabled { publishMeters(silent: true) }
            refresh()
        }
    }

    public func setEffects(_ rack: EffectRack, for id: String) {
        queue.async { [self] in
            store.setEffects(rack, for: id)
            sessions[id]?.setEffects(store.effects(for: id))
            failures[id] = nil
            scheduleRefresh()      // knobs send many changes a second
        }
    }

    public func resetEffects() {
        queue.async { [self] in
            store.resetAllEffects()
            sessions.removeAll()
            refresh()
        }
    }

    public func setRememberEffects(_ value: Bool) {
        queue.async { [self] in store.rememberEffects = value }
    }

    // MARK: - Commands

    public func setVolume(_ volume: Double, for id: String) {
        queue.async { [self] in
            store.update(id) { $0.volume = volume; $0.isMuted = false }
            sessions[id]?.setGain(store.setting(for: id).gain)
            refresh()
        }
    }

    public func setMuted(_ muted: Bool, for id: String) {
        queue.async { [self] in
            store.update(id) { $0.isMuted = muted }
            sessions[id]?.setGain(store.setting(for: id).gain)
            failures[id] = nil
            refresh()
        }
    }

    public func addApp(_ id: String) {
        queue.async { [self] in store.remember(app: id); refresh() }
    }

    public func resetVolumes() {
        queue.async { [self] in
            store.resetAllVolumes()
            sessions.removeAll()
            refresh()
        }
    }

    public func setRememberVolumes(_ value: Bool) {
        queue.async { [self] in store.rememberVolumes = value }
    }

    public func setAutoDetect(_ value: Bool) {
        queue.async { [self] in store.autoDetectApps = value; refresh() }
    }

    public func setMasterVolume(_ volume: Double) {
        queue.async { [self] in
            guard let device = self.device else { return }
            OutputDevices.setVolume(volume, of: device)
            if volume > 0 { OutputDevices.setMuted(false, of: device) }
            refresh()
        }
    }

    public func setMasterMuted(_ muted: Bool) {
        queue.async { [self] in
            guard let device = self.device else { return }
            OutputDevices.setMuted(muted, of: device)
            refresh()
        }
    }

    public func selectOutputDevice(_ id: UInt32) {
        queue.async { OutputDevices.select(id) }
    }

    public func retry() {
        queue.async { [self] in monitor.reset(); rebuildEverything() }
    }

    // MARK: - Listening

    private func installSystemListeners() {
        systemListeners = [
            HALListener(HAL.system, kAudioHardwarePropertyProcessObjectList, queue: queue) { [weak self] in
                self?.scheduleRefresh()
            },
            HALListener(HAL.system, kAudioHardwarePropertyDefaultOutputDevice, queue: queue) { [weak self] in
                self?.deviceChanged()
                self?.scheduleRefresh()
            },
            HALListener(HAL.system, kAudioHardwarePropertyDevices, queue: queue) { [weak self] in
                self?.scheduleRefresh()
            },
            HALListener(HAL.system, kAudioHardwarePropertyServiceRestarted, queue: queue) { [weak self] in
                self?.rebuildEverything()
            },
        ].compactMap { $0 }
    }

    private func deviceChanged() {
        sessions.removeAll()
        failures = [:]
        errorMessage = nil
        deviceListeners = []
        device = OutputDevices.defaultID()
        guard let device = self.device else { return }

        let changed: () -> Void = { [weak self] in self?.scheduleRefresh() }
        // Rebuild only on a real change: creating our own aggregate can fire these too.
        deviceFormat = Self.format(of: device)
        let reconfigured: () -> Void = { [weak self] in
            guard let self else { return }
            let current = Self.format(of: device)
            guard current != self.deviceFormat else { return }
            self.deviceFormat = current
            self.sessions.removeAll()
            self.scheduleRefresh()
        }
        deviceListeners = [
            HALListener(device, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput,
                        queue: queue, handler: changed),
            HALListener(device, kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput,
                        queue: queue, handler: reconfigured),
            HALListener(device, kAudioDevicePropertyNominalSampleRate, queue: queue, handler: reconfigured),
            HALListener(device, kAudioDevicePropertyDeviceIsAlive, queue: queue) { [weak self] in
                self?.deviceChanged()
                self?.scheduleRefresh()
            },
        ].compactMap { $0 }
    }

    private static func format(of device: AudioObjectID) -> String {
        let rate = HAL.value(device, kAudioDevicePropertyNominalSampleRate, initial: Float64(0)) ?? 0
        let source = HAL.value(device, kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput,
                               initial: UInt32(0)) ?? 0
        return "\(rate)/\(source)"
    }

    private func rebuildEverything() {
        guard !isStopped else { return }
        processListeners = [:]
        installSystemListeners()
        deviceChanged()
        refresh()
    }

    private func watch(processes: [AudioObjectID]) {
        let wanted = Set(processes)
        processListeners = processListeners.filter { wanted.contains($0.key) }
        for id in wanted where processListeners[id] == nil {
            // Both are observed: on some releases only one of them notifies.
            processListeners[id] = [kAudioProcessPropertyIsRunningOutput, kAudioProcessPropertyIsRunning]
                .compactMap { selector in
                    HALListener(id, selector, queue: queue) { [weak self] in self?.scheduleRefresh() }
                }
        }
    }

    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.refreshScheduled = false
            self?.refresh()
        }
    }

    private var metering: Bool { uiVisible && visualsEnabled }

    private func startTimer() {
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.tick += 1
            // Meters at 30 Hz while they can be seen; a rescan a few times a second.
            if self.metering { self.publishMeters(silent: false) }
            if self.tick % (self.metering ? 15 : 3) == 0 { self.refresh() }
        }
        timer = source
        updateTimerRate()
        source.resume()
    }

    private func updateTimerRate() {
        let interval = metering ? 1.0 / 30.0 : 0.1
        timer?.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(metering ? 4 : 20))
    }

    // MARK: - Reconciliation

    private func refresh() {
        guard !isStopped else { return }
        let now = ProcessInfo.processInfo.systemUptime
        groups = scanner.scan()
        watch(processes: groups.flatMap(\.processIDs))

        if store.autoDetectApps && !isTesting {
            groups.filter(\.isPlaying).forEach { store.remember(app: $0.identity.id) }
        }
        if !isTesting { apply(now: now) }
        publish(now: now)
    }

    private func apply(now: TimeInterval) {
        guard let device = self.device else { sessions.removeAll(); return }

        let plans = planner.plan(groups: groups, setting: { store.setting(for: $0) },
                                 effects: { store.effects(for: $0) },
                                 listenToAll: listenToAll && metering,
                                 captureVerified: monitor.isVerified,
                                 existing: Set(sessions.keys), now: now)

        for id in sessions.keys where plans[id] == nil {
            sessions[id] = nil
            monitor.forget(app: id)
        }

        failures = failures.filter { plans[$0.key] != nil }

        for (id, plan) in plans {
            let wanted = Set(plan.processIDs)
            var session = sessions[id]
            // A tap keeps working when processes exit; only new ones require a rebuild.
            if session == nil || session?.mode != plan.mode || !wanted.isSubset(of: session!.processIDs) {
                if let failed = failures[id], failed.processIDs == wanted, now - failed.at < 5 { continue }
                do {
                    session = try TapSession(processIDs: plan.processIDs, device: device, mode: plan.mode)
                } catch {
                    report(error, app: id, processes: wanted, affectsAudio: plan.changesAudio, now: now)
                    continue
                }
            }
            guard let session else { continue }
            session.setGain(plan.gain)
            session.setEffects(store.effects(for: id))
            do {
                try session.setRunning(plan.running)
                // Assigned after the new one is running, so the old one covers the gap.
                sessions[id] = session
                failures[id] = nil
            } catch {
                sessions[id] = nil
                report(error, app: id, processes: wanted, affectsAudio: plan.changesAudio, now: now)
            }
        }
        if failures.isEmpty { errorMessage = nil }

        for group in groups {
            let id = group.identity.id
            guard let session = sessions[id] else { continue }
            let action = monitor.observe(app: id, isPlaying: group.isPlaying, sessionRunning: session.isRunning,
                                         heardSignal: session.takeSignal(),
                                         canReportBlocked: plans[id]?.changesAudio == true, now: now)
            if action == .rebuild {
                log.notice("Rebuilding silent tap for \(id, privacy: .public)")
                sessions[id] = nil
            }
        }
    }

    private func report(_ error: Error, app id: String, processes: Set<UInt32>,
                        affectsAudio: Bool, now: TimeInterval) {
        let detail = (error as? TapError)?.description ?? error.localizedDescription
        log.error("Tap for \(id, privacy: .public) failed: \(detail, privacy: .public)")
        failures[id] = (processes, now)
        guard affectsAudio else { return }      // a missing visualiser is not worth a warning
        errorMessage = "Couldn't control one app (Core Audio error \(detail)). "
            + "If your output is a Multi-Output or Aggregate Device, choose a single device instead."
    }

    private func publishMeters(silent: Bool) {
        var meters: [String: AppMeter] = [:]
        if !silent && !isTesting {
            for (id, session) in sessions where session.isRunning {
                meters[id] = AppMeter(level: session.takePeak(), bands: session.spectrum(bands: AppMeter.bandCount))
            }
        }
        DispatchQueue.main.async { [weak self] in self?.onMeters?(meters) }
    }

    private func publish(now: TimeInterval) {
        var snapshot = MixerSnapshot()
        snapshot.isLoading = false

        let autoDetect = store.autoDetectApps
        for group in presence.visible(from: groups, now: now) {
            let setting = store.setting(for: group.identity.id)
            let app = MixerApp(id: group.identity.id, name: group.identity.name,
                               bundlePath: group.identity.bundlePath, volume: setting.volume,
                               isMuted: setting.isMuted, isPlaying: group.isPlaying,
                               effects: store.effects(for: group.identity.id))
            if autoDetect || store.knownApps.contains(app.id) {
                snapshot.apps.append(app)
            } else {
                snapshot.otherApps.append(app)
            }
        }

        snapshot.outputDevices = OutputDevices.all()
        snapshot.defaultOutputID = device
        if let device = self.device {
            snapshot.masterVolume = OutputDevices.volume(of: device)
            snapshot.masterMuted = OutputDevices.isMuted(device)
        }
        if monitor.isBlocked && !sessions.isEmpty {
            snapshot.captureStatus = .blocked
        } else if sessions.values.contains(where: { $0.mode == .control }) {
            snapshot.captureStatus = .active
        } else if !sessions.isEmpty && !monitor.isVerified {
            snapshot.captureStatus = .verifying
        }
        snapshot.errorMessage = errorMessage

        guard snapshot != lastPublished else { return }
        lastPublished = snapshot
        DispatchQueue.main.async { [weak self] in self?.onSnapshot?(snapshot) }
    }

    // MARK: - Diagnostics

    public func diagnostics(completion: @escaping (String) -> Void) {
        queue.async { [self] in
            let version = ProcessInfo.processInfo.operatingSystemVersionString
            let output = OutputDevices.all().first { $0.id == device }?.name ?? "none"
            var lines = [
                "macOS: \(version)",
                "Output device: \(output)",
                "Audio processes: \(scanner.processCount)",
                "Capture proven this launch: \(monitor.isVerified)",
                "Capture blocked: \(monitor.isBlocked)",
                "Last error: \(errorMessage ?? "none")",
            ]
            for (id, session) in sessions.sorted(by: { $0.key < $1.key }) {
                lines.append("Session \(id): \(session.mode), running \(session.isRunning)")
            }
            let text = lines.joined(separator: "\n")
            DispatchQueue.main.async { completion(text) }
        }
    }

    /// Plays a tone from a separate process (afplay) and controls it exactly like any other app:
    /// two seconds at full level, then two seconds much quieter.
    public func runAudioTest(completion: @escaping (String) -> Void) {
        queue.async { [self] in
            guard !isTesting else { return }
            isTesting = true
            sessions.removeAll()
            let finish: (String) -> Void = { [weak self] message in
                self?.isTesting = false
                DispatchQueue.main.async { completion(message) }
            }
            do {
                let tone = try ToneFile.write(seconds: 6)
                let player = Process()
                player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
                player.arguments = [tone.path]
                try player.run()
                waitForProcess(pid: player.processIdentifier, attempts: 40) { [self] object in
                    guard let object, let device = self.device else {
                        player.terminate()
                        finish("Test failed: the test player never appeared in Core Audio.")
                        return
                    }
                    runTest(object: object, device: device, player: player, finish: finish)
                }
            } catch {
                finish("Test could not start: \(error.localizedDescription)")
            }
        }
    }

    private func waitForProcess(pid: pid_t, attempts: Int, completion: @escaping (AudioObjectID?) -> Void) {
        let match = HAL.objects(HAL.system, kAudioHardwarePropertyProcessObjectList).first {
            HAL.value($0, kAudioProcessPropertyPID, initial: pid_t(-1)) == pid
        }
        if let match { completion(match); return }
        guard attempts > 0 else { completion(nil); return }
        queue.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.waitForProcess(pid: pid, attempts: attempts - 1, completion: completion)
        }
    }

    private func runTest(object: AudioObjectID, device: AudioObjectID, player: Process,
                         finish: @escaping (String) -> Void) {
        do {
            let session = try TapSession(processIDs: [object], device: device, mode: .control)
            session.setGain(1)
            try session.setRunning(true)
            queue.asyncAfter(deadline: .now() + 2) { [self] in
                let loud = session.takePeak()
                session.setGain(0.15)
                queue.asyncAfter(deadline: .now() + 0.3) { _ = session.takePeak() }
                queue.asyncAfter(deadline: .now() + 2) {
                    let quiet = session.takePeak()
                    try? session.setRunning(false)
                    player.terminate()
                    if loud > 0.01 && quiet < loud * 0.5 {
                        finish("Capture works. You should have heard a tone that became much quieter halfway. "
                               + String(format: "(levels %.3f then %.3f)", loud, quiet))
                    } else {
                        finish("No audio was captured. If macOS just asked for permission, allow it and run "
                               + "the test again. Otherwise check Privacy & Security. "
                               + String(format: "(levels %.3f then %.3f)", loud, quiet))
                    }
                }
            }
        } catch {
            player.terminate()
            finish("Couldn't create a tap: Core Audio error \((error as? TapError)?.description ?? "unknown").")
        }
    }
}
