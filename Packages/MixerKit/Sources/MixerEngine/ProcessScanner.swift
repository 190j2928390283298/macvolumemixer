import AppKit
import CoreAudio
import MixerCore
import RealtimeAudio

/// Lists the processes Core Audio knows about and works out which app owns each.
final class ProcessScanner {
    private struct Entry {
        var pid: pid_t
        var bundleID: String
        var path: String
        var name: String?
        var identity: AppIdentity?
    }

    private var cache: [AudioObjectID: Entry] = [:]
    private let ownPID = getpid()
    private let resolver = AppIdentityResolver(
        bundleInfo: { path in
            guard let bundle = Bundle(path: path) else { return nil }
            var name = FileManager.default.displayName(atPath: path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            return AppIdentityResolver.BundleInfo(bundleID: bundle.bundleIdentifier, name: name)
        },
        runningAppPath: { name in
            NSWorkspace.shared.runningApplications
                .first { $0.localizedName == name && $0.bundleURL != nil }?
                .bundleURL?.path
        })

    var processCount: Int { cache.count }

    func scan() -> [AppGroup] {
        let ids = HAL.objects(HAL.system, kAudioHardwarePropertyProcessObjectList)
        var snapshots: [ProcessSnapshot] = []
        var identities: [AudioObjectID: AppIdentity] = [:]
        var next: [AudioObjectID: Entry] = [:]

        for id in ids {
            guard let pid = HAL.value(id, kAudioProcessPropertyPID, initial: pid_t(-1)),
                  pid > 0, pid != ownPID else { continue }
            var entry: Entry
            if let cached = cache[id], cached.pid == pid {
                entry = cached
            } else {
                entry = Entry(pid: pid,
                              bundleID: HAL.string(id, kAudioProcessPropertyBundleID) ?? "",
                              path: Self.path(of: pid),
                              name: NSRunningApplication(processIdentifier: pid)?.localizedName,
                              identity: nil)
            }
            if entry.path.hasSuffix("/coreaudiod") { continue }

            let playing = (HAL.value(id, kAudioProcessPropertyIsRunningOutput, initial: UInt32(0)) ?? 0) != 0
            let snapshot = ProcessSnapshot(objectID: id, pid: pid, bundleID: entry.bundleID,
                                           executablePath: entry.path, localizedName: entry.name,
                                           isRunningOutput: playing)
            let identity = entry.identity ?? resolver.identity(for: snapshot)
            entry.identity = identity
            identities[id] = identity
            next[id] = entry
            snapshots.append(snapshot)
        }
        cache = next
        return AppIdentityResolver.group(snapshots) { identities[$0.objectID]! }
    }

    static func path(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        let size = UInt32(buffer.count)
        let length = mx_process_path(pid, &buffer, size)
        return length > 0 ? String(cString: buffer) : ""
    }
}
