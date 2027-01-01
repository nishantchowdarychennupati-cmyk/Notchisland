import SwiftUI
import Vision

// MARK: - The day

struct DayLook: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date
    @ObservedObject private var calendar: CalendarService
    @ObservedObject private var weather: WeatherService

    init(c: DeskContext, look: DeskLook, now: Date) {
        self.c = c
        self.look = look
        self.now = now
        calendar = c.model.calendar
        weather = c.model.weather
    }

    private var next: AgendaEvent? { calendar.upcoming.first { $0.end > now } }
    private func name(_ event: AgendaEvent) -> String { c.store.s.hideEventNames ? "Busy" : event.title }

    var body: some View {
        let s = c.style, u = c.u
        switch look {
        case .agenda:
            HStack(alignment: .top, spacing: 14 * u) {
                VStack(alignment: .leading, spacing: 5 * u) {
                    if let next {
                        VStack(alignment: .leading, spacing: u) {
                            Text(name(next)).font(s.big(9.4 * u, .bold)).lineLimit(2).foregroundStyle(s.text)
                            Text(when(next)).font(s.big(4.8 * u, .medium)).foregroundStyle(s.accent)
                        }
                    } else {
                        Text(calendar.hasAccess ? "Nothing planned" : "Allow the calendar in Settings").font(s.big(9 * u, .bold)).foregroundStyle(s.text)
                    }
                    VStack(alignment: .leading, spacing: 2.6 * u) {
                        ForEach(calendar.allDay.prefix(2)) { event in row("All day", name(event), Color(nsColor: event.color)) }
                        ForEach(calendar.upcoming.dropFirst().prefix(5)) { event in row(s.clock(event.start), name(event), Color(nsColor: event.color)) }
                    }
                }
                .frame(width: 82 * u, alignment: .leading)
                VStack(alignment: .leading, spacing: 5 * u) {
                    Text(s.time(now)).font(s.big(15 * u)).monospacedDigit().foregroundStyle(s.text)
                    if !calendar.reminders.isEmpty {
                        Text("Reminders").font(s.big(4 * u)).foregroundStyle(s.dim)
                        ForEach(calendar.reminders.prefix(5)) { item in
                            HStack(alignment: .firstTextBaseline, spacing: 2 * u) {
                                Circle().strokeBorder(late(item) ? Color.red : s.accent, lineWidth: 0.5 * u).frame(width: 2.6 * u, height: 2.6 * u)
                                Text(item.title).font(s.big(4.4 * u, .medium)).foregroundStyle(late(item) && !s.night ? Color.red : s.text).lineLimit(1)
                            }
                        }
                    }
                }
                .frame(width: 44 * u, alignment: .leading)
            }
        case .brief:
            ZStack {
                if !s.night { LinearGradient(colors: DeskSky.colors(weather.current, now), startPoint: .topLeading, endPoint: .bottomTrailing) }
                VStack {
                    HStack {
                        Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        Spacer()
                        if let w = weather.current { Label(weather.formatted(w.temperature), systemImage: WeatherService.symbol(code: w.code, isDay: w.isDay)) }
                    }
                    .font(s.big(5.4 * u, .medium))
                    Spacer()
                    Text(s.time(now)).font(s.big(43 * u)).monospacedDigit().lineLimit(1).fixedSize()
                    Spacer()
                    Text(next.map { "\(name($0)) \(when($0))" } ?? "Nothing else today").font(s.big(5.8 * u)).lineLimit(1)
                }
                .foregroundStyle(s.night ? s.text : .white).padding(9 * u)
            }
        case .upNext:
            VStack(alignment: .leading) {
                HStack { Text(next.map { $0.isNow(at: now) ? "On now" : "Up next" } ?? "Up next").foregroundStyle(s.accent); Spacer(); Text(s.clock(now)).foregroundStyle(s.text) }.font(s.big(6 * u))
                Spacer()
                if let next {
                    let minutes = Int((next.isNow(at: now) ? next.end : next.start).timeIntervalSince(now) / 60) + 1
                    HStack(alignment: .lastTextBaseline, spacing: 3 * u) {
                        Text(minutes < 100 ? "\(minutes)" : "\(minutes / 60)").font(s.big(46 * u, .bold)).monospacedDigit().fixedSize().contentTransition(.numericText())
                        Text(minutes < 100 ? (next.isNow(at: now) ? "min left" : "min") : "h \(minutes % 60) min").font(s.big(15 * u, .medium)).foregroundStyle(s.dim)
                    }
                    .foregroundStyle(s.text)
                    Spacer()
                    HStack(alignment: .lastTextBaseline) { Text(name(next)).font(s.big(8 * u, .bold)).lineLimit(1); Spacer(); Text(s.clock(next.start)).font(s.big(5.4 * u, .medium)).foregroundStyle(s.dim) }.foregroundStyle(s.text)
                    HStack(spacing: 0) {
                        // A mark for every two minutes of the hour before.
                        ForEach(0..<30, id: \.self) { i in
                            Capsule().fill(i >= 30 - min(minutes, 60) / 2 ? s.accent : s.faint).frame(width: 0.9 * u, height: (i % 5 == 0 ? 8 : 5) * u).frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    Text("Nothing else today").font(s.big(18 * u, .bold)).foregroundStyle(s.text)
                    Spacer()
                }
            }
            .padding(10 * u)
        default:
            HStack(alignment: .center, spacing: 10 * u) {
                VStack(alignment: .leading, spacing: u) {
                    Text(now.formatted(.dateTime.weekday(.wide))).font(s.big(12 * u, .bold)).foregroundStyle(s.text).fixedSize()
                    Text(now.formatted(.dateTime.month(.wide).year())).font(s.big(7 * u, .medium)).foregroundStyle(s.dim).fixedSize()
                }
                Text("\(Calendar.current.component(.day, from: now))").font(s.big(62 * u, .bold)).monospacedDigit().fixedSize().foregroundStyle(s.accent)
            }
        }
    }

    private func late(_ item: AgendaReminder) -> Bool { item.due.map { $0 < now } ?? false }

    private func when(_ event: AgendaEvent) -> String {
        if event.isNow(at: now) { return "until \(c.style.clock(event.end))" }
        let minutes = Int(event.start.timeIntervalSince(now) / 60) + 1
        return minutes < 90 ? "in \(minutes) min" : "at \(c.style.clock(event.start))"
    }

    private func row(_ time: String, _ title: String, _ color: Color) -> some View {
        HStack(spacing: 2.6 * c.u) {
            Capsule().fill(c.style.night ? c.style.text : color).frame(width: 0.9 * c.u, height: 5 * c.u)
            Text(time).font(c.style.big(4.2 * c.u, .medium)).monospacedDigit().foregroundStyle(c.style.dim).frame(width: 19 * c.u, alignment: .leading)
            Text(title).font(c.style.big(4.8 * c.u)).foregroundStyle(c.style.text).lineLimit(1)
        }
    }
}

// MARK: - Weather

enum DeskSky {
    static func colors(_ weather: WeatherService.Current?, _ now: Date) -> [Color] {
        let hour = Calendar.current.component(.hour, from: now), code = weather?.code ?? 1
        let grey = code >= 45 || code == 3
        switch hour {
        case 5..<8: return grey ? [Color(hex: "#5B6478")!, Color(hex: "#A79AA0")!] : [Color(hex: "#3B4A86")!, Color(hex: "#F2A37E")!]
        case 8..<17: return grey ? [Color(hex: "#5E7084")!, Color(hex: "#A9B6BF")!] : [Color(hex: "#2F78C4")!, Color(hex: "#9CD0EC")!]
        case 17..<20: return grey ? [Color(hex: "#3E4358")!, Color(hex: "#8B7C86")!] : [Color(hex: "#38295E")!, Color(hex: "#EC7C54")!]
        default: return grey ? [Color(hex: "#12161F")!, Color(hex: "#2B3240")!] : [Color(hex: "#070B1D")!, Color(hex: "#26335F")!]
        }
    }
}

struct WeatherLook: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date
    @ObservedObject private var weather: WeatherService

    init(c: DeskContext, look: DeskLook, now: Date) {
        self.c = c
        self.look = look
        self.now = now
        weather = c.model.weather
    }

    var body: some View {
        let s = c.style, u = c.u
        if look == .sky {
            ZStack(alignment: .topLeading) {
                if s.night { Color.black } else { Landscape(weather: weather.current, now: now, animate: c.animate) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(weather.place.isEmpty ? "Outside" : weather.place).font(s.big(7 * u))
                    Text(s.time(now)).font(s.big(42 * u, .light)).monospacedDigit().lineLimit(1).fixedSize()
                    if let w = weather.current {
                        HStack(spacing: 2.6 * u) { Image(systemName: WeatherService.symbol(code: w.code, isDay: w.isDay)); Text("\(weather.formatted(w.temperature)) \(WeatherService.describe(code: w.code))") }.font(s.big(6.4 * u))
                        Text(change).font(s.big(4.4 * u, .medium)).opacity(0.75).padding(.top, u)
                    } else {
                        Text("Choose a place in Settings → Time & Weather").font(s.big(5 * u))
                    }
                }
                .foregroundStyle(s.night ? s.text : .white).shadow(color: .black.opacity(0.3), radius: 2 * u).padding(10 * u)
            }
        } else if let w = weather.current {
            VStack(spacing: 10 * u) {
                HStack(spacing: 9 * u) {
                    Image(systemName: WeatherService.symbol(code: w.code, isDay: w.isDay)).symbolRenderingMode(s.night ? .monochrome : .multicolor).font(.system(size: 34 * u)).foregroundStyle(s.text)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(weather.formatted(w.temperature)).font(s.big(34 * u)).foregroundStyle(s.text)
                        Text(weather.place).font(s.big(6 * u)).foregroundStyle(s.text)
                        Text("H \(weather.formatted(w.high))  L \(weather.formatted(w.low)) · Wind \(Int(w.wind.rounded())) \(c.model.prefs.weatherUnit == .fahrenheit ? "mph" : "km/h")").font(s.big(4.2 * u, .medium)).foregroundStyle(s.dim)
                    }
                }
                HStack(spacing: 0) {
                    ForEach(weather.hours.prefix(8)) { hour in
                        VStack(spacing: 2 * u) {
                            Text(hour.date.formatted(.dateTime.hour())).font(s.big(3.6 * u, .medium)).foregroundStyle(s.dim)
                            Image(systemName: WeatherService.symbol(code: hour.code, isDay: hour.isDay)).symbolRenderingMode(s.night ? .monochrome : .multicolor).font(.system(size: 6 * u)).foregroundStyle(s.text).frame(height: 7 * u)
                            Text(weather.formatted(hour.temperature)).font(s.big(5 * u)).foregroundStyle(s.text)
                        }
                        .frame(width: 17 * u)
                    }
                }
            }
        } else {
            VStack(spacing: 4 * u) {
                Image(systemName: "cloud.sun.fill").font(.system(size: 20 * u))
                Text(c.model.prefs.weatherEnabled ? "Waiting for the forecast" : "Switch Weather on in Settings").font(s.big(6 * u))
            }
            .foregroundStyle(s.dim)
        }
    }

    /// The next change worth knowing: "Rain from 10 AM".
    private var change: String {
        if let rain = weather.rainText { return rain }
        guard let w = weather.current else { return "" }
        func kind(_ code: Int) -> Int { code >= 95 ? 5 : (code >= 71 && code <= 77 || code == 85 || code == 86 ? 4 : (code >= 51 ? 3 : (code >= 45 ? 2 : (code == 3 ? 1 : 0)))) }
        guard let next = weather.hours.first(where: { $0.date > now && kind($0.code) != kind(w.code) }) else { return "Much the same for the next hours" }
        return "\(WeatherService.describe(code: next.code)) from \(next.date.formatted(.dateTime.hour()))"
    }
}

/// Hills under today's sky.
struct Landscape: View {
    let weather: WeatherService.Current?
    let now: Date
    let animate: Bool

    var body: some View {
        let code = weather?.code ?? 1
        let clock = Calendar.current.dateComponents([.hour, .minute], from: now)
        let hour = Double(clock.hour ?? 12) + Double(clock.minute ?? 0) / 60
        let light = max(0.0, sin((hour - 5.5) / 14 * Double.pi))
        let dark = hour < 5.5 || hour > 19.5
        let snow = (71...77).contains(code) || code == 85 || code == 86, wet = !snow && code >= 51, fog = code == 45 || code == 48
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: DeskSky.colors(weather, now), startPoint: .top, endPoint: .bottom)
                if code <= 2 {
                    if dark { Self.stars } else { sun(geo.size, hour: hour, light: light) }
                }
                ForEach(0..<4, id: \.self) { i in
                    Hill(seed: UInt64(i + 3), base: 0.56 + 0.04 * Double(i), rough: 0.05 + 0.0117 * Double(i)).fill(hillColor(i, snow: snow, dark: dark))
                    if fog || (wet && i < 3) { mist(i, fog ? 0.3 : 0.12) }
                }
                if animate && (wet || snow) { Precipitation(isSnow: snow, heavy: [65, 67, 82, 95, 96, 99, 75].contains(code)).id(snow) }
                LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .topLeading, endPoint: .center)
            }
        }
    }

    private func sun(_ size: CGSize, hour: Double, light: Double) -> some View {
        let colors: [Color] = [.white.opacity(0.95), .yellow.opacity(0.35), .clear], d = size.height * 0.5
        let x = size.width * CGFloat(0.35 + 0.045 * (hour - 6)), y = size.height * CGFloat(0.62 - 0.42 * light)
        return Circle().fill(RadialGradient(colors: colors, center: .center, startRadius: size.height * 0.03, endRadius: size.height * 0.24)).frame(width: d, height: d).position(x: x, y: y)
    }

    private static var stars: some View {
        Canvas { context, size in
            var r = SeededRandom(seed: 5)
            for _ in 0..<120 {
                let d = r.next(in: 0.7...2), x = Double(size.width) * r.next(in: 0...1), y = Double(size.height) * r.next(in: 0...0.6)
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(.white.opacity(r.next(in: 0.2...0.8))))
            }
        }
    }

    /// Nearer hills are darker.
    private func hillColor(_ i: Int, snow: Bool, dark: Bool) -> Color {
        let depth = Double(i) / 3
        if snow {
            let bright: Double = dark ? 0.42 : 0.92
            return Color(hue: 0.6, saturation: 0.12 + 0.14 * depth, brightness: bright - 0.22 * depth)
        }
        let hue: Double = 0.42 - 0.05 * depth + (dark ? 0.18 : 0), bright: Double = dark ? 0.2 - 0.045 * depth : 0.55 - 0.13 * depth
        return Color(hue: hue, saturation: 0.24 + 0.2 * depth, brightness: bright)
    }

    private func mist(_ i: Int, _ strength: Double) -> some View {
        let depth = Double(i) / 3
        return LinearGradient(colors: [.clear, .white.opacity(strength), .clear], startPoint: UnitPoint(x: 0, y: 0.4 + 0.12 * depth), endPoint: UnitPoint(x: 0, y: 0.8 + 0.08 * depth))
    }

    private struct Hill: Shape {
        let seed: UInt64
        let base: Double, rough: Double
        func path(in r: CGRect) -> Path {
            var random = SeededRandom(seed: seed &* 77)
            var waves: [(speed: Double, shift: Double, height: Double)] = []
            for i in 1...5 { waves.append((Double(i) * random.next(in: 0.6...1.3) * 6.28, random.next(in: 0...6.28), rough / Double(i))) }
            return Path { p in
                p.move(to: CGPoint(x: 0, y: r.height))
                for step in 0...90 {
                    let x = Double(step) / 90
                    var y = base
                    for wave in waves { y += sin(x * wave.speed + wave.shift) * wave.height }
                    p.addLine(to: CGPoint(x: Double(r.width) * x, y: Double(r.height) * y))
                }
                p.addLine(to: CGPoint(x: r.width, y: r.height))
                p.closeSubpath()
            }
        }
    }
}

/// Rain or snow. The window server moves the drops.
struct Precipitation: NSViewRepresentable {
    let isSnow: Bool
    var heavy = false

    func makeNSView(context: Context) -> Falling { Falling(isSnow: isSnow, heavy: heavy) }
    func updateNSView(_ view: Falling, context: Context) {}

    /// Three sheets of flakes or streaks, near and far, each sliding down by exactly its own height and starting over.
    /// They fill the view from the first moment.
    final class Falling: NSView {
        private struct Sheet { let layer = CALayer(); let side: CGFloat, speed: Double, sway: CGFloat }
        private var sheets: [Sheet] = []
        private let isSnow: Bool

        init(isSnow: Bool, heavy: Bool) {
            self.isSnow = isSnow
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            let depths: [(size: Double, side: CGFloat, speed: Double, sway: CGFloat)] = isSnow ? [(1.5, 520, 26, 14), (2.5, 640, 44, 24), (4.2, 830, 72, 40)] : [(0.7, 420, 900, 0), (1.1, 560, 1250, 0)]
            for (i, depth) in depths.enumerated() {
                let sheet = Sheet(side: depth.side, speed: depth.speed, sway: depth.sway)
                let count = isSnow ? [70, 52, 34][i] * (heavy ? 2 : 1) : [46, 30][i] * (heavy ? 2 : 1)
                if let image = Self.picture(isSnow, side: depth.side, size: depth.size, count: count, seed: UInt64(i + 21)) {
                    sheet.layer.backgroundColor = NSColor(patternImage: NSImage(cgImage: image, size: NSSize(width: depth.side, height: depth.side))).cgColor
                }
                sheet.layer.actions = ["position": NSNull(), "bounds": NSNull()]
                layer?.addSublayer(sheet.layer)
                sheets.append(sheet)
            }
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            for sheet in sheets {
                sheet.layer.anchorPoint = .zero
                sheet.layer.bounds = CGRect(x: 0, y: 0, width: bounds.width + 160, height: bounds.height + sheet.side)
                sheet.layer.position = CGPoint(x: -80, y: 0)
                guard sheet.layer.animation(forKey: "fall") == nil else { continue }
                let fall = CABasicAnimation(keyPath: "position.y")
                (fall.fromValue, fall.toValue, fall.duration, fall.repeatCount, fall.isRemovedOnCompletion) = (0, -sheet.side, Double(sheet.side) / sheet.speed, .infinity, false)
                sheet.layer.add(fall, forKey: "fall")
                guard sheet.sway > 0 else { continue }
                let sway = CABasicAnimation(keyPath: "position.x")
                (sway.fromValue, sway.toValue, sway.duration, sway.autoreverses, sway.repeatCount, sway.isRemovedOnCompletion) = (-80 - sheet.sway, -80 + sheet.sway, 5 + Double(sheet.sway) / 9, true, .infinity, false)
                sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                sheet.layer.add(sway, forKey: "sway")
            }
        }

        private static func picture(_ snow: Bool, side: CGFloat, size: Double, count: Int, seed: UInt64) -> CGImage? {
            let k: CGFloat = 2, w = Int(side * k), space = CGColorSpace(name: CGColorSpace.sRGB)!
            guard let c = CGContext(data: nil, width: w, height: w, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let soft = CGGradient(colorsSpace: space, colors: [CGColor(gray: 1, alpha: 0.95), CGColor(gray: 1, alpha: 0)] as CFArray, locations: [0.3, 1]) else { return nil }
            c.scaleBy(x: k, y: k)
            var random = SeededRandom(seed: seed)
            for _ in 0..<count {
                let r = size * random.next(in: 0.6...1.3), reach = snow ? r : 60.0
                // Kept clear of the edges, so nothing is cut where one tile meets the next.
                let x = random.next(in: r...Double(side) - r), y = random.next(in: reach...Double(side) - reach)
                if snow {
                    c.setAlpha(CGFloat(random.next(in: 0.55...1)))
                    c.drawRadialGradient(soft, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
                } else {
                    c.setStrokeColor(CGColor(gray: 1, alpha: CGFloat(random.next(in: 0.12...0.34))))
                    c.setLineWidth(CGFloat(r))
                    c.setLineCap(.round)
                    c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + 2, y: y + random.next(in: 20...52))); c.strokePath()
                }
            }
            return c.makeImage()
        }
    }
}

// MARK: - Photos

/// Pictures from a folder, one after another. Loaded small and off the main thread.
final class PhotoShow: ObservableObject {
    static let shared = PhotoShow()
    @Published private(set) var picture: NSImage?
    /// The same picture's foreground, to put in front of the clock.
    @Published private(set) var front: NSImage?
    private var files: [URL] = [], index = 0, folder = "", timer: Timer?, users = 0, wantsFront = 0
    private let queue = DispatchQueue(label: "notchisland.photos", qos: .userInitiated)

    func start(depth: Bool) {
        users += 1
        if depth { wantsFront += 1 }
        reload()
    }
    func stop(depth: Bool) {
        users -= 1
        if depth { wantsFront -= 1 }
        if users <= 0 { timer?.invalidate(); timer = nil }
    }

    func reload() {
        let s = DeskStore.shared.s
        if s.photoFolder != folder {
            folder = s.photoFolder
            (files, index, picture, front) = ([], 0, nil, nil)
        }
        guard !folder.isEmpty else { return }
        if files.isEmpty {
            let path = folder
            queue.async { [weak self] in
                let kinds: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tiff", "webp"]
                let found = ((try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)) ?? []).filter { kinds.contains($0.pathExtension.lowercased()) }.shuffled()
                DispatchQueue.main.async {
                    guard let self, self.folder == path else { return }
                    self.files = found
                    self.next()
                }
            }
        }
        timer?.invalidate()
        let t = Timer(timeInterval: Double(max(s.photoSeconds, 5)), repeats: true) { [weak self] _ in self?.next() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func next() {
        guard !files.isEmpty else { return }
        let url = files[index % files.count], depth = wantsFront > 0
        index += 1
        queue.async { [weak self] in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2400, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return }
            let front = depth ? Self.foreground(image) : nil
            DispatchQueue.main.async {
                self?.front = front.map { NSImage(cgImage: $0, size: .zero) }
                self?.picture = NSImage(cgImage: image, size: .zero)
            }
        }
    }

    /// A person, an animal or whatever stands out, cut out on this Mac. If nothing does, the clock stays in front.
    private static func foreground(_ image: CGImage) -> CGImage? {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let buffer = try? result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: false) else { return nil }
        let picture = CIImage(cvPixelBuffer: buffer)
        return CIContext().createCGImage(picture, from: picture.extent)
    }
}

struct PhotoLook: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date
    @ObservedObject private var show = PhotoShow.shared

    var body: some View {
        let s = c.style, u = c.u
        ZStack {
            Color.black
            if let picture = show.picture {
                fill(picture)
                if look == .depth {
                    VStack(spacing: 0) {
                        Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(s.big(5.4 * u))
                        Text(s.time(now)).font(s.big(44 * u, .bold)).monospacedDigit().lineLimit(1).fixedSize()
                        Spacer()
                    }
                    .foregroundStyle(.white).shadow(color: .black.opacity(0.25), radius: 3 * u).padding(.top, 8 * u)
                    if let front = show.front { fill(front) }
                }
            } else {
                Text(c.store.s.photoFolder.isEmpty ? "Choose a folder of photos in Settings → Desk Display" : "No photos in that folder").font(s.big(5 * u)).foregroundStyle(.white.opacity(0.6))
            }
        }
        .saturation(s.night ? 0 : 1).colorMultiply(s.night ? s.text : .white)
        .animation(.easeInOut(duration: 1.2), value: show.picture.map { ObjectIdentifier($0) })
        .onAppear { if !c.isStill { show.start(depth: look == .depth) } }
        .onDisappear { if !c.isStill { show.stop(depth: look == .depth) } }
        .onChange(of: c.store.s.photoFolder) { _, _ in show.reload() }
    }

    private func fill(_ image: NSImage) -> some View {
        Color.clear.overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }.clipped().id(ObjectIdentifier(image)).transition(.opacity)
    }
}

// MARK: - Timers, breaks, a note and a friend

struct TimerLook: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date
    @ObservedObject private var timer: QuickTimer
    @ObservedObject private var watch: Stopwatch
    @State private var stopwatch = false

    init(c: DeskContext, look: DeskLook, now: Date) {
        self.c = c
        self.look = look
        self.now = now
        timer = c.model.timer
        watch = c.model.stopwatch
    }

    var body: some View {
        let s = c.style, u = c.u
        VStack(spacing: 7 * u) {
            if look == .timer {
                HStack(spacing: 3 * u) { chip("Timer", !stopwatch) { stopwatch = false }; chip("Stopwatch", stopwatch) { stopwatch = true } }
            } else {
                Text(timer.isRunning && timer.kind.isPomodoro ? timer.kind.label : "Pomodoro").font(s.big(5 * u)).foregroundStyle(s.accent)
            }
            DeskDigits(text: value, size: 46 * u, style: s, color: timer.kind.isBreak && !stopwatch ? s.accent : nil)
            HStack(spacing: 3 * u) {
                if stopwatch && look == .timer {
                    chip(watch.isRunning ? "Pause" : "Start", true) { watch.toggle() }
                    chip("Reset", false) { watch.reset() }
                } else if timer.isRunning {
                    chip(timer.isPaused ? "Resume" : "Pause", true) { timer.isPaused ? timer.resume() : timer.pause() }
                    chip("Stop", false) { timer.cancel() }
                } else if look == .pomodoro {
                    chip("Start", true) { c.model.startFocus() }
                } else {
                    ForEach([5, 10, 25, 45], id: \.self) { m in chip("\(m) min", m == 25) { timer.start(minutes: Double(m)) } }
                }
            }
        }
    }

    private var value: String {
        if stopwatch && look == .timer { return formatStopwatch(watch.elapsed(at: now), hundredths: false) }
        if timer.isRunning { return formatTime(timer.remaining.rounded(.up)) }
        return look == .pomodoro ? "\(Int(c.model.prefs.pomodoroFocus)):00" : "0:00"
    }

    private func chip(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(c.style.big(4.2 * c.u)).foregroundStyle(on ? c.style.text : c.style.dim).padding(.horizontal, 5 * c.u).padding(.vertical, 2 * c.u)
                .background(Capsule().fill(c.style.text.opacity(on ? 0.2 : 0.07)))
        }
        .buttonStyle(PressableStyle())
    }
}

struct StreakLook: View {
    let c: DeskContext
    @ObservedObject private var breaks: BreakKeeper
    init(c: DeskContext) { self.c = c; breaks = c.model.breaks }

    var body: some View {
        let s = c.style, u = c.u, today = breaks.day()
        VStack(spacing: 6 * u) {
            Label(breaks.streak == 1 ? "1 day in a row" : "\(breaks.streak) days in a row", systemImage: "flame.fill").font(s.big(8 * u, .bold)).foregroundStyle(s.text)
            HStack(spacing: 12 * u) {
                DeskRing(value: Double(today.balance) / 100, color: s.accent, back: s.faint, line: 3.4 * u) {
                    VStack(spacing: 0) { Text("\(today.balance)").font(s.big(15 * u, .bold)).foregroundStyle(s.text); Text("Balance").font(s.big(3.6 * u, .medium)).foregroundStyle(s.dim) }
                }
                .frame(width: 42 * u, height: 42 * u)
                VStack(alignment: .leading, spacing: 3 * u) {
                    fact("Screen time", formatDuration(today.seconds)); fact("Breaks taken", "\(today.taken) of \(today.due)"); fact("Longest session", formatDuration(today.longest))
                }
            }
            WeekDots(c: c, breaks: breaks, size: 5.6 * u)
        }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) { Text(title).font(c.style.big(3.6 * c.u, .medium)).foregroundStyle(c.style.dim); Text(value).font(c.style.big(6.4 * c.u, .bold)).foregroundStyle(c.style.text) }
    }
}

struct WeekDots: View {
    let c: DeskContext
    @ObservedObject var breaks: BreakKeeper
    let size: CGFloat
    var body: some View {
        HStack(spacing: size * 0.55) {
            ForEach((0..<7).reversed(), id: \.self) { back in
                let d = breaks.day(back), date = Calendar.current.date(byAdding: .day, value: -back, to: Date()) ?? Date()
                VStack(spacing: size * 0.25) {
                    Circle().fill(d.seconds < 600 ? c.style.faint : c.style.accent.opacity(0.25 + 0.75 * Double(d.balance) / 100)).overlay { if back == 0 { Circle().strokeBorder(c.style.text, lineWidth: size * 0.09) } }.frame(width: size, height: size)
                    Text(date.formatted(.dateTime.weekday(.narrow))).font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(c.style.dim)
                }
            }
        }
    }
}

struct DeskRing<Middle: View>: View {
    let value: Double
    let color: Color, back: Color
    let line: CGFloat
    @ViewBuilder let middle: Middle
    var body: some View {
        ZStack {
            Circle().stroke(back, lineWidth: line)
            Circle().trim(from: 0, to: min(max(value, 0), 1)).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.easeOut(duration: 0.6), value: value)
            middle
        }
        .padding(line / 2)
    }
}

/// A cat who sits with you: works when your Mac does, waves when something needs you, sleeps at night.
struct DeskFriend: View {
    enum Mood { case idle, working, waving, asleep, stretching }
    let mood: Mood
    var animate = true
    var tint: Color?
    @State private var breathe = false

    var body: some View {
        GeometryReader { geo in
            let k = min(geo.size.width, geo.size.height) / 100, fur = tint ?? Color(hex: "#5B6072")!, light = tint?.opacity(0.35) ?? Color(hex: "#E9E3DA")!, pink = tint ?? Color(hex: "#F2A7A7")!, ink = tint == nil ? Color(hex: "#22232B")! : .black
            ZStack {
                // tail
                Path { p in p.move(to: CGPoint(x: 70 * k, y: 86 * k)); p.addCurve(to: CGPoint(x: 90 * k, y: 58 * k), control1: CGPoint(x: 92 * k, y: 92 * k), control2: CGPoint(x: 98 * k, y: 72 * k)) }
                    .stroke(fur, style: StrokeStyle(lineWidth: 7 * k, lineCap: .round)).rotationEffect(.degrees(breathe && mood != .asleep ? 5 : -4), anchor: .init(x: 0.7, y: 0.86))
                // body
                Ellipse().fill(fur).frame(width: 48 * k, height: 50 * k).scaleEffect(y: breathe ? 1.025 : 1, anchor: .bottom).position(x: 50 * k, y: 70 * k)
                Ellipse().fill(light).frame(width: 27 * k, height: 34 * k).position(x: 50 * k, y: 74 * k)
                // head
                Group {
                    ForEach([-1.0, 1], id: \.self) { side in
                        Path { p in p.move(to: CGPoint(x: (50 + side * 21) * k, y: 32 * k)); p.addLine(to: CGPoint(x: (50 + side * 20) * k, y: 9 * k)); p.addLine(to: CGPoint(x: (50 + side * 4) * k, y: 21 * k)); p.closeSubpath() }.fill(fur)
                        Path { p in p.move(to: CGPoint(x: (50 + side * 18) * k, y: 27 * k)); p.addLine(to: CGPoint(x: (50 + side * 17.5) * k, y: 14.5 * k)); p.addLine(to: CGPoint(x: (50 + side * 8.5) * k, y: 21 * k)); p.closeSubpath() }.fill(pink)
                    }
                    Ellipse().fill(fur).frame(width: 47 * k, height: 38 * k).position(x: 50 * k, y: 36 * k)
                    Ellipse().fill(light).frame(width: 23 * k, height: 15 * k).position(x: 50 * k, y: 45 * k)
                    ForEach([-1.0, 1], id: \.self) { side in
                        if mood == .asleep {
                            Path { p in p.addArc(center: CGPoint(x: (50 + side * 10.5) * k, y: 34 * k), radius: 4 * k, startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false) }.stroke(ink, style: StrokeStyle(lineWidth: 1.6 * k, lineCap: .round))
                        } else {
                            Ellipse().fill(tint == nil ? Color(hex: "#F4D35E")! : light).frame(width: 9.6 * k, height: 10.6 * k).position(x: (50 + side * 10.5) * k, y: 34 * k)
                            Ellipse().fill(ink).frame(width: 4.6 * k, height: 8.4 * k).position(x: (50 + side * 10.5) * k, y: (mood == .working ? 36 : 34) * k)
                            Circle().fill(.white).frame(width: 2 * k, height: 2 * k).position(x: (51.4 + side * 10.5) * k, y: 31.5 * k)
                        }
                    }
                    Path { p in p.move(to: CGPoint(x: 47.6 * k, y: 41 * k)); p.addLine(to: CGPoint(x: 52.4 * k, y: 41 * k)); p.addLine(to: CGPoint(x: 50 * k, y: 44 * k)); p.closeSubpath() }.fill(pink)
                    Path { p in
                        p.move(to: CGPoint(x: 45.5 * k, y: 47 * k)); p.addQuadCurve(to: CGPoint(x: 50 * k, y: 45 * k), control: CGPoint(x: 48.6 * k, y: 49.4 * k)); p.addQuadCurve(to: CGPoint(x: 54.5 * k, y: 47 * k), control: CGPoint(x: 51.4 * k, y: 49.4 * k))
                        for side in [-1.0, 1] { for y in [43.0, 46.5] { p.move(to: CGPoint(x: (50 + side * 14) * k, y: y * k)); p.addLine(to: CGPoint(x: (50 + side * 28) * k, y: (y + (y > 45 ? 2.4 : -1.4)) * k)) } }
                    }
                    .stroke(ink.opacity(0.55), style: StrokeStyle(lineWidth: 0.9 * k, lineCap: .round))
                    if mood == .working {
                        // a hard hat
                        Path { p in p.move(to: CGPoint(x: 31 * k, y: 22 * k)); p.addCurve(to: CGPoint(x: 69 * k, y: 22 * k), control1: CGPoint(x: 33 * k, y: 1 * k), control2: CGPoint(x: 67 * k, y: 1 * k)); p.closeSubpath() }.fill(tint ?? Color(hex: "#FFB020")!)
                        Capsule().fill(tint ?? Color(hex: "#F29A00")!).frame(width: 48 * k, height: 4.6 * k).position(x: 50 * k, y: 22.5 * k)
                    }
                }
                .rotationEffect(.degrees(mood == .asleep ? 7 : (breathe ? 1.2 : -1.2)), anchor: .init(x: 0.5, y: 0.55)).offset(y: mood == .asleep ? 5 * k : 0)
                // paws and what they hold
                if mood == .working {
                    RoundedRectangle(cornerRadius: 2 * k).fill(tint?.opacity(0.6) ?? Color(hex: "#C9CCD6")!).frame(width: 34 * k, height: 20 * k).position(x: 50 * k, y: 77 * k)
                    Circle().fill(.white.opacity(0.75)).frame(width: 4 * k).position(x: 50 * k, y: 77 * k)
                }
                Ellipse().fill(fur).frame(width: 12 * k, height: 8.6 * k).position(x: 38 * k, y: (mood == .working ? 85 : 92) * k)
                if mood == .waving || mood == .stretching {
                    Capsule().fill(fur).frame(width: 10 * k, height: 30 * k).rotationEffect(.degrees(breathe ? 28 : 8), anchor: .bottom).position(x: 72 * k, y: 48 * k)
                } else {
                    Ellipse().fill(fur).frame(width: 12 * k, height: 8.6 * k).position(x: 62 * k, y: (mood == .working ? 85 : 92) * k)
                }
                if mood == .stretching { Capsule().fill(fur).frame(width: 10 * k, height: 30 * k).rotationEffect(.degrees(breathe ? -28 : -8), anchor: .bottom).position(x: 28 * k, y: 48 * k) }
                if mood == .asleep { Text("z").font(.system(size: 13 * k, weight: .bold, design: .rounded)).foregroundStyle(light).opacity(breathe ? 0.9 : 0.2).position(x: 78 * k, y: (breathe ? 12 : 20) * k) }
            }
            .frame(width: 100 * k, height: 100 * k).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { if animate { withAnimation(.easeInOut(duration: mood == .waving ? 0.45 : (mood == .asleep ? 2.6 : 1.7)).repeatForever(autoreverses: true)) { breathe = true } } }
        .id(mood)
    }

    static func mood(_ jobs: JobCenter, night: Bool) -> Mood {
        if jobs.jobs.contains(where: { $0.state == .needs }) { return .waving }
        if jobs.running.contains(where: { !$0.isQuiet }) { return .working }
        return night ? .asleep : .idle
    }
}

struct FriendLook: View {
    let c: DeskContext
    @ObservedObject private var jobs: JobCenter
    init(c: DeskContext) { self.c = c; jobs = c.model.jobs }
    var body: some View {
        let count = jobs.running.filter { !$0.isQuiet }.count
        VStack(spacing: 4 * c.u) {
            DeskFriend(mood: DeskFriend.mood(jobs, night: c.style.night), animate: c.animate, tint: c.style.night ? c.style.text : nil).frame(width: 62 * c.u, height: 62 * c.u)
            Text(count == 0 ? (c.style.night ? "Good night" : "All quiet") : "Watching \(count) \(count == 1 ? "job" : "jobs")").font(c.style.big(7 * c.u)).foregroundStyle(c.style.text)
        }
    }
}

// MARK: - Jobs

struct JobsLook: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date
    @ObservedObject private var jobs: JobCenter
    init(c: DeskContext, look: DeskLook, now: Date) { self.c = c; self.look = look; self.now = now; jobs = c.model.jobs }

    var body: some View {
        let s = c.style, u = c.u, top = jobs.important, signal = top.map { $0.state != .running && !$0.isQuiet } ?? false
        let flood = signal && c.store.s.fullColor && look == .jobList && !s.night, color = Color(nsColor: top?.state.color ?? .white), ink: Color = flood ? .black.opacity(0.82) : s.text
        ZStack {
            if flood { color.overlay(LinearGradient(colors: [.white.opacity(0.14), .black.opacity(0.1)], startPoint: .top, endPoint: .bottom)) }
            if signal && !flood { EdgeGlow(color: s.night ? s.text : color, animate: c.animate) }
            if jobs.jobs.isEmpty {
                VStack(spacing: 2 * u) { DeskDigits(text: s.time(now), size: 46 * u, style: s); Text("Nothing running").font(s.big(6 * u, .medium)).foregroundStyle(s.dim) }
            } else if look == .signal {
                VStack(spacing: 2 * u) {
                    Text(top?.state.title ?? "").font(s.big(8 * u)).foregroundStyle(s.night ? s.text : (signal ? color : s.dim))
                    DeskDigits(text: s.time(now), size: 48 * u, style: s)
                    Text(top?.title ?? "").font(s.big(6 * u, .medium)).foregroundStyle(s.text).lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 5.4 * u) {
                    Text(s.time(now)).font(s.big(8 * u)).monospacedDigit().foregroundStyle(ink.opacity(0.6))
                    ForEach(jobs.jobs.prefix(5)) { job in row(job, ink, flood) }
                }
                .padding(.horizontal, 14 * u).frame(maxWidth: 156 * u, maxHeight: .infinity, alignment: .leading)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: top?.state)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: jobs.jobs.map(\.id))
    }

    private func row(_ job: DeskJob, _ ink: Color, _ flood: Bool) -> some View {
        let s = c.style, u = c.u
        return Button { jobs.open(job) } label: {
            HStack(spacing: 5 * u) {
                Image(systemName: job.state.symbol).font(.system(size: 6.6 * u, weight: .semibold)).foregroundStyle(job.state == .running || flood || s.night ? ink : Color(nsColor: job.state.color)).frame(width: 9 * u)
                    .symbolEffect(.pulse, isActive: job.state == .needs && c.animate)
                VStack(alignment: .leading, spacing: 0.8 * u) {
                    Text(job.title).font(s.big(8 * u)).foregroundStyle(ink).lineLimit(1)
                    Text(job.state == .running ? job.detail : "\(job.state.title)\(job.detail.isEmpty ? "" : " · " + job.detail)").font(s.big(4 * u, .medium)).foregroundStyle(ink.opacity(0.6)).lineLimit(job.state == .needs ? 2 : 1)
                    if let part = job.progress, job.state == .running { Capsule().fill(ink.opacity(0.18)).frame(height: 1.1 * u).overlay(alignment: .leading) { GeometryReader { Capsule().fill(ink).frame(width: $0.size.width * part) } } }
                }
                Spacer(minLength: 4 * u)
                Text(job.state.isOver ? "took " + job.length(at: now) : job.length(at: now)).font(s.big(5.6 * u, .medium)).monospacedDigit().foregroundStyle(ink.opacity(0.8))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Light that travels around the edges and leaves the middle alone.
struct EdgeGlow: View {
    let color: Color
    var animate = true
    @State private var turn = false

    var body: some View {
        GeometryReader { geo in
            let side = max(geo.size.width, geo.size.height) * 1.5, wide = min(geo.size.width, geo.size.height) * 0.1
            AngularGradient(stops: [.init(color: color, location: 0), .init(color: color.opacity(0.25), location: 0.2), .init(color: color.opacity(0.9), location: 0.5), .init(color: color.opacity(0.25), location: 0.7), .init(color: color, location: 1)], center: .center)
                .frame(width: side, height: side).rotationEffect(.degrees(turn ? 360 : 0)).frame(width: geo.size.width, height: geo.size.height)
                .mask {
                    ZStack {
                        Rectangle()
                        RoundedRectangle(cornerRadius: wide * 1.6, style: .continuous).padding(wide).blur(radius: wide * 0.62).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
        }
        .allowsHitTesting(false)
        .onAppear { if animate { withAnimation(.linear(duration: 10).repeatForever(autoreverses: false)) { turn = true } } }
    }
}

struct NoteLook: View {
    let c: DeskContext
    var body: some View {
        Text(c.store.s.note.isEmpty ? "Write a note in Settings" : c.store.s.note).font(c.style.big(40 * c.u, .bold)).foregroundStyle(c.style.text)
            .multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.1).padding(9 * c.u)
    }
}

/// Any look, given its space.
struct DeskLookView: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date

    var body: some View {
        Group {
            switch look.face {
            case .clock: ClockLook(c: c, look: look, now: now)
            case .analog: AnalogLook(c: c, look: look, now: now)
            case .world: WorldLook(c: c, look: look, now: now)
            case .music: MusicLook(c: c, look: look, now: now)
            case .boardA, .boardB, .boardC: BoardView(c: c, board: c.store.s.boards[look.face.board ?? 0], now: now)
            case .calendar: DayLook(c: c, look: look, now: now)
            case .weather: WeatherLook(c: c, look: look, now: now)
            case .photos: PhotoLook(c: c, look: look, now: now)
            case .timers: TimerLook(c: c, look: look, now: now)
            case .streak: StreakLook(c: c)
            case .note: NoteLook(c: c)
            case .buddy: FriendLook(c: c)
            case .jobs: JobsLook(c: c, look: look, now: now)
            }
        }
        .frame(width: c.size.width, height: c.size.height)
        .clipped()
    }
}
