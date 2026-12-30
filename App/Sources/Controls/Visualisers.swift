import SwiftUI

/// Spectrum bars driven by the app's real audio.
struct SpectrumView: View {
    @Environment(\.skin) var skin
    let bands: [Float]

    var body: some View {
        Canvas { context, size in
            guard !bands.isEmpty else { return }
            let width = size.width / CGFloat(bands.count)
            let accent = skin.color(\.accent), hot = skin.color(\.accent2)
            for (index, raw) in bands.enumerated() {
                let level = CGFloat(min(max(raw, 0), 1))
                let x = CGFloat(index) * width
                switch skin.visualiser {
                case .bars:
                    var y = size.height - 2
                    var filled: CGFloat = 0
                    while filled < level && y >= 0 {
                        context.fill(Path(CGRect(x: x, y: y, width: max(width - 1, 1), height: 2)),
                                     with: .color(filled > 0.75 ? hot : accent))
                        y -= 3
                        filled += 3 / size.height
                    }
                case .blobs:
                    let height = max(level * size.height, 2)
                    let bar = CGRect(x: x + 0.5, y: size.height - height, width: max(width - 2, 2), height: height)
                    context.fill(Path(roundedRect: bar, cornerRadius: bar.width / 2),
                                 with: .color(level > 0.75 ? hot : accent))
                case .dots:
                    let step: CGFloat = 4
                    let rows = Int(size.height / step)
                    for row in 0..<max(rows, 1) {
                        let on = CGFloat(row) / CGFloat(max(rows, 1)) < level
                        context.fill(Path(CGRect(x: x + width / 2 - 1, y: size.height - CGFloat(row + 1) * step,
                                                 width: 2, height: 2)),
                                     with: .color(accent.opacity(on ? 1 : 0.14)))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
