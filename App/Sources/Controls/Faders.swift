import SwiftUI

/// Maps a control's value to its 0...1 travel, linearly or logarithmically.
struct ControlScale {
    let range: ClosedRange<Double>
    var logarithmic = false

    func position(_ value: Double) -> Double {
        let v = min(max(value, range.lowerBound), range.upperBound)
        if logarithmic { return log(v / range.lowerBound) / log(range.upperBound / range.lowerBound) }
        return (v - range.lowerBound) / (range.upperBound - range.lowerBound)
    }

    func value(_ position: Double) -> Double {
        let p = min(max(position, 0), 1)
        if logarithmic { return range.lowerBound * pow(range.upperBound / range.lowerBound, p) }
        return range.lowerBound + p * (range.upperBound - range.lowerBound)
    }
}

/// Keyboard and VoiceOver behaviour shared by faders and knobs.
private struct AdjustableControl: ViewModifier {
    let label: String
    let readout: String
    let step: (Double) -> Void
    @FocusState var focused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .overlay {
                if focused {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(Color.white, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                        .allowsHitTesting(false)
                }
            }
            .onKeyPress(keys: [.leftArrow, .downArrow, .rightArrow, .upArrow]) { press in
                step(press.key == .leftArrow || press.key == .downArrow ? -0.02 : 0.02)
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue(readout)
            .accessibilityAdjustableAction { direction in
                step(direction == .increment ? 0.05 : -0.05)
            }
    }
}

/// A physical slider. Vertical ones are used by the equaliser.
struct Fader: View {
    @Environment(\.skin) var skin
    let value: Double
    var scale = ControlScale(range: 0...1)
    var vertical = false
    let label: String
    var readout = ""
    var onEditing: (Bool) -> Void = { _ in }
    let onChange: (Double) -> Void

    @State var dragging = false
    @State var lastSpark = 0.0

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let cap = capSize
            let length = (vertical ? size.height - cap.height : size.width - cap.width)
            let position = scale.position(value)
            ZStack {
                track(size: size, position: position)
                capView
                    .frame(width: cap.width, height: cap.height)
                    .scaleEffect(dragging ? 1.12 : 1)
                    .position(x: vertical ? size.width / 2 : cap.width / 2 + length * CGFloat(position),
                              y: vertical ? cap.height / 2 + length * CGFloat(1 - position) : size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !dragging {
                        dragging = true
                        onEditing(true)
                        Sparks.click()
                        lastSpark = position
                    }
                    let along = vertical ? 1 - (drag.location.y - cap.height / 2) / max(length, 1)
                        : (drag.location.x - cap.width / 2) / max(length, 1)
                    let new = Double(min(max(along, 0), 1))
                    onChange(scale.value(new))
                    if abs(new - lastSpark) > 0.12 {
                        lastSpark = new
                        Sparks.zap()
                    }
                }
                .onEnded { _ in
                    dragging = false
                    onEditing(false)
                })
        }
        .frame(width: vertical ? 18 : nil, height: vertical ? nil : 18)
        .animation(.spring(response: 0.2, dampingFraction: 0.6), value: dragging)
        .modifier(AdjustableControl(label: label, readout: readout) { delta in
            onChange(scale.value(scale.position(value) + delta))
        })
    }

    private var capSize: CGSize {
        switch skin.fader {
        case .grooved: vertical ? CGSize(width: 16, height: 11) : CGSize(width: 13, height: 17)
        case .bulb: CGSize(width: 16, height: 16)
        case .cone: vertical ? CGSize(width: 16, height: 13) : CGSize(width: 13, height: 17)
        }
    }

    private func track(size: CGSize, position: Double) -> some View {
        let thickness: CGFloat = skin.fader == .cone ? 3 : 7
        return ZStack(alignment: vertical ? .bottom : .leading) {
            Capsule().fill(skin.color(\.display))
            Capsule()
                .fill(skin.color(position > 0.85 ? \.accent2 : \.accent))
                .frame(width: vertical ? nil : max(size.width * position, 0),
                       height: vertical ? max(size.height * position, 0) : nil)
                .padding(1.5)
        }
        .frame(width: vertical ? thickness : size.width, height: vertical ? size.height : thickness)
        .overlay(Capsule().strokeBorder(skin.color(\.faceLow), lineWidth: 1))
        .position(x: size.width / 2, y: size.height / 2)
    }

    @ViewBuilder private var capView: some View {
        switch skin.fader {
        case .grooved:
            ZStack {
                SkinSurface(pressed: false)
                VStack(spacing: 1.5) {
                    ForEach(0..<3, id: \.self) { _ in
                        Rectangle().fill(skin.color(\.faceLow)).frame(width: 7, height: 1)
                    }
                }
            }
        case .bulb:
            Circle()
                .fill(RadialGradient(colors: [.white, skin.color(\.accent), skin.color(\.faceLow)],
                                     center: .init(x: 0.35, y: 0.3), startRadius: 0, endRadius: 11))
                .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1))
        case .cone:
            Path { p in
                let c = capSize
                p.move(to: CGPoint(x: c.width / 2, y: 0))
                p.addLine(to: CGPoint(x: c.width, y: c.height))
                p.addLine(to: CGPoint(x: 0, y: c.height))
                p.closeSubpath()
            }
            .fill(skin.color(\.accent2))
            .overlay(Rectangle().fill(.black).frame(height: 1.5).offset(y: 2))
        }
    }
}

/// A rotary dial: drag up and down, or use the arrow keys. Double-click to reset.
struct Knob: View {
    @Environment(\.skin) var skin
    @Environment(\.isEnabled) var isEnabled
    let title: String
    let value: Double
    var scale = ControlScale(range: 0...1)
    var reset: Double?
    var format: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }
    let onChange: (Double) -> Void

    @State var start: Double?
    @State var lastSpark = 0.0

    var body: some View {
        let position = scale.position(value)
        VStack(spacing: 3) {
            ZStack {
                ForEach(0..<11, id: \.self) { tick in
                    Rectangle()
                        .fill(Double(tick) / 10 <= position + 0.001 ? skin.color(\.accent) : skin.color(\.faceLow))
                        .frame(width: 2, height: 3)
                        .offset(y: -20)
                        .rotationEffect(.degrees(-135 + 27 * Double(tick)))
                }
                dial.rotationEffect(.degrees(-135 + 270 * position))
            }
            .frame(width: 44, height: 44)
            .scaleEffect(start == nil ? 1 : 1.08)
            .animation(.spring(response: 0.22, dampingFraction: 0.55), value: start == nil)
            .animation(.spring(response: 0.15, dampingFraction: 0.8), value: position)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { drag in
                    let origin = start ?? position
                    if start == nil {
                        start = origin
                        lastSpark = origin
                        Sparks.click()
                    }
                    let new = min(max(origin + Double(drag.translation.width - drag.translation.height) / 160, 0), 1)
                    onChange(scale.value(new))
                    if abs(new - lastSpark) > 0.1 {
                        lastSpark = new
                        Sparks.zap()
                    }
                }
                .onEnded { _ in start = nil })
            .simultaneousGesture(TapGesture(count: 2).onEnded { _ in
                if let reset {
                    onChange(reset)
                    Sparks.click()
                }
            })
            Text(title.uppercased()).font(skin.uiFont(8, .heavy))
            Text(format(value))
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(skin.color(\.displayText))
                .padding(.horizontal, 4)
                .background(skin.color(\.display))
        }
        .frame(minWidth: 52)
        .opacity(isEnabled ? 1 : 0.4)
        .modifier(AdjustableControl(label: title, readout: format(value)) { delta in
            onChange(scale.value(scale.position(value) + delta))
        })
    }

    @ViewBuilder private var dial: some View {
        ZStack {
            switch skin.knob {
            case .metal:
                Circle().fill(AngularGradient(
                    colors: [skin.color(\.faceHigh), skin.color(\.faceLow), skin.color(\.faceHigh),
                             skin.color(\.faceLow), skin.color(\.faceHigh)], center: .center))
                Circle().fill(skin.color(\.face)).padding(5)
                Circle().strokeBorder(.black.opacity(0.6), lineWidth: 1)
            case .glossy:
                Circle().fill(RadialGradient(colors: [skin.color(\.faceHigh), skin.color(\.faceLow)],
                                             center: .init(x: 0.4, y: 0.35), startRadius: 0, endRadius: 22))
                Circle().strokeBorder(skin.color(\.text), lineWidth: 2)
            case .flat:
                Circle().fill(skin.color(\.display))
                Circle().strokeBorder(skin.color(\.accent2), lineWidth: 2)
                Circle().strokeBorder(skin.color(\.faceLow), lineWidth: 1).padding(6)
            }
            Capsule()
                .fill(skin.knob == .metal ? Color.black : skin.color(\.accent))
                .frame(width: 3, height: 11)
                .offset(y: -9)
        }
        .frame(width: 32, height: 32)
    }
}
