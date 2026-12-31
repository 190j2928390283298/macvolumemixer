import AppKit
import MotionCore
import QuartzCore
import SkinKit

/// Shows the drawn interface, scaled up without smoothing over the chosen background, and feeds
/// it the pointer and keyboard.
final class SkinView: NSView {
    let controller: SkinController
    /// Points on screen per skin pixel.
    var scale: CGFloat = 2 { didSet { if scale != oldValue { refresh() } } }
    /// Called when the skin's size or the player-size preference changes.
    var onLayoutChange: () -> Void = {}

    private let content = CALayer()
    private let wall = CALayer()
    private let picture = CALayer()
    private let dim = CALayer()
    private let skinLayer = CALayer()
    private var link: CADisplayLink?
    private var occlusion: NSObjectProtocol?
    private var lastSize = CGSize.zero
    private var lastPlayerSize = -1
    private var shown = false
    private var pressing = false
    private var draggingWindow = false
    private var scrolled: CGFloat = 0
    private var impactCount = 0
    private var impactAt: CFTimeInterval = 0
    private var elements: [SkinElement] = []

    init(controller: SkinController) {
        self.controller = controller
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        wall.masksToBounds = true
        dim.backgroundColor = CGColor(gray: 0, alpha: 1)
        skinLayer.magnificationFilter = .nearest
        picture.magnificationFilter = .linear
        wall.addSublayer(picture)
        wall.addSublayer(dim)
        content.addSublayer(wall)
        content.addSublayer(skinLayer)
        layer?.addSublayer(content)
        impactCount = controller.model.motion.impact.count
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    private var motion: WindowMotion { controller.model.motion }

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Life cycle

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        if let occlusion { NotificationCenter.default.removeObserver(occlusion) }
        occlusion = nil
        guard let window else {
            report(visible: false)
            return
        }
        occlusion = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.occlusionChanged() }
        }
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
        occlusionChanged()
        refresh()
    }

    private func occlusionChanged() {
        report(visible: window?.occlusionState.contains(.visible) == true)
    }

    /// The engine only measures levels while something is on screen.
    private func report(visible: Bool) {
        guard visible != shown else { return }
        shown = visible
        controller.model.setViewVisible(controller.compact ? "menuBar" : "mixer", visible)
        if visible { refresh() }
    }

    @objc private func tick(_ link: CADisplayLink) {
        occlusionChanged()
        guard shown else { return }
        refresh()
        squash()
    }

    override func layout() {
        super.layout()
        place()
    }

    func refresh() {
        let image = controller.render()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let image { skinLayer.contents = image }
        place()
        CATransaction.commit()

        let size = controller.size, playerSize = controller.model.visual.playerSize
        if size != lastSize || playerSize != lastPlayerSize {
            lastSize = size
            lastPlayerSize = playerSize
            // Resizing a window from inside its own layout pass is not allowed, so wait a turn.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.onLayoutChange() }
            }
        }
    }

    /// Background picture: fill or fit, with the user's position and dimming.
    private func place() {
        let visual = controller.model.visual
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        content.bounds = CGRect(origin: .zero, size: bounds.size)
        content.position = CGPoint(x: bounds.midX, y: bounds.midY)
        skinLayer.frame = content.bounds
        wall.frame = content.bounds
        dim.frame = wall.bounds
        dim.opacity = Float(visual.backgroundDim)
        wall.isHidden = controller.compact || visual.background == .desktop
        window?.hasShadow = controller.compact || visual.background != .desktop

        let custom = visual.background == .custom ? controller.model.backdrop.custom : nil
        wall.backgroundColor = custom != nil
            ? CGColor(red: 0.16, green: 0.19, blue: 0.32, alpha: 1)
            : CGColor(red: 0.19, green: 0.38, blue: 0.75, alpha: 1)
        guard let image = custom ?? controller.model.backdrop.sky else {
            picture.contents = nil
            return
        }
        picture.contents = image
        let size = wall.bounds.size
        let width = CGFloat(image.width), height = CGFloat(image.height)
        guard width > 0, height > 0 else { return }
        let ratios = (size.width / width, size.height / height)
        let factor = visual.backgroundFit == .fill ? max(ratios.0, ratios.1) : min(ratios.0, ratios.1)
        let drawn = CGSize(width: width * factor, height: height * factor)
        // -1...1 slides the picture across whatever does not fit (or across the spare room).
        let x = CGFloat(visual.backgroundX) * abs(drawn.width - size.width) / 2
        let y = CGFloat(visual.backgroundY) * abs(drawn.height - size.height) / 2
        picture.frame = CGRect(x: (size.width - drawn.width) / 2 + x, y: (size.height - drawn.height) / 2 - y,
                               width: drawn.width, height: drawn.height)
    }

    /// Hitting a screen edge squashes the player in two hard cuts, like a sprite.
    private func squash() {
        let impact = motion.impact
        let now = CACurrentMediaTime()
        if impact.count != impactCount {
            impactCount = impact.count
            if !controller.compact { impactAt = now }
        }
        let age = now - impactAt
        let amount: CGFloat = age < 0.07 ? 0.07 : age < 0.14 ? -0.025 : 0
        let sx = impact.horizontal ? 1 - amount : 1 + amount / 2
        let sy = impact.vertical ? 1 - amount : 1 + amount / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.transform = amount == 0 ? CATransform3DIdentity : CATransform3DMakeScale(sx, sy, 1)
        CATransaction.commit()
    }

    // MARK: - Pointer

    private func pixel(_ event: NSEvent) -> (x: Int, y: Int) {
        let point = convert(event.locationInWindow, from: nil)
        return (Int((point.x / scale).rounded(.down)), Int(((bounds.height - point.y) / scale).rounded(.down)))
    }

    private func sparks(_ kind: MXBurst) {
        let visual = controller.model.visual
        guard visual.showSparks else { return }
        ParticleOverlay.shared.burst(kind, at: NSEvent.mouseLocation, amount: 0.8 * visual.motionAmount)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let at = pixel(event)
        let result = controller.pointer(event.clickCount == 2 ? SK_DOUBLE : SK_DOWN, x: at.x, y: at.y)
        if result.dragsWindow {
            // Only the head, speakers and title bars move the window, never a control.
            if !controller.compact {
                draggingWindow = true
                motion.beginPress()
            }
            return
        }
        pressing = true
        if result.hit { sparks(MXBurstSpark) }
        refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        if draggingWindow {
            motion.continueDrag()
            return
        }
        let at = pixel(event)
        _ = controller.pointer(SK_DRAG, x: at.x, y: at.y)
        if pressing, Int.random(in: 0..<16) == 0 { sparks(MXBurstZap) }
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        if draggingWindow {
            draggingWindow = false
            motion.endPress()
            return
        }
        pressing = false
        let at = pixel(event)
        _ = controller.pointer(SK_UP, x: at.x, y: at.y)
        refresh()
    }

    override func mouseMoved(with event: NSEvent) {
        let at = pixel(event)
        _ = controller.pointer(SK_MOVE, x: at.x, y: at.y)
    }

    override func mouseExited(with event: NSEvent) {
        if !pressing { _ = controller.pointer(SK_LEAVE, x: -1, y: -1) }
    }

    override func rightMouseDown(with event: NSEvent) {
        let at = pixel(event)
        _ = controller.pointer(SK_CONTEXT, x: at.x, y: at.y)
        refresh()
    }

    override func scrollWheel(with event: NSEvent) {
        // Trackpads report points, wheels report lines.
        scrolled += event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 12 : event.scrollingDeltaY
        let steps = Int(scrolled.rounded(.towardZero))
        guard steps != 0 else { return }
        scrolled -= CGFloat(steps)
        let at = pixel(event)
        controller.wheel(x: at.x, y: at.y, steps: -steps.signum() * min(abs(steps), 3))
        refresh()
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        let key: Int
        switch event.keyCode {
        case 48: key = event.modifierFlags.contains(.shift) ? Int(SK_KEY_BACKTAB) : Int(SK_KEY_TAB)
        case 36, 49, 76: key = Int(SK_KEY_ACTIVATE)
        case 123, 125: key = Int(SK_KEY_LESS)
        case 124, 126: key = Int(SK_KEY_MORE)
        case 53: key = Int(SK_KEY_ESCAPE)
        default:
            super.keyDown(with: event)
            return
        }
        if controller.key(key) { refresh() } else { super.keyDown(with: event) }
    }

    // MARK: - Accessibility (the controls are pixels, so describe them to VoiceOver)

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Volume Mixer" }

    override func accessibilityChildren() -> [Any]? {
        let controls = controller.controls
        // Keep the same objects while the layout is the same, so VoiceOver keeps its place.
        if controls.count != elements.count || zip(controls, elements).contains(where: { $0.0.label != $0.1.label }) {
            elements = controls.enumerated().map { pair in
                SkinElement(owner: self, index: pair.offset, label: pair.element.label)
            }
        }
        for (control, element) in zip(controls, elements) {
            let role: NSAccessibility.Role
            switch control.role {
            case Int(SK_ROLE_SLIDER): role = .slider
            case Int(SK_ROLE_CHECKBOX): role = .checkBox
            case Int(SK_ROLE_MENUITEM): role = .menuItem
            default: role = .button
            }
            element.setAccessibilityRole(role)
            element.setAccessibilityLabel(control.label)
            element.setAccessibilityValue(control.value)
            element.setAccessibilityParent(self)
            element.setAccessibilityFrameInParentSpace(NSRect(
                x: control.frame.minX * scale, y: bounds.height - control.frame.maxY * scale,
                width: control.frame.width * scale, height: control.frame.height * scale))
        }
        return elements
    }

    fileprivate func press(_ index: Int) -> Bool {
        let done = controller.press(index)
        refresh()
        return done
    }

    fileprivate func step(_ index: Int, _ direction: Int) -> Bool {
        let done = controller.step(index, direction)
        refresh()
        return done
    }
}

private final class SkinElement: NSAccessibilityElement {
    weak var owner: SkinView?
    let index: Int
    let label: String

    init(owner: SkinView, index: Int, label: String) {
        self.owner = owner
        self.index = index
        self.label = label
        super.init()
    }

    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated { owner?.press(index) ?? false }
    }

    override func accessibilityPerformIncrement() -> Bool {
        MainActor.assumeIsolated { owner?.step(index, 1) ?? false }
    }

    override func accessibilityPerformDecrement() -> Bool {
        MainActor.assumeIsolated { owner?.step(index, -1) ?? false }
    }
}
