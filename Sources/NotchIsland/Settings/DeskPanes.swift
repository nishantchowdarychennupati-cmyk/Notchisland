import SwiftUI
import UniformTypeIdentifiers

private func choose(_ types: [UTType], folder: Bool = false) -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = folder
    panel.canChooseFiles = !folder
    if !folder { panel.allowedContentTypes = types }
    return panel.isAnswered() ? panel.url?.path : nil
}

/// Minutes since midnight as a time to pick.
struct MinuteField: View {
    let title: String
    @Binding var minutes: Int
    var body: some View {
        DatePicker(title, selection: Binding(get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(minutes) * 60) },
                                             set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0) }), displayedComponents: .hourAndMinute)
    }
}

/// A look as it will be on the display, drawn small.
struct LookPicture: View {
    let model: IslandModel
    let store: DeskStore
    let look: DeskLook
    var night = false
    var live = false

    var body: some View {
        Group {
            if live { LookDrawing(model: model, store: store, look: look, night: night, live: true) } else { StillLook(model: model, store: store, look: look) }
        }
        .aspectRatio(1.6, contentMode: .fit).clipped().allowsHitTesting(false)
    }
}

/// One of many. It waits for its turn, so that a page full of them opens at once. And while you pull a slider only the big
/// picture goes along: this one follows when you've let go.
private struct StillLook: View {
    let model: IslandModel
    @ObservedObject var store: DeskStore
    let look: DeskLook
    /// The settings it was drawn with.
    @State private var drawn: DeskStore?

    var body: some View {
        ZStack {
            store.paletteColors.back
            if let drawn { LookDrawing(model: model, store: drawn, look: look).transition(.opacity) }
        }
        .task(id: store.s.drawing) {
            let now = store.s.drawing
            if let drawn {
                guard drawn.s != now else { return }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            guard !Task.isCancelled else { return }
            await Turns.shared.next()
            guard !Task.isCancelled else { return }
            withAnimation(drawn == nil ? .easeOut(duration: 0.25) : nil) { drawn = DeskStore(asOf: now) }
        }
    }
}

/// Drawn as large as on a display, then made small.
private struct LookDrawing: View {
    let model: IslandModel
    @ObservedObject var store: DeskStore
    let look: DeskLook
    var night = false
    var live = false

    var body: some View {
        let full = CGSize(width: 1280, height: 800)
        GeometryReader { geo in
            TimelineView(.periodic(from: .now, by: live ? 1 : 60)) { time in
                let c = DeskContext(model: model, store: store, style: .current(store, night: night), size: full, isStill: !live)
                ZStack { DeskBackdropView(c: c); DeskLookView(c: c, look: look, now: time.date) }
                    .frame(width: full.width, height: full.height).environment(\.colorScheme, .dark).scaleEffect(geo.size.width / full.width, anchor: .topLeading)
            }
        }
    }
}

// MARK: - Desk Display

struct DeskPane: View {
    let model: IslandModel
    @ObservedObject var store = DeskStore.shared
    @ObservedObject private var lid = LidSensor.shared
    @State private var face = DeskFace.clock
    @State private var night = false
    @State private var packNote = ""

    var body: some View {
        Form {
            Section {
                HStack(spacing: 18) {
                    LookPicture(model: model, store: store, look: look(of: face), night: night, live: true).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.14), lineWidth: 0.75)).frame(height: 215)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(face.title).font(.system(size: 17, weight: .bold))
                        Text("A full-screen display for when you step away: clocks, music, widgets, and the jobs your Mac is working on.").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Button("Show Now") { model.openDesk?() }.buttonStyle(.borderedProminent)
                        Toggle("See it at night", isOn: $night).controlSize(.small)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                SideScroller(spacing: 12, isLong: true) {
                    ForEach(store.s.faces) { item in
                        VStack(spacing: 6) {
                            LookPicture(model: model, store: store, look: item.look).frame(width: 138).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)).opacity(item.on ? 1 : 0.35)
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(face == item.face ? Color.accentColor : .primary.opacity(0.12), lineWidth: face == item.face ? 2.5 : 0.75))
                                .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { face = item.face } }
                                .draggable(item.face.rawValue)
                                .dropDestination(for: String.self) { dropped, _ in move(dropped.first, to: item.face) }
                            HStack(spacing: 5) { Text(item.face.title).font(.system(size: 11.5, weight: .medium)).lineLimit(1); Toggle(item.face.title, isOn: bind(item.face, \.on)).labelsHidden().controlSize(.mini).disabled(item.on && store.s.faces.filter(\.on).count == 1) }
                        }
                        .contextMenu { Button("Move Earlier") { shift(item.face, -1) }; Button("Move Later") { shift(item.face, 1) } }
                    }
                }
            } header: { Text("Faces") } footer: { Note("Drag to change the order. On the display, swipe sideways for the next face and up or down for another look.") }

            if face.looks.count > 1 {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 12)], spacing: 12) {
                        ForEach(face.looks) { look in
                            let on = self.look(of: face) == look, starred = setting(face).stars.contains(look)
                            VStack(spacing: 5) {
                                LookPicture(model: model, store: store, look: look).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(on ? Color.accentColor : .primary.opacity(0.12), lineWidth: on ? 2.5 : 0.75))
                                    .overlay(alignment: .topTrailing) { Button { star(look) } label: { Image(systemName: starred ? "star.fill" : "star").font(.system(size: 11, weight: .bold)).foregroundStyle(starred ? .yellow : .white).padding(5).background(Circle().fill(.black.opacity(0.45))) }.buttonStyle(.plain).padding(5).opacity(on ? 0 : 1).hint("Give this look a page of its own") }
                                    .onTapGesture { change(face) { $0.look = look } }
                                Text(look.title).font(.system(size: 11.5, weight: on ? .semibold : .regular))
                            }
                        }
                    }
                } header: { Text("\(face.title) Look") }
            }
            options

            Section("Colour and Type") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 9)], spacing: 9) {
                    ForEach(DeskPalette.all) { p in
                        Button { store.s.palette = p.id } label: {
                            VStack(spacing: 3) { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.back).frame(height: 40).overlay { HStack(spacing: 5) { Text("9:41").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(p.text); Circle().fill(p.accent).frame(width: 8, height: 8) } }.overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(store.s.palette == p.id ? Color.accentColor : .primary.opacity(0.14), lineWidth: store.s.palette == p.id ? 2.5 : 0.75)); Text(p.title).font(.system(size: 10.5)).lineLimit(1) }
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack { ColorPicker("Accent", selection: Binding(get: { Color(hex: store.s.accentHex) ?? store.paletteColors.accent }, set: { store.s.accentHex = $0.hexString }), supportsOpacity: false); if !store.s.accentHex.isEmpty { Button("The Palette’s") { store.s.accentHex = "" } } }
                Picker("Typeface", selection: $store.s.font) { ForEach(DeskFont.allCases) { Text($0.title).tag($0) } }
                SliderRow(title: "Size", value: $store.s.scale, range: 0.8...1.2) { "\(Int(($0 * 100).rounded()))%" }
                Picker("Hours", selection: $store.s.hours) { Text("As in System Settings").tag(0); Text("12-hour").tag(12); Text("24-hour").tag(24) }
                Toggle("Seconds", isOn: $store.s.seconds)
                Toggle("Flip Clock ticks", isOn: $store.s.flipTick)
                Picker("Desk friend", selection: $store.s.buddyCorner) { Text("Hidden").tag(0); Text("Bottom Left").tag(1); Text("Bottom Right").tag(2); Text("Top Left").tag(3); Text("Top Right").tag(4) }
            }

            Section {
                Picker("Backdrop", selection: Binding(get: { store.s.backdrop }, set: { pick($0) })) { ForEach(DeskBackdrop.allCases) { Text($0 == .photo || $0 == .video ? $0.title + "…" : $0.title).tag($0) } }
                if store.s.backdrop == .photo || store.s.backdrop == .video {
                    LabeledContent((store.s.backdropPath as NSString).lastPathComponent) { Button("Choose…") { pick(store.s.backdrop) } }
                    SliderRow(title: "Blur", value: $store.s.backdropBlur, range: 0...1) { "\(Int($0 * 100))%" }
                    SliderRow(title: "Dim", value: $store.s.backdropDim, range: 0...0.9) { "\(Int($0 * 100))%" }
                }
            } footer: { Note("Moving backdrops hold still at night, in Low Power Mode, below 20% battery and with Reduce Motion.") }

            Section {
                Toggle("When I step away", isOn: $store.s.idleStart)
                if store.s.idleStart { Stepper("After \(store.s.idleMinutes) \(store.s.idleMinutes == 1 ? "minute" : "minutes")", value: $store.s.idleMinutes, in: 1...30); Toggle("Also on battery", isOn: $store.s.onBattery) }
                if let angle = lid.angle {
                    Toggle("When I tilt the lid back", isOn: $store.s.lidStart)
                    HStack(spacing: 16) { LidGauge(angle: angle, limit: store.s.lidAngle).frame(width: 110, height: 66); if store.s.lidStart { SliderRow(title: "Past", value: $store.s.lidAngle, range: 100...170) { "\(Int($0))°" } } else { Text("The lid is at \(Int(angle))°").foregroundStyle(.secondary) } }
                }
                Toggle("With ⌃⌥⌘D", isOn: $store.s.hotKey)
                Picker("Show on", selection: $store.s.display) { Text("The display with the pointer").tag(0); ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { Text($1.localizedName).tag($0 + 1) } }
                if store.s.display > 0 { Toggle("Keep it there while I work", isOn: $store.s.stays) }
            } header: { Text("Start") } footer: { Note("It waits while a film or a call keeps the screen on. Press any key or click to get back to work.") }

            Section("Night and Screen Care") {
                Picker("Dim red on black", selection: $store.s.night) { ForEach(NightChoice.allCases) { Text($0.title).tag($0) } }
                if store.s.night == .hours { MinuteField(title: "From", minutes: $store.s.nightFrom); MinuteField(title: "Until", minutes: $store.s.nightUntil) }
                Toggle("Shift the picture slowly against burn-in", isOn: $store.s.shiftPicture)
                Picker("Turn the display off", selection: $store.s.offAfterHours) { Text("Never").tag(0); ForEach([1, 2, 4, 8], id: \.self) { Text("After \($0) \($0 == 1 ? "hour" : "hours")").tag($0) } }
                Picker("Lock when I come back", selection: $store.s.lockAfter) { Text("Never").tag(0); ForEach([1, 5, 15], id: \.self) { Text("If it was up for \($0) min").tag($0) } }
                Picker("Lock while it’s up", selection: $store.s.lockWhile) { Text("Never").tag(0); ForEach([5, 15, 30, 60], id: \.self) { Text("After \($0) min").tag($0) } }
            }

            Section {
                HStack {
                    Button("Save a Theme…") { save() }
                    Button("Open a Theme…") { if let path = choose([.json]), let data = try? Data(contentsOf: URL(fileURLWithPath: path)) { packNote = store.apply(themePack: data) ? "Applied" : "That isn’t a NotchIsland theme" } }
                    Text(packNote).foregroundStyle(.secondary)
                }
            } header: { Text("Theme") } footer: { Note("Colours, type, faces and widget boards in one small file to share. Your notes, photos, places and this Mac’s own settings stay out of it.") }
        }
        .onAppear { lid.start() }.onDisappear { lid.stop() }
    }

    @ViewBuilder private var options: some View {
        switch face {
        case .music:
            Section { SliderRow(title: "Lyrics timing", value: $store.s.lyricsShift, range: -1...2) { abs($0) < 0.05 ? "On time" : String(format: "%+.1f s", $0) } } footer: { Note("Later for Bluetooth and AirPlay speakers, which play a little behind.") }
        case .note: Section { TextField("Note", text: $store.s.note, axis: .vertical) }
        case .photos: PhotoOptions(store: store)
        case .calendar: Section { Toggle("Hide the names of events", isOn: $store.s.hideEventNames) }
        case .boardA, .boardB, .boardC: Section { Text("Arrange the cards under Desk Display → Widgets.").foregroundStyle(.secondary) }
        case .world: Section { Text("Choose your cities under Time & Weather → Weather & Clocks.").foregroundStyle(.secondary) }
        default: EmptyView()
        }
    }

    private func setting(_ f: DeskFace) -> DeskSettings.Face { store.s.faces.first { $0.face == f } ?? .init(face: f, on: false, look: f.looks[0]) }
    private func look(of f: DeskFace) -> DeskLook { setting(f).look }
    private func change(_ f: DeskFace, _ edit: (inout DeskSettings.Face) -> Void) { if let i = store.s.faces.firstIndex(where: { $0.face == f }) { edit(&store.s.faces[i]) } }
    private func bind(_ f: DeskFace, _ key: WritableKeyPath<DeskSettings.Face, Bool>) -> Binding<Bool> { Binding(get: { setting(f)[keyPath: key] }, set: { value in change(f) { $0[keyPath: key] = value } }) }
    private func star(_ look: DeskLook) { change(look.face) { if let i = $0.stars.firstIndex(of: look) { $0.stars.remove(at: i) } else { $0.stars.append(look) } } }
    private func move(_ raw: String?, to target: DeskFace) -> Bool {
        guard let raw, let from = store.s.faces.firstIndex(where: { $0.face.rawValue == raw }), let to = store.s.faces.firstIndex(where: { $0.face == target }), from != to else { return false }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { let item = store.s.faces.remove(at: from); store.s.faces.insert(item, at: to) }
        return true
    }
    private func shift(_ f: DeskFace, _ step: Int) { guard let i = store.s.faces.firstIndex(where: { $0.face == f }), store.s.faces.indices.contains(i + step) else { return }; withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { store.s.faces.swapAt(i, i + step) } }
    private func pick(_ kind: DeskBackdrop) {
        guard kind == .photo || kind == .video else { return store.s.backdrop = kind }
        if let path = choose(kind == .photo ? [.image] : [.movie]) { store.s.backdropPath = path; store.s.backdrop = kind }
    }
    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "My Desk.json"
        panel.allowedContentTypes = [.json]
        if panel.isAnswered(), let url = panel.url, let data = store.themePack() { packNote = (try? data.write(to: url)) != nil ? "Saved" : "It couldn’t be saved there" }
    }
}

private struct PhotoOptions: View {
    @ObservedObject var store: DeskStore
    var body: some View {
        Section {
            LabeledContent(store.s.photoFolder.isEmpty ? "No folder yet" : (store.s.photoFolder as NSString).lastPathComponent) { Button("Choose a Folder…") { if let path = choose([], folder: true) { store.s.photoFolder = path } } }
            Picker("Next photo", selection: $store.s.photoSeconds) { ForEach([10, 30, 60, 300, 900], id: \.self) { Text($0 < 60 ? "Every \($0) seconds" : "Every \($0 / 60) min").tag($0) } }
        } header: { Text("Photos") } footer: { Note("Photo Depth puts the clock behind whoever or whatever stands out. That’s worked out on this Mac.") }
    }
}

private struct LidGauge: View {
    let angle: Double, limit: Double
    var body: some View {
        Canvas { c, s in
            let hinge = CGPoint(x: s.width * 0.52, y: s.height * 0.86), length = s.height * 0.72
            func end(_ a: Double) -> CGPoint { let r = (180 - a) * .pi / 180; return CGPoint(x: hinge.x - length * CGFloat(cos(r)) * -1 * (a > 90 ? 1 : 1), y: hinge.y - length * CGFloat(sin(r))) }
            c.stroke(Path { $0.move(to: hinge); $0.addLine(to: CGPoint(x: hinge.x - length, y: hinge.y)) }, with: .color(.primary), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            c.stroke(Path { $0.move(to: hinge); $0.addLine(to: end(limit)) }, with: .color(.secondary.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            c.stroke(Path { $0.move(to: hinge); $0.addLine(to: end(angle)) }, with: .color(angle >= limit ? .green : .accentColor), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
        .accessibilityLabel("Lid at \(Int(angle)) degrees")
    }
}

// MARK: - Widget Studio

struct StudioPane: View {
    let model: IslandModel
    @ObservedObject var store = DeskStore.shared
    @State private var board = 0
    @State private var chosen: UUID?
    @State private var dragging: (id: UUID, by: CGSize)?
    @State private var adding = false
    @State private var query = ""
    @State private var group: DeskWidgetGroup?
    @State private var note = ""
    @State private var addSize = WidgetSize.medium

    private var face: DeskFace { [.boardA, .boardB, .boardC][board] }
    private var widget: DeskWidget? { store.s.boards[board].widgets.first { $0.id == chosen } }

    var body: some View {
        Form {
            Section {
                Picker("Board", selection: $board) { ForEach(0..<3, id: \.self) { Text("Widgets \($0 + 1)").tag($0) } }.pickerStyle(.segmented).labelsHidden().onChange(of: board) { _, _ in chosen = nil; note = "" }
                canvas.aspectRatio(1.6, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.14), lineWidth: 0.75))
                HStack {
                    Toggle("On the display", isOn: Binding(get: { store.s.faces.first { $0.face == face }?.on ?? false }, set: { on in if let i = store.s.faces.firstIndex(where: { $0.face == face }) { store.s.faces[i].on = on } }))
                    Spacer()
                    Text(note).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    Button { withAnimation(.easeOut(duration: 0.2)) { adding.toggle() } } label: { Label(adding ? "Done" : "Add Widget", systemImage: adding ? "checkmark" : "plus") }.buttonStyle(.borderedProminent)
                }
            } footer: { Note("Drag a card to move it; drop it on another to swap them.") }

            if adding { gallery }
            if let widget { editor(widget) }

            Section("This Board") {
                Picker("Glass", selection: $store.s.boards[board].glass) { ForEach(WidgetGlass.allCases) { Text($0.title).tag($0) } }
                tint($store.s.boards[board].tint)
                Button("Reset This Board") { store.s.boards[board] = DeskBoard.fresh[board]; chosen = nil }
            }
            Section("Words and Dates on Cards") {
                TextField("Note", text: $store.s.note, axis: .vertical)
                HStack { TextField("Status", text: $store.s.noteStatus); Picker("Colour of the status", selection: $store.s.noteColor) { Text("Green").tag(0); Text("Orange").tag(1); Text("Red").tag(2) }.labelsHidden().fixedSize() }
                HStack { TextField("Countdown to", text: $store.s.countdownTitle); DatePicker("The day it counts down to", selection: $store.s.countdownDate).labelsHidden() }
                HStack { TextField("Days since", text: $store.s.sinceTitle); DatePicker("The day it counts from", selection: $store.s.sinceDate, displayedComponents: .date).labelsHidden() }
                Toggle("Hide the names of events", isOn: $store.s.hideEventNames)
            }
            PhotoOptions(store: store)
        }
    }

    private var canvas: some View {
        let full = CGSize(width: 1280, height: 800), l = BoardView.layout(full), c = DeskContext(model: model, store: store, style: .current(store, night: false), size: full)
        return GeometryReader { geo in
            let k = geo.size.width / full.width
            TimelineView(.periodic(from: .now, by: 1)) { time in
                ZStack(alignment: .topLeading) {
                    DeskBackdropView(c: c)
                    if let dragging, let w = store.s.boards[board].widgets.first(where: { $0.id == dragging.id }) {
                        let cells = w.size.cells, to = target(w, dragging.by, l.cell), fits = store.s.boards[board].fits(w.size, x: to.x, y: to.y, except: w.id)
                        RoundedRectangle(cornerRadius: l.cell * 0.3, style: .continuous).strokeBorder(fits ? .white : Color.orange, style: StrokeStyle(lineWidth: 3, dash: [10, 7]))
                            .frame(width: CGFloat(cells.w) * l.cell - l.gap, height: CGFloat(cells.h) * l.cell - l.gap).offset(x: l.origin.x + CGFloat(to.x) * l.cell + l.gap / 2, y: l.origin.y + CGFloat(to.y) * l.cell + l.gap / 2)
                    }
                    ForEach(store.s.boards[board].widgets) { w in
                        let cells = w.size.cells, moving = dragging?.id == w.id
                        WidgetBox(c: c, board: store.s.boards[board], widget: w, now: time.date, cell: l.cell).allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel(w.kind.info.title)
                            .frame(width: CGFloat(cells.w) * l.cell - l.gap, height: CGFloat(cells.h) * l.cell - l.gap)
                            .overlay { if chosen == w.id { RoundedRectangle(cornerRadius: l.cell * 0.3, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 5) } }
                            .contentShape(Rectangle())
                            .scaleEffect(moving ? 1.03 : 1).shadow(color: .black.opacity(moving ? 0.4 : 0), radius: 24, y: 12)
                            .offset(x: l.origin.x + CGFloat(w.x) * l.cell + l.gap / 2 + (moving ? dragging?.by.width ?? 0 : 0), y: l.origin.y + CGFloat(w.y) * l.cell + l.gap / 2 + (moving ? dragging?.by.height ?? 0 : 0))
                            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("studio")).onChanged { d in chosen = w.id; dragging = (w.id, CGSize(width: d.translation.width / k, height: d.translation.height / k)) }
                                .onEnded { d in let to = target(w, CGSize(width: d.translation.width / k, height: d.translation.height / k), l.cell); withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { if !store.s.boards[board].move(w.id, to: to.x, to.y) { note = "There’s no room there" }; dragging = nil } })
                            .simultaneousGesture(TapGesture().onEnded { chosen = w.id })
                            .zIndex(moving ? 1 : 0)
                    }
                }
                .frame(width: full.width, height: full.height, alignment: .topLeading)
                .animation(.spring(response: 0.38, dampingFraction: 0.82), value: store.s.boards[board].widgets)
                .environment(\.colorScheme, .dark).scaleEffect(k, anchor: .topLeading)
            }
        }
        .coordinateSpace(name: "studio")
    }

    private func target(_ w: DeskWidget, _ by: CGSize, _ cell: CGFloat) -> (x: Int, y: Int) {
        let c = w.size.cells
        return (min(max(w.x + Int((by.width / cell).rounded()), 0), DeskBoard.columns - c.w), min(max(w.y + Int((by.height / cell).rounded()), 0), DeskBoard.rows - c.h))
    }

    private var gallery: some View {
        Section {
            HStack { TextField("Search widgets", text: $query).textFieldStyle(.roundedBorder).labelsHidden(); Picker("Kind of widget", selection: $group) { Text("All").tag(DeskWidgetGroup?.none); ForEach(DeskWidgetGroup.allCases) { Text($0.rawValue).tag(Optional($0)) } }.labelsHidden().fixedSize(); Picker("", selection: $addSize) { ForEach(WidgetSize.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize() }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                ForEach(WidgetKind.allCases.filter { (group == nil || $0.group == group) && (query.isEmpty || $0.info.title.localizedCaseInsensitiveContains(query) || $0.info.text.localizedCaseInsensitiveContains(query)) }) { kind in
                    Button { add(kind) } label: {
                        HStack(spacing: 10) { SettingsIcon(symbol: kind.info.symbol, color: .indigo, size: 30); VStack(alignment: .leading, spacing: 1) { Text(kind.info.title).font(.system(size: 12.5, weight: .semibold)); Text(kind.info.text).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(2) }; Spacer(minLength: 0); Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor) }
                            .padding(9).background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.primary.opacity(0.05))).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: { Text("Add to Widgets \(board + 1)") }
    }

    private func add(_ kind: WidgetKind) {
        guard let shrunk = store.s.boards[board].add(kind, addSize) else { return note = "The board is full" }
        chosen = store.s.boards[board].widgets.last?.id
        note = shrunk.isEmpty ? "Added \(kind.info.title)" : "Made \(Set(shrunk.map(\.info.title)).sorted().joined(separator: ", ")) smaller to fit"
    }

    private func editor(_ w: DeskWidget) -> some View {
        func change(_ edit: (inout DeskWidget) -> Void) { if let i = store.s.boards[board].widgets.firstIndex(where: { $0.id == w.id }) { edit(&store.s.boards[board].widgets[i]) } }
        return Section(w.kind.info.title) {
            Picker("Size", selection: Binding(get: { w.size }, set: { if !store.s.boards[board].resize(w.id, to: $0) { note = "There’s no room for that size" } })) { ForEach(WidgetSize.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            Picker("Glass", selection: Binding(get: { w.glass }, set: { value in change { $0.glass = value } })) { Text("Same as the board").tag(WidgetGlass?.none); ForEach(WidgetGlass.allCases) { Text($0.title).tag(Optional($0)) } }
            Picker("Tint", selection: Binding(get: { w.tint }, set: { value in change { $0.tint = value } })) { Text("Same as the board").tag(String?.none); ForEach(Self.tints, id: \.0) { Text($0.1).tag(Optional($0.0)) } }
            Button("Remove", role: .destructive) { withAnimation { store.s.boards[board].widgets.removeAll { $0.id == w.id }; chosen = nil } }
        }
    }

    private static let tints = [("none", "None"), ("palette", "Palette"), ("cover", "Album Cover"), ("#0A84FF", "Blue"), ("#BF5AF2", "Purple"), ("#FF375F", "Pink"), ("#FF9F0A", "Orange"), ("#30D158", "Green"), ("#8E8E93", "Grey")]
    private func tint(_ value: Binding<String>) -> some View { Picker("Tint", selection: value) { ForEach(Self.tints, id: \.0) { Text($0.1).tag($0.0) } } }
}

// MARK: - Breaks

struct BreaksPane: View {
    let model: IslandModel
    @ObservedObject var store = DeskStore.shared
    @ObservedObject private var posture: PostureWatch
    init(model: IslandModel) { self.model = model; posture = model.posture }

    var body: some View {
        Form {
            Section {
                Toggle("Remind me to rest my eyes", isOn: $store.s.breaks)
                if store.s.breaks {
                    Stepper("Every \(store.s.eyeMinutes) minutes", value: $store.s.eyeMinutes, in: 10...60, step: 5)
                    Stepper("Look away for \(store.s.eyeSeconds) seconds", value: $store.s.eyeSeconds, in: 10...60, step: 5)
                    Toggle("Stretch breaks", isOn: $store.s.stretch)
                    if store.s.stretch { Stepper("Every \(store.s.stretchMinutes) minutes", value: $store.s.stretchMinutes, in: 30...120, step: 15); Stepper("For \(store.s.stretchLength) \(store.s.stretchLength == 1 ? "minute" : "minutes")", value: $store.s.stretchLength, in: 1...15) }
                }
                Button("Try a Break") { model.breaks.start(trial: true) }
            } footer: { Note("Ten seconds’ notice under the notch, with one or five more minutes if you need them. Time away from your Mac counts as a break.") }
            Section {
                Toggle("Wait for a good moment", isOn: $store.s.smartPause)
                Toggle("Strict: no skipping, one postponement", isOn: $store.s.strict)
                Toggle("Only during working hours", isOn: $store.s.officeHours)
                if store.s.officeHours {
                    HStack { Text("Days"); Spacer(); ForEach(0..<7, id: \.self) { i in let day = (i + Calendar.current.firstWeekday - 1) % 7 + 1, on = store.s.officeDays.contains(day); Button(Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1]) { if on { store.s.officeDays.removeAll { $0 == day } } else { store.s.officeDays.append(day) } }.buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? .white : .secondary).frame(width: 26, height: 26).background(Circle().fill(on ? Color.accentColor : .primary.opacity(0.08))) } }
                    MinuteField(title: "From", minutes: $store.s.officeFrom); MinuteField(title: "Until", minutes: $store.s.officeUntil)
                }
            } header: { Text("Manners") } footer: { Note("Breaks wait during calls, screen sharing and recording, full-screen films and games, and while you’re typing or dragging.") }
            Section("The Break") {
                TextField("Your own message", text: $store.s.breakMessage, prompt: Text("Rest your eyes"))
                Toggle("A dot to follow with your eyes", isOn: $store.s.eyeExercise)
                Toggle("Stretch along with the desk friend", isOn: $store.s.buddyInBreak)
                Toggle("Singing bowl when it’s over", isOn: $store.s.bowl)
            }
            Section {
                Toggle("Notice slouching and forgetting to blink", isOn: $store.s.posture)
                if store.s.posture { LabeledContent(store.s.uprightSize > 0 ? "Your upright is set" : "Sit the way you mean to") { Button(posture.isLearning ? "Hold still…" : "Set Upright") { posture.learn() }.disabled(posture.isLearning || !posture.isOn) } }
            } header: { Text("Posture") } footer: { Note("Off unless you turn it on. The camera is looked at twice a second on this Mac, and each picture is dropped at once: nothing is saved or sent. The green camera light stays on while it watches. It’s a reminder, not medical advice.") }
        }
    }
}

// MARK: - Jobs

struct JobsPane: View {
    let model: IslandModel
    @ObservedObject var store = DeskStore.shared
    @State private var note = ""
    @State private var bump = 0

    var body: some View {
        Form {
            Section {
                ForEach(AgentTool.allCases) { tool in
                    LabeledContent {
                        if tool.isHere || tool.isAdded { Button(tool.isAdded ? "Remove" : "Add") { note = tool.set(added: !tool.isAdded) ?? (tool.isAdded ? tool.note : ""); bump += 1; model.updateDeskHelpers() } } else { Text("Not on this Mac").foregroundStyle(.secondary) }
                    } label: { Label(tool.title, systemImage: tool.isAdded ? "checkmark.circle.fill" : "circle").foregroundStyle(tool.isAdded ? .primary : .secondary) }
                }
                if !note.isEmpty { Text(note).font(.callout).foregroundStyle(.secondary) }
            } header: { Text("Coding agents") } footer: { Note("Adds NotchIsland’s own lines to the agent’s settings file, keeps a copy of it from before, and takes out only those lines again. It hears whether a session is working, waiting or done; your prompts and code stay where they are.") }
            .id(bump)
            Section {
                LabeledContent("The notch command") { if NotchCommand.installed != nil { Button("Remove") { NotchCommand.remove(); bump += 1 } } else { Button("Install") { note = NotchCommand.install().map { "Installed at \($0)" } ?? "There was no folder it could be put in"; bump += 1; model.updateDeskHelpers() } } }
                Text("notch run -- make test\nnotch status --progress 0.4 \"Deploying\"").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
            } footer: { Note("For a terminal or a script: shows a command as running, then done or failed.") }
            Section("Noticed by itself") {
                Toggle("Terminal commands", isOn: $store.s.watchCommands)
                if store.s.watchCommands { Picker("Once they’ve run for", selection: $store.s.commandSeconds) { ForEach([10, 30, 60, 120, 300], id: \.self) { Text($0 < 60 ? "\($0) seconds" : "\($0 / 60) min").tag($0) } } }
                Toggle("Xcode builds", isOn: $store.s.watchXcode); Toggle("Renders and exports", isOn: $store.s.watchRenders); Toggle("Downloads", isOn: $store.s.watchDownloads); Toggle("Time Machine backups", isOn: $store.s.watchBackups); Toggle("Battery charging", isOn: $store.s.watchCharging)
            }
            Section {
                Picker("When one needs you or ends", selection: $store.s.fullColor) { Text("Fill the screen with colour").tag(true); Text("Glow around the edges").tag(false) }
                chime("Done", $store.s.chimeDone, .done); chime("Needs you", $store.s.chimeNeeds, .needs); chime("Failed", $store.s.chimeFailed, .failed)
                SliderRow(title: "Volume", value: $store.s.chimeVolume, range: 0...1) { "\(Int($0 * 100))%" }
            } header: { Text("On the desk display") } footer: { Note("Amber needs you, green is done, red has failed, and blue has ended without saying how. Chimes stay quiet during calls and at night.") }
        }
    }

    private func chime(_ title: String, _ on: Binding<Bool>, _ sound: Chime) -> some View { HStack { Toggle("Chime: " + title, isOn: on); Button { Chime.play(sound, volume: store.s.chimeVolume) } label: { Image(systemName: "play.circle") }.buttonStyle(.plain).hint("Hear it") } }
}

// MARK: - Record

struct RecordOptions: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    /// There isn't a wall everywhere.
    private func wallName(_ style: SceneLyrics) -> String { style == .wall ? (prefs.recordScene == .rain ? "On the Window" : prefs.recordScene == .turntable ? "On the Desk" : style.title) : style.title }

    var body: some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(RecordScene.allCases) { scene in ChoiceTile(title: scene.title, isOn: prefs.recordScene == scene) { prefs.sceneFollows = false; prefs.recordScene = scene } picture: { RecordSceneView(model: model, scene: scene) } }
            }
            Toggle("Follow the time of day and the weather", isOn: $prefs.sceneFollows)
            if !(prefs.desktopBackground && prefs.sceneSeeThrough) { Picker("Framing", selection: $prefs.sceneFraming) { ForEach(SceneFraming.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented) }
            Picker("Lyrics in the scene", selection: Binding(get: { prefs.lyricsInScene }, set: { prefs.lyricsInScene = $0 })) { ForEach(SceneLyrics.allCases) { Text(wallName($0)).tag($0) } }
            if prefs.recordScene == .day || prefs.recordScene == .night || prefs.sceneFollows { LabeledContent("Picture on the wall") { HStack { if !prefs.scenePhoto.isEmpty { Button("Remove") { prefs.scenePhoto = "" } }; Button("Choose a Photo…") { if let path = choose([.image]) { prefs.scenePhoto = path } } } } }
            Toggle("Covers with a little wear", isOn: $prefs.sceneWorn)
            Toggle("Turn slowly", isOn: $prefs.sceneCalm)
        } header: { Text("Record scene") } footer: { Note("Your cover stands beside the turntable and is the label on the record. When the next song starts, it flies over to the last five on the desk. Records turn 33 times a minute, as real ones do, unless you’d like it calmer.") }
        Section {
            Toggle("On the desktop, behind your icons", isOn: $prefs.desktopBackground)
            if prefs.desktopBackground {
                Toggle("Only the turntable, on my own wallpaper", isOn: $prefs.sceneSeeThrough)
                if prefs.sceneSeeThrough { SliderRow(title: "Size", value: $prefs.sceneSize, range: 0.35...1) { "\(Int($0 * 100))%" } }
                Toggle("Song and artist in the scene", isOn: $prefs.sceneTitle)
                Toggle("Double-click the turntable to play or pause", isOn: $prefs.sceneClicks)
                SliderRow(title: "Crackle of the needle", value: $prefs.sceneCrackle, range: 0...1) { $0 < 0.01 ? "Off" : "\(Int($0 * 100))%" }
                if NSScreen.screens.count > 1 { ForEach(NSScreen.screens, id: \.localizedName) { screen in Toggle(screen.localizedName, isOn: Binding(get: { !prefs.sceneHiddenDisplays.contains(screen.localizedName) }, set: { on in prefs.sceneHiddenDisplays = on ? prefs.sceneHiddenDisplays.filter { $0 != screen.localizedName } : prefs.sceneHiddenDisplays + [screen.localizedName] })) } }
            }
            Toggle("Snow while music plays", isOn: $prefs.snow)
        } header: { Text("On the desktop") } footer: { Note("It rests while windows cover it. Snow falls behind your windows and settles on their tops; brush it off with the pointer. It pauses in Low Power Mode.") }
    }
}
