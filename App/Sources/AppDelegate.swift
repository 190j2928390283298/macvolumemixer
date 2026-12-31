import AppKit

/// Owns the model and the mixer window. Managing the window here (not as a SwiftUI scene) is
/// what lets the app start hidden in the menu bar on macOS 14.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = MixerModel()

    private var mixerWindow: FloatingWindow?
    private var mixerView: SkinView?
    private var screenObserver: NSObjectProtocol?

    /// The tallest the mixer gets (with the effects windows open), in skin pixels. Choosing the
    /// scale from this keeps the player the same size when they are opened.
    private static let tallest: CGFloat = 430

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.openMixer = { [weak self] in self?.showMixer() }
        model.openOptions = { [weak self] in self?.showOptions() }
        model.closeMixer = { [weak self] in self?.mixerWindow?.close() }
        model.minimiseMixer = { [weak self] in self?.mixerWindow?.miniaturize(nil) }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                ParticleOverlay.shared.reset()
                self?.fitMixer()
            }
        }
        model.start()
        if !model.startMinimised { showMixer() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMixer()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }

    func showMixer() {
        let first = mixerWindow == nil
        if first {
            let window = FloatingWindow(contentRect: NSRect(x: 0, y: 0, width: 582, height: 582),
                                        styleMask: [.borderless, .closable, .miniaturizable],
                                        backing: .buffered, defer: false)
            window.title = "Volume Mixer"
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            let view = SkinView(controller: SkinController(model: model, compact: false))
            view.onLayoutChange = { [weak self] in self?.fitMixer() }
            window.contentView = view
            mixerWindow = window
            mixerView = view
            // Bouncing waits while one of the drawn menus is open.
            model.motion.isBusy = { [weak view] in view?.controller.menuOpen == true }
            model.motion.attach(window)
            view.refresh()
            fitMixer()
            window.center()
        }
        let wasHidden = mixerWindow?.isVisible != true && mixerWindow?.isMiniaturized != true
        fitMixer()
        present(mixerWindow)
        // Bouncing starts when the window appears, not each time it is merely brought forward.
        if first || (wasHidden && model.visual.bounceOnLaunch) {
            model.motion.startUp()
        } else {
            model.motion.keepOnScreen()
        }
    }

    func showOptions() {
        showMixer()
        model.refreshLoginItem()
        mixerView?.controller.showOptions()
        mixerView?.refresh()
    }

    /// Sizes the window to the skin, keeping its top left corner where it was.
    private func fitMixer() {
        guard let window = mixerWindow, let view = mixerView,
              let area = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        let skin = view.controller.size
        guard skin.width > 0, skin.height > 0 else { return }
        let wanted: CGFloat = [1, 1.5, 2][min(max(model.visual.playerSize, 0), 2)]
        let room = min((area.width - 8) / skin.width, (area.height - 8) / max(skin.height, Self.tallest))
        // Half steps keep the pixels even on a Retina display.
        let scale = max(1, min(wanted, (room * 2).rounded(.down) / 2))
        view.scale = scale
        let size = NSSize(width: skin.width * scale, height: skin.height * scale)
        if window.frame.size != size {
            let top = window.frame.maxY
            window.setFrame(NSRect(x: window.frame.minX, y: top - size.height, width: size.width, height: size.height),
                            display: true)
            window.invalidateShadow()
        }
        model.motion.keepOnScreen()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        model.motion.keepOnScreen()
    }

    func windowWillClose(_ notification: Notification) {
        // Back to a menu-bar-only app once the window is closed.
        NSApp.setActivationPolicy(.accessory)
    }

    private func present(_ window: NSWindow?) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if let view = mixerView { window?.makeFirstResponder(view) }
    }
}
