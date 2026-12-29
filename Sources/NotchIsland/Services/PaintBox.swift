import CoreImage

/// Core Image keeps its working memory for as long as its context is there, whatever you ask of it: 200 MB after one scene of
/// the lock screen. So there's a context only while there's something to paint, and it's let go a few seconds after the last time.
final class PaintBox {
    private let options: [CIContextOption: Any], lock = NSLock()
    private var context: CIContext?
    private var uses = 0

    init(_ options: [CIContextOption: Any] = [:]) {
        self.options = options.merging([.cacheIntermediates: false]) { own, _ in own }
    }

    /// Ask for it again for each picture, and don't keep it.
    var brush: CIContext {
        lock.lock(); defer { lock.unlock() }
        let made = context ?? CIContext(options: options)
        context = made
        uses += 1
        let use = uses
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 6) { [weak self] in self?.putAway(after: use) }
        return made
    }

    private func putAway(after use: Int) {
        lock.lock()
        let last = use == uses ? context : nil
        if last != nil { context = nil }
        lock.unlock()
        // (Taking it apart takes a moment. Nobody has to wait for that at the lock.)
        withExtendedLifetime(last) {}
    }
}
