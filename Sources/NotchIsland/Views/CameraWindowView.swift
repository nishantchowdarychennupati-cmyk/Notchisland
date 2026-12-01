import SwiftUI

/// The floating camera window: a big, resizable preview that stays on top, with the same capture
/// controls. Controls fade away while the pointer is elsewhere.
struct CameraWindowView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var camera: CameraController
    @ObservedObject var prefs: Preferences
    @State private var hovering = true

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        camera = model.camera
        self.prefs = prefs
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if camera.status == .denied || camera.status == .restricted {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.fill").font(.largeTitle)
                        Text("Camera access is off")
                        Button("Open Privacy Settings") { SystemSettingsLink.open("Privacy_Camera") }
                    }
                    .foregroundStyle(.white)
                } else {
                    CameraSurface(camera: camera, prefs: prefs)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if hovering || camera.isRecording || camera.countdown != nil {
                controls
                    .padding(.bottom, 14)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onHover { inside in withAnimation(.easeOut(duration: 0.2)) { hovering = inside } }
        .frame(minWidth: 260, minHeight: 200)
    }

    private var controls: some View {
        HStack(spacing: 14) {
            CameraModePicker(prefs: prefs, camera: camera, accent: model.accent)
            CameraToolbar(prefs: prefs, camera: camera, accent: model.accent, size: 26)
            ShutterButton(camera: camera, mode: prefs.cameraMode, size: 52)
            Menu {
                ForEach(MirrorFilter.allCases) { filter in
                    Button {
                        prefs.mirrorFilter = filter
                    } label: {
                        if prefs.mirrorFilter == filter { Label(filter.title, systemImage: "checkmark") } else { Text(filter.title) }
                    }
                }
                Divider()
                Toggle("Mirror Image", isOn: $prefs.mirrorFlip)
            } label: {
                Image(systemName: "camera.filters")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Filter")
            CaptureStrip(store: model.captures,
                         folder: prefs.cameraMode == .photo ? prefs.photoFolderURL : prefs.videoFolderURL,
                         thumbSize: 34)
                .frame(maxWidth: 160, maxHeight: 34)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(.black.opacity(0.35)))
        .liquidGlass(in: Capsule())
        .foregroundStyle(.white)
    }
}
