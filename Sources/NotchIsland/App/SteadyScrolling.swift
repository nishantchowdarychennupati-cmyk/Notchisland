import AppKit

/// Keeps every list where it is while the island moves.
///
/// What's scrolled sits on whole pixels of the screen. While the list itself grows or shrinks, AppKit puts it there again in
/// every frame, and each time it starts from where the last frame had put it. Over an opening that added up to several
/// points: the first line of a list stood too high and was cut off. So this remembers where a list was really scrolled to,
/// and as long as the list moves on the screen, AppKit has to start from there.
final class SteadyScrolling {
    private final class Place {
        /// How far it's really scrolled.
        var scrolled = NSPoint.zero
        /// Where the list itself was when it was last looked at, and until when it counts as moving.
        var box = NSRect.zero
        var seen: TimeInterval = 0, moving: TimeInterval = 0
        var isByHand = false
        /// Where the list was when it was last put back.
        var putBack = NSRect.null
    }

    weak var window: NSWindow?
    private let places = NSMapTable<NSClipView, Place>.weakToStrongObjects()
    private var watching: [NSObjectProtocol] = []
    private var isMine = false

    init() {
        func watch(_ name: Notification.Name, _ act: @escaping (SteadyScrolling, Any?) -> Void) {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                if let self { act(self, note.object) }
            })
        }
        watch(NSView.boundsDidChangeNotification) { $0.changed($1 as? NSClipView) }
        watch(NSScrollView.willStartLiveScrollNotification) { $0.place(of: ($1 as? NSScrollView)?.contentView)?.isByHand = true }
        watch(NSScrollView.didEndLiveScrollNotification) { $0.place(of: ($1 as? NSScrollView)?.contentView)?.isByHand = false }
    }

    deinit { watching.forEach(NotificationCenter.default.removeObserver) }

    private func place(of clip: NSClipView?) -> Place? {
        guard let clip, let window, clip.window === window else { return nil }
        if let known = places.object(forKey: clip) { return known }
        let new = Place()
        places.setObject(new, forKey: clip)
        return new
    }

    private func changed(_ clip: NSClipView?) {
        guard !isMine, let clip, let place = place(of: clip), let list = clip.superview, list.bounds.width > 0, list.bounds.height > 0 else { return }
        let box = list.convert(list.bounds, to: nil), time = ProcessInfo.processInfo.systemUptime, now = clip.bounds.origin
        if abs(box.minX - place.box.minX) + abs(box.minY - place.box.minY) + abs(box.width - place.box.width) + abs(box.height - place.box.height) > 0.001 {
            // (After a pause nobody knows whether it's moving now, or has moved meanwhile. The next frame tells.)
            place.moving = time + (time - place.seen < 0.25 ? 0.25 : 0.05)
            place.box = box
        }
        place.seen = time
        // How many pixels of the screen it's away from there. (A list that's drawn smaller has more points to a pixel. And it's the
        // screen that's asked: the island's own window says it has finer ones, for the sake of sharp text.)
        let pixels = window?.screen?.backingScaleFactor ?? 1
        let away = max(abs(now.x - place.scrolled.x) * box.width / list.bounds.width, abs(now.y - place.scrolled.y) * box.height / list.bounds.height) * pixels
        if place.isByHand || time > place.moving || away > 1.3 {
            place.scrolled = now
        } else if away > 0.55, place.putBack != box {
            // (More than rounding once: it was rounded from what was rounded before. AppKit does it again from here, by itself.
            // Once for each place the list comes by, so the two can never take turns.)
            place.putBack = box
            isMine = true
            clip.setBoundsOrigin(place.scrolled)
            isMine = false
        }
    }
}
