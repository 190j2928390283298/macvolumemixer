import SwiftUI

struct GeneralSettingsView: View {
    @Environment(MixerModel.self) var model
    @State var confirmReset = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }))
                if let message = model.loginItemMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Start minimised to the menu bar", isOn: $model.startMinimised)
            }
            Section("Applications") {
                Toggle("Remember application volumes", isOn: $model.rememberVolumes)
                Toggle("Automatically add new applications", isOn: $model.autoDetect)
                Button("Reset All App Volumes…") { confirmReset = true }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Reset every app to 100% and unmuted?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { model.resetVolumes() }
        }
    }
}

struct AudioSettingsView: View {
    @Environment(MixerModel.self) var model

    var body: some View {
        Form {
            Section("Output") {
                OutputPicker()
            }
            Section("Status") {
                LabeledContent("Audio driver", value: "Not needed (built into macOS)")
                LabeledContent("App audio access", value: access)
                Button("Open Privacy & Security…") { model.openPrivacySettings() }
            }
            Section("Troubleshooting") {
                Button("Run Audio Test") { model.runAudioTest() }
                    .disabled(model.isTesting)
                if let message = model.testMessage {
                    Text(message).font(.callout).textSelection(.enabled)
                }
                Button("Copy Diagnostics") { model.copyDiagnostics() }
            }
        }
        .formStyle(.grouped)
    }

    private var access: String {
        switch model.snapshot.captureStatus {
        case .idle: "Not in use"
        case .verifying: "Checking…"
        case .active: "Working"
        case .blocked: "Blocked"
        }
    }
}
