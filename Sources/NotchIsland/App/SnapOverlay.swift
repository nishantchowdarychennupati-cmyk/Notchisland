import AppKit
import SwiftUI

/// The strip of layouts that drops down under the notch while you drag a window to the top.
/// It never takes the mouse (the window drag keeps going underneath); the hovered layout is worked
/// out from the pointer position.
final class SnapOverlay {
    private let snapper: WindowSnapper
    private let panel: NSPanel
    static let tile = NSSize(width: 74, height: 48)
    static let spacing: CGFloat = 8
    static let padding: CGFloat = 10
    static let titleHeight: CGFloat = 18

    static var size: NSSize {
        let count = CGFloat(SnapLayout.shown.count)
        return NSSize(width: count * tile.width + (count - 1) * spacing + 2 * padding,
                      height: tile.height + 2 * padding + titleHeight)
    }

    init(snapper: WindowSnapper) {
        self.snapper = snapper
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let host = NSHostingView(rootView: SnapOverlayView(snapper: snapper))
        host.sizingOptions = []
        panel.contentView = host
    }

    private var isLeaving = false

    func hideIfNeeded() {
        guard panel.isVisible, !isLeaving else { return }
        isLeaving = true
        // Once it has slipped back into the notch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self, self.isLeaving else { return }
            self.isLeaving = false
            self.panel.orderOut(nil)
        }
    }

    /// Shows/hides the strip and updates which layout is under the pointer.
    func update(mouse: NSPoint, screen: NSScreen, notchHeight: CGFloat) {
        guard snapper.isShowing else { return hideIfNeeded() }
        isLeaving = false
        let size = Self.size
        let origin = NSPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - notchHeight - size.height - 6)
        if !panel.isVisible || panel.frame.origin != origin {
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
            panel.orderFrontRegardless()
        }
        let local = NSPoint(x: mouse.x - origin.x - Self.padding, y: mouse.y - origin.y - Self.padding)
        var hovered: SnapLayout?
        // Generous vertical range: anywhere from the strip up to the top of the screen counts.
        if local.y >= -10, local.x >= 0 {
            let index = Int(local.x / (Self.tile.width + Self.spacing))
            if index < SnapLayout.shown.count { hovered = SnapLayout.shown[index] }
        }
        if snapper.hovered != hovered { snapper.hovered = hovered }
    }
}

struct SnapOverlayView: View {
    @ObservedObject var snapper: WindowSnapper

    var body: some View {
        let shown = snapper.isShowing, still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        VStack(spacing: 4) {
            Text(snapper.hovered?.title ?? "Drop on a layout")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.8))
                .frame(height: SnapOverlay.titleHeight - 4)
            HStack(spacing: SnapOverlay.spacing) {
                ForEach(SnapLayout.shown) { layout in
                    let (fx, fy, fw, fh) = layout.fractions
                    let active = snapper.hovered == layout
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.white.opacity(active ? 0.18 : 0.08))
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(active ? Color.accentColor : Color.white.opacity(0.55))
                            .frame(width: (SnapOverlay.tile.width - 10) * fw, height: (SnapOverlay.tile.height - 10) * fh)
                            .offset(x: 5 + (SnapOverlay.tile.width - 10) * fx, y: 5 + (SnapOverlay.tile.height - 10) * fy)
                    }
                    .frame(width: SnapOverlay.tile.width, height: SnapOverlay.tile.height)
                    .scaleEffect(active ? 1.08 : 1)
                    .animation(.spring(response: 0.2, dampingFraction: 0.7), value: active)
                }
            }
        }
        .padding(SnapOverlay.padding)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(0.85)))
        .scaleEffect(shown || still ? 1 : 0.86, anchor: .top)
        .offset(y: shown || still ? 0 : -18)
        .opacity(shown ? 1 : 0)
        .animation(shown ? .spring(response: 0.34, dampingFraction: 0.74) : .easeOut(duration: 0.16), value: shown)
        .environment(\.colorScheme, .dark)
    }
}
