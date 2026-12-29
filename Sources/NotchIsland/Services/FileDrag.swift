import AppKit
import UniformTypeIdentifiers

/// Dragging and copying files out of the island in a form every app accepts.
///
/// Finder is happy with a file's raw contents, but WhatsApp, Slack, Mail, Messages and most other apps
/// only accept a *file URL* on the drag pasteboard. So the file URL goes first, with the contents as a
/// fallback for apps that want data.
enum FileDrag {
    /// True while something is being dragged *out* of NotchIsland (so the island doesn't treat it as incoming).
    static var outgoing = false

    static func provider(for url: URL) -> NSItemProvider {
        outgoing = true
        let provider = NSItemProvider(object: url as NSURL)
        provider.suggestedName = url.lastPathComponent
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        provider.registerFileRepresentation(forTypeIdentifier: type.identifier, fileOptions: [], visibility: .all) { completion in
            completion(url, false, nil)
            return nil
        }
        return provider
    }

    /// Puts files on the clipboard so ⌘V pastes them (into WhatsApp, Mail, Finder…).
    static func copy(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
    }
}

import SwiftUI

/// "Drag All": a handle that drags every shelf file out at once (one drag, many files) into any app.
struct DragAllHandle: NSViewRepresentable {
    let urls: [URL]

    final class HandleView: NSView, NSDraggingSource {
        var urls: [URL] = []

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            guard !urls.isEmpty else { return }
            FileDrag.outgoing = true
            let point = convert(event.locationInWindow, from: nil)
            let items: [NSDraggingItem] = urls.enumerated().map { index, url in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                // (A pile shows no more than its first few, and icons that aren't ready take a moment each.)
                let icon = index < 5 ? (FileThumbnail.known(url)?.copy() as? NSImage ?? NSWorkspace.shared.icon(forFile: url.path)) : nil
                icon?.size = NSSize(width: 48, height: 48)
                let offset = CGFloat(min(index, 4)) * 5
                item.setDraggingFrame(NSRect(x: point.x - 24 + offset, y: point.y - 24 - offset, width: 48, height: 48),
                                      contents: icon)
                return item
            }
            let session = beginDraggingSession(with: items, event: event, source: self)
            session.draggingFormation = .pile
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            FileDrag.outgoing = false
        }

        func draggingSession(_ session: NSDraggingSession,
                             sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            .copy
        }
    }

    func makeNSView(context: Context) -> HandleView {
        let view = HandleView()
        view.urls = urls
        return view
    }

    func updateNSView(_ view: HandleView, context: Context) {
        view.urls = urls
    }
}
