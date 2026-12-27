import AppKit
import Combine
import SwiftUI

/// The state of the display while it's up.
final class DeskState: ObservableObject {
    @Published var page = 0
    /// How far the current page has been dragged, in widths of the screen.
    @Published var drag: CGFloat = 0
    @Published var controls = false
    @Published var night = false
    /// A look being tried on the current page with an up or down swipe.
    @Published var trying: DeskLook?
    @Published var turnedVertically: CGFloat = 0
    @Published var hint = 0
    var isSecond = false
}

/// The full-screen display: faces side by side, a backdrop, and a light touch of controls.
struct DeskDisplayView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var store = DeskStore.shared
    @ObservedObject var state: DeskState
    @ObservedObject var jobs: JobCenter
    let close: () -> Void

    init(model: IslandModel, state: DeskState, close: @escaping () -> Void) {
        self.model = model
        self.state = state
        self.close = close
        jobs = model.jobs
    }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.periodic(from: Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down)), by: 1)) { time in
                let style = DeskStyle.current(store, night: state.night), c = DeskContext(model: model, store: store, style: style, size: geo.size)
                let pages = store.s.pages, page = min(state.page, pages.count - 1), minute = Calendar.current.component(.minute, from: time.date)
                // A few points, slowly, so nothing stays on the same pixels.
                let shift = store.s.shiftPicture ? CGSize(width: CGFloat([0, 3, 5, 3, 0, -3, -5, -3][minute % 8]), height: CGFloat([0, 2, 4, 2, 0, -2, -4, -2][(minute / 3) % 8])) : .zero
                ZStack {
                    DeskBackdropView(c: c)
                    ZStack {
                        // Only the page you see, and the one being pulled in.
                        ForEach(visible(page, pages.count), id: \.offset) { place in
                            DeskLookView(c: c, look: place.offset == 0 ? (state.trying ?? pages[place.index]) : pages[place.index], now: time.date)
                                .offset(x: (CGFloat(place.offset) + state.drag) * geo.size.width)
                                .id(place.offset == 0 ? state.trying?.rawValue ?? "\(place.index)" : "\(place.index)")
                                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: state.turnedVertically * 60)), removal: .opacity.combined(with: .offset(y: -state.turnedVertically * 60))))
                        }
                    }
                    .offset(shift).animation(.easeInOut(duration: 8), value: minute)
                    friend(c, pages[page])
                    if state.controls { controls(c, pages.count, page).transition(.opacity) }
                    if state.hint > 0 { hint(c) }
                }
                .environment(\.colorScheme, .dark)
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 1.2), value: state.night)
        .animation(.easeOut(duration: 0.25), value: state.controls)
    }

    private struct Place { let offset: Int, index: Int }
    private func visible(_ page: Int, _ count: Int) -> [Place] {
        var list = [Place(offset: 0, index: page)]
        if count > 1, state.drag < 0 { list.append(Place(offset: 1, index: (page + 1) % count)) }
        if count > 1, state.drag > 0 { list.append(Place(offset: -1, index: (page + count - 1) % count)) }
        return list
    }

    @ViewBuilder private func friend(_ c: DeskContext, _ look: DeskLook) -> some View {
        let corner = store.s.buddyCorner
        if corner > 0, look.face != .buddy, look.face.board == nil {
            DeskFriend(mood: DeskFriend.mood(jobs, night: state.night), animate: c.animate, tint: state.night ? c.style.text : nil)
                .frame(width: 17 * c.u, height: 17 * c.u).padding(5 * c.u)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: [.bottomLeading, .bottomTrailing, .topLeading, .topTrailing][corner - 1]).allowsHitTesting(false)
        }
    }

    private func controls(_ c: DeskContext, _ count: Int, _ page: Int) -> some View {
        VStack {
            HStack(spacing: 10) {
                Spacer()
                round("gearshape.fill", "Settings") { close(); model.openSettings() }
                round("xmark", "Back to work", close)
            }
            Spacer()
            if count > 1 { HStack(spacing: 8) { ForEach(0..<count, id: \.self) { i in Capsule().fill(.white.opacity(i == page ? 0.95 : 0.35)).frame(width: i == page ? 22 : 7, height: 7) } }.padding(.horizontal, 14).padding(.vertical, 9).background(Capsule().fill(.black.opacity(0.35))) }
        }
        .padding(28)
    }

    private func round(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 38, height: 38).background(Circle().fill(.black.opacity(0.4))).overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.75)) }
            .buttonStyle(PressableStyle()).accessibilityLabel(name)
    }

    private func hint(_ c: DeskContext) -> some View {
        let tips = [("arrow.left.and.right", "Swipe sideways or press ← → for another face"), ("arrow.up.and.down", "Swipe up or down for another look"), ("keyboard", "Press any other key, or click, to get back to work")]
        let tip = tips[min(state.hint, 3) - 1]
        return Label(tip.1, systemImage: tip.0).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 22).padding(.vertical, 13)
            .background(Capsule().fill(.black.opacity(0.55))).overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.75))
            .id(state.hint).transition(.opacity.combined(with: .offset(y: 12))).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 70).allowsHitTesting(false)
    }
}

/// What happened while you were away.
struct MissedCard: View {
    @ObservedObject var jobs: JobCenter
    let list: [DeskJob]
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("While You Were Away").font(.system(size: 15, weight: .bold)); Spacer(); Button(action: done) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 22).background(Circle().fill(.white.opacity(0.14))) }.buttonStyle(.plain) }
            ForEach(list.prefix(6)) { job in
                Button { jobs.open(job); done() } label: {
                    HStack(spacing: 11) {
                        Image(systemName: job.state.symbol).font(.system(size: 16)).foregroundStyle(Color(nsColor: job.state.color)).frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) { Text(job.title).font(.system(size: 13, weight: .semibold)).lineLimit(1); Text(job.state.title + (job.detail.isEmpty ? "" : " · " + job.detail)).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
                        Spacer()
                        Text(job.ended?.formatted(date: .omitted, time: .shortened) ?? "").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.6))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white).padding(18).frame(width: 370).background(GlassSurface(shape: RoundedRectangle(cornerRadius: 24, style: .continuous))).padding(20)
        .environment(\.colorScheme, .dark)
    }
}

/// The break itself.
struct BreakView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var breaks: BreakKeeper
    @ObservedObject var jobs: JobCenter
    let kind: BreakKeeper.Kind
    let until: Date
    let length: Double
    @State private var breathe = false
    @State private var shown = false

    init(model: IslandModel, kind: BreakKeeper.Kind, until: Date, length: Double) {
        self.model = model
        (self.kind, self.until, self.length) = (kind, until, length)
        breaks = model.breaks
        jobs = model.jobs
    }

    var body: some View {
        let s = DeskStore.shared.s, still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let left = max(until.timeIntervalSince(time.date), 0)
            ZStack {
                VisualEffectBackground(material: .fullScreenUI)
                LinearGradient(colors: kind == .eyes ? [Color(hex: "#0C2A33")!, Color(hex: "#123B36")!, Color(hex: "#0A1A22")!] : [Color(hex: "#2C1D3A")!, Color(hex: "#5A2F3F")!, Color(hex: "#1C1428")!], startPoint: .topLeading, endPoint: .bottomTrailing).opacity(0.86)
                VStack(spacing: 30) {
                    ZStack {
                        Circle().fill(.white.opacity(0.07)).frame(width: 250, height: 250).scaleEffect(breathe ? 1.22 : 0.92)
                        Circle().fill(.white.opacity(0.06)).frame(width: 250, height: 250).scaleEffect(breathe ? 1.45 : 0.98)
                        DeskRing(value: left / max(length, 1), color: .white, back: .white.opacity(0.16), line: 7) {
                            VStack(spacing: 2) { Text(left >= 60 ? formatTime(left) : "\(Int(left.rounded(.up)))").font(.system(size: 62, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText(countsDown: true)); Text(breathe ? "Breathe in" : "Breathe out").font(.system(size: 14, weight: .medium)).opacity(0.6) }
                        }
                        .frame(width: 220, height: 220)
                    }
                    VStack(spacing: 8) {
                        Text(s.breakMessage.isEmpty ? (kind == .eyes ? "Rest your eyes" : "Time to stretch") : s.breakMessage).font(.system(size: 34, weight: .bold)).multilineTextAlignment(.center)
                        Text(kind == .eyes ? "Look at something at least six metres away" : ["Stand up and roll your shoulders", "Reach for the ceiling", "Turn your head slowly from side to side", "Walk a few steps"][Int((length - left) / 45) % 4]).font(.system(size: 18, weight: .medium)).opacity(0.7)
                    }
                }
                if s.eyeExercise && kind == .eyes && !still { EyeExercise() }
                if s.buddyInBreak { DeskFriend(mood: kind == .stretch ? .stretching : .asleep, animate: !still).frame(width: 150, height: 150).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(50) }
                VStack {
                    Spacer()
                    HStack(spacing: 14) {
                        ForEach(jobs.jobs.prefix(3)) { job in Label("\(job.title)  \(job.length(at: time.date))", systemImage: job.state.symbol).font(.system(size: 13, weight: .medium)).lineLimit(1).padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(job.state == .needs ? Color(nsColor: job.state.color).opacity(0.6) : .white.opacity(0.1))) }
                    }
                    .padding(.bottom, 60)
                }
                if !s.strict || breaks.isPreview {
                    Button { breaks.skip() } label: { HStack(spacing: 8) { Text("Skip"); Text("esc").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 6).padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.16))) }.font(.system(size: 14, weight: .semibold)).padding(.horizontal, 18).padding(.vertical, 10).background(Capsule().fill(.white.opacity(0.13))) }
                        .buttonStyle(PressableStyle()).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(54)
                }
            }
            .foregroundStyle(.white)
        }
        .ignoresSafeArea().opacity(shown ? 1 : 0).environment(\.colorScheme, .dark)
        .onAppear {
            withAnimation(.easeOut(duration: 0.7)) { shown = true }
            if !still { withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) { breathe = true } }
        }
    }

    /// A dot to follow: out to the corners and back.
    private struct EyeExercise: View {
        var body: some View {
            GeometryReader { geo in
                TimelineView(.animation(minimumInterval: 1.0 / 60)) { time in
                    let t = time.date.timeIntervalSinceReferenceDate * 0.62
                    Circle().fill(.white).frame(width: 20, height: 20).shadow(color: .white, radius: 12).position(x: geo.size.width * (0.5 + 0.42 * sin(t)), y: geo.size.height * (0.5 + 0.36 * sin(t * 2)))
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// Ten seconds' notice, just under the notch.
struct BreakNotice: View {
    @ObservedObject var breaks: BreakKeeper
    let kind: BreakKeeper.Kind
    let at: Date
    @State private var shown = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            HStack(spacing: 12) {
                DeskRing(value: max(at.timeIntervalSince(time.date), 0) / 10, color: .green, back: .white.opacity(0.16), line: 3) { Text("\(max(Int(at.timeIntervalSince(time.date).rounded(.up)), 0))").font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit() }.frame(width: 32, height: 32)
                Text(kind == .eyes ? "Eye break" : "Stretch break").font(.system(size: 13.5, weight: .semibold))
                if breaks.canPostpone { button("+1m") { breaks.postpone(1) }; button("+5m") { breaks.postpone(5) } }
                if !DeskStore.shared.s.strict { button("Skip") { breaks.skip() } }
            }
            .foregroundStyle(.white).padding(.leading, 10).padding(.trailing, 12).padding(.vertical, 8)
            .background(GlassSurface(shape: Capsule())).shadow(color: .black.opacity(0.3), radius: 14, y: 6)
        }
        .fixedSize().padding(20).offset(y: shown ? 0 : -46).opacity(shown ? 1 : 0).environment(\.colorScheme, .dark)
        .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) { shown = true } }
    }

    private func button(_ title: String, _ act: @escaping () -> Void) -> some View { Button(action: act) { Text(title).font(.system(size: 12.5, weight: .semibold)).padding(.horizontal, 11).padding(.vertical, 6).background(Capsule().fill(.white.opacity(0.16))) }.buttonStyle(PressableStyle()) }
}

/// Frost creeping in from the edges while you slouch or forget to blink.
struct PostureFrost: View {
    @ObservedObject var posture: PostureWatch
    var body: some View {
        ZStack {
            if let trouble = posture.trouble {
                GeometryReader { geo in
                    ZStack {
                        VisualEffectBackground(material: .fullScreenUI).mask { ZStack { Rectangle(); Ellipse().padding(.horizontal, geo.size.width * 0.02).padding(.vertical, geo.size.height * 0.01).blur(radius: 90).blendMode(.destinationOut) }.compositingGroup() }
                        Label(trouble == .slouch ? "Sit up a little" : "Blink a few times", systemImage: trouble == .slouch ? "figure.seated.side" : "eye").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 11).background(Capsule().fill(.black.opacity(0.6))).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 90)
                    }
                }
                .transition(.opacity)
            }
        }
        .ignoresSafeArea().animation(.easeInOut(duration: 1.4), value: posture.trouble)
    }
}
