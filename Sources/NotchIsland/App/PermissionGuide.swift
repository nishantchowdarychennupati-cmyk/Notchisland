import AppKit
import Combine
import SwiftUI

/// The steps, beside the window of System Settings, for the lists an app can't put itself on.
///
/// Since macOS 27.3 that's how an app may use other apps or the whole disk: you add it with the + button and answer a row of
/// warnings. That's more than anyone keeps in mind while clicking, so it stays in view until it's done.
final class PermissionGuide {
    static let shared = PermissionGuide()

    final class State: ObservableObject {
        @Published var permission = Permission.accessibility
        @Published var isDone = false
        /// The step you're at, where that can be told.
        @Published var step: Int?
    }

    private let state = State()
    private var panel: NSPanel?
    private var timer: Timer?
    private var answer: AnyCancellable?
    private var begun = Date.distantPast
    /// Where System Settings was a moment ago, and where the guide went because of that.
    private var lastSeen: NSRect?, place: NSPoint?
    private var withoutSheet = 0
    /// Allowed for a few apps only: then there's another way to go from there.
    private var wasInPart = false

    func show(_ permission: Permission) {
        wasInPart = OtherApps.areAllowedInPart
        state.permission = permission
        state.isDone = false
        state.step = permission.hasSheets ? 0 : nil
        begun = Date()
        (lastSeen, place) = (nil, nil)
        let panel = self.panel ?? makePanel()
        let host = IslandHostingView(rootView: PermissionGuideView(state: state) { [weak self] in self?.hide() })
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
        panel.setContentSize(size)
        answer = PermissionCenter.shared.$states.receive(on: DispatchQueue.main).sink { [weak self] in
            if $0[permission] == .allowed { self?.finish() }
        }
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.follow() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        answer = nil
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({
            $0.duration = 0.18
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in if self?.timer == nil { panel.orderOut(nil) } })
    }

    private func finish() {
        guard !state.isDone else { return }
        withAnimation(Motion.pop) { state.isDone = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in if self?.state.isDone == true { self?.hide() } }
    }

    // MARK: Where it stands

    /// Beside System Settings, and along with it when you move that. (Once it has come to rest: running after it would be restless.)
    private func follow() {
        guard let panel, !state.isDone else { return }
        PermissionCenter.shared.watch()
        if state.permission == .accessibility, OtherApps.areAllowedInPart != wasInPart, !OtherApps.areAllowed { return show(.accessibility) }
        guard let settings = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first else {
            // Closed again. (It takes a moment to open.)
            if Date().timeIntervalSince(begun) > 8 { hide() }
            return
        }
        guard let (frame, sheets) = Self.windows(of: settings.processIdentifier) else {
            if lastSeen == nil, place == nil, Date().timeIntervalSince(begun) > 6, let screen = NSScreen.main { stand(at: Self.corner(of: screen, panel.frame.size)) }
            return
        }
        defer { lastSeen = frame }
        if state.permission.hasSheets { look(at: sheets) }
        // (You've put it somewhere else yourself: then that's where it stays.)
        guard frame == lastSeen, !panel.isVisible || place == nil || panel.frame.origin == place else { return }
        let size = panel.frame.size, centre = NSPoint(x: frame.midX, y: frame.midY)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(centre, $0.frame, false) }) ?? NSScreen.main else { return }
        let room = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        var spot = NSPoint(x: frame.maxX + 14, y: min(max(frame.maxY - size.height - 8, room.minY), room.maxY - size.height))
        if spot.x + size.width > room.maxX { spot.x = frame.minX - 14 - size.width }
        if spot.x < room.minX { spot = Self.corner(of: screen, size) }
        // (Whole points, so that it can be compared with where the window says it is.)
        spot = NSPoint(x: spot.x.rounded(), y: spot.y.rounded())
        if spot != place || !panel.isVisible { stand(at: spot) }
    }

    /// Which of its questions macOS is showing, by how large they are. (That's all it tells an app that isn't allowed yet.)
    private func look(at sheets: [NSSize]) {
        let large = sheets.filter { $0.width >= 400 }
        withoutSheet = large.isEmpty ? withoutSheet + 1 : 0
        var step = state.step
        if let question = large.first(where: { (510..<570).contains($0.width) }) {
            // (The one for the password is small, and lies over the warnings.)
            step = question.height < 440 ? 1 : sheets.contains { $0.width < 400 && $0.height > 80 } ? 3 : 2
        } else if !large.isEmpty {
            step = nil
        } else if withoutSheet > 3 {
            // (A moment without any is only one making way for the next.)
            step = 0
        }
        if step != state.step { withAnimation(Motion.move) { state.step = step } }
    }

    private func stand(at spot: NSPoint) {
        guard let panel else { return }
        place = spot
        guard panel.isVisible, panel.alphaValue > 0 else {
            panel.setFrameOrigin(spot)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.22; panel.animator().alphaValue = 1 }
            return
        }
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.32
            $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            panel.animator().setFrame(NSRect(origin: spot, size: panel.frame.size), display: true)
        }
    }

    private static func corner(of screen: NSScreen, _ size: NSSize) -> NSPoint {
        NSPoint(x: screen.visibleFrame.maxX - size.width - 16, y: screen.visibleFrame.minY + 16)
    }

    /// Its window, and the sizes of the sheets over it. (Where windows are, macOS tells everyone. What's in them it doesn't.)
    private static func windows(of process: pid_t) -> (NSRect, [NSSize])? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let height = NSScreen.screens.first?.frame.maxY else { return nil }
        let frames = windows.compactMap { window -> CGRect? in
            guard window[kCGWindowOwnerPID as String] as? pid_t == process, window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
        guard let largest = frames.max(by: { $0.width * $0.height < $1.width * $1.height }), largest.width > 300 else { return nil }
        return (NSRect(x: largest.minX, y: height - largest.maxY, width: largest.width, height: largest.height), frames.filter { $0 != largest }.map(\.size))
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 300), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        self.panel = panel
        return panel
    }
}

extension Permission {
    /// The way there leads through a row of questions that can be told apart.
    fileprivate var hasSheets: Bool { self == .accessibility && Self.hasNewLists && !OtherApps.areAllowedInPart }

    /// What to click, in the words of macOS.
    fileprivate var steps: [String] {
        switch self {
        case .accessibility where OtherApps.areAllowedInPart:
            return ["Click **ⓘ** beside **NotchIsland** in the list.", "Switch **Control Your Entire Mac and All Apps** on. The keys and the menu bar belong to all of them.", "Confirm what macOS asks."]
        case .accessibility where Self.hasNewLists:
            return ["Click **+** below the list and choose **NotchIsland**. (It’s in the list already? Take it out with **−** first.)",
                    "Click **Override System Protections**, not Choose Apps: the keys and the menu bar belong to all of them.",
                    "Click **OK** beside each of the warnings, down to the last, then **Allow** below them.",
                    "Enter your password."]
        case .accessibility:
            return ["Switch **NotchIsland** on. If it isn’t in the list, click **+** and choose it in Applications.", "Enter your password if macOS asks for it."]
        case .fullDisk where Self.hasNewLists:
            return ["In **Privacy & Security**, open **Full Disk Access**.", "Click **+** and choose **NotchIsland**.", "Choose the whole Mac, click **OK** beside each warning, and confirm."]
        case .fullDisk:
            return ["Switch **NotchIsland** on. If it isn’t in the list, click **+** and choose it in Applications.", "Choose **Quit & Reopen** if macOS offers it."]
        case .screenRecording: return ["Switch **NotchIsland** on.", "Choose **Quit & Reopen**. It counts from the next start."]
        case .systemAudio: return ["Look further down, for **System Audio Recording Only**.", "Switch **NotchIsland** on."]
        case .automation: return ["Open **NotchIsland** in the list.", "Switch **Music** or **Spotify** on."]
        case .location: return ["Switch **Location Services** on.", "Switch **NotchIsland** on, further down."]
        case .notifications: return ["Choose **NotchIsland** in the list.", "Switch **Allow Notifications** on."]
        default: return ["Switch **NotchIsland** on."]
        }
    }

    fileprivate var reason: String {
        guard self == .accessibility else { return purpose + "." }
        // (From macOS 27 on, that page and its warnings are about the worst any app could do.)
        if #available(macOS 27, *) { return "macOS warns you about every app of this kind. NotchIsland needs it for: \(purpose.prefix(1).lowercased() + purpose.dropFirst()). What it sees there stays on your Mac." }
        return purpose + ". What it sees there stays on your Mac."
    }
}

private struct PermissionGuideView: View {
    @ObservedObject var state: PermissionGuide.State
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 11) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Allow NotchIsland").font(.system(size: 14, weight: .semibold))
                    Text(state.permission.title).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                        .frame(width: 22, height: 22).background(Circle().fill(.white.opacity(0.12))).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            VStack(alignment: .leading, spacing: 11) {
                ForEach(Array(state.permission.steps.enumerated()), id: \.offset) { i, step in
                    let isNow = state.step == i, isPast = (state.step ?? -1) > i
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1)").font(.system(size: 11, weight: .bold)).monospacedDigit()
                            .opacity(isPast ? 0 : 1)
                            .overlay { if isPast { Image(systemName: "checkmark").font(.system(size: 9.5, weight: .bold)) } }
                            .foregroundStyle(isNow ? .black : .white)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(isPast ? AnyShapeStyle(.green) : AnyShapeStyle(.white.opacity(isNow ? 1 : 0.14))))
                        Text(.init(step)).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
                            .opacity(state.step == nil || isNow ? 1 : 0.6)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(isPast ? "Done" : isNow ? "Now" : "")
                }
            }
            Text(state.permission.reason).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
            Button("Show That Page Again") { state.permission.openSettings() }.buttonStyle(PillButtonStyle(tint: .white))
        }
        .padding(18)
        .frame(width: 320, alignment: .leading)
        .opacity(state.isDone ? 0 : 1)
        .overlay {
            if state.isDone {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 46, weight: .medium)).foregroundStyle(.green)
                    Text("Allowed").font(.system(size: 15, weight: .semibold))
                }
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .foregroundStyle(.white)
        .background(GlassSurface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous)))
    }
}
