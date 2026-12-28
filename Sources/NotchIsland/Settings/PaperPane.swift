import SwiftUI

/// Your screen as paper.
struct PaperPane: View {
    @ObservedObject var paper = PaperScreen.shared
    @State private var pickingNight = false
    @Environment(\.colorScheme) private var scheme

    /// The one the choices below are about.
    private var kind: PaperKind { pickingNight && paper.s.hasNight ? paper.s.night : paper.s.paper }
    private var dark: Bool { scheme == .dark }

    var body: some View {
        Form {
            Section {
                PaperPreview(kind: kind, strength: paper.s.strength(kind, dark: dark), warmth: paper.s.warmth, softness: paper.s.softness, grain: paper.s.grain)
                    .frame(height: 190)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                Toggle(isOn: Binding(get: { paper.s.on }, set: { paper.s.on = $0; if !$0 { paper.snooze(minutes: nil) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Paper over the screen")
                        if let why = paper.resting { Text(why).font(.system(size: 11)).foregroundStyle(.secondary) }
                    }
                }
                if paper.s.on {
                    LabeledContent("Take a break from it") {
                        HStack(spacing: 6) {
                            if paper.snoozedUntil != nil { Button("Bring It Back") { paper.snooze(minutes: nil) } } else {
                                ForEach([1, 5, 10, 15], id: \.self) { minutes in Button("\(minutes) min") { paper.snooze(minutes: minutes) } }
                            }
                        }
                        .controlSize(.small)
                    }
                }
            } footer: { Note("Fine grain takes the glare off and rests your eyes in long hours of reading. It’s a still picture: it uses no power of its own, and clicks go straight through it.") }

            Section {
                if paper.s.hasNight { Picker("Choose for", selection: $pickingNight) { Text("Day").tag(false); Text("Night").tag(true) }.pickerStyle(.segmented) }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(PaperKind.allCases) { item in
                        ChoiceTile(title: item.title, isOn: kind == item) { choose(item) } picture: { PaperPreview(kind: item, strength: 0.9, small: true) }
                            .overlay(alignment: .topTrailing) { star(item) }
                            .help(item.summary)
                    }
                }
                .padding(.vertical, 4)
            } header: { Text("Paper") } footer: { Note("\(kind.title): \(kind.summary) Star up to four to switch between them from the menu bar, or with ⌃⌥⇧P.") }

            Section {
                SliderRow(title: dark ? "Strength in dark mode" : "Strength in light mode", value: Binding(get: { paper.s.strength(kind, dark: dark) }, set: { paper.s.set($0, kind, dark: dark) }), range: 0.05...1) { "\(Int($0 * 100))%" }
                SliderRow(title: "Grain size", value: $paper.s.grain, range: 0.75...2.5) { String(format: "%.1f×", $0) }
                SliderRow(title: "Warmth", value: $paper.s.warmth, range: 0...1) { "\(Int($0 * 100))%" }
                SliderRow(title: "Softer contrast", value: $paper.s.softness, range: 0...1) { "\(Int($0 * 100))%" }
            } header: { Text("Feel") } footer: { Note("Each paper remembers its own strength, once for light mode and once for dark.") }

            Section("Day and night") {
                Toggle("Another paper at night", isOn: $paper.s.hasNight)
                if paper.s.hasNight {
                    Picker("Change", selection: $paper.s.change) { Text("With Dark Mode").tag(PaperSettings.Change.appearance); Text("At Sunset").tag(PaperSettings.Change.sun); Text("At Set Times").tag(PaperSettings.Change.hours) }
                    if paper.s.change == .hours { MinuteField(title: "Night begins", minutes: $paper.s.nightFrom); MinuteField(title: "Day begins", minutes: $paper.s.nightUntil) }
                }
            }

            Section {
                Picker("Show it", selection: $paper.s.rule) { Text("Everywhere").tag(PaperSettings.Rule.everywhere); Text("Except in…").tag(PaperSettings.Rule.except); Text("Only in…").tag(PaperSettings.Rule.only) }
                if paper.s.rule != .everywhere { AppPickerList(apps: $paper.s.apps) }
                if NSScreen.screens.count > 1 {
                    ForEach(NSScreen.screens, id: \.localizedName) { screen in
                        Toggle(screen.localizedName, isOn: Binding(get: { !paper.s.hiddenDisplays.contains(screen.localizedName) }, set: { on in paper.s.hiddenDisplays = on ? paper.s.hiddenDisplays.filter { $0 != screen.localizedName } : paper.s.hiddenDisplays + [screen.localizedName] }))
                    }
                }
                Toggle("Off during full-screen films", isOn: $paper.s.restsInFilms)
                Toggle("Off on battery", isOn: $paper.s.restsOnBattery)
                Toggle("Keep it out of screenshots and recordings", isOn: $paper.s.hiddenFromPictures)
                Toggle("Shortcuts: ⌃⌥P on and off, ⌃⌥⇧P next paper", isOn: $paper.s.hotKeys)
            } header: { Text("Where and when") } footer: { Note("Leave out apps where colours have to be exact, like photo editors. Some newer recording apps may still see the paper.") }
        }
    }

    private func choose(_ item: PaperKind) {
        if pickingNight && paper.s.hasNight { paper.s.night = item } else { paper.s.paper = item }
        if !paper.s.on { paper.s.on = true }
    }

    private func star(_ item: PaperKind) -> some View {
        let on = paper.s.favourites.contains(item)
        return Button { paper.s.star(item) } label: { Image(systemName: on ? "star.fill" : "star").font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? Color.yellow : .secondary).padding(7).contentShape(Rectangle()) }
            .buttonStyle(.plain).hint(on ? "Remove from favourites" : "Add to favourites").padding(3)
    }
}

/// A page of text under a paper.
private struct PaperPreview: View {
    let kind: PaperKind
    var strength = 0.55, warmth = 0.0, softness = 0.0, grain = 1.0
    var small = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    @State private var sheet: CGImage?

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            dark ? Color(white: 0.12) : .white
            if small {
                VStack(alignment: .leading, spacing: 6) { ForEach([0.5, 0.8, 0.7, 0.4], id: \.self) { wide in Capsule().fill(.primary.opacity(wide == 0.5 ? 0.75 : 0.32)).frame(width: 74 * wide, height: wide == 0.5 ? 6 : 4) } }
            } else {
                HStack(spacing: 34) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("A quieter page").font(.system(size: 22, weight: .bold, design: .serif))
                        Text("Light from a screen comes straight at you. Paper scatters it, so black isn’t quite black, white isn’t quite white, and your eyes can settle.").font(.system(size: 13, design: .serif)).lineSpacing(3).frame(width: 270, alignment: .leading)
                    }
                    LinearGradient(colors: [.orange, .pink, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing).frame(width: 128, height: 128).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            Color(white: 0.55).opacity(softness * 0.22)
            Color(red: 1, green: 0.62, blue: 0.22).opacity(warmth * 0.24)
            if let sheet { Image(decorative: sheet, scale: max(scale / grain, 0.1)).resizable(resizingMode: .tile).opacity(strength) }
        }
        .clipShape(RoundedRectangle(cornerRadius: small ? 0 : 12, style: .continuous))
        .overlay { if !small { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.12), lineWidth: 0.75) } }
        .task(id: "\(kind.rawValue)\(dark)") {
            let kind = kind, side = small ? 512 : PaperMill.side
            sheet = await Task.detached(priority: .userInitiated) { PaperScreen.picture(kind, dark: dark, side: side) }.value
        }
        .accessibilityHidden(true)
    }
}
