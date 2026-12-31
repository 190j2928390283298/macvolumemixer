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
                var y = size.height - 2
                var filled: CGFloat = 0
                while filled < level && y >= 0 {
                    context.fill(Path(CGRect(x: x, y: y, width: max(width - 1, 1), height: 2)),
                                 with: .color(filled > 0.75 ? hot : accent))
                    y -= 3
                    filled += 3 / size.height
                }
            }
        }
        .accessibilityHidden(true)
    }
}
