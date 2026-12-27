import SwiftUI

/// Shown once after an update: the handful of things worth knowing about.
struct WhatsNewView: View {
    static let version = "10.1"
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
        Item(symbol: "lock.fill", color: .blue, title: "A full-size player on the lock screen",
             text: "The whole picture of what’s playing, never cropped, with the song’s progress, controls and volume."),
        Item(symbol: "opticaldisc.fill", color: .purple, title: "Vinyl",
             text: "A turning record in place of the wallpaper while music plays. Choose it in Settings → Lock Screen, for the desktop too."),
        Item(symbol: "quote.bubble.fill", color: .pink, title: "Lyrics while it’s locked",
             text: "The words follow the song beside the player. Click a line to go there."),
        Item(symbol: "macwindow", color: .orange, title: "A new Settings window",
             text: "An overview to start from, grouped pages, and a live preview of your lock screen."),
        Item(symbol: "photo.fill", color: .green, title: "Covers stay in their place",
             text: "Wide video pictures no longer spill over the song’s title as the island opens.")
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
