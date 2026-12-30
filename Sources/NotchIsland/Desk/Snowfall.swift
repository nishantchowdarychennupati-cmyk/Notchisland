import AppKit
import SwiftUI

/// Snow over the desktop while music plays. It falls behind your windows, settles on their tops, on the Dock and on
/// the record player, and gives way to the pointer. It never covers what's inside a window.
final class Snowfall {
    private struct Ledge { var frame: CGRect; var heights: [CGFloat]; var show: [Bool]; let shape: CAShapeLayer }
    private final class Scene {
        let back: NSPanel, front: NSPanel
        let screen: CGRect
        var ledges: [String: Ledge] = [:]
        init(back: NSPanel, front: NSPanel, screen: CGRect) { (self.back, self.front, self.screen) = (back, front, screen) }
    }

    private let model: IslandModel
    private var scenes: [Scene] = []
    private var timer: Timer?, mouse: Any?
    private static let grain: CGFloat = 7

    init(model: IslandModel) { self.model = model }

    func set(_ on: Bool) {
        guard on != (timer != nil) else { return }
        guard on else {
            timer?.invalidate(); timer = nil
            if let mouse { NSEvent.removeMonitor(mouse) }
            mouse = nil
            let old = scenes
            scenes = []
            NSAnimationContext.runAnimationGroup({ $0.duration = 1.6; old.forEach { $0.back.animator().alphaValue = 0; $0.front.animator().alphaValue = 0 } }, completionHandler: { old.forEach { $0.back.orderOut(nil); $0.front.orderOut(nil) } })
            return
        }
        for screen in NSScreen.screens {
            // (Below the menu bar, so nothing drifts over its items.)
            var frame = screen.frame
            frame.size.height = screen.visibleFrame.maxY - screen.frame.minY
            let back = panel(frame, NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)), front = panel(frame, .floating)
            let snow = NSHostingView(rootView: Precipitation(isSnow: true))
            snow.sizingOptions = []
            snow.frame = CGRect(origin: .zero, size: frame.size)
            back.contentView?.addSubview(snow)
            front.contentView?.wantsLayer = true
            back.alphaValue = 0
            back.orderFrontRegardless(); front.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 1.6; back.animator().alphaValue = 1 }
            scenes.append(Scene(back: back, front: front, screen: frame))
        }
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.settle() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        mouse = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in self?.brush(NSEvent.mouseLocation) }
    }

    private func panel(_ frame: NSRect, _ level: NSWindow.Level) -> NSPanel {
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        (p.isOpaque, p.backgroundColor, p.hasShadow, p.level, p.ignoresMouseEvents, p.isReleasedWhenClosed, p.hidesOnDeactivate) = (false, .clear, false, level, true, false, false)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        p.contentView = NSView(frame: NSRect(origin: .zero, size: frame.size))
        return p
    }

    /// The tops of things, in screen coordinates from the bottom left, frontmost first.
    private func surfaces() -> [(id: String, frame: CGRect)] {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        var list: [(String, CGRect)] = []
        for info in (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? [] {
            guard (info[kCGWindowLayer as String] as? Int) == 0, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.5, let id = info[kCGWindowNumber as String] as? Int,
                  let b = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), b.width > 120, b.height > 60 else { continue }
            list.append(("\(id)", CGRect(x: b.minX, y: top - b.maxY, width: b.width, height: b.height)))
        }
        if let dock = dockFrame(top) { list.append(("dock", dock)) }
        // The sleeve and the turntable in the room.
        let prefs = model.prefs
        if prefs.desktopBackground, prefs.lockBackground == .vinyl, (prefs.recordScene != .turntable || prefs.sceneSeeThrough), let screen = NSScreen.screens.first {
            let r = RecordRoom.place(screen.frame.size, zoom: prefs.sceneSeeThrough ? 1.5 * prefs.sceneSize : prefs.sceneFraming.zoom, fits: prefs.sceneSeeThrough, scene: prefs.sceneSeeThrough ? "cut" : prefs.recordScene.file), q = RoomPlan.of(prefs.sceneSeeThrough ? "cut" : prefs.recordScene.file).sleeve
            func y(_ v: CGFloat) -> CGFloat { screen.frame.maxY - (r.minY + v * r.height) }
            list.append(("sleeve", CGRect(x: screen.frame.minX + r.minX + q[0].x * r.width, y: y(q[3].y), width: (q[1].x - q[0].x) * r.width, height: (q[3].y - (q[0].y + q[1].y) / 2) * r.height)))
        }
        return list
    }

    private var dock: (frame: CGRect?, at: Date) = (nil, .distantPast)
    private func dockFrame(_ top: CGFloat) -> CGRect? {
        if Date().timeIntervalSince(dock.at) < 5 { return dock.frame }
        dock = (nil, Date())
        guard OtherApps.areAllowed, let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        var children: CFTypeRef?, place: CFTypeRef?, extent: CFTypeRef?, origin = CGPoint.zero, size = CGSize.zero
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXChildrenAttribute as CFString, &children) == .success, let list = (children as? [AXUIElement])?.first,
              AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &place) == .success, AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &extent) == .success,
              let place, let extent, AXValueGetValue(place as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size), size.width > size.height else { return nil }
        dock.frame = CGRect(x: origin.x, y: top - origin.y - size.height, width: size.width, height: size.height).insetBy(dx: 10, dy: 0)
        return dock.frame
    }

    private func settle() {
        let all = surfaces()
        for scene in scenes {
            var live = Set<String>()
            for (order, item) in all.enumerated() where item.frame.maxY < scene.screen.maxY - 2 && item.frame.intersects(scene.screen) && item.frame.maxY > scene.screen.minY + 4 {
                live.insert(item.id)
                let count = max(Int(item.frame.width / Self.grain), 2)
                var ledge = scene.ledges[item.id] ?? {
                    let shape = CAShapeLayer()
                    shape.fillColor = CGColor(gray: 1, alpha: 0.96)
                    (shape.shadowColor, shape.shadowOpacity, shape.shadowRadius, shape.shadowOffset) = (CGColor(red: 0.4, green: 0.5, blue: 0.7, alpha: 1), 0.35, 2, .zero)
                    scene.front.contentView?.layer?.addSublayer(shape)
                    return Ledge(frame: item.frame, heights: Array(repeating: 0, count: count), show: [], shape: shape)
                }()
                if abs(ledge.frame.maxY - item.frame.maxY) > 3 || abs(ledge.frame.minX - item.frame.minX) > 3 && abs(ledge.frame.maxX - item.frame.maxX) > 3 {
                    // Moved: what lay on it falls off as powder.
                    powder(ledge, scene)
                    ledge.heights = Array(repeating: 0, count: count)
                } else if ledge.heights.count != count { ledge.heights = Array((ledge.heights + Array(repeating: 0, count: count)).prefix(count)) }
                ledge.frame = item.frame
                for i in 0..<count {
                    let edge = min(CGFloat(min(i, count - 1 - i)) / 3, 1), most = (7 + 3.5 * sin(CGFloat(i) * 0.31) + 2 * sin(CGFloat(i) * 0.83)) * edge
                    if ledge.heights[i] < most { ledge.heights[i] = min(ledge.heights[i] + CGFloat.random(in: 0...0.09), most) }
                }
                // Nothing where another window lies in front.
                let front = all.prefix(order).map(\.frame)
                ledge.show = (0..<count).map { i in let p = CGPoint(x: item.frame.minX + (CGFloat(i) + 0.5) * Self.grain, y: item.frame.maxY + 2); return !front.contains { $0.contains(p) } }
                draw(ledge, scene)
                scene.ledges[item.id] = ledge
            }
            for (id, ledge) in scene.ledges where !live.contains(id) { powder(ledge, scene); ledge.shape.removeFromSuperlayer(); scene.ledges[id] = nil }
        }
    }

    private func draw(_ ledge: Ledge, _ scene: Scene) {
        let path = CGMutablePath(), x0 = ledge.frame.minX - scene.screen.minX, y = ledge.frame.maxY - scene.screen.minY
        var i = 0
        while i < ledge.heights.count {
            guard ledge.show[i], ledge.heights[i] > 0.4 else { i += 1; continue }
            let start = i
            while i < ledge.heights.count, ledge.show[i], ledge.heights[i] > 0.4 { i += 1 }
            path.move(to: CGPoint(x: x0 + CGFloat(start) * Self.grain, y: y - 1))
            var last = CGPoint(x: x0 + CGFloat(start) * Self.grain, y: y - 1)
            for j in start..<i { let p = CGPoint(x: x0 + (CGFloat(j) + 0.5) * Self.grain, y: y + ledge.heights[j]); path.addQuadCurve(to: CGPoint(x: (last.x + p.x) / 2, y: (last.y + p.y) / 2), control: last); last = p }
            path.addQuadCurve(to: CGPoint(x: x0 + CGFloat(i) * Self.grain, y: y - 1), control: last)
            path.closeSubpath()
        }
        ledge.shape.path = path
    }

    private func brush(_ at: CGPoint) {
        for scene in scenes where scene.screen.contains(at) {
            for (id, ledge) in scene.ledges where abs(ledge.frame.maxY + 5 - at.y) < 15 && at.x > ledge.frame.minX - 20 && at.x < ledge.frame.maxX + 20 {
                var ledge = ledge, touched = false
                for i in ledge.heights.indices { let d = abs(ledge.frame.minX + (CGFloat(i) + 0.5) * Self.grain - at.x); if d < 20, ledge.heights[i] > 0.5 { ledge.heights[i] *= d / 26; touched = true } }
                if touched { draw(ledge, scene); scene.ledges[id] = ledge; puff(CGPoint(x: at.x - scene.screen.minX, y: ledge.frame.maxY - scene.screen.minY + 4), width: 20, count: 90, scene) }
            }
        }
    }

    private func powder(_ ledge: Ledge, _ scene: Scene) {
        let snow = ledge.heights.reduce(0, +)
        guard snow > 20 else { return }
        puff(CGPoint(x: ledge.frame.midX - scene.screen.minX, y: ledge.frame.maxY - scene.screen.minY), width: ledge.frame.width, count: Float(min(snow * 2, 900)), scene)
    }

    private func puff(_ at: CGPoint, width: CGFloat, count: Float, _ scene: Scene) {
        let source = CAEmitterLayer(), cell = CAEmitterCell()
        source.emitterPosition = at
        source.emitterSize = CGSize(width: width, height: 2)
        source.emitterShape = .line
        cell.contents = Self.speck
        (cell.birthRate, cell.lifetime, cell.lifetimeRange, cell.velocity, cell.velocityRange, cell.emissionLongitude, cell.emissionRange, cell.yAcceleration, cell.scale, cell.scaleRange, cell.alphaSpeed) = (count, 1.1, 0.4, 34, 26, .pi / 2, 1.9, -190, 0.26, 0.16, -0.8)
        source.emitterCells = [cell]
        source.beginTime = CACurrentMediaTime()
        scene.front.contentView?.layer?.addSublayer(source)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { source.birthRate = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { source.removeFromSuperlayer() }
    }

    private static let speck: CGImage? = {
        guard let c = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.setFillColor(CGColor(gray: 1, alpha: 0.95)); c.fillEllipse(in: CGRect(x: 2, y: 2, width: 12, height: 12))
        return c.makeImage()
    }()
}
