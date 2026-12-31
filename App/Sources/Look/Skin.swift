import SwiftUI

/// The colours and shapes of the sky look.
struct Skin {
    let corner = 4.0

    // Colours as #RRGGBB.
    let face = "#9BA2B4", faceHigh = "#E6EAF2", faceLow = "#474D63", text = "#0D1020"
    let display = "#0B1433", displayText = "#CFE0FF", accent = "#39FF4A", accent2 = "#FFB52E"
    let title = "#20264A", titleText = "#FFFFFF", window = "#2A3052"

    func color(_ path: KeyPath<Skin, String>) -> Color { Color(hex: self[keyPath: path]) }

    func uiFont(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight)
    }
}

extension Color {
    init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xFF00FF
        self.init(.sRGB, red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255,
                  blue: Double(value & 255) / 255)
    }
}

private struct SkinKey: EnvironmentKey {
    static let defaultValue = Skin()
}

extension EnvironmentValues {
    var skin: Skin {
        get { self[SkinKey.self] }
        set { self[SkinKey.self] = newValue }
    }
}
