import Foundation

/// What there's room for to the right of the notch. Nothing there is ever squeezed: what doesn't fit makes way for the rest.
struct HeaderPlan: Equatable {
    /// (Small: the short name, and a long one is written in smaller letters, which beats having none.)
    enum Name { case full, short, small, none }
    /// The name of the page. Without room for it, it's only there while you point at an icon, in place of the weather and the battery.
    var name: Name
    var weather, percent, search, pin: Bool

    /// How wide everything is that could be there. (Nothing: 0.)
    struct Widths: Equatable {
        /// The longest name of the pages in the row, so what's beside it doesn't come and go with every page. (Small: in the
        /// smallest letters.)
        var full: CGFloat, short: CGFloat, small: CGFloat
        /// "Keeps awake" and "Focus": always shown while they're on.
        var badges: CGFloat = 0
        var weather: CGFloat = 0, battery: CGFloat = 0, percent: CGFloat = 0
    }

    /// Between two things, and the three buttons (the gear's own edge reaches into the margin).
    static let gap: CGFloat = 8, button: CGFloat = 27, gear: CGFloat = 21
    /// The sizes a name may be written in, the biggest that fits. Each one has to be measured: the smaller the letters, the more
    /// space there is between them, so one that had just been scaled down lost its end ("Screen Ti…").
    static let sizes: [CGFloat] = Array(stride(from: 13, through: 10, by: -0.25))

    /// From everything to next to nothing: the first one that fits is the one.
    private static let choices: [HeaderPlan] = [
        HeaderPlan(name: .full, weather: true, percent: true, search: true, pin: true),
        HeaderPlan(name: .short, weather: true, percent: true, search: true, pin: true),
        HeaderPlan(name: .short, weather: true, percent: true, search: true, pin: false),
        HeaderPlan(name: .full, weather: true, percent: true, search: false, pin: false),
        HeaderPlan(name: .short, weather: true, percent: true, search: false, pin: false),
        HeaderPlan(name: .small, weather: true, percent: true, search: false, pin: false),
        HeaderPlan(name: .none, weather: true, percent: true, search: true, pin: false),
        HeaderPlan(name: .none, weather: true, percent: true, search: false, pin: false),
        HeaderPlan(name: .none, weather: true, percent: false, search: false, pin: false),
        HeaderPlan(name: .none, weather: false, percent: true, search: false, pin: false)
    ]

    /// A pin that's in keeps its button, or there'd be no way to take it out; likewise the one that stops listening to you.
    static func fitting(_ room: CGFloat, _ widths: Widths, isPinned: Bool = false, isListening: Bool = false) -> HeaderPlan {
        func whole(_ plan: HeaderPlan) -> HeaderPlan {
            var plan = plan
            if isPinned { plan.pin = true }
            if isListening { plan.search = true }
            return plan
        }
        return choices.lazy.map(whole).first { $0.width(widths) <= room } ?? whole(HeaderPlan(name: .none, weather: false, percent: false, search: false, pin: false))
    }

    func width(_ w: Widths) -> CGFloat {
        let title = switch name { case .full: w.full; case .short: w.short; case .small: w.small; case .none: CGFloat(0) }
        return title + afterName + rest(w) + buttons
    }

    /// How much of the room is the name's: what all the others leave. (If it's only there in their place, up to the buttons.)
    func nameRoom(_ room: CGFloat, _ w: Widths) -> CGFloat { room - buttons - (name == .none ? Self.gap : afterName + rest(w)) }

    /// Between the name and the rest. (Small letters get by with less.)
    var afterName: CGFloat { switch name { case .full, .short: 10; case .small: Self.gap; case .none: 0 } }

    private var buttons: CGFloat { Self.gear + (search ? Self.button : 0) + (pin ? Self.button : 0) }

    private func rest(_ w: Widths) -> CGFloat {
        let all = [w.badges, weather ? w.weather : 0, w.battery + (percent ? w.percent : 0)].filter { $0 > 0 }
        return all.reduce(0, +) + CGFloat(max(all.count, 1)) * Self.gap
    }
}

/// The row of tabs to the left of the notch: as many as there's room for, and always whole ones. Is there one more behind the
/// end, the row glides on as you come near it.
struct TabRow: Equatable {
    let count: Int, room: CGFloat
    /// Narrower than this an icon is hard to hit. Once there are too many for that, each has it comfortable and the rest waits outside.
    static let least: CGFloat = 16.5, good: CGFloat = 19, most: CGFloat = 28

    var shown: Int {
        guard count > 0 else { return 0 }
        return CGFloat(count) * Self.least <= room ? count : min(max(Int(room / Self.good), 1), count)
    }

    /// (In halves of a point, so the icons are sharp.)
    var segment: CGFloat { shown == 0 ? Self.least : min((room / CGFloat(shown) * 2).rounded(.down) / 2, Self.most) }

    /// The first one in view with the marker at `x`, if it was `first` before. Both count in tabs: 2.4 is on the way from the third
    /// to the fourth. It moves no more than it has to, and the tab next to the marker stays in view.
    func first(for x: CGFloat, from first: CGFloat) -> CGFloat {
        let margin: CGFloat = shown > 2 ? 1 : 0
        let near = min(max(first, x + 1 + margin - CGFloat(shown)), x - margin)
        return min(max(near, 0), CGFloat(count - shown))
    }

    /// How much of a tab is in view, 0...1.
    func presence(of index: Int, first: CGFloat) -> CGFloat {
        min(max(min(CGFloat(index) + 1 - first, first + CGFloat(shown) - CGFloat(index)), 0), 1)
    }

    /// The tab under a point of the row, `x` points from its first one in view.
    func index(at x: CGFloat, first: CGFloat) -> Int? {
        guard x >= 0, x < segment * CGFloat(shown) else { return nil }
        let i = Int((x / segment + first).rounded(.down))
        return (0..<count).contains(i) ? i : nil
    }
}
