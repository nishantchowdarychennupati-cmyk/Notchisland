import SwiftUI

/// Shown once after an update: the one big thing, played out on a notch, and the few others worth knowing about.
struct WhatsNewView: View {
    static let version = "12.1"
    /// Now is the first start, or the first one after an update: the welcome guide opens, or this does.
    static var isDue: Bool { !UserDefaults.standard.bool(forKey: "hasLaunchedBefore") || UserDefaults.standard.string(forKey: "whatsNewSeen") != version }
    static let size = CGSize(width: 660, height: 600)
    let onDone: () -> Void
    @State private var act = NotchStage.Act.closed
    /// 12.0 has a signature of its own, so macOS wants to be asked once more.
    @State private var needsAccess = PermissionRepair.needsAccessibility
    @State private var askedForAccess = PermissionRepair.needsAccessibility
    @Environment(\.accessibilityReduceMotion) private var isCalm
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private let items: [(title: String, text: String)] = [
        ("All your apps", "Favourites that swell under the pointer, every app by name, and the menu bar icons your notch hides. Drop a file on an app to open it."),
        ("Motion without the wobble", "One set of springs for everything, and what opens is ready before you get there."),
        ("Pages, redrawn", "Tall sliders in Controls, a clearer Timer and Dashboard, and titles that stay readable."),
        ("Permissions that stay", "Allow them once more, with a guide that shows you where. From now on, updates keep them.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NotchStage(act: act, style: .black).frame(height: 246)
            VStack(alignment: .leading, spacing: 0) {
                Text("Search grows out of the notch.").font(.system(size: 24, weight: .bold)).padding(.top, 26)
                Text("Press ⌃⌥K and type an app, a file, a sum, a price in dollars, or “tea 4 min timer”. It learns what you mean, and what you type stays on this Mac.")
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
            Text(item.title).font(.system(size: 13, weight: .semibold))
            Text(item.text).font(.system(size: 12.5)).foregroundStyle(.secondary).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// Somebody types, and it finds. Once, then it rests on the last one.
    private func play() async {
        func wait(_ seconds: Double) async -> Bool { (try? await Task.sleep(for: .seconds(seconds))) != nil }
        let safari = [NotchStage.Line(app: "/Applications/Safari.app", title: "Safari", verb: "Open"), .init(symbol: "globe", color: .blue, title: "Search the web for “saf”", verb: "Web")]
        let sum = [NotchStage.Line(symbol: "equal", color: .orange, title: "45", detail: "18% of 250", verb: "Copy")]
        let tea = [NotchStage.Line(symbol: "timer", color: .orange, title: "Timer: Tea", detail: "4 min", verb: "Start")]
        guard !isCalm else { act = .search("tea 4 min timer", tea); return }
        guard await wait(0.7) else { return }
        act = .search("", [])
        guard await wait(0.8) else { return }
        for (words, lines) in [("saf", safari), ("18% of 250", sum), ("tea 4 min timer", tea)] {
            for n in 1...words.count {
                // (What it finds appears with the last letter that matters.)
                act = .search(String(words.prefix(n)), n >= min(words.count, 3) && n > words.count - 2 ? lines : [])
                guard await wait(words[words.index(words.startIndex, offsetBy: n - 1)] == " " ? 0.11 : 0.065) else { return }
            }
            guard await wait(1.7) else { return }
        }
    }
}
