import AppKit
import ApplicationServices
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Dashboard

struct DashboardPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @State private var selected = 0

    private var profiles: [DashboardProfile] { prefs.dashboardProfiles }

    private func update(_ change: (inout DashboardProfile) -> Void) {
        var list = profiles
        guard list.indices.contains(selected) else { return }
        change(&list[selected])
        prefs.dashboardProfiles = list
    }

    var body: some View {
        Form {
            Section {
                Picker("Profile", selection: $selected) {
                    ForEach(Array(profiles.enumerated()), id: \.offset) { index, profile in
                        Text(profile.name + (profile.isScheduled ? "  ·  \(profile.startHour!):00–\(profile.endHour!):00" : "")).tag(index)
                    }
                }
                if profiles.indices.contains(selected) {
                    let profile = profiles[selected]
                    TextField("Name", text: Binding(get: { profile.name }, set: { name in update { $0.name = name } }))
                    ForEach(0..<4, id: \.self) { slot in
                        Picker("Slot \(slot + 1)", selection: Binding(
                            get: { profile.slots.indices.contains(slot) ? profile.slots[slot] : .empty },
                            set: { widget in update { p in
                                while p.slots.count < 4 { p.slots.append(.empty) }
                                p.slots[slot] = widget
                            } }
                        )) {
                            ForEach(DashboardWidget.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                        }
                    }
                    Toggle("Switch to this profile automatically", isOn: Binding(
                        get: { profile.isScheduled },
                        set: { on in update { $0.startHour = on ? 9 : nil; $0.endHour = on ? 17 : nil } }))
                    if profile.isScheduled {
                        Stepper("From \(profile.startHour ?? 9):00", value: Binding(
                            get: { profile.startHour ?? 9 }, set: { v in update { $0.startHour = v } }), in: 0...23)
                        Stepper("Until \(profile.endHour ?? 17):00", value: Binding(
                            get: { profile.endHour ?? 17 }, set: { v in update { $0.endHour = v } }), in: 0...23)
                        Picker("On", selection: Binding(get: { profile.days }, set: { d in update { $0.days = d } })) {
                            ForEach(DashboardProfile.Days.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                HStack {
                    Button("New Profile") {
                        var list = profiles
                        list.append(DashboardProfile(name: "Profile \(list.count + 1)", slots: [.clock, .weather, .todos, .media]))
                        prefs.dashboardProfiles = list
                        selected = list.count - 1
                    }
                    Button("Delete Profile", role: .destructive) {
                        var list = profiles
                        guard list.count > 1, list.indices.contains(selected) else { return }
                        list.remove(at: selected)
                        prefs.dashboardProfiles = list
                        selected = 0
                    }
                    .disabled(profiles.count <= 1)
                    Spacer()
                    Button("Restore Defaults") { prefs.dashboardProfilesData = Data(); selected = 0 }
                }
            } header: {
                Text("Profiles & widget slots")
            } footer: {
                Text("Each profile fills the Dashboard's four slots. With automatic switching on, a profile takes over during its hours (for example Work on weekdays 9–18); otherwise the one you pick in the Dashboard's menu is used.")
            }

            Section("Switching") {
                Toggle("Switch profiles by time of day", isOn: $prefs.dashboardAutoSwitch)
                Picker("Otherwise use", selection: $prefs.dashboardProfile) {
                    ForEach(profiles) { Text($0.name).tag($0.name) }
                }
            }

            Section {
                Stepper("Work starts at \(prefs.workStartHour):00", value: $prefs.workStartHour, in: 0...23)
                Stepper("Work ends at \(prefs.workEndHour):00", value: $prefs.workEndHour, in: 1...24)
            } header: {
                Text("Day Progress")
            } footer: {
                Text("The Day Progress widget shows how far through your work day, the day, week and year you are.")
            }

            Section {
                Toggle("Count Screen Time", isOn: $prefs.screenTimeEnabled)
                ForEach(prefs.appLimits.keys.sorted(), id: \.self) { id in
                    HStack {
                        AppIcon(bundleID: id).frame(width: 18, height: 18)
                        Picker(AppNames.name(of: id), selection: Binding(get: { prefs.appLimits[id] ?? 60 }, set: { prefs.appLimits[id] = $0 == 0 ? nil : $0 })) {
                            ForEach(ScreenTimeTracker.limits(with: prefs.appLimits[id]), id: \.self) { Text(ScreenTimeTracker.words($0) + " a day").tag($0) }
                            Divider()
                            Text("No Limit").tag(0)
                        }
                    }
                }
                Button("Limit an App…") {
                    let panel = NSOpenPanel()
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    panel.allowedContentTypes = [.application]
                    if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier, prefs.appLimits[id] == nil { prefs.appLimits[id] = 60 }
                }
                .disabled(!prefs.screenTimeEnabled)
            } header: {
                Text("Screen Time")
            } footer: {
                Text("Screen Time is counted by NotchIsland on this Mac only (macOS doesn't share its own Screen Time with apps). When an app has used up its time, the island says so and offers 15 more minutes. You can also right-click an app in the Screen Time module.")
            }

            Section {
                ForEach(Array(prefs.pinnedApps.enumerated()), id: \.offset) { index, path in
                    HStack {
                        AppIcon(path: path).frame(width: 18, height: 18)
                        Text(FileManager.default.displayName(atPath: path))
                        Spacer()
                        Button { if prefs.pinnedApps.indices.contains(index) { prefs.pinnedApps.remove(at: index) } } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button("Add App…") {
                    let panel = NSOpenPanel()
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    panel.allowedContentTypes = [.application]
                    panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK { prefs.pinnedApps.append(contentsOf: panel.urls.map(\.path)) }
                }
            } header: {
                Text("App Shortcuts")
            } footer: {
                Text("App Shortcuts appear in the App Shortcuts dashboard widget.")
            }
        }
    }
}

// MARK: - Drop Actions & Window Snap

struct DropSnapPane: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                let chosen = prefs.dropActions.compactMap(DropAction.init(rawValue:))
                ForEach(Array(chosen.enumerated()), id: \.element) { index, action in
                    HStack {
                        Label(action.title, systemImage: action.symbol)
                        Spacer()
                        Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }.disabled(index == 0)
                        Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }.disabled(index == chosen.count - 1)
                        Button { prefs.dropActions.removeAll { $0 == action.rawValue } } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }
                        .disabled(chosen.count <= 1)
                    }
                    .buttonStyle(.borderless)
                }
                let available = DropAction.allCases.filter { !chosen.contains($0) }
                if !available.isEmpty {
                    Menu("Add Action") {
                        ForEach(available) { action in
                            Button { prefs.dropActions.append(action.rawValue) } label: { Label(action.title, systemImage: action.symbol) }
                        }
                    }
                }
                LabeledContent("Move to") {
                    HStack {
                        Text(prefs.moveFolder.isEmpty ? "Desktop" : (prefs.moveFolder as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary)
                        Button("Choose…") {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            panel.canCreateDirectories = true
                            if panel.runModal() == .OK, let url = panel.url { prefs.moveFolder = url.path }
                        }
                    }
                }
            } header: {
                Text("Drop Actions")
            } footer: {
                Text("When you drag files onto the island, each action becomes a drop zone. Compress makes a .zip and Convert makes a copy next to the original; the results land on the shelf and are shown in Finder.")
            }

            Section {
                Toggle("Snap windows by dragging them to the top", isOn: $prefs.snapEnabled)
                Toggle("Move windows with ⌃⌥ and the arrow keys", isOn: $prefs.windowKeys)
                if prefs.windowKeys {
                    LabeledContent("Left, right", value: "⌃⌥← ⌃⌥→  again for ⅓ and ⅔")
                    LabeledContent("Fill the screen", value: "⌃⌥↑  again for the top half")
                    LabeledContent("Put it back", value: "⌃⌥↓")
                    if let other = WindowSnapper.otherManager { Text("\(other) is running, so these keys are left to it.").foregroundStyle(.orange) }
                }
                if prefs.snapEnabled || prefs.windowKeys { PermissionNote(permission: .accessibility) }
            } header: {
                Text("Window Snap")
            } footer: {
                Text("Drag any window by its title bar to the top of the screen: layouts (halves, thirds, fill) drop down under the notch. Let go over one to snap the window into place.")
            }
        }
    }

    private func move(_ index: Int, by offset: Int) {
        var list = prefs.dropActions
        let target = index + offset
        guard list.indices.contains(index), list.indices.contains(target) else { return }
        list.swapAt(index, target)
        prefs.dropActions = list
    }
}

// MARK: - Code & AI

struct CodePane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @State private var installed = AgentMonitor.isInstalled
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Toggle("Follow Claude Code sessions", isOn: $prefs.aiCodingEnabled)
                Toggle("Alert when Claude finishes or needs input", isOn: $prefs.aiCodingAlerts)
                LabeledContent("Claude Code") {
                    HStack {
                        Text(installed ? "Connected" : "Not connected").foregroundStyle(installed ? .green : .secondary)
                        Button(installed ? "Reconnect" : "Connect") {
                            message = AgentMonitor.installHooks()
                            installed = AgentMonitor.isInstalled
                        }
                        Button("Open Settings File") {
                            NSWorkspace.shared.activateFileViewerSelecting([AgentMonitor.settingsURL])
                        }
                    }
                }
                Toggle("Answer Claude’s questions in the notch", isOn: Binding(get: { prefs.agentAnswers }, set: { on in
                    message = AgentMonitor.setAnswers(on)
                    if message == nil { prefs.agentAnswers = on }
                }))
                if prefs.agentAnswers {
                    Text("When Claude Code asks “may I run this?” while you’re in another app, the island shows the command with Allow and Deny. In the terminal nothing changes: it asks there, as always. Long commands can only be allowed in the terminal, where you can read all of them. Sessions that are already open need a restart.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let message { Text(message).foregroundStyle(.orange) }
            } header: {
                Text("AI Coding (Beta)")
            } footer: {
                Text("Connect adds small hooks to ~/.claude/settings.json (a backup is kept next to it). Claude Code then tells NotchIsland — on this Mac only — when you send a prompt, when it needs your input and when it's done. Working sessions show beside the notch; you're alerted when one finishes or asks for you.")
            }

            Section {
                Toggle("Show GitHub pull requests", isOn: $prefs.codeHostingEnabled)
                LabeledContent("Token") {
                    Text(Keychain.token == nil ? "Add one in Settings → About" : "Using the token saved in About")
                        .foregroundStyle(.secondary)
                }
                Button("Check Now") { model.codeHosting.refresh() }
                    .disabled(!prefs.codeHostingEnabled)
            } header: {
                Text("Code hosting")
            } footer: {
                Text("Shows reviews requested from you and your open pull requests with their checks (green, red, running). The token needs read access to pull requests and the repositories you work in. GitLab and Bitbucket aren't supported yet.")
            }
        }
        .onAppear { installed = AgentMonitor.isInstalled }
    }
}

// MARK: - Screenshots & Recording

struct CapturePane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                Picker("After taking a screenshot", selection: $prefs.shotDestination) {
                    Text("Save to folder").tag("file")
                    Text("Copy to clipboard").tag("clipboard")
                    Text("Save and copy").tag("both")
                }
                Picker("Format", selection: $prefs.shotFormat) {
                    ForEach(ScreenCaptureService.formats, id: \.self) { Text($0.uppercased()).tag($0) }
                }
                Picker("Delay", selection: $prefs.shotDelay) {
                    Text("None").tag(0)
                    Text("3 seconds").tag(3)
                    Text("5 seconds").tag(5)
                    Text("10 seconds").tag(10)
                }
                Toggle("Include the pointer (whole-screen shots)", isOn: $prefs.shotCursor)
                Toggle("Keep the window shadow (window shots)", isOn: $prefs.shotShadow)
                Toggle("Shutter sound", isOn: $prefs.shotSound)
            } header: {
                Text("Screenshots")
            } footer: {
                Text("The Capture module also copies text from anything on screen or reads a QR code (drag over it), and picks colours as hex codes. A pinned part of the screen stays above everything: drag it, scroll on it to resize it, double-click it to put it away.")
            }

            Section {
                Picker("Record", selection: $prefs.recSource) {
                    ForEach(ScreenCaptureService.Source.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                }
                Toggle("Record the Mac's sound", isOn: $prefs.recSystemAudio)
                Toggle("Record the microphone", isOn: $prefs.screenRecordAudio)
                Toggle("Highlight clicks", isOn: $prefs.screenRecordClicks)
                Toggle("Show the pointer", isOn: $prefs.recCursor)
                Picker("Frame rate", selection: $prefs.recFPS) {
                    Text("30 fps").tag(30)
                    Text("60 fps").tag(60)
                }
                Picker("Video format", selection: $prefs.recHEVC) {
                    Text("HEVC (smaller files)").tag(true)
                    Text("H.264 (plays everywhere)").tag(false)
                }
                Toggle("3-second countdown in the island", isOn: $prefs.recCountdown)
                Toggle("Leave NotchIsland out of the video", isOn: $prefs.recExcludeIsland)
            } header: {
                Text("Screen recording")
            } footer: {
                Text("Click the red dot in the island to stop. Recording a single window, the Mac's sound and click highlights need macOS 15 or later; on macOS 14 the built-in recorder records the screen or an area.")
            }

            Section("After capturing") {
                Toggle("Add to the File Shelf", isOn: $prefs.captureToShelf)
                Toggle("Open it (e.g. in Preview to mark it up)", isOn: $prefs.captureOpenAfter)
                LabeledContent("Screenshots") {
                    Button("Show in Finder") { reveal(prefs.photoFolderURL) }
                }
                LabeledContent("Recordings") {
                    Button("Show in Finder") { reveal(prefs.videoFolderURL) }
                }
            }

            Section {
                Toggle("Capture shortcuts", isOn: $prefs.captureHotKeys)
                if prefs.captureHotKeys {
                    LabeledContent("Screenshot of an area", value: "⌃⌥S")
                    LabeledContent("Start / stop recording", value: "⌃⌥R")
                    LabeledContent("Pin a part of the screen", value: "⌃⌥⇧S")
                    LabeledContent("Copy text, or read a QR code", value: "⌃⌥T")
                    LabeledContent("Pick a colour", value: "⌃⌥C")
                }
            } header: {
                Text("Keyboard")
            }

            Section {
                LabeledContent("Screen Recording") { PermissionButton(permission: .screenRecording) }
            } footer: {
                Text("macOS asks once for Screen Recording permission. If captures come out blank, switch NotchIsland on there and reopen it.")
            }
        }
    }

    private func reveal(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}
