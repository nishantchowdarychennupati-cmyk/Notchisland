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
                PermissionPrompt(symbol: "video.slash.fill", title: isLooking ? "Looking for a camera…" : tries > 0 ? "Still no camera" : "No camera found",
                                 message: "Connect a camera, use your iPhone with Continuity Camera, or open your MacBook's lid.",
                                 buttonTitle: "Try Again") {
                    // (It takes a moment, and you should see that something happens.)
                    isLooking = true
                    tries += 1
                    camera.reconnect()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { isLooking = false }
                }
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
    @State private var isLooking = false
    @State private var tries = 0

    private var controls: some View {
        ZStack {
            if isAdjusting {
                CameraAdjustments(prefs: prefs, camera: camera) { isAdjusting = false }.transition(.opacity.combined(with: .offset(x: 14)))
            } else { shooting.transition(.opacity.combined(with: .offset(x: -14))) }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: isAdjusting)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var shooting: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                CameraModePicker(prefs: prefs, camera: camera, accent: accent)
                Spacer(minLength: 4)
                Button { isAdjusting = true } label: { Label("Adjust", systemImage: "slider.horizontal.3") }
                    .buttonStyle(PillButtonStyle())
                    .help("Shape, size, zoom, light and which camera")
                Button { model.openCameraWindow() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(IconButtonStyle(size: 26))
                    .hint("A bigger camera window")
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

/// Everything about the camera you set once and then leave alone. It takes the place of the shutter while you're at it, so
/// you see what it does.
struct CameraAdjustments: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var camera: CameraController
    let done: () -> Void
    private static let sizes: [(name: String, help: String, value: Double)] = [("S", "Small", 130), ("M", "Medium", 180), ("L", "Large", 250), ("XL", "Huge", 340)]
    private var size: Double { Self.sizes.map(\.value).min { abs($0 - prefs.mirrorSize) < abs($1 - prefs.mirrorSize) }! }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if camera.devices.count > 1 {
                    ChoiceButton(value: Binding(get: { camera.currentDeviceID ?? "" }, set: { id in if let device = camera.devices.first(where: { $0.uniqueID == id }) { camera.select(device) } }),
                                 options: camera.devices.map { ($0.uniqueID, $0.localizedName) })
                        .disabled(camera.isRecording)
                        .help("Which camera")
                }
                Button("Effects…") { camera.showVideoEffects() }.buttonStyle(PillButtonStyle()).help("Portrait, Studio Light, Center Stage and backgrounds")
                Spacer(minLength: 4)
                Button("Done", action: done).buttonStyle(PillButtonStyle(tint: .white, prominent: true))
            }
            Spacer(minLength: 5)
            HStack(spacing: 3) {
                ForEach(MirrorShape.allCases) { shape in
                    choice(prefs.mirrorShape == shape, shape.title) { withAnimation(islandSpring) { prefs.mirrorShape = shape } } label: { Image(systemName: shape.symbol).font(.system(size: 12, weight: .semibold)) }
                }
                Spacer(minLength: 6)
                ForEach(Self.sizes, id: \.value) { item in
                    choice(size == item.value, item.help) { withAnimation(islandSpring) { prefs.mirrorSize = item.value } } label: { Text(item.name).font(.system(size: 11, weight: .bold)) }
                }
            }
            Spacer(minLength: 5)
            slider("plus.magnifyingglass", "Zoom", $prefs.mirrorZoom, 1...2)
            Spacer(minLength: 4)
            slider("sun.max.fill", "Brightness", $prefs.mirrorExposure, -1.5...1.5)
            Spacer(minLength: 5)
            HStack(spacing: 5) {
                toggle("Ring light", $prefs.mirrorRingLight)
                toggle("Flash", $prefs.cameraFlash)
                toggle("Grid", $prefs.mirrorGrid)
                Spacer(minLength: 0)
                Button(prefs.cameraTimer == 0 ? "No timer" : "\(prefs.cameraTimer) s timer") { prefs.cameraTimer = prefs.cameraTimer == 0 ? 3 : prefs.cameraTimer == 3 ? 10 : 0 }
                    .buttonStyle(PillButtonStyle(tint: prefs.cameraTimer > 0 ? .white : .white.opacity(0.8), prominent: prefs.cameraTimer > 0))
            }
        }
        .padding(.vertical, 3)
    }

    private func choice<L: View>(_ isOn: Bool, _ help: String, _ run: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: run) {
            label().foregroundStyle(isOn ? .black : .white.opacity(0.75)).frame(width: 27, height: 24)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(isOn ? 0.92 : 0.08)))
        }
        .buttonStyle(PressableStyle())
        .hint(help)
    }

    private func toggle(_ name: String, _ value: Binding<Bool>) -> some View {
        Button(name) { withAnimation(islandSpring) { value.wrappedValue.toggle() } }
            .buttonStyle(PillButtonStyle(tint: value.wrappedValue ? .white : .white.opacity(0.8), prominent: value.wrappedValue))
            .accessibilityAddTraits(value.wrappedValue ? .isSelected : [])
    }

    private func slider(_ symbol: String, _ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        let start = range.contains(0) ? 0 : range.lowerBound, length = range.upperBound - range.lowerBound, isMoved = abs(value.wrappedValue - start) > 0.01
        return HStack(spacing: 4) {
            IslandSlider(value: (value.wrappedValue - range.lowerBound) / length, symbol: symbol, height: 22) { value.wrappedValue = range.lowerBound + $0 * length }
                .help(name)
                .accessibilityLabel(name)
            Button { withAnimation(islandSpring) { value.wrappedValue = start } } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(IconButtonStyle(size: 20))
                .hint("Put it back")
                .opacity(isMoved ? 1 : 0)
                .disabled(!isMoved)
        }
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
