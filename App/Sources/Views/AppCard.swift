import MixerCore
import MixerEngine
import SwiftUI

/// One application as its own little unit of audio hardware.
struct AppCard: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin
    let app: MixerApp

    var body: some View {
        let rack = model.rack(for: app)
        RetroPanel(title: nil) {
            HStack(spacing: 8) {
                AppIconView(path: app.bundlePath, size: 30)
                    .padding(3)
                    .background(skin.color(\.display))
                    .overlay(BevelEdge(light: .white.opacity(0.6), dark: skin.color(\.faceLow), pressed: true))

                VStack(spacing: 4) {
                    HStack(spacing: 5) {
                        LED(on: app.isPlaying && !app.isMuted, color: skin.color(\.accent))
                        Text(app.name)
                            .font(skin.uiFont(12, .bold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        LevelScope(id: app.id)
                    }
                    HStack(spacing: 6) {
                        Fader(value: app.volume, label: "\(app.name) volume",
                              readout: "\(Int((app.volume * 100).rounded()))%",
                              onEditing: { model.setEditing(app.id, $0) },
                              onChange: { model.setVolume($0, for: app.id) })
                            .opacity(app.isMuted ? 0.45 : 1)
                        PercentReadout(value: app.volume)
                    }
                }

                MuteButton(isMuted: app.isMuted, volume: app.volume, label: app.name) {
                    model.toggleMute(app)
                }

                Button {
                    model.openEffects = app.id
                } label: {
                    VStack(spacing: 2) {
                        LED(on: rack.isActive, color: skin.color(\.accent2), size: 6)
                        Text("FX")
                    }
                }
                .buttonStyle(RetroButtonStyle(lit: rack.isActive, height: 30))
                .retroTip("Effects for \(app.name)")
                .accessibilityLabel("Effects for \(app.name)")
                .accessibilityValue(rack.isActive ? "Active" : "Off")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.name)
        .retroContextMenu { menu(rack) }
    }

    private func menu(_ rack: EffectRack) -> [RetroMenuItem] {
        [
            RetroMenuItem(title: app.isMuted ? "Unmute" : "Mute", checked: app.isMuted) { model.toggleMute(app) },
            RetroMenuItem(title: "Volume 100%") { model.setVolume(1, for: app.id) },
            RetroMenuItem(title: "Volume 50%") { model.setVolume(0.5, for: app.id) },
            RetroMenuItem(title: "Open effects") { model.openEffects = app.id },
            RetroMenuItem(title: "Bypass effects", checked: rack.bypass) {
                model.updateRack(app) { $0.bypass.toggle() }
            },
            RetroMenuItem(title: "Clear effects") { model.updateRack(app) { $0 = EffectRack() } },
        ]
    }
}

/// Reads the meter in its own view so 30 updates a second redraw only this.
private struct LevelScope: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin
    let id: String

    var body: some View {
        SpectrumView(bands: model.meters.meter(id).bands)
            .frame(width: 66, height: 13)
            .padding(2)
            .background(skin.color(\.display))
    }
}
