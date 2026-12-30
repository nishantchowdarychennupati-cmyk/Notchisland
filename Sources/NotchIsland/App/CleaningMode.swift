import AppKit
import SwiftUI

/// Blacks out every screen and switches the keyboard off while you wipe them down.
final class CleaningMode {
    private var panels: [NSPanel] = []
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timeout: DispatchWorkItem?

    var isActive: Bool { !panels.isEmpty }

    func start() {
        guard !isActive else { return }
        let locked = lockKeyboard()
        for screen in NSScreen.screens {
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.backgroundColor = .black
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.contentView = IslandHostingView(rootView: CleaningView(keyboardLocked: locked) { [weak self] in self?.stop() })
            panel.setFrame(screen.frame, display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.5
                panel.animator().alphaValue = 1
            }
            panels.append(panel)
        }
        // Never leave someone locked out.
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 180, execute: work)
    }

    func stop() {
        timeout?.cancel()
        timeout = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        let closing = panels
        panels.removeAll()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.35
            closing.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: { closing.forEach { $0.orderOut(nil) } })
    }

    /// Swallows every key. Needs Accessibility permission; without it only the screen goes dark.
    private func lockKeyboard() -> Bool {
        guard OtherApps.areAllowed else { return false }
        // Key down, key up, modifier keys and the media keys.
        let mask = [CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue, CGEventType.flagsChanged.rawValue, 14].reduce(CGEventMask(0)) { $0 | (1 << $1) }
        guard let tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                                          callback: { _, type, _, me in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput, let me {
                let mode = Unmanaged<CleaningMode>.fromOpaque(me).takeUnretainedValue()
                if let tap = mode.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            }
            return nil
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }
}

private struct CleaningView: View {
    let keyboardLocked: Bool
    let onDone: () -> Void
    @State private var progress: CGFloat = 0
    @State private var holding: DispatchWorkItem?

    var body: some View {
        VStack(spacing: 26) {
            Image(systemName: "sparkles")
                .font(.system(size: 52, weight: .medium))
                .foregroundStyle(.linearGradient(colors: [.cyan, .blue], startPoint: .top, endPoint: .bottom))
            VStack(spacing: 6) {
                Text("Ready to Clean").font(.system(size: 28, weight: .bold))
                Text(keyboardLocked ? "The keyboard is switched off, so wipe away." : "The screen is off. To switch the keyboard off too, allow it in NotchIsland’s settings, under Permissions.")
                    .font(.system(size: 15)).foregroundStyle(.white.opacity(0.6))
            }
            ZStack {
                Circle().fill(.white.opacity(0.08))
                Circle().stroke(.white.opacity(0.16), lineWidth: 5)
                Circle().trim(from: 0, to: progress).stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("Hold").font(.system(size: 17, weight: .semibold))
            }
            .frame(width: 96, height: 96)
            .scaleEffect(progress > 0 ? 0.94 : 1)
            .contentShape(Circle())
            // Press and hold: a cloth brushing the trackpad can't do it by accident.
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard holding == nil else { return }
                    let work = DispatchWorkItem(block: onDone)
                    holding = work
                    withAnimation(.linear(duration: 1.2)) { progress = 1 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
                }
                .onEnded { _ in
                    holding?.cancel()
                    holding = nil
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { progress = 0 }
                })
            Text("Press and hold when you’re done").font(.system(size: 13)).foregroundStyle(.white.opacity(0.45))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
    }
}
