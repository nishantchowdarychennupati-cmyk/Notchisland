import SwiftUI

/// Shown once after an update: the one big thing, played out on a notch, and the few others worth knowing about.
struct WhatsNewView: View {
    static let version = "11.1"
    static let size = CGSize(width: 660, height: 600)
    let onDone: () -> Void
    @StateObject private var ring = RingModel()
    @State private var act = NotchStage.Act.closed
    @State private var flight: CGFloat?
    /// macOS withdraws Accessibility with every update of an app that isn't signed by a registered developer.
    @State private var needsAccess = PermissionRepair.needsAccessibility
    @State private var askedForAccess = PermissionRepair.needsAccessibility
    @Environment(\.accessibilityReduceMotion) private var isCalm
    private let recheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private let items: [(title: String, text: String)] = [
        ("Any size you like", "Pull a lower corner of the open island. Everything in it grows and shrinks along; more in Settings → Look."),
        ("Edit photos, sort PDFs", "Crop, light, colour and ready-made looks. Put PDF pages in order, merge them, make scans searchable."),
        ("A calmer island", "The row starts with the modules people use most. ⋯ shows all of them by name; right-click one to keep it in the row."),
        ("Paste in order", "Choose several things you copied. Every ⌘V pastes the next one.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NotchStage(act: act, style: .black, ring: ring, flight: flight).frame(height: 246)
            VStack(alignment: .leading, spacing: 0) {
                Text("Drop a file on the notch. Pick what it becomes.").font(.system(size: 24, weight: .bold)).padding(.top, 26)
                Text("Photos, films, sound, PDFs, Word, Excel, e-books, archives and fonts. It all happens on this Mac, and your original stays as it is.")
                    .font(.system(size: 13.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 5)
                Grid(alignment: .topLeading, horizontalSpacing: 32, verticalSpacing: 18) {
                    ForEach([0, 2], id: \.self) { row in GridRow { ForEach(row..<row + 2, id: \.self) { item(items[$0]) } } }
                }
                .padding(.top, 24)
                Spacer(minLength: 12)
                HStack(spacing: 10) {
                    if askedForAccess {
                        Image(systemName: needsAccess ? "hand.raised.fill" : "checkmark.circle.fill").foregroundStyle(needsAccess ? Color.orange : Color.green).contentTransition(.symbolEffect(.replace))
                        Text(needsAccess ? "macOS wants Accessibility allowed again after an update." : "Accessibility is allowed.").font(.system(size: 12)).foregroundStyle(.secondary)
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
        .onReceive(recheck) { _ in if askedForAccess { needsAccess = !AXIsProcessTrusted() } }
        .task { await play() }
    }

    private func item(_ item: (title: String, text: String)) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.title).font(.system(size: 13, weight: .semibold))
            Text(item.text).font(.system(size: 12.5)).foregroundStyle(.secondary).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// A photo is dragged to the notch, finds its format, and comes out as one. Once, then it stays on the ring.
    private func play() async {
        ring.preview(.photo)
        func wait(_ seconds: Double) async -> Bool { (try? await Task.sleep(for: .seconds(seconds))) != nil }
        guard !isCalm else { act = .ring; return }
        guard await wait(0.7) else { return }
        flight = 0
        withAnimation(.timingCurve(0.35, 0, 0.2, 1, duration: 1.15)) { flight = 1 }
        guard await wait(0.72) else { return }
        act = .ring
        guard await wait(0.75) else { return }
        for place in [0.12, 0.2, 0.29] {
            withAnimation { ring.point(at: place) }
            guard await wait(0.42) else { return }
        }
        guard await wait(0.35) else { return }
        flight = nil
        act = .made
        guard await wait(2.4) else { return }
        ring.preview(.photo)
        act = .ring
    }
}
