import Metal
import MetalKit
import simd
import FortressCore

struct SpriteInstance {
    var posSize: SIMD4<Float>
    var uv: SIMD4<Float>
    var color: SIMD4<Float>
    var extra: SIMD4<Float>
}

/// Two display modes reserved for the collection's F12 toggle.
/// v0.1 locks the game to `.micro` (authentic BBC Micro MODE 1); `.modern` is Stage 2.
enum DisplayMode: Int, CaseIterable {
    case modern = 0, micro = 2

    var title: String {
        switch self {
        case .modern: return "HI-RES"
        case .micro: return "BBC MICRO"
        }
    }
}

final class FrameData {
    var world: [SpriteInstance] = []
    var hudSprites: [SpriteInstance] = []
    var hud: [SpriteInstance] = []
    var overlay: [SpriteInstance] = []
    var worldXform = SIMD4<Float>(0, 0, 1, 1)
    var hudXform = SIMD4<Float>(0, 0, 1, 1)
    var overlayXform = SIMD4<Float>(0, 0, 1, 1)
    var picturePx = SIMD4<Float>(0, 0, 0, 0)
    var clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

    func reset() {
        world.removeAll(keepingCapacity: true)
        hudSprites.removeAll(keepingCapacity: true)
        hud.removeAll(keepingCapacity: true)
        overlay.removeAll(keepingCapacity: true)
    }
}

final class Renderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let atlas: Atlas
    private(set) var atlasTexture: MTLTexture!
    private var worldPSO: MTLRenderPipelineState!
    private var overlayPSO: MTLRenderPipelineState!
    private var nearestSampler: MTLSamplerState!
    private var linearSampler: MTLSamplerState!

    private let maxInstances = 16_384
    private var instanceBuffers: [MTLBuffer] = []
    private var bufferIndex = 0
    private let inflight = DispatchSemaphore(value: 3)

    let outputFormat: MTLPixelFormat = .bgra8Unorm_srgb

    init?(device: MTLDevice) {
        self.device = device
        guard let q = device.makeCommandQueue() else { return nil }
        queue = q
        atlas = Atlas.build()
        do {
            try buildPipelines()
        } catch {
            NSLog("Fortress: shader build failed: \(error)")
            return nil
        }
        atlasTexture = makeAtlasTexture()
        for _ in 0..<3 {
            guard let b = device.makeBuffer(
                length: MemoryLayout<SpriteInstance>.stride * maxInstances,
                options: .storageModeShared
            ) else { return nil }
            instanceBuffers.append(b)
        }
    }

    private func buildPipelines() throws {
        let lib = try device.makeLibrary(source: shaderSource, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = lib.makeFunction(name: "sprite_vert")
        desc.fragmentFunction = lib.makeFunction(name: "sprite_frag")
        desc.colorAttachments[0].pixelFormat = outputFormat
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].rgbBlendOperation = .add
        desc.colorAttachments[0].alphaBlendOperation = .add
        desc.colorAttachments[0].sourceRGBBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

        worldPSO = try device.makeRenderPipelineState(descriptor: desc)
        overlayPSO = worldPSO

        let nsd = MTLSamplerDescriptor()
        nsd.minFilter = .nearest
        nsd.magFilter = .nearest
        nsd.sAddressMode = .clampToEdge
        nsd.tAddressMode = .clampToEdge
        nearestSampler = device.makeSamplerState(descriptor: nsd)

        let lsd = MTLSamplerDescriptor()
        lsd.minFilter = .linear
        lsd.magFilter = .linear
        lsd.sAddressMode = .clampToEdge
        lsd.tAddressMode = .clampToEdge
        linearSampler = device.makeSamplerState(descriptor: lsd)
    }

    private func makeAtlasTexture() -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb,
            width: atlas.size,
            height: atlas.size,
            mipmapped: false
        )
        desc.usage = .shaderRead
        let tex = device.makeTexture(descriptor: desc)!
        atlas.pixels.withUnsafeBytes { raw in
            tex.replace(
                region: MTLRegionMake2D(0, 0, atlas.size, atlas.size),
                mipmapLevel: 0,
                withBytes: raw.baseAddress!,
                bytesPerRow: atlas.size * 4
            )
        }
        return tex
    }

    func render(frame: FrameData, to target: MTLTexture, commandBuffer cb: MTLCommandBuffer, useSemaphore: Bool = true) {
        if useSemaphore {
            inflight.wait()
            cb.addCompletedHandler { [weak self] _ in self?.inflight.signal() }
        }

        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = target
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].storeAction = .store
        rpd.colorAttachments[0].clearColor = frame.clearColor

        guard let enc = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }
        let buf = instanceBuffers[bufferIndex]
        bufferIndex = (bufferIndex + 1) % instanceBuffers.count
        let ptr = buf.contents().bindMemory(to: SpriteInstance.self, capacity: maxInstances)
        var cursor = 0

        func drawBatch(_ items: [SpriteInstance], xform: SIMD4<Float>, viewport: MTLViewport, sampler: MTLSamplerState) {
            guard !items.isEmpty else { return }
            let count = min(items.count, maxInstances - cursor)
            guard count > 0 else { return }
            items.withUnsafeBufferPointer { src in
                ptr.advanced(by: cursor).update(from: src.baseAddress!, count: count)
            }
            var xf = xform
            enc.setViewport(viewport)
            enc.setRenderPipelineState(worldPSO)
            enc.setVertexBuffer(buf, offset: cursor * MemoryLayout<SpriteInstance>.stride, index: 0)
            enc.setVertexBytes(&xf, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            enc.setFragmentTexture(atlasTexture, index: 0)
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: count)
            cursor += count
        }

        let fullVP = MTLViewport(originX: 0, originY: 0, width: Double(target.width), height: Double(target.height), znear: 0, zfar: 1)
        let picVP: MTLViewport
        if frame.picturePx.z > 0 && frame.picturePx.w > 0 {
            picVP = MTLViewport(
                originX: Double(frame.picturePx.x),
                originY: Double(frame.picturePx.y),
                width: Double(frame.picturePx.z),
                height: Double(frame.picturePx.w),
                znear: 0, zfar: 1
            )
        } else {
            picVP = fullVP
        }

        // World (nearest-neighbour for razor-sharp authentic BBC MODE 1 pixels)
        drawBatch(frame.world, xform: frame.worldXform, viewport: picVP, sampler: nearestSampler)
        // HUD / text pages inside the 4:3 picture (linear for clean crisp text)
        drawBatch(frame.hud, xform: frame.hudXform, viewport: picVP, sampler: linearSampler)
        // Crisp pixel-art sprites rendered on top of HUD bands/pages (nearest-neighbour)
        drawBatch(frame.hudSprites, xform: frame.hudXform, viewport: picVP, sampler: nearestSampler)
        // Red BBC function-key strip across the full window target
        drawBatch(frame.overlay, xform: frame.overlayXform, viewport: fullVP, sampler: linearSampler)

        enc.endEncoding()
    }
}
