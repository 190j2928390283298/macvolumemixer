import Foundation

/// Keeps an app listed for a few seconds after it goes quiet, so rows do not flicker.
public struct PresenceTracker {
    public var linger: TimeInterval
    private var recent: [String: (group: AppGroup, lastPlayed: TimeInterval)] = [:]

    public init(linger: TimeInterval = 5) {
        self.linger = linger
    }

    public mutating func visible(from groups: [AppGroup], now: TimeInterval) -> [AppGroup] {
        for group in groups {
            if group.isPlaying {
                recent[group.identity.id] = (group, now)
            } else if let entry = recent[group.identity.id] {
                recent[group.identity.id] = (group, entry.lastPlayed)
            }
        }
        let live = Dictionary(uniqueKeysWithValues: groups.map { ($0.identity.id, $0) })
        recent = recent.filter { now - $0.value.lastPlayed < linger }
        return recent
            .map { id, entry in
                live[id] ?? AppGroup(identity: entry.group.identity, processIDs: [], isPlaying: false)
            }
            .sorted {
                let order = $0.identity.name.localizedCaseInsensitiveCompare($1.identity.name)
                return order == .orderedSame ? $0.identity.id < $1.identity.id : order == .orderedAscending
            }
    }
}
