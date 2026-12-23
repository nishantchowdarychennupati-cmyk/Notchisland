import SwiftUI

/// Shown once after an update: the handful of things worth knowing about.
struct WhatsNewView: View {
    static let version = "9.0"
    let onDone: () -> Void
    @State private var shown = false

    private struct Item: Identifiable {
        let symbol: String
        let color: Color
        let title: String
        let text: String
        var id: String { title }
    }

    private let items = [
        Item(symbol: "sparkles", color: .pink, title: "New motion",
             text: "The island pours out of the notch, album art flies into the player, and a second activity splits off like a drop."),
        Item(symbol: "hand.draw.fill", color: .blue, title: "Pull to open",
             text: "Pull down on the notch with two fingers to open it, push up to close it. It follows your fingers all the way."),
        Item(symbol: "square.grid.2x2.fill", color: .orange, title: "Redesigned tabs",
             text: "A month view in Agenda, real clock faces in World, a timer dial you can turn, and bigger widgets on the Dashboard."),
        Item(symbol: "camera.viewfinder", color: .green, title: "Screenshot cards",
             text: "A new screenshot drops down from the notch. Drag it anywhere, copy it or bin it without leaving what you’re doing."),
        Item(symbol: "keyboard.fill", color: .purple, title: "From the keyboard",
             text: "Open the island with its shortcut, then use the arrow keys, Space and Esc.")
    ]

    var body: some View {
        VStack(spacing: 0) {
            Text("What’s New in NotchIsland")
                .font(.system(size: 26, weight: .bold))
                .padding(.top, 48)
                .padding(.bottom, 26)
            VStack(alignment: .leading, spacing: 20) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HStack(alignment: .top, spacing: 16) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(item.color)
                            .frame(width: 38, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.system(size: 13, weight: .semibold))
                            Text(item.text).font(.system(size: 13)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .opacity(shown ? 1 : 0)
                    .offset(y: shown ? 0 : 14)
                    .animation(.spring(response: 0.55, dampingFraction: 0.85).delay(0.1 + Double(index) * 0.07), value: shown)
                }
            }
            .padding(.horizontal, 44)
            Spacer(minLength: 16)
            Button(action: onDone) { Text("Continue").frame(width: 180) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.bottom, 28)
        }
        .frame(width: 480, height: 540)
        .onAppear { shown = true }
    }
}
