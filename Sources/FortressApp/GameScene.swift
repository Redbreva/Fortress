import AppKit
import FortressCore
import simd

protocol GameSceneHost: AnyObject {
    func toggleFullScreen()
    func updateDisplayModeMenu()
}

final class GameScene {
    enum Page { case scores, controls, briefing }

    let renderer: Renderer
    let audio: AudioEngine
    let input: InputManager
    let game: FortressGame
    weak var host: GameSceneHost?

    var displayMode: DisplayMode = .micro  // Locked to authentic BBC Micro in v0.1; Stage 2 unlocks .modern
    var controlMode: ControlMode {
        didSet {
            UserDefaults.standard.set(controlMode.rawValue, forKey: "controlMode")
            input.setDevices(mouse: controlMode == .mouse, controller: controlMode == .joystick)
        }
    }
    let controlModes: [ControlMode] = [.keys, .mouse, .joystick]

    var activePage: Page?
    var stripHover: Int?
    var hostViewSize: CGSize = FrameLayout.logical
    var stripRect: CGRect = FrameLayout.fit(FrameLayout.logical).strip

    private var nameBuffer: String = ""
    private var animTime: Double = 0
    private var lastDisplayTick: Int = -1

    // BBC Micro exact MODE 1 linear colours
    static let bbcBlue  = color(0, 0, 1, 1)
    static let bbcRed   = color(1, 0, 0, 1)
    static let bbcBlack = color(0, 0, 0, 1)
    static let bbcWhite = color(1, 1, 1, 1)
    static let bbcYellow = color(1, 1, 0, 1)
    static let bbcCyan   = color(0, 1, 1, 1)
    static let bbcGreen  = color(0, 1, 0, 1)
    static let bbcMagenta = color(1, 0, 1, 1)
    static let bbcAllColours: [RGBA] = [bbcBlack, bbcRed, bbcGreen, bbcYellow, bbcBlue, bbcMagenta, bbcCyan, bbcWhite]

    // Fixed BBC 4:3 picture layout inside 1024 x 768
    static let picW: Float = 1024
    static let picH: Float = 768
    static let topBandH: Float = 44
    static let bottomBandH: Float = 24

    // Isometric projection parameters (fits entire corridor inside [80..980] x [65..705])
    static let isoOriginX: Float = 165
    static let isoOriginY: Float = 215
    static let isoXtoSX: Float = 6.8
    static let isoXtoSY: Float = -2.7
    static let isoZtoSX: Float = 9.4
    static let isoZtoSY: Float = 6.0
    static let isoAltToSY: Float = 2.65

    init(renderer: Renderer, audio: AudioEngine, input: InputManager, game: FortressGame = FortressGame()) {
        self.renderer = renderer
        self.audio = audio
        self.input = input
        self.game = game

        let saved = UserDefaults.standard.string(forKey: "controlMode")
        let initial = saved.flatMap(ControlMode.init(rawValue:)) ?? .keys
        self.controlMode = initial
        input.setDevices(mouse: initial == .mouse, controller: initial == .joystick)
    }

    /// Maps world (x, alt, z) -> picture points (origin bottom-left).
    static func project(x: Float, alt: Float, z: Float) -> SIMD2<Float> {
        let u = x - Float(FortressData.playerMinX)
        return SIMD2(
            isoOriginX + u * isoXtoSX + z * isoZtoSX,
            isoOriginY + u * isoXtoSY + z * isoZtoSY + alt * isoAltToSY
        )
    }

    /// Maps mouse position inside the 1024 x 768 picture to a target (worldX, worldY)
    /// for F8 = MOUSE steering. Smooth and bounded to authentic ship speed inside Game.swift.
    func mouseTarget(point: CGPoint, pictureSize: CGSize) -> (Int, Int)? {
        guard pictureSize.width > 1, pictureSize.height > 1 else { return nil }
        let px = Float(point.x / pictureSize.width) * Self.picW
        let py = Float(point.y / pictureSize.height) * Self.picH
        // Map comfortable horizontal & vertical playfield region straight to worldX / worldY
        let nx = max(0, min(1, (px - 155) / 360))
        let ny = max(0, min(1, (py - 115) / 290))
        let wx = FortressData.playerMinX + Int((nx * Float(FortressData.playerMaxXExclusive - 1 - FortressData.playerMinX)).rounded())
        let wy = FortressData.playerMinY + Int((ny * Float(FortressData.playerMaxYExclusive - 1 - FortressData.playerMinY)).rounded())
        return (wx, wy)
    }

    // MARK: Function-Key Strip (BBC Frame shared contract)

    func stripKeys() -> [StripKey] {
        let phase = game.phase
        let isTitle = (phase == .title)
        let isPlaying = (phase == .playing || phase == .playerDying || phase == .checkpointWarp || phase == .levelComplete)
        let isPaused = (phase == .paused)

        let f1Label: String
        let f1State: StripKey.State
        if isPlaying { f1Label = "PLAYING"; f1State = .on }
        else if isPaused { f1Label = "RESUME"; f1State = .normal }
        else if isTitle { f1Label = "PLAY"; f1State = .normal }
        else { f1Label = "PLAY"; f1State = .dim }

        let f2State: StripKey.State = isPaused ? .on : (isPlaying ? .normal : .dim)
        let f3State: StripKey.State = audio.soundEnabled ? .on : .normal
        let f5State: StripKey.State = isTitle ? (activePage == .scores ? .on : .normal) : .dim
        let f6State: StripKey.State = isTitle ? (activePage == .controls ? .on : .normal) : .dim
        let f7State: StripKey.State = isTitle ? (activePage == .briefing ? .on : .normal) : .dim
        let f8State: StripKey.State = (isTitle || isPaused) ? .normal : .dim
        let f11State: StripKey.State = isTitle ? .dim : .normal

        return [
            StripKey(label: "F1", title: f1Label, state: f1State),
            StripKey(label: "F2", title: "PAUSE", status: isPaused ? "ON" : "", state: f2State),
            StripKey(label: "F3", title: "SOUND", status: audio.soundEnabled ? "ON" : "OFF", state: f3State),
            StripKey(label: "F4", title: "MUSIC", status: "SFX", state: .dim),
            StripKey(label: "F5", title: "HI-SCORES", state: f5State),
            StripKey(label: "F6", title: "CONTROLS", state: f6State),
            StripKey(label: "F7", title: "BRIEFING", state: f7State),
            StripKey(label: "F8", title: "CONTROL", status: controlMode.title, state: f8State),
            StripKey.unused(9),
            StripKey(label: "F10", title: "FULLSCRN", state: .normal),
            StripKey(label: "F11", title: "TITLE", state: f11State),
            StripKey(label: "F12", title: "HI-RES", status: "v0.2", state: .dim),
        ]
    }

    func pressKey(_ n: Int) {
        switch n {
        case 1:
            if game.phase == .title {
                activePage = nil
                game.startNewGame()
            } else if game.phase == .paused {
                game.togglePause()
            }
        case 2:
            if game.phase == .playing || game.phase == .paused {
                game.togglePause()
            }
        case 3:
            audio.soundEnabled.toggle()
        case 4:
            break // SFX only in v0.1 (authentic BBC Fortress has no background music)
        case 5:
            if game.phase == .title { activePage = (activePage == .scores) ? nil : .scores }
        case 6:
            if game.phase == .title { activePage = (activePage == .controls) ? nil : .controls }
        case 7:
            if game.phase == .title { activePage = (activePage == .briefing) ? nil : .briefing }
        case 8:
            if game.phase == .title || game.phase == .paused {
                if let idx = controlModes.firstIndex(of: controlMode) {
                    controlMode = controlModes[(idx + 1) % controlModes.count]
                }
            }
        case 10:
            host?.toggleFullScreen()
        case 11:
            if game.phase != .title {
                activePage = nil
                nameBuffer = ""
                game.abandonToHighScoreOrTitle()
            }
        case 12:
            // Reserved for Stage 2 (Hi-Res mode unlocked after v0.1 approval)
            break
        default:
            break
        }
    }

    func cycleDisplayMode() {
        // v0.1 stays locked to BBC Micro; Stage 2 will unlock HI-RES / BBC MICRO toggle.
        displayMode = .micro
        host?.updateDisplayModeMenu()
    }

    func pauseIfPlaying() {
        if game.phase == .playing {
            game.togglePause()
        }
    }

    // MARK: Frame Update & Rendering

    func update(dt: Double, pictureSize: CGSize, into frame: FrameData) {
        animTime += dt
        input.setDevices(mouse: controlMode == .mouse, controller: controlMode == .joystick)

        // Handle F1..F12 key presses
        for (code, fNum) in KeyStrip.fKeyCodes {
            if input.consumePress(code) {
                pressKey(fNum)
            }
        }
        if input.consumePress(K.m) {
            audio.soundEnabled.toggle()
        }

        // Handle phase-specific keys
        switch game.phase {
        case .title:
            if activePage != nil {
                if input.consumeBack() { activePage = nil }
                _ = input.consumeTyped()
                _ = input.pollGameInput(pictureSize: pictureSize, mouseTargetMapper: nil)
            } else if input.consumeStart() {
                activePage = nil
                game.startNewGame()
            } else {
                _ = input.consumeTyped()
                _ = input.pollGameInput(pictureSize: pictureSize, mouseTargetMapper: nil)
            }
        case .paused:
            if input.consumePause() {
                game.togglePause()
            }
            _ = input.consumeTyped()
            _ = input.pollGameInput(pictureSize: pictureSize, mouseTargetMapper: nil)
        case .highScoreEntry:
            handleHighScoreTyping()
        case .gameOver:
            if input.consumeStart() {
                game.returnToTitle()
            }
            _ = input.consumeTyped()
        default:
            if input.consumePause() {
                game.togglePause()
            } else {
                let state = input.pollGameInput(pictureSize: pictureSize, mouseTargetMapper: mouseTarget)
                game.advance(dt: dt, input: state)
            }
            _ = input.consumeTyped()
        }

        // Audio & controller haptics
        if game.tickCount != lastDisplayTick {
            lastDisplayTick = game.tickCount
            let events = game.consumeAudioEvents()
            if events.contains(.playerDeath) {
                input.playCrashRumble()
            }
            audio.update(phase: game.phase, enginePitch: game.enginePitch, events: events)
        } else {
            audio.update(phase: game.phase, enginePitch: game.enginePitch, events: [])
        }

        buildFrame(into: frame)
    }

    private func handleHighScoreTyping() {
        for ch in input.consumeTyped() {
            if ch == "\r" || ch == "\n" {
                game.submitHighScore(name: nameBuffer)
                nameBuffer = ""
                return
            }
            if ch.isASCII && (ch.isLetter || ch.isNumber || ch == " " || ch == "-" || ch == ".") && nameBuffer.count < 15 {
                nameBuffer.append(ch.uppercased())
            }
        }
        if input.consumePress(K.del) && !nameBuffer.isEmpty {
            nameBuffer.removeLast()
        }
        if input.consumePress(K.esc) {
            game.submitHighScore(name: nameBuffer)
            nameBuffer = ""
        }
        if input.consumePress(K.ret) {
            game.submitHighScore(name: nameBuffer)
            nameBuffer = ""
        }
    }

    func buildFrame(into frame: FrameData) {
        frame.reset()
        frame.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        frame.worldXform = SIMD4<Float>(0, 0, 1.0 / Self.picW, 1.0 / Self.picH)
        frame.hudXform = frame.worldXform
        frame.overlayXform = SIMD4<Float>(0, 0, 1.0 / Float(max(1, hostViewSize.width)), 1.0 / Float(max(1, hostViewSize.height)))

        var world = SpriteBatch(atlas: renderer.atlas)
        var hud = SpriteBatch(atlas: renderer.atlas)
        var hudSprites = SpriteBatch(atlas: renderer.atlas)

        // Draw world depending on phase
        switch game.phase {
        case .title:
            drawTitleBackground(into: &world)
            drawScoreLine(into: &hud)
            if let page = activePage {
                drawPage(page, into: &hud, sprites: &hudSprites)
            } else {
                drawTitleOverlay(into: &hud)
            }
        case .checkpointWarp:
            world.rect(x: 0, y: Self.bottomBandH, w: Self.picW, h: Self.picH - Self.topBandH - Self.bottomBandH, color: Self.bbcBlack)
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
            hud.text("RESPAWNING AT CHECKPOINT...", x: Self.picW * 0.5, y: 380, size: 22, style: .micro, align: .center, color: Self.bbcWhite)
        case .levelComplete:
            drawCompletionScreen(into: &hud, sprites: &hudSprites)
            drawScoreLine(into: &hud)
        case .highScoreEntry:
            drawHighScoreEntryScreen(into: &hud)
            drawScoreLine(into: &hud)
        case .gameOver:
            drawWorld(into: &world)
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
            hud.rect(x: 262, y: 270, w: 500, h: 200, color: Self.bbcBlack)
            hud.rect(x: 266, y: 274, w: 492, h: 192, color: Self.bbcBlue)
            hud.rect(x: 270, y: 278, w: 484, h: 184, color: Self.bbcBlack)
            hud.text("GAME OVER", x: Self.picW * 0.5, y: 396, size: 38, style: .title, align: .center, color: Self.bbcRed)
            hud.text("FINAL SCORE: \(game.score)", x: Self.picW * 0.5, y: 344, size: 22, style: .micro, align: .center, color: Self.bbcWhite)
            hud.text("PRESS SPACE OR RETURN FOR TITLE", x: Self.picW * 0.5, y: 300, size: 16, style: .micro, align: .center, color: Self.bbcYellow)
        case .paused:
            drawWorld(into: &world)
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
            drawPausedOverlay(into: &hud)
        case .playing, .playerDying:
            drawWorld(into: &world)
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
        }

        // Solid top & bottom black HUD bands clip any sprites near edges cleanly
        frame.world = world.items
        frame.hudSprites = hudSprites.items
        frame.hud = hud.items

        // Draw 12-key BBC red function-key strip in the full window target
        var overlay = SpriteBatch(atlas: renderer.atlas)
        KeyStrip.draw(stripKeys(), into: &overlay, strip: stripRect, hover: stripHover)
        frame.overlay = overlay.items
    }

    // MARK: Authentic BBC MODE 1 World Rendering

    private func drawTitleBackground(into b: inout SpriteBatch) {
        let playY = Self.bottomBandH
        let playH = Self.picH - Self.topBandH - Self.bottomBandH
        b.rect(x: 0, y: playY, w: Self.picW, h: playH, color: Self.bbcBlue)
        // Clean opaque isometric fortress corridor silhouette along the far edges (no magenta alpha artifact)
        let l0 = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: -4)
        let l1 = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: 54)
        let r0 = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: -4)
        let r1 = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: 54)
        b.segment("white", from: l0, to: l1, thickness: 3, color: Self.bbcWhite)
        b.segment("white", from: r0, to: r1, thickness: 3, color: Self.bbcWhite)
        // Authentic player starfighter + shadow soaring across the lower-left edge
        let sp = Self.project(x: 24, alt: 0, z: -2)
        b.sprite("sprite_player_even_mask", x: sp.x, y: sp.y, w: 68, h: 42, color: Self.bbcBlack)
        b.sprite("sprite_player_even", x: sp.x, y: sp.y + 84, w: 72, h: 58)
        let ep = Self.project(x: 68, alt: 0, z: 32)
        b.sprite("sprite_fuel", x: ep.x + 12, y: ep.y + 34, w: 52, h: 84)
        b.sprite("sprite_turret", x: ep.x - 62, y: ep.y - 68, w: 52, h: 68)
    }

    private func drawWorld(into b: inout SpriteBatch) {
        let playY = Self.bottomBandH
        let playH = Self.picH - Self.topBandH - Self.bottomBandH

        // Authentic 50-frame random palette flash on player death (&2bcc)
        let sky: RGBA
        if game.phase == .playerDying {
            sky = Self.bbcAllColours[(game.tickCount / 2) % Self.bbcAllColours.count]
        } else {
            sky = Self.bbcBlue
        }
        b.rect(x: 0, y: playY, w: Self.picW, h: playH, color: sky)

        // Subtle isometric guide rails showing corridor left (x=21) and right (x=69) boundaries
        let l0 = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: -2)
        let l1 = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: 50)
        let r0 = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: -2)
        let r1 = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: 50)
        b.segment("white", from: l0, to: l1, thickness: 3, color: Self.bbcWhite)
        b.segment("white", from: r0, to: r1, thickness: 3, color: Self.bbcWhite)

        // Repeating isometric fortress sidewall panels (containing Mat Newman's "MAT" signature!)
        for span in game.panelSpans {
            let panelCount = span.length * 2
            for k in 0..<panelCount {
                let z = Float(span.startZ) + Float(k * 12)
                guard z >= -14 && z <= 52 else { continue }
                let p = Self.project(x: Float(FortressData.playerMinX) - 7, alt: 0, z: z)
                b.sprite("sprite_panel", x: p.x, y: p.y + 40, w: 124, h: 212)
            }
        }

        // Faint cross-corridor deck ticks every 8 units in z for crisp 3D depth reading
        for zTick in stride(from: 0, through: 48, by: 8) {
            let a = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: Float(zTick))
            let c = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: Float(zTick))
            b.segment("white", from: a, to: c, thickness: 1.5, color: color(0.15, 0.25, 1.0, 0.55))
        }

        // 1. Clipped ground shadows drawn strictly beneath all standing structures & aircraft
        let pShadowPos = Self.project(x: Float(game.playerX), alt: 0, z: 0)
        let pMaskName = game.isPlayerOddFrame ? "sprite_player_odd_mask" : "sprite_player_even_mask"
        b.sprite(pMaskName, x: pShadowPos.x, y: pShadowPos.y, w: 64, h: 40, color: Self.bbcBlack)

        for f in game.fighters where !f.exploding {
            let fs = Self.project(x: Float(f.x), alt: 0, z: Float(f.z))
            b.sprite("sprite_fighter_even_mask", x: fs.x, y: fs.y, w: 56, h: 42, color: Self.bbcBlack)
        }

        // 2. Painter-sorted world objects (back-to-front by z)
        let sortedObjects = game.objects.sorted { $0.z > $1.z }
        for obj in sortedObjects {
            let z = Float(obj.z)
            guard z >= -4 && z <= 52 else { continue }
            switch obj.kind {
            case .fuel:
                let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                if obj.destroyed {
                    if obj.explosionTimer > 0 {
                        b.sprite("sprite_explosion_large", x: p.x, y: p.y + 34, w: 56, h: 88)
                    } else {
                        b.sprite("sprite_destroyed_large", x: p.x, y: p.y + 20, w: 52, h: 72)
                    }
                } else {
                    b.sprite("sprite_fuel", x: p.x, y: p.y + 34, w: 52, h: 84)
                }
            case .turret:
                let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                if obj.destroyed {
                    if obj.explosionTimer > 0 {
                        b.sprite("sprite_explosion_small", x: p.x, y: p.y + 28, w: 52, h: 68)
                    } else {
                        b.sprite("sprite_destroyed_small", x: p.x, y: p.y + 18, w: 48, h: 56)
                    }
                } else {
                    b.sprite("sprite_turret", x: p.x, y: p.y + 26, w: 52, h: 68)
                }
            case .silo:
                let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                if obj.destroyed {
                    b.sprite("sprite_destroyed_small", x: p.x, y: p.y + 16, w: 46, h: 48)
                } else {
                    b.sprite("sprite_silo", x: p.x, y: p.y + 14, w: 50, h: 48)
                }
            case .boss:
                let p = Self.project(x: Float(obj.centerX), alt: 4, z: z)
                if obj.destroyed {
                    b.sprite("sprite_explosion_large", x: p.x, y: p.y + 30, w: 72, h: 96)
                } else {
                    b.sprite("sprite_boss", x: p.x, y: p.y + 34, w: 68, h: 88)
                    // Boss hit-bar above target
                    let bw: Float = 56
                    let frac = Float(max(0, game.bossEnergy)) / Float(FortressData.initialBossEnergy)
                    b.rect(x: p.x - bw / 2, y: p.y + 84, w: bw, h: 7, color: Self.bbcRed)
                    b.rect(x: p.x - bw / 2, y: p.y + 84, w: bw * frac, h: 7, color: Self.bbcWhite)
                }
            case .smallWall:
                drawSmallWall(obj, into: &b)
            case .largeWall:
                drawLargeWall(obj, into: &b)
            case .electricWall:
                drawElectricWall(obj, into: &b)
            default:
                break
            }
        }

        // 3. Rockets
        for r in game.rockets {
            let p = Self.project(x: Float(r.x), alt: Float(r.alt), z: Float(r.z))
            let sp = r.exploding ? "sprite_rocket_explosion" : ((game.tickCount % 2 == 0) ? "sprite_rocket_one" : "sprite_rocket_two")
            b.sprite(sp, x: p.x, y: p.y + 24, w: 34, h: 78)
        }

        // 4. Fighters
        for f in game.fighters {
            let p = Self.project(x: Float(f.x), alt: Float(f.y - Double(FortressData.groundY)), z: Float(f.z))
            let sp = f.exploding ? "sprite_fighter_explosion" : ((game.tickCount % 2 == 0) ? "sprite_fighter_even" : "sprite_fighter_odd")
            b.sprite(sp, x: p.x, y: p.y, w: 64, h: 78)
        }

        // 5. Wall hit sparks
        for s in game.wallSparks {
            let p = Self.project(x: Float(s.x), alt: Float(s.y - FortressData.groundY), z: Float(s.z))
            b.sprite("sprite_wall_explosion", x: p.x, y: p.y, w: 36, h: 36)
        }

        // 6. Player starfighter (alternates odd/even sprite for 2-px alignment!)
        let pPos = Self.project(x: Float(game.playerX), alt: Float(game.playerAlt), z: 0)
        if game.phase == .playerDying {
            let exp = ((game.tickCount / 2) % 2 == 0) ? "sprite_player_explosion_one" : "sprite_player_explosion_two"
            b.sprite(exp, x: pPos.x, y: pPos.y, w: 72, h: 58)
        } else {
            let ship = game.isPlayerOddFrame ? "sprite_player_odd" : "sprite_player_even"
            b.sprite(ship, x: pPos.x, y: pPos.y, w: 68, h: 56)
        }

        // 7. Player missiles
        for m in game.playerMissiles {
            let p0 = Self.project(x: Float(m.x), alt: Float(m.y - FortressData.groundY), z: Float(m.z))
            let p1 = Self.project(x: Float(m.x), alt: Float(m.y - FortressData.groundY), z: Float(m.z + 3))
            b.segment("white", from: p0, to: p1, thickness: 6, color: Self.bbcWhite)
        }

        // 8. Enemy missiles
        for em in game.enemyMissiles {
            let p = Self.project(x: Float(em.x), alt: Float(em.y - Double(FortressData.groundY)), z: Float(em.z))
            let sp = (game.tickCount % 2 == 0) ? "sprite_enemy_missile_even" : "sprite_enemy_missile_odd"
            b.sprite(sp, x: p.x, y: p.y, w: 32, h: 20)
        }

        // Draw crisp black masks over top & bottom HUD bands so scrolling geometry never bleeds
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.bottomBandH, color: Self.bbcBlack)
        b.rect(x: 0, y: Self.picH - Self.topBandH, w: Self.picW, h: Self.topBandH, color: Self.bbcBlack)
    }

    private func drawWallColumn(x: Float, altLo: Float, altHi: Float, z: Float, fill: RGBA, outline: RGBA, into b: inout SpriteBatch) {
        let pLo = Self.project(x: x, alt: altLo, z: z)
        let pHi = Self.project(x: x, alt: altHi, z: z)
        let h = max(4, pHi.y - pLo.y)
        b.rect(x: pLo.x - 12, y: pLo.y, w: 24, h: h, color: outline)
        b.rect(x: pLo.x - 10, y: pLo.y + 3, w: 20, h: max(2, h - 6), color: fill)
    }

    private func drawSmallWall(_ obj: WorldObject, into b: inout SpriteBatch) {
        let z = Float(obj.z)
        var x = Float(obj.minX)
        while x <= Float(obj.maxX) {
            drawWallColumn(x: x, altLo: 0, altHi: Float(obj.maxAlt), z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
            x += 2.2
        }
    }

    private func drawLargeWall(_ obj: WorldObject, into b: inout SpriteBatch) {
        let z = Float(obj.z)
        let wallTop: Float = 66
        var x = Float(FortressData.playerMinX)
        while x <= Float(FortressData.playerMaxXExclusive) {
            let inGapX = x >= Float(obj.minX) && x < Float(obj.maxX)
            if inGapX {
                // Solid lower wall beneath the high aperture (y: 48..64)
                drawWallColumn(x: x, altLo: 0, altHi: Float(obj.minAlt), z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
            } else {
                drawWallColumn(x: x, altLo: 0, altHi: wallTop, z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
            }
            x += 2.0
        }
        // Horizontal brickwork seam lines matching BBC wall tiles
        for altLine in stride(from: Float(16), through: Float(48), by: 16) {
            let l = Self.project(x: Float(FortressData.playerMinX), alt: altLine, z: z)
            let r = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: altLine, z: z)
            b.segment("white", from: l, to: r, thickness: 2, color: Self.bbcBlack)
        }
        // Highlight safe top opening sill in BBC Red
        let gL = Self.project(x: Float(obj.minX), alt: Float(obj.minAlt), z: z)
        let gR = Self.project(x: Float(obj.maxX), alt: Float(obj.minAlt), z: z)
        b.segment("white", from: gL, to: gR, thickness: 4, color: Self.bbcRed)
    }

    private func drawElectricWall(_ obj: WorldObject, into b: inout SpriteBatch) {
        let z = Float(obj.z)
        let wallTop: Float = 62
        var x = Float(FortressData.playerMinX)
        var gapIdx = 0
        while x <= Float(FortressData.playerMaxXExclusive) {
            let inGapX = x >= Float(obj.minX) && x < Float(obj.maxX)
            if inGapX {
                drawWallColumn(x: x, altLo: 0, altHi: Float(obj.minAlt), z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
                drawWallColumn(x: x, altLo: Float(obj.maxAlt), altHi: wallTop, z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
                if obj.fenceActive && (game.tickCount % 2 == 0) && (gapIdx % 2 == 0) {
                    let fPos = Self.project(x: x, alt: Float(obj.minAlt + obj.maxAlt) * 0.5, z: z)
                    b.sprite("sprite_electric_fence", x: fPos.x, y: fPos.y, w: 16, h: 36)
                }
                gapIdx += 1
            } else {
                drawWallColumn(x: x, altLo: 0, altHi: wallTop, z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
            }
            x += 2.0
        }
    }

    // MARK: BBC Frame HUD Bands

    private func drawScoreLine(into b: inout SpriteBatch) {
        b.rect(x: 0, y: Self.picH - Self.topBandH, w: Self.picW, h: Self.topBandH, color: Self.bbcBlack)
        let snap = game.snapshot
        let baseY = Self.picH - 29
        b.text(String(format: "SCORE %06d", snap.score), x: 24, y: baseY, size: 22, style: .micro, align: .left, color: Self.bbcWhite)
        b.text(String(format: "HIGH %06d", snap.highScore), x: Self.picW * 0.5, y: baseY, size: 22, style: .micro, align: .center, color: Self.bbcYellow)
        let lvlText = snap.hardLoop ? "LEVEL \(snap.levelNumber)*" : "LEVEL \(snap.levelNumber)"
        b.text(lvlText, x: Self.picW - 24, y: baseY, size: 22, style: .micro, align: .right, color: Self.bbcCyan)
    }

    private func drawBottomHUD(into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.bottomBandH, color: Self.bbcBlack)
        let snap = game.snapshot

        // Spare ships left (crisp nearest-neighbour sprites)
        let spares = max(0, min(6, snap.lives - 1))
        for i in 0..<spares {
            sprites.sprite("sprite_player_even", x: 34 + Float(i) * 32, y: 12, w: 26, h: 18)
        }
        if spares == 0 {
            b.text("LAST SHIP", x: 22, y: 7, size: 12, style: .micro, align: .left, color: Self.bbcRed)
        }

        // Section / checkpoint progress strip (centre)
        let px0: Float = 330, pw: Float = 260
        let frac = Float(snap.distanceInLevel) / Float(max(1, snap.totalLevelDistance))
        b.rect(x: px0, y: 8, w: pw, h: 8, color: color(0.18, 0.18, 0.28, 1))
        b.rect(x: px0, y: 8, w: pw * min(1, max(0, frac)), h: 8, color: Self.bbcCyan)
        b.text("SEC \(snap.sectionIndex + 1)/\(snap.totalSections)", x: px0 - 12, y: 6, size: 12, style: .micro, align: .right, color: Self.bbcWhite)

        // Authentic 14-segment BBC Micro red/white FUEL bar (right)
        let fuelX: Float = 752
        let isLow = snap.fuel <= FortressData.fuelLowWarningThreshold && (Int(animTime * 6) % 2 == 0)
        b.text("FUEL", x: fuelX - 10, y: 6, size: 14, style: .micro, align: .right, color: isLow ? Self.bbcRed : Self.bbcYellow)
        let segW: Float = 16
        let fullSegs = snap.fuel / 4
        let rem = snap.fuel % 4
        for s in 0..<FortressData.fuelBarSections {
            let sx = fuelX + Float(s) * (segW + 1)
            if s < fullSegs {
                b.rect(x: sx, y: 6, w: segW, h: 12, color: Self.bbcWhite)
            } else if s == fullSegs && rem > 0 {
                b.rect(x: sx, y: 6, w: segW, h: 12, color: Self.bbcRed)
                b.rect(x: sx, y: 6, w: segW * Float(rem) / 4.0, h: 12, color: Self.bbcWhite)
            } else {
                b.rect(x: sx, y: 6, w: segW, h: 12, color: Self.bbcRed)
            }
        }
    }

    // MARK: Title, Pages & Mode 7 Intermissions

    private func drawTitleOverlay(into b: inout SpriteBatch) {
        // Big blocky 8x8 BBC Micro title in MODE 2 colours (matching collection standard)
        let rows: [RGBA] = [
            BBCTitle.yellow, BBCTitle.yellow, BBCTitle.red, BBCTitle.red,
            BBCTitle.white, BBCTitle.white, BBCTitle.cyan, BBCTitle.cyan,
        ]
        BBCTitle.draw("FORTRESS", into: &b, cx: Self.picW * 0.5, cy: 560, width: 760, maxPixel: 14, rows: rows)

        b.rect(x: 180, y: 468, w: 664, h: 36, color: Self.bbcBlack)
        b.text("BBC MICRO (PACE SOFTWARE, 1983) · v0.1", x: Self.picW * 0.5, y: 480, size: 18, style: .micro, align: .center, color: Self.bbcCyan)

        if Int(animTime * 2.2) % 2 == 0 {
            let prompt = (controlMode == .joystick) ? "PRESS SPACE, F1 OR ✕ / A TO PLAY" : "PRESS SPACE OR F1 TO PLAY"
            b.rect(x: 200, y: 392, w: 624, h: 46, color: Self.bbcBlack)
            b.text(prompt, x: Self.picW * 0.5, y: 407, size: 21, style: .micro, align: .center, color: Self.bbcYellow)
        }

        // Top 3 scores panel (solid dark opaque background)
        b.rect(x: 252, y: 170, w: 520, h: 190, color: Self.bbcBlack)
        b.text("THE TERRIFIC TEN — TOP 3", x: Self.picW * 0.5, y: 326, size: 18, style: .micro, align: .center, color: Self.bbcRed)
        for i in 0..<min(3, game.highScores.entries.count) {
            let e = game.highScores.entries[i]
            let rowY = Float(286 - i * 38)
            b.text(String(format: "%d.  %06d  %@", i + 1, e.score, e.name), x: 300, y: rowY, size: 20, style: .micro, align: .left, color: i == 0 ? Self.bbcYellow : Self.bbcWhite)
        }

        b.rect(x: 162, y: 90, w: 700, h: 40, color: Self.bbcBlack)
        b.text("F5 HI-SCORES · F6 CONTROLS · F7 BRIEFING · F8 \(controlMode.title)", x: Self.picW * 0.5, y: 104, size: 15, style: .micro, align: .center, color: Self.bbcWhite)
    }

    private func drawPage(_ page: Page, into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        // Solid opaque background so nothing shows through
        b.rect(x: 60, y: 66, w: Self.picW - 120, h: Self.picH - Self.topBandH - 96, color: Self.bbcBlack)
        b.rect(x: 64, y: 70, w: Self.picW - 128, h: Self.picH - Self.topBandH - 104, color: color(0.03, 0.04, 0.14, 1))

        switch page {
        case .scores:
            b.text("AMCOM'S FORTRESS", x: Self.picW * 0.5, y: 636, size: 28, style: .title, align: .center, color: Self.bbcYellow)
            b.text("THE TERRIFIC TEN...", x: Self.picW * 0.5, y: 598, size: 20, style: .micro, align: .center, color: Self.bbcCyan)
            for (i, e) in game.highScores.entries.enumerated() {
                let y = Float(544 - i * 40)
                let col: RGBA = (i == 0) ? Self.bbcYellow : (i < 3 ? Self.bbcWhite : color(0.75, 0.85, 1.0, 1))
                b.text(String(format: "%2d.   %06d    %@", i + 1, e.score, e.name), x: 250, y: y, size: 21, style: .micro, align: .left, color: col)
            }
        case .controls:
            b.text("CONTROLS", x: Self.picW * 0.5, y: 632, size: 30, style: .title, align: .center, color: Self.bbcYellow)
            let rows: [(String, String)] = [
                ("START", "SPACE, RETURN, F1 OR ✕ / A (JOYSTICK)"),
                ("FLY (KEYS)", "ARROWS OR W A S D"),
                ("FIRE", "SPACE, RETURN, Z, J OR CTRL"),
                ("FLY (MOUSE)", "SHIP FOLLOWS POINTER (F8 MOUSE)"),
                ("FIRE (MOUSE)", "LEFT CLICK AND HOLD"),
                ("FLY (JOYSTICK)", "LEFT STICK OR D-PAD (F8 JOYSTICK)"),
                ("FIRE (JOYSTICK)", "A / X / RT / R2 / RB / R1"),
                ("PAUSE", "F2, ESC, P OR MENU / OPTIONS"),
                ("SOUND", "F3 OR M"),
                ("FULL SCREEN", "F10 OR CTRL+CMD+F"),
                ("TITLE", "F11"),
            ]
            for (i, row) in rows.enumerated() {
                let y = Float(566 - i * 38)
                b.text(row.0, x: 140, y: y, size: 17, style: .micro, align: .left, color: Self.bbcCyan)
                b.text(row.1, x: 430, y: y, size: 17, style: .micro, align: .left, color: Self.bbcWhite)
            }
            b.text("F8 CHOOSES KEYS, MOUSE OR JOYSTICK · NOW: \(controlMode.title)", x: Self.picW * 0.5, y: 120, size: 16, style: .micro, align: .center, color: Self.bbcYellow)
        case .briefing:
            b.text("MISSION BRIEFING", x: Self.picW * 0.5, y: 632, size: 30, style: .title, align: .center, color: Self.bbcYellow)
            b.text("FLY THE 1983 BBC MICRO FORTRESS (LEVEL 1 & LEVEL 2)", x: Self.picW * 0.5, y: 584, size: 17, style: .micro, align: .center, color: Self.bbcCyan)
            let scoring: [(String, String, String)] = [
                ("sprite_rocket_one", "ROCKET (IN FLIGHT)", "100 PTS"),
                ("sprite_fuel", "FUEL TANK (+12 / +11 FUEL)", "200 PTS"),
                ("sprite_turret", "GUN TURRET", "300 PTS"),
                ("sprite_silo", "ROCKET SILO", "300 PTS"),
                ("sprite_fighter_even", "ENEMY FIGHTER", "750 PTS"),
                ("sprite_boss", "FORTRESS BOSS (4 HITS)", "5,000 PTS"),
            ]
            for (i, row) in scoring.enumerated() {
                let y = Float(518 - i * 54)
                // Authentic BBC Blue swatch behind each icon so black outlines/silo pop cleanly
                b.rect(x: 166, y: y - 14, w: 48, h: 44, color: Self.bbcBlue)
                sprites.sprite(row.0, x: 190, y: y + 8, w: 32, h: 36)
                b.text(row.1, x: 240, y: y, size: 18, style: .micro, align: .left, color: Self.bbcWhite)
                b.text(row.2, x: 860, y: y, size: 18, style: .micro, align: .right, color: Self.bbcYellow)
            }
            b.text("EXTRA LIFE AT 10,000 · WATCH GROUND SHADOW FOR WALL GATES", x: Self.picW * 0.5, y: 158, size: 15, style: .micro, align: .center, color: Self.bbcGreen)
            b.text("FUEL DRAINS 1 PER 3 TICKS (CONSTANT — JUST LIKE 1983 6502)", x: Self.picW * 0.5, y: 126, size: 14, style: .micro, align: .center, color: Self.bbcWhite)
        }

        b.text("PRESS ESC OR SAME F-KEY TO CLOSE", x: Self.picW * 0.5, y: 86, size: 14, style: .micro, align: .center, color: color(0.65, 0.75, 0.9, 1))
    }

    private func drawCompletionScreen(into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.picH - Self.topBandH, color: Self.bbcBlack)
        b.text("AMCOM'S FORTRESS", x: Self.picW * 0.5, y: 540, size: 36, style: .title, align: .center, color: Self.bbcYellow)
        b.text("NICE ONE!!", x: Self.picW * 0.5, y: 468, size: 32, style: .title, align: .center, color: Self.bbcCyan)
        sprites.sprite("sprite_player_even", x: Self.picW * 0.5, y: 370, w: 128, h: 104)
        b.text("(NOW DO IT AGAIN!!)", x: Self.picW * 0.5, y: 268, size: 24, style: .micro, align: .center, color: Self.bbcRed)
        b.text("(C) MATTHEW NEWMAN 1983", x: Self.picW * 0.5, y: 204, size: 18, style: .micro, align: .center, color: Self.bbcWhite)
    }

    private func drawHighScoreEntryScreen(into b: inout SpriteBatch) {
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.picH - Self.topBandH, color: Self.bbcBlack)
        b.text("AMCOM'S FORTRESS", x: Self.picW * 0.5, y: 560, size: 34, style: .title, align: .center, color: Self.bbcYellow)
        b.text("CONGRATULATIONS", x: Self.picW * 0.5, y: 492, size: 26, style: .micro, align: .center, color: Self.bbcCyan)
        b.text("YOUR SCORE IS IN THE TERRIFIC TEN!", x: Self.picW * 0.5, y: 434, size: 20, style: .micro, align: .center, color: Self.bbcWhite)
        b.text(String(format: "SCORE: %06d", game.score), x: Self.picW * 0.5, y: 378, size: 24, style: .micro, align: .center, color: Self.bbcYellow)
        b.text("PLEASE TYPE YOUR NAME, THEN PRESS RETURN:", x: Self.picW * 0.5, y: 312, size: 18, style: .micro, align: .center, color: Self.bbcWhite)
        b.rect(x: 280, y: 240, w: 464, h: 52, color: color(0.08, 0.1, 0.25, 1))
        let cursor = Int(animTime * 3) % 2 == 0 ? "_" : " "
        b.text(nameBuffer + cursor, x: Self.picW * 0.5, y: 256, size: 26, style: .micro, align: .center, color: Self.bbcYellow)
    }

    private func drawPausedOverlay(into b: inout SpriteBatch) {
        b.rect(x: 252, y: 260, w: 520, h: 220, color: Self.bbcBlack)
        b.rect(x: 258, y: 266, w: 508, h: 208, color: color(0.05, 0.08, 0.22, 1))
        b.text("PAUSED", x: Self.picW * 0.5, y: 398, size: 40, style: .title, align: .center, color: Self.bbcYellow)
        b.text("F2 OR ESC TO RESUME · F11 TITLE", x: Self.picW * 0.5, y: 336, size: 16, style: .micro, align: .center, color: Self.bbcWhite)
        b.text("F8 CONTROL: \(controlMode.title)", x: Self.picW * 0.5, y: 298, size: 16, style: .micro, align: .center, color: Self.bbcCyan)
    }
}
