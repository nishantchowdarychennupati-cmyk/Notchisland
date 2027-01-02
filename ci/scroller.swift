// Test only: which effect leaves a list scrolled by a few points after the island opened?
// One window for each way of building it; prints the scroll view's own numbers while closed, on the way and at rest.
import SwiftUI
import AppKit
// --- the fix ---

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
// --- end of it ---
final class Gate: ObservableObject { @Published var open = false }
struct DrawnScale: GeometryEffect {
    var scale: CGFloat, dy: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { AnimatablePair(scale, dy) } set { scale = newValue.first; dy = newValue.second } }
    func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: size.width / 2 * (1 - scale), ty: dy)) }
}
struct Way { var name: String; var offset = false, scale = false, reveal = false, zoom = false, anchor = false, group = false, blur = false, fade = false, rows = 12, sideways = false }
struct Card: View {
    @ObservedObject var gate: Gate; let way: Way
    var body: some View {
        let on = gate.open, z: CGFloat = way.zoom ? 0.806 : 1
        let list = way.sideways ? AnyView(ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { ForEach(0..<way.rows, id: \.self) { Text("Thing \($0)").frame(width: 70, height: 60) } } }) : AnyView(ScrollView(.vertical, showsIndicators: false) { VStack(alignment: .leading, spacing: 1) { ForEach(0..<way.rows, id: \.self) { Text("Thing \($0)").frame(maxWidth: .infinity, alignment: .leading).frame(height: 26) } } })
        let card = VStack(alignment: .leading, spacing: 4) { Text("To-Do").frame(height: 20); if way.anchor { list.defaultScrollAnchor(.top) } else { list } }
            .padding(12).frame(width: 240).frame(maxHeight: .infinity, alignment: .topLeading).background(Color.gray.opacity(0.3))
        let staged = card
            .animation(on ? .spring(response: 0.34, dampingFraction: 0.9).delay(0.036) : .linear(duration: 0.01).delay(0.3)) { v in
                v.offset(y: on || !way.offset ? 0 : 12).scaleEffect(on || !way.scale ? 1 : 0.965, anchor: .top)
            }
            .animation(on ? .easeOut(duration: 0.18) : .linear(duration: 0.01).delay(0.3)) { $0.opacity(on || !way.fade ? 1 : 0) }
        let stage = staged.frame(width: 560 / z, height: 139, alignment: .top).scaleEffect(z, anchor: .topLeading).frame(width: 560, height: 139 * z, alignment: .topLeading)
        Group { if way.group { stage.geometryGroup() } else { stage } }
            .animation(on ? .spring(response: 0.42, dampingFraction: 0.84) : .easeOut(duration: 0.17)) { v in
                v.blur(radius: on || !way.blur ? 0 : 10).modifier(DrawnScale(scale: on || !way.reveal ? 1 : 0.9, dy: on || !way.reveal ? 0 : -8).ignoredByLayout())
            }
            .frame(width: 600, height: 180, alignment: .top)
    }
}
func scrolls(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(scrolls) }
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
func f(_ r: CGRect) -> String { String(format: "%.1f,%.1f %.1f×%.1f", r.minX, r.minY, r.width, r.height) }
func wait(_ t: Double) { let end = Date().addingTimeInterval(t); while Date() < end { RunLoop.main.run(mode: .default, before: min(end, Date().addingTimeInterval(0.01))) } }
let ways = [Way(name: "as it was", offset: true, scale: true, reveal: true, zoom: true, blur: true, fade: true), Way(name: "as it was, 4 rows", offset: true, scale: true, reveal: true, zoom: true, blur: true, fade: true, rows: 4),
            Way(name: "as it was, no zoom", offset: true, scale: true, reveal: true, blur: true, fade: true), Way(name: "as it was, sideways", offset: true, scale: true, reveal: true, zoom: true, blur: true, fade: true, sideways: true)]
var trace: [String] = []
let spy = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: nil, queue: nil) { n in
    guard let c = n.object as? NSClipView, let s = c.superview else { return }
    let b = s.convert(s.bounds, to: nil); trace.append(String(format: "%.2f/%.2f@%.1f", c.bounds.minX, c.bounds.minY, b.height))
}
func at(_ w: NSWindow) -> String { scrolls(w.contentView!).map { String(format: "%.2f across, %.2f down", $0.contentView.bounds.minX, $0.contentView.bounds.minY) }.joined(separator: " | ") }
for steady in [false, true] { for way in ways {
    let gate = Gate(), w = NSWindow(contentRect: NSRect(x: 300, y: 300, width: 600, height: 180), styleMask: .borderless, backing: .buffered, defer: false)
    let guardian = steady ? SteadyScrolling() : nil; guardian?.window = w
    trace = []; w.contentView = NSHostingView(rootView: Card(gate: gate, way: way)); w.orderFrontRegardless(); wait(0.3); var out: [String] = [at(w)]; if !way.sideways { trace = [] }
    for n in 0..<6 { gate.open = true; wait(0.75); out.append(at(w)); if n == 0, way.name == "as it was" || way.sideways { print("   trace", trace.prefix(way.sideways ? 24 : 60).joined(separator: " ")) }; gate.open = false; wait(0.5) }
    print(way.name.replacingOccurrences(of: "as it was", with: steady ? "with the fix" : "as it was"), "· scale", w.backingScaleFactor, "·", out.joined(separator: "  ·  "))
    // And scrolling by hand must still work: to the tenth point, and in steps smaller than a pixel.
    if steady, let s = scrolls(w.contentView!).first { gate.open = true; wait(0.9); let c = s.contentView
        c.scroll(to: way.sideways ? NSPoint(x: 10, y: 0) : NSPoint(x: 0, y: 10)); s.reflectScrolledClipView(c); wait(0.1); let a = at(w)
        for _ in 1...20 { let o = c.bounds.origin; c.setBoundsOrigin(way.sideways ? NSPoint(x: o.x + 1, y: 0) : NSPoint(x: 0, y: o.y + 1)); wait(0.017) }; wait(0.1); print("      scrolled to 10:", a, " then 20 steps of a point:", at(w)) }
    w.orderOut(nil)
} }
