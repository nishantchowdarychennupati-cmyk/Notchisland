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
    private var isTight: Bool { model.openSize.width < 850 }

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

            VStack(spacing: 8) {
                slider("Display", brightness.brightness < 0.5 ? "sun.min.fill" : "sun.max.fill", Double(brightness.brightness), available: brightness.isAvailable,
                       target: .brightness) { brightness.set(Float($0)) }
                slider("Sound", CompactView.volumeSymbol(audio.volume, muted: audio.isMuted), audio.isMuted ? 0 : Double(audio.volume), available: audio.canSetVolume,
                       target: .volume) { audio.setVolume(Float($0)) }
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
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white.opacity(0.7))
                }
                if let light = switches.keyboardLight {
                    slider("Keyboard", light < 0.05 ? "light.min" : "light.max", Double(light), available: true, target: .app("keyboard")) { switches.setKeyboardLight(Float($0)) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(width: isTight ? 146 : 202)
            .frame(maxHeight: .infinity)
            .islandCard()
            .staggerIn(1)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(isTight ? 34 : 38), spacing: 5), count: 4), spacing: 6) {
                paperButton
                action("display.2", "Desk Display") { model.openDesk?() }
                action("eye.fill", "Rest your eyes for a moment") { model.breaks.start(trial: true) }
                action("lock.fill", "Lock the screen") { SystemSwitches.lockScreen() }
                action("display", "Turn the display off") { SystemSwitches.sleepDisplay() }
                action("sparkles.tv", "Start the screen saver") { SystemSwitches.startScreenSaver() }
                action("rectangle.3.group", "Mission Control") { SystemSwitches.missionControl() }
                action("menubar.dock.rectangle", "Show the desktop") { SystemSwitches.showDesktop() }
                action("camera.viewfinder", "Screenshot of an area") { model.screenCapture.screenshot(.selection) }
                action("sparkles", "Cleaning mode: switches the keyboard off while you wipe it") { model.startCleaning() }
                action("eyedropper", "Pick a colour") { model.screenCapture.pickColor() }
                action("text.viewfinder", "Copy text from the screen") { model.screenCapture.copyTextFromScreen() }
            }
            .padding(.vertical, 6)
            .frame(width: isTight ? 162 : 182)
            .frame(maxHeight: .infinity)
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .islandCard(cornerRadius: 16)
        }
        .buttonStyle(TileStyle())
        .animation(.easeOut(duration: 0.2), value: on)
        .disabled(!available)
        .opacity(available || !switches.isRead ? 1 : 0.4)
        .help(available ? "Turn \(name) \(on ? "off" : "on")" : "\(name) can’t be changed on this Mac")
    }

    private func slider(_ name: String, _ symbol: String, _ value: Double, available: Bool, target: WheelTarget, set: @escaping (Double) -> Void) -> some View {
        IslandSlider(value: value, symbol: symbol, color: .white, onChange: set)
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
        Button { paper.toggle() } label: {
            Image(systemName: "doc.plaintext.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(paper.showing == nil ? .white : .black)
                .frame(width: 34, height: 34)
                .background(Circle().fill(.white.opacity(paper.showing == nil ? 0.14 : 0.92)))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .animation(.easeOut(duration: 0.2), value: paper.showing)
        .contextMenu { ForEach(paper.s.favourites) { kind in Button(kind.title) { paper.choose(kind); paper.s.on = true } } }
        .help(paper.showing.map { "\($0.title) paper is on. Click to put it away" } ?? "Paper over the screen: grain instead of glare")
    }

    /// Closes the island first, so it isn't in the way.
    private func action(_ symbol: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button {
            model.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: run)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 34, height: 34)
                .background(Circle().fill(.white.opacity(0.14)))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .help(help)
    }
}

/// Tiles sink a little under a click, like Control Centre's.
struct TileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
