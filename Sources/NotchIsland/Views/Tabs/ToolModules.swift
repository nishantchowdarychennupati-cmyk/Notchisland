import SwiftUI

// The modules that came with version 13.

/// The card beside the list of pages.
private struct PageCard<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ZStack { content() }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(1)
    }
}

/// A list that fades out at its lower edge where there's more, instead of cutting a line in half.
private struct SoftList<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView(.vertical, showsIndicators: false) { content().padding(.bottom, 10) }
            .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 10) } }
            // (The fade lies in the margin below: a list that fits is never touched by it.)
            .padding(.bottom, -10)
    }
}

private struct SmallText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
}

// MARK: - Tools

struct ToolsView: View {
    let model: IslandModel
    @ObservedObject private var box = Toolbox.shared
    @ObservedObject private var captions = LiveCaptions.shared
    @ObservedObject private var scribe = MeetingScribe.shared
    @AppStorage("toolsPage") private var page = Tool.Page.screen
    @State private var turn = 0

    private static let pages: [SideMenu<Tool.Page>.Entry] = [.init(item: .screen, name: "Screen", symbol: "macwindow"), .init(item: .text, name: "Text", symbol: "text.alignleft"), .init(item: .files, name: "Files", symbol: "doc.fill"), .init(item: .mac, name: "Displays", symbol: "display"), .init(item: .network, name: "Network", symbol: "network")]

    var body: some View {
        HStack(spacing: 12) {
            SideMenu(entries: Self.pages, selection: $page).staggerIn(0)
            switch page {
            case .screen, .text, .files: tiles(page).id(page).transition(.blurReplace)
            case .mac: PageCard { DisplaysPage() }.transition(.blurReplace)
            case .network: PageCard { NetworkPage() }.transition(.blurReplace)
            }
        }
    }

    private func tiles(_ page: Tool.Page) -> some View {
        let all = Tool.on(page)
        return VStack(spacing: 7) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 7) {
                    ForEach(all.dropFirst(row * 5).prefix(5)) { tool in
                        Button { tool.start(from: model); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { turn += 1 } } label: {
                            ControlFace(symbol: tool.symbol, name: tool.name, isOn: tool.isOn?() == true, tint: model.accent, isBright: model.accent.ink == .black)
                        }
                        .buttonStyle(TileStyle())
                        .help(tool.title + ": " + tool.about)
                    }
                }
                .staggerIn(row + 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DisplaysPage: View {
    @ObservedObject private var drives = Drives.shared
    @ObservedObject private var desk = MonitorDesk.shared
    @State private var turn = 0

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SoftList {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle("Displays", symbol: "display", color: .cyan)
                    ForEach(NSScreen.screens, id: \.number) { screen in display(screen) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            Rectangle().fill(.white.opacity(0.1)).frame(width: 1)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    CardTitle("Drives", symbol: "externaldrive.fill", color: .orange)
                    Spacer()
                    if drives.all.count > 1 { Button("Eject All") { drives.eject(drives.all) }.buttonStyle(PillButtonStyle()) }
                }
                if drives.all.isEmpty { Text("Sticks, disks and images show up here while they’re connected.").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6)).fixedSize(horizontal: false, vertical: true) }
                SoftList { VStack(spacing: 4) { ForEach(drives.all) { drive in
                    HStack(spacing: 8) {
                        Button { Front.open(drive.id) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(drive.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                                SmallText("\(formatBytes(Double(drive.free))) free")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        if drives.leaving.contains(drive.id) { ProgressView().controlSize(.small).frame(width: 26) } else { Button { drives.eject([drive]) } label: { Image(systemName: "eject.fill") }.buttonStyle(IconButtonStyle()).hint("Eject \(drive.name)") }
                    }
                } } }
            }
            .frame(width: 220, alignment: .topLeading)
            .animation(Motion.move, value: drives.all)
        }
        .onAppear { drives.setVisible(true); desk.refresh() }
        .onDisappear { drives.setVisible(false) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in turn += 1; desk.refresh() }
    }

    @ViewBuilder private func display(_ screen: NSScreen) -> some View {
        let id = screen.number, now = CGDisplayCopyDisplayMode(id), monitor = desk.monitors.first { $0.id == id }
        HStack(spacing: 8) {
            Text(screen.localizedName).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 4)
            if monitor?.values.isEmpty == false { MenuButton { MonitorDesk.inputs.map { input in .item(input.1) { desk.switchTo(input.0, id) } } } label: { Image(systemName: "rectangle.connected.to.line.below") }.buttonStyle(IconButtonStyle(size: 24)).hint("Switch its input") }
            MenuButton { Resolution.modes(id).map { mode in .item(mode.title + (mode.isSharp ? "" : " (blurry)"), isOn: mode.isCurrent) { Resolution.set(mode, on: id) } } } label: {
                HStack(spacing: 5) { Text(now.map { "\($0.width) × \($0.height)" } ?? "Resolution").monospacedDigit(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.55) }
            }
            .buttonStyle(PillButtonStyle())
            .help("Resolution")
        }
        if let monitor, !monitor.values.isEmpty {
            HStack(spacing: 6) { ForEach(MonitorDesk.Knob.allCases.filter { monitor.values[$0] != nil }) { knob in IslandSlider(value: monitor.values[knob] ?? 0, symbol: knob.symbol, height: 24) { desk.set(knob, $0, of: id) }.help(knob.title) } }
        } else if monitor != nil { SmallText("This display doesn’t take orders over its cable") }
    }
}

private struct NetworkPage: View {
    @ObservedObject private var net = NetDesk.shared

    private var dns: String { NetDesk.servers.first { $0.1 == net.servers }?.0 ?? (net.servers.first ?? "Automatic") }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SoftList {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("DNS").font(.system(size: 12, weight: .semibold))
                        Spacer(minLength: 4)
                        if net.isBusy { ProgressView().controlSize(.mini) }
                        MenuButton {
                            NetDesk.servers.map { server in .item(server.0, isOn: server.1 == net.servers) { net.setServers(server.1) } } + [.divider, .item("Other…") {
                                guard let typed = Ask.words("DNS servers", "Addresses, with a space between them.", start: net.servers.joined(separator: " ")) else { return }
                                let list = typed.split(whereSeparator: { " ,;".contains($0) }).map(String.init).filter { $0.allSatisfy { $0.isHexDigit || ".:".contains($0) } }
                                if !list.isEmpty { net.setServers(list) }
                            }]
                        } label: { HStack(spacing: 5) { Text(dns).lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.55) } }
                        .buttonStyle(PillButtonStyle())
                        .disabled(net.service.isEmpty)
                    }
                    ForEach(net.tunnels) { tunnel in
                        HStack { Text(tunnel.name).font(.system(size: 12, weight: .semibold)).lineLimit(1); Spacer(minLength: 4); Button(tunnel.isOn ? "Disconnect" : "Connect") { net.toggle(tunnel) }.buttonStyle(PillButtonStyle(tint: tunnel.isOn ? .green : .white, prominent: tunnel.isOn)) }
                    }
                    HStack(spacing: 6) {
                        if let place = net.place { Text(place).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).textSelection(.enabled) } else { Text("Your address").font(.system(size: 12, weight: .semibold)) }
                        Spacer(minLength: 4)
                        Button(net.place == nil ? "Show" : "Again") { net.findPlace() }.buttonStyle(PillButtonStyle()).help("Asks ipwho.is where your connection seems to be")
                    }
                    Button { WifiCard.show() } label: { Label("Wi-Fi Code for Guests", systemImage: "qrcode") }.buttonStyle(PillButtonStyle())
                }
            }
            .frame(width: 236, alignment: .topLeading)
            Rectangle().fill(.white.opacity(0.1)).frame(width: 1)
            VStack(alignment: .leading, spacing: 6) {
                CardTitle("Who’s Using It", symbol: "arrow.up.arrow.down", color: .blue)
                if net.flows.isEmpty { Text("Quiet right now").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6)) }
                SoftList { VStack(spacing: 2) { ForEach(net.flows) { FlowRow(flow: $0) } } }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear { net.refresh(); net.setWatching(true) }
        .onDisappear { net.setWatching(false) }
    }

    private struct FlowRow: View {
        let flow: NetDesk.Flow
        @State private var hovering = false
        private var app: NSRunningApplication? { NSRunningApplication(processIdentifier: flow.pid).flatMap { $0.activationPolicy == .regular && $0.bundleIdentifier != "com.apple.finder" ? $0 : nil } }
        var body: some View {
            HStack(spacing: 7) {
                if let icon = NSRunningApplication(processIdentifier: flow.pid)?.icon { Image(nsImage: icon).resizable().frame(width: 17, height: 17) } else { Image(systemName: "gearshape.fill").font(.system(size: 10)).frame(width: 17).foregroundStyle(.white.opacity(0.5)) }
                Text(flow.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                if hovering, let app { Button { app.terminate() } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle(size: 20)).hint("Quit \(flow.name)") } else {
                    Text("↓ \(formatBytes(flow.down, perSecond: true))").foregroundStyle(.cyan)
                    Text("↑ \(formatBytes(flow.up, perSecond: true))").foregroundStyle(.orange)
                }
            }
            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
            .frame(height: 22)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
        }
    }
}

// MARK: - Workspaces

struct WorkspacesView: View {
    let model: IslandModel
    @ObservedObject private var box = Toolbox.shared

    private func save() {
        guard box.mayReachApps(), let name = Ask.words("Save these windows", "What’s this workspace for?", start: box.s.workspaces.isEmpty ? "Work" : "") else { return }
        WorkspaceKeeper.capture(name) { new in box.s.workspaces.append(new); box.say("macwindow.on.rectangle", "\(new.name) saved") }
    }

    var body: some View {
        if box.s.workspaces.isEmpty {
            EmptyHint(symbol: "macwindow.on.rectangle", text: "Arrange your windows, then save them here.\nOne click brings back the apps, their places and the sound.", button: "Save These Windows", action: save)
        } else {
            SideScroller(spacing: 10) {
                ForEach(Array(box.s.workspaces.enumerated()), id: \.element.id) { i, space in card(space).staggerIn(i) }
                Button(action: save) { VStack(spacing: 8) { Image(systemName: "plus").font(.system(size: 20, weight: .semibold)); Text("Save Windows").font(.system(size: 11, weight: .semibold)) }.foregroundStyle(.white.opacity(0.7)).frame(width: 110).frame(maxHeight: .infinity).background(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.18), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))).contentShape(Rectangle()) }
                    .buttonStyle(TileStyle()).help("Keeps which windows are open now and where they are")
            }
            .animation(Motion.move, value: box.s.workspaces)
        }
    }

    private func card(_ space: Workspace) -> some View {
        Button { if box.mayReachApps() { model.close(); WorkspaceKeeper.open(space) } } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) { Image(systemName: space.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(model.accent); Text(space.name).font(.system(size: 14, weight: .semibold)).lineLimit(1) }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(space.all.prefix(space.all.count > 5 ? 4 : 5), id: \.self) { AppIcon(bundleID: $0).frame(width: 24, height: 24) }
                    if space.all.count > 5 { SmallText("+\(space.all.count - 4)") }
                }
                SmallText(space.places.isEmpty ? (space.all.count == 1 ? "1 app" : "\(space.all.count) apps") : space.places.count == 1 ? "1 window" : "\(space.places.count) windows")
            }
            .padding(13).frame(width: 196, alignment: .leading).frame(maxHeight: .infinity).islandCard().contentShape(Rectangle())
        }
        .buttonStyle(TileStyle())
        .help("Open \(space.name)")
        .contextMenu {
            Button("Update to These Windows") { if box.mayReachApps() { WorkspaceKeeper.capture(space.name, over: space) { new in change(space) { $0 = new } } } }
            Button("Rename…") { if let name = Ask.words("Rename", "", start: space.name) { change(space) { $0.name = name } } }
            Menu("Picture") { ForEach(Workspace.symbols, id: \.self) { symbol in Button { change(space) { $0.symbol = symbol } } label: { Image(systemName: symbol) } } }
            Toggle("Hide Other Apps", isOn: Binding(get: { space.hidesOthers }, set: { on in change(space) { $0.hidesOthers = on } }))
            Button(space.shortcut.isEmpty ? "Run a Shortcut as Well…" : "Shortcut: \(space.shortcut)…") { if let name = Ask.words("Run a shortcut as well", "Its name in Shortcuts, for a Focus or anything else. Leave it empty for none.", start: space.shortcut) { change(space) { $0.shortcut = name } } }
            Divider()
            Button("Delete", role: .destructive) { box.s.workspaces.removeAll { $0.id == space.id } }
        }
    }
    private func change(_ space: Workspace, _ how: (inout Workspace) -> Void) { if let i = box.s.workspaces.firstIndex(where: { $0.id == space.id }) { how(&box.s.workspaces[i]) } }
}

// MARK: - Passwords and codes

struct PasswordsView: View {
    let model: IslandModel
    @ObservedObject private var desk = Passwords.shared
    @ObservedObject private var box = Toolbox.shared
    private enum Page: String { case codes, new, vault }
    @AppStorage("passwordsPage") private var page = Page.codes

    var body: some View {
        HStack(spacing: 12) {
            SideMenu(entries: [.init(item: Page.codes, name: "Codes", symbol: "lock.rotation"), .init(item: .new, name: "New One", symbol: "key.fill"), .init(item: .vault, name: "Vault", symbol: "lock.square.stack.fill", dot: desk.isVaultOpen ? .orange : nil)], selection: $page).staggerIn(0)
            PageCard {
                switch page {
                case .codes: codes.transition(.blurReplace)
                case .new: maker.transition(.blurReplace)
                case .vault: vault.transition(.blurReplace)
                }
            }
        }
    }

    @ViewBuilder private var codes: some View {
        if !desk.isOpen { EmptyHint(symbol: "touchid", text: "The six digits websites ask for after your password", button: "Unlock") { desk.unlock() } }
        else if desk.codes.isEmpty {
            VStack(spacing: 10) {
                Text("When a website offers an authenticator app, it shows a QR code. Scan it from the screen.").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
                HStack { Button("Scan QR Code") { desk.scan() }.buttonStyle(PillButtonStyle(prominent: true)); Button("Type Key…") { desk.typeIn() }.buttonStyle(PillButtonStyle()) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .top, spacing: 8) {
                SoftList {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 6) {
                        ForEach(desk.codes) { code in CodeCell(code: code, tint: model.accent, copy: { desk.copy(code) }).contextMenu { Button("Copy") { desk.copy(code) }; Button("Remove…", role: .destructive) { desk.remove(code) } } }
                    }
                }
                VStack(spacing: 6) {
                    Button { desk.scan() } label: { Image(systemName: "qrcode.viewfinder") }.buttonStyle(IconButtonStyle(size: 28)).hint("Scan a QR code from the screen")
                    Button { desk.typeIn() } label: { Image(systemName: "plus") }.buttonStyle(IconButtonStyle(size: 28)).hint("Type in a key")
                    Button { desk.lock() } label: { Image(systemName: "lock.fill") }.buttonStyle(IconButtonStyle(size: 28)).hint("Lock")
                }
            }
        }
    }

    private struct CodeCell: View {
        let code: OneTimeCode, tint: Color, copy: () -> Void
        var body: some View {
            TimelineView(.periodic(from: .now, by: 1)) { time in
                let left = code.secondsLeft(at: time.date), digits = code.code(at: time.date, sign: Passwords.sign) ?? "–"
                Button(action: copy) {
                    HStack(spacing: 9) {
                        RingGauge(value: left / Double(code.period), color: left < 6 ? .orange : tint, lineWidth: 3).frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(OneTimeCode.spaced(digits)).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).animation(Motion.quick, value: digits)
                            SmallText(code.issuer.isEmpty || code.account.isEmpty ? code.title : "\(code.issuer) (\(code.account))")
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.07))).contentShape(Rectangle())
                }
                .buttonStyle(TileStyle())
                .help("Copy")
            }
        }
    }

    private var maker: some View {
        let recipe = box.s.recipe
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(desk.made).font(.system(size: 17, weight: .semibold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).frame(height: 38).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.08)))
                Button { withAnimation(Motion.quick) { desk.fresh() } } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(IconButtonStyle(size: 30)).hint("Another one")
                Button("Copy") { Passwords.copy(desk.made); box.say("checkmark", "Copied for 30 seconds") }.buttonStyle(PillButtonStyle(prominent: true))
            }
            HStack(spacing: 8) {
                IslandSlider(value: recipe.words ? Double(recipe.wordCount - 3) / 7 : Double(recipe.length - 8) / 56, symbol: "textformat.size", height: 24) { value in
                    if recipe.words { box.s.recipe.wordCount = 3 + Int((value * 7).rounded()) } else { box.s.recipe.length = 8 + Int((value * 56).rounded()) }
                }
                .help(recipe.words ? "How many words" : "How long")
                Text(recipe.words ? "\(recipe.wordCount) words" : "\(recipe.length) letters").font(.system(size: 11, weight: .semibold)).monospacedDigit().frame(width: 62, alignment: .trailing)
            }
            HStack(spacing: 6) {
                chip("Words", recipe.words) { box.s.recipe.words.toggle() }
                chip("Digits", recipe.digits) { box.s.recipe.digits.toggle() }
                if !recipe.words { chip("Signs", recipe.signs) { box.s.recipe.signs.toggle() } }
                Spacer()
                SmallText("No clipboard history keeps it")
            }
        }
        .onChange(of: recipe) { _, _ in desk.fresh() }
    }
    private func chip(_ name: String, _ on: Bool, _ go: @escaping () -> Void) -> some View { Button(name, action: go).buttonStyle(PillButtonStyle(prominent: on)).accessibilityAddTraits(on ? .isSelected : []) }

    private var vault: some View {
        HStack(spacing: 18) {
            Image(systemName: desk.isVaultOpen ? "lock.open.fill" : "lock.fill").font(.system(size: 34, weight: .medium)).foregroundStyle(desk.isVaultOpen ? .orange : model.accent).contentTransition(.symbolEffect(.replace)).frame(width: 66)
            VStack(alignment: .leading, spacing: 7) {
                Text(desk.isVaultOpen ? "The vault is open" : desk.hasVault ? "The vault is locked" : "A locked place for private files").font(.system(size: 14, weight: .semibold))
                Text(desk.hasVault ? "It locks when your Mac does\(box.s.vaultMinutes > 0 ? ", or after \(box.s.vaultMinutes) minutes" : "")." : "An encrypted image in Documents. Touch ID opens it; its password works on any Mac. Without both, nobody gets in, not even you.").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if desk.isVaultBusy { ProgressView().controlSize(.small) }
                    Button(desk.isVaultOpen ? "Show" : desk.hasVault ? "Open" : "Set Up…") { desk.showVault() }.buttonStyle(PillButtonStyle(prominent: true))
                    if desk.isVaultOpen { Button("Lock") { desk.toggleVault() }.buttonStyle(PillButtonStyle()) }
                    if desk.hasVault, !model.shelf.items.isEmpty { Button("Put the Shelf In") { desk.store(model.shelf.items) }.buttonStyle(PillButtonStyle()).help("Moves the files on your shelf into the vault") }
                }
                .disabled(desk.isVaultBusy)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .animation(Motion.move, value: desk.isVaultOpen)
    }
}

// MARK: - News and markets

struct NewsView: View {
    let model: IslandModel
    @ObservedObject private var desk = NewsDesk.shared
    @ObservedObject private var box = Toolbox.shared
    private enum Page: String { case news, prices }
    @AppStorage("newsPage") private var page = Page.news

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 4) {
                SideMenu(entries: [.init(item: Page.news, name: "News", symbol: "newspaper.fill"), .init(item: .prices, name: "Markets", symbol: "chart.line.uptrend.xyaxis")], selection: $page)
                HStack(spacing: 6) {
                    Button { page == .news ? desk.addFeed() : desk.addQuote() } label: { Image(systemName: "plus") }.buttonStyle(IconButtonStyle()).hint(page == .news ? "Add a feed" : "Add a price")
                    Button { desk.refresh(now: true) } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(IconButtonStyle()).hint("Look again")
                    Spacer(minLength: 0)
                }
            }
            .frame(width: 116)
            .staggerIn(0)
            PageCard { if page == .news { news.transition(.blurReplace) } else { prices.transition(.blurReplace) } }
        }
    }

    @ViewBuilder private var news: some View {
        if desk.items.isEmpty {
            if desk.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { EmptyHint(symbol: "newspaper.fill", text: desk.problem ?? "Add the feeds of the sites you read", button: box.s.feeds.isEmpty ? "Add a Feed…" : "Try Again") { box.s.feeds.isEmpty ? desk.addFeed() : desk.refresh(now: true) } }
        } else {
            SoftList {
                LazyVStack(spacing: 1) {
                    ForEach(desk.items.prefix(80)) { item in
                        Button { if let url = URL(string: item.link), ["http", "https"].contains(url.scheme ?? "") { model.close(); Front.open(url) } } label: {
                            HStack(spacing: 10) {
                                Text(item.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                SmallText(item.source).frame(width: 92, alignment: .trailing)
                                SmallText(item.date.map { $0.formatted(.relative(presentation: .numeric, unitsStyle: .narrow)) } ?? "").frame(width: 58, alignment: .trailing)
                            }
                        }
                        .buttonStyle(RowButtonStyle())
                        .help(item.title)
                        .contextMenu { Button("Copy Link") { ToolWindow.copy(item.link) } }
                    }
                }
            }
        }
    }

    @ViewBuilder private var prices: some View {
        if desk.quotes.isEmpty { EmptyHint(symbol: "chart.line.uptrend.xyaxis", text: box.s.quotes.isEmpty ? "Shares, currencies and coins you want to keep an eye on" : "No prices yet", button: "Add…") { desk.addQuote() } }
        else {
            SoftList {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) { ForEach(desk.quotes) { QuoteCell(quote: $0) { quote in box.s.quotes.removeAll { $0.uppercased() == quote.symbol.uppercased() }; desk.refresh() } } }
            }
        }
    }

    private struct QuoteCell: View {
        let quote: Quote, remove: (Quote) -> Void
        /// The line of the day is drawn from left to right, once.
        @State private var isDrawn = false
        var body: some View {
            let color: Color = quote.change >= 0 ? .green : .red, low = quote.points.min() ?? 0, reach = max((quote.points.max() ?? 1) - low, .ulpOfOne)
            Button { if let url = URL(string: "https://finance.yahoo.com/quote/\(CloudPlace.escape(quote.symbol))") { Front.open(url) } } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(quote.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                        Text(quote.price.formatted(.number.precision(.fractionLength(quote.price < 10 ? 4 : 2)))).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.8)
                        Text(quote.change.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always()))).font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(color)
                    }
                    Spacer(minLength: 0)
                    Sparkline(values: quote.points.map { ($0 - low) / reach * 0.9 + 0.05 }, color: color).frame(width: 52, height: 30)
                        .mask(alignment: .leading) { Rectangle().scaleEffect(x: isDrawn ? 1 : 0, anchor: .leading) }
                        .onAppear { withAnimation(.easeInOut(duration: 0.7)) { isDrawn = true } }
                }
                .padding(.horizontal, 9).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.07))).contentShape(Rectangle())
            }
            .buttonStyle(TileStyle())
            .help("\(quote.name) (\(quote.symbol)) in \(quote.currency)")
            .contextMenu { Button("Remove", role: .destructive) { remove(quote) } }
        }
    }
}

// MARK: - Smart home

struct HomeDeskView: View {
    let model: IslandModel
    @ObservedObject private var desk = HomeDesk.shared
    @ObservedObject private var box = Toolbox.shared
    @Environment(\.stageWidth) private var stageWidth

    var body: some View {
        if !desk.isSetUp {
            VStack(spacing: 11) {
                Text("Lights, plugs and scenes from Philips Hue or Home Assistant").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                HStack(spacing: 8) {
                    Button(desk.isPairing ? "Press the button on the bridge…" : "Connect Hue") { desk.pairHue() }.buttonStyle(PillButtonStyle(prominent: true)).disabled(desk.isPairing)
                    Button("Home Assistant…") { model.openSettings(at: .online) }.buttonStyle(PillButtonStyle())
                }
                SmallText("Apple’s Home can’t be reached by apps from outside the App Store. Its scenes work as shortcuts.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if desk.devices.isEmpty {
            if desk.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { EmptyHint(symbol: "house.fill", text: desk.problem ?? "Nothing to switch was found", button: "Try Again") { desk.refresh() } }
        } else {
            SoftList {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: max(4, Int(stageWidth / 176))), spacing: 8) {
                    ForEach(desk.shown) { device in
                        DeviceTile(device: device, isStar: box.s.homeFavourites.contains(device.id), toggle: { desk.toggle(device) }, set: { desk.set(device, $0) })
                            .contextMenu { Button(box.s.homeFavourites.contains(device.id) ? "Not First Any More" : "Show First") { withAnimation(Motion.move) { if let i = box.s.homeFavourites.firstIndex(of: device.id) { box.s.homeFavourites.remove(at: i) } else { box.s.homeFavourites.append(device.id) } } } }
                    }
                }
            }
            .staggerIn(0)
        }
    }

    private struct DeviceTile: View {
        let device: HomeDesk.Device, isStar: Bool, toggle: () -> Void, set: (Double) -> Void
        var body: some View {
            VStack(spacing: 4) {
                Button(action: toggle) {
                    HStack(spacing: 9) {
                        Image(systemName: device.symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(device.isOn ? .black : .white.opacity(0.85)).frame(width: 30, height: 30).background(Circle().fill(device.isOn ? (device.kind == "light" ? .yellow : .white) : .white.opacity(0.12)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(device.name).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).allowsTightening(true)
                            SmallText(device.level.map { device.isOn ? "\(Int(($0 * 100).rounded()))%" : "Off" } ?? device.note)
                        }
                        Spacer(minLength: 0)
                        if isStar { Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(.white.opacity(0.5)) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TileStyle())
                if let level = device.level { IslandSlider(value: level, symbol: "sun.max.fill", height: 14, onChange: set).help("Brightness") }
            }
            .padding(.horizontal, 8).padding(.vertical, 7).frame(maxWidth: .infinity).frame(height: 62)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white.opacity(device.isOn ? 0.15 : 0.07)))
            .animation(Motion.quick, value: device.isOn)
        }
    }
}

// MARK: - Habits and hours

struct HabitsView: View {
    let model: IslandModel
    @ObservedObject private var box = Toolbox.shared
    @ObservedObject private var log = DayDesk.shared.log
    private enum Page: String { case habits, hours }
    @AppStorage("habitsPage") private var page = Page.habits
    private var desk: DayDesk { .shared }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 4) {
                SideMenu(entries: [.init(item: Page.habits, name: "Habits", symbol: "checkmark.circle.fill"), .init(item: .hours, name: "Hours", symbol: "briefcase.fill", dot: log.v.running == nil ? nil : .green)], selection: $page)
                HStack(spacing: 6) {
                    Button { page == .habits ? desk.addHabit() : desk.addProject() } label: { Image(systemName: "plus") }.buttonStyle(IconButtonStyle()).hint(page == .habits ? "New habit" : "New project")
                    if page == .hours { MenuButton { [.item("Save This Month as CSV…") { desk.export(lastMonth: false) }, .item("Save Last Month as CSV…") { desk.export(lastMonth: true) }] } label: { Image(systemName: "square.and.arrow.up") }.buttonStyle(IconButtonStyle()).hint("Save as a list for Numbers or Excel") }
                    Spacer(minLength: 0)
                }
            }
            .frame(width: 116)
            .staggerIn(0)
            PageCard { if page == .habits { habits.transition(.blurReplace) } else { hours.transition(.blurReplace) } }
        }
    }

    @ViewBuilder private var habits: some View {
        if box.s.habits.isEmpty { EmptyHint(symbol: "checkmark.circle.fill", text: "What would you like to do every day?", button: "New Habit…") { desk.addHabit() } }
        else {
            SideScroller(spacing: 10) { ForEach(box.s.habits) { habit in tile(habit) } }.frame(maxHeight: .infinity)
        }
    }
    private func tile(_ habit: Habit) -> some View {
        let now = Date(), count = habit.count(now), done = habit.isDone(now), days = habit.streak(now)
        return Button { desk.count(habit, 1) } label: {
            VStack(spacing: 5) {
                ZStack {
                    RingGauge(value: Double(count) / Double(max(habit.goal, 1)), color: done ? .green : model.accent, lineWidth: 6)
                    Image(systemName: done ? "checkmark" : habit.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(done ? .green : .white).contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce.up, value: done)
                }
                .frame(width: 58, height: 58)
                Text(habit.name).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                SmallText(done && days > 1 ? "\(days) days in a row" : "\(count) of \(habit.goal)").contentTransition(.numericText())
            }
            .frame(width: 104).frame(maxHeight: .infinity).contentShape(Rectangle()).animation(Motion.move, value: count)
        }
        .buttonStyle(TileStyle())
        .help("Click to count one. Right-click for more")
        .contextMenu {
            Button("One Less") { desk.count(habit, -1) }.disabled(count == 0)
            Button("Delete", role: .destructive) { withAnimation(Motion.move) { box.s.habits.removeAll { $0.id == habit.id } } }
        }
    }

    @ViewBuilder private var hours: some View {
        if box.s.projects.isEmpty { EmptyHint(symbol: "briefcase.fill", text: "Time and expenses for each project,\nready as a list at the end of the month", button: "New Project…") { desk.addProject() } }
        else {
            TimelineView(.periodic(from: .now, by: log.v.running == nil ? 60 : 1)) { _ in
                SoftList { VStack(spacing: 5) { ForEach(box.s.projects, id: \.self) { row($0) } } }
            }
        }
    }
    private func row(_ project: String) -> some View {
        let runs = log.v.running?.project == project, calendar = Calendar.current, today = calendar.startOfDay(for: Date()), month = calendar.dateInterval(of: .month, for: Date())?.start ?? today
        let now = desk.total(project, since: today), all = desk.total(project, since: month)
        return HStack(spacing: 10) {
            Button { withAnimation(Motion.quick) { desk.toggle(project) } } label: { Image(systemName: runs ? "pause.fill" : "play.fill").contentTransition(.symbolEffect(.replace)) }.buttonStyle(IconButtonStyle(size: 28)).hint(runs ? "Stop the clock" : "Start the clock")
            Text(project).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 4)
            if runs { Circle().fill(.green).frame(width: 6, height: 6) }
            VStack(alignment: .trailing, spacing: 0) { Text(HoursLog.clock(now)).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit(); SmallText("Today") }.frame(width: 50, alignment: .trailing)
            VStack(alignment: .trailing, spacing: 0) { Text(HoursLog.clock(all)).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit(); SmallText("Month") }.frame(width: 54, alignment: .trailing)
            MenuButton { [.item("Add an Expense…") { desk.addExpense(project) }, .item(box.s.rates[project].map { "Price of an Hour: \($0.formatted())…" } ?? "Price of an Hour…") { desk.setRate(project) }, .divider, .item("Take Off the List") { if runs { desk.stop() }; box.s.projects.removeAll { $0 == project } }] } label: { Image(systemName: "ellipsis") }.buttonStyle(IconButtonStyle()).hint("More")
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(runs ? 0.13 : 0.06)))
    }
}

// MARK: - Mail

struct MailView: View {
    let model: IslandModel
    @ObservedObject private var desk = MailDesk.shared

    var body: some View {
        Group {
            if let problem = desk.problem { EmptyHint(symbol: "envelope.badge.shield.half.filled", text: problem, button: "Open Settings") { SystemSettingsLink.open("Privacy_Automation") } }
            else if !desk.isRunning { EmptyHint(symbol: "envelope.fill", text: "What’s unread in Apple Mail, to sort out from here", button: "Open Mail") { desk.openMail() } }
            else if desk.letters.isEmpty {
                if desk.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) } else { EmptyHint(symbol: "tray.fill", text: "All read") }
            } else {
                SoftList { LazyVStack(spacing: 1) { ForEach(desk.letters) { letter in LetterRow(letter: letter, desk: desk).transition(.move(edge: .trailing).combined(with: .opacity)) } } .animation(Motion.move, value: desk.letters) }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .islandCard()
        .staggerIn(0)
    }

    private struct LetterRow: View {
        let letter: MailDesk.Letter
        let desk: MailDesk
        @State private var hovering = false

        private var later: [MenuLine] {
            let calendar = Calendar.current, now = Date(), tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
            return [.item("In an Hour") { desk.remind(letter, now.addingTimeInterval(3600)) }, .item("In Three Hours") { desk.remind(letter, now.addingTimeInterval(10_800)) }, .item("Tomorrow at 9") { desk.remind(letter, calendar.date(byAdding: .hour, value: 9, to: tomorrow)!) }, .item("In a Week") { desk.remind(letter, calendar.date(byAdding: .day, value: 7, to: now)!) }]
        }

        var body: some View {
            Button { desk.act(.open, letter) } label: {
                HStack(spacing: 10) {
                    Circle().fill(.blue).frame(width: 7, height: 7)
                    Text(letter.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).frame(width: 150, alignment: .leading)
                    Text(letter.subject).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    Spacer(minLength: 0)
                    SmallText(letter.date.formatted(.relative(presentation: .numeric, unitsStyle: .narrow))).opacity(hovering ? 0 : 1)
                }
                .frame(height: 20)
            }
            .buttonStyle(RowButtonStyle())
            .overlay(alignment: .trailing) {
                HStack(spacing: 4) {
                    Button { desk.act(.read, letter) } label: { Image(systemName: "envelope.open.fill") }.hint("Mark as read")
                    Button { desk.act(.archive, letter) } label: { Image(systemName: "archivebox.fill") }.hint("Archive")
                    MenuButton { later } label: { Image(systemName: "clock.fill") }.hint("Remind me")
                    Button { desk.act(.trash, letter) } label: { Image(systemName: "trash.fill") }.hint("Delete")
                }
                .buttonStyle(IconButtonStyle(size: 24)).padding(.leading, 18).padding(.trailing, 4).background(Color(white: 0.14).clipShape(Capsule())).opacity(hovering ? 1 : 0).allowsHitTesting(hovering)
            }
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .help(letter.subject)
        }
    }
}
