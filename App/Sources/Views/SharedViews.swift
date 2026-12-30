import AppKit
import MixerEngine
import SwiftUI

/// The mute key, with a speaker that reflects the level.
struct MuteButton: View {
    @Environment(\.skin) var skin
    let isMuted: Bool
    let volume: Double
    let label: String
    let action: () -> Void

    private var symbol: String {
        if isMuted || volume <= 0 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(isMuted ? Color(hex: "#D90000") : skin.color(\.text))
                .frame(width: 18, height: 14)
        }
        .buttonStyle(RetroButtonStyle(lit: isMuted))
        .retroTip(isMuted ? "Unmute \(label)" : "Mute \(label)")
        .accessibilityLabel(isMuted ? "Unmute \(label)" : "Mute \(label)")
    }
}

/// Output selection, master fader and mute.
struct MasterStrip: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin
    var width: CGFloat = 130

    var body: some View {
        let snapshot = model.snapshot
        HStack(spacing: 8) {
            OutputDropdown(width: width)
            if let volume = snapshot.masterVolume {
                Fader(value: volume, label: "Output volume", readout: "\(Int((volume * 100).rounded()))%",
                      onEditing: { model.setEditing(MixerModel.masterID, $0) },
                      onChange: { model.setMasterVolume($0) })
                PercentReadout(value: volume)
                if let muted = snapshot.masterMuted {
                    MuteButton(isMuted: muted, volume: volume, label: "output") {
                        model.toggleMasterMute()
                    }
                }
            } else {
                Text("This output has no software volume.")
                    .font(skin.uiFont(10))
                Spacer(minLength: 0)
            }
        }
    }
}

struct OutputDropdown: View {
    @Environment(MixerModel.self) var model
    var width: CGFloat = 130

    var body: some View {
        let devices = model.snapshot.outputDevices
        let selected = model.snapshot.defaultOutputID
        RetroDropdown(title: devices.first { $0.id == selected }?.name ?? "No output",
                      label: "Output device", width: width) {
            devices.map { device in
                RetroMenuItem(title: device.name, checked: device.id == selected) {
                    model.selectOutput(device.id)
                }
            }
        }
    }
}

struct PercentReadout: View {
    @Environment(\.skin) var skin
    let value: Double

    var body: some View {
        PixelText(String(format: "%3d%%", Int((value * 100).rounded())), pixel: 1.5,
                  color: skin.color(\.displayText))
            .padding(4)
            .background(skin.color(\.display))
            .accessibilityHidden(true)
    }
}

struct StatusBanner: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin

    var body: some View {
        if model.snapshot.captureStatus == .blocked {
            banner("Volume Mixer can't hear app audio, so it hasn't changed anything. Allow audio "
                   + "recording for it in Privacy & Security, then quit and reopen it.") {
                Button("Open Settings") { model.openPrivacySettings() }
                Button("Try Again") { model.retryCapture() }
            }
        } else if let message = model.snapshot.errorMessage {
            banner(message) {
                Button("Try Again") { model.retryCapture() }
            }
        }
    }

    private func banner<Actions: View>(_ text: String, @ViewBuilder actions: () -> Actions) -> some View {
        RetroPanel(title: "Warning") {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: "#FFB000"))
                VStack(alignment: .leading, spacing: 6) {
                    Text(text).font(skin.uiFont(11)).fixedSize(horizontal: false, vertical: true)
                    HStack(content: actions).buttonStyle(RetroButtonStyle())
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct AppIconView: View {
    let path: String?
    let size: CGFloat

    @MainActor private static var cache: [String: NSImage] = [:]

    var body: some View {
        Group {
            if let path {
                Image(nsImage: Self.icon(path)).resizable().interpolation(.high)
            } else {
                Image(systemName: "app.dashed").resizable().padding(2)
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @MainActor private static func icon(_ path: String) -> NSImage {
        if let image = cache[path] { return image }
        let image = NSWorkspace.shared.icon(forFile: path)
        cache[path] = image
        return image
    }
}

/// Reports whether the hosting window is on screen, so meters only run when someone can see them.
struct WindowVisibility: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    final class Probe: NSView {
        var onChange: (@MainActor (Bool) -> Void)?
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { report(false); return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.report(self?.window?.occlusionState.contains(.visible) == true)
                }
            }
            report(window.occlusionState.contains(.visible))
        }

        private func report(_ visible: Bool) {
            let callback = onChange
            DispatchQueue.main.async { callback?(visible) }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.onChange = onChange
        return probe
    }

    func updateNSView(_ nsView: Probe, context: Context) {
        nsView.onChange = onChange
    }
}
