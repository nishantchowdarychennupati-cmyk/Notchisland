import SwiftUI

/// Shown once after an update: the handful of things worth knowing about.
struct WhatsNewView: View {
    static let version = "10.4"
    let onDone: () -> Void
    @State private var shown = false
    /// macOS withdraws Accessibility with every update of an app that isn't signed by a registered developer.
    @State private var needsAccess = PermissionRepair.needsAccessibility
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private static let plain: CGFloat = 606
    static var height: CGFloat { PermissionRepair.needsAccessibility ? plain + 70 : plain }
    @State private var height = WhatsNewView.height

    private struct Item: Identifiable {
        let symbol: String
        let color: Color
        let title: String
        let text: String
        var id: String { title }
    }

    private let items = [
        Item(symbol: "play.rectangle.on.rectangle.fill", color: .pink, title: "Two players at once",
             text: "A film and a song? Click the bubble, or the icons in the player, to choose the one you control. The ① plays only that one."),
        Item(symbol: "keyboard.fill", color: .blue, title: "Type to the island",
             text: "⌃⌥K opens a line under the notch: “tea 4 min timer”, “lunch with Sam tomorrow 1pm”, “18% of 250”, “safari”, “speed test”."),
        Item(symbol: "pin.fill", color: .cyan, title: "Pin, scan and snap",
             text: "⌃⌥⇧S keeps a part of the screen above everything, ⌃⌥T also reads QR codes, and ⌃⌥ with the arrow keys moves windows."),
        Item(symbol: "sparkles", color: .orange, title: "Answer Claude from the notch",
             text: "See the command it wants to run, with Allow and Deny. Switch it on in Settings → Code & AI."),
        Item(symbol: "headphones", color: .indigo, title: "It looks after you",
             text: "Pauses when your headphones disconnect, says when the battery is full, and when an app has had its time for today."),
        Item(symbol: "hare.fill", color: .green, title: "Smoother, and permissions that work",
             text: "Cards cascade in as the island opens, the song’s progress glides, and every Allow button leads to the right switch.")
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
            if height > Self.plain {
                HStack(spacing: 12) {
                    Image(systemName: needsAccess ? "hand.raised.fill" : "checkmark.circle.fill")
                        .font(.system(size: 18)).foregroundStyle(needsAccess ? Color.orange : Color.green)
                        .contentTransition(.symbolEffect(.replace))
                    Text(needsAccess ? "macOS asks for Accessibility again after an update. The volume display, notifications and windows need it."
                         : "Accessibility is allowed. You’re all set.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if needsAccess { Button("Allow…") { PermissionCenter.shared.ask(.accessibility) } }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.1)))
                .padding(.horizontal, 32)
                .padding(.bottom, 16)
                .onReceive(recheck) { _ in needsAccess = !AXIsProcessTrusted() }
            }
            Button(action: onDone) { Text("Continue").frame(width: 180) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding(.bottom, 28)
        }
        .frame(width: 480, height: height)
        .onAppear { shown = true }
    }
}
