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
                        controls
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
            }
        }
    }

    /// Room the controls want beside the picture.
    static let controlsWidth: CGFloat = 330 + 14
    @State private var isAdjusting = false

    private var controls: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                CameraModePicker(prefs: prefs, camera: camera, accent: accent)
                Spacer(minLength: 4)
                Button { isAdjusting.toggle() } label: { Label("Adjust", systemImage: "slider.horizontal.3") }
                    .buttonStyle(PillButtonStyle())
                    .popover(isPresented: $isAdjusting, arrowEdge: .bottom) { CameraAdjustments(prefs: prefs, camera: camera).environment(\.colorScheme, .dark) }
                    .help("Shape, size, zoom, light and which camera")
                Button { model.openCameraWindow() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(IconButtonStyle(size: 26))
                    .help("A bigger camera window")
            }
            Spacer(minLength: 8)
            HStack(spacing: 14) {
                ShutterButton(camera: camera, mode: prefs.cameraMode, size: 54)
                if let error = camera.lastError {
                    Text(error).font(.system(size: 12)).foregroundStyle(.orange).lineLimit(3)
                } else {
                    CaptureStrip(store: model.captures, folder: prefs.cameraMode == .photo ? prefs.photoFolderURL : prefs.videoFolderURL, thumbSize: 44).frame(height: 44)
                }
            }
            Spacer(minLength: 8)
            // Looks, each with its name.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(MirrorFilter.allCases) { filter in
                        Button(filter.title) { prefs.mirrorFilter = filter }.buttonStyle(PillButtonStyle(tint: prefs.mirrorFilter == filter ? .white : .white.opacity(0.8), prominent: prefs.mirrorFilter == filter))
                    }
                }
            }
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.92), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// Everything about the camera you set once and then leave alone.
struct CameraAdjustments: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var camera: CameraController
    private static let sizes: [(String, Double)] = [("Small", 130), ("Medium", 180), ("Large", 250), ("Huge", 340)]

    var body: some View {
        Form {
            if camera.devices.count > 1 {
                Picker("Camera", selection: Binding(get: { camera.currentDeviceID ?? "" }, set: { id in if let device = camera.devices.first(where: { $0.uniqueID == id }) { camera.select(device) } })) {
                    ForEach(camera.devices, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
                }
                .disabled(camera.isRecording)
            }
            Picker("Size", selection: Binding(get: { Self.sizes.min { abs($0.1 - prefs.mirrorSize) < abs($1.1 - prefs.mirrorSize) }!.1 }, set: { new in withAnimation(islandSpring) { prefs.mirrorSize = new } })) { ForEach(Self.sizes, id: \.1) { Text($0.0).tag($0.1) } }
            Picker("Shape", selection: $prefs.mirrorShape) { ForEach(MirrorShape.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
            Picker("Self-timer", selection: $prefs.cameraTimer) { Text("Off").tag(0); Text("3 seconds").tag(3); Text("10 seconds").tag(10) }
            Slider(value: $prefs.mirrorZoom, in: 1...2) { Text("Zoom") }
            Slider(value: $prefs.mirrorExposure, in: -1.5...1.5) { Text("Brightness") }
            Toggle("Ring light", isOn: $prefs.mirrorRingLight)
            Toggle("Screen flash", isOn: $prefs.cameraFlash)
            Toggle("Grid", isOn: $prefs.mirrorGrid)
            Button("Portrait, Studio Light…") { camera.showVideoEffects() }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 330)
        .fixedSize(horizontal: false, vertical: true)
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
