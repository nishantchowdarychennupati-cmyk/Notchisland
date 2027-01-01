import AppKit

/// Keeps every list where it is while the island moves.
///
/// What's scrolled sits on whole pixels of the screen. While the list itself grows or shrinks, AppKit puts it there again in
/// every frame, several times over, and each time it starts from where it had put it before. Over an opening that added up to
/// several points: the first line of a list stood too high and was cut off. So this remembers where a list was really scrolled
/// to, and as long as the list moves on the screen, AppKit has to start from there.
///
/// And a list that was pulled past its end doesn't always get home: when it's drawn smaller or bigger, the last few pixels get
/// lost in the same rounding. It hung there, put in the same place sixty times a second, and took no notice of the wheel.
final class SteadyScrolling {
    private final class Place {
        /// How far it's really scrolled.
        var scrolled = NSPoint.zero
        /// How far it was the last time it was looked at.
        var last = NSPoint.zero
        /// Where the list itself was then, and until when it counts as moving.
        var box = NSRect.zero
        var seen: TimeInterval = 0, moving: TimeInterval = 0
        var isByHand = false
        /// How often it was put back in this picture.
        var picture: TimeInterval = 0, tries = 0
        /// For how many pictures it has been hanging past its end.
        var hanging = 0
    }

    weak var window: NSWindow?
    private let places = NSMapTable<NSClipView, Place>.weakToStrongObjects()
    private var watching: [NSObjectProtocol] = []
    private var monitor: Any?
    private var isMine = false
    /// There are fingers on the trackpad.
    private var isHeld = false

    init() {
        func watch(_ name: Notification.Name, _ act: @escaping (SteadyScrolling, Any?) -> Void) {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                if let self { act(self, note.object) }
            })
        }
        watch(NSView.boundsDidChangeNotification) { $0.changed($1 as? NSClipView) }
        watch(NSScrollView.willStartLiveScrollNotification) { $0.place(of: ($1 as? NSScrollView)?.contentView)?.isByHand = true }
        watch(NSScrollView.didEndLiveScrollNotification) { $0.place(of: ($1 as? NSScrollView)?.contentView)?.isByHand = false }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            if let self, event.window === window { isHeld = !event.phase.isDisjoint(with: [.mayBegin, .began, .changed, .stationary]) }
            return event
        }
    }

    deinit {
        watching.forEach(NotificationCenter.default.removeObserver)
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    private func place(of clip: NSClipView?) -> Place? {
        guard let clip, let window, clip.window === window else { return nil }
        if let known = places.object(forKey: clip) { return known }
        let new = Place()
        places.setObject(new, forKey: clip)
        return new
    }

    private func changed(_ clip: NSClipView?) {
        // (What you type into scrolls in its own way, and stands where it wants to.)
        guard !isMine, let clip, !(clip.documentView is NSText), let place = place(of: clip), let list = clip.superview, list.bounds.width > 0, list.bounds.height > 0 else { return }
        let box = list.convert(list.bounds, to: nil), time = ProcessInfo.processInfo.systemUptime, now = clip.bounds.origin
        if abs(box.minX - place.box.minX) + abs(box.minY - place.box.minY) + abs(box.width - place.box.width) + abs(box.height - place.box.height) > 0.001 {
            // (After a pause nobody knows whether it's moving now, or has moved meanwhile. The next frame tells.)
            place.moving = time + (time - place.seen < 0.25 ? 0.25 : 0.05)
            place.box = box
        }
        place.seen = time
        // In pixels of the screen. (A list that's drawn smaller has more points to a pixel. And it's the screen that's asked: the
        // island's own window says it has finer ones, for the sake of sharp text.)
        let pixels = window?.screen?.backingScaleFactor ?? 1, across = pixels * box.width / list.bounds.width, down = pixels * box.height / list.bounds.height
        func way(from point: NSPoint) -> CGFloat { max(abs(now.x - point.x) * across, abs(now.y - point.y) * down) }
        func put(_ point: NSPoint) {
            isMine = true
            clip.setBoundsOrigin(point)
            isMine = false
        }
        // (It can get shorter while it moves.)
        let ends = Self.ends(of: clip), home = NSPoint(x: min(place.scrolled.x, ends.maxX), y: min(place.scrolled.y, ends.maxY)), away = way(from: home), step = way(from: place.last)
        // Rounding goes in small steps, and it's put right before they add up. Anything bigger is somebody scrolling.
        if place.isByHand || (time > place.moving ? away > 1.3 : step > 2.5 || away > 4) {
            let end = NSPoint(x: min(max(now.x, ends.minX), ends.maxX), y: min(max(now.y, ends.minY), ends.maxY))
            place.hanging = place.isByHand && !isHeld && way(from: end) > 0.6 && (step < 0.01 || place.hanging > 3) ? place.hanging + 1 : 0
            // Let go of, and it doesn't move any more. (AppKit may still take it back by a pixel or two: then once more, unseen.)
            if place.hanging > 3 {
                put(end)
                if place.hanging == 4 { Self.glide(clip, from: now) }
            }
            place.scrolled = clip.bounds.origin
        } else if time <= place.moving, away > 0.55 {
            // (Every time, but only so often in one picture: the two can never take turns for ever.)
            if time - place.picture > 0.008 { (place.picture, place.tries) = (time, 0) }
            if place.tries < 8 {
                place.tries += 1
                put(home)
            }
        }
        place.last = clip.bounds.origin
    }

    /// It's where it belongs already; what you see comes after it. (Step by step, AppKit took every other one back.)
    private static func glide(_ clip: NSClipView, from old: NSPoint) {
        let new = clip.bounds.origin
        for (key, way) in [("position.x", new.x - old.x), ("position.y", new.y - old.y)] where abs(way) > 0.01 {
            let rest = CABasicAnimation(keyPath: key)
            (rest.isAdditive, rest.fromValue, rest.toValue, rest.duration) = (true, way, 0, 0.22)
            rest.timingFunction = CAMediaTimingFunction(name: .easeOut)
            clip.documentView?.layer?.add(rest, forKey: "home, " + key)
        }
    }

    /// As far as it can be scrolled.
    private static func ends(of clip: NSClipView) -> NSRect {
        let all = clip.documentView?.frame ?? .zero, edges = clip.contentInsets
        return NSRect(x: all.minX - edges.left, y: all.minY - edges.top, width: max(all.width + edges.left + edges.right - clip.bounds.width, 0),
                      height: max(all.height + edges.top + edges.bottom - clip.bounds.height, 0))
    }
}
