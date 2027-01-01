import SwiftUI

/// An app on its way out: the app itself and the button on the left, everything that goes with it on the right. Click
/// something to keep it.
struct UninstallView: View {
    @ObservedObject var remover: Uninstaller
    let target: Uninstaller.Target

    private var stage: Uninstaller.Stage { remover.stage }

    var body: some View {
        HStack(spacing: 10) {
            app
                .frame(width: 232)
                .frame(maxHeight: .infinity)
                .padding(12)
                .islandCard()
                .staggerIn(0)
            rest
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(12)
                .islandCard()
                .staggerIn(1)
        }
    }

    // MARK: The app

    private var app: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                let isLeaving = stage == .removing || stage == .done
                AppIcon(path: target.url.path)
                    .scaleEffect(isLeaving ? 0.2 : 1, anchor: .bottom)
                    .offset(y: isLeaving ? 6 : 0)
                    .opacity(isLeaving ? 0 : 1)
                    .blur(radius: isLeaving ? 2 : 0)
                    .background {
                        // It falls into the Trash, which takes its place.
                        Image(systemName: "trash.fill").font(.system(size: 27, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                            .symbolEffect(.bounce, value: stage == .done)
                            .scaleEffect(isLeaving ? 1 : 0.5)
                            .opacity(isLeaving ? 1 : 0)
                    }
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).truncationMode(.middle)
                    Text(detail).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(2).minimumScaleFactor(0.9).monospacedDigit()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .contentTransition(.opacity)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            buttons.frame(height: 32)
        }
        .animation(islandSpring, value: stage)
    }

    private var title: String {
        switch stage {
        case .looking, .ready, .closing, .asking, .removing: return target.name
        case .stillOpen: return "\(target.name) is open"
        case .done: return "\(target.name) is gone"
        case .refused: return "\(target.name) is still here"
        }
    }

    private var detail: String {
        switch stage {
        case .looking, .ready: return [target.version.isEmpty ? nil : "Version \(target.version)", remover.appSize.map(Self.size)].compactMap { $0 }.joined(separator: " · ")
        case .closing: return "Closing it first…"
        case .stillOpen: return "It wouldn’t quit. It may have a question for you."
        case .asking: return "macOS has a question for you first"
        case .removing: return "On its way to the Trash…"
        case .done: return "\(Self.size(remover.freed)) in the Trash"
        case .refused: return "Allow NotchIsland to use Finder, and try again"
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack(spacing: 8) {
            switch stage {
            case .looking, .ready:
                Button("Keep It") { remover.cancel() }.buttonStyle(WideButtonStyle(prominent: false)).frame(width: 78)
                Button { remover.remove() } label: { Text("Uninstall").lineLimit(1) }.buttonStyle(WideButtonStyle(tint: .red)).disabled(stage == .looking)
                    .help("Moves it and everything that’s ticked to the Trash")
            case .stillOpen:
                Button("Force Quit") { remover.remove(byForce: true) }.buttonStyle(WideButtonStyle(prominent: false)).help("What isn’t saved in it is lost")
                Button("Try Again") { remover.remove() }.buttonStyle(WideButtonStyle())
            case .closing, .asking, .removing:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity)
            case .done:
                Button("Open Trash") { NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash")) }.buttonStyle(WideButtonStyle(prominent: false))
                Button("Done") { remover.cancel() }.buttonStyle(WideButtonStyle())
            case .refused:
                Button("Keep It") { remover.cancel() }.buttonStyle(WideButtonStyle(prominent: false)).frame(width: 78)
                Button("Allow…") {
                    remover.allow()
                }.buttonStyle(WideButtonStyle())
            }
        }
        .transition(.opacity)
    }

    // MARK: What goes with it

    private var rest: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                CardTitle("Goes with it", symbol: "shippingbox.fill", color: .orange)
                Spacer(minLength: 0)
                if stage != .looking, !remover.parts.isEmpty, stage != .done {
                    Text("\(Self.size(remover.total)) in all").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.7)).contentTransition(.numericText()).lineLimit(1)
                }
            }
            Group {
                if stage == .looking {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking for what belongs to it…").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6)) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if stage == .done {
                    EmptyHint(symbol: "checkmark.circle", text: remover.stayed == 0 ? "Nothing of it is left" : remover.stayed == 1 ? "One thing stayed: macOS didn’t let it go" : "\(remover.stayed) things stayed: macOS didn’t let them go")
                } else if remover.parts.isEmpty {
                    EmptyHint(symbol: "checkmark.circle", text: "It has left nothing in your Library")
                } else {
                    GeometryReader { geo in
                        let rows = max(Int((geo.size.height + 4) / 30), 1), columns = CGFloat((remover.parts.count + rows - 1) / rows)
                        // As wide as there's room for, if all of them fit.
                        let fair = (geo.size.width - 24 - 6 * (columns - 1)) / columns, width = fair >= 156 ? min(fair, 230) : 166
                        SideScroller(spacing: 0, page: width + 6) {
                            LazyHGrid(rows: Array(repeating: GridItem(.fixed(26), spacing: 4), count: rows), spacing: 6) {
                                ForEach(remover.parts) { part in PartRow(part: part, width: width) { remover.toggle(part) } }
                            }
                            .frame(height: geo.size.height, alignment: .top)
                            .padding(.horizontal, 12)
                        }
                    }
                    // (It runs to the edges of the card, not only to where its title begins.)
                    .padding(.horizontal, -12)
                }
            }
            .transition(.opacity)
        }
    }

    static func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}

private struct PartRow: View {
    let part: Uninstaller.Part
    let width: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: part.isChosen ? "checkmark.circle.fill" : "circle").font(.system(size: 13, weight: .semibold)).foregroundStyle(part.isChosen ? Color.red : .white.opacity(0.4))
                    .contentTransition(.symbolEffect(.replace))
                Text(part.word).font(.system(size: 11.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                if let size = part.size { Text(UninstallView.size(size)).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.5)).lineLimit(1).fixedSize().transition(.opacity) }
            }
            .padding(.horizontal, 8)
            .frame(width: width, height: 26)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.07)))
            .opacity(part.isChosen ? 1 : 0.55)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help((part.url.path as NSString).abbreviatingWithTildeInPath)
        .contextMenu { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([part.url]) } }
        .accessibilityLabel("\(part.word), \(part.url.lastPathComponent)")
        .accessibilityAddTraits(part.isChosen ? .isSelected : [])
    }
}

// MARK: - What's open

/// Every app that's open, like the right half of the Dock without the rest: click one to go to it, press its ✕ to quit it.
struct OpenAppsPage: View {
    @ObservedObject var shelf: AppShelf
    let onSwitch: (AppShelf.Open) -> Void
    @State private var isSure = false
    @State private var unsure: DispatchWorkItem?

    private var others: [AppShelf.Open] { shelf.open.filter(\.canQuit) }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if others.isEmpty {
                    EmptyHint(symbol: "moon.zzz", text: "Only Finder is open")
                } else {
                    GeometryReader { geo in
                        let side = max(min(50, geo.size.height - 46), 8)
                        SideScroller(spacing: 2) {
                            ForEach(shelf.open) { app in
                                OpenAppCell(app: app, side: side, isLeaving: shelf.leaving.contains(app.pid)) { onSwitch(app) } onQuit: { shelf.quit(app, byForce: $0) }
                                    .transition(.scale(scale: 0.5).combined(with: .opacity))
                            }
                            .frame(height: geo.size.height)
                        }
                        .padding(.horizontal, 6)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .islandCard()
            if others.count > 1 {
                VStack(spacing: 8) {
                    Button { press() } label: {
                        VStack(spacing: 6) {
                            Image(systemName: isSure ? "checkmark" : "power").font(.system(size: 17, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                            Text(isSure ? "Quit \(others.count)?" : "Quit All").font(.system(size: 12, weight: .semibold)).lineLimit(1).contentTransition(.opacity)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isSure ? Color.red.opacity(0.9) : .white.opacity(0.1)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TileStyle())
                    .help(isSure ? "Click again to quit them" : "Quits every app but Finder. Each can still ask about what isn’t saved.")
                    Button { shelf.hideAll() } label: {
                        Label("Hide All", systemImage: "eye.slash").font(.system(size: 12, weight: .semibold)).labelStyle(.titleOnly).frame(maxWidth: .infinity).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.1)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TileStyle())
                    .help("Shows the desktop; the apps stay open")
                }
                .frame(width: 92)
                .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.84), value: shelf.open)
        .animation(Motion.quick, value: isSure)
    }

    /// One press isn't enough to close everything.
    private func press() {
        unsure?.cancel()
        guard isSure else {
            isSure = true
            let work = DispatchWorkItem { isSure = false }
            unsure = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
            return
        }
        isSure = false
        others.forEach { shelf.quit($0) }
    }
}

private struct OpenAppCell: View {
    let app: AppShelf.Open
    let side: CGFloat
    let isLeaving: Bool
    let action: () -> Void
    let onQuit: (_ byForce: Bool) -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                AppIcon(path: app.path).frame(width: side, height: side)
                    .opacity(app.isHidden ? 0.55 : 1)
                    .scaleEffect(isLeaving ? 0.86 : 1)
                    .overlay { if isLeaving { ProgressView().controlSize(.small).transition(.opacity) } }
                Text(app.name).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.82).allowsTightening(true).foregroundStyle(.white.opacity(0.82))
            }
            .frame(width: side + 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(app.name + ", open")
        .overlay(alignment: .top) {
            if isHovering, app.canQuit, !isLeaving {
                Button { onQuit(NSEvent.modifierFlags.contains(.option)) } label: {
                    Image(systemName: "xmark").font(.system(size: 8.5, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Color(white: 0.3)).overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.75)))
                        .contentShape(Circle().inset(by: -5))
                }
                .buttonStyle(PressableStyle())
                .help("Quit \(app.name) (with ⌥: at once, whatever it’s doing)")
                .accessibilityLabel("Quit \(app.name)")
                .offset(x: -side / 2 + 2, y: -5)
                .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .onHover { isHovering = $0 }
        .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isHovering)
        .animation(Motion.quick, value: isLeaving)
        .help(app.name + (app.isHidden ? " (hidden)" : ""))
        .contextMenu {
            Button("Switch to It", action: action)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)]) }
            if app.canQuit {
                Divider()
                Button("Quit") { onQuit(false) }
                Button("Force Quit") { onQuit(true) }
            }
        }
    }
}
