import AppKit
import MotionCore
import QuartzCore

/// A transparent, click-through window over one screen. It can never take input,
/// so decorations cannot get in the way of a control.
final class ParticlePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class ParticleOverlay {
    static let shared = ParticleOverlay()

    private var fields: [String: ParticleField] = [:]

    func burst(_ kind: MXBurst, at point: NSPoint, normal: CGVector = .zero, amount: Double) {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame.insetBy(dx: -2, dy: -2), false) })
                ?? NSScreen.main else { return }
        let key = "\(screen.frame)"
        let field: ParticleField
        if let existing = fields[key] {
            field = existing
        } else {
            guard let created = ParticleField(screen: screen) else { return }
            fields[key] = created
            field = created
        }
        field.burst(kind, at: point, normal: normal, amount: amount)
    }

    /// Screens were added, removed or rearranged.
    func reset() {
        fields.values.forEach { $0.stop() }
        fields = [:]
    }
}

/// Particles for one screen, drawn as GPU-composited layers.
@MainActor
private final class ParticleField: NSObject {
    private let panel: ParticlePanel
    private let view: NSView
    private let particles: OpaquePointer
    private var layers: [CALayer] = []
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var visibleLayers = 0

    init?(screen: NSScreen) {
        guard let particles = mx_particles_create(UInt32.random(in: 1...UInt32.max)) else { return nil }
        self.particles = particles
        panel = ParticlePanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        panel.contentView = view
        panel.setFrame(screen.frame, display: false)
        super.init()
    }

    deinit {
        mx_particles_destroy(particles)
    }

    func burst(_ kind: MXBurst, at point: NSPoint, normal: CGVector, amount: Double) {
        mx_particles_burst(particles, kind, point.x - panel.frame.minX, point.y - panel.frame.minY,
                           normal.dx, normal.dy, amount)
        if link == nil {
            panel.orderFrontRegardless()
            last = 0
            let link = view.displayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
        panel.orderOut(nil)
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let dt = last > 0 ? now - last : 1.0 / 60.0
        last = now
        mx_particles_step(particles, dt)
        draw()
        if mx_particles_count(particles) == 0 { stop() }
    }

    private func draw() {
        guard let root = view.layer else { return }
        let count = Int(mx_particles_count(particles))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while layers.count < count {
            let layer = CALayer()
            layer.magnificationFilter = .nearest
            layer.actions = ["contents": NSNull()]
            root.addSublayer(layer)
            layers.append(layer)
        }
        for index in 0..<count {
            guard let p = mx_particles_get(particles, UInt32(index))?.pointee else { continue }
            let layer = layers[index]
            let used = p.age / p.life
            layer.isHidden = false
            layer.contents = PixelSprites.image(shape: Int(p.shape), color: Int(p.color))
            // Snap to even points so the pixels stay crisp.
            let size = max((p.size * (used > 0.7 ? 1 - (used - 0.7) * 2 : 1)).rounded(), 2)
            layer.frame = CGRect(x: (p.x - size / 2).rounded(), y: (p.y - size / 2).rounded(),
                                 width: size, height: size)
            let blink = p.twinkle != 0 && Int(p.age * 18) % 2 == 0
            layer.opacity = blink ? 0.25 : Float(min(1, (1 - used) * 2.5))
        }
        for index in count..<max(count, visibleLayers) where index < layers.count {
            layers[index].isHidden = true
        }
        visibleLayers = count
        CATransaction.commit()
    }
}

/// Tiny bitmaps, built once.
@MainActor
private enum PixelSprites {
    private static let shapes: [[String]] = [
        ["###", "###", "###"],
        ["...#...", "...#...", ".#####.", "#######", ".#####.", ".##.##.", "##...##"],
        ["..#..", "..#..", "#####", "..#..", "..#.."],
        ["#.....#", ".#.#.#.", "..###..", ".##.##.", "..###..", ".#.#.#.", "#.....#"],
        ["....##.", "...##..", "..##...", ".#####.", "...##..", "..##...", ".##...."],
    ]
    private static let colors: [(CGFloat, CGFloat, CGFloat)] = [
        (0.52, 1.0, 0.1), (1.0, 0.95, 0.1), (0.1, 0.95, 1.0), (1.0, 0.25, 0.75), (1, 1, 1), (1.0, 0.55, 0.05),
    ]
    private static var cache: [Int: CGImage] = [:]

    static func image(shape: Int, color: Int) -> CGImage? {
        let s = min(max(shape, 0), shapes.count - 1), c = min(max(color, 0), colors.count - 1)
        if let image = cache[s * 16 + c] { return image }
        let rows = shapes[s]
        let side = rows.count
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: colors[c].0, green: colors[c].1, blue: colors[c].2, alpha: 1))
        for (y, row) in rows.enumerated() {
            for (x, cell) in row.enumerated() where cell == "#" {
                context.fill(CGRect(x: x, y: side - 1 - y, width: 1, height: 1))
            }
        }
        let image = context.makeImage()
        cache[s * 16 + c] = image
        return image
    }
}
