import MixerCore
import MixerEngine
import SwiftUI

/// The top unit of the mixer: master display and output.
struct DeckView: View {
    @Environment(MixerModel.self) var model
    @Environment(\.skin) var skin

    private var volumeText: String {
        guard let volume = model.snapshot.masterVolume else { return "--" }
        return model.snapshot.masterMuted == true ? "MUTE" : "\(Int((volume * 100).rounded()))"
    }

    private var playingText: String {
        let names = model.snapshot.apps.filter(\.isPlaying).map(\.name)
        return names.isEmpty ? "Nothing is playing" : "Now playing: " + names.joined(separator: " + ")
    }

    private var effectsCount: Int {
        model.snapshot.apps.filter { model.rack(for: $0).isActive }.count
    }

    var body: some View {
        RetroPanel(title: "Master") {
            VStack(spacing: 8) {
                LCD {
                    VStack(spacing: 6) {
                        HStack(alignment: .bottom, spacing: 12) {
                            PixelText(volumeText, pixel: 4, color: skin.color(\.displayText))
                                .frame(width: 100, alignment: .trailing)
                            SpectrumView(bands: model.meters.bands).frame(height: 36)
                            VStack(alignment: .leading, spacing: 4) {
                                PixelText("Apps \(model.snapshot.apps.count)", pixel: 1.5,
                                          color: skin.color(\.displayText))
                                PixelText("FX \(effectsCount)", pixel: 1.5,
                                          color: skin.color(effectsCount > 0 ? \.accent : \.displayText))
                            }
                            .frame(width: 70, alignment: .leading)
                        }
                        Marquee(text: playingText, width: 46, pixel: 1.5, color: skin.color(\.accent),
                                moving: model.visual.motionAmount > 0)
                    }
                    .frame(maxWidth: .infinity)
                }
                MasterStrip()
            }
        }
    }
}
