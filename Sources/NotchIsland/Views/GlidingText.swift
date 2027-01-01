import SwiftUI

/// One line. When it's too long for its place it glides past now and then, as on the iPhone, instead of ending in “…”.
struct GlidingText: View {
    let text: String
    let size: CGFloat
    let weight: Font.Weight
    @Environment(\.islandIsOpen) private var isOpen
    /// How wide it is, and how wide it may be.
    @State private var width: CGFloat = 0
    @State private var room: CGFloat = 0
    @State private var shift: CGFloat = 0
    @State private var isMoving = false

    init(_ text: String, size: CGFloat, weight: Font.Weight) {
        (self.text, self.size, self.weight) = (text, size, weight)
    }

    /// Between its end and where it begins again.
    private static let gap: CGFloat = 44
    private static let speed: CGFloat = 36

    private var line: some View { Text(text).font(.system(size: size, weight: weight)).lineLimit(1) }

    var body: some View {
        let glides = room > 0 && width > room + 1 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // (The plain line keeps the place, so everything around it stays as it is.)
        line
            .opacity(glides ? 0 : 1)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
            .background(alignment: .leading) {
                line.fixedSize().hidden().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
            .overlay(alignment: .leading) {
                if glides {
                    HStack(spacing: Self.gap) { line; line }
                        .fixedSize()
                        .offset(x: -shift)
                        .frame(width: room, alignment: .leading)
                        .mask {
                            HStack(spacing: 0) {
                                LinearGradient(colors: [.black.opacity(isMoving ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                                Color.black
                                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 22)
                            }
                            // (Room for what hangs below the line.)
                            .padding(.vertical, -4)
                        }
                        .task(id: Trip(text: text, isOpen: isOpen, distance: width + Self.gap)) { await glide(width + Self.gap) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isStaticText)
    }

    private struct Trip: Equatable { let text: String, isOpen: Bool, distance: CGFloat }

    /// First time to read the beginning, then once past, and a good while of rest. After a few times it stays where it is.
    private func glide(_ distance: CGFloat) async {
        guard isOpen else { return }
        rest()
        let time = Double(distance / Self.speed)
        for round in 0..<4 {
            try? await Task.sleep(for: .seconds(round == 0 ? 2.2 : 7))
            if Task.isCancelled { return }
            withAnimation(.easeOut(duration: 0.35)) { isMoving = true }
            withAnimation(.timingCurve(0.1, 0.04, 0.9, 0.96, duration: time)) { shift = distance }
            try? await Task.sleep(for: .seconds(time - 0.3))
            if Task.isCancelled { return }
            withAnimation(.easeIn(duration: 0.3)) { isMoving = false }
            try? await Task.sleep(for: .seconds(0.4))
            if Task.isCancelled { return }
            // The second one now stands exactly where the first began: nobody sees the change.
            rest()
        }
    }

    private func rest() {
        var atOnce = Transaction()
        atOnce.disablesAnimations = true
        withTransaction(atOnce) { shift = 0; isMoving = false }
    }
}
