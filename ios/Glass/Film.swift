import Metal
import QuartzCore
import simd

/// Draws the backgrounds in film.metal. The color is drawn small, because all of it is soft, then stretched to the
/// window with the grain on top. nil if this device can't, and then only the shapes are offered.
final class Film: @unchecked Sendable {
    static let shared = Film()
    struct Look: Hashable { var scene: Backdrop, inks: Inks, tune: Tune }

    let device: MTLDevice
    private let queue: MTLCommandQueue, paint: MTLRenderPipelineState, develop: MTLRenderPipelineState, sky: MTLRenderPipelineState, lamp: MTLRenderPipelineState

    private init?() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
        #if os(macOS)
        // Compiled by mac/Resources/lens.sh. Xcode compiles it into the iPhone app.
        guard let url = Bundle.main.url(forResource: "film", withExtension: "metallib"), let lib = try? d.makeLibrary(URL: url) else { return nil }
        #else
        guard let lib = d.makeDefaultLibrary() else { return nil }
        #endif
        func pipe(_ name: String, _ f: MTLPixelFormat, over: Bool = false) -> MTLRenderPipelineState? {
            let p = MTLRenderPipelineDescriptor(); p.vertexFunction = lib.makeFunction(name: over ? "lamp_corner" : "film_corner"); p.fragmentFunction = lib.makeFunction(name: name); p.colorAttachments[0].pixelFormat = f
            // A light with no alpha only adds to what's behind it.
            if over, let c = p.colorAttachments[0] { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .one }
            return try? d.makeRenderPipelineState(descriptor: p)
        }
        guard let a = pipe("film_paint", .rgba16Float), let b = pipe("film_develop", .bgra8Unorm), let s = pipe("sky_paint", .rgba16Float), let l = pipe("lamp_paint", .rgba16Float, over: true) else { return nil }
        device = d; queue = q; paint = a; develop = b; sky = s; lamp = l
    }

    /// The lights hung last, for the window and for the small pictures in Settings.
    private var hung: [String: [Sky.Lamp]] = [:]
    private let lock = NSLock()
    private func lamps(_ b: Backdrop, _ w: Double, _ h: Double, _ dark: Bool) -> [Sky.Lamp] {
        let key = "\(b.rawValue) \(Int(w)) \(Int(h)) \(dark)"
        return lock.withLock { if let l = hung[key] { return l }; if hung.count > 40 { hung = [:] }; let l = Sky.lamps(b, w, h, dark: dark); hung[key] = l; return l }
    }
    /// What the shader needs for a seasonal background, and its lights, two lines each. `size` is the window in points.
    private func sky(_ l: Look, _ s: Sky, _ t: Double, _ size: CGSize, _ k: Float) -> (u: [SIMD4<Float>], lamps: [SIMD4<Float>]) {
        let n = l.tune, dark = l.inks.dark, half = s.half(dark), up = Float(0.4 + n.color * 1.2), W = Double(size.width), H = Double(size.height), far = max(W, H)
        func color(_ c: UInt32, _ a: Double = 0) -> SIMD4<Float> {
            var v = Self.rgb(c); let g = v.x * 0.3 + v.y * 0.59 + v.z * 0.11
            v = simd_clamp(SIMD4(repeating: g) + (v - SIMD4(repeating: g)) * up, SIMD4(repeating: 0), SIMD4(repeating: 1)); v.w = Float(a); return v
        }
        func spot(_ x: Double, _ y: Double, _ r: Double) -> SIMD4<Float> { SIMD4(Float(x) * k, Float(y) * k, Float(r) * k, 0) }
        let small = W < 600, moon = l.scene == .moonlight ? spot(W * 0.84, H * (small ? 0.195 : 0.125), min(W, H) * (small ? 0.1 : 0.085)) : SIMD4<Float>()
        var u = [color(half.top), color(half.bottom)]
        for g in half.glows { u += [color(g.color, g.strength), spot(W * g.x, H * g.y, far * g.size)] }
        u += [moon, SIMD4(k, Float(W) * k, Float(H) * k, 0)]
        let soft = (n.softness - 0.45) * 0.7
        return (u, lamps(l.scene, W, H, dark).flatMap { q -> [SIMD4<Float>] in
            let blur = min(0.9, max(0.05, q.blur + soft)), o = q.strength * (0.8 + 0.2 * sin(t * q.pace + q.start)) * n.opacity
            return [SIMD4(Float(q.x) * k, Float(q.y) * k, Float(q.r) * k, Float(o)), { var c = color(half.lights[q.color]); c.w = Float(blur); return c }()]
        })
    }

    /// Reads a color as three numbers from 0 to 1.
    private static func rgb(_ c: UInt32) -> SIMD4<Float> { SIMD4(Float(c >> 16 & 255), Float(c >> 8 & 255), Float(c & 255), 0) / 255 }
    private static func mix(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ t: Float) -> SIMD4<Float> { a + (b - a) * t }

    /// `small` is kept between frames, so a moving background makes no new textures.
    func draw(_ l: Look, at t: Double, into out: MTLTexture, scale: CGFloat, zoom: CGFloat = 1, small: inout MTLTexture?) -> MTLCommandBuffer? {
        // The map has thin lines and the seasonal ones have small lights, so they're drawn nearly full size.
        let sharp = l.scene == .map || l.scene.sky?.half(l.inks.dark).lights.isEmpty == false, k = min(1, (sharp ? 1.5 : 0.5) / scale), w = max(1, Int(CGFloat(out.width) * k)), h = max(1, Int(CGFloat(out.height) * k))
        if small?.width != w || small?.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private; small = device.makeTexture(descriptor: d)
        }
        guard let small, let b = queue.makeCommandBuffer(), l.inks.film.count == 8, l.inks.shapes.count >= 5 else { return nil }
        let n = l.tune, dark = l.inks.dark
        var c = l.inks.shapes.prefix(5).map(Self.rgb), g = l.inks.film.map(Self.rgb)
        if dark { c[1] = Self.mix(c[1], c[4], 0.28) } else {
            // Black that's only half there is gray, so as the picture gets paler its darkest colors turn to a soft tint instead.
            let pale = Float(min(1, (1 - n.opacity) / 0.55))
            g[3] = Self.mix(g[3], Self.mix(g[2], g[7], 0.55), pale * 0.9); g[4] = Self.mix(g[4], Self.mix(g[5], g[6], 0.5), pale * 0.8)
        }
        var u: [SIMD4<Float>] = [SIMD4(Float(w), Float(h), Float(t), Float(l.scene.drawn ?? 0)), SIMD4(Float(n.color), Float(n.softness), dark ? 1 : 0, Float(n.grain)),
                                 SIMD4(Float(n.opacity), Float(1.5 / scale), Float(out.width), Float(out.height)), Self.rgb(l.inks.paper)]
        var lights: [SIMD4<Float>] = []
        if let s = l.scene.sky {
            let all = sky(l, s, t, CGSize(width: CGFloat(out.width) / scale * zoom, height: CGFloat(out.height) / scale * zoom), Float(k * scale / zoom))
            u += all.u; lights = all.lamps; u += Array(repeating: SIMD4(), count: max(0, 17 - u.count)); u[3].w = l.scene == .rose ? 1 : 0
        } else { u += c + g }
        for (pipe, target) in [(l.scene.sky == nil ? paint : sky, small), (develop, out)] {
            let p = MTLRenderPassDescriptor(); p.colorAttachments[0].texture = target; p.colorAttachments[0].loadAction = .dontCare; p.colorAttachments[0].storeAction = .store
            guard let e = b.makeRenderCommandEncoder(descriptor: p) else { return nil }
            e.setRenderPipelineState(pipe); e.setFragmentBytes(u, length: MemoryLayout<SIMD4<Float>>.stride * u.count, index: 0)
            if target !== small { e.setFragmentTexture(small, index: 0) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if target === small, !lights.isEmpty, let list = device.makeBuffer(bytes: lights, length: MemoryLayout<SIMD4<Float>>.stride * lights.count, options: .storageModeShared) {
                e.setRenderPipelineState(lamp); e.setVertexBytes(u, length: MemoryLayout<SIMD4<Float>>.stride * u.count, index: 0); e.setVertexBuffer(list, offset: 0, index: 1)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: lights.count / 2)
            }
            e.endEncoding()
        }
        return b
    }

    /// A still picture, for Settings.
    func picture(_ l: Look, _ size: CGSize) -> CGImage? {
        let w = Int(size.width * 2), h = Int(size.height * 2), d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = .renderTarget; d.storageMode = .shared
        var small: MTLTexture?
        guard let out = device.makeTexture(descriptor: d), let b = draw(l, at: 40, into: out, scale: 2, zoom: l.scene.sky == nil ? 1 : max(1, 560 / min(size.width, size.height)), small: &small) else { return nil }
        b.commit(); b.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        out.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// A background that's a picture instead of shapes.
class PaintLayer: CAMetalLayer {
    var look: Film.Look
    init(_ look: Film.Look) {
        self.look = look
        super.init()
        pixelFormat = .bgra8Unorm; colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isOpaque = true
        // A new size and its picture land together, so nothing jumps while the window is resized.
        presentsWithTransaction = true
    }
    override init(layer: Any) { look = (layer as! PaintLayer).look; super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    static func make(_ look: Film.Look) -> PaintLayer? { look.scene == .own ? OwnLayer(look) : FilmLayer(film: look) }
    func fit(_ b: CGRect, _ scale: CGFloat, at t: Double) {
        let px = CGSize(width: (b.width * scale).rounded(), height: (b.height * scale).rounded())
        guard px.width > 0, px.height > 0, b != frame || px != drawableSize else { return }
        frame = b; contentsScale = scale; drawableSize = px
        draw(at: t)
    }
    func draw(at t: Double) {}
    func leave(_ after: Double) {
        opacity = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + after + 0.1) { self.removeFromSuperlayer() }
    }
}

/// One of the backgrounds from film.metal.
final class FilmLayer: PaintLayer {
    private var small: MTLTexture?
    init?(film look: Film.Look) {
        guard let film = Film.shared else { return nil }
        super.init(look)
        device = film.device; framebufferOnly = true
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(at t: Double) {
        guard drawableSize.width > 1, superlayer != nil, let film = Film.shared, let d = nextDrawable(), let b = film.draw(look, at: t, into: d.texture, scale: contentsScale, small: &small) else { return }
        b.commit(); b.waitUntilScheduled(); d.present()
    }
}
