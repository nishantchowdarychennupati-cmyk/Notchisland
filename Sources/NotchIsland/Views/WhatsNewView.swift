import SwiftUI

/// Shown once after an update: the one big thing, played out on a notch, and the few others worth knowing about.
struct WhatsNewView: View {
    static let version = "13.0"
    /// Now is the first start, or the first one after an update: the welcome guide opens, or this does.
    static var isDue: Bool { !UserDefaults.standard.bool(forKey: "hasLaunchedBefore") || UserDefaults.standard.string(forKey: "whatsNewSeen") != version }
    static let size = CGSize(width: 660, height: 600)
    let updater: Updater
    /// Updates can't say where they'd come from: the page where you can.
    let onNoSource: () -> Void
    let onDone: () -> Void
    @State private var act = NotchStage.Act.closed
    /// 12.0 has a signature of its own, so macOS wants to be asked once more.
    @State private var needsAccess = PermissionRepair.needsAccessibility
    @State private var askedForAccess = PermissionRepair.needsAccessibility
    @Environment(\.accessibilityReduceMotion) private var isCalm
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private let items: [(title: String, text: String)] = [
        ("Seven new modules", "Mail, News, Home, Habits, Passwords, Workspaces and Tools. They wait behind ⋯ in the island. Right-click one to keep it in the row."),
        ("Anything you type, shorter", "Short words become whole sentences, Caps Lock becomes a key of its own, and ⌃⌥W rewrites what’s selected."),
        ("Yours alone", "One-time codes and a vault behind Touch ID. Passwords leave the clipboard after 30 seconds, and cards never enter its history."),
        ("Sound, your way", "An equaliser for everything you hear, captions under any film or call, and seven calm sounds you can mix.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NotchStage(act: act, style: .black).frame(height: 246)
            VStack(alignment: .leading, spacing: 0) {
                Text("A whole box of tools.").font(.system(size: 24, weight: .bold)).padding(.top, 26)
                Text("Measure the screen, join a long page into one picture, write down a meeting, rename a hundred files. Press ⌃⌥K and type what you need, or open Tools. What you measure, write and record stays on this Mac.")
                    .font(.system(size: 13.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 5)
                Grid(alignment: .topLeading, horizontalSpacing: 32, verticalSpacing: 18) {
                    ForEach([0, 2], id: \.self) { row in GridRow { ForEach(row..<row + 2, id: \.self) { item(items[$0]) } } }
                }
                .padding(.top, 24)
                Spacer(minLength: 12)
                HStack(spacing: 10) {
                    if askedForAccess {
                        Image(systemName: needsAccess ? "hand.raised.fill" : "checkmark.circle.fill").foregroundStyle(needsAccess ? Color.orange : Color.green).contentTransition(.symbolEffect(.replace))
                        Text(needsAccess ? "Allow \(Permission.accessibility.title) once more, and from now on it stays." : "Allowed.").font(.system(size: 12)).foregroundStyle(.secondary)
                        if needsAccess { Button("Allow…") { PermissionCenter.shared.ask(.accessibility) } }
                    }
                    Spacer(minLength: 0)
                    Button(action: onDone) { Text("Continue").frame(minWidth: 96) }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                }
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 34)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .ignoresSafeArea()
        .onReceive(recheck) { _ in if askedForAccess { needsAccess = !OtherApps.areAllowed } }
        .task { await play() }
    }

    private func item(_ item: (title: String, text: String)) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(item.title).font(.system(size: 13, weight: .semibold))
            }
            Text(item.text).font(.system(size: 12.5)).foregroundStyle(.secondary).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// Somebody types, and it's there. Once, then it rests on the last one.
    private func play() async {
        func wait(_ seconds: Double) async -> Bool { (try? await Task.sleep(for: .seconds(seconds))) != nil }
        let measure = [NotchStage.Line(symbol: "ruler.fill", color: .cyan, title: "Measure on the Screen", detail: "Tools", verb: "Start")]
        let meeting = [NotchStage.Line(symbol: "waveform", color: .purple, title: "Write Down a Meeting", detail: "Tools", verb: "Start"), .init(symbol: "captions.bubble.fill", color: .purple, title: "Live Captions", detail: "Tools", verb: "Start")]
        let export = [NotchStage.Line(symbol: "character.cursor.ibeam", color: .orange, title: "Rename Many Files", detail: "Tools", verb: "Start")]
        guard !isCalm else { act = .search("rename", export); return }
        guard await wait(0.7) else { return }
        act = .search("", [])
        guard await wait(0.8) else { return }
        for (words, lines) in [("measure", measure), ("meeting", meeting), ("rename", export)] {
            for n in 1...words.count {
                // (What it finds appears with the last letter that matters.)
                act = .search(String(words.prefix(n)), n >= min(words.count, 3) && n > words.count - 2 ? lines : [])
                guard await wait(words[words.index(words.startIndex, offsetBy: n - 1)] == " " ? 0.11 : 0.065) else { return }
            }
            guard await wait(1.7) else { return }
        }
    }
}
