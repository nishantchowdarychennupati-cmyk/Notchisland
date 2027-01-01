import AppKit
import SwiftUI

/// Drawing on a picture in the editor: what you draw with, and what you've taken hold of.
final class Marking: ObservableObject {
    /// What's under the pointer right now: being drawn, moved or pulled. By itself, so that only the board is redrawn meanwhile.
    final class Hand: ObservableObject { @Published fileprivate(set) var mark: Mark? }

    /// The picture as it's on the screen. `kept`: the part you see, in fractions. `pixels`: how big it really is.
    struct Stage: Equatable {
        var frame = CGSize(width: 1, height: 1), kept = PhotoEdits.whole, pixels = CGSize(width: 1, height: 1)
        func fraction(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / max(frame.width, 1), y: p.y / max(frame.height, 1)) }
        /// Inside what you see.
        func inside(_ p: CGPoint) -> CGPoint { let q = fraction(p); return CGPoint(x: min(max(q.x, kept.minX), kept.maxX), y: min(max(q.y, kept.minY), kept.maxY)) }
    }

    struct Typing: Equatable {
        var mark: Mark
        /// The top left corner of the words, in fractions: that stays, and they grow from there.
        let corner: CGPoint
        /// As it's written, with a break wherever a line was full.
        var lines = ""
    }

    private unowned let editor: PhotoEditor
    let hand = Hand()
    @Published private(set) var tool = Mark.Kind.arrow
    @Published private(set) var ink = Mark.Ink.red
    @Published private(set) var size = Mark.Size.medium
    @Published private(set) var isFilled = false
    @Published private(set) var hasLabel = true
    /// The one with the handles.
    @Published private(set) var chosen: UUID?
    @Published private(set) var typing: Typing?
    private var stage = Stage()
    /// How closely the marker looks whether it's on something dark.
    private static let look = 24.0

    init(_ editor: PhotoEditor) {
        self.editor = editor
        let kept = UserDefaults.standard.stringArray(forKey: "markStyle") ?? []
        guard kept.count == 5 else { return }
        tool = Mark.Kind(rawValue: kept[0]) ?? tool
        ink = Mark.Ink(rawValue: kept[1]) ?? ink
        size = Int(kept[2]).flatMap(Mark.Size.init) ?? size
        (isFilled, hasLabel) = (kept[3] == "1", kept[4] == "1")
    }

    private func remember() { UserDefaults.standard.set([tool.rawValue, ink.rawValue, "\(size.rawValue)", isFilled ? "1" : "0", hasLabel ? "1" : "0"], forKey: "markStyle") }

    // MARK: What with

    /// What the colours and sizes are for: the one you've taken hold of, or the next.
    var current: Mark? { typing?.mark ?? chosenMark }
    var chosenMark: Mark? { chosen.flatMap { id in editor.edits.marks.first { $0.id == id } } }
    var kind: Mark.Kind { current?.kind ?? tool }
    var shownFill: Bool { current.map(\.isFilled) ?? (tool == .words ? hasLabel : isFilled) }

    func take(_ kind: Mark.Kind) {
        rest()
        tool = kind
        remember()
        // (Both look at the colours on the picture. Reading them takes a moment, and not in the middle of a stroke.)
        if kind == .marker || kind == .hide { _ = editor.pixels?.tiles(side: Self.look) }
    }

    func use(_ new: Mark.Ink) { ink = new; remember(); change { $0.ink = new } }
    func use(_ new: Mark.Size) { size = new; remember(); change { $0.size = new } }
    func use(filled: Bool) {
        if kind == .words { hasLabel = filled } else { isFilled = filled }
        remember()
        change { if $0.canBeFilled { $0.isFilled = filled } }
    }

    private func change(_ work: (inout Mark) -> Void) {
        if var now = typing {
            work(&now.mark)
            typing = now
        } else if var mark = chosenMark {
            work(&mark)
            editor.change { $0.marks.put(mark) }
        }
    }

    func remove() {
        guard let id = chosen else { return }
        chosen = nil
        withAnimation(Motion.quick) { editor.change { $0.marks.removeAll { $0.id == id } } }
    }

    /// Lets go of everything; what's being written is kept.
    func rest() {
        finishTyping()
        if chosen != nil { chosen = nil }
    }

    // MARK: With the pointer. (All points on the picture as it's on the screen, from its top left corner.)

    private enum Grip {
        /// It only ended what you were writing.
        case nothing
        /// Something new, unless you let go at once: then it's a click on what lies there.
        case draw(under: Mark?)
        case move(Mark)
        case pull(Mark, Int)
        /// A step: there as soon as you press.
        case place
    }
    private var grip: Grip?
    private var start = CGPoint.zero
    private var hasMoved = false

    func drag(from: CGPoint, to p: CGPoint, on stage: Stage) {
        self.stage = stage
        if grip == nil { press(from) }
        // (Words are for a click, and a hand is never quite still.)
        if case .draw = grip, tool == .words { return }
        if !hasMoved, hypot(p.x - start.x, p.y - start.y) < 3 { return }
        hasMoved = true
        let isStraight = NSEvent.modifierFlags.contains(.shift)
        switch grip {
        case .pull(var mark, let handle):
            let end = isStraight ? Mark.straight(mark.kind, from: mark.opposite(handle, in: stage.frame), to: p) : p
            mark.pull(handle, to: stage.inside(end))
            hand.mark = mark
        case .move(let mark): hand.mark = mark.moved((p.x - start.x) / stage.frame.width, (p.y - start.y) / stage.frame.height)
        case .place: if var mark = hand.mark { mark.points = [stage.inside(p)]; hand.mark = mark }
        case .draw:
            if chosen != nil { chosen = nil }
            var mark = hand.mark ?? make(tool, [stage.inside(start)])
            if [.pen, .marker].contains(tool) {
                if isStraight { mark.points = [mark.points[0], stage.fraction(Mark.straight(.arrow, from: start, to: p))] } else {
                    let last = mark.spots(in: stage.frame).last ?? start
                    guard hypot(p.x - last.x, p.y - last.y) >= 1.5 else { return }
                    mark.points.append(stage.fraction(p))
                }
                if tool == .marker { mark.isOnDark = editor.pixels?.tiles(side: Self.look)?.squares.isDark(under: mark.points) ?? false }
            } else { mark.points = [mark.points[0], stage.inside(isStraight ? Mark.straight(tool, from: start, to: p) : p)] }
            hand.mark = mark
        case .nothing, nil: break
        }
    }

    private func press(_ p: CGPoint) {
        (start, hasMoved) = (p, false)
        if typing != nil { finishTyping(); grip = .nothing; return }
        if let mark = chosenMark, let handle = handle(of: mark, at: p) { grip = .pull(mark, handle); return }
        let under = mark(at: p)
        if let under, isMovable(under) { grip = .move(under); return }
        grip = tool == .step ? .place : .draw(under: tool == .words ? nil : under)
        if tool == .step { hand.mark = make(.step, [stage.inside(p)]) }
    }

    func release(at p: CGPoint) {
        let held = grip, now = hand.mark
        grip = nil
        defer { if hand.mark != nil { hand.mark = nil } }
        if let now {
            guard isBigEnough(now) else { return }
            let isNew = !editor.edits.marks.contains { $0.id == now.id }
            editor.change { $0.marks.put(now) }
            // (Whoever draws by hand goes on drawing: a frame would only be in the way.)
            chosen = isNew && [.pen, .marker].contains(now.kind) ? nil : now.id
            return
        }
        guard !hasMoved else { return }
        switch held {
        case .move(let mark), .draw(under: let mark?):
            if mark.kind == .words, tool == .words || Self.isSecondClick { write(in: mark) } else { chosen = mark.id }
        case .draw(under: nil):
            switch tool {
            case .words: write(at: p)
            case .pen, .marker: editor.change { $0.marks.put(make(tool, [stage.inside(p)])) }
            default: chosen = nil
            }
        default: break
        }
    }

    /// (Only events of the mouse know how often it was clicked.)
    private static var isSecondClick: Bool {
        guard let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp, .leftMouseDragged].contains(event.type) else { return false }
        return event.clickCount > 1
    }

    private func make(_ kind: Mark.Kind, _ points: [CGPoint]) -> Mark {
        Mark(kind: kind, points: points, ink: ink, size: size, isFilled: kind == .words ? hasLabel : isFilled && kind != .hide, reach: Mark.reach(of: stage.kept, in: stage.pixels))
    }

    private func isBigEnough(_ mark: Mark) -> Bool {
        let box = mark.span(in: stage.frame)
        return mark.kind == .arrow ? hypot(box.width, box.height) >= 8 : mark.hasCorners ? box.width >= 5 && box.height >= 5 : true
    }

    /// The uppermost one there. What's hidden lies under everything else.
    private func mark(at p: CGPoint) -> Mark? {
        let painter = MarkPainter(frame: stage.frame)
        return editor.edits.marks.layered.last { $0.isHit(p, in: stage.frame, room: $0.kind == .words ? painter.room(of: $0) : .zero) }
    }

    private func handle(of mark: Mark, at p: CGPoint) -> Int? {
        mark.handles(in: stage.frame).enumerated().map { ($0.offset, hypot($0.element.x - p.x, $0.element.y - p.y)) }.filter { $0.1 <= 13 }.min { $0.1 < $1.1 }?.0
    }

    /// (Once chosen, everything can be moved.)
    private func isMovable(_ mark: Mark) -> Bool { mark.id == chosen || mark.isHeld(by: tool) }

    enum Shape { case arrow, cross, text, hand, fist }
    func shape(at p: CGPoint, on stage: Stage) -> Shape {
        self.stage = stage
        guard typing == nil else { return .arrow }
        if case .move = grip { return .fist }
        if let mark = chosenMark, handle(of: mark, at: p) != nil { return .hand }
        if let under = mark(at: p), isMovable(under) { return tool == .words && under.kind == .words ? .text : .hand }
        return tool == .words ? .text : .cross
    }

    // MARK: With the keyboard

    /// What a key does while nothing is being written. False: nothing.
    func key(_ event: NSEvent) -> Bool {
        guard typing == nil, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        let far: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        func nudge(_ x: CGFloat, _ y: CGFloat) -> Bool {
            guard let mark = chosenMark else { return false }
            editor.change { $0.marks.put(mark.moved(x / stage.frame.width, y / stage.frame.height)) }
            return true
        }
        switch event.keyCode {
        case 53: guard chosen != nil else { return false }; chosen = nil
        case 51, 117: guard chosen != nil else { return false }; remove()
        case 123: return nudge(-far, 0)
        case 124: return nudge(far, 0)
        case 125: return nudge(0, far)
        case 126: return nudge(0, -far)
        default:
            guard let letter = event.charactersIgnoringModifiers?.uppercased(), let kind = Mark.Kind.allCases.first(where: { $0.letter == letter }) else { return false }
            take(kind)
        }
        return true
    }

    // MARK: Words

    private func write(at p: CGPoint) {
        chosen = nil
        var mark = make(.words, [stage.inside(p)])
        mark.typedAt = Double(mark.letter(in: stage.frame))
        // You click where the first letter goes, not at its top.
        typing = Typing(mark: mark, corner: stage.fraction(CGPoint(x: p.x, y: p.y - MarkPainter(frame: stage.frame).words(of: mark).height / 2)))
    }

    private func write(in old: Mark) {
        chosen = nil
        let size = MarkPainter(frame: stage.frame).words(of: old), middle = old.spots(in: stage.frame)[0]
        var mark = old
        mark.typedAt = Double(mark.letter(in: stage.frame))
        typing = Typing(mark: mark, corner: stage.fraction(CGPoint(x: middle.x - size.width / 2, y: middle.y - size.height / 2)), lines: mark.words)
    }

    fileprivate func typed(_ words: String, lines: String) {
        guard typing != nil, typing?.mark.words != words || typing?.lines != lines else { return }
        typing?.mark.words = words
        typing?.lines = lines
    }

    func finishTyping() {
        guard let now = typing else { return }
        typing = nil
        var mark = now.mark
        let old = editor.edits.marks.first { $0.id == mark.id }, end = now.lines.reversed().drop { $0.isWhitespace || $0.isNewline }
        mark.words = String(end.reversed())
        guard !mark.words.isEmpty else {
            if let old { editor.change { $0.marks.removeAll { $0.id == old.id } } }
            return
        }
        defer { chosen = mark.id }
        if let old, (old.words, old.ink, old.size, old.isFilled) == (mark.words, mark.ink, mark.size, mark.isFilled) { return }
        let size = MarkPainter(frame: stage.frame).words(of: mark)
        mark.points = [CGPoint(x: now.corner.x + size.width / 2 / stage.frame.width, y: now.corner.y + size.height / 2 / stage.frame.height)]
        editor.change { $0.marks.put(mark) }
    }
}

// MARK: - What's been drawn

/// Everything on the picture. Lies in the same group as that one, so the marker can tint it.
struct MarkLayer: View {
    @ObservedObject var hand: Marking.Hand
    let marks: [Mark]
    /// The one that's being written draws itself.
    let typing: UUID?
    let stage: Marking.Stage
    let picture: CGImage
    let pixels: PixelSource?

    var body: some View {
        let all = hand.mark.map { live in var all = marks; all.put(live); return all } ?? marks
        ZStack(alignment: .topLeading) {
            ForEach(all.layered.filter { $0.id != typing }) { mark in
                if mark.kind == .hide { hidden(mark) } else { DrawnMark(mark: mark, number: mark.kind == .step ? all.number(of: mark.id) : 0, frame: stage.frame).equatable() }
            }
        }
        .frame(width: stage.frame.width, height: stage.frame.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    /// The same squares as in the file, only smaller.
    @ViewBuilder private func hidden(_ mark: Mark) -> some View {
        let area = mark.span(in: stage.frame), shape = RoundedRectangle(cornerRadius: MarkPainter.round(area), style: .continuous)
        let side = Squares.side(for: mark, in: stage.pixels) * Double(picture.width) / Double(max(stage.pixels.width, 1)), onScreen = CGFloat(side) * stage.frame.width / CGFloat(picture.width)
        ZStack(alignment: .topLeading) {
            // (Nothing of a see-through picture may shine through them.)
            shape.fill(.black).blendMode(.destinationOut)
            if let tiles = pixels?.tiles(side: side) {
                Image(decorative: tiles.image, scale: 1).resizable().interpolation(.none)
                    .frame(width: CGFloat(tiles.squares.columns) * onScreen, height: CGFloat(tiles.squares.rows) * onScreen)
                    .offset(x: -area.minX, y: -area.minY)
                    .frame(width: area.width, height: area.height, alignment: .topLeading)
                    .clipShape(shape)
            } else { shape.fill(.black) }
        }
        .frame(width: area.width, height: area.height)
        .offset(x: area.minX, y: area.minY)
    }
}

private struct DrawnMark: View, Equatable {
    let mark: Mark
    let number: Int
    let frame: CGSize
    @State private var isThere = false

    static func == (a: DrawnMark, b: DrawnMark) -> Bool { a.mark == b.mark && a.number == b.number && a.frame == b.frame }

    var body: some View {
        let painter = MarkPainter(frame: frame), box = painter.bounds(of: mark).insetBy(dx: -2, dy: -2), shadow = painter.shadow(of: mark), isMarker = mark.kind == .marker
        Canvas { context, size in
            // (While the picture grows or shrinks, it goes along.)
            context.scaleBy(x: size.width / max(box.width, 1), y: size.height / max(box.height, 1))
            context.translateBy(x: -box.minX, y: -box.minY)
            painter.draw(mark, number: number, in: context)
        }
        .frame(width: max(box.width, 1), height: max(box.height, 1))
        .shadow(color: .black.opacity(shadow?.strength ?? 0), radius: shadow?.radius ?? 0, y: shadow?.drop ?? 0)
        // (A step lands where you click.)
        .scaleEffect(mark.kind == .step && !isThere ? 0.5 : 1)
        .opacity(isMarker ? MarkPainter.tint : 1)
        .offset(x: box.minX, y: box.minY)
        .blendMode(isMarker ? (mark.isOnDark ? .screen : .multiply) : .normal)
        .onAppear { withAnimation(Motion.pop) { isThere = true } }
    }
}

// MARK: - The pointer, and what it has taken hold of

/// Lies over the picture, a little larger than that: an arrow can start at its very edge.
struct MarkPointer: View {
    @ObservedObject var marking: Marking
    @ObservedObject var hand: Marking.Hand
    /// (Handed in, so that the handles go along when the arrow keys move what's chosen: that changes nothing but the picture.)
    let marks: [Mark]
    let stage: Marking.Stage
    @State private var shape = Marking.Shape.cross
    static let margin: CGFloat = 16

    private var origin: CGPoint { CGPoint(x: Self.margin - stage.kept.minX * stage.frame.width, y: Self.margin - stage.kept.minY * stage.frame.height) }
    private func onPicture(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - origin.x, y: p.y - origin.y) }

    var body: some View {
        Color.clear.contentShape(Rectangle())
            .accessibilityLabel("The picture, to draw on")
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { move in
                    marking.drag(from: onPicture(move.startLocation), to: onPicture(move.location), on: stage)
                    look(at: move.location)
                }
                .onEnded { move in
                    marking.release(at: onPicture(move.location))
                    look(at: move.location)
                })
            .onContinuousHover { if case .active(let p) = $0 { look(at: p) } else if #unavailable(macOS 15) { NSCursor.arrow.set() } }
            .pointer(shape)
            .frame(width: stage.kept.width * stage.frame.width + Self.margin * 2, height: stage.kept.height * stage.frame.height + Self.margin * 2)
            // (On top of it, and not beside it in a stack: the handles count from the corner of the whole picture, and of a cropped one
            // that's far more than you see. They mustn't push the area under the pointer away. Nor show where nobody can reach them.)
            .overlay(alignment: .topLeading) {
                if let mark = hand.mark ?? marks.first(where: { $0.id == marking.chosen }), marking.typing == nil { Handles(mark: mark, frame: stage.frame).offset(x: origin.x, y: origin.y).allowsHitTesting(false) }
            }
            .clipped()
            .overlay(alignment: .topLeading) { if let typing = marking.typing { field(typing) } }
    }

    private func look(at p: CGPoint) {
        let new = marking.shape(at: onPicture(p), on: stage)
        if shape != new { shape = new }
        if #unavailable(macOS 15) { new.cursor.set() }
    }

    private func field(_ typing: Marking.Typing) -> some View {
        let letter = typing.mark.letter(in: stage.frame), corner = CGPoint(x: typing.corner.x * stage.frame.width, y: typing.corner.y * stage.frame.height), ink = typing.mark.ink
        return WordsField(words: typing.mark.words, letter: letter, color: typing.mark.isFilled ? ink.onIt : ink.color, widest: max(stage.kept.maxX * stage.frame.width - corner.x, letter * 4),
                          onType: { marking.typed($0, lines: $1) }, onEnd: { marking.finishTyping() })
            .background {
                if typing.mark.isFilled { RoundedRectangle(cornerRadius: letter * 0.4, style: .continuous).fill(Color(nsColor: ink.color)).padding(EdgeInsets(top: -letter * 0.2, leading: -letter * 0.42, bottom: -letter * 0.2, trailing: -letter * 0.42)) }
            }
            .offset(x: origin.x + corner.x, y: origin.y + corner.y)
    }
}

/// Round handles where it can be pulled, or a thin frame round what can only be moved.
private struct Handles: View {
    let mark: Mark
    let frame: CGSize

    var body: some View {
        let spots = mark.handles(in: frame)
        ZStack(alignment: .topLeading) {
            if spots.isEmpty {
                let box = MarkPainter(frame: frame).bounds(of: mark).insetBy(dx: -5, dy: -5)
                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 1.5).shadow(color: .black.opacity(0.3), radius: 1)
                    .frame(width: max(box.width, 12), height: max(box.height, 12))
                    .offset(x: box.minX, y: box.minY)
            }
            ForEach(Array(spots.enumerated()), id: \.offset) { _, p in
                Circle().fill(Color.accentColor).overlay(Circle().strokeBorder(.white, lineWidth: 2)).shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .frame(width: 13, height: 13)
                    .offset(x: p.x - 6.5, y: p.y - 6.5)
            }
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
    }
}

private extension Marking.Shape {
    var cursor: NSCursor {
        switch self {
        case .arrow: return .arrow
        case .cross: return .crosshair
        case .text: return .iBeam
        case .hand: return .openHand
        case .fist: return .closedHand
        }
    }
    @available(macOS 15, *) var style: PointerStyle {
        switch self {
        case .arrow: return .default
        case .cross: return .rectSelection
        case .text: return .horizontalText
        case .hand: return .grabIdle
        case .fist: return .grabActive
        }
    }
}

private extension View {
    @ViewBuilder func pointer(_ shape: Marking.Shape) -> some View { if #available(macOS 15, *) { pointerStyle(shape.style) } else { self } }
}

// MARK: - Writing on it

/// Words are written right where they'll stay, in the letters they'll have.
private struct WordsField: NSViewRepresentable {
    let words: String
    let letter: CGFloat
    let color: NSColor
    let widest: CGFloat
    let onType: (String, String) -> Void
    let onEnd: () -> Void

    func makeNSView(context: Context) -> WordsText {
        let view = WordsText.make()
        view.string = words
        update(view)
        return view
    }

    func updateNSView(_ view: WordsText, context: Context) { update(view) }

    private func update(_ view: WordsText) {
        (view.onType, view.onEnd) = (onType, onEnd)
        view.dress(MarkPainter.font(letter), color, widest: widest)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WordsText, context: Context) -> CGSize? { nsView.wanted }
}

/// What's chosen is highlighted as far as the label goes. (A line with a break after it would be all the way to the picture's edge.)
private final class WordsLayout: NSLayoutManager {
    override func fillBackgroundRectArray(_ boxes: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor) {
        let end = firstTextView?.bounds.maxX ?? .greatestFiniteMagnitude
        var all = (0..<count).map { boxes[$0] }
        for i in all.indices { all[i].size.width = max(min(all[i].maxX, end) - all[i].minX, 0) }
        super.fillBackgroundRectArray(&all, count: count, forCharacterRange: range, color: color)
    }
}

private final class WordsText: NSTextView, NSTextViewDelegate {
    var onType: (String, String) -> Void = { _, _ in }
    var onEnd: () -> Void = {}
    /// Its own: taking back a letter has nothing to do with taking back an arrow.
    private let steps = UndoManager()
    /// (A text view doesn't hold on to what it shows.)
    private var kept: NSTextStorage?

    /// (Laid out the way words are drawn on the picture, so that nothing moves when they become part of it.)
    static func make() -> WordsText {
        let storage = NSTextStorage(), layout = WordsLayout(), room = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        layout.usesFontLeading = false
        room.lineFragmentPadding = 0
        storage.addLayoutManager(layout)
        layout.addTextContainer(room)
        let view = WordsText(frame: NSRect(x: 0, y: 0, width: 4, height: 20), textContainer: room)
        view.kept = storage
        view.drawsBackground = false
        view.isRichText = false
        view.textContainerInset = .zero
        view.allowsUndo = true
        view.isContinuousSpellCheckingEnabled = false
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.delegate = view
        view.setAccessibilityLabel("Text on the picture")
        return view
    }

    func dress(_ font: NSFont, _ color: NSColor, widest: CGFloat) {
        if textContainer?.size.width != widest { textContainer?.size.width = widest }
        guard self.font != font || textColor != color || typingAttributes[.font] as? NSFont != font else { return }
        self.font = font
        textColor = color
        insertionPointColor = color
        typingAttributes = [.font: font, .foregroundColor: color]
        // (Not while it's being put on the screen.)
        DispatchQueue.main.async { [weak self] in self?.tell() }
    }

    /// As big as what's written, with room for the line that blinks.
    var wanted: CGSize {
        guard let layoutManager, let textContainer else { return CGSize(width: 4, height: 20) }
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer), extra = layoutManager.extraLineFragmentRect, line = layoutManager.defaultLineHeight(for: font ?? .systemFont(ofSize: 20))
        return CGSize(width: longest(layoutManager).rounded(.up) + 3, height: max(used.maxY, extra.maxY, line).rounded(.up))
    }

    /// Where its longest line ends. (One with a break after it is said to take all the room there is.)
    private func longest(_ layout: NSLayoutManager) -> CGFloat {
        let text = string as NSString
        var end: CGFloat = 0
        layout.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: layout.numberOfGlyphs)) { line, used, _, glyphs, _ in
            guard glyphs.length > 0 else { return }
            let last = glyphs.upperBound - 1, letter = text.substring(with: NSRange(location: layout.characterIndexForGlyph(at: last), length: 1))
            end = max(end, letter.first?.isNewline == true ? line.minX + layout.location(forGlyphAt: last).x : used.maxX)
        }
        return end
    }

    private func tell() {
        let words = string
        guard let layoutManager, let storage = textStorage else { return }
        let text = storage.string as NSString
        var lines = ""
        layoutManager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: layoutManager.numberOfGlyphs)) { _, _, _, glyphs, _ in
            var line = text.substring(with: layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
            // (Without a break of its own it was full, and the space before the next word isn't needed.)
            if line.last?.isNewline == true { line.removeLast() } else { while line.last == " " { line.removeLast() } }
            lines += line + "\n"
        }
        if lines.hasSuffix("\n") { lines.removeLast() }
        onType(words, lines)
    }

    func textDidChange(_ notification: Notification) { invalidateIntrinsicContentSize(); tell() }
    func textDidEndEditing(_ notification: Notification) { DispatchQueue.main.async { [weak self] in self?.onEnd() } }
    func undoManager(for view: NSTextView) -> UndoManager? { steps }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.makeFirstResponder(self)
        // What's there already can be written over at once.
        setSelectedRange(NSRange(location: 0, length: (string as NSString).length))
    }

    override func cancelOperation(_ sender: Any?) { onEnd() }

    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(insertNewline(_:)) else { return false }
        // Return is enough to be done. With ⇧ or ⌥ there's another line.
        if NSApp.currentEvent?.modifierFlags.isDisjoint(with: [.shift, .option]) == false { insertNewlineIgnoringFieldEditor(nil) } else { onEnd() }
        return true
    }
}

// MARK: - The tools

extension Mark.Kind {
    var name: String {
        switch self {
        case .arrow: return "Arrow"
        case .box: return "Box"
        case .oval: return "Oval"
        case .words: return "Text"
        case .pen: return "Pen"
        case .marker: return "Marker"
        case .step: return "Step"
        case .hide: return "Hide"
        }
    }
    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .box: return "rectangle"
        case .oval: return "oval"
        case .words: return "textformat"
        case .pen: return "scribble"
        case .marker: return "highlighter"
        case .step: return "1.circle.fill"
        case .hide: return "checkerboard.rectangle"
        }
    }
    /// The key that picks it.
    var letter: String { String(name.prefix(1)) }
    var help: String {
        switch self {
        case .arrow: return "Drag towards what you want to point at. With ⇧ it stays straight."
        case .box: return "Drag from corner to corner. With ⇧ all sides are the same."
        case .oval: return "Drag from corner to corner. With ⇧ it’s a circle."
        case .words: return "Click where the text should go. Return when you’re done, ⇧Return for another line."
        case .pen: return "Draw whatever you like. With ⇧ the line stays straight."
        case .marker: return "Draw over words to make them stand out. With ⇧ the line stays straight."
        case .step: return "Click for 1, again for 2, and so on. Take one away, and the others count themselves anew."
        case .hide: return "Drag over what nobody should see. It isn’t only covered: what was there is gone from the picture you save or copy."
        }
    }
    /// Once one of them has been taken hold of.
    var chosenHelp: String {
        switch self {
        case .words: return "Drag it somewhere else, or double-click it to write something else."
        case .pen, .marker, .step: return "Drag it somewhere else, or change its colour and size."
        default: return "Drag it somewhere else, or pull a round handle to change its shape."
        }
    }
}

/// The tools beside the picture. Nothing in here comes and goes: what doesn't apply is only dimmed.
struct MarkTools: View {
    @ObservedObject var marking: Marking

    var body: some View {
        let kind = marking.kind, hasInk = kind != .hide, canBeFilled = [.box, .oval, .words].contains(kind), isWords = kind == .words
        VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(Mark.Kind.allCases, id: \.self) { kind in
                    let isOn = marking.tool == kind
                    Button { withAnimation(Motion.quick) { marking.take(kind) } } label: {
                        VStack(spacing: 4) {
                            Image(systemName: kind.symbol).font(.system(size: 16, weight: .medium)).frame(height: 20)
                            Text(kind.name).font(.system(size: 10.5, weight: .semibold))
                        }
                        .frame(height: 50)
                    }
                    .buttonStyle(EditorChip(isOn: isOn))
                    .hint("\(kind.name) (\(kind.letter))")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            HStack(spacing: 0) {
                ForEach(Mark.Ink.allCases, id: \.self) { ink in
                    let isOn = (marking.current?.ink ?? marking.ink) == ink
                    Button { withAnimation(Motion.quick) { marking.use(ink) } } label: {
                        Circle().fill(Color(nsColor: ink.color))
                            .overlay(Circle().strokeBorder(.white.opacity(ink == .black ? 0.35 : 0.12), lineWidth: 1))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 2).padding(-4).opacity(isOn ? 1 : 0).scaleEffect(isOn ? 1 : 0.8))
                            .frame(maxWidth: .infinity).frame(height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .hint(ink.rawValue.capitalized)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, -5)
            .dimmed(!hasInk)
            HStack(spacing: 8) {
                ForEach(Mark.Size.allCases, id: \.self) { size in
                    Button { withAnimation(Motion.quick) { marking.use(size) } } label: { Circle().frame(width: [5, 9, 14][size.rawValue], height: [5, 9, 14][size.rawValue]).frame(height: 32) }
                        .buttonStyle(EditorChip(isOn: (marking.current?.size ?? marking.size) == size))
                        .hint(["Small", "Medium", "Large"][size.rawValue])
                }
            }
            HStack(spacing: 8) {
                ForEach([false, true], id: \.self) { filled in
                    Button(filled ? (isWords ? "On a Label" : "Filled") : (isWords ? "Plain" : "Outline")) { withAnimation(Motion.quick) { marking.use(filled: filled) } }
                        .buttonStyle(EditorChip(isOn: canBeFilled && marking.shownFill == filled))
                }
            }
            .dimmed(!canBeFilled)
            Button { marking.remove() } label: { Label("Delete", systemImage: "trash") }.buttonStyle(EditorButton(isMain: false)).hint("Delete (⌫)").dimmed(marking.chosen == nil)
            Text(marking.chosenMark?.kind.chosenHelp ?? marking.tool.help).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true).lineSpacing(1.5)
        }
    }
}

private extension View {
    func dimmed(_ isOff: Bool) -> some View { opacity(isOff ? 0.28 : 1).disabled(isOff).animation(Motion.quick, value: isOff) }
}
