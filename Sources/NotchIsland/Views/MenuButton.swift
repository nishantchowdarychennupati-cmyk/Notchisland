import AppKit
import SwiftUI

/// One line of a menu.
indirect enum MenuLine {
    case item(String, symbol: String? = nil, isOn: Bool = false, run: () -> Void)
    case menu(String, [MenuLine])
    case title(String)
    case divider

    static func toggle(_ name: String, _ value: Binding<Bool>) -> MenuLine { .item(name, isOn: value.wrappedValue) { value.wrappedValue.toggle() } }

    /// One of several, with a tick beside the one it is now.
    static func choice<T: Equatable>(_ value: Binding<T>, _ options: [(T, String)]) -> [MenuLine] {
        options.map { option in .item(option.1, isOn: option.0 == value.wrappedValue) { value.wrappedValue = option.0 } }
    }
}

/// A button that opens a menu.
///
/// SwiftUI's own menus don't answer the mouse in the island: they want a window that can become key, and the
/// island never takes the keyboard away from the app you're in. This one opens its menu itself.
struct MenuButton<Label: View>: View {
    let lines: () -> [MenuLine]
    @ViewBuilder let label: () -> Label
    @State private var place = MenuPlace()

    var body: some View {
        Button { place.open(lines()) } label: { label() }
            .background(MenuAnchor(place: place))
            .accessibilityHint("Opens a menu")
    }
}

/// One thing out of a list, which stays shut until you click it.
struct ChoiceButton<T: Equatable>: View {
    @Binding var value: T
    let options: [(T, String)]

    var body: some View {
        MenuButton { MenuLine.choice($value, options) } label: {
            HStack(spacing: 5) {
                Text(options.first { $0.0 == value }?.1 ?? "Choose").lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.55)
            }
        }
        .buttonStyle(PillButtonStyle())
    }
}

/// Where a menu opens, and what its lines do.
final class MenuPlace: NSObject {
    fileprivate weak var view: NSView?
    private var runs: [() -> Void] = []

    func open(_ lines: [MenuLine]) {
        // (A moment later, so that the button has come back up.)
        DispatchQueue.main.async { [self] in
            guard let view, view.window != nil else { return }
            runs = []
            let menu = menu(of: lines)
            menu.appearance = NSAppearance(named: .darkAqua)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 5 : -5), in: view)
        }
    }

    private func menu(of lines: [MenuLine]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for line in lines {
            switch line {
            case .divider: menu.addItem(.separator())
            case .title(let name): menu.addItem(.sectionHeader(title: name))
            case .menu(let name, let inner):
                let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
                item.submenu = self.menu(of: inner)
                menu.addItem(item)
            case .item(let name, let symbol, let isOn, let run):
                let item = NSMenuItem(title: name, action: #selector(picked(_:)), keyEquivalent: "")
                item.target = self
                item.tag = runs.count
                item.state = isOn ? .on : .off
                if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
                runs.append(run)
                menu.addItem(item)
            }
        }
        return menu
    }

    @objc private func picked(_ item: NSMenuItem) {
        if runs.indices.contains(item.tag) { runs[item.tag]() }
    }
}

private struct MenuAnchor: NSViewRepresentable {
    let place: MenuPlace

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        place.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { place.view = view }
}
