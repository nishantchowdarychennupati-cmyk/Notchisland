import AVFoundation
import MetalKit
import SwiftUI

/// Whatever is behind the faces: the palette, something that moves, a photo or a silent film.
struct DeskBackdropView: View {
    let c: DeskContext
    // (Watched here: the context alone looks the same to SwiftUI after a setting has changed.)
    @ObservedObject private var store = DeskStore.shared

    var body: some View {
        let s = store.s, style = c.style
        ZStack {
            style.back
            if !style.night {
                switch s.backdrop {
                case .none: EmptyView()
                case .photo: if let image = BackdropPhoto.shared.image(s.backdropPath) { Color.clear.overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }.clipped().blur(radius: s.backdropBlur * 40, opaque: true); style.back.opacity(s.backdropDim) }
                case .video: if !c.isStill { LoopingFilm(path: s.backdropPath, moving: c.animate).blur(radius: s.backdropBlur * 40, opaque: true); style.back.opacity(s.backdropDim) }
                default:
                    MovingBackdrop(kind: s.backdrop, back: NSColor(style.back), accent: NSColor(style.accent), moving: c.animate && !ProcessInfo.processInfo.isLowPowerModeEnabled && !(c.model.battery.hasBattery && !c.model.battery.isPluggedIn && c.model.battery.level < 20))
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// Keeps the chosen photo ready.
final class BackdropPhoto {
    static let shared = BackdropPhoto()
    private var path = "", kept: NSImage?
    func image(_ wanted: String) -> NSImage? {
        if wanted != path {
            path = wanted
            kept = nil
            if let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: wanted) as CFURL, nil),
               let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2600] as CFDictionary) { kept = NSImage(cgImage: cg, size: .zero) }
        }
        return kept
    }
}

private struct LoopingFilm: NSViewRepresentable {
    let path: String
    let moving: Bool
    func makeNSView(context: Context) -> Film { Film() }
    func updateNSView(_ view: Film, context: Context) { view.show(path, moving: moving) }
    static func dismantleNSView(_ view: Film, coordinator: ()) { view.show("", moving: false) }

    final class Film: NSView {
        private let screen = AVPlayerLayer()
        private var player: AVQueuePlayer?, loop: AVPlayerLooper?, path = ""
        init() { super.init(frame: .zero); wantsLayer = true; screen.videoGravity = .resizeAspectFill; layer?.addSublayer(screen) }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        override func layout() { super.layout(); screen.frame = bounds }
        func show(_ new: String, moving: Bool) {
            if new != path {
                path = new
                player?.pause()
                (player, loop) = (nil, nil)
                if !new.isEmpty {
                    let p = AVQueuePlayer()
                    p.isMuted = true
                    p.preventsDisplaySleepDuringVideoPlayback = false
                    loop = AVPlayerLooper(player: p, templateItem: AVPlayerItem(url: URL(fileURLWithPath: new)))
                    player = p
                }
                screen.player = player
            }
            moving ? player?.play() : player?.pause()
        }
    }
}

/// Five small shaders, drawn at a fraction of the screen's size and enlarged: they're soft anyway.
struct MovingBackdrop: NSViewRepresentable {
    let kind: DeskBackdrop
    let back: NSColor, accent: NSColor
    let moving: Bool

    func makeNSView(context: Context) -> Canvas { Canvas() }
    func updateNSView(_ view: Canvas, context: Context) { view.set(kind: kind, back: back, accent: accent, moving: moving) }

    final class Canvas: MTKView, MTKViewDelegate {
        private struct Values { var size = SIMD2<Float>(1, 1), time: Float = 0, pad: Float = 0; var back = SIMD4<Float>(0, 0, 0, 1), accent = SIMD4<Float>(1, 1, 1, 1) }
        private static let shared: (device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary)? = {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = try? device.makeLibrary(source: source, options: nil) else { return nil }
            return (device, queue, library)
        }()
        private var values = Values(), pipeline: MTLRenderPipelineState?, kind: DeskBackdrop?, begun = CACurrentMediaTime()

        init() {
            super.init(frame: .zero, device: Self.shared?.device)
            delegate = self
            preferredFramesPerSecond = 24
            autoResizeDrawable = false
            layer?.magnificationFilter = .linear
            begun -= Double.random(in: 20...400)
        }
        @available(*, unavailable) required init(coder: NSCoder) { fatalError("not used") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func set(kind: DeskBackdrop, back: NSColor, accent: NSColor, moving: Bool) {
            func vector(_ c: NSColor) -> SIMD4<Float> { let c = c.usingColorSpace(.sRGB) ?? .black; return SIMD4(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1) }
            (values.back, values.accent) = (vector(back), vector(accent))
            if kind != self.kind, let shared = Self.shared {
                self.kind = kind
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = shared.library.makeFunction(name: "whole")
                d.fragmentFunction = shared.library.makeFunction(name: "bg_" + kind.rawValue)
                d.colorAttachments[0].pixelFormat = colorPixelFormat
                pipeline = try? shared.device.makeRenderPipelineState(descriptor: d)
            }
            // Still pictures are drawn once, and again only when something changes.
            isPaused = !moving || kind == .grain
            enableSetNeedsDisplay = isPaused
            needsDisplay = true
        }

        override func layout() {
            super.layout()
            let fine: CGFloat = kind == .grain || kind == .rain ? 1 : 0.34, wide = max(bounds.width, 2) * fine, scale = min(1400 / wide, 1)
            drawableSize = CGSize(width: max(wide * scale, 2), height: max(bounds.height * fine * scale, 2))
            needsDisplay = true
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            guard let shared = Self.shared, let pipeline, let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let buffer = shared.queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            values.size = SIMD2(Float(drawableSize.width), Float(drawableSize.height))
            values.time = Float(CACurrentMediaTime() - begun)
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&values, length: MemoryLayout<Values>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }

        private static let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct V { float2 size; float time; float pad; float4 back; float4 accent; };
        struct P { float4 at [[position]]; };
        vertex P whole(uint i [[vertex_id]]) { float2 q = float2((i << 1) & 2, i & 2); return P{float4(q * 2 - 1, 0, 1)}; }
        float hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
        float noise(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f); return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y); }
        float fbm(float2 p) { float a = .5, s = 0; for (int i = 0; i < 4; i++) { s += a * noise(p); p = p * 2.03 + 17.1; a *= .5; } return s; }
        float3 turn(float3 c, float a) { const float3 k = float3(.57735); return c * cos(a) + cross(k, c) * sin(a) + k * dot(k, c) * (1 - cos(a)); }

        fragment float4 bg_aurora(P in [[stage_in]], constant V &v [[buffer(0)]]) {
            float2 u = in.at.xy / v.size; float x = u.x * v.size.x / v.size.y, t = v.time * .05; float3 c = v.back.rgb;
            for (int i = 0; i < 3; i++) {
                float n = fbm(float2(x * (1.1 + i * .4) + t * (1 + i * .3), t * .7 + i * 9.3)); float line = .16 + .2 * i + n * .42;
                float glow = exp(-abs(u.y - line) * (u.y > line ? 5.5 : 15.0)) * (.55 + .45 * fbm(float2(x * 9 + t * 4, i * 3.1)));
                c = mix(c, clamp(turn(v.accent.rgb, (i - 1) * 1.1 + sin(t + i) * .3), 0, 1), glow * .5 * (.7 + .3 * sin(v.time * .2 + i * 2)));
            }
            return float4(c, 1);
        }
        fragment float4 bg_mesh(P in [[stage_in]], constant V &v [[buffer(0)]]) {
            float2 u = in.at.xy / v.size; u.x *= v.size.x / v.size.y; float t = v.time * .07;
            float2 q = float2(fbm(u * 1.3 + t), fbm(u * 1.3 - t + 5.2)); float n = fbm(u * 1.1 + q * 1.9 + t * .4);
            float3 a = turn(v.accent.rgb, -.9), b = turn(v.accent.rgb, .9);
            float3 c = mix(v.back.rgb, a, smoothstep(.25, .8, n) * .7); c = mix(c, b, smoothstep(.35, .85, q.x) * .5); c = mix(c, v.back.rgb, smoothstep(.45, .9, q.y) * .6);
            return float4(clamp(c, 0, 1), 1);
        }
        fragment float4 bg_lights(P in [[stage_in]], constant V &v [[buffer(0)]]) {
            float2 u = in.at.xy / v.size; float r = v.size.x / v.size.y; u.x *= r; float3 c = v.back.rgb;
            for (int i = 0; i < 22; i++) {
                float a = hash(float2(i, 3.1)), b = hash(float2(i, 7.7)), z = hash(float2(i, 1.9)); float s = mix(.03, .15, z * z);
                float2 p = float2(fract(a + v.time * .004 * (b - .5)) * (r + .4) - .2, fract(b - v.time * .006 * (.4 + z)) * 1.4 - .2); p.x += sin(v.time * .12 + i) * .03;
                float d = length(u - p), disc = smoothstep(s, s * .8, d) * (.55 + .45 * smoothstep(s * .3, s, d));
                c += clamp(turn(v.accent.rgb, (a - .5) * 2.2), 0, 1) * disc * .2 * (.5 + .5 * sin(v.time * .3 + i * 1.7));
            }
            return float4(clamp(c, 0, 1), 1);
        }
        fragment float4 bg_rain(P in [[stage_in]], constant V &v [[buffer(0)]]) {
            float2 u = in.at.xy / v.size; float r = v.size.x / v.size.y; float2 p = float2(u.x * r, u.y), bend = 0; float shine = 0;
            for (int l = 0; l < 3; l++) {
                float k = 9 + l * 7; float2 g = p * float2(k, k * .5); float col = floor(g.x), speed = .12 + .25 * hash(float2(col, l)); g.y -= v.time * speed * (l == 0 ? 1.0 : .35) + hash(float2(col, l + 4)) * 9;
                float2 id = floor(g), f = fract(g) - .5; float h = hash(id + l * 3.7); if (h < .45) continue;
                f.x += (h - .72) * .7; f.y *= 2; float size = .1 + .16 * fract(h * 13), d = length(f * float2(1, .8)), drop = smoothstep(size, size * .55, d); bend += f * drop * .7; shine += drop * smoothstep(size * .7, 0, length(f + float2(.05, .1))) * .3;
            }
            float2 w = p + bend; float t = v.time * .03; float3 c = v.back.rgb * .85;
            for (int i = 0; i < 9; i++) { float2 q = float2(hash(float2(i, 2)) * r, .25 + .65 * hash(float2(i, 5))); float d = length((w - q) * float2(1, 1.2)); c += clamp(turn(v.accent.rgb, (hash(float2(i, 8)) - .5) * 2.6), 0, 1) * exp(-d * d * 34) * .42 * (.8 + .2 * sin(t * 9 + i)); }
            return float4(clamp(c + shine * .6, 0, 1), 1);
        }
        fragment float4 bg_grain(P in [[stage_in]], constant V &v [[buffer(0)]]) {
            float2 u = in.at.xy; float f = fbm(u * .012) * .5 + noise(u * float2(.9, .08)) * .16 + hash(u) * .34; float3 c = v.back.rgb + (f - .5) * .085; float2 q = in.at.xy / v.size - .5; return float4(clamp(c * (1 - dot(q, q) * .32), 0, 1), 1);
        }
        """
    }
}
