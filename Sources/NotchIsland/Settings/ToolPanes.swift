import SwiftUI

// The pages of what came with version 13.

// MARK: - Keys & text

struct TypingPane: View {
    @ObservedObject private var box = Toolbox.shared
    @State private var open: UUID?

    var body: some View {
        Form {
            Section {
                Toggle("Short words become long ones", isOn: $box.s.expands)
                if box.s.expands {
                    PermissionNote(permission: .accessibility)
                    ForEach($box.s.snippets) { $snippet in
                        DisclosureGroup(isExpanded: Binding(get: { open == snippet.id }, set: { open = $0 ? snippet.id : nil })) {
                            TextEditor(text: $snippet.text).font(.body).frame(minHeight: 74)
                        } label: {
                            HStack {
                                TextField("Short", text: $snippet.trigger).labelsHidden().frame(width: 110)
                                Text(snippet.text.replacingOccurrences(of: "\n", with: " ")).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                RemoveButton { box.s.snippets.removeAll { $0.id == snippet.id } }
                            }
                        }
                    }
                    Button("Add…") { let new = Snippet(trigger: ";new", text: ""); box.s.snippets.append(new); open = new.id }
                }
            } header: { Text("Text shortcuts") } footer: { Note("Type the short one in any app. {date}, {time}, {clipboard} and {cursor} are filled in. Nothing you type is kept, and password fields are never read.") }

            Section {
                Toggle("Writing tools for what’s selected (⌃⌥W)", isOn: $box.s.writingKey)
                Toggle("Hold ⌘ for the shortcuts of an app", isOn: $box.s.cheatSheet)
            } header: { Text("Help with words and keys") } footer: { Note("Writing tools correct, shorten or change the tone of a text on this Mac. They need Apple Intelligence.") }

            Section {
                Toggle("⇪ is a key of its own (Hyper)", isOn: $box.s.hyperKey)
                if box.s.hyperKey {
                    Toggle("A short press is Esc", isOn: $box.s.hyperEscape)
                    PermissionNote(permission: .accessibility)
                }
            } header: { Text("Hyper key") } footer: { Note("Held down, Caps Lock acts as ⌃⌥⇧⌘ together, so shortcuts with it never clash with those of an app. It’s itself again when you switch this off or quit NotchIsland.") }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Screen & sound

struct HelpersPane: View {
    @ObservedObject private var box = Toolbox.shared
    @ObservedObject private var inputs = Toolbox.shared.inputs

    var body: some View {
        Form {
            Section {
                Toggle("Show keys on the screen", isOn: $box.s.showsKeys)
                if box.s.showsKeys {
                    Toggle("Plain letters, too", isOn: $box.s.showsAllKeys)
                    Toggle("Rings where you click", isOn: $box.s.showsClicks)
                    PermissionNote(permission: .accessibility)
                }
                Toggle("Zoom in on clicks after a recording", isOn: $box.s.zoomsFilms)
            } header: { Text("Showing something") } footer: { Note("The zoomed film lies beside the original, which stays as it is.") }

            Section("The window you’re in") {
                Toggle("Dim everything else", isOn: $box.s.dims)
                if box.s.dims { LabeledContent("How dark") { Slider(value: $box.s.dimLevel, in: 0.1...0.85).frame(width: 200) } }
            }

            Section {
                Toggle("Put windows back when a display is connected again", isOn: $box.s.restoresWindows)
                if box.s.restoresWindows { PermissionNote(permission: .accessibility) }
            } header: { Text("Displays") } footer: { Note("NotchIsland remembers where your windows were with each set of displays.") }

            Section {
                Toggle("Push to talk", isOn: $box.s.pushToTalk)
                if box.s.pushToTalk {
                    Picker("Talk while holding", selection: $box.s.talkKey) { ForEach(PushToTalk.keys, id: \.0) { Text($0.1).tag($0.0) } }
                    PermissionNote(permission: .accessibility)
                }
                Picker("Always use this microphone", selection: $box.s.microphone) {
                    Text("macOS decides").tag("")
                    ForEach(inputs.inputs) { Text($0.name).tag($0.id) }
                    if !box.s.microphone.isEmpty, !inputs.inputs.contains(where: { $0.id == box.s.microphone }) { Text("Not connected").tag(box.s.microphone) }
                }
            } header: { Text("Microphone") } footer: { Note("With push to talk your microphone is muted in every app until you hold the key. Keeping one microphone stops headphones from taking over, which also keeps their sound good.") }

            Section("For fun") {
                Toggle("A pet beside the notch", isOn: $box.s.pet)
                if box.s.pet { Picker("Who", selection: $box.s.petKind) { ForEach(PetArt.kinds, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented) }
            }
        }
        .formStyle(.grouped)
        .onAppear { inputs.refresh() }
    }
}

// MARK: - Privacy

struct PrivatePane: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject private var box = Toolbox.shared
    @ObservedObject private var log = Toolbox.shared.sensors.store
    @State private var person = ""

    var body: some View {
        Form {
            Section {
                Toggle("Hide private things while my screen is shared", isOn: $box.s.hidesWhileSharing)
                if box.s.hidesWhileSharing { Toggle("Cover the files on the desktop", isOn: $box.s.hidesDesktop) }
            } header: { Text("Sharing your screen") } footer: { Note("During a call in which your screen is seen, NotchIsland shows no notifications and no clipboard.") }

            Section {
                Toggle("Never keep card numbers and access keys", isOn: $box.s.forgetsSecrets)
                Picker("The vault locks after", selection: $box.s.vaultMinutes) { Text("5 minutes").tag(5); Text("10 minutes").tag(10); Text("30 minutes").tag(30); Text("When the Mac locks").tag(0) }
            } header: { Text("Clipboard and vault") }

            Section {
                if !prefs.notificationMirror { Note("Switch on “Show notifications in the notch” under General → Integrations first.") }
                AppPickerList(apps: $box.s.mutedApps)
            } header: { Text("Apps that stay out of the notch") } footer: { Note("Their notifications still appear the way macOS shows them.") }

            Section {
                ForEach(box.s.people, id: \.self) { name in HStack { Label(name, systemImage: "star.fill"); Spacer(); RemoveButton { box.s.people.removeAll { $0 == name } } } }
                HStack { TextField("Name", text: $person, prompt: Text("As it appears in a notification")).labelsHidden().onSubmit(add); Button("Add", action: add).disabled(person.trimmingCharacters(in: .whitespaces).isEmpty) }
            } header: { Text("Important people") } footer: { Note("Their messages stay in the notch three times as long, even from an app you’ve kept out. For messages during a Focus, allow the person in System Settings → Focus: macOS holds the others back before any app sees them.") }

            Section {
                Toggle("Note who uses the camera and microphone", isOn: $box.s.logsSensors)
                ForEach(log.v.suffix(12).reversed()) { entry in
                    LabeledContent { Text("\(entry.start.formatted(date: .abbreviated, time: .shortened))\(entry.end.map { ", \(Duration.seconds(max($0.timeIntervalSince(entry.start), 1)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2)))" } ?? ", on now")").monospacedDigit() } label: { Label(entry.app, systemImage: entry.isCamera ? "camera.fill" : "mic.fill") }
                }
                if !log.v.isEmpty { Button("Clear") { log.v = [] } }
            } header: { Text("Camera and microphone") } footer: { Note("macOS doesn’t say which app has the camera, so there it’s the one in front at that moment. The list never leaves this Mac.") }
        }
        .formStyle(.grouped)
    }
    private func add() { let name = person.trimmingCharacters(in: .whitespaces); if !name.isEmpty, !box.s.people.contains(name) { box.s.people.append(name) }; person = "" }
}

// MARK: - Home, cloud & folders

struct OnlinePane: View {
    @ObservedObject private var box = Toolbox.shared
    @ObservedObject private var home = HomeDesk.shared
    @State private var token = ""
    @State private var secret = ""
    @State private var hasLoaded = false

    private func folder(_ path: Binding<String>, _ none: String) -> some View {
        HStack {
            Text(path.wrappedValue.isEmpty ? none : (path.wrappedValue as NSString).lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
            Button("Choose…") {
                let panel = NSOpenPanel()
                (panel.canChooseDirectories, panel.canChooseFiles, panel.canCreateDirectories) = (true, false, true)
                if panel.isAnswered(), let url = panel.url { path.wrappedValue = url.path }
            }
        }
    }

    var body: some View {
        Form {
            Section {
                ForEach($box.s.rules) { $rule in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Picker("New files", selection: $rule.kind) { ForEach(FolderRule.Kind.allCases, id: \.self) { Text($0.title).tag($0) } }; RemoveButton { box.s.rules.removeAll { $0.id == rule.id } } }
                        LabeledContent("in") { folder($rule.folder, "Choose a folder") }
                        Picker("Then", selection: $rule.act) { ForEach(FolderRule.Act.allCases, id: \.self) { Text($0.title).tag($0) } }
                        if rule.act == .move { LabeledContent("to") { folder($rule.target, "Choose a folder") } }
                    }
                    .padding(.vertical, 3)
                }
                Button("New Rule") { box.s.rules.append(FolderRule(folder: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path ?? "", kind: .pictures)) }
            } header: { Text("Folders that tidy themselves") } footer: { Note("Only files that arrive from now on. The first rule that fits is the one that counts.") }

            Section {
                TextField("Address", text: $box.s.homeAddress, prompt: Text("homeassistant.local:8123"))
                SecureField("Access token", text: $token).onChange(of: token) { _, new in if hasLoaded { HomeDesk.token = new } }
            } header: { Text("Home Assistant") } footer: { Note("You’ll find the token in Home Assistant under your name → Security → Long-lived access tokens. It’s kept in your Keychain.") }

            Section("Philips Hue") {
                if box.s.hueAddress.isEmpty { Button(home.isPairing ? "Press the round button on the bridge…" : "Connect…") { home.pairHue() }.disabled(home.isPairing) }
                else { LabeledContent("Bridge", value: box.s.hueAddress); Button("Disconnect", role: .destructive) { box.s.hueAddress = "" } }
            }

            Section {
                Toggle("Use my own storage for share links", isOn: $box.s.usesCloud)
                if box.s.usesCloud {
                    TextField("Address", text: $box.s.cloud.endpoint, prompt: Text("https://….r2.cloudflarestorage.com"))
                    TextField("Region", text: $box.s.cloud.region, prompt: Text("auto"))
                    TextField("Bucket", text: $box.s.cloud.bucket)
                    TextField("Access key", text: $box.s.cloud.key)
                    SecureField("Secret key", text: $secret).onChange(of: secret) { _, new in if hasLoaded { ShareLinks.secret = new } }
                    TextField("Public address", text: $box.s.cloud.publicAddress, prompt: Text("Optional"))
                    Stepper("Links work for \(box.s.cloud.days) days", value: $box.s.cloud.days, in: 1...7)
                }
            } header: { Text("Share links") } footer: { Note("Amazon S3, Cloudflare R2 and others like them. Without storage of your own, NotchIsland asks each time before it puts a file on a public server that deletes it after a while.") }

            Section("News feeds") { list($box.s.feeds); Button("Add…") { NewsDesk.shared.addFeed() } }
            Section("Markets") { list($box.s.quotes); Button("Add…") { NewsDesk.shared.addQuote() } }
        }
        .formStyle(.grouped)
        // (Read from the Keychain once, and not written back just for having been shown.)
        .onAppear { (token, secret) = (box.s.homeAddress.isEmpty ? "" : HomeDesk.token, box.s.usesCloud ? ShareLinks.secret : ""); DispatchQueue.main.async { hasLoaded = true } }
        .onDisappear { hasLoaded = false }
        .onChange(of: box.s.homeAddress) { _, _ in if hasLoaded { home.setVisible(false) } }
    }
    private func list(_ items: Binding<[String]>) -> some View { ForEach(items.wrappedValue, id: \.self) { item in HStack { Text(item).lineLimit(1).truncationMode(.middle); Spacer(); RemoveButton { items.wrappedValue.removeAll { $0 == item } } } } }
}
