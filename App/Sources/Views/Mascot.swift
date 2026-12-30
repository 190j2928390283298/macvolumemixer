import MixerCore
import MixerEngine
import SwiftUI

/// The Radioactive Alien: an original green head with speaker pods, drawn in code so every
/// part can react. Cones follow the bass and treble, the mouth shows the spectrum, the
/// antennae light when apps play and the eyes follow the output volume.
struct MascotView: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin
    @State var winked = false

    var body: some View {
        let meters = model.meters
        let moving = model.visual.motionAmount
        let low = average(meters.bands.prefix(6)) * moving
        let high = average(meters.bands.suffix(8)) * moving
        let playing = model.snapshot.apps.filter(\.isPlaying).count
        let volume = model.snapshot.masterVolume ?? 0.5
        let muted = model.snapshot.masterMuted == true
        let level = Double(meters.level)

        Canvas { context, size in
            let unit = min(size.width / 440, size.height / 200)
            context.translateBy(x: (size.width - 440 * unit) / 2, y: (size.height - 200 * unit) / 2)
            context.scaleBy(x: unit, y: unit)
            drawStruts(context)
            drawPod(context, x: 62, push: low, lamp: playing > 0)
            drawPod(context, x: 378, push: high, lamp: playing > 1)
            drawAntennae(context, playing: playing)
            drawHead(context)
            drawEyes(context, volume: volume, level: level, muted: muted)
            drawMouth(context, bands: meters.bands)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Sparks.flourish()
            winked = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(260))
                winked = false
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Alien mascot, \(playing) \(playing == 1 ? "app" : "apps") playing")
    }

    private func average(_ values: ArraySlice<Float>) -> Double {
        values.isEmpty ? 0 : Double(values.reduce(0, +)) / Double(values.count)
    }

    private var plastic: Gradient {
        Gradient(colors: [skin.color(\.faceHigh), skin.color(\.face), skin.color(\.faceLow)])
    }

    private func glossy(_ context: GraphicsContext, _ path: Path, center: CGPoint, radius: CGFloat) {
        context.fill(path, with: .radialGradient(plastic, center: center, startRadius: 2, endRadius: radius))
        context.stroke(path, with: .color(Color(hex: "#0B2600")), lineWidth: 2)
    }

    private func drawStruts(_ context: GraphicsContext) {
        for x in [96.0, 290.0] {
            let bar = Path(roundedRect: CGRect(x: x, y: 86, width: 54, height: 30), cornerRadius: 9)
            glossy(context, bar, center: CGPoint(x: x + 27, y: 90), radius: 36)
        }
    }

    private func drawPod(_ context: GraphicsContext, x: CGFloat, push: Double, lamp: Bool) {
        let pod = Path(roundedRect: CGRect(x: x - 52, y: 22, width: 104, height: 162), cornerRadius: 46)
        glossy(context, pod, center: CGPoint(x: x - 18, y: 46), radius: 150)
        for (y, radius) in [(CGFloat(72), CGFloat(34)), (138, 29)] {
            let ring = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            context.fill(ring, with: .linearGradient(Gradient(colors: [Color(hex: "#F4F4F4"), Color(hex: "#6B6B6B")]),
                                                     startPoint: CGPoint(x: x - radius, y: y - radius),
                                                     endPoint: CGPoint(x: x + radius, y: y + radius)))
            let cone = radius * 0.72 * (1 + CGFloat(push) * 0.3)
            context.fill(Path(ellipseIn: CGRect(x: x - cone, y: y - cone, width: cone * 2, height: cone * 2)),
                         with: .radialGradient(Gradient(colors: [Color(hex: "#555555"), Color(hex: "#0A0A0A")]),
                                               center: CGPoint(x: x, y: y), startRadius: 0, endRadius: cone))
            let cap = cone * 0.36
            context.fill(Path(ellipseIn: CGRect(x: x - cap, y: y - cap, width: cap * 2, height: cap * 2)),
                         with: .radialGradient(Gradient(colors: [.white, Color(hex: "#3A3A3A")]),
                                               center: CGPoint(x: x - cap / 3, y: y - cap / 3),
                                               startRadius: 0, endRadius: cap * 1.4))
        }
        led(context, at: CGPoint(x: x, y: 172), on: lamp, color: skin.color(\.accent2))
    }

    private func led(_ context: GraphicsContext, at point: CGPoint, on: Bool, color: Color) {
        if on {
            context.fill(Path(ellipseIn: CGRect(x: point.x - 10, y: point.y - 10, width: 20, height: 20)),
                         with: .radialGradient(Gradient(colors: [color.opacity(0.8), .clear]),
                                               center: point, startRadius: 1, endRadius: 10))
        }
        let dot = Path(ellipseIn: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9))
        context.fill(dot, with: .color(on ? color : Color(hex: "#16300A")))
        context.stroke(dot, with: .color(.black), lineWidth: 1)
    }

    private func drawAntennae(_ context: GraphicsContext, playing: Int) {
        for (index, side) in [CGFloat(-1), 1].enumerated() {
            var stalk = Path()
            stalk.move(to: CGPoint(x: 220 + side * 40, y: 34))
            stalk.addQuadCurve(to: CGPoint(x: 220 + side * 96, y: 12), control: CGPoint(x: 220 + side * 62, y: -2))
            context.stroke(stalk, with: .color(skin.color(\.faceLow)), lineWidth: 6)
            context.stroke(stalk, with: .color(skin.color(\.faceHigh)), lineWidth: 2)
            led(context, at: CGPoint(x: 220 + side * 96, y: 12), on: playing > index, color: skin.color(\.accent))
        }
    }

    private func drawHead(_ context: GraphicsContext) {
        var head = Path()
        head.move(to: CGPoint(x: 220, y: 10))
        head.addCurve(to: CGPoint(x: 312, y: 80), control1: CGPoint(x: 282, y: 8), control2: CGPoint(x: 314, y: 40))
        head.addCurve(to: CGPoint(x: 220, y: 196), control1: CGPoint(x: 308, y: 128), control2: CGPoint(x: 258, y: 194))
        head.addCurve(to: CGPoint(x: 128, y: 80), control1: CGPoint(x: 182, y: 194), control2: CGPoint(x: 132, y: 128))
        head.addCurve(to: CGPoint(x: 220, y: 10), control1: CGPoint(x: 126, y: 40), control2: CGPoint(x: 158, y: 8))
        glossy(context, head, center: CGPoint(x: 190, y: 48), radius: 170)
        context.fill(Path(ellipseIn: CGRect(x: 170, y: 17, width: 82, height: 26)),
                     with: .linearGradient(Gradient(colors: [.white.opacity(0.8), .white.opacity(0)]),
                                           startPoint: CGPoint(x: 210, y: 17), endPoint: CGPoint(x: 210, y: 43)))
    }

    private func drawEyes(_ context: GraphicsContext, volume: Double, level: Double, muted: Bool) {
        for side in [CGFloat(-1), 1] {
            var eye = context
            eye.translateBy(x: 220 + side * 42, y: 88)
            eye.rotate(by: .degrees(Double(side) * -24))
            let closed = winked && side > 0
            let height: CGFloat = closed || muted ? 8 : 34
            let shape = Path(ellipseIn: CGRect(x: -31, y: -height / 2, width: 62, height: height))
            eye.fill(shape, with: .color(Color(hex: "#030803")))
            eye.stroke(shape, with: .color(Color(hex: "#0B2600")), lineWidth: 2)
            guard height > 20 else { continue }
            eye.fill(shape, with: .radialGradient(
                Gradient(colors: [skin.color(\.accent).opacity(min(level * 1.4, 0.9)), .clear]),
                center: .zero, startRadius: 0, endRadius: 28))
            let glint = CGFloat(volume - 0.5) * 24
            eye.fill(Path(ellipseIn: CGRect(x: glint - 9, y: -10, width: 12, height: 8)), with: .color(.white))
            eye.fill(Path(ellipseIn: CGRect(x: glint + 6, y: 2, width: 4, height: 4)),
                     with: .color(.white.opacity(0.7)))
        }
    }

    private func drawMouth(_ context: GraphicsContext, bands: [Float]) {
        let frame = CGRect(x: 180, y: 130, width: 80, height: 38)
        let screen = Path(roundedRect: frame, cornerRadius: 9)
        context.fill(screen, with: .color(skin.color(\.display)))
        context.stroke(screen, with: .color(skin.color(\.faceLow)), lineWidth: 3)
        let count = 12
        for i in 0..<count {
            let value = CGFloat(bands.isEmpty ? 0 : bands[i * bands.count / count])
            let height = max(value * 30, 2)
            context.fill(Path(CGRect(x: frame.minX + 5 + CGFloat(i) * 6, y: frame.midY - height / 2,
                                     width: 4, height: height)),
                         with: .color(skin.color(value > 0.7 ? \.accent2 : \.accent)))
        }
    }
}

/// A row of little pixel aliens, one per listed app, lit while that app plays.
struct PixelAlienRow: View {
    @Environment(\.skin) var skin
    let playing: [Bool]

    private static let art = ["..####..", ".######.", "##.##.##", "########", ".######.", "..#..#..", ".#.##.#.", "#......#"]

    var body: some View {
        Canvas { context, size in
            let slots = max(Int(size.width / 28), 1)
            for slot in 0..<slots {
                let lit = slot < playing.count && playing[slot]
                let present = slot < playing.count
                var path = Path()
                for (y, row) in Self.art.enumerated() {
                    for (x, cell) in row.enumerated() where cell == "#" {
                        path.addRect(CGRect(x: CGFloat(slot * 28 + x * 2 + 6), y: CGFloat(y * 2) + (lit ? 0 : 2),
                                            width: 2, height: 2))
                    }
                }
                context.fill(path, with: .color(skin.color(lit ? \.accent : \.accent2)
                    .opacity(lit ? 1 : present ? 0.5 : 0.14)))
            }
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }
}
