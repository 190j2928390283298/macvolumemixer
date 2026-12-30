import Foundation

/// Maps audio processes (often anonymous helpers) to the app the user recognises.
public struct AppIdentityResolver {
    public struct BundleInfo: Equatable {
        public var bundleID: String?
        public var name: String
        public init(bundleID: String?, name: String) {
            self.bundleID = bundleID
            self.name = name
        }
    }

    /// Reads identifier and display name of an .app bundle.
    public var bundleInfo: (_ appPath: String) -> BundleInfo?
    /// Finds the .app path of a running application by its visible name.
    public var runningAppPath: (_ localizedName: String) -> String?

    public init(bundleInfo: @escaping (String) -> BundleInfo?,
                runningAppPath: @escaping (String) -> String?) {
        self.bundleInfo = bundleInfo
        self.runningAppPath = runningAppPath
    }

    /// "/A/Chrome.app/Contents/Frameworks/x/Helper.app/Contents/MacOS/Helper" -> "/A/Chrome.app"
    public static func outermostAppBundle(in path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    /// Safari and WebKit apps play audio from a shared XPC service named "<App> Graphics and Media".
    public static func webKitHostName(from processName: String) -> String? {
        let suffix = " Graphics and Media"
        guard processName.hasSuffix(suffix), processName.count > suffix.count else { return nil }
        return String(processName.dropLast(suffix.count))
    }

    public func identity(for process: ProcessSnapshot) -> AppIdentity {
        let executable = (process.executablePath as NSString).lastPathComponent

        if process.bundleID == "com.apple.WebKit.GPU" {
            if let name = process.localizedName, let host = Self.webKitHostName(from: name) {
                if let path = runningAppPath(host), let info = bundleInfo(path) {
                    return AppIdentity(id: info.bundleID ?? path, name: info.name, bundlePath: path)
                }
                return AppIdentity(id: "webkit." + host, name: host)
            }
            return AppIdentity(id: "com.apple.WebKit.GPU", name: "Web Content")
        }

        if executable == "systemsoundserverd" || process.bundleID.contains("systemsoundserver") {
            return AppIdentity(id: "system.sounds", name: "System Sounds")
        }
        if executable == "avconferenced" {
            return AppIdentity(id: "system.calls", name: "FaceTime and Calls")
        }

        if let appPath = Self.outermostAppBundle(in: process.executablePath),
           let info = bundleInfo(appPath) {
            return AppIdentity(id: info.bundleID ?? appPath, name: info.name, bundlePath: appPath)
        }

        let name = process.localizedName
            ?? (executable.isEmpty ? (process.bundleID.isEmpty ? "Process \(process.pid)" : process.bundleID) : executable)
        let id = !process.bundleID.isEmpty ? process.bundleID
            : (!process.executablePath.isEmpty ? process.executablePath : name)
        return AppIdentity(id: id, name: name)
    }

    /// Groups processes by owning app, sorted by name.
    public static func group(_ processes: [ProcessSnapshot],
                             identity: (ProcessSnapshot) -> AppIdentity) -> [AppGroup] {
        var groups: [String: AppGroup] = [:]
        for process in processes {
            let owner = identity(process)
            var group = groups[owner.id] ?? AppGroup(identity: owner, processIDs: [], isPlaying: false)
            group.processIDs.append(process.objectID)
            group.isPlaying = group.isPlaying || process.isRunningOutput
            groups[owner.id] = group
        }
        return groups.values
            .map { group in
                var sorted = group
                sorted.processIDs.sort()
                return sorted
            }
            .sorted {
                let order = $0.identity.name.localizedCaseInsensitiveCompare($1.identity.name)
                return order == .orderedSame ? $0.identity.id < $1.identity.id : order == .orderedAscending
            }
    }
}
