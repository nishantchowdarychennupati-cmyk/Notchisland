import AppKit
import AVFoundation
import SwiftUI

/// The live camera with everything layered on top: grid, countdown, flash, recording badge.
struct CameraSurface: View {
    @ObservedObject var camera: CameraController
    @ObservedObject var prefs: Preferences
    var showsGrid: Bool { prefs.mirrorGrid }
    @State private var flash = false

    var body: some View {
        ZStack {
            Color(white: 0.06)
            CameraPreview(session: camera.session, filter: prefs.mirrorFilter, exposure: prefs.mirrorExposure)
                .scaleEffect(x: (prefs.mirrorFlip ? -1 : 1) * prefs.mirrorZoom, y: prefs.mirrorZoom)
                .opacity(camera.isRunning ? 1 : 0)
            if !camera.isRunning {
                ProgressView().controlSize(.small)
            }
            if showsGrid {
                GridOverlay().allowsHitTesting(false)
            }
            if let count = camera.countdown {
                Text("\(count)")
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 8)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: count)
                    .transition(.scale.combined(with: .opacity))
            }
            if camera.isRecording {
                VStack {
                    RecordingBadge(start: camera.recordingStartedAt)
                        .padding(.top, 8)
                    Spacer()
                }
            }
            if flash {
                Color.white.allowsHitTesting(false).transition(.opacity)
            }
        }
        .clipped()
        .animation(.easeOut(duration: 0.2), value: camera.countdown)
        .onChange(of: camera.flashCount) { _, _ in
            guard prefs.cameraFlash else { return }
            flash = true
            withAnimation(.easeOut(duration: 0.35).delay(0.05)) { flash = false }
        }
    }
}

/// Rule-of-thirds guide.
struct GridOverlay: View {
    var body: some View {
        GeometryReader { geo in
            Path { p in
                for i in 1...2 {
                    let x = geo.size.width * CGFloat(i) / 3
                    let y = geo.size.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: geo.size.height))
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: geo.size.width, y: y))
                }
            }
            .stroke(.white.opacity(0.35), lineWidth: 0.75)
        }
    }
}

/// Red "● 0:12" badge while recording.
struct RecordingBadge: View {
    let start: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 5) {
                Circle().fill(Color.red).frame(width: 7, height: 7)
                Text(formatTime(context.date.timeIntervalSince(start ?? context.date)))
                    .font(.system(size: 11, weight: .bold))
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(.black.opacity(0.55)))
            .foregroundStyle(.white)
        }
    }
}

/// The big shutter: white for photos, red for video (turns into a stop square while recording).
struct ShutterButton: View {
    @ObservedObject var camera: CameraController
    let mode: CameraMode
    var size: CGFloat = 46

    var body: some View {
        Button { camera.shutter() } label: {
            ZStack {
                Circle().strokeBorder(.white, lineWidth: 3)
                if mode == .video {
                    RoundedRectangle(cornerRadius: camera.isRecording ? 5 : size, style: .continuous)
                        .fill(Color.red)
                        .frame(width: camera.isRecording ? size * 0.36 : size * 0.74,
                               height: camera.isRecording ? size * 0.36 : size * 0.74)
                } else {
                    Circle().fill(.white).frame(width: size * 0.74, height: size * 0.74)
                }
                if camera.countdown != nil {
                    Image(systemName: "xmark").font(.system(size: size * 0.3, weight: .bold)).foregroundStyle(.black)
                }
            }
            .frame(width: size, height: size)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: camera.isRecording)
        }
        .buttonStyle(PressableStyle())
        .disabled(!camera.isRunning)
        .help(mode == .photo ? "Take a photo" : (camera.isRecording ? "Stop recording" : "Start recording"))
    }
}

/// Photo / Video switch.
struct CameraModePicker: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var camera: CameraController
    let accent: Color

    var body: some View {
        HStack(spacing: 2) {
            ForEach(CameraMode.allCases) { mode in
                Button { prefs.cameraMode = mode } label: {
                    Text(mode.title)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .foregroundStyle(prefs.cameraMode == mode ? Color.black : Color.white.opacity(0.7))
                        .background(Capsule().fill(prefs.cameraMode == mode ? (mode == .video ? Color.red : Color.white) : Color.clear))
                }
                .buttonStyle(.plain)
                .disabled(camera.isRecording)
            }
        }
        .padding(2)
        .background(Capsule().fill(.white.opacity(0.1)))
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: prefs.cameraMode)
    }
}

/// Self-timer, flash, grid, Video Effects and camera choice.
struct CameraToolbar: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var camera: CameraController
    let accent: Color
    var size: CGFloat = 22

    var body: some View {
        HStack(spacing: 1) {
            Button {
                prefs.cameraTimer = prefs.cameraTimer == 0 ? 3 : (prefs.cameraTimer == 3 ? 10 : 0)
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: "timer").foregroundStyle(prefs.cameraTimer > 0 ? accent : Color.white)
                    if prefs.cameraTimer > 0 {
                        Text("\(prefs.cameraTimer)").font(.system(size: 7, weight: .heavy)).foregroundStyle(accent).offset(x: 4, y: 3)
                    }
                }
            }
            .help("Self-timer: \(prefs.cameraTimer == 0 ? "off" : "\(prefs.cameraTimer) seconds")")

            Button { prefs.cameraFlash.toggle() } label: {
                Image(systemName: prefs.cameraFlash ? "bolt.fill" : "bolt.slash")
                    .foregroundStyle(prefs.cameraFlash ? Color.yellow : Color.white)
            }
            .help("Screen flash when taking a photo")

            Button { prefs.mirrorGrid.toggle() } label: {
                Image(systemName: "squareshape.split.3x3").foregroundStyle(prefs.mirrorGrid ? accent : Color.white)
            }
            .help("Grid")

            Button { camera.showVideoEffects() } label: { Image(systemName: "wand.and.stars") }
                .help("Video Effects: Portrait, Studio Light, Center Stage, backgrounds")

            Menu {
                ForEach(camera.devices, id: \.uniqueID) { device in
                    Button {
                        camera.select(device)
                    } label: {
                        if device.uniqueID == camera.currentDeviceID {
                            Label(device.localizedName, systemImage: "checkmark")
                        } else {
                            Text(device.localizedName)
                        }
                    }
                }
                if camera.devices.isEmpty { Text("No cameras found") }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: size, height: size)
            .help("Choose camera (built-in, iPhone or external)")
            .disabled(camera.isRecording)
        }
        .buttonStyle(IconButtonStyle(size: size))
        .foregroundStyle(.white)
    }
}

/// Strip of recent photos and videos: click to open, drag out, right-click for more.
struct CaptureStrip: View {
    @ObservedObject var store: CaptureStore
    let folder: URL
    var thumbSize: CGFloat = 34

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(store.items) { item in
                    ZStack(alignment: .bottomTrailing) {
                        if let image = store.thumbnails[item.url] {
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            Color.white.opacity(0.1)
                        }
                        if item.isVideo {
                            Image(systemName: "video.fill")
                                .font(.system(size: 7))
                                .padding(2)
                                .background(Circle().fill(.black.opacity(0.6)))
                                .foregroundStyle(.white)
                                .padding(2)
                        }
                    }
                    .frame(width: thumbSize, height: thumbSize)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { NSWorkspace.shared.open(item.url) }
                    .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
                    .contextMenu {
                        Button("Open") { NSWorkspace.shared.open(item.url) }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                        if !item.isVideo {
                            Button("Copy") {
                                if let image = NSImage(contentsOf: item.url) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.writeObjects([image])
                                }
                            }
                        }
                        Divider()
                        Button("Move to Trash") { store.moveToTrash(item) }
                    }
                    .help(item.url.lastPathComponent)
                    .transition(.scale.combined(with: .opacity))
                }
                Button { NSWorkspace.shared.open(folder) } label: {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12))
                        .frame(width: thumbSize, height: thumbSize)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white.opacity(0.08)))
                }
                .buttonStyle(PressableStyle())
                .help("Open the captures folder")
            }
            .animation(islandSpring, value: store.items)
        }
    }
}
