import SwiftUI
import UniformTypeIdentifiers

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @State private var wobble = false
    @State private var bloom: Double = 0

    var body: some View {
        let size = model.currentSize
        let flare = model.topRadius
        let shape = NotchShape(topRadius: flare, bottomRadius: model.bottomRadius)
        let glass = prefs.islandStyle.isGlass && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        // Opening has a soft overshoot; closing is quicker and lands without one.
        let card = model.card
        let lyricLines = model.closedLyricLines
        let expanded = model.isOpen || card != nil
        let motion = expanded ? islandSpring : islandCloseSpring
        let open = model.openSize

        ZStack(alignment: .top) {
            IslandBackground(
                shape: shape,
                style: glass ? prefs.islandStyle : .black,
                dim: prefs.glassDim,
                isOpen: expanded,
                notchHeight: model.notchSize.height,
                accent: model.accent,
                dropTargeted: model.isDropTargeted,
                ambient: prefs.ambientLight && !model.reduceEffects ? model.accent : nil,
                ambientStrength: model.media.isPlaying ? 1 : 0.55
            )
            // The shadow sits behind, cut out under the island: a shadow drawn beneath see-through glass
            // shows through it and turns it muddy.
            // It's always in place and only its strength changes: anything inserted while the island opens
            // appears at the final size at once instead of growing along.
            .background {
                if prefs.showShadow {
                    shape.fill(.black)
                        .shadow(color: .black.opacity(glass ? 0.34 : 0.5), radius: 16, y: 8)
                        .mask(OutsideShape(base: shape).fill(style: FillStyle(eoFill: true)))
                        .allowsHitTesting(false)
                        .opacity(expanded ? 1 : 0)
                }
            }

            if model.isOpen || model.compactSide > 0 {
                GlowBorder(shape: shape, style: prefs.glowStyle, accent: model.accent,
                           animate: model.isOpen && !model.reduceEffects, intensity: prefs.glowIntensity)
                    .allowsHitTesting(false)
            }

            if prefs.idleBreathing && !model.isOpen && model.compact == .media && model.animateVisualizer {
                BreathingGlow(shape: shape, color: model.accent, intensity: prefs.glowIntensity)
                    .allowsHitTesting(false)
            }

            // A soft flash of light around the island when an alert arrives.
            if bloom > 0 {
                shape
                    .stroke(model.accent, lineWidth: 2)
                    .blur(radius: 5)
                    .opacity(bloom)
                    .allowsHitTesting(false)
            }

            ZStack(alignment: .top) {
                if model.isOpen {
                    ExpandedView(model: model, prefs: prefs)
                        // Laid out once at its final size; the growing island only reveals it. (It used to
                        // be squeezed into the animating width and re-laid out on every frame.)
                        .frame(width: open.width, height: open.height, alignment: .top)
                        .modifier(GlassLegibility(active: glass && model.tab != .mirror))
                        .transition(.asymmetric(
                            insertion: prefs.contentEntrance.transition.animation(islandSpring.delay(0.04)),
                            removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
                                .animation(.easeOut(duration: 0.14))
                        ))
                } else if let card {
                    AlertCardView(model: model, prefs: prefs, peek: card)
                        .frame(width: model.cardSize.width, height: model.cardSize.height - model.notchSize.height - 6)
                        .padding(.top, model.notchSize.height)
                        .modifier(GlassLegibility(active: glass))
                        .id(card.key)
                        // Unfolds out of the notch, and clears before the island shrinks back.
                        .transition(.asymmetric(
                            insertion: .modifier(active: CardReveal(progress: 1), identity: CardReveal(progress: 0))
                                .animation(islandSpring.delay(0.05)),
                            removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)).animation(.easeOut(duration: 0.13))
                        ))
                } else {
                    VStack(spacing: 0) {
                        CompactView(model: model, prefs: prefs)
                        if let lyricLines {
                            ClosedLyricsView(media: model.media, lines: lyricLines)
                                .frame(width: size.width, height: 22)
                                .transition(.opacity.animation(.easeOut(duration: 0.2)))
                        }
                    }
                        // Waits for the open content to clear, so the two never overlap.
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)),
                            removal: .opacity.animation(.easeOut(duration: 0.08))
                        ))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .frame(width: size.width + 2 * flare)
            // Clip to the real outline, so nothing pokes out of the rounded corners mid-animation.
            .clipShape(shape)
        }
        .frame(width: size.width + 2 * flare, height: size.height)
        .opacity(model.isVisible ? 1 : 0)
        .contentShape(shape)
        .scaleEffect(x: wobble ? 1.06 : 1, y: wobble ? 0.94 : 1, anchor: .top)
        .onTapGesture {
            if let card = model.card {
                model.activateCard(card)
            } else if case .peek(.notification) = model.compact {
                model.activateNotification()
            } else if !model.isOpen && model.compact == .screenRecording {
                // Like the iPhone's recording pill: click to stop.
                model.screenCapture.stopRecording()
            } else if !model.isOpen {
                model.open()
            }
        }
        .onChange(of: model.peek?.key) { _, key in
            guard key != nil, !model.reduceEffects, !model.isOpen, model.card == nil, key != "volume", key != "brightness",
                  prefs.glowStyle != .off else { return }
            withAnimation(.easeOut(duration: 0.2)) { bloom = 0.9 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                withAnimation(.easeInOut(duration: 1.0)) { bloom = 0 }
            }
        }
        // A quick liquid wobble when an alert arrives.
        .onChange(of: model.peek?.key) { _, key in
            guard key != nil, prefs.alertWobble, !model.reduceEffects, !model.isOpen, model.card == nil,
                  key != "volume", key != "brightness" else { return }
            withAnimation(.spring(response: 0.16, dampingFraction: 0.5)) { wobble = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.32)) { wobble = false }
            }
        }
        .onDrop(of: ShelfStore.acceptedTypes, isTargeted: $model.isDropTargeted) { providers in
            model.handleDrop(providers)
        }
        // Right-click the notch for quick options.
        .contextMenu {
            if model.activities.count > 1 {
                Menu("Show Activity") {
                    ForEach(model.activities, id: \.key) { activity in
                        Button {
                            model.chooseActivity(activity)
                        } label: {
                            if activity == model.primaryActivity {
                                Label(activity.title, systemImage: "checkmark")
                            } else {
                                Label(activity.title, systemImage: activity.symbol)
                            }
                        }
                    }
                }
                Divider()
            }
            Button("Settings…") { model.openSettings() }
            Menu("Open in Window") {
                ForEach(prefs.enabledTabs) { tab in
                    Button(tab.title) { model.openModuleWindow(tab) }
                }
            }
            Divider()
            Toggle("Show in Screenshots & Recordings", isOn: Binding(
                get: { !prefs.hideFromCapture }, set: { prefs.hideFromCapture = !$0 }))
            Toggle("Keep Menu Bar Items Usable", isOn: $prefs.menuBarFriendly)
            Toggle("Incognito (pause clipboard & tracking)", isOn: $prefs.incognito)
            Menu(model.keepAwake.isOn ? "Keep Awake: On" : "Keep Mac Awake") {
                if model.keepAwake.isOn {
                    Button("Turn Off") { model.keepAwake.stop() }
                    Divider()
                }
                Button("Until I Turn It Off") { model.keepAwake.start() }
                Button("For 30 Minutes") { model.keepAwake.start(minutes: 30) }
                Button("For 1 Hour") { model.keepAwake.start(minutes: 60) }
                Button("For 2 Hours") { model.keepAwake.start(minutes: 120) }
            }
            Menu("Capture") {
                Button("Screenshot of an Area") { model.screenCapture.screenshot(.selection) }
                Button("Screenshot of a Window") { model.screenCapture.screenshot(.window) }
                Button(model.screenCapture.isRecording ? "Stop Recording" : "Record the Screen") {
                    model.screenCapture.toggleRecording()
                }
                Button("Copy Text from the Screen") { model.screenCapture.copyTextFromScreen() }
                Button("Pick a Colour") { model.screenCapture.pickColor() }
            }
            Divider()
            Button("Hide the Island") { prefs.islandEnabled = false }
        }
        // (Added after the island's hit area so the bubble is clickable.)
        // A second live activity sits in its own little bubble beside the island (click it to swap).
        .overlay(alignment: .topTrailing) {
            if let second = model.secondaryActivity {
                ActivityBubble(model: model, prefs: prefs, activity: second)
                    .offset(x: model.notchSize.height + 6)
                    .transition(.scale(scale: 0.3, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(islandSpring, value: model.secondaryActivity?.key)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .fontDesign(prefs.roundedFont ? .rounded : .default)
        .environment(\.colorScheme, .dark)
        .environment(\.onGlass, glass)
        .animation(motion, value: size)
        .animation(motion, value: model.isOpen)
        .animation(motion, value: model.compact.key)
        .animation(motion, value: card?.key)
    }
}

/// Card content sharpens and settles downwards as it comes out of the notch.
struct CardReveal: ViewModifier, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = max(progress, 0)
        content
            .blur(radius: 8 * min(p, 1))
            .opacity(1 - min(p, 1))
            .scaleEffect(1 - 0.12 * p, anchor: .top)
            .offset(y: -14 * p)
    }
}

/// Everything around the island: used to keep its shadow from showing through the glass.
struct OutsideShape: Shape {
    var base: NotchShape

    var animatableData: NotchShape.AnimatableData {
        get { base.animatableData }
        set { base.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path(rect.insetBy(dx: -70, dy: -70))
        p.addPath(base.path(in: rect))
        return p
    }
}

/// A tight, soft shadow behind text and icons, so white content stays readable on clear glass.
struct GlassLegibility: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content.shadow(color: .black.opacity(active ? 0.4 : 0), radius: active ? 2 : 0, y: active ? 0.5 : 0)
    }
}

/// Solid notch black, or Liquid Glass that flows out of the notch as the island opens.
struct IslandBackground: View {
    let shape: NotchShape
    let style: IslandStyle
    /// Darkening behind the content on glass (0 = perfectly clear).
    var dim: Double = 0.32
    let isOpen: Bool
    let notchHeight: CGFloat
    let accent: Color
    let dropTargeted: Bool
    /// Soft light from the artwork's colour, rising from the bottom edge of the open island.
    var ambient: Color? = nil
    var ambientStrength: Double = 1

    var body: some View {
        let glassy = style.isGlass && isOpen
        ZStack {
            if style.isGlass {
                ZStack {
                    Color.clear.liquidGlass(in: shape, clear: style == .clear)
                    shape.fill(.black.opacity(dim))
                    // The camera housing melts into the glass, and menu bar items behind the header fade out.
                    // An overlay, so it can never make the closed island taller than the notch.
                    Color.clear.overlay(alignment: .top) {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.78), location: 0),
                            .init(color: .black.opacity(0.5), location: 0.5),
                            .init(color: .black.opacity(0.16), location: 0.82),
                            .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                        .frame(height: notchHeight * 1.7)
                    }
                    .clipShape(shape)
                }
                // The glass is always there under the black, so it grows and shrinks with the outline. If it
                // were added on opening it would jump straight to the full size ahead of everything else.
            }

            shape.fill(Color.black)
                // Only the fade uses this timing; the outline keeps following the island's spring.
                .animation(.easeOut(duration: glassy ? 0.28 : 0.18)) { $0.opacity(glassy ? 0 : 1) }

            if isOpen && !style.isGlass {
                // A whisper of lift towards the bottom so the surface doesn't look flat.
                shape.fill(LinearGradient(colors: [.clear, .white.opacity(0.035)], startPoint: .top, endPoint: .bottom))
                    .transition(.opacity)
            }

            if let ambient {
                shape
                    .fill(EllipticalGradient(colors: [ambient.opacity(0.2 * ambientStrength), ambient.opacity(0.05 * ambientStrength), .clear],
                                             center: .bottom, startRadiusFraction: 0, endRadiusFraction: 0.8))
                    .opacity(isOpen ? 1 : 0)
                    .animation(.easeInOut(duration: 0.8), value: ambientStrength)
                    .animation(.easeInOut(duration: 0.8), value: ambient)
            }

            // Rim light: a hairline that catches the light along the sides and bottom edge.
            shape
                .stroke(LinearGradient(colors: [.clear, .white.opacity(style.isGlass ? 0.12 : 0.05), .white.opacity(style.isGlass ? 0.3 : 0.13)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .opacity(isOpen ? 1 : 0)

            if dropTargeted {
                shape
                    .stroke(accent, lineWidth: 2)
                    .shadow(color: accent.opacity(0.6), radius: 8)
            }
        }
    }
}

// MARK: - Closed state

struct CompactView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    var body: some View {
        let side = model.compactSide
        let content = model.compact
        let grow: CGFloat = model.isHovering && prefs.hoverGrow ? 7 : 0

        HStack(spacing: 0) {
            leading(content)
                .frame(width: side + grow)
                .id(content.key + "-l")
                .transition(.blurReplace.combined(with: .scale(0.6)))
            Color.clear.frame(width: model.notchSize.width)
            trailing(content)
                .frame(width: side + grow)
                .id(content.key + "-r")
                .transition(.blurReplace.combined(with: .scale(0.6)))
        }
        .frame(height: model.notchSize.height)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white)
    }

    private var bounce: Bool { prefs.alertBounce && !model.reduceEffects }

    @ViewBuilder func leading(_ content: CompactContent) -> some View {
        switch content {
        case .none:
            EmptyView()
        case .peek(let peek):
            peekLeading(peek)
        case .cameraRecording:
            Image(systemName: "record.circle")
                .foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: !model.reduceEffects)
        case .screenRecording:
            Image(systemName: "record.circle.fill")
                .foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: !model.reduceEffects)
        case .recording:
            Image(systemName: "mic.fill")
                .foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: !model.reduceEffects)
        case .micLive:
            Image(systemName: model.mic.isMuted ? "mic.slash.fill" : "mic.fill")
                .foregroundStyle(model.mic.isMuted ? Color.red : Color.orange)
        case .agent:
            Image(systemName: "sparkles")
                .foregroundStyle(Color(red: 0.85, green: 0.47, blue: 0.34))
                .symbolEffect(.pulse, isActive: !model.reduceEffects)
        case .eventSoon:
            Image(systemName: "calendar.badge.clock").foregroundStyle(.red)
        case .download:
            ZStack {
                Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: model.downloads.overallFraction ?? 0)
                    .stroke(model.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold))
            }
            .frame(width: 18, height: 18)
        case .sports:
            if let game = model.live.game {
                Text("\(game.away.abbreviation) \(game.away.score)").monospacedDigit().lineLimit(1)
            }
        case .weather:
            if let now = model.weather.current {
                Image(systemName: WeatherService.symbol(code: now.code, isDay: now.isDay))
                    .symbolRenderingMode(.multicolor)
            }
        case .timer:
            Image(systemName: model.timer.isPaused ? "pause.circle.fill" : (model.timer.kind.isPomodoro ? "brain.head.profile" : "timer"))
                .foregroundStyle(model.timer.kind.isBreak ? Color.green : Color.orange)
        case .stopwatch:
            Image(systemName: "stopwatch").foregroundStyle(.orange)
        case .media:
            if prefs.compactArtwork {
                ArtworkView(image: model.media.artwork, cornerRadius: 6, accent: model.accent,
                            spinning: prefs.artworkSpin && model.animateVisualizer)
                    .frame(width: 22, height: 22)
                    .scaleEffect(model.media.isPlaying ? 1 : 0.85)
            } else {
                Image(systemName: "music.note").foregroundStyle(model.accent)
            }
        case .shelf:
            Image(systemName: "tray.full.fill").foregroundStyle(.white.opacity(0.8))
        }
    }

    @ViewBuilder private func peekLeading(_ peek: Peek) -> some View {
        switch peek {
        case .charging:
            Image(systemName: "bolt.fill").foregroundStyle(.green)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .lowBattery:
            Image(systemName: "battery.25").foregroundStyle(.red)
        case .timerDone:
            Image(systemName: "bell.fill").foregroundStyle(.orange)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .pomodoro:
            Image(systemName: "brain.head.profile").foregroundStyle(.orange)
        case .event:
            Image(systemName: "calendar").foregroundStyle(.red)
        case .shelfAdded:
            Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(model.accent)
        case .volume(let v, let muted):
            Image(systemName: Self.volumeSymbol(v, muted: muted))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 22)
        case .brightness(let v):
            Image(systemName: v < 0.5 ? "sun.min.fill" : "sun.max.fill")
                .contentTransition(.symbolEffect(.replace))
        case .device(_, let symbol):
            Image(systemName: symbol).foregroundStyle(.white)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .track:
            ArtworkView(image: model.media.artwork, cornerRadius: 6, accent: model.accent)
                .frame(width: 22, height: 22)
        case .shortcut(_, let ok):
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(ok ? Color.green : Color.red)
        case .copied:
            Image(systemName: "doc.on.clipboard.fill").foregroundStyle(model.accent)
        case .captured(let video):
            Image(systemName: video ? "video.fill" : "camera.fill").foregroundStyle(model.accent)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .notification:
            Image(systemName: "bell.badge.fill").foregroundStyle(model.accent)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .focus(let on, _):
            Image(systemName: on ? "moon.fill" : "moon").foregroundStyle(.indigo)
        case .downloaded:
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .score:
            Image(systemName: "sportscourt.fill").foregroundStyle(.green)
        case .agent(_, let needsInput):
            Image(systemName: needsInput ? "exclamationmark.bubble.fill" : "checkmark.circle.fill")
                .foregroundStyle(needsInput ? Color.orange : Color.green)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .review:
            Image(systemName: "arrow.triangle.pull").foregroundStyle(.purple)
        case .info(let symbol, _):
            Image(systemName: symbol).foregroundStyle(model.accent)
                .contentTransition(.symbolEffect(.replace))
        }
    }

    @ViewBuilder private func trailing(_ content: CompactContent) -> some View {
        switch content {
        case .none:
            EmptyView()
        case .peek(let peek):
            peekTrailing(peek)
        case .cameraRecording:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(formatTime(context.date.timeIntervalSince(model.camera.recordingStartedAt ?? context.date)))
                    .foregroundStyle(.red)
                    .monospacedDigit()
            }
        case .screenRecording:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(formatTime(context.date.timeIntervalSince(model.screenCapture.recordingStartedAt ?? context.date)))
                    .foregroundStyle(.red)
                    .monospacedDigit()
            }
        case .recording:
            DictationLevelDots(dictation: model.dictation)
        case .micLive:
            Text(model.mic.isMuted ? "Muted" : "Live")
                .foregroundStyle(model.mic.isMuted ? Color.red : Color.orange)
        case .agent:
            Text(model.agents.working.first?.project ?? "Claude")
                .lineLimit(1)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 6)
        case .eventSoon:
            if let next = model.calendar.upcoming.first {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text("in \(max(1, Int(next.startDate.timeIntervalSince(context.date) / 60) + 1))m")
                        .foregroundStyle(.red)
                        .monospacedDigit()
                }
                .help(next.title ?? "Event")
            }
        case .download:
            Text("\(Int(((model.downloads.overallFraction ?? 0) * 100).rounded()))%")
                .monospacedDigit()
                .foregroundStyle(model.accent)
        case .sports:
            if let game = model.live.game {
                Text("\(game.home.score) \(game.home.abbreviation)").monospacedDigit().lineLimit(1)
            }
        case .weather:
            if let now = model.weather.current {
                Text(model.weather.formatted(now.temperature)).monospacedDigit()
            }
        case .timer:
            Text(model.timer.formatted)
                .foregroundStyle(model.timer.kind.isBreak ? Color.green : Color.orange)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
        case .stopwatch:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(formatStopwatch(model.stopwatch.elapsed(at: context.date), hundredths: false))
                    .foregroundStyle(.orange)
                    .monospacedDigit()
            }
        case .media:
            if model.isHovering && prefs.hoverControls && prefs.openMode != .hover {
                // Hovering the closed island turns the visualizer into a play/pause button.
                Button { model.media.playPause() } label: {
                    Image(systemName: model.media.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(model.accent)
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PressableStyle())
                .help(model.media.isPlaying ? "Pause" : "Play")
                .transition(.scale(scale: 0.5).combined(with: .opacity))
            } else {
                AudioVisualizer(style: prefs.visualizer, playing: model.media.isPlaying,
                                animate: model.animateVisualizer, color: model.accent, tap: model.audioTap)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        case .shelf:
            Text("\(model.shelf.items.count)").foregroundStyle(.white.opacity(0.8)).monospacedDigit()
        }
    }

    @ViewBuilder private func peekTrailing(_ peek: Peek) -> some View {
        switch peek {
        case .charging(let level):
            Text("\(level)%").foregroundStyle(.green).monospacedDigit()
        case .lowBattery(let level):
            Text("\(level)%").foregroundStyle(.red).monospacedDigit()
        case .timerDone:
            Text("Done").foregroundStyle(.orange)
        case .pomodoro(let text):
            Text(text).foregroundStyle(.orange).lineLimit(1)
        case .event(_, let minutes):
            Text("in \(minutes)m").foregroundStyle(.red)
        case .shelfAdded(let count):
            Text("+\(count)").foregroundStyle(model.accent)
        case .volume(let v, let muted):
            LevelBar(value: muted ? 0 : Double(v), color: model.accent).padding(.horizontal, 12)
        case .brightness(let v):
            LevelBar(value: Double(v), color: .yellow).padding(.horizontal, 12)
        case .device(let name, _):
            Text(name).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
        case .track(let title, _):
            Text(title).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
        case .shortcut(let name, _):
            Text(name).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
        case .copied:
            Text("Copied").foregroundStyle(model.accent)
        case .captured:
            Text("Saved").foregroundStyle(model.accent)
        case .notification(let title, let body):
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 10, weight: .bold)).lineLimit(1)
                if !body.isEmpty {
                    Text(body).font(.system(size: 9)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        case .focus(let on, let name):
            Text(on ? (name ?? "Focus") : "Focus Off").lineLimit(1).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.indigo).padding(.horizontal, 6)
        case .downloaded:
            Text("Done").foregroundStyle(.green)
        case .score(let text):
            Text(text).lineLimit(1).font(.system(size: 10, weight: .bold)).monospacedDigit().padding(.horizontal, 6)
        case .agent(let project, let needsInput):
            VStack(alignment: .leading, spacing: 0) {
                Text(needsInput ? "Needs you" : "Done").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(needsInput ? Color.orange : Color.green)
                Text(project).font(.system(size: 9)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
        case .info(_, let text):
            Text(text).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
                .contentTransition(.numericText())
        case .review(let title):
            VStack(alignment: .leading, spacing: 0) {
                Text("Review requested").font(.system(size: 10, weight: .bold)).foregroundStyle(.purple)
                Text(title).font(.system(size: 9)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
        }
    }

    static func volumeSymbol(_ v: Float, muted: Bool) -> String {
        if muted || v == 0 { return "speaker.slash.fill" }
        if v < 0.34 { return "speaker.wave.1.fill" }
        if v < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

/// Live microphone level shown while dictating.
struct AudioLevelDots: View {
    let level: Float

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { i in
                Capsule()
                    .fill(Color.red)
                    .frame(width: 2.5, height: 4 + 10 * CGFloat(level) * CGFloat([0.5, 0.8, 1, 0.8, 0.5][i]))
            }
        }
        .frame(height: 14)
        .animation(.easeOut(duration: 0.1), value: level)
    }
}

/// The second live activity, shown as a small circle beside the island like iPhone's split Dynamic Island.
struct ActivityBubble: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let activity: CompactContent
    @State private var hovering = false

    var body: some View {
        let size = model.notchSize.height
        ZStack {
            Circle().fill(Color.black)
            Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.05), .white.opacity(0.16)], startPoint: .top, endPoint: .bottom),
                lineWidth: 0.75
            )
            CompactView(model: model, prefs: prefs)
                .leading(activity)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .scaleEffect(0.85)
        }
        .frame(width: size, height: size)
        // With three or more activities, a small count shows how many more are waiting.
        // (Bottom corner: the top edge of the bubble touches the top of the screen.)
        .overlay(alignment: .bottomTrailing) {
            let extra = model.activities.count - 2
            if extra > 0 {
                Text("+\(extra)")
                    .font(.system(size: 8, weight: .heavy))
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(model.accent))
                    .foregroundStyle(.black)
                    .offset(x: 4, y: 2)
            }
        }
        .scaleEffect(hovering ? 1.12 : 1)
        .contentShape(Circle())
        .onHover { hovering = $0 }
        .onTapGesture {
            // Two activities: swap them. Three or more: step through them all in priority order.
            if model.activities.count > 2 { model.cycleActivity(by: 1) } else { model.chooseActivity(activity) }
        }
        .help("Show this activity in the island (right-click the notch to pick from all \(model.activities.count))")
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
    }
}

/// A module shown in its own resizable, floating window.
struct ModuleWindowView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let tab: IslandTab

    var body: some View {
        ModuleContent(model: model, prefs: prefs, tab: tab)
            .padding(14)
            .padding(.top, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(.white)
            .fontDesign(prefs.roundedFont ? .rounded : .default)
            .background {
                // Windows you type in use frosted glass: easier to read than fully clear.
                Group {
                    if prefs.islandStyle.isGlass && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
                        ZStack {
                            VisualEffectBackground()
                            Color.black.opacity(0.22)
                        }
                    } else {
                        Color.black
                    }
                }
                .ignoresSafeArea()
            }
            .environment(\.colorScheme, .dark)
            .environment(\.onGlass, prefs.islandStyle.isGlass)
            .environment(\.inModuleWindow, true)
    }
}

/// Observes only the dictation service, so the mic level animates without redrawing the whole island.
private struct DictationLevelDots: View {
    @ObservedObject var dictation: DictationService
    var body: some View { AudioLevelDots(level: dictation.level) }
}
