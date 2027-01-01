import SwiftUI

/// Shown once after an update: the one big thing, played out on a notch, and the few others worth knowing about.
struct WhatsNewView: View {
    static let version = "12.1"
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

    @ObservedObject private var prefs = Preferences.shared
    @State private var isUpdating = false

    private let items: [(title: String, text: String)] = [
        ("Draw on screenshots", "Arrows, text, numbered steps, and a tool that hides what nobody should see. Click the card that comes after a screenshot."),
        ("Apps come and go in one click", "Open a disk image, and the notch installs what’s on it. Right-click an app in Apps to remove it with all it leaves behind."),
        ("Hold ⌘Q to quit", "So that a slip of the finger never closes anything. A ring in the notch shows how long is left."),
        ("It updates itself", "New versions from where you got this one: it asks, and one click installs them. Settings and permissions stay.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NotchStage(act: act, style: .black).frame(height: 246)
            VStack(alignment: .leading, spacing: 0) {
                Text("Search reaches into every app.").font(.system(size: 24, weight: .bold)).padding(.top, 26)
                Text("Press ⌃⌥K and type what you’re after: any command in the menus of the app in front, a window, or a tab in your browser. ↩ takes you there. All of it stays on this Mac.")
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
        .onAppear { isUpdating = updater.isOn }
        .task { await play() }
    }

    private func item(_ item: (title: String, text: String)) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(item.title).font(.system(size: 13, weight: .semibold))
                // (Off until you want it: nobody should have to find out why ⌘Q has changed.)
                if item.title == items[2].title, !needsAccess { Toggle(item.title, isOn: $prefs.holdToQuit).toggleStyle(.switch).controlSize(.mini).labelsHidden() }
                if item.title == items[3].title {
                    Toggle(item.title, isOn: $isUpdating).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                        .onChange(of: isUpdating) { _, on in if on != updater.isOn { updater.turnOn(on) { if !$0 { isUpdating = false; onNoSource() } } } }
                }
            }
            Text(item.text).font(.system(size: 12.5)).foregroundStyle(.secondary).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// Somebody types, and it's there. Once, then it rests on the last one.
    private func play() async {
        func wait(_ seconds: Double) async -> Bool { (try? await Task.sleep(for: .seconds(seconds))) != nil }
        let tab = [NotchStage.Line(app: "/Applications/Safari.app", title: "Flights to Lisbon", detail: "Safari", verb: "Switch"), .init(symbol: "globe", color: .blue, title: "Search the web for “lisbon”", verb: "Web")]
        let letters = [NotchStage.Line(app: "/System/Applications/TextEdit.app", title: "Make Upper Case", detail: "Edit › Transformations", verb: "Do It")]
        let export = [NotchStage.Line(app: "/System/Applications/Preview.app", title: "Export as PDF…", detail: "File", verb: "Do It")]
        guard !isCalm else { act = .search("export", export); return }
        guard await wait(0.7) else { return }
        act = .search("", [])
        guard await wait(0.8) else { return }
        for (words, lines) in [("lisbon", tab), ("upper case", letters), ("export", export)] {
            for n in 1...words.count {
                // (What it finds appears with the last letter that matters.)
                act = .search(String(words.prefix(n)), n >= min(words.count, 3) && n > words.count - 2 ? lines : [])
                guard await wait(words[words.index(words.startIndex, offsetBy: n - 1)] == " " ? 0.11 : 0.065) else { return }
            }
            guard await wait(1.7) else { return }
        }
    }
}
