import AppKit
import SwiftUI

/// A line to type on, right under the notch: "timer 10 min tea", "lunch with Sam tomorrow 1pm", "18% of 250", "safari"…
///
/// Everything you can say to the island can be typed here, and what Return will do is shown while you type. The answer
/// comes from the island itself, the same as when you speak.
final class TypeBar: NSObject, NSTextFieldDelegate {
    private unowned let model: IslandModel
    private let state = State()
    private let field = NSTextField()
    private var panel: NSPanel?
    private var observer: NSObjectProtocol?
    /// What you typed before, the latest last: ↑ and ↓ go through it. Forgotten when the app quits.
    private var history: [String] = []
    private var place: Int?

    static let size = NSSize(width: 600, height: 150)

    /// What the words are for: anything, or one thing in particular (the ＋ in the Agenda and Notes tabs).
    enum Purpose {
        case anything, event, reminder, todo, note

        var prompt: String {
            switch self {
            case .anything: return "Timer, event, sum, app, question…"
            case .event: return "Lunch with Sam tomorrow 1pm"
            case .reminder: return "Call mum at six"
            case .todo: return "New to-do"
            case .note: return "Jot something down"
            }
        }

        func intent(_ text: String) -> VoiceIntent {
            switch self {
            case .anything: return Assistant.understand(typed: text)
            case .event: return .event(text)
            case .reminder: return .reminder(text)
            case .todo: return .todo(text)
            case .note: return .note(text)
            }
        }
    }
    private var purpose = Purpose.anything

    final class State: ObservableObject {
        @Published var isShown = false
        @Published var hint: Assistant.Reply?
        /// The app whose name you're typing.
        @Published var app: AppCatalogue.App?
    }

    init(model: IslandModel) {
        self.model = model
        super.init()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingHead
        field.cell?.isScrollable = true
        field.font = .systemFont(ofSize: 21, weight: .medium)
        field.textColor = .white
        field.delegate = self
        field.setAccessibilityLabel("Type to the island")
    }

    func toggle() { state.isShown ? hide() : show() }

    func show(for purpose: Purpose = .anything) {
        self.purpose = purpose
        field.placeholderAttributedString = NSAttributedString(string: purpose.prompt, attributes: [
            .font: NSFont.systemFont(ofSize: 21, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.35)
        ])
        if model.isOpen { model.close() }
        // It's open already: what you've typed stays, and only what it's for changes.
        guard !state.isShown else { return look() }
        let panel = self.panel ?? makePanel()
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let top = max(screen.frame.maxY - screen.visibleFrame.maxY, model.notchSize.height, 24)
        panel.setFrame(NSRect(x: screen.frame.midX - Self.size.width / 2, y: screen.frame.maxY - top - 8 - Self.size.height, width: Self.size.width, height: Self.size.height), display: true)
        field.stringValue = ""
        place = nil
        look()
        panel.contentView?.layoutSubtreeIfNeeded()
        // Takes the keyboard without bringing the whole app forward, so the window you were in stays as it is.
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.insertionPointColor = .white
        DispatchQueue.main.async { self.state.isShown = true }
    }

    func hide() {
        guard state.isShown else { return }
        state.isShown = false
        // Lets go of the keyboard at once, and of the screen when it has faded out.
        panel?.makeFirstResponder(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self, !self.state.isShown else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func submit() {
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return hide() }
        history.removeAll { $0 == text }
        history.append(text)
        if history.count > 30 { history.removeFirst() }
        let app = state.app
        hide()
        if let app {
            NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
        } else {
            model.assistant.type(text, as: purpose.intent(text))
        }
    }

    /// Works out what Return would do with what's there now.
    private func look() {
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { (state.hint, state.app) = (nil, nil); return }
        let intent = purpose.intent(text)
        state.hint = Assistant.preview(of: intent, typed: text)
        // Only words that don't mean anything else can be the name of an app.
        guard case .ask = intent else { return state.app = nil }
        AppCatalogue.shared.find(typed: text) { [weak self] app in
            guard let self, self.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) == text else { return }
            self.state.app = app
        }
    }

    private func recall(_ step: Int) {
        guard !history.isEmpty else { return }
        let next = (place ?? history.count) + step
        guard next >= 0 else { return }
        place = next < history.count ? next : nil
        field.stringValue = place.map { history[$0] } ?? ""
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        look()
    }

    // MARK: Keys

    func controlTextDidChange(_ notification: Notification) {
        place = nil
        look()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): submit()
        case #selector(NSResponder.cancelOperation(_:)): hide()
        case #selector(NSResponder.moveUp(_:)): recall(-1)
        case #selector(NSResponder.moveDown(_:)): recall(1)
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): break
        default: return false
        }
        return true
    }

    // MARK: Window

    private final class KeyPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private func makePanel() -> NSPanel {
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        panel.worksWhenModal = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        let host = IslandHostingView(rootView: TypeBarView(state: state, field: field, accent: model.accent))
        host.sizingOptions = []
        panel.contentView = host
        // A click anywhere else puts it away.
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in self?.hide() }
        self.panel = panel
        return panel
    }
}

private struct TypeBarView: View {
    @ObservedObject var state: TypeBar.State
    let field: NSTextField
    let accent: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        VStack(spacing: 0) {
            HStack(spacing: 13) {
                icon.frame(width: 28, height: 28)
                TypeField(field: field).frame(height: 28)
            }
            .padding(.horizontal, 18)
            .frame(height: 58)
            if state.hint != nil || state.app != nil {
                Rectangle().fill(.white.opacity(0.1)).frame(height: 0.75).padding(.horizontal, 18)
                HStack(spacing: 7) {
                    if let app = state.app {
                        Text("Open \(app.name)").font(.system(size: 13, weight: .semibold))
                    } else if let hint = state.hint {
                        Text(hint.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).layoutPriority(1)
                        Text(hint.text).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "return").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.45))
                }
                .padding(.horizontal, 19)
                .frame(height: 40)
                .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .frame(width: 540)
        .clipShape(shape)
        .background(shape.fill(.black.opacity(0.94)).overlay(shape.strokeBorder(.white.opacity(0.13), lineWidth: 0.75)).shadow(color: .black.opacity(0.45), radius: 18, y: 8))
        .animation(still ? nil : .spring(response: 0.3, dampingFraction: 0.84), value: state.hint == nil && state.app == nil)
        // Drops out of the notch, and goes back into it.
        .scaleEffect(state.isShown || still ? 1 : 0.9, anchor: .top)
        .offset(y: state.isShown || still ? 0 : -16)
        .opacity(state.isShown ? 1 : 0)
        .animation(state.isShown ? .spring(response: 0.34, dampingFraction: 0.76) : .easeOut(duration: 0.13), value: state.isShown)
        .frame(width: TypeBar.size.width, height: TypeBar.size.height, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var icon: some View {
        if let app = state.app {
            AppIcon(path: app.url.path).id(app.url.path).transition(.scale(scale: 0.7).combined(with: .opacity))
        } else {
            Image(systemName: state.hint?.symbol ?? "sparkle.magnifyingglass")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(state.hint?.color ?? Color.white.opacity(0.6))
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

private struct TypeField: NSViewRepresentable {
    let field: NSTextField
    func makeNSView(context: Context) -> NSTextField { field }
    func updateNSView(_ view: NSTextField, context: Context) {}
}
