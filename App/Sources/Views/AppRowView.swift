import AppKit
import MixerEngine
import SwiftUI

struct AppRowView: View {
    @Environment(MixerModel.self) var model
    let app: MixerApp
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 8 : 12) {
            AppIconView(path: app.bundlePath, size: compact ? 22 : 32)

            VStack(alignment: .leading, spacing: compact ? 0 : 2) {
                HStack(spacing: 5) {
                    Text(app.name)
                        .font(compact ? .callout : .body)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "waveform")
                        .font(.caption)
                        .foregroundStyle(.tint)
                        .symbolEffect(.variableColor.iterative, isActive: app.isPlaying && !app.isMuted)
                        .opacity(app.isPlaying ? 1 : 0)
                        .accessibilityLabel(app.isPlaying ? "Playing" : "Not playing")
                }
                Slider(value: Binding(get: { app.volume }, set: { model.setVolume($0, for: app.id) }),
                       in: 0...1,
                       onEditingChanged: { model.setEditing(app.id, $0) })
                    .controlSize(compact ? .mini : .small)
                    .opacity(app.isMuted ? 0.45 : 1)
                    .accessibilityLabel("\(app.name) volume")
                if !compact { LevelBar(id: app.id) }
            }

            Text("\(Int((app.volume * 100).rounded()))%")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)

            MuteButton(isMuted: app.isMuted, volume: app.volume, label: app.name) {
                model.toggleMute(app)
            }
        }
        .padding(.vertical, compact ? 4 : 8)
        .padding(.horizontal, compact ? 8 : 12)
        .background {
            if !compact {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5))
            }
        }
    }
}

struct MuteButton: View {
    let isMuted: Bool
    let volume: Double
    let label: String
    let action: () -> Void

    private var symbol: String {
        if isMuted || volume <= 0 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 20, height: 18)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(isMuted ? Color.red : Color.secondary)
        .help(isMuted ? "Unmute \(label)" : "Mute \(label)")
        .accessibilityLabel(isMuted ? "Unmute \(label)" : "Mute \(label)")
    }
}

/// Reads levels in its own view so meter updates redraw only the bar.
private struct LevelBar: View {
    @Environment(MixerModel.self) var model
    let id: String

    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(.tint.opacity(0.7))
                .frame(width: geometry.size.width * CGFloat(min(model.levels[id] ?? 0, 1).squareRoot()))
                .animation(.linear(duration: 0.1), value: model.levels[id])
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

struct AppIconView: View {
    let path: String?
    let size: CGFloat

    @MainActor private static var cache: [String: NSImage] = [:]

    var body: some View {
        Group {
            if let path {
                Image(nsImage: Self.icon(path)).resizable().interpolation(.high)
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary).padding(2)
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @MainActor private static func icon(_ path: String) -> NSImage {
        if let image = cache[path] { return image }
        let image = NSWorkspace.shared.icon(forFile: path)
        cache[path] = image
        return image
    }
}
