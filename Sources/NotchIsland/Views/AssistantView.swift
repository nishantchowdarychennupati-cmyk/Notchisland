import SwiftUI

/// The island listening, thinking and answering. Takes the place of the tab while it does.
struct AssistantView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var assistant: Assistant
    @ObservedObject var ear: DictationService

    init(model: IslandModel) {
        self.model = model
        assistant = model.assistant
        ear = model.assistant.ear
    }

    var body: some View {
        HStack(spacing: 22) {
            Orb(level: assistant.isListening ? CGFloat(ear.level) : 0, busy: assistant.phase == .thinking, resting: assistant.phase == .answered)
                .frame(width: 84, height: 84)
                .contentShape(Circle())
                .onTapGesture { assistant.toggle() }
                .help(assistant.isListening ? "Done talking" : "Speak again")
            ZStack(alignment: .leading) {
                switch assistant.phase {
                case .idle: EmptyView()
                case .listening: listening.transition(.blurReplace)
                case .thinking: thinking.transition(.blurReplace)
                case .answered: if let reply = assistant.reply { answer(reply).transition(.blurReplace) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.4, dampingFraction: 0.86), value: assistant.phase)
        .overlay(alignment: .topTrailing) {
            VStack(spacing: 4) {
                Button { assistant.dismiss() } label: { Image(systemName: "xmark") }
                    .help("Never mind")
                if assistant.isListening && assistant.prompt == nil {
                    Button { model.typeBar.show() } label: { Image(systemName: "keyboard") }
                        .help("Type instead (⌃⌥K)")
                        .transition(.opacity)
                }
            }
            .buttonStyle(IconButtonStyle(size: 24))
        }
        .onHover { inside in
            // Stays while you're reading.
            if assistant.phase == .answered { assistant.keep(for: inside ? 40 : 3) }
        }
    }

    private var listening: some View {
        VStack(alignment: .leading, spacing: 6) {
            if ear.transcript.isEmpty {
                Text(assistant.prompt ?? "What can I do for you?").font(.system(size: 21, weight: .semibold)).lineLimit(2)
                if assistant.prompt == nil { RotatingHints(hints: ["“Timer ten minutes for the pasta”", "“Remind me to call mum at six”", "“Open Safari”", "“What’s 18% of 240?”",
                                      "“Put this window on the left”", "“Turn on dark mode”", "“What time is it in Tokyo?”", "“Stop the music in half an hour”"]) }
            } else {
                Text(ear.transcript)
                    .font(.system(size: 21, weight: .semibold))
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.interpolate)
                    .animation(.easeOut(duration: 0.18), value: ear.transcript)
            }
        }
    }

    private var thinking: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(assistant.subject.isEmpty ? "One moment" : assistant.subject)
                .font(.system(size: 21, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7)
                .foregroundStyle(.white.opacity(0.6))
            Text(assistant.waiting).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.5))
        }
        .modifier(Shimmer())
    }

    private func answer(_ reply: Assistant.Reply) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Label { Text(reply.title).lineLimit(2) } icon: { Image(systemName: reply.symbol).foregroundStyle(reply.color) }
                    .font(.system(size: reply.text.count > 90 ? 14 : 20, weight: .semibold))
                if !reply.text.isEmpty {
                    // Sits in the middle when it fits; a long answer scrolls.
                    ViewThatFits(in: .vertical) {
                        answerText(reply)
                        ScrollView(.vertical, showsIndicators: false) { answerText(reply) }
                    }
                }
            }
            if let title = reply.action {
                Button(title) {
                    assistant.act?()
                    assistant.dismiss()
                }
                .buttonStyle(PillButtonStyle(tint: reply.color == .purple ? .white : reply.color, prominent: true, large: true))
            }
        }
        .padding(.trailing, 30)
    }

    private func answerText(_ reply: Assistant.Reply) -> some View {
        Text(reply.text)
            .font(.system(size: 14))
            .foregroundStyle(.white.opacity(reply.text.count > 90 ? 0.92 : 0.65))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Examples that take turns, so you find out what you can say.
private struct RotatingHints: View {
    let hints: [String]
    @State private var index = Int.random(in: 0..<100)
    private let tick = Timer.publish(every: 2.6, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack(alignment: .leading) {
            Text(hints[index % hints.count])
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .id(index)
                .transition(.push(from: .bottom).combined(with: .opacity))
        }
        .frame(height: 20)
        .clipped()
        .animation(.spring(response: 0.5, dampingFraction: 0.88), value: index)
        .onReceive(tick) { _ in index += 1 }
    }
}

/// A ball of coloured light that swells with your voice, turns while it thinks and settles when it's done.
struct Orb: View {
    let level: CGFloat
    let busy: Bool
    let resting: Bool
    @State private var turn = false
    /// Spins faster while it's thinking.
    @State private var spin = false

    var body: some View {
        let swell = 0.94 + 0.24 * min(level, 1)
        // Four soft lights circling inside a ball of glass.
        ZStack {
            Circle().fill(Color(red: 0.10, green: 0.12, blue: 0.42))
            ForEach(0..<4, id: \.self) { i in
                let colors: [Color] = [.cyan, .purple, .pink, .blue]
                Circle()
                    .fill(colors[i])
                    .frame(width: 34 + level * 8, height: 34 + level * 8)
                    .offset(x: 15)
                    .rotationEffect(.degrees(Double(i) * 90 + (turn ? 360 : 0) * (i.isMultiple(of: 2) ? 1 : -1)))
                    .blur(radius: 11)
            }
            Circle().fill(.white.opacity(0.35 + 0.35 * Double(min(level, 1)))).frame(width: 22, height: 22).blur(radius: 10)
        }
        // Only the lights spin; the glass around them keeps its shine on top.
        .rotationEffect(.degrees(spin ? 360 : 0))
        .animation(spin ? .linear(duration: 1.3).repeatForever(autoreverses: false) : .easeOut(duration: 0.4), value: spin)
        .frame(width: 64, height: 64)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .background(Circle().fill(Color(red: 0.35, green: 0.4, blue: 1)).frame(width: 60, height: 60).blur(radius: 14).opacity(resting ? 0.25 : 0.7))
        .scaleEffect(resting ? 0.8 : swell)
        .saturation(resting ? 0.75 : 1)
        .animation(.easeOut(duration: 0.14), value: level)
        .animation(.spring(response: 0.5, dampingFraction: 0.75), value: resting)
        .animation(.linear(duration: 5).repeatForever(autoreverses: false), value: turn)
        .onAppear { if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { turn = true } }
        .onChange(of: busy, initial: true) { _, busy in spin = busy && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        .accessibilityLabel(resting ? "Speak again" : "Listening")
    }
}

/// Light sweeping across something that's being worked on.
struct Shimmer: ViewModifier {
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .overlay {
                LinearGradient(colors: [.clear, .white.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 130)
                    .offset(x: on ? 340 : -340)
                    .blendMode(.sourceAtop)
                    .allowsHitTesting(false)
            }
            .compositingGroup()
            .animation(.linear(duration: 1.5).repeatForever(autoreverses: false), value: on)
            .onAppear { on = true }
    }
}
