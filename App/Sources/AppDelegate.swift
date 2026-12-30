import AppKit
import SwiftUI

/// Owns the model and the two AppKit-hosted windows. Managing windows here (not as SwiftUI
/// scenes) is what lets the app start hidden in the menu bar on macOS 14.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = MixerModel()

    private var mixerWindow: NSWindow?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.openMixer = { [weak self] in self?.showMixer() }
        model.openSettings = { [weak self] in self?.showSettings() }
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
        if mixerWindow == nil {
            let host = NSHostingController(rootView: MixerView().environment(model))
            let window = NSWindow(contentViewController: host)
            window.title = "Volume Mixer"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 460, height: 520))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("MixerWindow")
            mixerWindow = window
        }
        present(mixerWindow)
    }

    func showSettings() {
        if settingsWindow == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            tabs.addTabViewItem(tab("General", "gearshape", GeneralSettingsView().environment(model)))
            tabs.addTabViewItem(tab("Audio", "speaker.wave.2", AudioSettingsView().environment(model)))
            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable]
            window.title = "Settings"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        model.refreshLoginItem()
        present(settingsWindow)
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

    private func tab(_ title: String, _ symbol: String, _ view: some View) -> NSTabViewItem {
        let controller = NSHostingController(rootView: view.frame(width: 460, height: 400))
        controller.title = title
        let item = NSTabViewItem(viewController: controller)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }

    private func present(_ window: NSWindow?) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
