import AppKit

/// Finder (and any app) → right-click → Services → "Add to NotchIsland Shelf" / "Add to NotchIsland Basket".
/// Declared under NSServices in Info.plist.
final class FinderServices: NSObject {
    private weak var model: IslandModel?

    init(model: IslandModel) {
        self.model = model
        super.init()
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
    }

    private func files(from pboard: NSPasteboard) -> [URL] {
        (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    @objc func addToShelf(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = files(from: pboard)
        guard let model, !urls.isEmpty else { return }
        model.shelf.add(urls)
        model.showPeek(.info(symbol: "tray.and.arrow.down.fill", text: "Added \(urls.count) to the shelf"), for: 2)
    }

    /// The ring of formats, for what's selected in Finder.
    @objc func convertFiles(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = files(from: pboard)
        guard let model, !urls.isEmpty else { return }
        model.pickFormat(for: urls)
    }

    @objc func addToBasket(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = files(from: pboard)
        guard let model, !urls.isEmpty else { return }
        model.basket.add(urls)
        model.basket.show()
    }
}
