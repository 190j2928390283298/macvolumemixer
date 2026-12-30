import AppKit
import MotionCore
import Observation
import QuartzCore

enum MovementMode: String, CaseIterable {
    case bounce, float, still

    var title: String {
        switch self {
        case .bounce: "Bounce"
        case .float: "Float"
        case .still: "Stay put"
        }
    }

    fileprivate var core: MXMoveMode {
        switch self {
        case .bounce: MXMoveBounce
        case .float: MXMoveFloat
        case .still: MXMoveStill
        }
    }
}

/// The squash the interface performs when the window hits an edge.
struct Impact: Equatable {
    var count = 0
    var horizontal = false
    var vertical = false
    /// 0...1, position of the hit edge, used as the squash anchor.
    var anchorX = 0.5
    var anchorY = 0.5
}

/// Moves the mixer window: bouncing, gliding or sitting still. The maths is in MotionCore.
@MainActor
@Observable
final class WindowMotion: NSObject {
    private(set) var mode = MovementMode.still
    private(set) var impact = Impact()

    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var motion = MXMotion()
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var pressedAt: NSPoint?
    @ObservationIgnored private let settings: VisualSettings
    /// Holding still under the pointer only starts once the pointer has been off the window.
    @ObservationIgnored private var canHold = false
    @ObservationIgnored private var lastPointer = NSPoint.zero
    @ObservationIgnored private var lastPointerMove = 0.0
    /// Bouncing waits while this returns true (for example while a menu is open).
    @ObservationIgnored var isBusy: () -> Bool = { false }

    init(settings: VisualSettings) {
        self.settings = settings
        super.init()
        mx_motion_init(&motion, 0, 0)
    }

    func attach(_ window: NSWindow) {
        self.window = window
        syncFromWindow()
    }

    /// The mode to use when the user takes over from bouncing.
    private var manualMode: MovementMode { settings.floatingPhysics && !settings.reduceMotion ? .float : .still }

    func setMode(_ new: MovementMode) {
        var target = new
        if settings.reduceMotion { target = .still }
        if target == .float && !settings.floatingPhysics { target = .still }
        syncFromWindow()
        mode = target
        canHold = false
        mx_motion_set_intensity(&motion, settings.movementIntensity)
        mx_motion_set_mode(&motion, target.core, UInt32.random(in: 0...UInt32.max))
        wake()
    }

    func startUp() {
        setMode(settings.bounceOnLaunch ? .bounce : manualMode)
    }

    /// Re-applies preferences without surprising the user with a mode change.
    func settingsChanged() {
        mx_motion_set_intensity(&motion, settings.movementIntensity)
        if settings.reduceMotion && mode != .still { setMode(.still) }
        else if !settings.floatingPhysics && mode == .float { setMode(.still) }
    }

    // MARK: - Dragging (called by the title bar only)

    func beginPress() {
        pressedAt = NSEvent.mouseLocation
    }

    func continueDrag() {
        let pointer = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        if motion.dragging {
            mx_motion_drag_move(&motion, pointer.x, pointer.y, now)
            if mode == .still { apply() }
            wake()
        } else if let start = pressedAt, hypot(pointer.x - start.x, pointer.y - start.y) > 4 {
            // A real drag, not a click: bouncing ends here, without a jump.
            if mode == .bounce { setMode(manualMode) } else { syncFromWindow() }
            mx_motion_drag_begin(&motion, pointer.x, pointer.y, now)
            wake()
        }
    }

    func endPress() {
        pressedAt = nil
        guard motion.dragging else { return }
        mx_motion_set_intensity(&motion, settings.movementIntensity)
        mx_motion_drag_end(&motion, ProcessInfo.processInfo.systemUptime)
        wake()
    }

    // MARK: - Animation

    /// Screens changed or the window was resized: get it back inside.
    func keepOnScreen() {
        guard window != nil, let bounds = bounds(), let size = window?.frame.size else { return }
        syncFromWindow()
        mx_motion_clamp(&motion, bounds, size.width, size.height)
        apply()
        wake()
    }

    private func wake() {
        guard link == nil, let view = window?.contentView else { return }
        last = 0
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func sleep() {
        link?.invalidate()
        link = nil
    }

    private func syncFromWindow() {
        guard let origin = window?.frame.origin else { return }
        // Keep our fractional position unless something else really moved the window.
        if abs(origin.x - motion.x) > 1.5 || abs(origin.y - motion.y) > 1.5 {
            motion.x = origin.x
            motion.y = origin.y
        }
    }

    /// The usable area (no menu bar, no Dock) of the screen the window is mostly on.
    private func bounds() -> MXRect? {
        guard let frame = window?.frame else { return nil }
        func overlap(_ screen: NSScreen) -> CGFloat {
            let shared = screen.visibleFrame.intersection(frame)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        guard let screen = NSScreen.screens.max(by: { overlap($0) < overlap($1) }) ?? NSScreen.main else { return nil }
        let area = screen.visibleFrame
        return MXRect(x: area.minX, y: area.minY, width: area.width, height: area.height)
    }

    private func apply() {
        window?.setFrameOrigin(NSPoint(x: motion.x, y: motion.y))
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let dt = last > 0 ? now - last : 1.0 / 60.0
        last = now
        guard let window, window.isVisible, !window.isMiniaturized else { sleep(); return }
        if !motion.dragging { syncFromWindow() }

        // A moving target is hard to click, so hold still while the pointer is on it.
        if mode == .bounce && !motion.dragging && shouldHold(window) { return }

        guard let bounds = bounds() else { return }
        let size = window.frame.size
        let hit = mx_motion_step(&motion, bounds, size.width, size.height, dt)
        apply()
        if hit.edges != 0 { collide(hit, size: size) }
        if mx_motion_is_resting(&motion) { sleep() }
    }

    private func shouldHold(_ window: NSWindow) -> Bool {
        if isBusy() || NSApp.modalWindow != nil { return true }
        guard settings.holdWhileHovered else { return false }
        let pointer = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        if pointer != lastPointer {
            lastPointer = pointer
            lastPointerMove = now
        }
        guard window.frame.contains(pointer) else {
            canHold = true
            return false
        }
        // A pointer left lying around doesn't stop the show for ever.
        return canHold && (now - lastPointerMove < 6 || NSEvent.pressedMouseButtons != 0)
    }

    private func collide(_ hit: MXHit, size: CGSize) {
        guard hit.speed > 40 else { return }
        let left = hit.edges & UInt32(MXEdgeLeft) != 0, right = hit.edges & UInt32(MXEdgeRight) != 0
        let bottom = hit.edges & UInt32(MXEdgeBottom) != 0, top = hit.edges & UInt32(MXEdgeTop) != 0
        if settings.motionAmount > 0 {
            impact = Impact(count: impact.count + 1, horizontal: left || right, vertical: bottom || top,
                            anchorX: left ? 0 : right ? 1 : 0.5, anchorY: top ? 0 : bottom ? 1 : 0.5)
        }
        if settings.showFireworks {
            let normal = CGVector(dx: left ? 1 : right ? -1 : 0, dy: bottom ? 1 : top ? -1 : 0)
            // Nudge the launch point off the screen edge so half the burst isn't clipped.
            let point = NSPoint(x: hit.x + normal.dx * 3, y: hit.y + normal.dy * 3)
            ParticleOverlay.shared.burst(MXBurstFirework, at: point, normal: normal,
                                         amount: min(1, 0.45 + hit.speed / 600) * settings.motionAmount)
        }
    }
}
