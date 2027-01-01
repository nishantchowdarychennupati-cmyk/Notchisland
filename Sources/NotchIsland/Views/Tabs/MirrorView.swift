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
                                 message: camera.status == .notDetermined ? "Check yourself before a call, and take photos and videos.\nThe camera only runs while you look."
                                     : "The camera is switched off for NotchIsland in System Settings.",
                                 buttonTitle: camera.status == .notDetermined ? "Allow…" : "Open Settings…") {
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
                    HStack(spacing: MirrorView.gap) {
                        // Never wider than the space left beside the controls, so nothing gets cut off.
                        MirrorCamera(camera: camera, prefs: prefs, height: geo.size.height - 6, accent: accent, maxWidth: max(geo.size.width - MirrorView.controls.width * 0.8 - MirrorView.gap, 80))
                        GeometryReader { room in
                            let zoom = min(IslandSize.zoom(room.size, needs: MirrorView.controls), 1.9)
                            ModuleStage(size: CGSize(width: room.size.width / zoom, height: room.size.height / zoom), zoom: zoom) { CameraDesk(model: model, prefs: prefs, camera: camera, accent: accent) }
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
            }
        }
    }

    static let gap: CGFloat = 14
    /// Room the controls want beside the picture, at their normal size.
    static let controls = CGSize(width: 396, height: 168)
    @State private var isLooking = false
    @State private var tries = 0
}

/// Everything about the camera, on one page beside the picture, so you see what each thing does.
struct CameraDesk: View {
    let model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject var camera: CameraController
    let accent: Color
    static let sizes: [(name: String, help: String, height: Double)] = [("S", "Small picture", 150), ("M", "Medium picture", 190), ("L", "Large picture", 270), ("XL", "Huge picture", 380)]
    private var nearest: String { Self.sizes.min { abs($0.height - model.contentHeight) < abs($1.height - model.contentHeight) }!.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                CameraModePicker(prefs: prefs, camera: camera, accent: accent)
                Spacer(minLength: 4)
                HStack(spacing: 2) {
                    Text("Size").font(.system(size: 11, weight: .semibold)).fixedSize().foregroundStyle(.white.opacity(0.6)).padding(.trailing, 3)
                    ForEach(Self.sizes, id: \.name) { size in
                        choice(size.name == nearest, size.help) { model.cameraSize(size.height) } label: { Text(size.name).font(.system(size: 10.5, weight: .bold)) }
                    }
                }
                Spacer(minLength: 4)
                Button("Effects") { model.openEffects() }.buttonStyle(PillButtonStyle()).help("Portrait, Studio Light, Center Stage and backgrounds")
                if camera.devices.count > 1 {
                    MenuButton {
                        camera.devices.map { device in .item(device.localizedName, isOn: device.uniqueID == camera.currentDeviceID) { camera.select(device) } }
                    } label: { Label("Camera", systemImage: "arrow.triangle.2.circlepath.camera") }
                        .buttonStyle(PillButtonStyle())
                        .disabled(camera.isRecording)
                        .help("Which camera")
                }
                Button { model.openCameraWindow() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(IconButtonStyle(size: 24))
                    .hint("A bigger camera window")
            }
            Spacer(minLength: 4)
            HStack(spacing: 12) {
                ShutterButton(camera: camera, mode: prefs.cameraMode, size: 46)
                if let error = camera.lastError {
                    Text(error).font(.system(size: 12)).foregroundStyle(.orange).lineLimit(3)
                    Spacer(minLength: 0)
                } else {
                    CaptureStrip(store: model.captures, folder: prefs.cameraMode == .photo ? prefs.photoFolderURL : prefs.videoFolderURL, thumbSize: 40).frame(height: 40)
                }
                HStack(spacing: 2) {
                    Image(systemName: "timer").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6)).padding(.trailing, 2)
                    ForEach([0, 3, 10], id: \.self) { seconds in
                        choice(prefs.cameraTimer == seconds, seconds == 0 ? "No self-timer" : "Self-timer: \(seconds) seconds") { prefs.cameraTimer = seconds } label: { Text(seconds == 0 ? "Off" : "\(seconds) s").font(.system(size: 10.5, weight: .bold)) }
                    }
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                slider("plus.magnifyingglass", "Zoom", $prefs.mirrorZoom, 1...2)
                slider("sun.max.fill", "Brightness", $prefs.mirrorExposure, -1.5...1.5)
            }
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                ForEach(MirrorShape.allCases) { shape in
                    choice(prefs.mirrorShape == shape, shape.title) { withAnimation(islandSpring) { prefs.mirrorShape = shape } } label: { Image(systemName: shape.symbol).font(.system(size: 12, weight: .semibold)) }
                }
                Spacer(minLength: 6)
                HStack(spacing: 5) {
                    toggle("Ring light", $prefs.mirrorRingLight)
                    toggle("Flash", $prefs.cameraFlash)
                    toggle("Grid", $prefs.mirrorGrid)
                }
            }
            Spacer(minLength: 4)
            // Looks, each with its name. They share the width when there's enough of it.
            ViewThatFits(in: .horizontal) {
                looks(true)
                ScrollView(.horizontal, showsIndicators: false) { looks(false) }
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.92), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
            }
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func looks(_ spread: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(MirrorFilter.allCases) { filter in
                let isOn = prefs.mirrorFilter == filter
                Button { prefs.mirrorFilter = filter } label: { Text(filter.title).lineLimit(1).fixedSize().frame(maxWidth: spread ? .infinity : nil) }
                    .buttonStyle(PillButtonStyle(tint: isOn ? .white : .white.opacity(0.8), prominent: isOn))
            }
        }
    }

    private func choice<L: View>(_ isOn: Bool, _ help: String, _ run: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: run) {
            label().foregroundStyle(isOn ? .black : .white.opacity(0.75)).fixedSize().padding(.horizontal, 5).frame(minWidth: 27).frame(height: 24)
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
            if isMoved {
                Button { withAnimation(islandSpring) { value.wrappedValue = start } } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(IconButtonStyle(size: 20))
                    .hint("Put it back")
            }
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
