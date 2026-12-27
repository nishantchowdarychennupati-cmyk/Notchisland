import SwiftUI

/// Shown once after an update: the handful of things worth knowing about.
struct WhatsNewView: View {
    static let version = "10.2"
    let onDone: () -> Void
    @State private var shown = false
    /// macOS withdraws Accessibility with every update of an app that isn't signed by a registered developer.
    @State private var needsAccess = PermissionRepair.needsAccessibility
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    static var height: CGFloat { PermissionRepair.needsAccessibility ? 610 : 540 }
    @State private var height = WhatsNewView.height

    private struct Item: Identifiable {
        let symbol: String
        let color: Color
        let title: String
        let text: String
        var id: String { title }
    }

    private let items = [
        Item(symbol: "display", color: .indigo, title: "Desk Display",
             text: "Step away and your Mac becomes a clock, a record player or a board of widgets. Forty looks; press ⌃⌥⌘D to see it."),
        Item(symbol: "opticaldisc.fill", color: .blue, title: "A room for your records",
             text: "A sunlit room or an evening one, on the desktop and the lock screen, with your cover on the stand and lyrics on the wall."),
        Item(symbol: "square.grid.3x3.square", color: .purple, title: "Fifty widgets",
             text: "Three boards to fill as you like, in eight kinds of glass, in Settings → Widget Studio."),
        Item(symbol: "hammer.fill", color: .orange, title: "Jobs you can see from across the room",
             text: "Builds, renders and coding agents light up the display when they’re done or need you."),
        Item(symbol: "eye.fill", color: .green, title: "Breaks with manners",
             text: "Eye and stretch breaks that wait for your calls, and a posture reminder if you want one.")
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
            if height > 540 {
                HStack(spacing: 12) {
                    Image(systemName: needsAccess ? "hand.raised.fill" : "checkmark.circle.fill")
                        .font(.system(size: 18)).foregroundStyle(needsAccess ? Color.orange : Color.green)
                        .contentTransition(.symbolEffect(.replace))
                    Text(needsAccess ? "macOS asks for Accessibility again after an update. The volume display, notifications and windows need it."
                         : "Accessibility is allowed. You’re all set.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if needsAccess { Button("Allow…") { MediaKeyInterceptor.requestPermission() } }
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
