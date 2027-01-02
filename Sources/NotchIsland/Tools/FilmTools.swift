import AVFoundation
import AVKit
import CoreImage
import SwiftUI

/// Goes in on the places you clicked while the screen was recorded, and out again: the film looks as if someone had held the
/// camera.
enum ZoomDesk {
    private static var events: [ZoomPath.Event] = [], place = CGRect.zero, began = Date()
    private static var monitor: Any?, timer: Timer?
    private(set) static var last: (film: URL, events: [ZoomPath.Event])?

    /// `place` is what's being recorded, counted from the top left of the first screen.
    static func begin(_ place: CGRect?) {
        stop()
        guard let place, place.width > 0, place.height > 0 else { return }
        (self.place, began, events) = (place, Date(), [])
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in note(isClick: true) }
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in note(isClick: false) }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    private static func note(isClick: Bool) {
        let mouse = NSEvent.mouseLocation, x = (mouse.x - place.minX) / place.width, y = ((NSScreen.screens.first?.frame.maxY ?? 0) - mouse.y - place.minY) / place.height
        guard (0...1).contains(x), (0...1).contains(y) else { return }
        if !isClick, let last = events.last, abs(last.x - x) + abs(last.y - y) < 0.002 { return }
        // (Three hours are more than enough.)
        guard events.count < 110_000 else { return }
        events.append(.init(at: Date().timeIntervalSince(began), x: x, y: y, isClick: isClick))
    }
    private static func stop() {
        monitor.map(NSEvent.removeMonitor)
        timer?.invalidate()
        (monitor, timer) = (nil, nil)
    }
    static func end(_ film: URL, makes: Bool) {
        stop()
        guard !events.isEmpty else { return }
        last = (film, events)
        events = []
        if makes { make() }
    }

    static func make() {
        guard let (film, events) = last, FileManager.default.fileExists(atPath: film.path) else { return Toolbox.shared.say("plus.magnifyingglass", "Record the screen first") }
        guard events.contains(where: \.isClick) else { return Toolbox.shared.say("plus.magnifyingglass", "Nothing was clicked in that recording") }
        Toolbox.shared.card("zoomed", "plus.magnifyingglass", .purple, "Zooming in on your clicks…", film.lastPathComponent, for: 600)
        Task.detached(priority: .userInitiated) {
            do {
                let asset = AVURLAsset(url: film), length = try await asset.load(.duration).seconds
                guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
                let rate = Double(max(try await track.load(.nominalFrameRate), 24)).rounded(), frames = ZoomPath(events: events, length: length).frames(length: length, rate: rate)
                let scene = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
                    let image = request.sourceImage, size = image.extent.size, frame = frames[min(max(Int(request.compositionTime.seconds * rate), 0), frames.count - 1)]
                    guard frame.zoom > 1.002 else { return request.finish(with: image, context: nil) }
                    // (A film counts from the bottom left.)
                    let wide = size.width / frame.zoom, high = size.height / frame.zoom, x = frame.x * size.width - wide / 2, y = (1 - frame.y) * size.height - high / 2
                    let out = image.transformed(by: CGAffineTransform(translationX: -x, y: -y).concatenating(CGAffineTransform(scaleX: frame.zoom, y: frame.zoom)), highQualityDownsample: false).cropped(to: CGRect(origin: .zero, size: size))
                    request.finish(with: out, context: nil)
                }
                let place = Work().place(for: film, name: film.deletingPathExtension().lastPathComponent + " (zoomed)", ending: "mp4")
                guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { throw CocoaError(.fileWriteUnknown) }
                (export.videoComposition, export.outputURL, export.outputFileType, export.shouldOptimizeForNetworkUse) = (scene, place, .mp4, true)
                await export.export()
                if let error = export.error { throw error }
                Toolbox.shared.card("zoomed", "plus.magnifyingglass", .green, "The zoomed film is ready", place.lastPathComponent, ["Show in Finder"], files: [place], for: 12) { if $0 == 0 { NSWorkspace.shared.activateFileViewerSelecting([place]) } }
            } catch { await MainActor.run { Toolbox.shared.model?.retract("zoomed") }; Ask.sorry("The film couldn’t be zoomed", error) }
        }
    }
}

/// Cuts a film to the part you want, and saves it as a film or a GIF.
enum TrimDesk {
    static func show(_ film: URL? = nil) {
        let chosen = film ?? Toolbox.shared.model?.captures.items.first { $0.isVideo }?.url ?? RenameDesk.ask("Trim", folders: false, many: false).first
        guard let chosen else { return }
        ToolWindow.close("trim")
        ToolWindow.show("trim", chosen.lastPathComponent, NSSize(width: 820, height: 560)) { TrimView(film: chosen) }
    }
}

private struct TrimView: View {
    let film: URL
    @State private var player: AVPlayer?
    @State private var length = 0.0
    @State private var from = 0.0
    @State private var to = 1.0
    @State private var isBusy = false

    private func time(_ t: Double) -> String { String(format: "%d:%04.1f", Int(t) / 60, t.truncatingRemainder(dividingBy: 60)) }

    var body: some View {
        VStack(spacing: 14) {
            VideoPlayer(player: player).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Grid(horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow { Text("From"); Slider(value: Binding(get: { from }, set: { from = min($0, to - 0.2); seek(from) }), in: 0...max(length, 0.3)); Text(time(from)).monospacedDigit() }
                GridRow { Text("To"); Slider(value: Binding(get: { to }, set: { to = max($0, from + 0.2); seek(to) }), in: 0...max(length, 0.3)); Text(time(to)).monospacedDigit() }
            }
            HStack {
                Text("\(time(max(to - from, 0))) long. The original stays as it is.").foregroundStyle(.secondary)
                Spacer()
                if isBusy { ProgressView().controlSize(.small) }
                Button("Save as GIF") { save(gif: true) }.help("Half a minute at most")
                Button("Save as MP4") { save(gif: false) }.buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .disabled(isBusy || length == 0)
        }
        .padding(18)
        .task {
            let asset = AVURLAsset(url: film)
            player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            length = (try? await asset.load(.duration).seconds) ?? 0
            to = length
        }
        .onDisappear { player?.pause() }
    }
    private func seek(_ t: Double) { player?.pause(); player?.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: CMTime(value: 1, timescale: 20), toleranceAfter: CMTime(value: 1, timescale: 20)) }

    private func save(gif: Bool) {
        isBusy = true
        let range = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600), end: CMTime(seconds: to, preferredTimescale: 600)), film = film
        Task.detached(priority: .userInitiated) {
            do {
                let folder = try DocumentTools.temporaryFolder(), name = film.deletingPathExtension().lastPathComponent + " (trimmed)", place = Work().place(for: film, name: name, ending: gif ? "gif" : "mp4")
                defer { try? FileManager.default.removeItem(at: folder) }
                let cut = gif ? folder.appendingPathComponent("cut.mp4") : place
                guard let export = AVAssetExportSession(asset: AVURLAsset(url: film), presetName: AVAssetExportPresetHighestQuality) else { throw CocoaError(.fileWriteUnknown) }
                (export.outputURL, export.outputFileType, export.timeRange) = (cut, .mp4, range)
                await export.export()
                if let error = export.error { throw error }
                if gif { try MovieTools.gif(cut, to: place, work: Work()) }
                Toolbox.shared.card("trimmed", "scissors", .green, "Saved", place.lastPathComponent, ["Show in Finder"], files: [place], for: 10) { if $0 == 0 { NSWorkspace.shared.activateFileViewerSelecting([place]) } }
            } catch { Ask.sorry("It couldn’t be saved", error) }
            await MainActor.run { isBusy = false }
        }
    }
}
