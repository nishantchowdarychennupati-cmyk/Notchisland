import Foundation

/// Several things, pasted one after the other: which one is on the clipboard, and which has to be there next.
struct PasteOrder {
    let count: Int
    /// The one on the clipboard.
    private(set) var index = 0
    /// It has been pasted.
    private(set) var isUsed = false

    init(count: Int) { self.count = count }

    /// The one the next ⌘V gives.
    var next: Int { isUsed && index + 1 < count ? index + 1 : index }
    var isDone: Bool { isUsed && index + 1 >= count }

    /// ⌘V is on its way to an app. Says what has to be on the clipboard before it gets there, unless it's there already.
    mutating func press() -> Int? {
        guard isUsed else { isUsed = true; return nil }
        guard index + 1 < count else { return nil }
        index += 1
        return index
    }

    /// Nothing more was pasted for a while. The next one goes there by itself, for whoever pastes with the menu.
    mutating func rest() -> Int? {
        guard isUsed, index + 1 < count else { return nil }
        (index, isUsed) = (index + 1, false)
        return index
    }
}
