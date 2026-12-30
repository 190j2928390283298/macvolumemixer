import MixerEngine
import SwiftUI

struct MixerView: View {
    @Environment(MixerModel.self) var model

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                OutputPicker()
                MasterRowView()
            }
            .padding(16)

            Divider()

            StatusBanner().padding([.horizontal, .top], 12)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack {
                Text(footnote).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.openSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("Settings")
                .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(minWidth: 400, minHeight: 360)
        .background(VisualEffectBackground().ignoresSafeArea())
        .background(WindowVisibility { model.setViewVisible("window", $0) })
    }

    @ViewBuilder private var content: some View {
        let snapshot = model.snapshot
        if snapshot.isLoading {
            ProgressView("Looking for audio…")
        } else if snapshot.defaultOutputID == nil {
            ContentUnavailableView("No Output Device", systemImage: "speaker.badge.exclamationmark",
                                   description: Text("Connect speakers or headphones."))
        } else if snapshot.apps.isEmpty && snapshot.otherApps.isEmpty {
            ContentUnavailableView("Nothing Is Playing", systemImage: "speaker.zzz",
                                   description: Text("Apps appear here when they play audio."))
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(snapshot.apps) { app in
                        AppRowView(app: app)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if !snapshot.otherApps.isEmpty {
                        Text("Also playing")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                        ForEach(snapshot.otherApps) { app in
                            HStack {
                                AppIconView(path: app.bundlePath, size: 24)
                                Text(app.name)
                                Spacer()
                                Button("Add") { model.addApp(app.id) }.controlSize(.small)
                            }
                            .padding(.horizontal, 12)
                        }
                    }
                }
                .padding(12)
                .animation(.snappy, value: snapshot.apps.map(\.id))
            }
        }
    }

    private var footnote: String {
        switch model.snapshot.captureStatus {
        case .idle: "Apps at 100% are left untouched"
        case .verifying: "Checking audio access…"
        case .active: "Adjusting app audio"
        case .blocked: "Audio access needed"
        }
    }
}
