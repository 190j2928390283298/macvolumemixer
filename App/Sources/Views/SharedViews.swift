import AppKit
import SwiftUI

struct MasterRowView: View {
    @Environment(MixerModel.self) var model

    var body: some View {
        let snapshot = model.snapshot
        if let volume = snapshot.masterVolume {
            HStack(spacing: 10) {
                Slider(value: Binding(get: { volume }, set: { model.setMasterVolume($0) }),
                       in: 0...1,
                       onEditingChanged: { model.setEditing(MixerModel.masterID, $0) })
                    .accessibilityLabel("Output volume")
                Text("\(Int((volume * 100).rounded()))%")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
                if let muted = snapshot.masterMuted {
                    MuteButton(isMuted: muted, volume: volume, label: "output") {
                        model.toggleMasterMute()
                    }
                }
            }
        } else {
            Text("This output device has no software volume control.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

struct OutputPicker: View {
    @Environment(MixerModel.self) var model

    var body: some View {
        Picker("Output", selection: Binding(
            get: { model.snapshot.defaultOutputID ?? 0 },
            set: { model.selectOutput($0) })) {
            ForEach(model.snapshot.outputDevices) { device in
                Text(device.name).tag(device.id)
            }
        }
    }
}

struct StatusBanner: View {
    @Environment(MixerModel.self) var model

    var body: some View {
        if model.snapshot.captureStatus == .blocked {
            banner("lock.trianglebadge.exclamationmark",
                   "Volume Mixer can't hear app audio, so it hasn't changed anything. Allow audio "
                   + "recording for it in Privacy & Security, then quit and reopen it.") {
                Button("Open Settings") { model.openPrivacySettings() }
                Button("Try Again") { model.retryCapture() }
            }
        } else if let message = model.snapshot.errorMessage {
            banner("exclamationmark.triangle", message) {
                Button("Try Again") { model.retryCapture() }
            }
        }
    }

    private func banner<Actions: View>(_ symbol: String, _ text: String,
                                       @ViewBuilder actions: () -> Actions) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.orange).font(.title3)
            VStack(alignment: .leading, spacing: 6) {
                Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack(content: actions).controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Behind-window translucency, like Control Centre.
struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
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
