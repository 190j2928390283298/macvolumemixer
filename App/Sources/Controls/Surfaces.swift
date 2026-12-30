import SwiftUI

/// Rectangle with two corners sliced off, for the cyber skin.
struct CutShape: InsettableShape {
    var cut: CGFloat = 6
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let c = min(cut, min(r.width, r.height) / 2)
        var path = Path()
        path.move(to: CGPoint(x: r.minX + c, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        path.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        path.closeSubpath()
        return path
    }

    func inset(by amount: CGFloat) -> CutShape {
        var shape = self
        shape.insetAmount += amount
        return shape
    }
}

/// The two-tone edge of Windows 98 hardware: light from the top left when raised.
struct BevelEdge: View {
    let light: Color
    let dark: Color
    var pressed = false
    var width: CGFloat = 2

    var body: some View {
        Canvas { context, size in
            let w = width
            var top = Path()
            top.addLines([.zero, CGPoint(x: size.width, y: 0), CGPoint(x: size.width - w, y: w),
                          CGPoint(x: w, y: w), CGPoint(x: w, y: size.height - w), CGPoint(x: 0, y: size.height)])
            top.closeSubpath()
            var bottom = Path()
            bottom.addLines([CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height),
                             CGPoint(x: w, y: size.height - w), CGPoint(x: size.width - w, y: size.height - w),
                             CGPoint(x: size.width - w, y: w), CGPoint(x: size.width, y: 0)])
            bottom.closeSubpath()
            context.fill(top, with: .color(pressed ? dark : light))
            context.fill(bottom, with: .color(pressed ? light : dark))
        }
        .allowsHitTesting(false)
    }
}

/// The body of a button or cap in the current skin.
struct SkinSurface: View {
    @Environment(\.skin) var skin
    var pressed = false
    var lit = false

    var body: some View {
        switch skin.button {
        case .square:
            ZStack {
                LinearGradient(colors: pressed ? [skin.color(\.faceLow), skin.color(\.face)]
                               : [skin.color(\.faceHigh), skin.color(\.face)],
                               startPoint: .top, endPoint: .bottom)
                BevelEdge(light: .white.opacity(0.85), dark: skin.color(\.faceLow), pressed: pressed, width: 1.5)
            }
        case .capsule:
            ZStack {
                Capsule().fill(RadialGradient(
                    colors: lit ? [.white, skin.color(\.accent)] : [skin.color(\.faceHigh), skin.color(\.face)],
                    center: .init(x: 0.4, y: pressed ? 0.7 : 0.25), startRadius: 1, endRadius: 40))
                if !pressed {
                    Capsule().fill(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.05)],
                                                  startPoint: .top, endPoint: .bottom))
                        .padding(.horizontal, 5).padding(.top, 2).padding(.bottom, 11)
                }
                Capsule().strokeBorder(skin.color(\.faceLow), lineWidth: 1.5)
            }
        case .cut:
            ZStack {
                CutShape().fill(lit || pressed ? skin.color(\.accent2) : skin.color(\.face))
                CutShape().strokeBorder(skin.color(\.accent2), lineWidth: 1)
            }
        }
    }
}

struct LED: View {
    let on: Bool
    var color: Color = .green
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(on ? color : color.opacity(0.18))
            .overlay(Circle().fill(.white.opacity(on ? 0.8 : 0.15)).frame(width: size * 0.3, height: size * 0.3)
                .offset(x: -size * 0.12, y: -size * 0.14))
            .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 0.8))
            .frame(width: size, height: size)
            .shadow(color: on ? color : .clear, radius: on ? 4 : 0)
            .animation(.easeOut(duration: 0.15), value: on)
            .accessibilityHidden(true)
    }
}

/// A recessed glass screen.
struct LCD<Content: View>: View {
    @Environment(\.skin) var skin
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(6)
            .background {
                ZStack {
                    skin.color(\.display)
                    Canvas { context, size in
                        var lines = Path()
                        for y in stride(from: CGFloat(0), to: size.height, by: 3) {
                            lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
                        }
                        context.fill(lines, with: .color(.white.opacity(0.045)))
                    }
                    LinearGradient(colors: [.white.opacity(0.1), .clear], startPoint: .top, endPoint: .center)
                }
                .clipShape(RoundedRectangle(cornerRadius: min(skin.corner, 8)))
            }
            .overlay {
                if skin.panel == .bevel {
                    BevelEdge(light: .white.opacity(0.8), dark: skin.color(\.faceLow), pressed: true)
                } else {
                    RoundedRectangle(cornerRadius: min(skin.corner, 8))
                        .strokeBorder(skin.color(skin.panel == .wire ? \.accent2 : \.faceLow),
                                      lineWidth: skin.panel == .wire ? 1 : 2)
                }
            }
    }
}

/// The striped, glossy or hazard-taped strip along the top of a panel.
struct TitleStrip: View {
    @Environment(\.skin) var skin
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            decoration
            PixelText(title, pixel: 1.5, color: skin.color(\.titleText))
                .fixedSize()
            decoration
        }
        .frame(height: 11)
        .frame(maxWidth: .infinity)
    }

    private var decoration: some View {
        Canvas { context, size in
            switch skin.panel {
            case .bevel:
                for y in [size.height * 0.3, size.height * 0.65] {
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 2)),
                                 with: .color(Color(hex: "#D9C98A")))
                    context.fill(Path(CGRect(x: 0, y: y + 2, width: size.width, height: 1)),
                                 with: .color(.black.opacity(0.5)))
                }
            case .plastic:
                for x in stride(from: CGFloat(3), to: size.width - 3, by: 8) {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: size.height / 2 - 2, width: 4, height: 4)),
                                 with: .color(skin.color(\.faceHigh)))
                }
            case .wire:
                var stripes = Path()
                for x in stride(from: -size.height, to: size.width, by: 9) {
                    stripes.addLines([CGPoint(x: x, y: size.height), CGPoint(x: x + size.height, y: 0),
                                      CGPoint(x: x + size.height + 4, y: 0), CGPoint(x: x + 4, y: size.height)])
                    stripes.closeSubpath()
                }
                context.fill(stripes, with: .color(skin.color(\.titleText)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A floating window-within-the-window.
struct RetroPanel<Content: View>: View {
    @Environment(\.skin) var skin
    var title: String?
    var glow = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            if let title {
                TitleStrip(title: title)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(skin.color(\.title))
            }
            content.padding(8)
        }
        .foregroundStyle(skin.color(\.text))
        .background { surface }
        .clipShape(shape)
        .overlay { edge }
        .shadow(color: glow ? skin.color(\.accent).opacity(0.7) : .black.opacity(0.35),
                radius: glow ? 7 : 5, x: 0, y: glow ? 0 : 3)
    }

    private var shape: AnyShape {
        switch skin.panel {
        case .bevel: AnyShape(RoundedRectangle(cornerRadius: skin.corner))
        case .plastic: AnyShape(RoundedRectangle(cornerRadius: skin.corner, style: .continuous))
        case .wire: AnyShape(CutShape(cut: 10))
        }
    }

    @ViewBuilder private var surface: some View {
        switch skin.panel {
        case .bevel:
            LinearGradient(colors: [skin.color(\.faceHigh), skin.color(\.face), skin.color(\.face)],
                           startPoint: .top, endPoint: .bottom)
        case .plastic:
            ZStack {
                LinearGradient(colors: [skin.color(\.faceHigh), skin.color(\.face), skin.color(\.faceLow)],
                               startPoint: .top, endPoint: .bottom)
                RoundedRectangle(cornerRadius: skin.corner - 4, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center))
                    .padding(4)
            }
        case .wire:
            skin.color(\.face).opacity(0.94)
        }
    }

    @ViewBuilder private var edge: some View {
        switch skin.panel {
        case .bevel:
            BevelEdge(light: .white.opacity(0.9), dark: skin.color(\.faceLow))
        case .plastic:
            RoundedRectangle(cornerRadius: skin.corner, style: .continuous)
                .strokeBorder(skin.color(\.faceLow), lineWidth: 2.5)
                .allowsHitTesting(false)
        case .wire:
            ZStack {
                CutShape(cut: 10).strokeBorder(skin.color(\.accent2), lineWidth: 1.5)
                CutShape(cut: 8).strokeBorder(skin.color(\.faceLow), lineWidth: 1).padding(3)
            }
            .allowsHitTesting(false)
        }
    }
}

/// Buttons that travel when pressed and throw a spark.
struct RetroButtonStyle: ButtonStyle {
    var lit = false
    var minWidth: CGFloat = 24
    var height: CGFloat = 20

    func makeBody(configuration: Configuration) -> some View {
        Key(configuration: configuration, lit: lit, minWidth: minWidth, height: height)
    }

    private struct Key: View {
        @Environment(\.skin) var skin
        @Environment(\.isEnabled) var isEnabled
        let configuration: Configuration
        let lit: Bool
        let minWidth: CGFloat
        let height: CGFloat

        var body: some View {
            let pressed = configuration.isPressed
            let inverted = skin.button == .cut && (lit || pressed)
            configuration.label
                .font(skin.uiFont(10, .bold))
                .foregroundStyle(inverted ? skin.color(\.face) : skin.color(\.text))
                .offset(x: pressed ? 1 : 0, y: pressed ? 1 : 0)
                .padding(.horizontal, 7)
                .frame(minWidth: minWidth, minHeight: height)
                .background { SkinSurface(pressed: pressed, lit: lit) }
                .contentShape(Rectangle())
                .scaleEffect(pressed ? 0.94 : 1)
                .opacity(isEnabled ? 1 : 0.45)
                .animation(.spring(response: 0.18, dampingFraction: 0.55), value: pressed)
                .onChange(of: pressed) { _, now in
                    if now { Sparks.click() }
                }
        }
    }
}

/// A small latching switch with its own lamp.
struct RetroToggle: View {
    @Environment(\.skin) var skin
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 6) {
                LED(on: isOn, color: skin.color(\.accent))
                Text(title)
            }
        }
        .buttonStyle(RetroButtonStyle(lit: false))
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}
