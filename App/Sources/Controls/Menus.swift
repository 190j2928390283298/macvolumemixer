import AppKit
import Observation
import SwiftUI

struct RetroMenuItem: Identifiable {
    let id = UUID()
    var title: String
    var checked = false
    let action: () -> Void
}

struct RetroMenu {
    var items: [RetroMenuItem]
    /// Top-left corner asked for, in the host's coordinates.
    var anchor: CGRect
}

/// Menus and tooltips drawn by the app itself, so they can be skinned and animated.
/// Each window has its own host.
@MainActor
@Observable
final class MenuHost {
    static let space = "menu-host"

    private(set) var menu: RetroMenu?
    fileprivate(set) var tip: (text: String, anchor: CGRect)?

    func open(_ items: [RetroMenuItem], at anchor: CGRect) {
        tip = nil
        menu = RetroMenu(items: items, anchor: anchor)
        Sparks.flourish()
    }

    func close() { menu = nil }
}

private struct MenuHostModifier: ViewModifier {
    @Environment(\.skin) var skin
    let host: MenuHost

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { geometry in
                    ZStack(alignment: .topLeading) {
                        if let menu = host.menu {
                            Color.black.opacity(0.001)
                                .onTapGesture { host.close() }
                                .accessibilityHidden(true)
                            list(menu, in: geometry.size)
                        }
                        if let tip = host.tip, host.menu == nil {
                            tooltip(tip.text, anchor: tip.anchor, in: geometry.size)
                        }
                    }
                }
            }
            .coordinateSpace(.named(MenuHost.space))
            .environment(host)
            .animation(.spring(response: 0.24, dampingFraction: 0.68), value: host.menu != nil)
            .onExitCommand { host.close() }
    }

    private func list(_ menu: RetroMenu, in size: CGSize) -> some View {
        let width: CGFloat = 190
        let height = min(CGFloat(menu.items.count) * 23 + 34, size.height - 16)
        let x = min(max(menu.anchor.minX, 6), size.width - width - 6)
        let below = menu.anchor.maxY + 2
        let y = below + height < size.height - 6 ? below : max(menu.anchor.minY - height - 2, 6)
        return RetroPanel(title: "Menu") {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(menu.items) { item in
                        Button {
                            host.close()
                            item.action()
                        } label: {
                            HStack(spacing: 6) {
                                LED(on: item.checked, color: skin.color(\.accent), size: 6)
                                Text(item.title).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(RetroButtonStyle(minWidth: width - 40, height: 21))
                        .accessibilityAddTraits(item.checked ? .isSelected : [])
                    }
                }
            }
            .frame(height: max(height - 34, 22))
        }
        .frame(width: width)
        .offset(x: x, y: y)
        .transition(.scale(scale: 0.4, anchor: .top).combined(with: .opacity))
        .accessibilityAddTraits(.isModal)
    }

    private func tooltip(_ text: String, anchor: CGRect, in size: CGSize) -> some View {
        let width = min(CGFloat(text.count) * 6.2 + 16, 220)
        let x = min(max(anchor.midX - width / 2, 4), size.width - width - 4)
        let y = anchor.maxY + 30 < size.height ? anchor.maxY + 4 : anchor.minY - 26
        return Text(text)
            .font(.system(size: 10))
            .foregroundStyle(.black)
            .lineLimit(1)
            .frame(width: width, height: 19)
            .background(Color(hex: "#FFFFCC"))
            .border(.black, width: 1)
            .offset(x: x, y: y)
            .allowsHitTesting(false)
            .transition(.opacity)
    }
}

/// Remembers where a view is inside its menu host.
private struct HostFrame: ViewModifier {
    @Binding var frame: CGRect

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear { frame = geometry.frame(in: .named(MenuHost.space)) }
                    .onChange(of: geometry.frame(in: .named(MenuHost.space))) { _, new in frame = new }
            }
        }
    }
}

/// A button that drops a skinned menu below itself.
struct RetroDropdown: View {
    @Environment(\.skin) var skin
    @Environment(MenuHost.self) var host
    let title: String
    var label: String
    var width: CGFloat = 110
    let items: () -> [RetroMenuItem]

    @State var frame = CGRect.zero

    var body: some View {
        Button {
            host.open(items(), at: frame)
        } label: {
            HStack(spacing: 4) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Text("\u{25BC}").font(.system(size: 7))
            }
            .frame(width: width)
        }
        .buttonStyle(RetroButtonStyle())
        .modifier(HostFrame(frame: $frame))
        .accessibilityLabel("\(label): \(title)")
    }
}

private struct TooltipModifier: ViewModifier {
    @Environment(MenuHost.self) var host
    let text: String
    @State var frame = CGRect.zero
    @State var pending: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .modifier(HostFrame(frame: $frame))
            .onHover { inside in
                pending?.cancel()
                if inside {
                    pending = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(600))
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeOut(duration: 0.12)) { host.tip = (text, frame) }
                    }
                } else {
                    host.tip = nil
                }
            }
            .onDisappear {
                pending?.cancel()
                host.tip = nil
            }
            .accessibilityHint(text)
    }
}

/// Right-click (or Control-click) support for the skinned context menu.
private struct RightClickCatcher: NSViewRepresentable {
    let action: (CGPoint) -> Void

    final class Catcher: NSView {
        var action: ((CGPoint) -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            // Invisible to everything except a context click.
            guard let event = NSApp.currentEvent,
                  event.type == .rightMouseDown
                    || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            else { return nil }
            return super.hitTest(point)
        }

        override func rightMouseDown(with event: NSEvent) { report(event) }
        override func mouseDown(with event: NSEvent) { report(event) }

        private func report(_ event: NSEvent) {
            let local = convert(event.locationInWindow, from: nil)
            action?(CGPoint(x: local.x, y: isFlipped ? local.y : bounds.height - local.y))
        }
    }

    func makeNSView(context: Context) -> Catcher {
        let view = Catcher()
        view.action = action
        return view
    }

    func updateNSView(_ nsView: Catcher, context: Context) {
        nsView.action = action
    }
}

private struct ContextMenuModifier: ViewModifier {
    @Environment(MenuHost.self) var host
    let items: () -> [RetroMenuItem]
    @State var frame = CGRect.zero

    func body(content: Content) -> some View {
        content
            .modifier(HostFrame(frame: $frame))
            .overlay {
                RightClickCatcher { point in
                    host.open(items(), at: CGRect(x: frame.minX + point.x, y: frame.minY + point.y,
                                                  width: 1, height: 1))
                }
            }
            .accessibilityAction(.showMenu) { host.open(items(), at: frame) }
    }
}

extension View {
    func menuHost(_ host: MenuHost) -> some View { modifier(MenuHostModifier(host: host)) }
    func retroTip(_ text: String) -> some View { modifier(TooltipModifier(text: text)) }
    func retroContextMenu(_ items: @escaping () -> [RetroMenuItem]) -> some View {
        modifier(ContextMenuModifier(items: items))
    }
}
