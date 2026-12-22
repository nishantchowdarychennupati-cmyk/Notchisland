import AppKit
import SwiftUI

extension Peek {
    /// Alerts with something to say drop down from the notch as a card. Quick feedback (volume,
    /// brightness, "Copied"…) stays beside the notch.
    var isCard: Bool {
        switch self {
        case .track, .device, .charging, .lowBattery, .notification, .event, .timerDone, .pomodoro,
             .downloaded, .agent, .review: return true
        default: return false
        }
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
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(isNotification ? 2 : 1)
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

    private var isNotification: Bool { if case .notification = peek { return true } else { return false } }

    // MARK: Words

    private var title: String {
        switch peek {
        case .track(let title, _): return title
        case .device(let name, _): return name
        case .charging: return "Charging"
        case .lowBattery: return "Low Battery"
        case .notification(let title, _): return title
        case .event(let title, _): return title
        case .timerDone: return "Timer Done"
        case .pomodoro(let text): return text
        case .downloaded(let name): return name
        case .agent(let project, _): return project
        case .review(let title): return title
        default: return ""
        }
    }

    private var detail: String {
        switch peek {
        case .track(_, let artist): return artist
        case .device: return batteries.isEmpty ? "Connected" : "Connected · Battery"
        case .charging:
            guard let minutes = model.battery.minutesRemaining, model.battery.isCharging else { return "Power adapter connected" }
            return minutes >= 60 ? "Full in \(minutes / 60)h \(minutes % 60)m" : "Full in \(minutes) min"
        case .lowBattery: return "Plug in soon"
        case .notification(_, let body): return body
        case .event(_, let minutes): return minutes <= 0 ? "Starting now" : "Starts in \(minutes) min"
        case .timerDone: return "Your timer has finished"
        case .pomodoro(let text): return text == "Focus" ? "Your next session has started" : "Nice work. Take a short break"
        case .downloaded: return "Download finished"
        case .agent(_, let needsInput): return needsInput ? "Claude needs you" : "Claude finished"
        case .review: return "Review requested"
        default: return ""
        }
    }

    // MARK: Icon

    @ViewBuilder private var icon: some View {
        switch peek {
        case .track:
            ArtworkView(image: model.media.artwork, cornerRadius: 11, accent: model.accent)
        case .device(_, let symbol): badge(symbol, .white)
        case .charging: badge("bolt.fill", .green)
        case .lowBattery: badge("battery.25", .red)
        case .notification: badge("bell.badge.fill", model.accent)
        case .event: badge("calendar", .red)
        case .timerDone: badge("timer", .orange)
        case .pomodoro: badge("brain.head.profile", .orange)
        case .downloaded: badge("arrow.down.circle.fill", .green)
        case .agent(_, let needsInput):
            badge(needsInput ? "exclamationmark.bubble.fill" : "checkmark.circle.fill", needsInput ? .orange : .green)
        case .review: badge("arrow.triangle.pull", .purple)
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
                    transport("backward.fill", model.media.previousTrack)
                    transport(model.media.isPlaying ? "pause.fill" : "play.fill", model.media.playPause)
                    transport("forward.fill", model.media.nextTrack)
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
        case .event(let title, _):
            if let link = model.calendar.upcoming.first(where: { $0.title == title })?.meetingURL {
                Button { NSWorkspace.shared.open(link); model.dismissPeek() } label: { Label("Join", systemImage: "video.fill") }
                    .buttonStyle(PillButtonStyle(tint: .green, prominent: true))
            }
        case .timerDone:
            Button("+5 min") { model.timer.start(minutes: 5); model.dismissPeek() }
                .buttonStyle(PillButtonStyle(tint: .orange))
        case .downloaded:
            if let url = model.lastDownload {
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([url]); model.dismissPeek() }
                    .buttonStyle(PillButtonStyle())
            }
        default:
            EmptyView()
        }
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
                withAnimation(.spring(response: 0.42, dampingFraction: 0.62).delay(0.08)) { shown = true }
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

/// The line being sung, under the closed notch. (Settings → Now Playing → Live lyrics under the notch.)
struct ClosedLyricsView: View {
    let media: MediaController
    let lines: [LyricLine]

    var body: some View {
        // A few checks a second while music plays; the text itself only redraws when the line changes.
        TimelineView(.periodic(from: .now, by: 0.3)) { context in
            let index = LyricsPanel.index(in: lines, at: media.position(at: context.date) + 0.25)
            let text = index >= 0 && index < lines.count ? lines[index].text : ""
            ZStack {
                Text(text.isEmpty ? "♪" : text)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(text.isEmpty ? 0.4 : 0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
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
