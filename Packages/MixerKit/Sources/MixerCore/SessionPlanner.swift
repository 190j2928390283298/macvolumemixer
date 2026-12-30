import Foundation

public enum CaptureMode: Equatable, Sendable {
    /// Listen only; the app's own output is untouched.
    case probe
    /// Mute the app's own output and replay it with effects and volume applied.
    case control
}

public struct SessionPlan: Equatable, Sendable {
    public var processIDs: [UInt32]
    public var mode: CaptureMode
    public var running: Bool
    public var gain: Float
    /// False for sessions that only exist to feed the visualisers.
    public var changesAudio: Bool
}

/// Decides which apps need a tap session. All times are seconds from a monotonic clock.
public struct SessionPlanner {
    /// IO stops after this long without playback so the Mac can sleep.
    public var idleTimeout: TimeInterval
    /// Sessions outlive a return to "untouched" by this long, so dragging never rebuilds
    /// and reverb tails can ring out.
    public var releaseGrace: TimeInterval

    private var lastPlayed: [String: TimeInterval] = [:]
    private var lastAdjusted: [String: TimeInterval] = [:]

    public init(idleTimeout: TimeInterval = 60, releaseGrace: TimeInterval = 5) {
        self.idleTimeout = idleTimeout
        self.releaseGrace = releaseGrace
    }

    public mutating func plan(groups: [AppGroup],
                              setting: (String) -> AppVolumeSetting,
                              effects: (String) -> EffectRack = { _ in EffectRack() },
                              listenToAll: Bool = false,
                              captureVerified: Bool,
                              existing: Set<String>,
                              now: TimeInterval) -> [String: SessionPlan] {
        var plans: [String: SessionPlan] = [:]
        for group in groups {
            let id = group.identity.id
            let value = setting(id)
            let changes = !value.isDefault || effects(id).isActive
            if group.isPlaying { lastPlayed[id] = now }
            if changes { lastAdjusted[id] = now }

            let inGrace = existing.contains(id) && lastAdjusted[id].map { now - $0 < releaseGrace } == true
            let wantsControl = changes || inGrace
            let recentlyPlayed = lastPlayed[id].map { now - $0 < idleTimeout } == true
            guard wantsControl || (listenToAll && recentlyPlayed) else { continue }

            // Before capture is proven there is nothing to learn from a silent app.
            if !captureVerified && !recentlyPlayed { continue }

            plans[id] = SessionPlan(processIDs: group.processIDs,
                                    mode: wantsControl && captureVerified ? .control : .probe,
                                    running: group.isPlaying || recentlyPlayed,
                                    gain: value.gain,
                                    changesAudio: wantsControl)
        }
        return plans
    }
}
