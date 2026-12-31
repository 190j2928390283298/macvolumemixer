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
            if visual.background == .custom, let custom = model.backdrop.custom {
                skin.color(\.window)
                picture(custom)
            } else {
                skySurface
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
