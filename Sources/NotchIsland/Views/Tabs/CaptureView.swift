import AppKit
import SwiftUI

/// Screenshots, screen recording, text grabbing, colour picker and recent captures.
struct CaptureView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var capture: ScreenCaptureService
    @ObservedObject var captures: CaptureStore
    @ObservedObject var prefs: Preferences
    let accent: Color

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        capture = model.screenCapture
        captures = model.captures
        self.prefs = prefs
        accent = model.accent
    }

    var body: some View {
        HStack(spacing: 10) {
            screenshotCard
                .frame(width: 214)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(9)
                .islandCard()
                .staggerIn(0)
            recordCard
                .frame(width: 214)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(9)
                .islandCard()
                .staggerIn(1)
            recentCard
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(9)
                .islandCard()
                .staggerIn(2)
        }
    }

    // MARK: Screenshot

    private var screenshotCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                Label("Screenshot", systemImage: "camera.viewfinder")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                Spacer(minLength: 0)
                shotOptions
            }
            HStack(spacing: 6) {
                bigButton("rectangle.dashed", "Area") { afterClosing { capture.screenshot(.selection) } }
                bigButton("macwindow", "Window") { afterClosing { capture.screenshot(.window) } }
                bigButton("display", "Screen") { afterClosing { capture.screenshot(.screen) } }
            }
            HStack(spacing: 4) {
                smallButton("text.viewfinder", "Copy text from the screen (drag over it)") {
                    afterClosing { capture.copyTextFromScreen() }
                }
                smallButton("eyedropper", "Pick a colour from the screen") { afterClosing { capture.pickColor() } }
                smallButton("square.dashed.inset.filled", "Open the macOS screenshot toolbar (⇧⌘5)") {
                    afterClosing { capture.openScreenshotToolbar() }
                }
                Spacer(minLength: 0)
                Text(destinationLabel)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
        }
    }

    private var destinationLabel: String {
        var parts: [String] = []
        if prefs.shotDelay > 0 { parts.append("\(prefs.shotDelay)s") }
        switch prefs.shotDestination {
        case "clipboard": parts.append("Clipboard")
        case "both": parts.append("Save + copy")
        default: parts.append(prefs.shotFormat.uppercased())
        }
        return parts.joined(separator: " · ")
    }

    private var shotOptions: some View {
        Menu {
            Picker("Delay", selection: $prefs.shotDelay) {
                Text("No Delay").tag(0)
                Text("3 Seconds").tag(3)
                Text("5 Seconds").tag(5)
                Text("10 Seconds").tag(10)
            }
            Picker("After Taking", selection: $prefs.shotDestination) {
                Text("Save to Folder").tag("file")
                Text("Copy to Clipboard").tag("clipboard")
                Text("Save and Copy").tag("both")
            }
            Picker("Format", selection: $prefs.shotFormat) {
                ForEach(ScreenCaptureService.formats, id: \.self) { Text($0.uppercased()).tag($0) }
            }
            Divider()
            Toggle("Include the Pointer", isOn: $prefs.shotCursor)
            Toggle("Window Shadow", isOn: $prefs.shotShadow)
            Toggle("Shutter Sound", isOn: $prefs.shotSound)
            Toggle("Add to File Shelf", isOn: $prefs.captureToShelf)
            Toggle("Open After Capturing", isOn: $prefs.captureOpenAfter)
        } label: {
            Image(systemName: "slider.horizontal.3").font(.system(size: 10, weight: .semibold))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Screenshot options")
    }

    // MARK: Recording

    private var recordCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                Label("Record", systemImage: "record.circle")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.red)
                Spacer(minLength: 0)
                if !capture.isRecording {
                    ForEach(ScreenCaptureService.Source.allCases) { source in
                        Button { prefs.recSource = source.rawValue } label: {
                            Image(systemName: source.symbol)
                                .font(.system(size: 10, weight: .semibold))
                                .frame(width: 22, height: 18)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(prefs.recSource == source.rawValue ? Color.red.opacity(0.45) : .white.opacity(0.06))
                                )
                        }
                        .buttonStyle(PressableStyle())
                        .help("Record: \(source.title)")
                    }
                }
            }
            HStack(spacing: 10) {
                Button {
                    if capture.isRecording || capture.isPreparing {
                        capture.toggleRecording()
                    } else {
                        afterClosing { capture.toggleRecording() }
                    }
                } label: {
                    ZStack {
                        Circle().strokeBorder(.white.opacity(0.85), lineWidth: 2.5).frame(width: 42, height: 42)
                        RoundedRectangle(cornerRadius: capture.isRecording ? 4 : 15, style: .continuous)
                            .fill(Color.red)
                            .frame(width: capture.isRecording ? 16 : 30, height: capture.isRecording ? 16 : 30)
                    }
                    .animation(islandSpring, value: capture.isRecording)
                }
                .buttonStyle(PressableStyle())
                .help(capture.isRecording ? "Stop recording" : "Start recording (⌃⌥R)")

                VStack(alignment: .leading, spacing: 2) {
                    if capture.isRecording, let start = capture.recordingStartedAt {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(Self.duration(context.date.timeIntervalSince(start)))
                                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.red)
                        }
                        Text("Click the island's red dot to stop")
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.5))
                    } else {
                        Text(capture.isPreparing ? "Get ready…" : capture.source.title)
                            .font(.system(size: 13, weight: .semibold))
                        Text(sourceHint)
                            .font(.system(size: 9))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 4) {
                toggle("speaker.wave.2.fill", "speaker.slash.fill", $prefs.recSystemAudio, "Record the Mac's sound")
                toggle("mic.fill", "mic.slash.fill", $prefs.screenRecordAudio, "Record the microphone")
                toggle("cursorarrow.click.2", "cursorarrow.click", $prefs.screenRecordClicks, "Highlight clicks")
                toggle("cursorarrow", "cursorarrow.slash", $prefs.recCursor, "Show the pointer")
                Spacer(minLength: 0)
                Menu {
                    Picker("Frame Rate", selection: $prefs.recFPS) {
                        Text("30 fps").tag(30)
                        Text("60 fps").tag(60)
                    }
                    Picker("Format", selection: $prefs.recHEVC) {
                        Text("HEVC (smaller files)").tag(true)
                        Text("H.264 (plays everywhere)").tag(false)
                    }
                    Divider()
                    Toggle("3-Second Countdown", isOn: $prefs.recCountdown)
                    Toggle("Leave NotchIsland Out of the Video", isOn: $prefs.recExcludeIsland)
                    Toggle("Add to File Shelf", isOn: $prefs.captureToShelf)
                    Toggle("Open After Recording", isOn: $prefs.captureOpenAfter)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 11, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Recording options")
            }
            .disabled(capture.isRecording)
            .opacity(capture.isRecording ? 0.4 : 1)
        }
    }

    private var sourceHint: String {
        switch capture.source {
        case .display: return "The screen the pointer is on"
        case .area: return "Drag to choose an area"
        case .window:
            if #available(macOS 15.0, *) { return "Pick a window or app" }
            return "Needs macOS 15 — records the screen"
        }
    }

    // MARK: Recent

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Recent", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer()
                Text("Drag out to share")
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.4))
            }
            if captures.items.isEmpty {
                Text("Your screenshots and recordings appear here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                CaptureStrip(store: model.captures, folder: prefs.photoFolderURL, thumbSize: 46)
            }
            if !prefs.recentColors.isEmpty {
                HStack(spacing: 4) {
                    ForEach(prefs.recentColors, id: \.self) { hex in
                        Button { capture.copyColor(hex) } label: {
                            Circle()
                                .fill(Color(hex: hex) ?? .gray)
                                .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))
                                .frame(width: 14, height: 14)
                        }
                        .buttonStyle(PressableStyle())
                        .help("Copy \(hex)")
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: Pieces

    /// Closes the island first so it isn't in the way of the capture.
    private func afterClosing(_ action: @escaping () -> Void) {
        model.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: action)
    }

    private func bigButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                Text(title).font(.system(size: 10, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(accent.opacity(0.22)))
        }
        .buttonStyle(PressableStyle())
        .help("Screenshot: \(title)")
    }

    private func smallButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(IconButtonStyle(size: 24))
            .help(help)
    }

    private func toggle(_ on: String, _ off: String, _ value: Binding<Bool>, _ help: String) -> some View {
        Button { value.wrappedValue.toggle() } label: {
            Image(systemName: value.wrappedValue ? on : off)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(value.wrappedValue ? Color.white : Color.white.opacity(0.35))
                .frame(width: 24, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(value.wrappedValue ? Color.white.opacity(0.16) : Color.white.opacity(0.04))
                )
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableStyle())
        .help(help + (value.wrappedValue ? " (on)" : " (off)"))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}
