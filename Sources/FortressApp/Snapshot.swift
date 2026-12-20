import BBCFrame
import CoreGraphics
import Foundation
import FortressCore
import ImageIO
import Metal
import UniformTypeIdentifiers

enum SnapshotRunner {
    static func run(outputDir: URL) {
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = Renderer(device: device) else {
            fputs("SnapshotRunner: Metal unavailable\n", stderr)
            exit(1)
        }

        let w = 2048, h = 1664
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: renderer.outputFormat,
            width: w, height: h, mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let target = device.makeTexture(descriptor: desc) else {
            fputs("SnapshotRunner: failed to allocate texture\n", stderr)
            exit(1)
        }

        let viewSize = FrameLayout.logical
        let layout = FrameLayout.fit(viewSize)
        let input = InputManager()
        let audio = AudioEngine()
        audio.soundEnabled = false
        audio.musicEnabled = false

        let shots: [(String, (GameScene) -> Void)] = [
            ("00_title.png", { $0.displayMode = .modern; $0.rulesMode = .arcade }),
            ("01_title_micro.png", { $0.displayMode = .micro; $0.rulesMode = .bbc }),
            ("02_fortress1_hires.png", {
                $0.displayMode = .modern; $0.rulesMode = .arcade
                $0.game.configureSnapshotScene("level1")
                $0.animTime = 1.2
                for _ in 0..<6 { $0.fx.spawnThruster(pos: GameScene.project(x: Float($0.game.playerX), alt: Float($0.game.playerAlt), z: 0)); $0.fx.update(dt: 0.03, scrollZ: 0.3) }
            }),
            ("03_electric_gate_hires.png", {
                $0.displayMode = .modern; $0.rulesMode = .arcade
                $0.game.configureSnapshotScene("electric")
                $0.animTime = 2.4
                for _ in 0..<6 { $0.fx.spawnThruster(pos: GameScene.project(x: Float($0.game.playerX), alt: Float($0.game.playerAlt), z: 0)); $0.fx.update(dt: 0.03, scrollZ: 0.3) }
            }),
            ("04_space_sector.png", {
                $0.displayMode = .modern; $0.rulesMode = .arcade
                $0.game.configureSnapshotScene("space")
                $0.animTime = 3.1
                for _ in 0..<6 { $0.fx.spawnThruster(pos: GameScene.project(x: Float($0.game.playerX), alt: Float($0.game.playerAlt), z: 0)); $0.fx.update(dt: 0.03, scrollZ: 0.3) }
            }),
            ("05_fortress2_mech_boss.png", {
                $0.displayMode = .modern; $0.rulesMode = .arcade
                $0.game.configureSnapshotScene("mech_boss")
                $0.animTime = 4.0
                for _ in 0..<6 { $0.fx.spawnThruster(pos: GameScene.project(x: Float($0.game.playerX), alt: Float($0.game.playerAlt), z: 0)); $0.fx.update(dt: 0.03, scrollZ: 0.3) }
            }),
            ("06_fortress_micro.png", {
                $0.displayMode = .micro; $0.rulesMode = .bbc
                $0.game.configureSnapshotScene("level1")
            }),
            ("07_high_scores.png", { $0.displayMode = .modern; $0.rulesMode = .arcade; $0.activePage = .scores }),
            ("08_controls.png", { $0.displayMode = .modern; $0.rulesMode = .arcade; $0.activePage = .controls }),
            ("09_briefing.png", { $0.displayMode = .modern; $0.rulesMode = .arcade; $0.activePage = .briefing }),
        ]

        let frame = FrameData()
        for (name, setup) in shots {
            let tmpHS = HighScores(fileURL: outputDir.appendingPathComponent(".snap_hs.json"))
            let game = FortressGame(highScores: tmpHS)
            let scene = GameScene(renderer: renderer, audio: audio, input: input, game: game)
            scene.hostViewSize = viewSize
            scene.stripRect = layout.strip
            scene.controllerSession.selectMode(.keys)
            setup(scene)

            scene.buildFrame(into: frame)
            frame.picturePx = layout.picturePixels(viewSize: viewSize, targetWidth: w, targetHeight: h)

            guard let cb = renderer.queue.makeCommandBuffer() else { continue }
            renderer.render(frame: frame, to: target, commandBuffer: cb, useSemaphore: false)
            cb.commit()
            cb.waitUntilCompleted()

            saveTexture(target, to: outputDir.appendingPathComponent(name))
            print("  snapshot: \(name)")
        }
        try? FileManager.default.removeItem(at: outputDir.appendingPathComponent(".snap_hs.json"))
    }

    private static func saveTexture(_ tex: MTLTexture, to url: URL) {
        let w = tex.width, h = tex.height
        var bgra = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&bgra, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        for i in stride(from: 0, to: bgra.count, by: 4) {
            rgba[i] = bgra[i + 2]; rgba[i + 1] = bgra[i + 1]; rgba[i + 2] = bgra[i]; rgba[i + 3] = 255
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let img = CGImage(
                width: w, height: h,
                bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                space: cs,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return
        }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }
}
