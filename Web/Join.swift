import AppleShims
import BBCFrame
import FortressCore

/// What the page and the tests ask of this game (see BBCGameKit/Web/Sources/Game/WebMain.swift).
extension WebGame {
    /// True while a name is being typed, when the number keys are part of it and not function keys.
    var isTyping: Bool { scene.game.phase == .highScoreEntry }

    /// This game's name for it.
    func toggleFullScreen() { toggleFullscreen() }

    /// The Mac's menu.
    func updateDisplayModeMenu() {}

    func testState(_ which: Int32) -> Double {
        let g = scene.game
        switch which {
        case 0: return Double(g.score)
        case 1: return Double(g.lives)
        case 2: return Double(g.course.levelNumber)
        case 3: return Double(g.objects.count + g.fighters.count + g.rockets.count)
        case 4:
            switch g.phase {
            case .title: return 0
            case .highScoreEntry: return 2
            case .gameOver: return 3
            default: return 1
            }
        case 6: return g.phase == .paused ? 1 : 0
        case 8: return Double(g.playerAlt)
        default: return Double(g.playerX)
        }
    }

    /// 0 adds points, 1 sets up one of the scenes the Mac's --snapshot uses.
    func testSet(_ which: Int32, _ value: Int) {
        switch which {
        case 0: scene.game.addScore(value)
        default: scene.game.configureSnapshotScene(["level1", "silo_launch", "electric", "boss", "space", "mech_boss", "completion"][value])
        }
    }
}

// This game's names for what the shared code calls something else.

typealias TerrainUniforms = BackdropUniforms
typealias Glyph = GlyphInfo

extension AtlasRect {
    init(uv: SIMD4<Float>, pixelSize: CGSize) { self.init(pixel: CGRect(origin: .zero, size: pixelSize), uv: uv) }
    var pixelSize: CGSize { pixel.size }
}
extension GlyphInfo {
    init(rect: AtlasRect, advance: CGFloat, cell: CGSize, descentPad: CGFloat, pad: CGFloat) {
        self.init(rect: rect, cell: cell, advance: advance, pad: pad, descentPad: descentPad)
    }
}
extension FontStyle {
    /// As Export.swift numbers them.
    init?(rawValue: Int) { self = Self.allCases[rawValue] }
}

extension CompositeUniforms {
    /// Which picture, and whether it glows. A page with no backdrop is drawn plainly, as the BBC picture is.
    var a: SIMD4<Float> { game.frame.backdrop != nil ? SIMD4(0, shake.z, 0, 1) : SIMD4(2, 0, 0, 1) }
}
extension FrameData {
    var terrain: BackdropUniforms? { backdrop }
    var twist: SIMD4<Float> { composite.shake }
}

extension GameScene {
    /// init does this already.
    func restoreDisplayMode() {}

    /// Also builds the frame. The Mac's window lets no more than a 20th of a second go by at once.
    func update(dt: Double, viewPoints: CGSize, pixelHeight: CGFloat) {
        update(dt: min(0.05, dt), pictureSize: viewPoints, into: FortressWeb.game.frame)
    }

    /// Turns what this game's own renderer is given into what the shared one is.
    func buildFrame(_ f: FrameData) {
        // Light is added to what is behind it: with no alpha, that is what the shared renderer does.
        f.world += f.worldAdditive.map { var s = $0; s.color.w = 0; return s }
        f.worldAdditive.removeAll(keepingCapacity: true)
        // Its positions run from a corner of the picture, and the shared ones from the middle.
        let w = Float(max(1, hostViewSize.width)), h = Float(max(1, hostViewSize.height))
        f.worldXform = SIMD4(Self.picW / 2, Self.picH / 2, 2 / Self.picW, 2 / Self.picH)
        f.hudXform = f.worldXform
        f.overlayXform = SIMD4(w / 2, h / 2, 2 / w, 2 / h)
    }
}

extension InputManager {
    func mouseMoved(to p: CGPoint, delta: Double) { mouseMoved(to: p) }
}
