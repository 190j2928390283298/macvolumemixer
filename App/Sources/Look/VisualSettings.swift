import AppKit
import Observation

enum BackgroundSource: String, CaseIterable {
    case skin, sky, custom

    var title: String {
        switch self {
        case .skin: "Match the skin"
        case .sky: "Blue sky"
        case .custom: "My picture"
        }
    }
}

enum BackgroundFit: String, CaseIterable {
    case fill, fit

    var title: String { self == .fill ? "Fill" : "Fit" }
}

/// Look and movement preferences. Audio preferences live in the engine.
@MainActor
@Observable
final class VisualSettings {
    var skinID = "cloudscape" { didSet { save(skinID, "skin") } }
    var background = BackgroundSource.skin { didSet { save(background.rawValue, "background") } }
    var backgroundFit = BackgroundFit.fill { didSet { save(backgroundFit.rawValue, "backgroundFit") } }
    var backgroundX = 0.0 { didSet { save(backgroundX, "backgroundX") } }
    var backgroundY = 0.0 { didSet { save(backgroundY, "backgroundY") } }
    var backgroundDim = 0.0 { didSet { save(backgroundDim, "backgroundDim") } }

    var bounceOnLaunch = true { didSet { save(bounceOnLaunch, "bounceOnLaunch") } }
    var floatingPhysics = true { didSet { save(floatingPhysics, "floatingPhysics") } }
    var movementIntensity = 0.45 { didSet { save(movementIntensity, "movementIntensity") } }
    var holdWhileHovered = true { didSet { save(holdWhileHovered, "holdWhileHovered") } }

    var animationIntensity = 1.0 { didSet { save(animationIntensity, "animationIntensity") } }
    var fireworks = true { didSet { save(fireworks, "fireworks") } }
    var clickSparks = true { didSet { save(clickSparks, "clickSparks") } }
    var visualisers = true { didSet { save(visualisers, "visualisers") } }
    var listenToAll = true { didSet { save(listenToAll, "listenToAll") } }

    /// Mirrors the macOS Reduce Motion preference.
    private(set) var reduceMotion = false

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var observer: NSObjectProtocol?

    var motionAmount: Double { reduceMotion ? 0 : animationIntensity }
    var showFireworks: Bool { fireworks && motionAmount > 0 }
    var showSparks: Bool { clickSparks && motionAmount > 0 }

    init() {
        load()
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                self?.onChange()
            }
        }
    }

    private func load() {
        let d = UserDefaults.standard
        func bool(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) as? Bool ?? fallback }
        func number(_ key: String, _ fallback: Double) -> Double { d.object(forKey: key) as? Double ?? fallback }
        skinID = d.string(forKey: "skin") ?? "cloudscape"
        background = d.string(forKey: "background").flatMap { BackgroundSource(rawValue: $0) } ?? .skin
        backgroundFit = d.string(forKey: "backgroundFit").flatMap { BackgroundFit(rawValue: $0) } ?? .fill
        backgroundX = number("backgroundX", 0)
        backgroundY = number("backgroundY", 0)
        backgroundDim = number("backgroundDim", 0)
        bounceOnLaunch = bool("bounceOnLaunch", true)
        floatingPhysics = bool("floatingPhysics", true)
        movementIntensity = number("movementIntensity", 0.45)
        holdWhileHovered = bool("holdWhileHovered", true)
        animationIntensity = number("animationIntensity", 1)
        fireworks = bool("fireworks", true)
        clickSparks = bool("clickSparks", true)
        visualisers = bool("visualisers", true)
        listenToAll = bool("listenToAll", true)
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
        onChange()
    }

    func reset() {
        skinID = "cloudscape"
        background = .skin
        backgroundFit = .fill
        backgroundX = 0
        backgroundY = 0
        backgroundDim = 0
        movementIntensity = 0.45
        animationIntensity = 1
        fireworks = true
        clickSparks = true
        visualisers = true
        listenToAll = true
        holdWhileHovered = true
    }
}
