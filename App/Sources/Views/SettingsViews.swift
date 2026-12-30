import SwiftUI

private enum SettingsTab: String, CaseIterable {
    case looks = "Looks", motion = "Motion", audio = "Audio", general = "General"
}

struct SettingsView: View {
    @Environment(MixerModel.self) var model
    @State var tab = SettingsTab.looks

    var body: some View {
        let skin = model.skin
        VStack(spacing: 8) {
            RetroPanel(title: "Options") {
                HStack(spacing: 6) {
                    ForEach(SettingsTab.allCases, id: \.self) { item in
                        Button {
                            tab = item
                        } label: {
                            HStack(spacing: 4) {
                                LED(on: tab == item, color: skin.color(\.accent), size: 6)
                                Text(item.rawValue.uppercased())
                            }
                        }
                        .buttonStyle(RetroButtonStyle(lit: tab == item, minWidth: 80, height: 24))
                        .accessibilityAddTraits(tab == item ? .isSelected : [])
                    }
                }
                .frame(maxWidth: .infinity)
            }
            ScrollView {
                VStack(spacing: 8) {
                    switch tab {
                    case .looks: LooksSettings()
                    case .motion: MotionSettings()
                    case .audio: AudioSettings()
                    case .general: GeneralSettings()
                    }
                }
                .padding(.bottom, 8)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .id(tab)
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: tab)
        }
        .padding(10)
        .frame(width: 470, height: 540)
        .background { BackdropView() }
        .menuHost(model.settingsMenus)
        .environment(\.skin, skin)
    }
}

/// A labelled group with controls stacked inside.
private struct OptionGroup<Content: View>: View {
    @Environment(\.skin) var skin
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        RetroPanel(title: title) {
            VStack(alignment: .leading, spacing: 8) { content }
                .font(skin.uiFont(12))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct SliderRow: View {
    let title: String
    let value: Double
    var range: ClosedRange<Double> = 0...1
    let onChange: (Double) -> Void

    var body: some View {
        let scale = ControlScale(range: range)
        HStack(spacing: 8) {
            Text(title).frame(width: 130, alignment: .leading)
            Fader(value: value, scale: scale, label: title,
                  readout: "\(Int((scale.position(value) * 100).rounded()))%", onChange: onChange)
        }
    }
}

private struct LooksSettings: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin

    var body: some View {
        let visual = model.visual
        @Bindable var v = model.visual

        OptionGroup(title: "Skin") {
            ForEach(Skin.all) { option in
                Button {
                    visual.skinID = option.id
                } label: {
                    HStack(spacing: 8) {
                        LED(on: visual.skinID == option.id, color: skin.color(\.accent))
                        HStack(spacing: 0) {
                            ForEach([option.face, option.faceHigh, option.display, option.accent], id: \.self) { hex in
                                Rectangle().fill(Color(hex: hex)).frame(width: 12, height: 16)
                            }
                        }
                        .border(.black)
                        Text(option.name)
                        Text(option.tagline).font(skin.uiFont(10, .regular)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(RetroButtonStyle(minWidth: 380, height: 26))
                .accessibilityAddTraits(visual.skinID == option.id ? .isSelected : [])
            }
        }

        OptionGroup(title: "Background") {
            HStack {
                RetroDropdown(title: visual.background.title, label: "Background", width: 120) {
                    BackgroundSource.allCases
                        .filter { $0 != .custom || model.backdrop.custom != nil }
                        .map { source in
                            RetroMenuItem(title: source.title, checked: source == visual.background) {
                                visual.background = source
                            }
                        }
                }
                Button("CHOOSE PICTURE...") { model.chooseBackground() }
                    .buttonStyle(RetroButtonStyle())
                Button("RESTORE DEFAULT") { model.restoreDefaultBackground() }
                    .buttonStyle(RetroButtonStyle())
            }
            if let message = model.backdrop.message {
                Text(message)
            }
            HStack(spacing: 6) {
                Text("Scaling").frame(width: 130, alignment: .leading)
                ForEach(BackgroundFit.allCases, id: \.self) { fit in
                    Button(fit.title) { visual.backgroundFit = fit }
                        .buttonStyle(RetroButtonStyle(lit: visual.backgroundFit == fit, minWidth: 50))
                        .accessibilityAddTraits(visual.backgroundFit == fit ? .isSelected : [])
                }
            }
            SliderRow(title: "Position across", value: visual.backgroundX, range: -1...1) { visual.backgroundX = $0 }
            SliderRow(title: "Position up/down", value: visual.backgroundY, range: -1...1) { visual.backgroundY = $0 }
            SliderRow(title: "Dimming", value: visual.backgroundDim, range: 0...0.75) { visual.backgroundDim = $0 }
        }

        OptionGroup(title: "Animation") {
            if visual.reduceMotion {
                Text("Reduce Motion is on in macOS, so movement and particles are off.")
            }
            SliderRow(title: "Animation intensity", value: visual.animationIntensity) { visual.animationIntensity = $0 }
            HStack {
                RetroToggle(title: "FIREWORKS", isOn: $v.fireworks)
                RetroToggle(title: "CLICK SPARKS", isOn: $v.clickSparks)
                RetroToggle(title: "VISUALISERS", isOn: $v.visualisers)
            }
            RetroToggle(title: "ANIMATE APPS I HAVEN'T CHANGED", isOn: $v.listenToAll)
                .disabled(!visual.visualisers)
            Text("While the mixer is on screen this listens to every playing app, so macOS shows its "
                 + "recording indicator. Nothing is saved or sent.")
                .font(skin.uiFont(10, .regular))
                .fixedSize(horizontal: false, vertical: true)
            Button("RESET LOOKS") { model.visual.reset() }
                .buttonStyle(RetroButtonStyle())
        }
    }
}

private struct MotionSettings: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin

    var body: some View {
        let visual = model.visual
        @Bindable var v = model.visual

        OptionGroup(title: "Right now") {
            HStack(spacing: 6) {
                ForEach(MovementMode.allCases, id: \.self) { mode in
                    Button(mode.title.uppercased()) {
                        model.openMixer()
                        model.motion.setMode(mode)
                    }
                    .buttonStyle(RetroButtonStyle(lit: model.motion.mode == mode, minWidth: 90, height: 24))
                    .disabled(visual.reduceMotion && mode != .still)
                    .accessibilityAddTraits(model.motion.mode == mode ? .isSelected : [])
                }
            }
            Text("Drag the title bar at any time to take over from bouncing.")
                .font(skin.uiFont(10, .regular))
        }
        OptionGroup(title: "Behaviour") {
            RetroToggle(title: "BOUNCE WHEN THE MIXER OPENS", isOn: $v.bounceOnLaunch)
            RetroToggle(title: "FLOATY MOVEMENT WHEN DRAGGED", isOn: $v.floatingPhysics)
            RetroToggle(title: "HOLD STILL UNDER THE POINTER", isOn: $v.holdWhileHovered)
            SliderRow(title: "Movement intensity", value: visual.movementIntensity) { visual.movementIntensity = $0 }
            if visual.reduceMotion {
                Text("Reduce Motion is on in macOS, so the window stays where you put it.")
            }
        }
    }
}

private struct AudioSettings: View {
    @Environment(MixerModel.self) var model
    @State var confirmReset = false
    @State var confirmEffects = false

    var body: some View {
        @Bindable var model = model

        OptionGroup(title: "Output") {
            MasterStrip(width: 170)
        }
        OptionGroup(title: "Memory") {
            RetroToggle(title: "REMEMBER APP VOLUMES", isOn: $model.rememberVolumes)
            RetroToggle(title: "REMEMBER APP EFFECTS", isOn: $model.rememberEffects)
            RetroToggle(title: "ADD NEW APPS AUTOMATICALLY", isOn: $model.autoDetect)
            HStack {
                Button("RESET ALL VOLUMES...") { confirmReset = true }
                    .confirmationDialog("Reset every app to 100% and unmuted?", isPresented: $confirmReset) {
                        Button("Reset", role: .destructive) { model.resetVolumes() }
                    }
                Button("RESET ALL EFFECTS...") { confirmEffects = true }
                    .confirmationDialog("Remove every app's effects?", isPresented: $confirmEffects) {
                        Button("Reset", role: .destructive) { model.resetAllEffects() }
                    }
            }
            .buttonStyle(RetroButtonStyle())
        }
        OptionGroup(title: "Status") {
            Text("Audio driver: not needed (built into macOS)")
            Text("App audio access: \(access)")
            Button("OPEN PRIVACY & SECURITY...") { model.openPrivacySettings() }
                .buttonStyle(RetroButtonStyle())
        }
        OptionGroup(title: "Troubleshooting") {
            HStack {
                Button("RUN AUDIO TEST") { model.runAudioTest() }
                    .disabled(model.isTesting)
                Button("COPY DIAGNOSTICS") { model.copyDiagnostics() }
            }
            .buttonStyle(RetroButtonStyle())
            if let message = model.testMessage {
                Text(message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var access: String {
        switch model.snapshot.captureStatus {
        case .idle: "Not in use"
        case .verifying: "Checking..."
        case .active: "Working"
        case .blocked: "Blocked"
        }
    }
}

private struct GeneralSettings: View {
    @Environment(MixerModel.self) var model

    var body: some View {
        @Bindable var model = model

        OptionGroup(title: "Startup") {
            RetroToggle(title: "LAUNCH AT LOGIN", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }))
            if let message = model.loginItemMessage {
                Text(message)
            }
            RetroToggle(title: "START MINIMISED TO THE MENU BAR", isOn: $model.startMinimised)
        }
    }
}
