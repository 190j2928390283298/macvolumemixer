import Foundation

/// What the user chose for one application.
public struct AppVolumeSetting: Codable, Equatable, Sendable {
    /// Slider position, 0...1.
    public var volume: Double
    public var isMuted: Bool

    public init(volume: Double = 1, isMuted: Bool = false) {
        self.volume = min(max(volume, 0), 1)
        self.isMuted = isMuted
    }

    /// At 100 % and unmuted the app is left completely untouched.
    public var isDefault: Bool { !isMuted && volume >= 0.999 }

    /// Linear gain applied to samples. Squared so that the slider feels even to the ear.
    public var gain: Float {
        if isMuted { return 0 }
        let v = Float(min(max(volume, 0), 1))
        return v * v
    }
}

/// One Core Audio client process, as seen at a moment in time.
public struct ProcessSnapshot: Equatable, Sendable {
    public var objectID: UInt32
    public var pid: Int32
    public var bundleID: String
    public var executablePath: String
    public var localizedName: String?
    public var isRunningOutput: Bool

    public init(objectID: UInt32, pid: Int32, bundleID: String, executablePath: String,
                localizedName: String?, isRunningOutput: Bool) {
        self.objectID = objectID
        self.pid = pid
        self.bundleID = bundleID
        self.executablePath = executablePath
        self.localizedName = localizedName
        self.isRunningOutput = isRunningOutput
    }
}

/// The user-facing application that owns one or more audio processes.
public struct AppIdentity: Equatable, Hashable, Sendable {
    /// Stable across launches; used as the persistence key.
    public var id: String
    public var name: String
    public var bundlePath: String?

    public init(id: String, name: String, bundlePath: String? = nil) {
        self.id = id
        self.name = name
        self.bundlePath = bundlePath
    }
}

public struct AppGroup: Equatable, Sendable {
    public var identity: AppIdentity
    public var processIDs: [UInt32]
    public var isPlaying: Bool

    public init(identity: AppIdentity, processIDs: [UInt32], isPlaying: Bool) {
        self.identity = identity
        self.processIDs = processIDs
        self.isPlaying = isPlaying
    }
}
