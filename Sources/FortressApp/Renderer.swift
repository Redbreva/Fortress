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

struct BackdropUniforms {
    var params = SIMD4<Float>(0, 0, 0, 0)  // x: time, y: scrollZ, z: sectorKind (0/1/2), w: hardLoop
    var res = SIMD4<Float>(1024, 768, 24, 44)
    var isoA = SIMD4<Float>(165, 215, 6.8, -2.7)
    var isoB = SIMD4<Float>(9.4, 6.0, 21, 70)
    var deckBase = SIMD4<Float>(0.22, 0.28, 0.37, 1)
    var deckTrim = SIMD4<Float>(0.72, 0.78, 0.88, 1)
    var skyTop = SIMD4<Float>(0.015, 0.02, 0.06, 1)
    var skyBot = SIMD4<Float>(0.04, 0.06, 0.14, 1)
    var lightPos: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                   SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) =
        (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
    var lightCol: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                   SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) =
        (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)

    mutating func setLight(_ i: Int, pos: SIMD4<Float>, col: SIMD4<Float>) {
        switch i {
        case 0: lightPos.0 = pos; lightCol.0 = col
        case 1: lightPos.1 = pos; lightCol.1 = col
        case 2: lightPos.2 = pos; lightCol.2 = col
        case 3: lightPos.3 = pos; lightCol.3 = col
        case 4: lightPos.4 = pos; lightCol.4 = col
        case 5: lightPos.5 = pos; lightCol.5 = col
        case 6: lightPos.6 = pos; lightCol.6 = col
        case 7: lightPos.7 = pos; lightCol.7 = col
        default: break
        }
    }
}

struct CompositeUniforms {
    var flash = SIMD4<Float>(1, 0.7, 0.4, 0)
    var shake = SIMD4<Float>(0, 0, 0.52, 0.42) // xy offset, z bloom strength, w vignette
}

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
    var backdrop: BackdropUniforms?
    var world: [SpriteInstance] = []
    var worldAdditive: [SpriteInstance] = []
    var hudSprites: [SpriteInstance] = []
    var hud: [SpriteInstance] = []
    var overlay: [SpriteInstance] = []
    var composite = CompositeUniforms()
    var worldXform = SIMD4<Float>(0, 0, 1, 1)
    var hudXform = SIMD4<Float>(0, 0, 1, 1)
    var overlayXform = SIMD4<Float>(0, 0, 1, 1)
    var picturePx = SIMD4<Float>(0, 0, 0, 0)
    var clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

    func reset() {
        backdrop = nil
        world.removeAll(keepingCapacity: true)
        worldAdditive.removeAll(keepingCapacity: true)
        hudSprites.removeAll(keepingCapacity: true)
        hud.removeAll(keepingCapacity: true)
        overlay.removeAll(keepingCapacity: true)
        composite = CompositeUniforms()
    }
}

final class Renderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let atlas: Atlas
    private(set) var atlasTexture: MTLTexture!

    private var backdropPSO: MTLRenderPipelineState!
    private var hdrSpritePSO: MTLRenderPipelineState!
    private var hdrAdditivePSO: MTLRenderPipelineState!
    private var prefilterPSO: MTLRenderPipelineState!
    private var downPSO: MTLRenderPipelineState!
    private var upPSO: MTLRenderPipelineState!
    private var compositePSO: MTLRenderPipelineState!
    private var outputSpritePSO: MTLRenderPipelineState!

    private var nearestSampler: MTLSamplerState!
    private var linearSampler: MTLSamplerState!

    private var sceneTex: MTLTexture?
    private var bloomTex: [MTLTexture] = []
    private var sceneSize = (w: 0, h: 0)

    private let maxInstances = 24_000
    private var instanceBuffers: [MTLBuffer] = []
    private var bufferIndex = 0
    private let inflight = DispatchSemaphore(value: 3)

    let outputFormat: MTLPixelFormat = .bgra8Unorm_srgb
    let hdrFormat: MTLPixelFormat = .rgba16Float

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

        func fsPSO(_ frag: String, format: MTLPixelFormat) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "fullscreenVertex")
            d.fragmentFunction = lib.makeFunction(name: frag)
            d.colorAttachments[0].pixelFormat = format
            return try device.makeRenderPipelineState(descriptor: d)
        }

        func spPSO(format: MTLPixelFormat, additive: Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "sprite_vert")
            d.fragmentFunction = lib.makeFunction(name: "sprite_frag")
            let att = d.colorAttachments[0]!
            att.pixelFormat = format
            att.isBlendingEnabled = true
            att.rgbBlendOperation = .add
            att.alphaBlendOperation = .add
            att.sourceRGBBlendFactor = .one
            att.destinationRGBBlendFactor = additive ? .one : .oneMinusSourceAlpha
            att.sourceAlphaBlendFactor = .one
            att.destinationAlphaBlendFactor = additive ? .one : .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: d)
        }

        backdropPSO = try fsPSO("fortress_backdrop_frag", format: hdrFormat)
        hdrSpritePSO = try spPSO(format: hdrFormat, additive: false)
        hdrAdditivePSO = try spPSO(format: hdrFormat, additive: true)
        prefilterPSO = try fsPSO("bloom_prefilter_frag", format: hdrFormat)
        downPSO = try fsPSO("bloom_down_frag", format: hdrFormat)
        upPSO = try fsPSO("bloom_up_frag", format: hdrFormat)
        compositePSO = try fsPSO("composite_frag", format: outputFormat)
        outputSpritePSO = try spPSO(format: outputFormat, additive: false)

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
            width: atlas.size, height: atlas.size, mipmapped: false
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

    private func ensureHDRTargets(width: Int, height: Int) {
        let w = max(64, width), h = max(64, height)
        if sceneSize.w == w && sceneSize.h == h && sceneTex != nil && bloomTex.count == 4 { return }
        sceneSize = (w, h)
        func mk(_ tw: Int, _ th: Int) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: hdrFormat, width: max(1, tw), height: max(1, th), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)!
        }
        sceneTex = mk(w, h)
        bloomTex = [
            mk(w / 2, h / 2),
            mk(w / 4, h / 4),
            mk(w / 8, h / 8),
            mk(w / 16, h / 16),
        ]
    }

    func render(frame: FrameData, to target: MTLTexture, commandBuffer cb: MTLCommandBuffer, useSemaphore: Bool = true) {
        if useSemaphore {
            inflight.wait()
            cb.addCompletedHandler { [weak self] _ in self?.inflight.signal() }
        }

        let buf = instanceBuffers[bufferIndex]
        bufferIndex = (bufferIndex + 1) % instanceBuffers.count
        let ptr = buf.contents().bindMemory(to: SpriteInstance.self, capacity: maxInstances)
        var cursor = 0

        func encodeSprites(_ enc: MTLRenderCommandEncoder, pso: MTLRenderPipelineState, items: [SpriteInstance], xform: SIMD4<Float>, viewport: MTLViewport, sampler: MTLSamplerState) {
            guard !items.isEmpty else { return }
            let count = min(items.count, maxInstances - cursor)
            guard count > 0 else { return }
            items.withUnsafeBufferPointer { src in
                ptr.advanced(by: cursor).update(from: src.baseAddress!, count: count)
            }
            var xf = xform
            enc.setViewport(viewport)
            enc.setRenderPipelineState(pso)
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

        // If Hi-Res backdrop is provided, run the full linear HDR + 4-level Bloom + ACES composite pipeline!
        if var bgU = frame.backdrop {
            let pw = max(64, Int(picVP.width))
            let ph = max(64, Int(picVP.height))
            ensureHDRTargets(width: pw, height: ph)
            if let sTex = sceneTex, bloomTex.count == 4 {
                let hdrVP = MTLViewport(originX: 0, originY: 0, width: Double(pw), height: Double(ph), znear: 0, zfar: 1)
                let rp = MTLRenderPassDescriptor()
                rp.colorAttachments[0].texture = sTex
                rp.colorAttachments[0].loadAction = .clear
                rp.colorAttachments[0].storeAction = .store
                rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
                if let enc = cb.makeRenderCommandEncoder(descriptor: rp) {
                    enc.setViewport(hdrVP)
                    enc.setRenderPipelineState(backdropPSO)
                    enc.setFragmentBytes(&bgU, length: MemoryLayout<BackdropUniforms>.stride, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

                    encodeSprites(enc, pso: hdrSpritePSO, items: frame.world, xform: frame.worldXform, viewport: hdrVP, sampler: linearSampler)
                    encodeSprites(enc, pso: hdrAdditivePSO, items: frame.worldAdditive, xform: frame.worldXform, viewport: hdrVP, sampler: linearSampler)
                    enc.endEncoding()
                }

                // Bloom prefilter -> downsample chain
                func runFS(_ dst: MTLTexture, pso: MTLRenderPipelineState, src: MTLTexture, texel: SIMD2<Float>? = nil) {
                    let bpd = MTLRenderPassDescriptor()
                    bpd.colorAttachments[0].texture = dst
                    bpd.colorAttachments[0].loadAction = .dontCare
                    bpd.colorAttachments[0].storeAction = .store
                    if let enc = cb.makeRenderCommandEncoder(descriptor: bpd) {
                        enc.setRenderPipelineState(pso)
                        enc.setFragmentTexture(src, index: 0)
                        enc.setFragmentSamplerState(linearSampler, index: 0)
                        if var tx = texel {
                            enc.setFragmentBytes(&tx, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
                        }
                        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                        enc.endEncoding()
                    }
                }
                runFS(bloomTex[0], pso: prefilterPSO, src: sTex)
                for i in 1..<bloomTex.count {
                    let src = bloomTex[i - 1]
                    runFS(bloomTex[i], pso: downPSO, src: src, texel: SIMD2(1 / Float(src.width), 1 / Float(src.height)))
                }
                for i in stride(from: bloomTex.count - 2, through: 0, by: -1) {
                    let src = bloomTex[i + 1]
                    runFS(bloomTex[i], pso: upPSO, src: src, texel: SIMD2(1 / Float(src.width), 1 / Float(src.height)))
                }

                // Composite HDR scene + bloom -> output target, then HUD & BBC function-key strip
                let rpd = MTLRenderPassDescriptor()
                rpd.colorAttachments[0].texture = target
                rpd.colorAttachments[0].loadAction = .clear
                rpd.colorAttachments[0].storeAction = .store
                rpd.colorAttachments[0].clearColor = frame.clearColor
                if let enc = cb.makeRenderCommandEncoder(descriptor: rpd) {
                    var comp = frame.composite
                    enc.setViewport(picVP)
                    enc.setRenderPipelineState(compositePSO)
                    enc.setFragmentTexture(sTex, index: 0)
                    enc.setFragmentTexture(bloomTex[0], index: 1)
                    enc.setFragmentSamplerState(linearSampler, index: 0)
                    enc.setFragmentBytes(&comp, length: MemoryLayout<CompositeUniforms>.stride, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

                    encodeSprites(enc, pso: outputSpritePSO, items: frame.hud, xform: frame.hudXform, viewport: picVP, sampler: linearSampler)
                    encodeSprites(enc, pso: outputSpritePSO, items: frame.hudSprites, xform: frame.hudXform, viewport: picVP, sampler: linearSampler)
                    encodeSprites(enc, pso: outputSpritePSO, items: frame.overlay, xform: frame.overlayXform, viewport: fullVP, sampler: linearSampler)
                    enc.endEncoding()
                }
                return
            }
        }

        // Authentic BBC Micro MODE 1 direct path (nearest-neighbour, zero bloom, razor-sharp pixels)
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = target
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].storeAction = .store
        rpd.colorAttachments[0].clearColor = frame.clearColor
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }

        encodeSprites(enc, pso: outputSpritePSO, items: frame.world, xform: frame.worldXform, viewport: picVP, sampler: nearestSampler)
        encodeSprites(enc, pso: outputSpritePSO, items: frame.hud, xform: frame.hudXform, viewport: picVP, sampler: linearSampler)
        encodeSprites(enc, pso: outputSpritePSO, items: frame.hudSprites, xform: frame.hudXform, viewport: picVP, sampler: nearestSampler)
        encodeSprites(enc, pso: outputSpritePSO, items: frame.overlay, xform: frame.overlayXform, viewport: fullVP, sampler: linearSampler)
        enc.endEncoding()
    }
}
