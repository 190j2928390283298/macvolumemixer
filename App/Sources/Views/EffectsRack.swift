import MixerCore
import MixerEngine
import SwiftUI

private func decibels(_ v: Double) -> String { String(format: "%+.1fdB", v) }
private func hertz(_ v: Double) -> String { v >= 1000 ? String(format: "%.1fk", v / 1000) : "\(Int(v.rounded()))" }
private func millis(_ v: Double) -> String { "\(Int(v.rounded()))ms" }

/// The effects of one application. Nothing here touches any other app.
struct EffectsRackView: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin
    let app: MixerApp

    @State var expanded: Set<EffectKind> = []

    var body: some View {
        let rack = model.rack(for: app)
        VStack(spacing: 6) {
            header(rack)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(rack.order, id: \.self) { kind in
                        module(kind, rack: rack)
                    }
                }
                .padding(.bottom, 6)
                .animation(.spring(response: 0.35, dampingFraction: 0.75), value: rack.order)
            }
        }
        .onAppear {
            let enabled = rack.order.filter { rack.isEnabled($0) }
            expanded = Set(enabled.isEmpty ? Array(rack.order.prefix(1)) : enabled)
        }
    }

    private func change(_ body: (inout EffectRack) -> Void) {
        model.updateRack(app, body)
    }

    private func header(_ rack: EffectRack) -> some View {
        RetroPanel(title: "FX rack") {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Button("\u{25C0} BACK") { model.openEffects = nil }
                        .buttonStyle(RetroButtonStyle())
                        .keyboardShortcut(.cancelAction)
                    AppIconView(path: app.bundlePath, size: 20)
                    Text(app.name).font(skin.uiFont(12, .bold)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    RetroToggle(title: "BYPASS", isOn: Binding(get: { rack.bypass },
                                                              set: { value in change { $0.bypass = value } }))
                }
                HStack(spacing: 6) {
                    RetroDropdown(title: "Presets", label: "Effect presets for \(app.name)", width: 110) {
                        presetItems()
                    }
                    Button("SAVE") { _ = model.savePreset(for: app) }
                        .buttonStyle(RetroButtonStyle())
                        .retroTip("Save this rack as a preset for \(app.name)")
                    Button("RESET ALL") { change { $0 = EffectRack() } }
                        .buttonStyle(RetroButtonStyle())
                    Spacer(minLength: 0)
                    LCD {
                        PixelText(rack.isActive ? "PROCESSING" : "DRY", pixel: 1.5,
                                  color: skin.color(rack.isActive ? \.accent : \.displayText))
                    }
                }
            }
        }
    }

    private func presetItems() -> [RetroMenuItem] {
        let rack = model.rack(for: app)
        var items = EffectRack.factoryPresets.map { preset in
            RetroMenuItem(title: preset.name, checked: rack == preset.value) { change { $0 = preset.value } }
        }
        for name in model.presetNames(for: app) {
            items.append(RetroMenuItem(title: name, checked: rack == model.rackPreset(name, for: app)) {
                model.recallPreset(name, for: app)
            })
        }
        for name in model.presetNames(for: app) {
            items.append(RetroMenuItem(title: "Delete \(name)") { model.deletePreset(name, for: app) })
        }
        return items
    }

    private func tint(_ kind: EffectKind) -> Color {
        switch kind {
        case .eq: skin.color(\.accent)
        case .reverb: Color(hex: "#27D7FF")
        case .delay: Color(hex: "#FF9D1E")
        case .distortion: Color(hex: "#FF3B5C")
        }
    }

    private func module(_ kind: EffectKind, rack: EffectRack) -> some View {
        let open = expanded.contains(kind)
        let on = rack.isEnabled(kind)
        return RetroPanel(title: nil, glow: on && !rack.bypass) {
            VStack(spacing: 8) {
                HStack(spacing: 5) {
                    Button {
                        change { $0.setEnabled(kind, !on) }
                        if !on { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { _ = expanded.insert(kind) } }
                    } label: {
                        HStack(spacing: 4) {
                            LED(on: on, color: tint(kind))
                            Text(on ? "ON" : "OFF")
                        }
                    }
                    .buttonStyle(RetroButtonStyle(minWidth: 44))
                    .accessibilityLabel("\(kind.title) power")
                    .accessibilityValue(on ? "On" : "Off")

                    PixelText(kind.title, pixel: 1.5, color: skin.color(\.displayText))
                        .padding(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(skin.color(\.display))
                        .overlay(alignment: .leading) { Rectangle().fill(tint(kind)).frame(width: 3) }

                    Button("\u{25B2}") { change { $0.move(kind, by: -1) } }
                        .buttonStyle(RetroButtonStyle())
                        .disabled(rack.order.first == kind)
                        .accessibilityLabel("Move \(kind.title) earlier in the chain")
                    Button("\u{25BC}") { change { $0.move(kind, by: 1) } }
                        .buttonStyle(RetroButtonStyle())
                        .disabled(rack.order.last == kind)
                        .accessibilityLabel("Move \(kind.title) later in the chain")
                    Button("RST") { change { $0.reset(kind) } }
                        .buttonStyle(RetroButtonStyle())
                        .accessibilityLabel("Reset \(kind.title)")
                    Button(open ? "\u{2212}" : "+") {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                            if open { expanded.remove(kind) } else { expanded.insert(kind) }
                        }
                    }
                    .buttonStyle(RetroButtonStyle())
                    .accessibilityLabel(open ? "Collapse \(kind.title)" : "Expand \(kind.title)")
                }
                if open {
                    Group {
                        switch kind {
                        case .eq: EQModule(rack: rack, tint: tint(kind), change: change)
                        case .reverb: ReverbModule(rack: rack, tint: tint(kind), change: change)
                        case .delay: DelayModule(rack: rack, tint: tint(kind), change: change)
                        case .distortion: DistortionModule(rack: rack, tint: tint(kind), change: change)
                        }
                    }
                    .opacity(on && !rack.bypass ? 1 : 0.6)
                    .transition(.scale(scale: 0.92, anchor: .top).combined(with: .opacity))
                }
            }
        }
    }
}

private typealias Change = ((inout EffectRack) -> Void) -> Void

private struct EQModule: View {
    @Environment(\.skin) var skin
    let rack: EffectRack
    let tint: Color
    let change: Change

    @State var selected = 4

    var body: some View {
        VStack(spacing: 8) {
            LCD { ResponseCurve(rack: rack, tint: tint).frame(height: 56) }
            HStack(spacing: 6) {
                RetroDropdown(title: "Presets", label: "Equaliser presets", width: 80) {
                    EQSettings.presets.map { preset in
                        RetroMenuItem(title: preset.name, checked: rack.eq.bands == preset.value.bands) {
                            change {
                                var value = preset.value
                                value.mix = $0.eq.mix
                                $0.eq = value
                            }
                        }
                    }
                }
                Spacer()
                Text("BAND \(selected + 1)").font(skin.uiFont(9, .heavy))
            }
            HStack(alignment: .top, spacing: 0) {
                band("PRE", value: rack.eq.preamp, highlighted: false) { value in change { $0.eq.preamp = value } }
                Rectangle().fill(skin.color(\.faceLow)).frame(width: 1, height: 90).padding(.horizontal, 3)
                ForEach(rack.eq.bands.indices, id: \.self) { index in
                    band(hertz(rack.eq.bands[index].frequency), value: rack.eq.bands[index].gain,
                         highlighted: index == selected) { value in
                        selected = index
                        change { if index < $0.eq.bands.count { $0.eq.bands[index].gain = value } }
                    }
                }
            }
            if rack.eq.bands.indices.contains(selected) {
                let index = selected
                HStack(spacing: 10) {
                    Knob(title: "Freq", value: rack.eq.bands[index].frequency,
                         scale: ControlScale(range: 20...18000, logarithmic: true),
                         reset: EQBandSetting.classicFrequencies[index], format: hertz) { value in
                        change { $0.eq.bands[index].frequency = value }
                    }
                    Knob(title: "Width", value: rack.eq.bands[index].q,
                         scale: ControlScale(range: 0.3...8, logarithmic: true), reset: 1.2,
                         format: { String(format: "Q %.1f", $0) }) { value in
                        change { $0.eq.bands[index].q = value }
                    }
                    Spacer()
                    Knob(title: "Wet", value: rack.eq.mix, reset: 1) { value in change { $0.eq.mix = value } }
                }
            }
        }
    }

    private func band(_ label: String, value: Double, highlighted: Bool,
                      set: @escaping (Double) -> Void) -> some View {
        VStack(spacing: 3) {
            Fader(value: value, scale: ControlScale(range: -12...12), vertical: true,
                  label: "\(label) gain", readout: decibels(value), onChange: set)
                .frame(height: 90)
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(highlighted ? skin.color(\.displayText) : skin.color(\.text))
                .background(highlighted ? skin.color(\.display) : .clear)
                .fixedSize()
        }
        .frame(maxWidth: .infinity)
    }
}

/// The frequency response, from the same maths that filters the audio.
private struct ResponseCurve: View {
    let rack: EffectRack
    let tint: Color

    private static let frequencies: [Double] = (0..<90).map { index in
        25.0 * pow(720.0, Double(index) / 89.0)
    }

    var body: some View {
        let response = EffectMath.eqResponse(rack, at: Self.frequencies)
        Canvas { context, size in
            var grid = Path()
            for db in [-12.0, 0, 12] {
                let y = size.height / 2 - CGFloat(db / 18) * size.height / 2
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(.white.opacity(0.18)), lineWidth: 1)
            var curve = Path()
            for (i, db) in response.enumerated() {
                let point = CGPoint(x: size.width * CGFloat(i) / CGFloat(response.count - 1),
                                    y: size.height / 2 - CGFloat(min(max(db, -18), 18) / 18) * size.height / 2)
                if i == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
            }
            context.stroke(curve, with: .color(tint), lineWidth: 2)
        }
        .accessibilityLabel("Equaliser frequency response")
    }
}

private struct ReverbModule: View {
    let rack: EffectRack
    let tint: Color
    let change: Change

    var body: some View {
        let r = rack.reverb
        VStack(spacing: 8) {
            LCD {
                // A picture of the tail: room sets the spacing, decay the length, damping the fade.
                Canvas { context, size in
                    let start = CGFloat(r.preDelay / 200) * size.width * 0.2
                    let spacing = 3 + CGFloat(r.room) * 7
                    var x = start
                    var index = 0
                    while x < size.width {
                        let seconds = Double((x - start) / size.width) * 6
                        let level = CGFloat(pow(10, -3 * seconds / r.decay))
                        let height = max(level * size.height * CGFloat(0.55 + 0.45 * Double((index * 7) % 5) / 4), 1)
                        context.fill(Path(CGRect(x: x, y: size.height - height, width: 2, height: height)),
                                     with: .color(tint.opacity(1 - r.damping * Double(x / size.width))))
                        x += spacing
                        index += 1
                    }
                }
                .frame(height: 34)
                .accessibilityHidden(true)
            }
            HStack(spacing: 0) {
                Knob(title: "Room", value: r.room, reset: 0.5) { v in change { $0.reverb.room = v } }
                Spacer()
                Knob(title: "Decay", value: r.decay, scale: ControlScale(range: 0.2...10, logarithmic: true),
                     reset: 1.8, format: { String(format: "%.1fs", $0) }) { v in change { $0.reverb.decay = v } }
                Spacer()
                Knob(title: "Damping", value: r.damping, reset: 0.4) { v in change { $0.reverb.damping = v } }
                Spacer()
                Knob(title: "Pre-delay", value: r.preDelay, scale: ControlScale(range: 0...200), reset: 20,
                     format: millis) { v in change { $0.reverb.preDelay = v } }
                Spacer()
                Knob(title: "Wet", value: r.mix, reset: 0.25) { v in change { $0.reverb.mix = v } }
            }
        }
    }
}

private struct DelayModule: View {
    @Environment(\.skin) var skin
    let rack: EffectRack
    let tint: Color
    let change: Change

    var body: some View {
        let d = rack.delay
        VStack(spacing: 8) {
            LCD {
                HStack(spacing: 8) {
                    Canvas { context, size in
                        var level = 1.0
                        var x: CGFloat = 0
                        let spacing = max(CGFloat(d.effectiveTime / 2000) * size.width, 4)
                        while x < size.width && level > 0.03 {
                            let height = CGFloat(level) * size.height
                            context.fill(Path(CGRect(x: x, y: (size.height - height) / 2, width: 3, height: height)),
                                         with: .color(tint))
                            level *= x == 0 ? d.mix * 1.6 : d.feedback
                            x += spacing
                        }
                    }
                    .frame(height: 30)
                    .accessibilityHidden(true)
                    PixelText(millis(d.effectiveTime), pixel: 2, color: tint)
                }
            }
            HStack(spacing: 6) {
                RetroToggle(title: "TEMPO SYNC", isOn: Binding(get: { d.synced },
                                                              set: { v in change { $0.delay.synced = v } }))
                if d.synced {
                    RetroDropdown(title: d.division.rawValue, label: "Note length", width: 50) {
                        NoteDivision.allCases.map { division in
                            RetroMenuItem(title: division.rawValue, checked: division == d.division) {
                                change { $0.delay.division = division }
                            }
                        }
                    }
                }
                Spacer()
            }
            HStack(spacing: 0) {
                if d.synced {
                    Knob(title: "BPM", value: d.bpm, scale: ControlScale(range: 40...240), reset: 120,
                         format: { "\(Int($0.rounded()))" }) { v in change { $0.delay.bpm = v.rounded() } }
                } else {
                    Knob(title: "Time", value: d.time, scale: ControlScale(range: 20...2000, logarithmic: true),
                         reset: 320, format: millis) { v in change { $0.delay.time = v } }
                }
                Spacer()
                Knob(title: "Feedback", value: d.feedback, scale: ControlScale(range: 0...0.95), reset: 0.35) { v in
                    change { $0.delay.feedback = v }
                }
                Spacer()
                Knob(title: "Wet", value: d.mix, reset: 0.25) { v in change { $0.delay.mix = v } }
            }
        }
    }
}

private struct DistortionModule: View {
    let rack: EffectRack
    let tint: Color
    let change: Change

    var body: some View {
        let d = rack.distortion
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                LCD {
                    // Input across, output up.
                    Canvas { context, size in
                        var curve = Path()
                        let gain = pow(10, d.drive * 32 / 20)
                        let steps = pow(2, 12 - 10 * d.drive)
                        for i in 0...80 {
                            let input = Double(i) / 40 - 1
                            let shaped: Double
                            switch d.mode {
                            case .soft: shaped = tanh(input * gain)
                            case .hard: shaped = min(max(input * gain, -0.7), 0.7)
                            case .fold: shaped = sin(input * gain * .pi / 2)
                            case .crush: shaped = (input * steps).rounded() / steps
                            }
                            let out = input + (shaped * d.level - input) * d.mix
                            let point = CGPoint(x: size.width * CGFloat(i) / 80,
                                                y: size.height / 2 - CGFloat(out) * size.height / 2.2)
                            if i == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
                        }
                        context.stroke(curve, with: .color(tint), lineWidth: 1.5)
                    }
                    .frame(width: 90, height: 56)
                    .accessibilityHidden(true)
                }
                VStack(spacing: 4) {
                    ForEach(DistortionMode.allCases, id: \.self) { mode in
                        Button {
                            change { $0.distortion.mode = mode }
                        } label: {
                            HStack(spacing: 4) {
                                LED(on: d.mode == mode, color: tint, size: 5)
                                Text(mode.title)
                            }
                        }
                        .buttonStyle(RetroButtonStyle(minWidth: 62, height: 14))
                        .accessibilityAddTraits(d.mode == mode ? .isSelected : [])
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 0) {
                Knob(title: "Drive", value: d.drive, reset: 0.35) { v in change { $0.distortion.drive = v } }
                Spacer()
                Knob(title: "Tone", value: d.tone, reset: 0.6) { v in change { $0.distortion.tone = v } }
                Spacer()
                Knob(title: "Output", value: d.level, reset: 0.7) { v in change { $0.distortion.level = v } }
                Spacer()
                Knob(title: "Wet", value: d.mix, reset: 1) { v in change { $0.distortion.mix = v } }
            }
        }
    }
}
