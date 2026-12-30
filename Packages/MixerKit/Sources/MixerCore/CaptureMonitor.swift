import Foundation

/// Core Audio reports no error when the recording permission is missing: the tap simply
/// delivers silence. This watches for that, and for taps that go stale after long idle.
public struct CaptureMonitor {
    public enum Action: Equatable { case none, rebuild }

    public private(set) var isVerified = false
    public private(set) var isBlocked = false

    private var silentSince: [String: TimeInterval] = [:]
    private var backoff: [String: TimeInterval] = [:]

    private let blockedAfter: TimeInterval
    private let staleAfter: TimeInterval

    public init(blockedAfter: TimeInterval = 8, staleAfter: TimeInterval = 20) {
        self.blockedAfter = blockedAfter
        self.staleAfter = staleAfter
    }

    public mutating func observe(app id: String, isPlaying: Bool, sessionRunning: Bool,
                                 heardSignal: Bool, canReportBlocked: Bool = true,
                                 now: TimeInterval) -> Action {
        if heardSignal {
            isVerified = true
            isBlocked = false
            silentSince[id] = nil
            backoff[id] = nil
            return .none
        }
        guard isPlaying && sessionRunning else {
            silentSince[id] = nil
            return .none
        }
        guard let start = silentSince[id] else {
            silentSince[id] = now
            return .none
        }
        if !isVerified {
            // The session is only listening here, so nothing is muted while we wait.
            if canReportBlocked && now - start >= blockedAfter { isBlocked = true }
            return .none
        }
        let wait = backoff[id] ?? staleAfter
        if now - start >= wait {
            silentSince[id] = now
            backoff[id] = min(wait * 2, 300)
            return .rebuild
        }
        return .none
    }

    public mutating func forget(app id: String) {
        silentSince[id] = nil
    }

    /// Drop proof of capture, for example after sleep or an audio server restart.
    public mutating func reset() {
        isVerified = false
        isBlocked = false
        silentSince = [:]
        backoff = [:]
    }
}
