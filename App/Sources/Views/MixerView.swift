import MixerEngine
import SwiftUI

/// The floating mixer: title bar, deck and app rack over the wallpaper.
struct MixerView: View {
    @Environment(MixerModel.self) var model

    var body: some View {
        let skin = model.skin
        VStack(spacing: 7) {
            TitleBar()
            if let app = openApp {
                EffectsRackView(app: app)
                    .id(app.id)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                VStack(spacing: 7) {
                    DeckView()
                    StatusBanner()
                    AppList()
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
            Footer()
        }
        .padding(10)
        .animation(model.visual.motionAmount > 0 ? .spring(response: 0.38, dampingFraction: 0.8) : nil,
                   value: model.openEffects)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { BackdropView() }
        .menuHost(model.mixerMenus)
        .clipShape(RoundedRectangle(cornerRadius: max(skin.corner, 6), style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: max(skin.corner, 6), style: .continuous)
                .strokeBorder(.black.opacity(0.55), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .modifier(Squash(impact: model.motion.impact, amount: model.visual.motionAmount))
        .environment(\.skin, skin)
        .background(WindowVisibility { model.setViewVisible("window", $0) })
    }

    private var openApp: MixerApp? {
        guard let id = model.openEffects else { return nil }
        return model.snapshot.apps.first { $0.id == id } ?? model.lastSeen(id)
    }
}

/// A little give when the window hits the edge of the screen.
private struct Squash: ViewModifier {
    let impact: Impact
    let amount: Double

    struct Value {
        var squeeze = 0.0
    }

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Value(), trigger: impact.count) { view, value in
            view.scaleEffect(x: impact.horizontal ? 1 - value.squeeze : 1,
                             y: impact.vertical ? 1 - value.squeeze : 1,
                             anchor: UnitPoint(x: impact.anchorX, y: impact.anchorY))
        } keyframes: { _ in
            KeyframeTrack(\.squeeze) {
                CubicKeyframe(0.055 * amount, duration: 0.07)
                SpringKeyframe(0, duration: 0.45, spring: .bouncy)
            }
        }
    }
}

private struct TitleBar: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin

    var body: some View {
        RetroPanel(title: nil) {
            HStack(spacing: 5) {
                HStack(spacing: 0) {
                    TitleStrip(title: "Volume Mixer")
                }
                .padding(4)
                .background(skin.color(\.title))
                .overlay { DragHandle(motion: model.motion) }
                .accessibilityElement()
                .accessibilityLabel("Volume Mixer title bar. Drag to move the window.")

                let bouncing = model.motion.mode == .bounce
                Button {
                    model.motion.setMode(bouncing ? .float : .bounce)
                } label: {
                    HStack(spacing: 4) {
                        LED(on: bouncing, color: skin.color(\.accent))
                        Text("DVD")
                    }
                }
                .buttonStyle(RetroButtonStyle(lit: bouncing))
                .disabled(model.visual.reduceMotion)
                .retroTip(bouncing ? "Stop bouncing" : "Start bouncing")
                .accessibilityLabel("Bounce around the screen")
                .accessibilityValue(bouncing ? "On" : "Off")

                RetroDropdown(title: model.motion.mode.title, label: "Movement", width: 56) {
                    MovementMode.allCases.map { mode in
                        RetroMenuItem(title: mode.title, checked: mode == model.motion.mode) {
                            model.motion.setMode(mode)
                        }
                    }
                }

                Button("_") { model.minimiseMixer() }
                    .buttonStyle(RetroButtonStyle(minWidth: 18))
                    .accessibilityLabel("Minimise")
                Button("X") { model.closeMixer() }
                    .buttonStyle(RetroButtonStyle(minWidth: 18))
                    .accessibilityLabel("Close")
            }
            .padding(-4)
        }
        .zIndex(1)
    }
}

private struct AppList: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin

    var body: some View {
        let snapshot = model.snapshot
        Group {
            if snapshot.isLoading {
                message("Scanning", "Looking for audio...")
            } else if snapshot.defaultOutputID == nil {
                message("No output", "Connect speakers or headphones.")
            } else if snapshot.apps.isEmpty && snapshot.otherApps.isEmpty {
                message("Silence", "Apps appear here when they play audio.")
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(snapshot.apps) { app in
                            AppCard(app: app)
                                .transition(.scale(scale: 0.8, anchor: .top).combined(with: .opacity))
                        }
                        if !snapshot.otherApps.isEmpty {
                            RetroPanel(title: "Also playing") {
                                RetroDropdown(title: "Add an app", label: "Add an application", width: 180) {
                                    snapshot.otherApps.map { app in
                                        RetroMenuItem(title: app.name) { model.addApp(app.id) }
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(.bottom, 6)
                    .animation(.spring(response: 0.35, dampingFraction: 0.72), value: snapshot.apps.map(\.id))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func message(_ title: String, _ text: String) -> some View {
        RetroPanel(title: title) {
            VStack(spacing: 8) {
                PixelAlienRow(playing: [false, false, false]).frame(width: 90)
                Text(text).font(skin.uiFont(12))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }
}

private struct Footer: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin

    var body: some View {
        RetroPanel(title: nil) {
            HStack(spacing: 6) {
                LCD {
                    PixelText(status, pixel: 1.5, color: skin.color(\.displayText))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .overlay { DragHandle(motion: model.motion) }
                Button("SKIN") { model.cycleSkin() }
                    .buttonStyle(RetroButtonStyle())
                    .retroTip("Next skin")
                    .accessibilityLabel("Switch to the next skin")
                Button("OPTIONS") { model.openSettings() }
                    .buttonStyle(RetroButtonStyle())
            }
            .padding(-4)
        }
    }

    private var status: String {
        switch model.snapshot.captureStatus {
        case .idle: "Apps at 100% are untouched"
        case .verifying: "Checking audio access..."
        case .active: "Audio engine live"
        case .blocked: "Audio access needed"
        }
    }
}
