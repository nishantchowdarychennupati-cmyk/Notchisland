import AppKit
import UniformTypeIdentifiers

/// Dragging and copying files out of the island in a form every app accepts.
///
/// Finder is happy with a file's raw contents, but WhatsApp, Slack, Mail, Messages and most other apps
/// only accept a *file URL* on the drag pasteboard. So the file URL goes first, with the contents as a
/// fallback for apps that want data.
enum FileDrag {
    static func provider(for url: URL) -> NSItemProvider {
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
