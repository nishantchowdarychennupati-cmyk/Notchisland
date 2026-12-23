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

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                page
                    .id(step)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(x: forward ? 40 : -40)),
                        removal: .opacity.combined(with: .offset(x: forward ? -40 : 40))))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            HStack {
                Button("Back") { go(-1) }
                    .opacity(step > 0 ? 1 : 0)
                    .disabled(step == 0)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0...last, id: \.self) { i in
                        Capsule().fill(i == step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: i == step ? 18 : 6, height: 6)
                    }
                }
                .accessibilityHidden(true)
                Spacer()
                Button(step == last ? "Start Using NotchIsland" : "Continue") {
                    if step == last { onFinish() } else { go(1) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            .padding(20)
        }
        .frame(width: 600, height: 460)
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
        VStack(spacing: 6) {
            Text(title).font(.system(size: 26, weight: .bold))
            Text(text).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.top, 32)
        .padding(.horizontal, 40)
    }

    // MARK: Look

    private var look: some View {
        VStack(spacing: 24) {
            heading("Welcome to NotchIsland", "Your notch, put to work. First, choose how it looks.")
            HStack(spacing: 14) {
                ForEach([IslandStyle.clear, .glass, .black]) { style in
                    let selected = prefs.islandStyle == style
                    Button { withAnimation(.easeOut(duration: 0.2)) { prefs.islandStyle = style } } label: {
                        VStack(spacing: 10) {
                            swatch(style)
                            Text(style.title).font(.system(size: 13, weight: .medium))
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(selected ? Color.accentColor.opacity(0.14) : .clear))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: selected ? 2 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Picker("Open the island", selection: $prefs.openMode) {
                ForEach(OpenMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 300)
            Spacer(minLength: 0)
        }
    }

    private func swatch(_ style: IslandStyle) -> some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [.indigo, .blue, .teal, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
            UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous)
                .fill(style == .black ? Color.black : Color.black.opacity(style == .clear ? 0.32 : 0.62))
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 18)
                }
                .overlay {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 5).fill(.pink.gradient).frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 4) {
                            Capsule().fill(.white).frame(width: 44, height: 5)
                            Capsule().fill(.white.opacity(0.5)).frame(width: 30, height: 4)
                        }
                    }
                }
                .frame(width: 112, height: 54)
        }
        .frame(width: 150, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: Tabs

    private var tabs: some View {
        VStack(spacing: 20) {
            heading("Pick your tabs", "Turn on what you'll use. You can change this at any time by right-clicking a tab.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(IslandTab.standardOrder.filter { $0 != .home }) { tab in
                    let on = prefs.isEnabled(tab)
                    Button { withAnimation(.easeOut(duration: 0.15)) { prefs.setEnabled(tab, !on) } } label: {
                        VStack(spacing: 5) {
                            Image(systemName: tab.symbol).font(.system(size: 15, weight: .medium)).frame(height: 18)
                            Text(tab.title).font(.system(size: 11)).lineLimit(1)
                        }
                        .foregroundStyle(on ? Color.accentColor : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(on ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.08)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 28)
            Spacer(minLength: 0)
        }
    }

    // MARK: Access

    private var access: some View {
        VStack(spacing: 22) {
            heading("Allow what you want", "Everything here is optional. macOS asks about anything else the first time you use it.")
            VStack(spacing: 0) {
                row("calendar", .red, "Calendar", "Upcoming events, and a Join button for calls") {
                    if model.calendar.hasAccess {
                        granted
                    } else {
                        Button("Allow") {
                            model.calendar.isDenied ? SystemSettingsLink.open("Privacy_Calendars") : model.calendar.requestAccess()
                        }
                    }
                }
                Divider().padding(.leading, 52)
                row("speaker.wave.2.fill", .blue, "Volume and brightness", "Show them in the notch instead of the macOS pop-up. Needs Accessibility access") {
                    Toggle("", isOn: $prefs.replaceSystemHUD).labelsHidden().toggleStyle(.switch)
                        .onChange(of: prefs.replaceSystemHUD) { _, on in
                            if on && !MediaKeyInterceptor.hasPermission { MediaKeyInterceptor.requestPermission() }
                        }
                }
                Divider().padding(.leading, 52)
                row("power", .green, "Open at login", "Have the island ready when you start your Mac") {
                    Toggle("", isOn: Binding(get: { login.isEnabled }, set: { login.isEnabled = $0 })).labelsHidden().toggleStyle(.switch)
                }
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.secondary.opacity(0.08)))
            .padding(.horizontal, 40)
            Spacer(minLength: 0)
        }
    }

    private var granted: some View {
        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 12, weight: .medium))
    }

    private func row<Control: View>(_ symbol: String, _ color: Color, _ title: String, _ text: String,
                                    @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(color).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(12)
    }

    // MARK: Finish

    private var finish: some View {
        VStack(spacing: 26) {
            heading("You're ready", prefs.openMode == .hover ? "Move the pointer to the notch to open the island."
                                                            : "Click the notch to open the island.")
            VStack(alignment: .leading, spacing: 14) {
                tip("arrow.left.arrow.right", "Swipe with two fingers, or roll the mouse wheel over the icons, to change tabs")
                tip("waveform", "Press and hold the notch, then say what you need")
                tip("tray.and.arrow.down.fill", "Drop files on the notch to keep them on the shelf")
                tip("cursorarrow.click.2", "Right-click a tab to hide it or choose others")
                tip("gearshape.fill", "The gear in the island opens every setting")
            }
            Button("Show Me the Island") { if !model.isOpen { model.toggleFromKeyboard() } }
            Spacer(minLength: 0)
        }
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.accentColor).frame(width: 24)
            Text(text).font(.system(size: 13))
        }
    }
}
