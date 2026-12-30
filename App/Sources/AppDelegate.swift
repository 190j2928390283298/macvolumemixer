import AppKit
import SwiftUI

/// Owns the model and the two AppKit-hosted windows. Managing windows here (not as SwiftUI
/// scenes) is what lets the app start hidden in the menu bar on macOS 14.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = MixerModel()

    private var mixerWindow: FloatingWindow?
    private var settingsWindow: NSWindow?
    private var screenObserver: NSObjectProtocol?

    private static let mixerSize = NSSize(width: 480, height: 660)

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.openMixer = { [weak self] in self?.showMixer() }
        model.openSettings = { [weak self] in self?.showSettings() }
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
            let window = FloatingWindow(contentRect: NSRect(origin: .zero, size: Self.mixerSize),
                                        styleMask: [.borderless, .closable, .miniaturizable],
                                        backing: .buffered, defer: false)
            window.title = "Volume Mixer"
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            let host = FirstClickHostingView(rootView: MixerView().environment(model))
            host.sizingOptions = []
            window.contentView = host
            window.center()
            mixerWindow = window
            model.motion.attach(window)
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

    /// Shrinks the window on small screens and keeps it inside the visible area.
    private func fitMixer() {
        guard let window = mixerWindow, let area = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        let size = NSSize(width: min(Self.mixerSize.width, area.width - 16),
                          height: min(Self.mixerSize.height, area.height - 16))
        if window.frame.size != size {
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
        }
        model.motion.keepOnScreen()
    }

    func showSettings() {
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView().environment(model))
            let window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable]
            window.title = "Volume Mixer Settings"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        model.refreshLoginItem()
        present(settingsWindow)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        if (notification.object as? NSWindow) === mixerWindow { model.motion.keepOnScreen() }
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        let stillOpen = [mixerWindow, settingsWindow].contains { window in
            guard let window, window !== closing else { return false }
            return window.isVisible || window.isMiniaturized
        }
        // Back to a menu-bar-only app once no window is left.
        if !stillOpen { NSApp.setActivationPolicy(.accessory) }
    }

    private func present(_ window: NSWindow?) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
