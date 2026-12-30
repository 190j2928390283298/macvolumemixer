import AppKit
import ImageIO
import Observation
import SwiftUI
import UniformTypeIdentifiers
import os

/// Keeps a scaled-down copy of the user's picture, so the original can be moved or deleted.
@MainActor
@Observable
final class BackdropStore {
    private(set) var custom: CGImage?
    private(set) var message: String?
    @ObservationIgnored let sky: CGImage?
    @ObservationIgnored private let log = Logger(subsystem: "com.volumemixer", category: "backdrop")

    private static var file: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("VolumeMixer", isDirectory: true).appendingPathComponent("backdrop.png")
    }

    init() {
        sky = Bundle.main.url(forResource: "cloudscape", withExtension: "jpg").flatMap { Self.load($0) }
        custom = Self.load(Self.file)
    }

    /// Decodes at most 2000 px on the long side. Handles PNG, JPEG, HEIC and anything ImageIO reads.
    private static func load(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2000,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Returns true if a new picture was chosen and stored.
    func choose() -> Bool {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a background picture"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        guard let image = Self.load(url) else {
            message = "That file couldn't be read as a picture."
            return false
        }
        do {
            try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            guard let out = CGImageDestinationCreateWithURL(Self.file as CFURL, UTType.png.identifier as CFString,
                                                            1, nil) else {
                message = "The picture couldn't be saved."
                return false
            }
            CGImageDestinationAddImage(out, image, nil)
            guard CGImageDestinationFinalize(out) else {
                message = "The picture couldn't be saved."
                return false
            }
        } catch {
            log.error("Saving backdrop failed: \(error.localizedDescription, privacy: .public)")
            message = "The picture couldn't be saved."
            return false
        }
        custom = image
        message = nil
        return true
    }

    func remove() {
        try? FileManager.default.removeItem(at: Self.file)
        custom = nil
        message = nil
    }
}

/// The wallpaper behind the floating panels. It is static, so moving the window costs nothing extra.
struct BackdropView: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin

    var body: some View {
        let visual = model.visual
        ZStack {
            switch visual.background {
            case .custom where model.backdrop.custom != nil:
                skin.color(\.window)
                picture(model.backdrop.custom!)
            case .sky:
                skySurface
            default:
                switch skin.backdrop {
                case .sky: skySurface
                case .slime: SlimeBackdrop()
                case .grid: GridBackdrop()
                }
            }
            Color.black.opacity(visual.backgroundDim)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var skySurface: some View {
        if let sky = model.backdrop.sky {
            picture(sky)
        } else {
            LinearGradient(colors: [Color(hex: "#0E48B0"), Color(hex: "#B2DBFA")], startPoint: .top, endPoint: .bottom)
        }
    }

    private func picture(_ image: CGImage) -> some View {
        let visual = model.visual
        return GeometryReader { geometry in
            let size = geometry.size
            let width = CGFloat(image.width), height = CGFloat(image.height)
            let ratios = (size.width / width, size.height / height)
            let scale = visual.backgroundFit == .fill ? max(ratios.0, ratios.1) : min(ratios.0, ratios.1)
            let drawn = CGSize(width: width * scale, height: height * scale)
            // -1...1 slides the picture across whatever does not fit (or across the spare room).
            let x = CGFloat(visual.backgroundX) * abs(drawn.width - size.width) / 2
            let y = CGFloat(visual.backgroundY) * abs(drawn.height - size.height) / 2
            Image(decorative: image, scale: 1)
                .resizable()
                .frame(width: drawn.width, height: drawn.height)
                .position(x: size.width / 2 + x, y: size.height / 2 + y)
        }
        .clipped()
    }
}

private struct SlimeBackdrop: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(hex: "#174D00"), Color(hex: "#041200")]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            // A fixed scatter of bubbles.
            for i in 0..<38 {
                let x = CGFloat((i * 137) % 101) / 101 * size.width
                let y = CGFloat((i * 71) % 97) / 97 * size.height
                let r = CGFloat(8 + (i * 29) % 46)
                let bubble = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                context.fill(bubble, with: .radialGradient(
                    Gradient(colors: [Color(hex: "#7CFF00").opacity(0.22), .clear]),
                    center: CGPoint(x: x - r / 3, y: y - r / 3), startRadius: 0, endRadius: r * 1.3))
                context.stroke(bubble, with: .color(Color(hex: "#B6FF00").opacity(0.18)), lineWidth: 1)
            }
        }
    }
}

private struct GridBackdrop: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            var lines = Path()
            for x in stride(from: CGFloat(0), through: size.width, by: 16) {
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: CGFloat(0), through: size.height, by: 16) {
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(Color(hex: "#FFF200").opacity(0.14)), lineWidth: 1)
            for i in 0..<60 {
                let x = CGFloat((i * 53) % 61) * size.width / 61
                let y = CGFloat((i * 89) % 67) * size.height / 67
                context.fill(Path(CGRect(x: x, y: y, width: 3, height: 3)),
                             with: .color(Color(hex: "#D8FF00").opacity(0.35)))
            }
        }
    }
}
