import AVFoundation
import SwiftUI

/// Camera tab: live preview with capture controls. The camera only runs while this tab is open
/// (or the floating camera window, or a recording) and stops as soon as nothing needs it.
struct MirrorView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var camera: CameraController
    @ObservedObject var prefs: Preferences
    let height: CGFloat
    let accent: Color

    init(model: IslandModel, prefs: Preferences, height: CGFloat, accent: Color) {
        self.model = model
        camera = model.camera
        self.prefs = prefs
        self.height = height
        self.accent = accent
    }

    var body: some View {
        Group {
            if camera.status != .authorized {
                PermissionPrompt(symbol: "camera.fill", title: "A mirror in your notch",
                                 message: camera.status == .notDetermined ? "Check yourself before a call, and take photos and videos. The camera only runs while you look."
                                     : "The camera is switched off for NotchIsland in System Settings.",
                                 buttonTitle: camera.status == .notDetermined ? "Allow Access" : "Open Settings") {
                    PermissionCenter.shared.ask(.camera)
                }
            } else if !camera.hasCamera {
                PermissionPrompt(symbol: "video.slash.fill", title: "No camera found",
                                 message: "Connect a camera, use your iPhone with Continuity Camera, or open your MacBook's lid.",
                                 buttonTitle: "Try Again") { camera.reconnect() }
            } else {
                GeometryReader { geo in
                    HStack(spacing: 14) {
                        // Never wider than the space left beside the controls, so nothing gets cut off.
                        MirrorCamera(camera: camera, prefs: prefs, height: model.cameraHeight - 6, accent: accent,
                                     maxWidth: max(geo.size.width - MirrorView.controlsWidth, 80))
                        captureColumn
                        adjustColumn
                        Spacer(minLength: 0)
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
            }
        }
    }

    /// Mode, shutter, recent captures.
    private var captureColumn: some View {
        ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 7) {
            CameraModePicker(prefs: prefs, camera: camera, accent: accent)
            HStack(spacing: 10) {
                ShutterButton(camera: camera, mode: prefs.cameraMode, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Button { model.openCameraWindow() } label: {
                        Label("Pop Out", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(PillButtonStyle())
                    .help("Open a larger floating camera window")
                    sizePresets
                }
            }
            CaptureStrip(store: model.captures,
                         folder: prefs.cameraMode == .photo ? prefs.photoFolderURL : prefs.videoFolderURL,
                         thumbSize: 30)
                .frame(width: 168, height: 30)
            if let error = camera.lastError {
                Text(error).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        }
        .frame(width: 172)
    }

    /// Width of the two control columns plus spacing.
    static let controlsWidth: CGFloat = 172 + 156 + 14 * 3

    private static let sizeLabels = ["S", "M", "L", "XL"]
    private static let sizeValues: [Double] = [130, 180, 250, 340]

    /// S / M / L / XL preview size.
    private var sizePresets: some View {
        HStack(spacing: 2) {
            ForEach(0..<Self.sizeLabels.count, id: \.self) { i in
                Button(Self.sizeLabels[i]) { withAnimation(islandSpring) { prefs.mirrorSize = Self.sizeValues[i] } }
                    .buttonStyle(PillButtonStyle(tint: accent, prominent: abs(prefs.mirrorSize - Self.sizeValues[i]) < 1))
            }
        }
        .help("Preview size")
    }

    /// Tools, shape, filter, zoom, brightness.
    private var adjustColumn: some View {
        ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 7) {
            CameraToolbar(prefs: prefs, camera: camera, accent: accent)
            MirrorControls(prefs: prefs, accent: accent)
            HStack(spacing: 6) {
                Image(systemName: "sun.max").font(.system(size: 10))
                Slider(value: $prefs.mirrorExposure, in: -1.5...1.5)
                    .controlSize(.mini)
                    .frame(width: 96)
                    .help("Brightness")
                Button { prefs.mirrorExposure = 0 } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(IconButtonStyle(size: 18))
                    .opacity(abs(prefs.mirrorExposure) > 0.01 ? 1 : 0)
            }
            .foregroundStyle(.white.opacity(0.7))
            Spacer(minLength: 0)
        }
        }
        .frame(width: 156)
    }
}

/// The camera clipped to the chosen shape, with optional ring light and border.
struct MirrorCamera: View {
    @ObservedObject var camera: CameraController
    @ObservedObject var prefs: Preferences
    let height: CGFloat
    let accent: Color
    var maxWidth: CGFloat = .infinity

    var body: some View {
        let shape = prefs.mirrorShape.shape
        let ringInset: CGFloat = prefs.mirrorRingLight ? 10 * CGFloat(prefs.mirrorRingIntensity) + 4 : 0
        let aspect = prefs.mirrorShape.aspect
        // Fit both the height and the available width, keeping the shape's proportions.
        let h = max(min(height - ringInset * 2, (maxWidth - ringInset * 2) / aspect), 40)
        let w = h * aspect

        ZStack {
            if prefs.mirrorRingLight {
                shape
                    .fill(Color(red: 1, green: 0.97, blue: 0.9).opacity(0.35 + 0.6 * prefs.mirrorRingIntensity))
                    .frame(width: w + ringInset * 2, height: h + ringInset * 2)
                    .shadow(color: .white.opacity(0.8 * prefs.mirrorRingIntensity), radius: 18 * prefs.mirrorRingIntensity)
                    .transition(.scale.combined(with: .opacity))
            }
            CameraSurface(camera: camera, prefs: prefs)
                .frame(width: w, height: h)
                .clipShape(shape)
                .overlay {
                    if prefs.mirrorBorder {
                        shape.stroke(camera.isRecording ? Color.red : accent.opacity(0.9), lineWidth: 2)
                    }
                }
        }
        .frame(width: w + ringInset * 2, height: h + ringInset * 2)
        .animation(islandSpring, value: prefs.mirrorShape)
        .animation(islandSpring, value: prefs.mirrorRingLight)
        .animation(islandSpring, value: prefs.mirrorSize)
    }
}

/// Shape, filter, zoom and ring light.
struct MirrorControls: View {
    @ObservedObject var prefs: Preferences
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 2) {
                ForEach(MirrorShape.allCases) { shape in
                    Button { prefs.mirrorShape = shape } label: {
                        Image(systemName: shape.symbol)
                            .font(.system(size: 10))
                            .foregroundStyle(prefs.mirrorShape == shape ? accent : Color.white.opacity(0.55))
                            .frame(width: 21, height: 20)
                            .background(Capsule().fill(.white.opacity(prefs.mirrorShape == shape ? 0.15 : 0)))
                    }
                    .buttonStyle(.plain)
                    .help(shape.title)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(MirrorFilter.allCases) { filter in
                        Button(filter.title) { prefs.mirrorFilter = filter }
                            .buttonStyle(PillButtonStyle(tint: accent, prominent: prefs.mirrorFilter == filter))
                    }
                }
            }
            .frame(width: 150)

            HStack(spacing: 6) {
                Image(systemName: "plus.magnifyingglass").font(.system(size: 10))
                Slider(value: $prefs.mirrorZoom, in: 1...2)
                    .controlSize(.mini)
                    .frame(width: 80)
                Button { prefs.mirrorRingLight.toggle() } label: {
                    Image(systemName: prefs.mirrorRingLight ? "lightbulb.fill" : "lightbulb")
                        .foregroundStyle(prefs.mirrorRingLight ? Color.yellow : Color.white)
                }
                .buttonStyle(IconButtonStyle(size: 22))
                .help("Ring light")
            }
            .foregroundStyle(.white.opacity(0.7))
        }
        .frame(width: 156, alignment: .leading)
    }
}
