import SwiftUI

/// A short guide on first launch: pick the look, pick your tabs, allow only what you want.
struct WelcomeView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject private var login = LaunchAtLogin.shared
    let onFinish: () -> Void

    @State private var step = 0
    @State private var forward = true
    private let last = 3

    static let size = CGSize(width: 660, height: 590)
    @StateObject private var ring = RingModel()
    @State private var level = 0.35

    private var act: NotchStage.Act {
        switch step {
        case 0, 1: return .open(prefs.enabledTabs)
        case 2: return .level(level)
        default: return .ring
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            NotchStage(act: act, style: prefs.islandStyle, ring: ring).frame(height: 230)
            ZStack {
                page
                    .id(step)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: forward ? 28 : -28)), removal: .opacity.combined(with: .offset(x: forward ? -28 : 28))))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(0...last, id: \.self) { i in
                        Capsule().fill(i == step ? Color.primary : Color.secondary.opacity(0.3)).frame(width: i == step ? 18 : 6, height: 6)
                    }
                }
                .accessibilityHidden(true)
                Spacer()
                if step > 0 { Button("Back") { go(-1) } }
                Button { if step == last { onFinish() } else { go(1) } } label: { Text(step == last ? "Start Using NotchIsland" : "Continue").frame(minWidth: 96) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(.horizontal, 34)
            .padding(.bottom, 24)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .ignoresSafeArea()
        .onAppear { ring.preview(.photo) }
    }

    private func go(_ offset: Int) {
        forward = offset > 0
        withAnimation(.spring(response: 0.42, dampingFraction: 0.9)) { step = min(max(step + offset, 0), last) }
    }

    @ViewBuilder private var page: some View {
        switch step {
        case 0: look
        case 1: tabs
        case 2: access
        default: finish
        }
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 24, weight: .bold))
            Text(text).font(.system(size: 13.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 26)
    }

    // MARK: Look

    private var look: some View {
        VStack(alignment: .leading, spacing: 22) {
            heading("Your notch, put to work", "It holds your music, files, timers and calendar, and gets out of the way when you don’t need it. How should it look?")
            HStack(spacing: 10) {
                ForEach([IslandStyle.clear, .glass, .black]) { style in
                    let selected = prefs.islandStyle == style
                    Button { withAnimation(.easeOut(duration: 0.25)) { prefs.islandStyle = style } } label: {
                        HStack(spacing: 10) {
                            Circle().fill(style == .black ? AnyShapeStyle(.black) : AnyShapeStyle(LinearGradient(colors: [.white.opacity(style == .clear ? 0.55 : 0.3), .gray.opacity(style == .clear ? 0.25 : 0.65)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                                .overlay(Circle().strokeBorder(.primary.opacity(0.2), lineWidth: 0.75)).frame(width: 18, height: 18)
                            Text(style.title).font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 13)
                        .frame(height: 42)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.primary.opacity(selected ? 0.1 : 0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(selected ? Color.primary.opacity(0.75) : .clear, lineWidth: 1.5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            HStack(spacing: 14) {
                Text("It opens on").font(.system(size: 13, weight: .medium))
                Picker("", selection: $prefs.openMode) { ForEach(OpenMode.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
    }

    // MARK: Tabs

    private var tabs: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading("What goes in the row?", "These fit most people. The rest stays one click away, behind ⋯ in the island.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 5), spacing: 7) {
                ForEach(IslandTab.standardOrder.filter { $0 != .home }) { tab in
                    let on = prefs.isEnabled(tab)
                    Button { withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) { prefs.setEnabled(tab, !on) } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: tab.symbol).font(.system(size: 11.5, weight: .semibold)).frame(width: 16)
                            Text(tab.shortTitle).font(.system(size: 11.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .padding(.horizontal, 9)
                        .frame(height: 33)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(on ? 0.12 : 0.03)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
    }

    // MARK: Access

    private var access: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading("Allow what you want", "All of it is optional. macOS asks about anything else the first time you use it.")
            VStack(spacing: 0) {
                row("speaker.wave.2.fill", "Volume and brightness in the notch", "Instead of the macOS pop-up. Needs Accessibility") {
                    HStack(spacing: 10) {
                        if prefs.replaceSystemHUD { PermissionButton(permission: .accessibility) }
                        Toggle("", isOn: $prefs.replaceSystemHUD).labelsHidden().toggleStyle(.switch)
                    }
                }
                Divider().padding(.leading, 40)
                row("calendar", "Calendar", "What’s next, and a Join button for calls") { PermissionButton(permission: .calendars) }
                Divider().padding(.leading, 40)
                row("power", "Open at login", "The island is there when you start your Mac") {
                    Toggle("", isOn: Binding(get: { login.isEnabled }, set: { login.isEnabled = $0 })).labelsHidden().toggleStyle(.switch)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
        // The keys of a Mac turn it in sixteen steps.
        .task {
            level = 0.35
            for step in [0.4375, 0.5, 0.5625, 0.625, 0.6875] {
                guard (try? await Task.sleep(for: .seconds(step == 0.4375 ? 0.7 : 0.16))) != nil else { return }
                withAnimation(.easeOut(duration: 0.14)) { level = step }
            }
        }
    }

    private func row<Control: View>(_ symbol: String, _ title: String, _ text: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.vertical, 10)
    }

    // MARK: Finish

    private var finish: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading("Give it something to do", "Drag a photo, a film or a PDF to the notch and choose what it should become. Or let go in the middle to keep it on the shelf.")
            VStack(alignment: .leading, spacing: 10) {
                tip("Open it", prefs.openMode == .hover ? "Move the pointer to the notch" : "Click the notch")
                tip("Change modules", "Swipe with two fingers, or roll the mouse wheel over the icons")
                tip("Say it", "Hold the notch and say “timer for ten minutes” or “what’s next?”")
                tip("Type it", "⌃⌥K opens a line under the notch")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
        .overlay(alignment: .bottomTrailing) { Button("Show Me the Island") { if !model.isOpen { model.toggleFromKeyboard() } }.padding(.trailing, 34).padding(.bottom, 14) }
    }

    private func tip(_ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(title).font(.system(size: 13, weight: .semibold)).frame(width: 130, alignment: .leading)
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
        }
    }
}
