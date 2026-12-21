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
                ForEach(Array(prefs.pinnedApps.enumerated()), id: \.offset) { index, path in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18)
                        Text(FileManager.default.displayName(atPath: path))
                        Spacer()
                        Button { prefs.pinnedApps.remove(at: index) } label: {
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
                Text("Screen Time & App Shortcuts")
            } footer: {
                Text("Screen Time is counted by NotchIsland on this Mac only (macOS doesn't share its own Screen Time with apps). App Shortcuts appear in the App Shortcuts widget.")
            }
        }
    }
}

// MARK: - Drop Actions & Window Snap

struct DropSnapPane: View {
    @ObservedObject var prefs: Preferences
    @State private var axTrusted = AXIsProcessTrusted()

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
                if prefs.snapEnabled && !axTrusted {
                    LabeledContent("Needs Accessibility permission") {
                        Button("Grant…") {
                            WindowSnapper.requestPermission()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { axTrusted = AXIsProcessTrusted() }
                        }
                    }
                }
            } header: {
                Text("Window Snap")
            } footer: {
                Text("Drag any window by its title bar to the top of the screen: layouts (halves, thirds, fill) drop down under the notch. Let go over one to snap the window into place.")
            }
        }
        .onAppear { axTrusted = AXIsProcessTrusted() }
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
