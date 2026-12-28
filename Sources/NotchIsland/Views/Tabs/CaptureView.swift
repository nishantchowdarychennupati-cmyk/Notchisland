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
                .frame(width: 216)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(12)
                .islandCard()
                .staggerIn(0)
            recordCard
                .frame(width: 244)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(12)
                .islandCard()
                .staggerIn(1)
            recentCard
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(12)
                .islandCard()
                .staggerIn(2)
        }
    }

    // MARK: Screenshot

    private var screenshotCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                CardTitle("Screenshot", symbol: "camera.viewfinder", color: accent)
                Spacer(minLength: 0)
                shotOptions
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    tile("rectangle.dashed", "Area", "A part of the screen (⌃⌥S)") { capture.screenshot(.selection) }
                    tile("macwindow", "Window", "One window") { capture.screenshot(.window) }
                    tile("display", "Screen", "The whole screen") { capture.screenshot(.screen) }
                }
                GridRow {
                    tile("text.viewfinder", "Text", "Copy text from the screen, or read a QR code: drag over it (⌃⌥T)") { capture.copyTextFromScreen() }
                    tile("eyedropper", "Colour", "Pick a colour from the screen (⌃⌥C)") { capture.pickColor() }
                    tile("pin.fill", "Pin", "A part of the screen that stays there, above everything (⌃⌥⇧S)") { capture.pinArea() }
                }
            }
        }
    }

    private func tile(_ symbol: String, _ name: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button { afterClosing(run) } label: { ControlFace(symbol: symbol, name: name, isOn: false, tint: .white, isSmall: true) }.buttonStyle(TileStyle()).help(help)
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
            Divider()
            Button("macOS Screenshot Toolbar") { afterClosing { capture.openScreenshotToolbar() } }
        } label: { Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).frame(width: 22, height: 18).contentShape(Rectangle()) }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .hint("Screenshot options")
    }

    // MARK: Recording

    private var recordCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                CardTitle("Record", symbol: "record.circle", color: .red)
                Spacer(minLength: 0)
                recordOptions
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
                .hint(capture.isRecording ? "Stop recording" : "Start recording (⌃⌥R)")

                VStack(alignment: .leading, spacing: 2) {
                    if capture.isRecording, let start = capture.recordingStartedAt {
                        TimelineView(.seconds(since: start)) { context in
                            Text(Self.duration(context.date.timeIntervalSince(start)))
                                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.red)
                        }
                        Text("Click the red dot to stop")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                    } else {
                        Text(capture.isPreparing ? "Get ready…" : capture.source.title)
                            .font(.system(size: 13, weight: .semibold))
                        Text(sourceHint)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(ScreenCaptureService.Source.allCases) { source in
                        let isOn = prefs.recSource == source.rawValue
                        Button { withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { prefs.recSource = source.rawValue } } label: {
                            Text(source.title).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize()
                                .foregroundStyle(isOn ? .black : .white.opacity(0.7))
                                .padding(.horizontal, 8).frame(height: 22)
                                .background(Capsule().fill(.white.opacity(isOn ? 0.92 : 0)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(2)
                .background(Capsule().fill(.white.opacity(0.08)))
                Spacer(minLength: 0)
                toggle("speaker.wave.2.fill", "speaker.slash.fill", $prefs.recSystemAudio, "The Mac's sound")
                toggle("mic.fill", "mic.slash.fill", $prefs.screenRecordAudio, "The microphone")
            }
            .disabled(capture.isRecording)
            .opacity(capture.isRecording ? 0.4 : 1)
        }
    }

    private var recordOptions: some View {
        Menu {
            Toggle("Highlight Clicks", isOn: $prefs.screenRecordClicks)
            Toggle("Show the Pointer", isOn: $prefs.recCursor)
            Toggle("3-Second Countdown", isOn: $prefs.recCountdown)
            Toggle("Leave NotchIsland Out of the Video", isOn: $prefs.recExcludeIsland)
            Divider()
            Picker("Frame Rate", selection: $prefs.recFPS) { Text("30 fps").tag(30); Text("60 fps").tag(60) }
            Picker("Format", selection: $prefs.recHEVC) { Text("HEVC (smaller files)").tag(true); Text("H.264 (plays everywhere)").tag(false) }
            Divider()
            Toggle("Add to File Shelf", isOn: $prefs.captureToShelf)
            Toggle("Open After Recording", isOn: $prefs.captureOpenAfter)
        } label: { Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold)).frame(width: 22, height: 18).contentShape(Rectangle()) }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(capture.isRecording)
            .hint("Recording options")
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
                CardTitle("Recent", symbol: "clock.arrow.circlepath", color: .white.opacity(0.8))
                Spacer()
                Text(captures.items.isEmpty ? "" : "Drag out to share")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }
            if captures.items.isEmpty {
                EmptyHint(symbol: "photo.on.rectangle.angled", text: "New captures land here")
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
        .hint(help + (value.wrappedValue ? " (on)" : " (off)"))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}
