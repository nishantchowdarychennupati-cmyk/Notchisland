import AppKit
import UniformTypeIdentifiers

/// A saved look: style, colours, glow and motion. Built-in themes plus your own, exportable as files.
struct Theme: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var islandStyle: String
    var accentMode: String
    var customAccentHex: String
    var glowStyle: String
    var glowIntensity: Double
    var animationStyle: String
    var visualizer: String
    var cornerRadius: Double
    var expandedWidth: Double
    var tabIndicator: String
    var tabTransition: String
    var contentEntrance: String
    var roundedFont: Bool
    var showShadow: Bool
    var idleBreathing: Bool
    var builtIn = false
}

final class ThemeStore: ObservableObject {
    @Published private(set) var custom: [Theme] = []

    private let prefs: Preferences
    private let key = "customThemes"

    init(prefs: Preferences) {
        self.prefs = prefs
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Theme].self, from: data) {
            custom = saved
        }
    }

    static let builtIns: [Theme] = [
        Theme(name: "Classic", islandStyle: "black", accentMode: "artwork", customAccentHex: "#FF9F0A", glowStyle: "off",
              glowIntensity: 1, animationStyle: "dynamic", visualizer: "bars", cornerRadius: 32, expandedWidth: 680,
              tabIndicator: "glass", tabTransition: "depth", contentEntrance: "materialize", roundedFont: false, showShadow: true,
              idleBreathing: false, builtIn: true),
        Theme(name: "Liquid", islandStyle: "clear", accentMode: "artwork", customAccentHex: "#64D2FF", glowStyle: "off",
              glowIntensity: 0.8, animationStyle: "smooth", visualizer: "wave", cornerRadius: 38, expandedWidth: 700,
              tabIndicator: "glass", tabTransition: "depth", contentEntrance: "materialize", roundedFont: true, showShadow: true,
              idleBreathing: true, builtIn: true),
        Theme(name: "Neon", islandStyle: "black", accentMode: "custom", customAccentHex: "#FF2D95", glowStyle: "rainbow",
              glowIntensity: 1.4, animationStyle: "bouncy", visualizer: "wave", cornerRadius: 28, expandedWidth: 700,
              tabIndicator: "underline", tabTransition: "flip", contentEntrance: "zoom", roundedFont: true, showShadow: true,
              idleBreathing: true, builtIn: true),
        Theme(name: "Minimal", islandStyle: "black", accentMode: "system", customAccentHex: "#FFFFFF", glowStyle: "off",
              glowIntensity: 1, animationStyle: "snappy", visualizer: "off", cornerRadius: 22, expandedWidth: 640,
              tabIndicator: "dot", tabTransition: "fade", contentEntrance: "fade", roundedFont: false, showShadow: false,
              idleBreathing: false, builtIn: true),
        Theme(name: "Sunset", islandStyle: "black", accentMode: "custom", customAccentHex: "#FF9F0A", glowStyle: "accent",
              glowIntensity: 1.2, animationStyle: "gentle", visualizer: "pulse", cornerRadius: 36, expandedWidth: 680,
              tabIndicator: "pill", tabTransition: "zoom", contentEntrance: "drop", roundedFont: true, showShadow: true,
              idleBreathing: true, builtIn: true)
    ]

    var all: [Theme] { Self.builtIns + custom }

    /// Captures the current look as a new theme.
    func saveCurrent(named name: String) {
        var theme = snapshot()
        theme.name = name.isEmpty ? "My Theme" : name
        custom.append(theme)
        persist()
    }

    func delete(_ theme: Theme) {
        custom.removeAll { $0.id == theme.id }
        persist()
    }

    func apply(_ t: Theme) {
        prefs.islandStyle = IslandStyle(rawValue: t.islandStyle) ?? prefs.islandStyle
        prefs.accentMode = AccentMode(rawValue: t.accentMode) ?? prefs.accentMode
        prefs.customAccentHex = t.customAccentHex
        prefs.glowStyle = GlowStyle(rawValue: t.glowStyle) ?? prefs.glowStyle
        prefs.glowIntensity = t.glowIntensity
        prefs.animationStyle = AnimationStyle(rawValue: t.animationStyle) ?? prefs.animationStyle
        prefs.visualizer = VisualizerStyle(rawValue: t.visualizer) ?? prefs.visualizer
        prefs.cornerRadius = t.cornerRadius
        prefs.expandedWidth = t.expandedWidth
        prefs.tabIndicator = TabIndicator(rawValue: t.tabIndicator) ?? prefs.tabIndicator
        prefs.tabTransition = TabTransition(rawValue: t.tabTransition) ?? prefs.tabTransition
        prefs.contentEntrance = ContentEntrance(rawValue: t.contentEntrance) ?? prefs.contentEntrance
        prefs.roundedFont = t.roundedFont
        prefs.showShadow = t.showShadow
        prefs.idleBreathing = t.idleBreathing
    }

    func export(_ theme: Theme) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(theme.name).notchtheme"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var copy = theme
        copy.builtIn = false
        if let data = try? JSONEncoder().encode(copy) { try? data.write(to: url) }
    }

    func importTheme() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, UTType(filenameExtension: "notchtheme") ?? .json]
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              var theme = try? JSONDecoder().decode(Theme.self, from: data) else { return }
        theme.id = UUID()
        theme.builtIn = false
        custom.append(theme)
        persist()
        apply(theme)
    }

    private func snapshot() -> Theme {
        Theme(name: "", islandStyle: prefs.islandStyle.rawValue, accentMode: prefs.accentMode.rawValue,
              customAccentHex: prefs.customAccentHex, glowStyle: prefs.glowStyle.rawValue, glowIntensity: prefs.glowIntensity,
              animationStyle: prefs.animationStyle.rawValue, visualizer: prefs.visualizer.rawValue,
              cornerRadius: prefs.cornerRadius, expandedWidth: prefs.expandedWidth, tabIndicator: prefs.tabIndicator.rawValue,
              tabTransition: prefs.tabTransition.rawValue, contentEntrance: prefs.contentEntrance.rawValue,
              roundedFont: prefs.roundedFont, showShadow: prefs.showShadow, idleBreathing: prefs.idleBreathing)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(custom) { UserDefaults.standard.set(data, forKey: key) }
    }
}
