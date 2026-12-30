import XCTest
@testable import MixerCore

final class MixerCoreTests: XCTestCase {
    private func group(_ id: String, playing: Bool, processes: [UInt32] = [1]) -> AppGroup {
        AppGroup(identity: AppIdentity(id: id, name: id), processIDs: processes, isPlaying: playing)
    }

    private func store(_ suite: String) -> (UserDefaults, SettingsStore) {
        let defaults = UserDefaults(suiteName: suite)!
        return (defaults, SettingsStore(defaults: defaults))
    }

    func testGain() {
        XCTAssertEqual(AppVolumeSetting().gain, 1)
        XCTAssertEqual(AppVolumeSetting(volume: 0.5).gain, 0.25)
        XCTAssertEqual(AppVolumeSetting(volume: 0.5, isMuted: true).gain, 0)
        XCTAssertEqual(AppVolumeSetting(volume: 7).volume, 1)
    }

    func testSettingsSurviveRestart() {
        let suite = "test.\(UUID().uuidString)"
        let (defaults, first) = store(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        first.update("music") { $0.volume = 0.3; $0.isMuted = true }
        let second = SettingsStore(defaults: defaults)
        XCTAssertEqual(second.setting(for: "music"), AppVolumeSetting(volume: 0.3, isMuted: true))
        XCTAssertTrue(second.setting(for: "other").isDefault)
        second.resetAllVolumes()
        XCTAssertTrue(SettingsStore(defaults: defaults).setting(for: "music").isDefault)
    }

    func testForgetWhenRememberIsOff() {
        let suite = "test.\(UUID().uuidString)"
        let (defaults, first) = store(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        first.rememberVolumes = false
        first.update("music") { $0.volume = 0.3 }
        XCTAssertEqual(first.setting(for: "music").volume, 0.3)
        XCTAssertTrue(SettingsStore(defaults: defaults).setting(for: "music").isDefault)
    }

    func testHelpersMapToOutermostApp() {
        XCTAssertEqual(
            AppIdentityResolver.outermostAppBundle(
                in: "/Applications/Google Chrome.app/Contents/Frameworks/H.app/Contents/MacOS/H"),
            "/Applications/Google Chrome.app")
        XCTAssertNil(AppIdentityResolver.outermostAppBundle(in: "/usr/bin/afplay"))
        XCTAssertEqual(AppIdentityResolver.webKitHostName(from: "Safari Graphics and Media"), "Safari")
        XCTAssertNil(AppIdentityResolver.webKitHostName(from: "Safari"))
    }

    func testSafariAudioIsAttributedToSafari() {
        let resolver = AppIdentityResolver(
            bundleInfo: { _ in AppIdentityResolver.BundleInfo(bundleID: "com.apple.Safari", name: "Safari") },
            runningAppPath: { $0 == "Safari" ? "/Applications/Safari.app" : nil })
        let process = ProcessSnapshot(objectID: 5, pid: 10, bundleID: "com.apple.WebKit.GPU",
                                      executablePath: "/System/x/com.apple.WebKit.GPU",
                                      localizedName: "Safari Graphics and Media", isRunningOutput: true)
        XCTAssertEqual(resolver.identity(for: process).id, "com.apple.Safari")
    }

    func testDefaultVolumeIsNeverTapped() {
        var planner = SessionPlanner()
        let plans = planner.plan(groups: [group("a", playing: true)], setting: { _ in AppVolumeSetting() },
                                 captureVerified: true, existing: [], now: 0)
        XCTAssertTrue(plans.isEmpty)
    }

    func testNothingIsMutedBeforeCaptureIsProven() {
        var planner = SessionPlanner()
        let muted: (String) -> AppVolumeSetting = { _ in AppVolumeSetting(volume: 1, isMuted: true) }
        let before = planner.plan(groups: [group("a", playing: true)], setting: muted,
                                  captureVerified: false, existing: [], now: 0)
        XCTAssertEqual(before["a"]?.mode, .probe)
        let after = planner.plan(groups: [group("a", playing: true)], setting: muted,
                                 captureVerified: true, existing: ["a"], now: 1)
        XCTAssertEqual(after["a"]?.mode, .control)
        XCTAssertEqual(after["a"]?.gain, 0)
    }

    func testIdleSessionStopsButStaysReady() {
        var planner = SessionPlanner(idleTimeout: 60)
        let half: (String) -> AppVolumeSetting = { _ in AppVolumeSetting(volume: 0.5) }
        _ = planner.plan(groups: [group("a", playing: true)], setting: half,
                         captureVerified: true, existing: [], now: 0)
        let soon = planner.plan(groups: [group("a", playing: false)], setting: half,
                                captureVerified: true, existing: ["a"], now: 30)
        XCTAssertEqual(soon["a"]?.running, true)
        let later = planner.plan(groups: [group("a", playing: false)], setting: half,
                                 captureVerified: true, existing: ["a"], now: 90)
        XCTAssertEqual(later["a"]?.running, false)
    }

    func testReturningToFullVolumeReleasesAfterGrace() {
        var planner = SessionPlanner(releaseGrace: 5)
        let groups = [group("a", playing: true)]
        _ = planner.plan(groups: groups, setting: { _ in AppVolumeSetting(volume: 0.5) },
                         captureVerified: true, existing: [], now: 0)
        let full: (String) -> AppVolumeSetting = { _ in AppVolumeSetting() }
        XCTAssertNotNil(planner.plan(groups: groups, setting: full, captureVerified: true,
                                     existing: ["a"], now: 2)["a"])
        XCTAssertNil(planner.plan(groups: groups, setting: full, captureVerified: true,
                                  existing: ["a"], now: 10)["a"])
    }

    func testSilentCaptureIsReportedThenCleared() {
        var monitor = CaptureMonitor(blockedAfter: 8, staleAfter: 20)
        for t in 0...9 {
            _ = monitor.observe(app: "a", isPlaying: true, sessionRunning: true,
                                heardSignal: false, now: Double(t))
        }
        XCTAssertTrue(monitor.isBlocked)
        XCTAssertFalse(monitor.isVerified)
        _ = monitor.observe(app: "a", isPlaying: true, sessionRunning: true, heardSignal: true, now: 10)
        XCTAssertTrue(monitor.isVerified)
        XCTAssertFalse(monitor.isBlocked)
    }

    func testStaleTapIsRebuiltWithBackoff() {
        var monitor = CaptureMonitor(blockedAfter: 8, staleAfter: 20)
        _ = monitor.observe(app: "a", isPlaying: true, sessionRunning: true, heardSignal: true, now: 0)
        var rebuilds: [Int] = []
        for t in 1...70 {
            let action = monitor.observe(app: "a", isPlaying: true, sessionRunning: true,
                                         heardSignal: false, now: Double(t))
            if action == .rebuild { rebuilds.append(t) }
        }
        XCTAssertEqual(rebuilds, [21, 61])
    }

    func testRowsLingerBriefly() {
        var presence = PresenceTracker(linger: 5)
        XCTAssertEqual(presence.visible(from: [group("a", playing: true)], now: 0).count, 1)
        XCTAssertEqual(presence.visible(from: [group("a", playing: false)], now: 3).count, 1)
        XCTAssertEqual(presence.visible(from: [], now: 4).count, 1)
        XCTAssertEqual(presence.visible(from: [], now: 6).count, 0)
    }

    func testEffectsAloneNeedControl() {
        var planner = SessionPlanner()
        var rack = EffectRack()
        rack.reverb.enabled = true
        let plans = planner.plan(groups: [group("music", playing: true), group("browser", playing: true, processes: [2])],
                                 setting: { _ in AppVolumeSetting() },
                                 effects: { $0 == "music" ? rack : EffectRack() },
                                 captureVerified: true, existing: [], now: 0)
        XCTAssertEqual(plans["music"]?.mode, .control)
        XCTAssertNil(plans["browser"])                       // isolation: the other app is untouched
    }

    func testListeningSessionsNeverMute() {
        var planner = SessionPlanner()
        let plans = planner.plan(groups: [group("music", playing: true)],
                                 setting: { _ in AppVolumeSetting() }, listenToAll: true,
                                 captureVerified: true, existing: [], now: 0)
        XCTAssertEqual(plans["music"]?.mode, .probe)
        XCTAssertEqual(plans["music"]?.changesAudio, false)
    }

    func testBypassedRackIsInactive() {
        var rack = EffectRack()
        rack.delay.enabled = true
        XCTAssertTrue(rack.isActive)
        rack.bypass = true
        XCTAssertFalse(rack.isActive)
    }

    func testReorderKeepsEveryEffect() {
        var rack = EffectRack()
        rack.move(.distortion, by: -3)
        XCTAssertEqual(rack.order, [.distortion, .eq, .reverb, .delay])
        rack.move(.distortion, by: -1)
        XCTAssertEqual(rack.order.first, .distortion)
        rack.order = [.delay, .delay]
        rack.normaliseOrder()
        XCTAssertEqual(Set(rack.order), Set(EffectKind.allCases))
        XCTAssertEqual(rack.order.count, 4)
    }

    func testTempoSync() {
        var delay = DelaySettings()
        delay.synced = true
        delay.bpm = 120
        delay.division = .quarter
        XCTAssertEqual(delay.effectiveTime, 500)
    }

    func testEffectsPersistPerApp() {
        let suite = "test.\(UUID().uuidString)"
        let (defaults, first) = store(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        var rack = EffectRack()
        rack.eq = EQSettings.presets[1].value
        first.setEffects(rack, for: "music")
        let second = SettingsStore(defaults: defaults)
        XCTAssertEqual(second.effects(for: "music"), rack)
        XCTAssertEqual(second.effects(for: "browser"), EffectRack())

        let presets = PresetStore(defaults: defaults)
        let name = presets.save(rack, for: "music")
        XCTAssertEqual(PresetStore(defaults: defaults).preset(name, for: "music"), rack)
        XCTAssertNil(presets.preset(name, for: "browser"))
    }
}
