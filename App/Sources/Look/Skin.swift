import SwiftUI

/// Everything that makes one skin look different from another. Loaded from Resources/Skins.
struct Skin: Codable, Equatable, Identifiable {
    enum Panel: String, Codable { case bevel, plastic, wire }
    enum ButtonForm: String, Codable { case square, capsule, cut }
    enum KnobForm: String, Codable { case metal, glossy, flat }
    enum FaderCap: String, Codable { case grooved, bulb, cone }
    enum Visualiser: String, Codable { case bars, blobs, dots }
    enum Header: String, Codable { case deck, alien, cyber }
    enum Typeface: String, Codable { case standard, rounded, mono }
    enum Backdrop: String, Codable { case sky, slime, grid }

    var id: String
    var name: String
    var tagline: String
    var panel: Panel
    var button: ButtonForm
    var knob: KnobForm
    var fader: FaderCap
    var visualiser: Visualiser
    var header: Header
    var font: Typeface
    var corner: Double
    var backdrop: Backdrop

    // Colours as #RRGGBB.
    var face, faceHigh, faceLow, text, dim, display, displayText, accent, accent2, title, titleText, window: String

    static let allIDs = ["cloudscape", "alien", "acid"]

    static let all: [Skin] = allIDs.compactMap(load)

    static func named(_ id: String) -> Skin {
        all.first { $0.id == id } ?? fallback
    }

    private static func load(_ id: String) -> Skin? {
        guard let url = Bundle.main.url(forResource: id, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Skin.self, from: data)
    }

    /// Used only if a skin file is missing or damaged, so the app can still be operated.
    static let fallback = Skin(
        id: "cloudscape", name: "Cloudscape", tagline: "", panel: .bevel, button: .square, knob: .metal,
        fader: .grooved, visualiser: .bars, header: .deck, font: .standard, corner: 4, backdrop: .sky,
        face: "#9BA2B4", faceHigh: "#E6EAF2", faceLow: "#474D63", text: "#0D1020", dim: "#343A52",
        display: "#0B1433", displayText: "#CFE0FF", accent: "#39FF4A", accent2: "#FFB52E",
        title: "#20264A", titleText: "#FFFFFF", window: "#2A3052")

    func color(_ path: KeyPath<Skin, String>) -> Color { Color(hex: self[keyPath: path]) }

    func uiFont(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        let design: Font.Design
        switch font {
        case .standard: design = .default
        case .rounded: design = .rounded
        case .mono: design = .monospaced
        }
        return .system(size: size, weight: weight, design: design)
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
    static let defaultValue = Skin.fallback
}

extension EnvironmentValues {
    var skin: Skin {
        get { self[SkinKey.self] }
        set { self[SkinKey.self] = newValue }
    }
}
