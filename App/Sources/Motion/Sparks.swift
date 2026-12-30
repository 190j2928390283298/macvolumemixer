import AppKit
import MotionCore

/// Pixel decorations thrown at the pointer. Controls call these; the overlay decides what to draw.
@MainActor
enum Sparks {
    static var enabled: () -> Double = { 0 }

    static func click() { emit(MXBurstSpark, 0.8) }
    static func zap() { emit(MXBurstZap, 0.7) }
    static func flourish() { emit(MXBurstSpark, 1) }

    private static func emit(_ kind: MXBurst, _ amount: Double) {
        let strength = enabled()
        guard strength > 0 else { return }
        let point = NSEvent.mouseLocation
        // Keyboard actions can happen with the pointer far away; don't spark on the desktop.
        guard NSApp.windows.contains(where: { $0.isVisible && !($0 is ParticlePanel) && $0.frame.contains(point) })
        else { return }
        ParticleOverlay.shared.burst(kind, at: point, amount: amount * strength)
    }
}
