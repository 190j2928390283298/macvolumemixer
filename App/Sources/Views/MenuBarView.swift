import MixerEngine
import SwiftUI

struct MenuBarView: View {
    @Environment(MixerModel.self) var model

    var body: some View {
        let skin = model.skin
        let apps = model.snapshot.apps
        VStack(spacing: 7) {
            RetroPanel(title: "Volume Mixer") {
                MasterStrip(width: 86)
            }

            StatusBanner()

            RetroPanel(title: "Apps") {
                if apps.isEmpty {
                    Text("Nothing is playing")
                        .font(skin.uiFont(12))
                        .frame(maxWidth: .infinity, minHeight: 40)
                } else {
                    // MenuBarExtra collapses an unsized ScrollView, so give it an explicit height.
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(apps) { CompactRow(app: $0) }
                        }
                    }
                    .frame(height: min(CGFloat(apps.count) * 34, 272))
                }
            }

            RetroPanel(title: nil) {
                HStack(spacing: 6) {
                    Button("MIXER") { model.openMixer() }
                    Button("BOUNCE!") {
                        model.openMixer()
                        model.motion.setMode(.bounce)
                    }
                    .disabled(model.visual.reduceMotion)
                    Button("OPTIONS") { model.openSettings() }
                    Spacer()
                    Button("QUIT") { NSApp.terminate(nil) }
                        .keyboardShortcut("q")
                }
                .buttonStyle(RetroButtonStyle())
            }
        }
        .padding(9)
        .frame(width: 350)
        // Room for the output menu even when the list is short.
        .frame(minHeight: 270, alignment: .top)
        .background { BackdropView() }
        .menuHost(model.menuBarMenus)
        .environment(\.skin, skin)
        .background(WindowVisibility { model.setViewVisible("menu", $0) })
    }
}

private struct CompactRow: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin
    let app: MixerApp

    var body: some View {
        HStack(spacing: 7) {
            AppIconView(path: app.bundlePath, size: 20)
            Text(app.name)
                .font(skin.uiFont(11, .bold))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 80, alignment: .leading)
            Fader(value: app.volume, label: "\(app.name) volume",
                  readout: "\(Int((app.volume * 100).rounded()))%",
                  onEditing: { model.setEditing(app.id, $0) },
                  onChange: { model.setVolume($0, for: app.id) })
                .opacity(app.isMuted ? 0.45 : 1)
            PercentReadout(value: app.volume)
            MuteButton(isMuted: app.isMuted, volume: app.volume, label: app.name) {
                model.toggleMute(app)
            }
        }
        .frame(height: 28)
    }
}
