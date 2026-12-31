import SwiftUI

/// The menu bar popover: the same drawn interface in its small form.
struct MenuBarPanel: View {
    let model: MixerModel
    @State private var size = CGSize(width: 413, height: 300)

    var body: some View {
        CompactSkin(model: model, size: $size)
            .frame(width: size.width, height: size.height)
    }

    private struct CompactSkin: NSViewRepresentable {
        let model: MixerModel
        @Binding var size: CGSize

        func makeNSView(context: Context) -> SkinView {
            let view = SkinView(controller: SkinController(model: model, compact: true))
            view.onLayoutChange = { [weak view] in
                guard let view else { return }
                let skin = view.controller.size
                // The popover stays at a comfortable size on any screen.
                let scale: CGFloat = view.controller.model.visual.playerSize == 0 ? 1 : 1.5
                view.scale = scale
                size = CGSize(width: skin.width * scale, height: skin.height * scale)
            }
            view.scale = 1.5
            view.refresh()
            return view
        }

        func updateNSView(_ nsView: SkinView, context: Context) {}
    }
}
