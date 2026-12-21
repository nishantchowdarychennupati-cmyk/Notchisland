import AppKit
import ApplicationServices
import SwiftUI

// MARK: - Themes (in Appearance)

struct ThemesSection: View {
    @ObservedObject var themes: ThemeStore
    @State private var newName = ""

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(themes.all) { theme in
                        ThemeCard(theme: theme) { themes.apply(theme) }
                            .contextMenu {
                                Button("Apply") { themes.apply(theme) }
                                Button("Export…") { themes.export(theme) }
                                if !theme.builtIn {
                                    Divider()
                                    Button("Delete", role: .destructive) { themes.delete(theme) }
                                }
                            }
                    }
                }
                .padding(.vertical, 4)
            }
            HStack {
                TextField("Name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 180)
                Button("Save Current Look") {
                    themes.saveCurrent(named: newName)
                    newName = ""
                }
                Spacer()
                Button("Import…") { themes.importTheme() }
            }
        } header: {
            Text("Themes")
        } footer: {
            Text("Click a theme to apply it. Right-click to export it as a file you can share, or to delete your own.")
        }
    }
}

struct ThemeCard: View {
    let theme: Theme
    let apply: () -> Void

    private var accent: Color {
        theme.accentMode == "custom" ? (Color(hex: theme.customAccentHex) ?? .orange) : .accentColor
    }

    var body: some View {
        Button(action: apply) {
            VStack(spacing: 6) {
                ZStack(alignment: .top) {
                    LinearGradient(colors: [Color(red: 0.2, green: 0.3, blue: 0.6), Color(red: 0.6, green: 0.3, blue: 0.6)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    NotchShape(topRadius: 4, bottomRadius: theme.cornerRadius / 3)
                        .fill(Color.black)
                        .frame(width: 70, height: 26)
                        .overlay {
                            if theme.glowStyle != "off" {
                                NotchShape(topRadius: 4, bottomRadius: theme.cornerRadius / 3)
                                    .stroke(theme.glowStyle == "rainbow"
                                            ? AnyShapeStyle(AngularGradient(colors: [.pink, .orange, .yellow, .green, .cyan, .purple, .pink], center: .center))
                                            : AnyShapeStyle(accent), lineWidth: 1.2)
                            }
                        }
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 8, height: 8)
                        Capsule().fill(.white.opacity(0.8)).frame(width: 22, height: 3)
                    }
                    .padding(.top, 10)
                }
                .frame(width: 96, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(theme.name).font(.caption).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .help("Apply \(theme.name)")
    }
}

// MARK: - World: weather, clocks, live activities

struct WorldPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject var weather: WeatherService
    @State private var newZone = "Europe/Paris"

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        self.prefs = prefs
        weather = model.weather
    }

    private static let zones: [String] = TimeZone.knownTimeZoneIdentifiers.sorted()

    var body: some View {
        Form {
            Section {
                Toggle("Show weather", isOn: $prefs.weatherEnabled)
            } footer: {
                Text("Off: no weather anywhere (World tab, top bar or beside the notch), and nothing is fetched.")
            }

            if prefs.weatherEnabled {
            Section {
                Toggle("Use my location", isOn: $prefs.weatherUseLocation)
                TextField(prefs.weatherUseLocation ? "City (used if location is off)" : "City", text: $prefs.weatherCity)
                    .onSubmit { weather.refresh() }
                Picker("Units", selection: $prefs.weatherUnit) {
                    ForEach(TemperatureUnit.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Show the temperature beside the notch when nothing else is", isOn: $prefs.weatherInNotch)
                Toggle("Show the temperature in the island's top bar", isOn: $prefs.weatherInHeader)
                LabeledContent("Now") {
                    HStack {
                        if let now = weather.current {
                            Text("\(weather.formatted(now.temperature)) \(WeatherService.describe(code: now.code))\(weather.place.isEmpty ? "" : " · " + weather.place)")
                                .foregroundStyle(.secondary)
                        } else {
                            Text(statusText).foregroundStyle(.secondary)
                        }
                        Button("Refresh") { weather.refresh() }
                    }
                }
            } header: {
                Text("Weather")
            } footer: {
                Text("From Open-Meteo, free and without an account. Your approximate location (or city) is sent to it about every 30 minutes, only while weather is shown somewhere.")
            }
            }

            Section {
                ForEach(prefs.worldClocks, id: \.self) { zone in
                    HStack {
                        Text(ClockRow.city(TimeZone(identifier: zone) ?? .current))
                        Text(zone).foregroundStyle(.secondary).font(.caption)
                        Spacer()
                        Button { prefs.worldClocks.removeAll { $0 == zone } } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Picker("Add city", selection: $newZone) {
                        ForEach(Self.zones, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).tag($0) }
                    }
                    Button("Add") {
                        if !prefs.worldClocks.contains(newZone) { prefs.worldClocks.append(newZone) }
                    }
                    .disabled(prefs.worldClocks.count >= 6)
                }
            } header: {
                Text("World clocks")
            } footer: {
                Text("The World tab shows the first four.")
            }

            Section {
                Toggle("Follow a team", isOn: $prefs.sportsEnabled)
                if prefs.sportsEnabled {
                    Picker("League", selection: $prefs.sportsLeague) {
                        ForEach(SportsLeague.allCases) { Text($0.title).tag($0) }
                    }
                    TextField("Team (e.g. Arsenal, LAL)", text: $prefs.sportsTeam)
                    Toggle("Show the live score beside the notch", isOn: $prefs.sportsInNotch)
                }
                TextField("Track a flight (e.g. AA100, BA117, 6E2341)", text: $prefs.flightNumber)
            } header: {
                Text("Live scores & flights")
            } footer: {
                Text("Scores come from ESPN's public scoreboards; you'll get an alert when your team scores. Flights come from adsb.lol's free, community-run live data and show altitude, speed and route while in the air. Both check every minute while live, every 15 minutes otherwise, and not at all when empty.")
            }
        }
    }

    private var statusText: String {
        switch weather.status {
        case .loading: return "Loading…"
        case .needsLocation: return "Needs your location or a city"
        case .failed(let message): return message
        default: return "—"
        }
    }
}

// MARK: - Integrations

struct IntegrationsPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject var focus: FocusMonitor
    @State private var axTrusted = AXIsProcessTrusted()

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        self.prefs = prefs
        focus = model.focus
    }

    private var extensionFolder: URL? {
        Bundle.main.url(forResource: "BrowserExtension", withExtension: nil)
    }

    var body: some View {
        Form {
            NotificationSettingsSection(notifier: model.notifier, prefs: prefs)

            Section {
                Toggle("Show notifications in the notch", isOn: $prefs.notificationMirror)
                if prefs.notificationMirror && !axTrusted {
                    LabeledContent("Needs Accessibility permission") {
                        Button("Grant…") {
                            NotificationMirror.requestPermission()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { axTrusted = AXIsProcessTrusted() }
                        }
                    }
                }
            } header: {
                Text("Notifications")
            } footer: {
                Text("Banners from Messages, Mail, Calendar and other apps also slide out of the notch; click to open them. macOS has no official way to do this, so NotchIsland reads the banners with Accessibility permission. macOS still shows its own banner too.")
            }

            Section {
                Toggle("Alert when Focus turns on or off", isOn: $prefs.focusAlerts)
                LabeledContent("Status") {
                    HStack {
                        Text(focus.isOn == nil ? "Unknown" : (focus.isOn == true ? (focus.modeName ?? "On") : "Off"))
                            .foregroundStyle(.secondary)
                        if !focus.canRead {
                            Button("Allow Full Disk Access…") { SystemSettingsLink.open("Privacy_AllFiles") }
                        }
                    }
                }
            } header: {
                Text("Focus & Do Not Disturb")
            } footer: {
                Text("macOS keeps the current Focus in a protected file, so seeing it needs Full Disk Access for NotchIsland. To switch Focus from the island, choose shortcuts in Shortcuts & Dictation.")
            }

            Section {
                Toggle("Show browser audio in Now Playing", isOn: $prefs.browserMedia)
                HStack {
                    Button("Show Extension Folder") {
                        if let extensionFolder { NSWorkspace.shared.activateFileViewerSelecting([extensionFolder]) }
                    }
                    .disabled(extensionFolder == nil)
                    Button("Copy “chrome://extensions”") {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString("chrome://extensions", forType: .string)
                    }
                    .help("Paste it into your browser's address bar")
                }
            } header: {
                Text("Browser (YouTube, SoundCloud, web players)")
            } footer: {
                Text("Install the NotchIsland extension in Chrome, Arc, Brave or Edge: open chrome://extensions, turn on Developer mode, click “Load unpacked” and choose the BrowserExtension folder. It talks only to NotchIsland on this Mac. (Safari extensions need Apple's paid developer program, so Safari isn't supported.)")
            }

            Section {
                Toggle("Show when the microphone is in use (calls, recordings)", isOn: $prefs.micIndicator)
                Toggle("AirPods battery levels when they connect", isOn: $prefs.airpodsBattery)
            } header: {
                Text("Calls & audio")
            } footer: {
                Text("While any app uses the mic, the notch shows it; mute every app at once with ⌃⌥M or the mic button in Shortcuts & Dictation.")
            }

            Section {
                Toggle("Show download progress in the notch", isOn: $prefs.downloadActivity)
                Toggle("Put finished downloads on the File Shelf", isOn: $prefs.downloadsToShelf)
            } header: {
                Text("Downloads")
            } footer: {
                Text("Works with Safari, Chrome and other apps that report progress in your Downloads folder. macOS may ask once for access to Downloads.")
            }

            Section {
                Toggle("Show clicks in screen recordings", isOn: $prefs.screenRecordClicks)
                Toggle("Record microphone audio with screen recordings", isOn: $prefs.screenRecordAudio)
            } header: {
                Text("Screenshots & screen recording")
            } footer: {
                Text("Use the Quick buttons in the Shortcuts & Dictation tab. Screenshots go to your photos folder and recordings to your videos folder (Settings → Camera). macOS asks once for Screen Recording permission.")
            }
        }
        .onAppear { axTrusted = AXIsProcessTrusted() }
    }
}

/// Real macOS notifications (Notification Center and the lock screen) for important moments.
struct NotificationSettingsSection: View {
    @ObservedObject var notifier: Notifier
    @ObservedObject var prefs: Preferences

    var body: some View {
        Section {
            Toggle("Also send macOS notifications", isOn: $prefs.systemNotifications)
                .onChange(of: prefs.systemNotifications) { _, on in
                    if on && notifier.status == .notDetermined { notifier.requestPermission() }
                }
            if prefs.systemNotifications {
                LabeledContent("Permission") {
                    HStack {
                        Text(statusText).foregroundStyle(notifier.status == .authorized ? .green : .secondary)
                        if notifier.status == .notDetermined {
                            Button("Allow…") { notifier.requestPermission() }
                        } else if notifier.status == .denied {
                            Button("Open Notification Settings") { SystemSettingsLink.openPane("com.apple.Notifications-Settings.extension") }
                        }
                    }
                }
                ForEach(Notifier.Kind.allCases) { kind in
                    Toggle(kind.title, isOn: Binding(
                        get: { prefs.notifyKinds.contains(kind.rawValue) },
                        set: { on in
                            prefs.notifyKinds.removeAll { $0 == kind.rawValue }
                            if on { prefs.notifyKinds.append(kind.rawValue) }
                        }))
                }
                Button("Send a Test Notification") {
                    let saved = prefs.notifyKinds
                    if !saved.contains(Notifier.Kind.timers.rawValue) { prefs.notifyKinds.append(Notifier.Kind.timers.rawValue) }
                    notifier.post(.timers, title: "NotchIsland", body: "Notifications are working.", prefs: prefs)
                    prefs.notifyKinds = saved
                }
            }
        } header: {
            Text("Notifications from NotchIsland")
        } footer: {
            Text("Important moments also become regular macOS notifications, so they show in Notification Center and on the lock screen (apps can't draw on the lock screen itself). Music on the lock screen is handled by macOS: Music and Spotify already show their controls there.")
        }
        .onAppear { notifier.refreshStatus() }
    }

    private var statusText: String {
        switch notifier.status {
        case .authorized, .provisional, .ephemeral: return "Allowed"
        case .denied: return "Turned off in System Settings"
        default: return "Not asked yet"
        }
    }
}
