import AppKit
import SwiftUI

/// The borderless mixer window.
final class FloatingWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Borderless windows have no close button for Command-W to press.
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            close()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// Buttons respond to the first click even when another app is in front.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The only places that can drag the window. Controls are never inside one.
struct DragHandle: NSViewRepresentable {
    let motion: WindowMotion

    final class Handle: NSView {
        var motion: WindowMotion?
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { motion?.beginPress() }
        override func mouseDragged(with event: NSEvent) { motion?.continueDrag() }
        override func mouseUp(with event: NSEvent) { motion?.endPress() }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }

    func makeNSView(context: Context) -> Handle {
        let view = Handle()
        view.motion = motion
        return view
    }

    func updateNSView(_ nsView: Handle, context: Context) {
        nsView.motion = motion
    }
}
