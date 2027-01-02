import AppKit
import SwiftUI

extension Peek {
    /// Alerts with something to say drop down from the notch as a card. Quick feedback (volume,
    /// brightness, "Copied"…) stays beside the notch.
    var isCard: Bool {
        switch self {
        case .track, .device, .charging, .lowBattery, .notification, .event, .timerDone, .pomodoro,
             .downloaded, .agent, .review, .captured, .accessoryLow, .drive, .takeBreak, .morning, .rain, .notice: return true
        default: return false
        }
    }

    /// The same alert in a few words, for the capsule shown while the island is open.
    var summary: (symbol: String, text: String, color: Color) {
        switch self {
        case .charging(let level): return ("bolt.fill", "Charging · \(level)%", .green)
        case .lowBattery(let level): return ("battery.25", "Low battery · \(level)%", .red)
        case .timerDone: return ("timer", "Timer done", .orange)
        case .pomodoro(let text): return ("brain.head.profile", text, .orange)
        case .event(let title, let minutes): return ("calendar", "\(title) · in \(minutes) min", .red)
        case .shelfAdded(let count): return ("tray.and.arrow.down.fill", count == 1 ? "Added to the shelf" : "\(count) files added", .cyan)
        case .volume: return ("speaker.wave.2.fill", "", .white)
        case .brightness: return ("sun.max.fill", "", .white)
        case .device(let name, let symbol): return (symbol, name, .white)
        case .track(let title, let artist): return ("music.note", artist.isEmpty ? title : "\(title) · \(artist)", .pink)
        case .shortcut(let name, let ok): return (ok ? "checkmark.circle.fill" : "xmark.octagon.fill", name, ok ? .green : .red)
        case .copied: return ("doc.on.clipboard.fill", "Copied", .cyan)
        case .captured(let video): return (video ? "video.fill" : "camera.fill", video ? "Recording saved" : "Picture saved", .cyan)
        case .notification(let title, let body): return ("bell.badge.fill", body.isEmpty ? title : "\(title): \(body)", .orange)
        case .focus(let on, let name): return (on ? "moon.fill" : "moon", on ? (name ?? "Focus") : "Focus off", .indigo)
        case .downloaded(let name): return ("arrow.down.circle.fill", name, .green)
        case .score(let text): return ("sportscourt.fill", text, .green)
        case .agent(let project, let needsInput):
            return (needsInput ? "exclamationmark.bubble.fill" : "checkmark.circle.fill",
                    needsInput ? "\(project) needs you" : "\(project) finished", needsInput ? .orange : .green)
        case .review(let title): return ("arrow.triangle.pull", title, .purple)
        case .info(let symbol, let text): return (symbol, text, .cyan)
        case .unlocked: return ("lock.open.fill", "Unlocked", .green)
        case .accessoryLow(let name, let symbol, let level): return (symbol, "\(name) · \(level)%", .red)
        case .drive(let name): return ("externaldrive.fill", "\(name) connected", .blue)
        case .network(let on, let name): return (on ? "wifi" : "wifi.slash", on ? "\(name) connected" : "No internet connection", on ? .green : .orange)
        case .desktop(let index, _): return ("menubar.dock.rectangle", "Desktop \(index)", .white)
        case .takeBreak: return ("eye.fill", "Rest your eyes for 20 seconds", .green)
        case .morning: return ("sun.horizon.fill", "Good morning", .orange)
        case .rain(let minutes): return ("cloud.rain.fill", "Rain in about \(minutes) min", .cyan)
        case .quitting(let hint): return ("power", hint.phase == .quitting ? "Quitting \(hint.name)" : "Hold ⌘Q to quit \(hint.name)", .white)
        case .notice(let notice): return (notice.symbol, notice.isCode && !notice.detail.isEmpty ? "\(notice.title) \(notice.detail)" : notice.short, notice.color)
        }
    }
}

/// An alert while the island is open: a small capsule over the content. Click it to act on it.
struct IslandToast: View {
    @ObservedObject var model: IslandModel
    let peek: Peek

    private var hasButtons: Bool {
        if case .notice(let notice) = peek { return !notice.choices.isEmpty }
        return call != nil
    }

    private var call: NotificationMirror.Banner? {
        guard case .notification(let title, let body) = peek, let banner = model.banner(title: title, body: body), banner.isCall else { return nil }
        return banner
    }

    var body: some View {
        if peek.level != nil || peek.key == "volume" {
            OpenHUD(peek: peek, accent: model.accent, bump: model.hudBump)
        } else {
            let summary = peek.summary
            HStack(spacing: 8) {
                if case .quitting(let hint) = peek {
                    QuitBadge(hint: hint, side: 22)
                } else if case .notice(let notice) = peek, let app = notice.app {
                    AppBadge(app: app, progress: notice.progress, side: 22)
                } else {
                    Image(systemName: summary.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(summary.color)
                        .contentTransition(.symbolEffect(.replace))
                }
                if case .notice(let notice) = peek, notice.isCode {
                    // All of it, before anything can be allowed.
                    VStack(alignment: .leading, spacing: 1) {
                        Text(notice.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(notice.detail).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.85))
                            .lineLimit(3).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: 340, alignment: .leading)
                } else {
                    Text(summary.text)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                }
                // A call can be answered without closing what you have open.
                if let banner = call {
                    ForEach(banner.actions.filter { $0.isAnswer || $0.isDecline }) { action in
                        CallButton(action: action, size: 28) { model.perform(action, on: banner) }
                    }
                }
                if case .notice(let notice) = peek { NoticeButtons(model: model, notice: notice) }
            }
            .padding(.leading, 14)
            .padding(.trailing, hasButtons ? 5 : 14)
            .padding(.vertical, hasButtons ? 5 : 8)
            .frame(maxWidth: hasButtons ? 560 : 440)
            .fixedSize(horizontal: true, vertical: false)
            .background(ToastSurface())
            .foregroundStyle(.white)
            .onTapGesture { model.activateCard(peek) }
        }
    }
}

/// The buttons an alert brought with it.
private struct NoticeButtons: View {
    let model: IslandModel
    let notice: Notice

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(notice.choices.enumerated()), id: \.element.id) { index, choice in
                Button(choice.title) { model.choose(index, in: notice) }
                    .buttonStyle(PillButtonStyle(tint: choice.isMain ? notice.color : .white, prominent: choice.isMain))
            }
        }
        .fixedSize()
    }
}

/// Green to answer, red to decline, like the phone.
private struct CallButton: View {
    let action: NotificationMirror.Action
    let size: CGFloat
    let press: () -> Void

    var body: some View {
        Button(action: press) {
            Image(systemName: action.isAnswer ? "phone.fill" : "phone.down.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .background(Circle().fill(action.isAnswer ? Color.green : Color.red))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .hint(action.title)
        .accessibilityLabel(action.title)
    }
}

struct ToastSurface: View {
    var body: some View {
        // A capsule while it's one line high.
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        shape
            .fill(Color.black.opacity(0.84))
            .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
    }
}

/// An alert under the notch: artwork or icon, a title, a line of detail, and the obvious next step.
struct AlertCardView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let peek: Peek

    var body: some View {
        HStack(spacing: 12) {
            icon
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(notice?.app == nil ? 1 : 0.85)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 12, weight: .medium, design: notice?.isCode == true ? .monospaced : nil))
                        .foregroundStyle(.white.opacity(notice?.isCode == true ? 0.9 : 0.65))
                        .lineLimit(notice?.isCode == true ? 3 : (isNotification || notice != nil || peek == .morning ? 2 : 1))
                        .minimumScaleFactor(notice?.isCode == true ? 0.8 : 1)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(title)
            .transition(.blurReplace)
            trailing
        }
        .padding(.horizontal, 18)
        .animation(islandSpring, value: title)
        .animation(islandSpring, value: detail)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: model.isHovering)
    }

    private var notice: Notice? { if case .notice(let notice) = peek { return notice } else { return nil } }
    private var isNotification: Bool { if case .notification = peek { return true } else { return false } }

    /// The banner this card mirrors.
    private var banner: NotificationMirror.Banner? {
        guard case .notification(let title, let body) = peek else { return nil }
        return model.banner(title: title, body: body)
    }

    // MARK: Words

    private var title: String {
        switch peek {
        case .track(let title, _): return title
        case .device(let name, _): return name
        case .charging: return "Charging"
        case .lowBattery: return "Low Battery"
        case .notification(let title, _): return title
        case .event(let title, _): return title
        case .timerDone: return model.finishedTimer.isEmpty ? "Timer Done" : model.finishedTimer
        case .pomodoro(let text): return text
        case .downloaded(let name): return name
        case .agent(let project, _): return project
        case .review(let title): return title
        case .captured(let video):
            if model.lastCapture?.isScreen == false { return video ? "Video" : "Photo" }
            return video ? "Screen Recording" : "Screenshot"
        case .accessoryLow(let name, _, _): return name
        case .drive(let name): return name
        case .takeBreak: return "Rest Your Eyes"
        case .morning: return "Good Morning"
        case .rain: return "Rain Soon"
        case .notice(let notice): return notice.title
        default: return ""
        }
    }

    private var detail: String {
        switch peek {
        case .track(_, let artist): return artist
        case .device: return batteries.isEmpty ? "Connected" : "Connected · Battery"
        case .charging:
            let watts = model.battery.adapterWatts.map { " · \($0) W" } ?? ""
            guard let minutes = model.battery.minutesRemaining, model.battery.isCharging else { return "Power adapter" + watts }
            return (minutes >= 60 ? "Full in \(minutes / 60)h \(minutes % 60)m" : "Full in \(minutes) min") + watts
        case .lowBattery: return "Plug in soon"
        case .notification(_, let body): return body
        case .event(_, let minutes): return minutes <= 0 ? "Starting now" : "Starts in \(minutes) min"
        case .timerDone: return model.finishedTimer.isEmpty ? "Your timer has finished" : "Time’s up"
        case .pomodoro(let text): return text == "Focus" ? "Your next session has started" : "Nice work. Take a short break"
        case .downloaded: return "Download finished"
        case .agent(let project, let needsInput):
            let name = model.agents.sessions.first { $0.project == project }.map { $0.tool == "Claude Code" ? "Claude" : $0.tool } ?? "Claude"
            return needsInput ? "\(name) needs you" : "\(name) finished"
        case .review: return "Review requested"
        case .captured: return "Drag it anywhere"
        case .accessoryLow: return "Battery low. Charge it soon"
        case .drive(let name):
            guard let free = model.drive(named: name)?.free, free > 0 else { return "Connected" }
            return "\(formatBytes(Double(free))) free"
        case .takeBreak: return "Look at something far away"
        case .morning: return morning
        case .rain(let minutes): return "Starts in about \(minutes) minutes"
        case .notice(let notice): return notice.detail
        default: return ""
        }
    }

    /// "18°, partly cloudy · Stand-up at 9:30"
    private var morning: String {
        var parts: [String] = []
        if let now = model.weather.current {
            parts.append("\(model.weather.formatted(now.temperature)), \(WeatherService.describe(code: now.code).lowercased())")
        }
        let today = model.calendar.upcoming.filter { Calendar.current.isDateInToday($0.start) && $0.start > Date() }
        if let first = today.first {
            parts.append("\(first.title) at \(first.start.formatted(date: .omitted, time: .shortened))" + (today.count > 1 ? " +\(today.count - 1)" : ""))
        } else if model.calendar.hasAccess {
            parts.append("Nothing in your calendar")
        }
        return parts.joined(separator: "\n")
    }

    // MARK: Icon

    @ViewBuilder private var icon: some View {
        switch peek {
        case .track:
            ArtworkView(image: model.media.thumbnail, cornerRadius: 11, accent: model.accent)
        case .device(_, let symbol): badge(symbol, .white)
        case .charging: badge("bolt.fill", .green)
        case .lowBattery: badge("battery.25", .red)
        case .notification:
            // The app's own icon, when the banner says which app it came from.
            if let id = banner?.appID {
                AppIcon(bundleID: id)
            } else {
                badge("bell.badge.fill", model.accent)
            }
        case .captured(let video):
            if let url = model.lastCapture?.url {
                FileThumbnail(url: url, size: 46)
                    .overlay {
                        if video {
                            Image(systemName: "play.circle.fill").font(.system(size: 18))
                                .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.5))
                        }
                    }
                    .onDrag { FileDrag.provider(for: url) }
            } else {
                badge(video ? "video.fill" : "camera.fill", model.accent)
            }
        case .event: badge("calendar", .red)
        case .timerDone: badge("timer", .orange)
        case .pomodoro: badge("brain.head.profile", .orange)
        case .downloaded: badge("arrow.down.circle.fill", .green)
        case .agent(_, let needsInput):
            badge(needsInput ? "exclamationmark.bubble.fill" : "checkmark.circle.fill", needsInput ? .orange : .green)
        case .review: badge("arrow.triangle.pull", .purple)
        case .accessoryLow(_, let symbol, _): badge(symbol, .red)
        case .drive: badge("externaldrive.fill", .blue)
        case .takeBreak: badge("eye.fill", .green)
        case .rain: badge("cloud.rain.fill", .cyan)
        case .notice(let notice):
            if let first = notice.files.first {
                FileThumbnail(url: first, size: 46)
                    .overlay(alignment: .topTrailing) { if notice.files.count > 1 { Text("\(notice.files.count)").font(.system(size: 11, weight: .bold)).monospacedDigit().padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(notice.color)).offset(x: 6, y: -4) } }
                    .overlay(DragAllHandle(urls: notice.files))
                    .help("Drag it anywhere")
            } else if let app = notice.app {
                AppBadge(app: app, progress: notice.progress, isDone: notice.symbol == "checkmark")
            } else { badge(notice.symbol, notice.color) }
        case .morning:
            if let now = model.weather.current {
                Image(systemName: WeatherService.symbol(code: now.code, isDay: now.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 30))
            } else {
                badge("sun.horizon.fill", .orange)
            }
        default: EmptyView()
        }
    }

    private func badge(_ symbol: String, _ color: Color) -> some View {
        CardBadge(symbol: symbol, color: color, bounce: prefs.alertBounce && !model.reduceEffects)
    }

    // MARK: Trailing: status, or the obvious next step

    @ViewBuilder private var trailing: some View {
        switch peek {
        case .track:
            if model.isHovering {
                HStack(spacing: 2) {
                    transport(model.media.skipSymbol(false), model.media.previousTrack)
                    transport(model.media.isPlaying ? "pause.fill" : "play.fill", model.media.playPause)
                    transport(model.media.skipSymbol(true), model.media.nextTrack)
                }
                .transition(.blurReplace)
            } else {
                AudioVisualizer(style: prefs.visualizer, playing: model.media.isPlaying,
                                animate: model.animateVisualizer, color: model.accent, height: 20, tap: model.audioTap)
                    .transition(.blurReplace)
            }
        case .device:
            HStack(spacing: 10) {
                ForEach(batteries, id: \.label) { part in
                    BatteryRing(level: part.level, label: part.label)
                }
            }
        case .charging(let level):
            BatteryPill(level: level, color: .green)
        case .lowBattery(let level):
            BatteryPill(level: level, color: .red)
        case .notification(let title, let body):
            if let code = VerificationCode.find(in: title + " " + body) {
                Button {
                    model.clipboard.copyText(code)
                    model.dismissPeek()
                    model.showPeek(.copied, for: 1.4)
                } label: { Label(code, systemImage: "doc.on.doc").monospacedDigit() }
                .buttonStyle(PillButtonStyle(tint: .green, prominent: true))
                .help("Copy the code")
            } else if let banner, !banner.actions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(banner.actions.prefix(2)) { action in
                        if action.isAnswer || action.isDecline {
                            CallButton(action: action, size: 38) { model.perform(action, on: banner) }
                        } else {
                            Button { model.perform(action, on: banner) } label: {
                                if action.isReply { Label(action.title, systemImage: "mic.fill") } else { Text(action.title) }
                            }
                            .buttonStyle(PillButtonStyle(tint: action.isReply ? .green : .white, prominent: action.isReply))
                            .help(action.isReply ? "Say your reply; you’ll see it before it’s sent" : action.title)
                        }
                    }
                }
                .fixedSize()
            }
        case .event(let title, _):
            if let link = model.calendar.upcoming.first(where: { $0.title == title })?.link {
                Button { Front.open(link); model.dismissPeek() } label: { Label("Join", systemImage: "video.fill") }
                    .buttonStyle(PillButtonStyle(tint: .green, prominent: true))
            }
        case .notice(let notice): NoticeButtons(model: model, notice: notice)
        case .timerDone:
            Button("+5 min") { model.timer.start(minutes: 5, name: model.finishedTimer); model.dismissPeek() }
                .buttonStyle(PillButtonStyle(tint: .orange))
        case .accessoryLow(_, _, let level):
            BatteryPill(level: level, color: .red)
        case .drive(let name):
            if let drive = model.drive(named: name) {
                HStack(spacing: 6) {
                    Button("Open") { Front.open(drive.url); model.dismissPeek() }
                        .buttonStyle(PillButtonStyle())
                    cardButton("eject.fill", "Eject") {
                        SystemWatch.eject(drive.url) { worked in
                            model.dismissPeek()
                            model.showPeek(.info(symbol: worked ? "eject.fill" : "exclamationmark.triangle.fill",
                                                 text: worked ? "Safe to unplug" : "Still in use"), for: 2.6)
                        }
                    }
                }
            }
        case .takeBreak:
            CountdownRing(seconds: 20, color: .systemGreen).frame(width: 34, height: 34)
        case .morning:
            Button("Agenda") { model.dismissPeek(); model.open(tab: .agenda) }
                .buttonStyle(PillButtonStyle())
        case .downloaded:
            if let url = model.lastDownload {
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([url]); model.dismissPeek() }
                    .buttonStyle(PillButtonStyle())
            }
        case .captured(let video):
            if let url = model.lastCapture?.url {
                HStack(spacing: 2) {
                    if FileKind(url) == .photo {
                        cardButton("pencil.tip.crop.circle", "Mark up") {
                            PhotoEditor.open(url, .marks)
                            model.dismissPeek()
                        }
                    }
                    cardButton("doc.on.doc", "Copy") {
                        if video { FileDrag.copy([url]) } else { ScreenCaptureService.copyImage(at: url, includeFile: true) {} }
                        model.dismissPeek()
                        model.showPeek(.copied, for: 1.4)
                    }
                    if !video {
                        cardButton("pin", "Pin it to the screen") {
                            PinBoard.shared.pin(url)
                            model.dismissPeek()
                        }
                    }
                    cardButton("folder", "Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                        model.dismissPeek()
                    }
                    cardButton("trash", "Move to Trash") {
                        NSWorkspace.shared.recycle([url]) { _, _ in
                            DispatchQueue.main.async {
                                model.captures.reload(photoFolder: prefs.photoFolderURL, videoFolder: prefs.videoFolderURL)
                            }
                        }
                        model.dismissPeek()
                    }
                }
            }
        default:
            EmptyView()
        }
    }

    private func cardButton(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(IconButtonStyle(size: 30))
            .hint(help)
    }

    private func transport(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableStyle())
        .hint(playerHint(symbol))
    }

    /// "L 80% · R 75% · Case 60%" → one ring each.
    private var batteries: [(label: String, level: Int)] {
        model.deviceBattery.components(separatedBy: " · ").compactMap { part in
            let words = part.split(separator: " ").map(String.init)
            guard let last = words.last, let level = Int(last.replacingOccurrences(of: "%", with: "")) else { return nil }
            return (words.count > 1 ? words[0] : "", level)
        }
    }
}

/// A tinted icon that springs into place as the card opens.
/// An app's icon on a card. While it's being installed it's a little smaller, with a ring round it that fills up.
struct AppBadge: View {
    let app: URL
    var progress: Installer.Progress?
    var isDone = false
    var side: CGFloat = 46
    @State private var hasLanded = false

    var body: some View {
        AppIcon(path: app.path)
            .frame(width: side, height: side)
            .scaleEffect(progress != nil ? 0.66 : isDone && !hasLanded ? 0.66 : 1)
            .overlay { if let progress { ProgressRing(progress: progress, width: side / 15).transition(.opacity) } }
            .animation(.spring(response: 0.42, dampingFraction: 0.68), value: progress == nil)
            .animation(.spring(response: 0.42, dampingFraction: 0.68), value: hasLanded)
            .onAppear { hasLanded = true }
            .accessibilityHidden(true)
    }

    private struct ProgressRing: View {
        @ObservedObject var progress: Installer.Progress
        let width: CGFloat

        var body: some View {
            ZStack {
                Circle().stroke(.white.opacity(0.18), lineWidth: width)
                Circle().trim(from: 0, to: progress.part).stroke(Color.blue, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
                    .opacity(progress.part > 0 ? 1 : 0)
            }
            .padding(width / 2)
            .animation(.easeOut(duration: 0.25), value: progress.part)
        }
    }
}

private struct CardBadge: View {
    let symbol: String
    let color: Color
    let bounce: Bool
    @State private var shown = false

    var body: some View {
        RoundedRectangle(cornerRadius: 13, style: .continuous)
            .fill(color.opacity(0.2))
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(color)
                    .symbolEffect(.bounce, value: bounce && shown)
            }
            .scaleEffect(shown ? 1 : 0.6)
            .onAppear {
                withAnimation(Motion.move.delay(0.08)) { shown = true }
            }
    }
}

/// AirPods-style battery ring that fills up when it appears.
private struct BatteryRing: View {
    let level: Int
    let label: String
    @State private var shown = false

    var body: some View {
        let color: Color = level <= 20 ? .red : .green
        VStack(spacing: 2) {
            ZStack {
                Circle().stroke(.white.opacity(0.15), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: shown ? CGFloat(level) / 100 : 0)
                    .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(level)").font(.system(size: 10, weight: .bold)).monospacedDigit()
            }
            .frame(width: 30, height: 30)
            if !label.isEmpty {
                Text(label).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.7).delay(0.15)) { shown = true } }
        .transition(.blurReplace)
    }
}

/// Battery level as a filling capsule.
private struct BatteryPill: View {
    let level: Int
    let color: Color
    @State private var shown = false

    var body: some View {
        HStack(spacing: 8) {
            Text("\(level)%").font(.system(size: 15, weight: .bold)).foregroundStyle(color).monospacedDigit()
            Capsule().fill(.white.opacity(0.16))
                .frame(width: 44, height: 18)
                .overlay(alignment: .leading) {
                    Capsule().fill(color)
                        .frame(width: shown ? max(18, 44 * CGFloat(min(max(level, 0), 100)) / 100) : 18)
                }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.7).delay(0.15)) { shown = true } }
    }
}

/// The app that ⌘Q is meant for, in a ring that fills while the keys are held and runs back when they're let go. Once it's
/// full the icon is drawn into the notch.
struct QuitBadge: View {
    let hint: QuitHint
    var side: CGFloat = 24

    var body: some View {
        AppIcon(path: hint.app?.path)
            .frame(width: side - 7, height: side - 7)
            .scaleEffect(hint.phase == .quitting ? 0.3 : 1)
            .blur(radius: hint.phase == .quitting ? 3 : 0)
            .opacity(hint.phase == .quitting ? 0 : 1)
            .overlay {
                Image(systemName: "checkmark").font(.system(size: side * 0.42, weight: .bold)).foregroundStyle(.white)
                    .scaleEffect(hint.phase == .quitting ? 1 : 0.4)
                    .opacity(hint.phase == .quitting ? 1 : 0)
            }
            .animation(Motion.move, value: hint.phase)
            .frame(width: side, height: side)
            .overlay { HoldRing(isFilling: hint.phase != .released, seconds: hint.seconds) }
            .accessibilityElement()
            .accessibilityLabel(hint.phase == .quitting ? "Quitting \(hint.name)" : "Hold Command Q to quit \(hint.name)")
    }
}

/// Fills in the given time and runs back when it's no longer to. The window server draws it.
private struct HoldRing: NSViewRepresentable {
    let isFilling: Bool
    let seconds: Double

    func makeNSView(context: Context) -> RingView { RingView() }
    func updateNSView(_ view: RingView, context: Context) { view.show(isFilling, seconds) }

    final class RingView: NSView {
        private let track = CAShapeLayer(), ring = CAShapeLayer()
        private var isFilling = false

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            for (layer, color) in [(track, NSColor.white.withAlphaComponent(0.18)), (ring, .white)] {
                layer.fillColor = nil
                layer.strokeColor = color.cgColor
                layer.lineWidth = 2.5
                layer.lineCap = .round
                self.layer?.addSublayer(layer)
            }
            ring.strokeEnd = 0
            ring.opacity = 0   // (A round cap would show as a dot at nothing.)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            let radius = min(bounds.width, bounds.height) / 2 - 1.25
            guard radius > 0 else { return }
            let path = CGMutablePath()
            path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: radius, startAngle: .pi / 2, endAngle: -1.5 * .pi, clockwise: true)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            track.path = path
            ring.path = path
            CATransaction.commit()
        }

        func show(_ fill: Bool, _ seconds: Double) {
            guard fill != isFilling else { return }
            isFilling = fill
            let now = ring.presentation()?.strokeEnd ?? ring.strokeEnd, to: CGFloat = fill ? 1 : 0
            let run = CABasicAnimation(keyPath: "strokeEnd")
            run.fromValue = now
            run.toValue = to
            // Filling keeps time with the keys; running back is only a farewell.
            run.duration = fill ? max(seconds * Double(1 - now), 0.01) : 0.3
            run.timingFunction = CAMediaTimingFunction(name: fill ? .linear : .easeOut)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            ring.strokeEnd = to
            ring.opacity = fill ? 1 : 0
            ring.add(run, forKey: "run")
            if !fill {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1
                fade.toValue = 0
                fade.duration = 0.3
                fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
                ring.add(fade, forKey: "fade")
            } else { ring.removeAnimation(forKey: "fade") }
            CATransaction.commit()
        }
    }
}

/// A ring that empties over a number of seconds. The window server animates it, so it takes no work from the app.
struct CountdownRing: NSViewRepresentable {
    let seconds: Double
    let color: NSColor

    func makeNSView(context: Context) -> RingView { RingView(seconds: seconds, color: color) }
    func updateNSView(_ view: RingView, context: Context) {}

    final class RingView: NSView {
        private let track = CAShapeLayer(), ring = CAShapeLayer()
        private let seconds: Double
        private let began = CACurrentMediaTime()

        init(seconds: Double, color: NSColor) {
            self.seconds = seconds
            super.init(frame: .zero)
            wantsLayer = true
            for (layer, stroke) in [(track, NSColor.white.withAlphaComponent(0.15)), (ring, color)] {
                layer.fillColor = nil
                layer.strokeColor = stroke.cgColor
                layer.lineWidth = 4
                layer.lineCap = .round
                self.layer?.addSublayer(layer)
            }
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            let radius = min(bounds.width, bounds.height) / 2 - 2
            guard radius > 0 else { return }
            let path = CGMutablePath()
            path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY), radius: radius, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
            track.path = path
            ring.path = path
            let done = min((CACurrentMediaTime() - began) / seconds, 1)
            ring.removeAllAnimations()
            ring.strokeEnd = 0
            let drain = CABasicAnimation(keyPath: "strokeEnd")
            drain.fromValue = 1 - done
            drain.toValue = 0
            drain.duration = max(seconds * (1 - done), 0.01)
            ring.add(drain, forKey: "drain")
        }
    }
}

/// The line being sung, under the closed notch. (Settings → Music → Live lyrics under the notch.)
struct ClosedLyricsView: View {
    @ObservedObject var media: MediaController
    let lines: [LyricLine]

    var body: some View {
        // Wakes only when the next line is due.
        TimelineView(.explicit(LyricsPanel.lineChanges(lines, media: media))) { context in
            let index = LyricsPanel.index(in: lines, at: media.position(at: context.date) + LyricsPanel.lead)
            let text = index >= 0 && index < lines.count ? lines[index].text : ""
            ZStack {
                Group {
                    if !text.isEmpty, text.count < 38, Preferences.shared.lyricsSweep {
                        SweepLine(text: text, size: 12, weight: .semibold, start: lines[index].time,
                                  duration: SweepLine.length(of: lines[index], until: index + 1 < lines.count ? lines[index + 1] : nil),
                                  media: media, stamp: media.sampledAt, playing: media.isPlaying)
                    } else {
                        Text(text.isEmpty ? "♪" : text)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(text.isEmpty ? 0.4 : 0.92))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .id(index)
                .transition(.push(from: .bottom).combined(with: .opacity))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(.spring(response: 0.42, dampingFraction: 0.88), value: index)
        }
        .padding(.horizontal, 14)
    }
}
