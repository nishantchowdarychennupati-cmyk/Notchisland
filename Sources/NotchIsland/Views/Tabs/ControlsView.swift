import SwiftUI

/// Control Centre in the island: the switches you reach for most, big sliders, and one-press actions.
struct ControlsView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var switches: SystemSwitches
    @ObservedObject var audio: SystemAudio
    @ObservedObject var brightness: BrightnessController
    @ObservedObject var keepAwake: KeepAwake
    @ObservedObject var mic: MicMonitor
    @ObservedObject var watch: SystemWatch
    @ObservedObject private var paper = PaperScreen.shared
    @ObservedObject private var permissions = PermissionCenter.shared
    @ObservedObject private var prefs = Preferences.shared

    init(model: IslandModel) {
        self.model = model
        switches = model.switches
        audio = model.audio
        brightness = model.brightness
        keepAwake = model.keepAwake
        mic = model.mic
        watch = model.watch
    }

    /// On a smaller screen the sliders and buttons give way first, so the names of the switches always fit.
    private var isTight: Bool { stageWidth < 810 }
    @Environment(\.stageWidth) private var stageWidth

    var body: some View {
        HStack(spacing: isTight ? 8 : 10) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                tile("Wi-Fi", switches.wifiOn == false ? "wifi.slash" : "wifi", .blue, on: switches.wifiOn ?? false,
                     detail: switches.isRead ? (switches.wifiOn == true ? (switches.wifiName ?? "On") : "Off") : "…", available: switches.wifiOn != nil) {
                    switches.setWiFi(!(switches.wifiOn ?? false))
                }
                let mayUse = permissions.isAllowed(.bluetooth)
                tile("Bluetooth", "dot.radiowaves.left.and.right", .blue, on: switches.bluetoothOn ?? false, detail: mayUse ? (switches.isRead ? nil : "…") : "Allow…", available: switches.bluetoothOn != nil || !mayUse) {
                    if mayUse { switches.setBluetooth(!(switches.bluetoothOn ?? false)) } else { permissions.ask(.bluetooth) }
                }
                tile("Dark Mode", switches.isDark ? "moon.fill" : "sun.max.fill", .indigo, on: switches.isDark, detail: switches.isRead ? nil : "…") { switches.setDark(!switches.isDark) }
                }
                GridRow {
                tile("Night Shift", "sun.horizon.fill", .orange, on: switches.nightShiftOn ?? false, detail: switches.isRead ? nil : "…", available: switches.nightShiftOn != nil) {
                    switches.setNightShift(!(switches.nightShiftOn ?? false))
                }
                tile("Keep Awake", keepAwake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer", .orange, on: keepAwake.isOn,
                     detail: keepAwake.until.map { "Until \($0.formatted(date: .omitted, time: .shortened))" }) { keepAwake.toggle() }
                tile("Microphone", mic.isMuted ? "mic.slash.fill" : "mic.fill", .red, on: mic.isMuted, detail: mic.isMuted ? "Muted" : (mic.isInUse ? "In use" : "On")) {
                    mic.toggleMute()
                }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .staggerIn(0)

            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    slider("Display", brightness.brightness < 0.5 ? "sun.min.fill" : "sun.max.fill", Double(brightness.brightness), available: brightness.isAvailable,
                           target: .brightness) { brightness.set(Float($0)) }
                    slider("Sound", CompactView.volumeSymbol(audio.volume, muted: audio.isMuted), audio.isMuted ? 0 : Double(audio.volume), available: audio.canSetVolume,
                           target: .volume) { audio.setVolume(Float($0)) }
                    if let light = switches.keyboardLight {
                        slider("Keyboard light", light < 0.05 ? "light.min" : "light.max", Double(light), available: true, target: .app("keyboard")) { switches.setKeyboardLight(Float($0)) }
                    }
                }
                if !watch.accessories.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(watch.accessories.prefix(3)) { item in
                            HStack(spacing: 4) {
                                Image(systemName: item.symbol).font(.system(size: 12))
                                Text("\(item.level)%").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                                    .foregroundStyle(item.level <= 15 ? Color.red : Color.white)
                            }
                            .help(item.name)
                        }
                    }
                    .foregroundStyle(.white.opacity(0.7))
                }
            }
            .frame(width: switches.keyboardLight == nil ? (isTight ? 112 : 134) : (isTight ? 152 : 186))
            .frame(maxHeight: 206)
            .frame(maxHeight: .infinity)
            .staggerIn(1)

            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    action("lock.fill", "Lock", "Lock the screen") { SystemSwitches.lockScreen() }
                    action("display", "Display Off", "Turn the display off") { SystemSwitches.sleepDisplay() }
                    Button { model.toggleFocus() } label: { ControlFace(symbol: model.focus.isOn == true ? "moon.fill" : "moon", name: "Focus", isOn: model.focus.isOn == true, tint: .indigo) }
                        .buttonStyle(TileStyle())
                        .help(model.focus.isOn == true ? "\(model.focus.modeName ?? "Focus") is on" : prefs.focusOnShortcut.isEmpty ? "Opens Focus settings. To switch it from here, pick a shortcut in Settings → Voice & Shortcuts" : "Turn Focus on")
                }
                GridRow {
                    action("display.2", "Desk", "Desk Display: clocks, music and widgets on the whole screen") { model.openDesk?() }
                    paperButton
                    more
                }
            }
            .padding(7)
            .frame(width: isTight ? 206 : 232)
            .frame(maxHeight: 206)
            .islandCard()
            .staggerIn(2)
        }
        .onAppear { switches.refresh() }
    }

    @ViewBuilder private func tile(_ name: String, _ symbol: String, _ color: Color, on: Bool, detail: String? = nil, available: Bool = true,
                                   action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 31, height: 31)
                    .background(Circle().fill(on ? color : Color.white.opacity(0.16)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(detail ?? (on ? "On" : "Off")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: 99)
            .islandCard(cornerRadius: 16)
        }
        .buttonStyle(TileStyle())
        .animation(.easeOut(duration: 0.2), value: on)
        .disabled(!available)
        .opacity(available || !switches.isRead ? 1 : 0.4)
        .help(available ? "Turn \(name) \(on ? "off" : "on")" : "\(name) can’t be changed on this Mac")
    }

    private func slider(_ name: String, _ symbol: String, _ value: Double, available: Bool, target: WheelTarget, set: @escaping (Double) -> Void) -> some View {
        TallSlider(value: value, symbol: symbol, name: name, onChange: set)
            .wheelTarget(target) { steps in
                switch target {
                case .brightness: brightness.set(min(max(brightness.brightness + Float(steps) / 32, 0), 1))
                case .volume: audio.setVolume(audio.volume + Float(steps) / 32)
                default: switches.setKeyboardLight((switches.keyboardLight ?? 0) + Float(steps) / 32)
                }
            }
            .disabled(!available)
            .opacity(available ? 1 : 0.35)
            .help(available ? name : "\(name) can’t be changed on this screen")
    }

    /// Paper over the screen, with the starred papers behind a right click.
    private var paperButton: some View {
        Button { paper.toggle() } label: { ControlFace(symbol: "doc.plaintext.fill", name: "Paper", isOn: paper.showing != nil, tint: Color(red: 0.93, green: 0.85, blue: 0.7), isBright: true) }
            .buttonStyle(TileStyle())
            .contextMenu { ForEach(paper.s.favourites) { kind in Button(kind.title) { paper.choose(kind); paper.s.on = true } } }
            .help(paper.showing.map { "\($0.title) paper is on. Click to put it away" } ?? "Paper over the screen: grain instead of glare")
    }

    /// What's needed less often, with its name.
    private var more: some View {
        MenuButton { [
            .item("Rest Your Eyes", symbol: "eye") { away { model.breaks.start(trial: true) } },
            .item("Clean the Keyboard", symbol: "sparkles") { away { model.startCleaning() } },
            .item("Screen Saver", symbol: "sparkles.tv") { away { SystemSwitches.startScreenSaver() } },
            .divider,
            .item("Mission Control", symbol: "rectangle.3.group") { away { SystemSwitches.missionControl() } },
            .item("Show Desktop", symbol: "menubar.dock.rectangle") { away { SystemSwitches.showDesktop() } },
        ] } label: { ControlFace(symbol: "ellipsis", name: "More", isOn: false, tint: .white) }
            .buttonStyle(TileStyle())
            .help("Rest your eyes, clean the keyboard and more")
    }

    /// Closes the island first, so it isn't in the way.
    private func away(_ run: @escaping () -> Void) {
        model.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: run)
    }

    private func action(_ symbol: String, _ name: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button { away(run) } label: { ControlFace(symbol: symbol, name: name, isOn: false, tint: .white) }.buttonStyle(TileStyle()).help(help)
    }
}

/// A button with its name, as big as its place.
struct ControlFace: View {
    let symbol: String
    let name: String
    let isOn: Bool
    let tint: Color
    var isBright = false
    var isSmall = false
    @State private var hovering = false

    var body: some View {
        VStack(spacing: isSmall ? 2 : 5) {
            Image(systemName: symbol).font(.system(size: isSmall ? 14 : 16, weight: .semibold)).frame(height: isSmall ? 17 : 20).contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce.up.byLayer, options: .speed(1.4), value: isOn)
                .scaleEffect(hovering ? 1.1 : 1).animation(Motion.quick, value: hovering)
            // (Always as high, so a name in slightly smaller letters stands level with its neighbours.)
            Text(name).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(height: 13).padding(.horizontal, 3)
        }
        .foregroundStyle(isOn && isBright ? .black : .white.opacity(isOn || hovering ? 1 : 0.85))
        // (On a high island they stay tiles, and don't become pillars.)
        .frame(maxWidth: .infinity, maxHeight: isSmall ? 74 : 92)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isOn ? tint : .white.opacity(hovering ? 0.17 : 0.09)))
        .contentShape(Rectangle())
        .onHover { inside in withAnimation(.easeOut(duration: 0.14)) { hovering = inside } }
        .animation(.easeOut(duration: 0.2), value: isOn)
    }
}

/// Tiles sink a little under a click, like Control Centre's.
struct TileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}
