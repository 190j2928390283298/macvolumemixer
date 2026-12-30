import AppKit
import SwiftUI

struct MenuBarView: View {
    @Environment(MixerModel.self) var model

    var body: some View {
        let apps = model.snapshot.apps
        VStack(alignment: .leading, spacing: 8) {
            Text("Output").font(.headline)
            MasterRowView()

            Divider()

            StatusBanner()

            if apps.isEmpty {
                Text("Nothing is playing")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                // MenuBarExtra collapses an unsized ScrollView, so give it an explicit height.
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(apps) { AppRowView(app: $0, compact: true) }
                    }
                }
                .frame(height: min(CGFloat(apps.count) * 46, 368))
            }

            Divider()

            HStack {
                Button("Open Mixer") { model.openMixer() }
                Button("Settings…") { model.openSettings() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
        }
        .padding(12)
        .frame(width: 320)
        .background(WindowVisibility { model.setViewVisible("menu", $0) })
    }
}
