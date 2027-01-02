import Foundation

/// Where the picture of a screen recording goes: in on the place you clicked, along with the pointer, and out again.
struct ZoomPath {
    struct Event: Equatable, Codable { var at: Double; var x: Double; var y: Double; var isClick: Bool }
    struct Frame: Equatable { var zoom: Double; var x: Double; var y: Double }

    /// Places from 0 to 1, from the top left.
    let events: [Event]
    var zoom = 1.9
    /// How long it stays after the last click.
    var stay = 2.2

    private(set) var spans: [(from: Double, to: Double)] = []

    init(events: [Event], zoom: Double = 1.9, length: Double) {
        self.events = events.sorted { $0.at < $1.at }
        self.zoom = zoom
        for click in self.events where click.isClick {
            let from = max(click.at - 0.55, 0), to = min(click.at + stay, length)
            // (Clicks close together are one visit.)
            if let last = spans.last, from - last.to < 1.2 { spans[spans.count - 1].to = max(last.to, to) } else { spans.append((from, to)) }
        }
    }

    /// 30 or 60 times a second: the camera's place, already smoothed.
    func frames(length: Double, rate: Double) -> [Frame] {
        let count = max(Int((length * rate).rounded(.up)), 1), step = 1 / rate
        var list: [Frame] = []
        list.reserveCapacity(count)
        // A heavy camera on a soft spring that never swings past.
        var z = (1.0, 0.0), x = (0.5, 0.0), y = (0.5, 0.0)
        func pull(_ v: inout (Double, Double), _ goal: Double, _ speed: Double) {
            let force = speed * speed * (goal - v.0) - 2 * speed * v.1
            v.1 += force * step
            v.0 += v.1 * step
        }
        var i = 0
        for frame in 0..<count {
            let time = Double(frame) * step
            while i + 1 < events.count, events[i + 1].at <= time + 0.12 { i += 1 }
            let isIn = spans.contains { time >= $0.from && time < $0.to }
            let aim = events.isEmpty ? (0.5, 0.5) : (events[i].x, events[i].y)
            pull(&z, isIn ? zoom : 1, 5.5)
            let goal = isIn ? aim : (0.5, 0.5)
            pull(&x, goal.0, isIn ? 4.5 : 5.5)
            pull(&y, goal.1, isIn ? 4.5 : 5.5)
            let wide = max(z.0, 1), half = 0.5 / wide
            list.append(Frame(zoom: wide, x: min(max(x.0, half), 1 - half), y: min(max(y.0, half), 1 - half)))
        }
        return list
    }
}
