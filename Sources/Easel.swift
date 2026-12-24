import Metal
import SceneKit
import SpriteKit

/// Draws one 3D friend into a small picture of its own and hands it to SpriteKit.
/// SK3DNode would do this with buffers the size of the whole screen for every friend, and without antialiasing.
final class Easel {
    let sprite = SKSpriteNode()
    var size = CGSize.zero { didSet { if size != oldValue { setUp() } } }

    private static let device = MTLCreateSystemDefaultDevice()
    private static let queue = device?.makeCommandQueue()
    private static let density: CGFloat = 2

    private let renderer: SCNRenderer
    private var pass: MTLRenderPassDescriptor?
    private var picture: MTLTexture?
    private var trays: [MTLBuffer] = []
    /// What SpriteKit shows. It is the same one all along, only its pixels change: a new one for every picture cost more than drawing it.
    private var shown: SKMutableTexture?
    private var turn = 0
    private var pixels = (w: 0, h: 0)
    /// Pictures on their way to the screen. One may be drawn while the last is being shown, no more.
    private var underway = 0, since: TimeInterval = 0
    private var edition = 0
    /// The very first picture builds the shaders, which can take half a second, so it is made away from the main thread.
    /// The model must hold still until it is done.
    private(set) var warming = false
    private var warm = false
    private static let kiln = DispatchQueue(label: "hushfall.kiln", qos: .userInitiated)

    init(scene: SCNScene, camera: SCNNode) {
        renderer = SCNRenderer(device: Easel.device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        renderer.autoenablesDefaultLighting = false
    }

    private func setUp() {
        guard let device = Easel.device, size.width > 1 else { return }
        let w = Int(ceil(size.width * Easel.density)), h = Int(ceil(size.height * Easel.density))
        pixels = (w, h)
        edition += 1
        underway = 0
        func make(_ format: MTLPixelFormat, samples: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
            d.usage = .renderTarget
            d.storageMode = .private
            if samples > 1 {
                d.textureType = .type2DMultisample
                d.sampleCount = samples
                // on Apple silicon the samples never leave the chip's tile memory
                if device.supportsFamily(.apple1) { d.storageMode = .memoryless }
            }
            return device.makeTexture(descriptor: d)
        }
        picture = make(.rgba8Unorm, samples: 1)
        trays = (0..<3).compactMap { _ in device.makeBuffer(length: w * h * 4, options: .storageModeShared) }
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = make(.rgba8Unorm, samples: 4)
        p.colorAttachments[0].resolveTexture = picture
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.depthAttachment.texture = make(.depth32Float, samples: 4)
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = 1
        p.depthAttachment.storeAction = .dontCare
        pass = p
        shown = SKMutableTexture(size: CGSize(width: w, height: h))
        shown?.filteringMode = .linear
        sprite.size = size
        sprite.isHidden = true       // nothing to show until the first picture arrives
    }

    /// Starts a new picture. False when it has to wait for the ones before it.
    func draw() -> Bool {
        guard !warming else { return false }
        let now = CACurrentMediaTime()
        if underway >= 2 {
            guard now - since > 0.5 else { return false }
            underway = 0; edition += 1
        }
        guard let pass, let picture, trays.count == 3, let commands = Easel.queue?.makeCommandBuffer() else { return false }
        turn = (turn + 1) % 3
        let bytes = trays[turn]
        underway += 1
        since = now
        let (w, h) = pixels, edition = edition, renderer = renderer
        let paint = { [weak self] in
            SCNTransaction.flush()
            renderer.render(atTime: now, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: commands, passDescriptor: pass)
            guard let copy = commands.makeBlitCommandEncoder() else { return }
            copy.copy(from: picture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: w, height: h, depth: 1),
                      to: bytes, destinationOffset: 0, destinationBytesPerRow: w * 4, destinationBytesPerImage: w * h * 4)
            copy.endEncoding()
            commands.addCompletedHandler { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, self.edition == edition else { return }
                    self.underway -= 1
                    guard let shown = self.shown else { return }
                    shown.modifyPixelData { to, length in
                        guard let to, length >= w * h * 4 else { return }
                        // SpriteKit counts its rows from the bottom
                        for y in 0..<h { memcpy(to + (h - 1 - y) * w * 4, bytes.contents() + y * w * 4, w * 4) }
                    }
                    if self.sprite.texture !== shown { self.sprite.texture = shown }
                    self.sprite.isHidden = false
                }
            }
            commands.commit()
        }
        if warm { paint(); return true }
        let rehearse = {
            SCNTransaction.flush()
            guard let trial = Easel.queue?.makeCommandBuffer() else { return }
            renderer.render(atTime: now, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: trial, passDescriptor: pass)
            trial.commit()
            trial.waitUntilCompleted()
        }
        warming = true
        let scene = renderer.scene
        Easel.kiln.async { [weak self] in
            // every face it can make, once, so that none has to be built the moment it is first pulled
            var hidden: [SCNNode] = [], clear: [SCNNode] = []
            scene?.rootNode.enumerateHierarchy { n, _ in
                if n.isHidden { hidden.append(n) }
                if n.opacity < 0.01 { clear.append(n) }
            }
            hidden.forEach { $0.isHidden = false }
            clear.forEach { $0.opacity = 0.5 }
            rehearse()
            hidden.forEach { $0.isHidden = true }
            clear.forEach { $0.opacity = 0 }
            paint()
            DispatchQueue.main.async { self?.warming = false; self?.warm = true }
        }
        return true
    }
}
