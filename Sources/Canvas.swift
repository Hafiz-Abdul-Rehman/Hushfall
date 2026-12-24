import AppKit
import Metal
import QuartzCore
import SpriteKit

/// What a layer of the desktop is drawn on. SKView would keep three screen-sized buffers and a clock of its own for every
/// layer, and run them whether or not anything had changed. A canvas keeps two, and draws only when it is told to.
final class Canvas: NSView {
    static let device = MTLCreateSystemDefaultDevice()!
    static let queue = device.makeCommandQueue()!

    private let metal = CAMetalLayer()
    private let renderer = SKRenderer(device: Canvas.device)
    private let scene: SKScene
    private let ready = DispatchSemaphore(value: 2)
    /// Falling snow, drawn behind and in front of the scene.
    var flurry: Flurry?
    var press: ((CGPoint, NSEvent) -> Void)?, drag: ((CGPoint, NSEvent) -> Void)?, release: ((CGPoint, NSEvent) -> Void)?

    init(frame: NSRect, scene: SKScene) {
        self.scene = scene
        super.init(frame: frame)
        metal.device = Canvas.device
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = false
        metal.maximumDrawableCount = 2
        metal.framebufferOnly = true
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        scene.backgroundColor = .clear
        scene.scaleMode = .fill
        renderer.scene = scene
        renderer.ignoresSiblingOrder = true
        fit(NSScreen.screens.first?.backingScaleFactor ?? 2)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer { metal }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidChangeBackingProperties() { fit(window?.backingScaleFactor ?? metal.contentsScale) }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); fit(metal.contentsScale) }

    private func fit(_ k: CGFloat) {
        metal.contentsScale = k
        let s = CGSize(width: max(1, bounds.width * k), height: max(1, bounds.height * k))
        if metal.drawableSize != s { metal.drawableSize = s }
    }

    private func spot(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func mouseDown(with e: NSEvent) { press?(spot(e), e) }
    override func mouseDragged(with e: NSEvent) { drag?(spot(e), e) }
    override func mouseUp(with e: NSEvent) { release?(spot(e), e) }

    /// Moves the scene on to this moment and shows it.
    func draw(at time: TimeInterval) {
        renderer.update(atTime: time)
        // the last two pictures are still on their way: this one would only make a queue
        guard ready.wait(timeout: .now()) == .success else { return }
        autoreleasepool {
            guard let drawable = metal.nextDrawable(), let commands = Canvas.queue.makeCommandBuffer() else { ready.signal(); return }
            guard paint(drawable.texture, commands) else { ready.signal(); return }
            commands.present(drawable)
            commands.addCompletedHandler { [ready] _ in ready.signal() }
            commands.commit()
        }
    }

    private func paint(_ picture: MTLTexture, _ commands: MTLCommandBuffer) -> Bool {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = picture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        let box = CGRect(origin: .zero, size: metal.drawableSize)
        flurry?.draw(.behind, with: e, size: bounds.size)
        renderer.render(withViewport: box, renderCommandEncoder: e, renderPassDescriptor: pass, commandQueue: Canvas.queue)
        e.setViewport(MTLViewport(originX: 0, originY: 0, width: box.width, height: box.height, znear: 0, zfar: 1))
        e.setScissorRect(MTLScissorRect(x: 0, y: 0, width: Int(box.width), height: Int(box.height)))
        flurry?.draw(.before, with: e, size: bounds.size)
        e.endEncoding()
        return true
    }

    /// Development aid: what is on the canvas right now, as a picture.
    func snapshot() -> CGImage? {
        let w = Int(metal.drawableSize.width), h = Int(metal.drawableSize.height)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = .renderTarget; d.storageMode = .shared
        guard let picture = Canvas.device.makeTexture(descriptor: d), let commands = Canvas.queue.makeCommandBuffer(), paint(picture, commands) else { return nil }
        commands.commit(); commands.waitUntilCompleted()
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: metal.colorspace!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        picture.getBytes(c.data!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return c.makeImage()
    }
}

/// Every flake in the sky as one drawing: a list of places handed to the GPU, instead of a node for each.
final class Flurry {
    struct Fleck {
        var at: SIMD2<Float>, half: SIMD2<Float>, turn: SIMD2<Float>, alpha: Float, tile: Float
    }
    enum Depth: Int { case behind, before }
    private static let most = 4096, side = 64

    private var lists: [[Fleck]] = [[], []]
    private let trays: [MTLBuffer], sheet: MTLTexture, state: MTLRenderPipelineState
    private var turn = 0, spans: [Range<Int>] = [0..<0, 0..<0], fresh = true

    init(tiles: [CGImage]) {
        let device = Canvas.device, side = Flurry.side
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray; d.pixelFormat = .bgra8Unorm; d.width = side; d.height = side; d.arrayLength = tiles.count
        d.mipmapLevelCount = 5
        sheet = device.makeTexture(descriptor: d)!
        for (i, image) in tiles.enumerated() {
            for level in 0..<5 {
                let n = side >> level, c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                     bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
                c.interpolationQuality = .high
                c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
                sheet.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: level, slice: i, withBytes: c.data!, bytesPerRow: n * 4, bytesPerImage: n * n * 4)
            }
        }
        trays = (0..<3).map { _ in device.makeBuffer(length: Flurry.most * MemoryLayout<Fleck>.stride, options: .storageModeShared)! }
        let library = try! device.makeLibrary(source: Flurry.source, options: nil)
        let p = MTLRenderPipelineDescriptor()
        p.vertexFunction = library.makeFunction(name: "place"); p.fragmentFunction = library.makeFunction(name: "paint")
        let c = p.colorAttachments[0]!
        c.pixelFormat = .bgra8Unorm; c.isBlendingEnabled = true
        c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
        c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        state = try! device.makeRenderPipelineState(descriptor: p)
    }

    func begin() { lists[0].removeAll(keepingCapacity: true); lists[1].removeAll(keepingCapacity: true); fresh = true }
    @inline(__always) func add(_ f: Fleck, _ depth: Depth) { lists[depth.rawValue].append(f) }

    func draw(_ depth: Depth, with e: MTLRenderCommandEncoder, size: CGSize) {
        if fresh {
            fresh = false
            turn = (turn + 1) % 3
            var n = 0
            for i in 0...1 {
                let count = min(lists[i].count, Flurry.most - n)
                lists[i].withUnsafeBytes { if count > 0 { (trays[turn].contents() + n * MemoryLayout<Fleck>.stride).copyMemory(from: $0.baseAddress!, byteCount: count * MemoryLayout<Fleck>.stride) } }
                spans[i] = n..<(n + count)
                n += count
            }
        }
        let span = spans[depth.rawValue]
        guard !span.isEmpty else { return }
        var room = SIMD2(Float(size.width), Float(size.height))
        e.setRenderPipelineState(state)
        e.setCullMode(.none)
        e.setVertexBuffer(trays[turn], offset: 0, index: 0)
        e.setVertexBytes(&room, length: 8, index: 1)
        e.setFragmentTexture(sheet, index: 0)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: span.count, baseInstance: span.lowerBound)
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Fleck { float2 at, half_, turn; float alpha, tile; };
    struct Corner { float4 position [[position]]; float2 uv; float alpha [[flat]]; uint tile [[flat]]; };
    vertex Corner place(uint v [[vertex_id]], uint i [[instance_id]], constant Fleck *all [[buffer(0)]], constant float2 &room [[buffer(1)]]) {
        Fleck f = all[i];
        float2 c = float2(v & 1, v >> 1) * 2 - 1, q = c * f.half_;
        float2 p = f.at + float2(q.x * f.turn.x - q.y * f.turn.y, q.x * f.turn.y + q.y * f.turn.x);
        return { float4(p / room * 2 - 1, 0, 1), float2(c.x, -c.y) * 0.5 + 0.5, f.alpha, uint(f.tile) };
    }
    fragment float4 paint(Corner in [[stage_in]], texture2d_array<float> sheet [[texture(0)]]) {
        constexpr sampler s(filter::linear, mip_filter::linear, max_anisotropy(8), address::clamp_to_edge);
        return sheet.sample(s, in.uv, in.tile) * in.alpha;
    }
    """
}
