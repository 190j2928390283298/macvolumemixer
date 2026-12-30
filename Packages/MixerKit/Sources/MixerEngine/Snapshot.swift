import Foundation
import MixerCore

/// Live level of one app, for the animated parts of the interface.
public struct AppMeter: Equatable, Sendable {
    public static let bandCount = 19
    public var level: Float
    public var bands: [Float]

    public init(level: Float = 0, bands: [Float] = Array(repeating: 0, count: AppMeter.bandCount)) {
        self.level = level
        self.bands = bands
    }
}

public struct MixerApp: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let bundlePath: String?
    public var volume: Double
    public var isMuted: Bool
    public var isPlaying: Bool
    public var effects: EffectRack
}

public enum CaptureStatus: Equatable, Sendable {
    /// Every app is at 100 %, so nothing is being captured.
    case idle
    /// Listening to prove capture works before muting anything.
    case verifying
    case active
    /// Apps are playing but only silence is captured: almost always a missing permission.
    case blocked
}

public struct MixerSnapshot: Equatable, Sendable {
    public var apps: [MixerApp] = []
    /// Playing, but not yet added (only when automatic detection is off).
    public var otherApps: [MixerApp] = []
    public var outputDevices: [OutputDevice] = []
    public var defaultOutputID: UInt32?
    public var masterVolume: Double?
    public var masterMuted: Bool?
    public var captureStatus: CaptureStatus = .idle
    public var errorMessage: String?
    public var isLoading = true

    public init() {}
}
