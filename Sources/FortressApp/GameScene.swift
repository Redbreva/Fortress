import AppKit
import BBCController
import BBCFrame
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
    let fx = EffectsManager()
    weak var host: GameSceneHost?

    var displayMode: DisplayMode = .micro {
        didSet {
            UserDefaults.standard.set(displayMode.rawValue, forKey: "displayMode")
            host?.updateDisplayModeMenu()
        }
    }
    var rulesMode: RulesMode = .arcade {
        didSet {
            UserDefaults.standard.set(rulesMode.rawValue, forKey: "rulesMode")
            game.rulesMode = rulesMode
        }
    }
    let controllerSession: BBCControllerSession

    var controlMode: ControlMode {
        controllerSession.mode
    }

    var activePage: Page?
    var stripHover: Int?
    var hostViewSize: CGSize = FrameLayout.logical
    var stripRect: CGRect = FrameLayout.fit(FrameLayout.logical).strip

    private var nameBuffer: String = ""
    var animTime: Double = 0
    private var lastDisplayTick: Int = -1
    private var scrollAccum: Float = 0

    // BBC Micro exact MODE 1 linear colours
    static let bbcBlue    = color(0, 0, 1, 1)
    static let bbcRed     = color(1, 0, 0, 1)
    static let bbcBlack   = color(0, 0, 0, 1)
    static let bbcWhite   = color(1, 1, 1, 1)
    static let bbcYellow  = color(1, 1, 0, 1)
    static let bbcCyan    = color(0, 1, 1, 1)
    static let bbcGreen   = color(0, 1, 0, 1)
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

        self.controllerSession = BBCControllerSession(
            monitor: input.controllerMonitor,
            allowedModes: [.keys, .mouse, .joystick]
        )
        input.setDevices(mouse: controllerSession.isMouseActive, controller: controllerSession.isJoystickActive)

        if UserDefaults.standard.object(forKey: "displayMode") != nil {
            let dm = UserDefaults.standard.integer(forKey: "displayMode")
            self.displayMode = DisplayMode(rawValue: dm) ?? .micro
        } else {
            self.displayMode = .micro   // Classic the first time the game is run
        }
        if let rm = UserDefaults.standard.string(forKey: "rulesMode"), let parsed = RulesMode(rawValue: rm) {
            self.rulesMode = parsed
        }
        self.game.rulesMode = self.rulesMode
    }

    static func project(x: Float, alt: Float, z: Float) -> SIMD2<Float> {
        let u = x - Float(FortressData.playerMinX)
        return SIMD2(
            isoOriginX + u * isoXtoSX + z * isoZtoSX,
            isoOriginY + u * isoXtoSY + z * isoZtoSY + alt * isoAltToSY
        )
    }

    func mouseTarget(point: CGPoint, pictureSize: CGSize) -> (Int, Int)? {
        guard pictureSize.width > 1, pictureSize.height > 1 else { return nil }
        let px = Float(point.x / pictureSize.width) * Self.picW
        let py = Float(point.y / pictureSize.height) * Self.picH
        let nx = max(0, min(1, (px - 155) / 360))
        let ny = max(0, min(1, (py - 115) / 290))
        let wx = FortressData.playerMinX + Int((nx * Float(FortressData.playerMaxXExclusive - 1 - FortressData.playerMinX)).rounded())
        let wy = FortressData.playerMinY + Int((ny * Float(FortressData.playerMaxYExclusive - 1 - FortressData.playerMinY)).rounded())
        return (wx, wy)
    }

    // MARK: Function-Key Strip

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
        let f4State: StripKey.State = audio.musicEnabled ? .on : .normal
        let f5State: StripKey.State = isTitle ? (activePage == .scores ? .on : .normal) : .dim
        let f6State: StripKey.State = isTitle ? (activePage == .controls ? .on : .normal) : .dim
        let f7State: StripKey.State = isTitle ? (activePage == .briefing ? .on : .normal) : .dim
        let f8State: StripKey.State = (isTitle || isPaused)
            ? (controllerSession.f8IsHighlighted ? .on : .normal)
            : .dim
        let f9State: StripKey.State = (isTitle || isPaused) ? (rulesMode == .arcade ? .on : .normal) : .dim
        let f11State: StripKey.State = isTitle ? .dim : .normal
        let f12State: StripKey.State = (displayMode == .modern) ? .on : .normal

        return [
            StripKey(label: "F1", title: f1Label, state: f1State),
            StripKey(label: "F2", title: "PAUSE", status: isPaused ? "ON" : "", state: f2State),
            StripKey(label: "F3", title: "SOUND", status: audio.soundEnabled ? "ON" : "OFF", state: f3State),
            StripKey(label: "F4", title: "MUSIC", status: audio.musicEnabled ? "ON" : "OFF", state: f4State),
            StripKey(label: "F5", title: "HI-SCORES", state: f5State),
            StripKey(label: "F6", title: "CONTROLS", state: f6State),
            StripKey(label: "F7", title: "BRIEFING", state: f7State),
            StripKey(label: "F8", title: "CONTROL", status: controlMode.title, state: f8State),
            StripKey(label: "F9", title: "RULES", status: rulesMode.title, state: f9State),
            StripKey(label: "F10", title: "FULLSCRN", state: .normal),
            StripKey.endGame(isActiveGame: isPlaying || isPaused, state: f11State),
            StripKey(label: "F12", title: "HI-RES", status: displayMode == .modern ? "ON" : "BBC", state: f12State),
        ]
    }

    func pressKey(_ n: Int) {
        switch n {
        case 1:
            if game.phase == .title {
                activePage = nil
                controllerSession.clearPauseBanner()
                fx.clear()
                game.rulesMode = rulesMode
                game.startNewGame()
                input.dropStartKeys()
            } else if game.phase == .paused {
                controllerSession.clearPauseBanner()
                game.togglePause()
            }
        case 2:
            if game.phase == .playing || game.phase == .paused {
                if game.phase == .paused { controllerSession.clearPauseBanner() }
                game.togglePause()
                input.clearFramePresses()
                input.syncControllerEdges()
            }
        case 3:
            audio.soundEnabled.toggle()
        case 4:
            audio.musicEnabled.toggle()
        case 5:
            if game.phase == .title { activePage = (activePage == .scores) ? nil : .scores }
        case 6:
            if game.phase == .title { activePage = (activePage == .controls) ? nil : .controls }
        case 7:
            if game.phase == .title { activePage = (activePage == .briefing) ? nil : .briefing }
        case 8:
            if game.phase == .title || game.phase == .paused {
                controllerSession.cycleMode()
                input.setDevices(mouse: controllerSession.isMouseActive, controller: controllerSession.isJoystickActive)
            }
        case 9:
            if game.phase == .title || game.phase == .paused {
                rulesMode = (rulesMode == .arcade) ? .bbc : .arcade
            }
        case 10:
            host?.toggleFullScreen()
        case 11:
            if game.phase != .title {
                activePage = nil
                controllerSession.clearPauseBanner()
                nameBuffer = ""
                fx.clear()
                game.abandonToHighScoreOrTitle()
            }
        case 12:
            cycleDisplayMode()
        default:
            break
        }
    }

    func cycleDisplayMode() {
        displayMode = (displayMode == .modern) ? .micro : .modern
    }

    func pauseIfPlaying() {
        if game.phase == .playing {
            game.togglePause()
            input.syncControllerEdges()
        }
    }

    // MARK: Update Loop

    func update(dt: Double, pictureSize: CGSize, into frame: FrameData) {
        animTime += dt
        let ctrlTick = controllerSession.tick(
            dt: dt,
            isPlaying: game.phase == .playing,
            isPaused: game.phase == .paused,
            allowBatteryPopup: (game.phase == .playing || game.phase == .title)
        )
        input.setDevices(mouse: controllerSession.isMouseActive, controller: controllerSession.isJoystickActive)
        if ctrlTick.shouldAutoPause {
            game.togglePause()
            input.clearFramePresses()
        }

        for (code, fNum) in KeyStrip.fKeyCodes {
            if input.consumePress(code) { pressKey(fNum) }
        }
        if game.phase != .highScoreEntry {
            if input.consumePress(K.m) { audio.soundEnabled.toggle() }
            if input.consumePress(5) { cycleDisplayMode() } // G shortcut
        }

        switch game.phase {
        case .title:
            scrollAccum += Float(dt) * 14.0
            let clicked = input.consumeClick()   // counts only with MOUSE chosen on F8
            if activePage != nil {
                if input.consumeBack() || clicked { activePage = nil }
                _ = input.consumeTyped()
                _ = input.pollGameInput(pictureSize: pictureSize, mouseTargetMapper: nil)
            } else if input.consumeStart() || clicked {
                activePage = nil
                controllerSession.clearPauseBanner()
                fx.clear()
                game.rulesMode = rulesMode
                game.startNewGame()
                input.dropStartKeys()
            } else {
                _ = input.consumeTyped()
                _ = input.pollGameInput(pictureSize: pictureSize, mouseTargetMapper: nil)
            }
        case .paused:
            if input.consumePause() || input.consumeStart() || input.consumeBack() {
                controllerSession.clearPauseBanner()
                game.togglePause()
                input.clearFramePresses()
                input.syncControllerEdges()
            }
            _ = input.consumeTyped()
            _ = input.pollGameInput(pictureSize: pictureSize, mouseTargetMapper: nil)
        case .highScoreEntry:
            handleHighScoreTyping()
            _ = input.consumeClick()   // so that none is left over to start a game from the title page
        case .gameOver:
            _ = input.consumeClick()
            if input.consumeStart() { game.returnToTitle() }
            _ = input.consumeTyped()
        default:
            if input.consumePause() {
                game.togglePause()
                input.clearFramePresses()
                input.syncControllerEdges()
            } else {
                let state = input.pollGameInput(pictureSize: pictureSize, mouseTargetMapper: mouseTarget)
                game.advance(dt: dt, input: state)
            }
            _ = input.consumeTyped()
        }

        // Smooth scroll accumulator & continuous Hi-Res particle FX
        if game.phase == .playing {
            scrollAccum += Float(dt) * 25.0
            if displayMode == .modern {
                let pPos = Self.project(x: Float(game.playerX), alt: Float(game.playerAlt), z: 0)
                if game.fuel > 0 { fx.spawnThruster(pos: pPos) }
                for r in game.rockets where !r.exploding {
                    let pose = RocketPose(r, tickFraction: Float(game.subTickProgress))
                    if pose.isInSilo {
                        fx.spawnSiloSmoke(mouth: pose.mouth)
                    } else {
                        fx.spawnRocketTrail(pos: pose.center - SIMD2(0, 24))
                    }
                }
            }
        }
        if displayMode == .modern && game.phase != .paused {
            fx.update(dt: Float(dt), scrollZ: game.phase == .playing ? Float(dt) * 25.0 : 0)
        }

        // Audio & DualSense haptics
        let events: [AudioEvent]
        if game.tickCount != lastDisplayTick {
            lastDisplayTick = game.tickCount
            events = game.consumeAudioEvents()
            if events.contains(.playerDeath) {
                input.playCrashRumble()
                if displayMode == .modern {
                    let pPos = Self.project(x: Float(game.playerX), alt: Float(game.playerAlt), z: 0)
                    fx.spawnExplosion(pos: pPos, scale: 1.9)
                    fx.addShake(0.65)
                }
            }
            if events.contains(.explosion) {
                input.playQuickKick(intensity: 0.48, sharpness: 0.65)
                if displayMode == .modern {
                    fx.addShake(0.20)
                }
            }
            if events.contains(.fire) && displayMode == .modern {
                let pPos = Self.project(x: Float(game.playerX), alt: Float(game.playerAlt), z: 1.5)
                fx.spawnMuzzleFlash(pos: pPos + SIMD2(18, 12))
            }
            if events.contains(.shieldHit) {
                input.playQuickKick(intensity: 0.35, sharpness: 0.9)
            }
            if events.contains(.levelComplete) || events.contains(.spaceClear) {
                input.playQuickKick(intensity: 0.65, sharpness: 0.5)
            }
        } else {
            events = []
        }

        let snap = game.snapshot
        audio.update(
            phase: game.phase,
            sector: snap.sectorKind,
            mechBoss: snap.isMechBossActive,
            hiRes: displayMode == .modern,
            enginePitch: game.enginePitch,
            events: events
        )
        input.updateControllerFeedback(
            fuelFraction: Float(snap.fuel) / Float(FortressData.maxFuel),
            lowFuel: snap.fuel <= FortressData.fuelLowWarningThreshold,
            active: game.phase == .playing,
            time: animTime
        )

        buildFrame(into: frame)
    }

    private func handleHighScoreTyping() {
        for ch in input.consumeTyped() {
            if ch == "\r" || ch == "\n" {
                game.submitHighScore(name: nameBuffer)
                nameBuffer = ""
                input.clearAll()
                input.syncControllerEdges()
                return
            }
            if ch.isASCII && (ch.isLetter || ch.isNumber || ch == " " || ch == "-" || ch == ".") && nameBuffer.count < 15 {
                nameBuffer.append(ch.uppercased())
            }
        }
        if input.consumePress(K.del) && !nameBuffer.isEmpty { nameBuffer.removeLast() }
        if input.consumePress(K.esc) || input.consumePress(K.ret) {
            game.submitHighScore(name: nameBuffer)
            nameBuffer = ""
            input.clearAll()
            input.syncControllerEdges()
            return
        }
        input.clearFramePresses()
    }

    // MARK: Frame Assembly

    func buildFrame(into frame: FrameData) {
        frame.reset()
        frame.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        frame.worldXform = SIMD4<Float>(0, 0, 1.0 / Self.picW, 1.0 / Self.picH)
        frame.hudXform = frame.worldXform
        frame.overlayXform = SIMD4<Float>(0, 0, 1.0 / Float(max(1, hostViewSize.width)), 1.0 / Float(max(1, hostViewSize.height)))

        var world = SpriteBatch(atlas: renderer.atlas)
        var additive = SpriteBatch(atlas: renderer.atlas)
        var hud = SpriteBatch(atlas: renderer.atlas)
        var hudSprites = SpriteBatch(atlas: renderer.atlas)

        let isHiRes = (displayMode == .modern)

        switch game.phase {
        case .title:
            if isHiRes {
                frame.backdrop = makeHiResBackdrop(sector: .fortress1, scrollZ: scrollAccum)
                drawHiResTitleWorld(into: &world, additive: &additive)
                drawScoreLine(into: &hud)
                if let page = activePage {
                    drawPage(page, into: &hud, sprites: &hudSprites, hiRes: true)
                } else {
                    drawHiResTitleOverlay(into: &hud)
                }
            } else {
                drawBBCTitleBackground(into: &world)
                drawScoreLine(into: &hud)
                if let page = activePage {
                    drawPage(page, into: &hud, sprites: &hudSprites, hiRes: false)
                } else {
                    drawBBCTitleOverlay(into: &hud)
                }
            }
        case .checkpointWarp:
            world.rect(x: 0, y: Self.bottomBandH, w: Self.picW, h: Self.picH - Self.topBandH - Self.bottomBandH, color: Self.bbcBlack)
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
            hud.text("RESPAWNING AT CHECKPOINT...", x: Self.picW * 0.5, y: 380, size: 22, style: .micro, align: .center, color: Self.bbcWhite)
        case .levelComplete:
            if isHiRes {
                frame.backdrop = makeHiResBackdrop(sector: game.sectorKind, scrollZ: scrollAccum)
            }
            drawCompletionScreen(into: &hud, sprites: &hudSprites, hiRes: isHiRes)
            drawScoreLine(into: &hud)
        case .highScoreEntry:
            drawHighScoreEntryScreen(into: &hud)
            drawScoreLine(into: &hud)
        case .gameOver:
            if isHiRes {
                frame.backdrop = makeHiResBackdrop(sector: game.sectorKind, scrollZ: scrollAccum)
                drawHiResWorld(into: &world, additive: &additive)
            } else {
                drawBBCWorld(into: &world)
            }
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
            hud.rect(x: 262, y: 270, w: 500, h: 200, color: Self.bbcBlack)
            hud.rect(x: 266, y: 274, w: 492, h: 192, color: color(0.85, 0.12, 0.12, 1))
            hud.rect(x: 270, y: 278, w: 484, h: 184, color: Self.bbcBlack)
            hud.text("GAME OVER", x: Self.picW * 0.5, y: 396, size: 38, style: .title, align: .center, color: Self.bbcRed)
            hud.text("FINAL SCORE: \(game.score)", x: Self.picW * 0.5, y: 344, size: 22, style: .micro, align: .center, color: Self.bbcWhite)
            hud.text("PRESS SPACE, RETURN OR ✕ / A", x: Self.picW * 0.5, y: 300, size: 16, style: .micro, align: .center, color: Self.bbcYellow)
        case .paused:
            if isHiRes {
                frame.backdrop = makeHiResBackdrop(sector: game.sectorKind, scrollZ: scrollAccum)
                drawHiResWorld(into: &world, additive: &additive)
            } else {
                drawBBCWorld(into: &world)
            }
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
            drawPausedOverlay(into: &hud)
        case .playing, .playerDying:
            if isHiRes {
                var bd = makeHiResBackdrop(sector: game.sectorKind, scrollZ: scrollAccum)
                populateDynamicLights(into: &bd)
                frame.backdrop = bd
                drawHiResWorld(into: &world, additive: &additive)
                if game.sectorKind != .space {
                    drawAltimeterHUD(into: &hud)
                }
                let sx = sin(Float(animTime) * 58) * fx.shakeIntensity * 0.012
                let sy = cos(Float(animTime) * 63) * fx.shakeIntensity * 0.012
                frame.composite.shake = SIMD4(sx, sy, 0.56, 0.36)
                frame.composite.flash = SIMD4(fx.flashColor.x, fx.flashColor.y, fx.flashColor.z, fx.flashIntensity)
            } else {
                drawBBCWorld(into: &world)
            }
            drawScoreLine(into: &hud)
            drawBottomHUD(into: &hud, sprites: &hudSprites)
        }

        if controllerSession.showLowBatteryBanner {
            BBCOverlay.drawLowBatteryBanner(
                percent: controllerSession.lowBatteryToastPercent,
                time: animTime,
                into: &hud
            )
        }

        frame.world = world.items
        frame.worldAdditive = additive.items
        frame.hudSprites = hudSprites.items
        frame.hud = hud.items

        var overlay = SpriteBatch(atlas: renderer.atlas)
        KeyStrip.draw(stripKeys(), into: &overlay, strip: stripRect, hover: stripHover)
        frame.overlay = overlay.items
    }

    // MARK: 2027 PS5/Xbox Hi-Res Backdrop & Dynamic Lighting

    private func makeHiResBackdrop(sector: SectorKind, scrollZ: Float) -> BackdropUniforms {
        var u = BackdropUniforms()
        let secId: Float = (sector == .space) ? 1.0 : ((sector == .fortress2) ? 2.0 : 0.0)
        u.params = SIMD4(Float(animTime), scrollZ, secId, game.course.isHardLoop ? 1 : 0)
        u.res = SIMD4(Self.picW, Self.picH, Self.bottomBandH, Self.topBandH)
        u.isoA = SIMD4(Self.isoOriginX, Self.isoOriginY, Self.isoXtoSX, Self.isoXtoSY)
        u.isoB = SIMD4(Self.isoZtoSX, Self.isoZtoSY, Float(FortressData.playerMinX), Float(FortressData.playerMaxXExclusive))

        switch sector {
        case .fortress1:
            // Rich gunmetal steel-blue armored deck over deep midnight indigo (AppIcon_artwork.png!)
            u.deckBase = SIMD4(0.16, 0.21, 0.30, 1)
            u.deckTrim = SIMD4(0.76, 0.84, 0.96, 1)
            u.skyTop   = SIMD4(0.004, 0.007, 0.026, 1)
            u.skyBot   = SIMD4(0.016, 0.030, 0.088, 1)
        case .fortress2:
            // Deep obsidian-crimson palette matching Sega arcade &fffa = 1 colour-bank switch!
            u.deckBase = SIMD4(0.24, 0.13, 0.13, 1)
            u.deckTrim = SIMD4(0.95, 0.58, 0.28, 1)
            u.skyTop   = SIMD4(0.018, 0.004, 0.010, 1)
            u.skyBot   = SIMD4(0.082, 0.016, 0.016, 1)
        case .space:
            u.deckBase = SIMD4(0.1, 0.1, 0.2, 1)
            u.deckTrim = SIMD4(0.5, 0.8, 1.0, 1)
            u.skyTop   = SIMD4(0.003, 0.006, 0.024, 1)
            u.skyBot   = SIMD4(0.018, 0.034, 0.110, 1)
        }
        return u
    }

    private func populateDynamicLights(into u: inout BackdropUniforms) {
        var idx = 0
        // 0. Cyan ion thruster pool on the deck beneath the player starfighter
        let pGround = Self.project(x: Float(game.playerX), alt: 0, z: 0)
        u.setLight(idx, pos: SIMD4(pGround.x - 12, pGround.y, 130, 1.0), col: SIMD4(0.25, 0.95, 1.5, 1))
        idx += 1

        // 1. Electric force-field glowing red-orange spill across the hazard deck (matching AppIcon_artwork.png!)
        for obj in game.objects where obj.kind == .electricWall && idx < 8 {
            let gp = Self.project(x: Float(obj.minX + obj.maxX) * 0.5, alt: 0, z: Float(obj.z))
            let pulse: Float = 1.0 + 0.22 * sin(Float(animTime) * 14.0)
            u.setLight(idx, pos: SIMD4(gp.x, gp.y, 195, pulse), col: SIMD4(2.1, 0.42, 0.16, 1))
            idx += 1
        }

        // 2. Zaxxon Mech Boss glowing cyan chest core & crimson reactor light
        for obj in game.objects where obj.isMechBoss && !obj.destroyed && idx < 8 {
            let bp = Self.project(x: Float(obj.centerX), alt: 0, z: Float(obj.z))
            u.setLight(idx, pos: SIMD4(bp.x, bp.y, 210, 1.1), col: SIMD4(0.35, 1.4, 1.9, 1))
            idx += 1
        }

        // 3. Player plasma bolts casting moving cyan glow on the steel plates
        for m in game.playerMissiles where idx < 8 {
            let mp = Self.project(x: Float(m.x), alt: 0, z: Float(m.z))
            u.setLight(idx, pos: SIMD4(mp.x, mp.y, 85, 0.9), col: SIMD4(0.35, 1.25, 1.8, 1))
            idx += 1
        }

        // 4. Launching rockets casting warm amber glow
        for r in game.rockets where idx < 8 {
            let rp = Self.project(x: Float(r.x), alt: 0, z: Float(r.z))
            u.setLight(idx, pos: SIMD4(rp.x, rp.y, 120, 1.0), col: SIMD4(1.8, 0.72, 0.18, 1))
            idx += 1
        }
    }

    // MARK: 2027 Hi-Res Isometric World Rendering

    private func drawHiResTitleWorld(into b: inout SpriteBatch, additive add: inout SpriteBatch) {
        // Live unobstructed hero fortress showcase matching assets/AppIcon_artwork.png!
        drawHiResSideWalls(count: 6, startZ: -6, into: &b, additive: &add)

        let gateObj = WorldObject(id: 0, kind: .electricWall, z: 30, minX: 27, maxX: 51, minAlt: 32, maxAlt: 40, fenceActive: true)
        drawHiResElectricGate(gateObj, into: &b, additive: &add)

        let fPos = Self.project(x: 31, alt: 0, z: 16)
        b.sprite("fx_shadow", x: fPos.x, y: fPos.y, w: 96, h: 40, color: color(0, 0, 0, 0.65))
        b.sprite("hires_fuel", x: fPos.x, y: fPos.y + 30, w: 92, h: 74)

        let tPos = Self.project(x: 56, alt: 0, z: 18)
        b.sprite("fx_shadow", x: tPos.x, y: tPos.y, w: 90, h: 38, color: color(0, 0, 0, 0.65))
        b.sprite("hires_turret", x: tPos.x, y: tPos.y + 24, w: 90, h: 62)

        // Hero starfighter soaring diagonally with glowing cyan thruster plumes
        let sp = Self.project(x: 36, alt: 30, z: 2)
        let sg = Self.project(x: 36, alt: 0, z: 2)
        b.sprite("fx_shadow", x: sg.x, y: sg.y, w: 112, h: 42, color: color(0, 0, 0, 0.60))
        add.segment("white", from: sg, to: sp, thickness: 1.5, color: RGBA(0.25, 0.9, 1.4, 0))
        add.sprite("fx_ring", x: sg.x, y: sg.y, w: 50, h: 20, color: RGBA(0.25, 1.0, 1.6, 0))
        add.sprite("fx_glow", x: sp.x - 42, y: sp.y - 24, w: 110, h: 72, color: RGBA(0.35, 1.6, 2.6, 0))
        add.sprite("fx_glow", x: sp.x + 56, y: sp.y + 34, w: 120, h: 24, rotation: 0.56, color: RGBA(0.6, 2.0, 2.8, 0))
        b.sprite("hires_player", x: sp.x, y: sp.y, w: 148, h: 94)
    }

    /// Draws an exact 3D isometric box with plumb vertical edges, matching `GameScene.project`.
    private func drawIsoBox(x0: Float, x1: Float, alt0: Float, alt1: Float, z0: Float, z1: Float,
                            nearCol: RGBA, sideCol: RGBA, topCol: RGBA, into b: inout SpriteBatch) {
        // +X inner corridor face (facing right-down toward camera)
        let s00 = Self.project(x: x1, alt: alt0, z: z0)
        let s10 = Self.project(x: x1, alt: alt0, z: z1)
        let s01 = Self.project(x: x1, alt: alt1, z: z0)
        b.quad(p00: s00, p10: s10, p01: s01, color: sideCol)

        // -Z near face (facing left-down toward camera)
        let f00 = Self.project(x: x0, alt: alt0, z: z0)
        let f10 = Self.project(x: x1, alt: alt0, z: z0)
        let f01 = Self.project(x: x0, alt: alt1, z: z0)
        b.quad(p00: f00, p10: f10, p01: f01, color: nearCol)

        // +Alt top bevel roof slab
        let t00 = Self.project(x: x0, alt: alt1, z: z0)
        let t10 = Self.project(x: x1, alt: alt1, z: z0)
        let t01 = Self.project(x: x0, alt: alt1, z: z1)
        b.quad(p00: t00, p10: t10, p01: t01, color: topCol)
    }

    private func drawHiResSideWalls(count: Int, startZ: Float, into b: inout SpriteBatch, additive add: inout SpriteBatch) {
        let isF2 = (game.sectorKind == .fortress2)
        let nearDark = isF2 ? color(0.18, 0.08, 0.08, 1) : color(0.11, 0.16, 0.24, 1)
        let sideMid  = isF2 ? color(0.32, 0.15, 0.15, 1) : color(0.22, 0.29, 0.40, 1)
        let sideHi   = isF2 ? color(0.42, 0.21, 0.19, 1) : color(0.30, 0.39, 0.52, 1)
        let wallTop  = isF2 ? color(0.62, 0.38, 0.32, 1) : color(0.48, 0.58, 0.72, 1)
        let stripe   = isF2 ? color(0.96, 0.40, 0.10, 1) : color(0.84, 0.14, 0.16, 1)
        let trimDark = color(0.06, 0.08, 0.12, 1)

        let xOuter: Float = Float(FortressData.playerMinX) - 7.8
        let xInner: Float = Float(FortressData.playerMinX) - 2.2
        let wallH: Float = 46

        // Draw continuous 3D isometric armored bulkhead wall segments running seamlessly along Z
        for i in stride(from: count - 1, through: 0, by: -1) {
            let z0 = max(-14, startZ + Float(i) * 10)
            let z1 = min(56, z0 + 9.2)
            guard z1 > z0 + 0.5 else { continue }

            // Core extruded steel bulkhead
            drawIsoBox(x0: xOuter, x1: xInner, alt0: 0, alt1: wallH, z0: z0, z1: z1,
                       nearCol: nearDark, sideCol: sideMid, topCol: wallTop, into: &b)

            // Recessed armor inner plate along corridor face
            let r00 = Self.project(x: xInner, alt: 5, z: z0 + 0.8)
            let r10 = Self.project(x: xInner, alt: 5, z: z1 - 0.8)
            let r01 = Self.project(x: xInner, alt: wallH - 5, z: z0 + 0.8)
            b.quad(p00: r00, p10: r10, p01: r01, color: sideHi)

            // Armored base skirt shadow strip
            let b00 = Self.project(x: xInner, alt: 0, z: z0)
            let b10 = Self.project(x: xInner, alt: 0, z: z1)
            let b01 = Self.project(x: xInner, alt: 4, z: z0)
            b.quad(p00: b00, p10: b10, p01: b01, color: trimDark)

            // Racing stripe angled along the isometric corridor wall
            let st00 = Self.project(x: xInner, alt: wallH * 0.44, z: z0 + 0.2)
            let st10 = Self.project(x: xInner, alt: wallH * 0.44, z: z1 - 0.2)
            let st01 = Self.project(x: xInner, alt: wallH * 0.55, z: z0 + 0.2)
            b.quad(p00: st00, p10: st10, p01: st01, color: stripe)

            // Top bevel lip seam
            let lip00 = Self.project(x: xInner, alt: wallH - 3.5, z: z0)
            let lip10 = Self.project(x: xInner, alt: wallH - 3.5, z: z1)
            let lip01 = Self.project(x: xInner, alt: wallH, z: z0)
            b.quad(p00: lip00, p10: lip10, p01: lip01, color: wallTop)

            // "MAT-83" homage stenciled onto the crimson racing stripe along the isometric wall plane
            if i % 3 == 0 && (z1 - z0) > 6 {
                let wallSlope = Self.isoZtoSY / Self.isoZtoSX
                let mp = Self.project(x: xInner, alt: wallH * 0.465, z: (z0 + z1) * 0.5)
                b.shearedText("MAT-83", x: mp.x, y: mp.y, size: 10, style: .mono, align: .center,
                              color: color(0.92, 0.88, 0.86, 0.90), shearY: wallSlope, tracking: 0.5)
            }
            // Subtle amber beacon light on top of every 2nd bulkhead
            if i % 2 == 0 {
                let bp = Self.project(x: (xOuter + xInner) * 0.5, alt: wallH + 1, z: (z0 + z1) * 0.5)
                let blink = 0.60 + 0.40 * sin(Float(animTime) * 6.0 + Float(i))
                add.sprite("fx_glow", x: bp.x, y: bp.y, w: 28, h: 28, color: RGBA(2.2 * blink, 0.85 * blink, 0.15, 0))
            }
        }
    }

    /// Where a Hi-Res rocket is drawn. It starts inside the silo with only its nose showing, climbs out past the front
    /// rim, and has caught up with the simulation's own height ten ticks after launch. Drawing only: hits and timing
    /// still use `Rocket` itself.
    struct RocketPose {
        static let size = SIMD2<Float>(28, 92)
        /// Middle of the silo's round mouth above the deck point, and its half width and half height
        static let mouthY: Float = 18.6
        static let mouthRadius = SIMD2<Float>(17, 10.6)
        private static let climbTicks: Float = 10
        private static let startDepth: Float = 40

        let center: SIMD2<Float>
        let mouth: SIMD2<Float>
        let rise: Float            // 0 waiting in the silo ... 1 caught up with the simulation

        var isInSilo: Bool { center.y - Self.size.y / 2 < mouth.y }

        init(deck: SIMD2<Float>, age: Float) {
            let t = max(0, min(1, age / Self.climbTicks))
            rise = t * t * (3 - 2 * t)
            mouth = deck + SIMD2(0, Self.mouthY)
            center = deck + SIMD2(0, 24 + age * 2 * GameScene.isoAltToSY - Self.startDepth * (1 - rise))
        }

        /// The simulation moves a rocket once on the tick that launches it (2 up, one row nearer), so step that back
        /// to start level with its silo.
        init(_ r: Rocket, tickFraction: Float) {
            let row = Float(r.z + 1) - tickFraction
            self.init(deck: GameScene.project(x: Float(r.x), alt: 0, z: row), age: Float(r.alt - 2) / 2 + tickFraction)
        }

        /// Height of the mouth's front rim, `dx` from its middle: nothing below it can be seen
        func rimY(_ dx: Float) -> Float {
            let u = min(1, abs(dx) / Self.mouthRadius.x)
            return mouth.y - Self.mouthRadius.y * (1 - u * u).squareRoot()
        }
    }

    private func drawHiResRocket(_ pose: RocketPose, into b: inout SpriteBatch) {
        let size = RocketPose.size
        guard pose.isInSilo else {
            b.sprite("hires_rocket", x: pose.center.x, y: pose.center.y, w: size.x, h: size.y)
            return
        }
        let shade = 0.5 + 0.5 * pose.rise
        b.spriteAbove("hires_rocket", x: pose.center.x, y: pose.center.y, w: size.x, h: size.y, columns: 14,
                      color: RGBA(shade, shade, shade, 1), floor: pose.rimY)
    }

    private func drawHiResWorld(into b: inout SpriteBatch, additive add: inout SpriteBatch) {
        let interp = Float(game.subTickProgress)
        let dz = game.phase == .playing ? interp : 0
        let isSpace = (game.sectorKind == .space)

        if !isSpace {
            drawHiResSideWalls(count: 8, startZ: -6 - (scrollAccum.truncatingRemainder(dividingBy: 10)), into: &b, additive: &add)
        }

        // Scorched deck craters
        for cr in fx.craters {
            let p = Self.project(x: cr.worldX, alt: 0, z: cr.worldZ)
            b.sprite("fx_shadow", x: p.x, y: p.y, w: cr.radius * 2, h: cr.radius * 0.9, color: color(0.05, 0.04, 0.04, 0.7))
        }

        // 1. Soft elliptical contact shadows + glowing altitude drop-line & deck reticle beneath player
        if !isSpace {
            let pGround = Self.project(x: Float(game.playerX), alt: 0, z: 0)
            let pAir = Self.project(x: Float(game.playerX), alt: Float(game.playerAlt), z: 0)
            var alignedWithGate = false
            if let nextWall = game.objects.filter({ $0.isPassThroughWall && $0.z >= 0 && $0.z <= 46 }).min(by: { $0.z < $1.z }) {
                let altSafe = game.playerAlt >= nextWall.minAlt && game.playerAlt < nextWall.maxAlt
                let xSafe = game.playerX >= nextWall.minX && game.playerX < nextWall.maxX
                alignedWithGate = altSafe && xSafe
            }
            let reticleCol = alignedWithGate ? RGBA(0.08, 2.5, 0.30, 0) : RGBA(0.25, 1.05, 1.65, 0)
            let lineCol = alignedWithGate ? RGBA(0.08, 2.2, 0.28, 0) : RGBA(0.22, 0.92, 1.45, 0)
            b.sprite("fx_shadow", x: pGround.x, y: pGround.y, w: 96, h: 36, color: color(0, 0, 0, 0.68))
            add.segment("white", from: pGround, to: pAir, thickness: alignedWithGate ? 2.2 : 1.5, color: lineCol)
            add.sprite("fx_ring", x: pGround.x, y: pGround.y, w: 50, h: 20, color: reticleCol)
            for f in game.fighters where !f.exploding {
                let fg = Self.project(x: Float(f.x), alt: 0, z: Float(f.z) - dz)
                b.sprite("fx_shadow", x: fg.x, y: fg.y, w: 72, h: 30, color: color(0, 0, 0, 0.5))
            }
        }

        // 2. Painter-sorted world objects (back to front)
        let sortedObjects = game.objects.sorted { $0.z > $1.z }
        for obj in sortedObjects {
            let z = Float(obj.z) - dz
            guard z >= -5 && z <= 54 else { continue }
            switch obj.kind {
            case .fuel:
                let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                if obj.destroyed {
                    b.sprite("fx_shadow", x: p.x, y: p.y, w: 78, h: 34, color: color(0, 0, 0, 0.75))
                } else {
                    b.sprite("fx_shadow", x: p.x, y: p.y, w: 86, h: 36, color: color(0, 0, 0, 0.55))
                    b.sprite("hires_fuel", x: p.x, y: p.y + 30, w: 92, h: 74)
                }
            case .turret:
                let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                if obj.destroyed {
                    b.sprite("fx_shadow", x: p.x, y: p.y, w: 66, h: 28, color: color(0, 0, 0, 0.7))
                } else {
                    b.sprite("fx_shadow", x: p.x, y: p.y, w: 82, h: 34, color: color(0, 0, 0, 0.55))
                    b.sprite("hires_turret", x: p.x, y: p.y + 24, w: 88, h: 60)
                    add.sprite("fx_glow", x: p.x - 10, y: p.y + 38, w: 18, h: 18, color: RGBA(1.8, 0.5, 0.1, 0))
                }
            case .silo:
                let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                if obj.destroyed {
                    b.sprite("fx_shadow", x: p.x, y: p.y, w: 64, h: 28, color: color(0, 0, 0, 0.75))
                } else {
                    b.sprite("hires_silo", x: p.x, y: p.y + 12, w: 82, h: 60)
                    if obj.hasLaunchedRocket {
                        // Empty, scorched shaft
                        b.sprite("fx_shadow", x: p.x, y: p.y + RocketPose.mouthY, w: 42, h: 26, color: color(0.02, 0.01, 0.01, 0.8))
                        add.sprite("fx_glow", x: p.x, y: p.y + 14, w: 30, h: 16, color: RGBA(0.5, 0.12, 0.02, 0))
                    } else {
                        // Loaded: the rocket's nose waits in the shaft
                        add.sprite("fx_glow", x: p.x, y: p.y + 14, w: 44, h: 26, color: RGBA(0.45, 0.12, 0.02, 0))
                        drawHiResRocket(RocketPose(deck: p, age: 0), into: &b)
                    }
                }
            case .boss:
                if obj.isMechBoss {
                    let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                    if !obj.destroyed {
                        b.sprite("fx_shadow", x: p.x, y: p.y - 10, w: 176, h: 66, color: color(0, 0, 0, 0.78))
                        let bob = sin(Float(animTime) * 3.8) * 4.0
                        b.sprite("hires_boss_mech", x: p.x, y: p.y + 105 + bob, w: 196, h: 256)
                        // Glowing cyan chest core + crimson visor HDR bloom!
                        add.sprite("fx_glow", x: p.x - 4, y: p.y + 126 + bob, w: 68, h: 68, color: RGBA(0.35, 2.4, 3.2, 0))
                        add.sprite("fx_glow", x: p.x - 10, y: p.y + 178 + bob, w: 42, h: 16, color: RGBA(3.2, 0.25, 0.22, 0))
                        // Sleek framed Boss Health Bar + label
                        let bw: Float = 168
                        let frac = Float(max(0, game.bossEnergy)) / Float(max(1, game.bossMaxEnergy))
                        b.rect(x: p.x - bw / 2 - 4, y: p.y + 244, w: bw + 8, h: 28, color: color(0.02, 0.04, 0.09, 0.92))
                        b.text("ZAXXON MECH", x: p.x, y: p.y + 259, size: 10, style: .mono, align: .center, color: Self.bbcCyan)
                        b.rect(x: p.x - bw / 2, y: p.y + 247, w: bw, h: 9, color: color(0.42, 0.08, 0.08, 1))
                        b.rect(x: p.x - bw / 2, y: p.y + 247, w: bw * frac, h: 9, color: color(0.25, 0.95, 1.0, 1))
                    }
                } else {
                    // Fortress 1 twin power core targets (represented by armored silo/fuel core + cyan glow)
                    let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                    if !obj.destroyed {
                        b.sprite("fx_shadow", x: p.x, y: p.y, w: 92, h: 38, color: color(0, 0, 0, 0.6))
                        b.sprite("hires_silo", x: p.x, y: p.y + 26, w: 98, h: 72)
                        add.sprite("fx_glow", x: p.x, y: p.y + 34, w: 72, h: 72, color: RGBA(2.4, 0.45, 0.25, 0))
                        let bw: Float = 72
                        let frac = Float(max(0, game.bossEnergy)) / Float(max(1, game.bossMaxEnergy))
                        b.rect(x: p.x - bw / 2, y: p.y + 78, w: bw, h: 8, color: color(0.45, 0.08, 0.08, 1))
                        b.rect(x: p.x - bw / 2, y: p.y + 78, w: bw * frac, h: 8, color: color(1.0, 0.85, 0.2, 1))
                    }
                }
            case .smallWall:
                drawHiResSmallWall(obj, z: z, into: &b, additive: &add)
            case .largeWall:
                drawHiResLargeWall(obj, z: z, into: &b, additive: &add)
            case .electricWall:
                drawHiResElectricGate(obj, zOverride: z, into: &b, additive: &add)
            default:
                break
            }
        }

        // 3. Rockets
        for r in game.rockets where !r.exploding {
            let pose = RocketPose(r, tickFraction: dz)
            if pose.isInSilo {
                // Exhaust lighting up the shaft behind the climbing rocket
                add.sprite("fx_glow", x: pose.mouth.x, y: pose.mouth.y, w: 64, h: 40, color: RGBA(1.0, 0.42, 0.07, 0))
            } else {
                add.sprite("fx_glow", x: pose.center.x, y: pose.center.y - 44, w: 42, h: 52, color: RGBA(2.8, 1.3, 0.25, 0))
            }
            drawHiResRocket(pose, into: &b)
        }

        // 4. Enemy interceptors
        for f in game.fighters where !f.exploding {
            let p = Self.project(x: Float(f.x), alt: Float(f.y - Double(FortressData.groundY)), z: Float(f.z) - dz)
            b.sprite("hires_fighter", x: p.x, y: p.y, w: 108, h: 70)
            add.sprite("fx_glow", x: p.x - 16, y: p.y - 6, w: 28, h: 16, color: RGBA(2.2, 1.4, 0.35, 0))
        }

        // 5. Player hero starfighter (with glowing twin cyan ion thrusters!)
        if game.phase != .playerDying {
            let p = Self.project(x: Float(game.playerX), alt: Float(game.playerAlt), z: 0)
            add.sprite("fx_glow", x: p.x - 28, y: p.y - 16, w: 72, h: 48, color: RGBA(0.3, 1.5, 2.5, 0))
            b.sprite("hires_player", x: p.x, y: p.y, w: 118, h: 76)
        }

        // 6. HDR cyan plasma laser bolts
        for m in game.playerMissiles {
            let p0 = Self.project(x: Float(m.x), alt: Float(m.y - FortressData.groundY), z: Float(m.z))
            let p1 = Self.project(x: Float(m.x), alt: Float(m.y - FortressData.groundY), z: Float(m.z) + 5.5)
            add.segment("white", from: p0, to: p1, thickness: 11, color: RGBA(0.25, 1.2, 2.2, 0))
            add.segment("white", from: p0, to: p1, thickness: 4.5, color: RGBA(2.2, 3.0, 3.4, 0))
        }

        // 7. Enemy glowing plasma projectiles
        for em in game.enemyMissiles {
            let p = Self.project(x: Float(em.x), alt: Float(em.y - Double(FortressData.groundY)), z: Float(em.z))
            add.sprite("fx_glow", x: p.x, y: p.y, w: 34, h: 34, color: RGBA(2.8, 0.55, 0.18, 0))
            add.sprite("fx_glow", x: p.x, y: p.y, w: 14, h: 14, color: RGBA(3.5, 2.6, 1.4, 0))
        }

        // 8. Particle FX layer
        fx.draw(into: &b, additiveBatch: &add)
    }

    private func drawHiResWallBlock(x: Float, altLo: Float, altHi: Float, z: Float, into b: inout SpriteBatch) {
        let isF2 = (game.sectorKind == .fortress2)
        let dark = isF2 ? color(0.22, 0.10, 0.10, 1) : color(0.20, 0.26, 0.36, 1)
        let face = isF2 ? color(0.48, 0.24, 0.22, 1) : color(0.46, 0.54, 0.66, 1)
        let cap  = isF2 ? color(0.84, 0.54, 0.44, 1) : color(0.80, 0.85, 0.94, 1)

        let pLo = Self.project(x: x, alt: altLo, z: z)
        let pHi = Self.project(x: x, alt: altHi, z: z)
        let h = max(6, pHi.y - pLo.y)
        b.rect(x: pLo.x - 13, y: pLo.y, w: 26, h: h, color: dark)
        b.rect(x: pLo.x - 11, y: pLo.y + 3, w: 22, h: max(2, h - 8), color: face)
        b.rect(x: pLo.x - 13, y: pHi.y - 6, w: 26, h: 6, color: cap)
    }

    private func drawHiResSmallWall(_ obj: WorldObject, z: Float, into b: inout SpriteBatch, additive add: inout SpriteBatch) {
        let isF2 = (game.sectorKind == .fortress2)
        let near = isF2 ? color(0.30, 0.14, 0.14, 1) : color(0.24, 0.31, 0.42, 1)
        let side = isF2 ? color(0.20, 0.09, 0.09, 1) : color(0.14, 0.19, 0.28, 1)
        let top  = isF2 ? color(0.68, 0.42, 0.34, 1) : color(0.54, 0.64, 0.78, 1)
        drawIsoBox(x0: Float(obj.minX), x1: Float(obj.maxX), alt0: 0, alt1: Float(obj.maxAlt), z0: z - 1.5, z1: z + 1.5,
                   nearCol: near, sideCol: side, topCol: top, into: &b)
        let gL = Self.project(x: Float(obj.minX), alt: Float(obj.maxAlt), z: z - 1.5)
        let gR = Self.project(x: Float(obj.maxX), alt: Float(obj.maxAlt), z: z - 1.5)
        add.segment("white", from: gL, to: gR, thickness: 4, color: RGBA(2.2, 1.2, 0.15, 0))
    }

    private func drawHiResLargeWall(_ obj: WorldObject, z: Float, into b: inout SpriteBatch, additive add: inout SpriteBatch) {
        let isF2 = (game.sectorKind == .fortress2)
        let near = isF2 ? color(0.28, 0.13, 0.13, 1) : color(0.22, 0.29, 0.40, 1)
        let nearHi = isF2 ? color(0.38, 0.18, 0.17, 1) : color(0.30, 0.39, 0.52, 1)
        let side = isF2 ? color(0.16, 0.07, 0.07, 1) : color(0.12, 0.17, 0.25, 1)
        let top  = isF2 ? color(0.66, 0.40, 0.34, 1) : color(0.54, 0.64, 0.78, 1)
        let darkTrim = color(0.06, 0.08, 0.12, 1)
        let haz = isF2 ? color(1.0, 0.46, 0.08, 1) : color(0.95, 0.72, 0.08, 1)

        let wallTop: Float = 66
        let xMin = Float(FortressData.playerMinX) - 1.5
        let xMax = Float(FortressData.playerMaxXExclusive)
        let gapMin = Float(obj.minX)
        let gapMax = Float(obj.maxX)
        let gapAlt = Float(obj.minAlt)
        let z0 = z - 2.0, z1 = z + 2.0

        // Solid 3D isometric monoliths: left wing, lowered center notch, right wing
        drawIsoBox(x0: xMin, x1: gapMin, alt0: 0, alt1: wallTop, z0: z0, z1: z1, nearCol: near, sideCol: side, topCol: top, into: &b)
        drawIsoBox(x0: gapMin, x1: gapMax, alt0: 0, alt1: gapAlt, z0: z0, z1: z1, nearCol: nearHi, sideCol: side, topCol: haz, into: &b)
        drawIsoBox(x0: gapMax, x1: xMax, alt0: 0, alt1: wallTop, z0: z0, z1: z1, nearCol: near, sideCol: side, topCol: top, into: &b)

        // Subtle armor plate seams across the front face
        for altLine in [Float(14), Float(30), Float(46)] {
            if altLine < gapAlt {
                let l = Self.project(x: xMin, alt: altLine, z: z0)
                let r = Self.project(x: xMax, alt: altLine, z: z0)
                b.segment("white", from: l, to: r, thickness: 2, color: darkTrim)
            } else {
                let l0 = Self.project(x: xMin, alt: altLine, z: z0)
                let l1 = Self.project(x: gapMin, alt: altLine, z: z0)
                let r0 = Self.project(x: gapMax, alt: altLine, z: z0)
                let r1 = Self.project(x: xMax, alt: altLine, z: z0)
                b.segment("white", from: l0, to: l1, thickness: 2, color: darkTrim)
                b.segment("white", from: r0, to: r1, thickness: 2, color: darkTrim)
            }
        }
        // Subtle vertical armor panel joints
        for vx in stride(from: xMin + 8, to: xMax - 2, by: 9) {
            let maxA = (vx >= gapMin && vx < gapMax) ? gapAlt : wallTop
            let p0 = Self.project(x: vx, alt: 0, z: z0)
            let p1 = Self.project(x: vx, alt: maxA, z: z0)
            b.segment("white", from: p0, to: p1, thickness: 1.5, color: color(0.06, 0.08, 0.13, 0.6))
        }
        // Glowing amber guide edge on the safe notch threshold
        let gL = Self.project(x: gapMin, alt: gapAlt, z: z0)
        let gR = Self.project(x: gapMax, alt: gapAlt, z: z0)
        add.segment("white", from: gL, to: gR, thickness: 5, color: RGBA(2.4, 1.35, 0.22, 0))
        add.sprite("fx_glow", x: gL.x, y: gL.y, w: 30, h: 30, color: RGBA(2.8, 1.2, 0.18, 0))
        add.sprite("fx_glow", x: gR.x, y: gR.y, w: 30, h: 30, color: RGBA(2.8, 1.2, 0.18, 0))
    }

    private func drawHiResElectricGate(_ obj: WorldObject, zOverride: Float? = nil, into b: inout SpriteBatch, additive add: inout SpriteBatch) {
        let z = zOverride ?? Float(obj.z)
        let isF2 = (game.sectorKind == .fortress2)
        let near = isF2 ? color(0.26, 0.12, 0.12, 1) : color(0.18, 0.25, 0.36, 1)
        let side = isF2 ? color(0.14, 0.06, 0.06, 1) : color(0.10, 0.14, 0.22, 1)
        let top  = isF2 ? color(0.62, 0.36, 0.30, 1) : color(0.46, 0.56, 0.72, 1)
        let darkTrim = color(0.06, 0.08, 0.12, 1)

        let wallTop: Float = 62
        let xMin = Float(FortressData.playerMinX) - 1.5
        let xMax = Float(FortressData.playerMaxXExclusive)
        let gapMin = Float(obj.minX)
        let gapMax = Float(obj.maxX)
        let gAlt0 = Float(obj.minAlt)
        let gAlt1 = Float(obj.maxAlt)
        let z0 = z - 2.2, z1 = z + 2.2

        // Solid 3D isometric bunker arch (left pillar, lower sill, upper lintel, right pillar)
        drawIsoBox(x0: xMin, x1: gapMin, alt0: 0, alt1: wallTop, z0: z0, z1: z1, nearCol: near, sideCol: side, topCol: top, into: &b)
        drawIsoBox(x0: gapMin, x1: gapMax, alt0: 0, alt1: gAlt0, z0: z0, z1: z1, nearCol: near, sideCol: side, topCol: darkTrim, into: &b)
        drawIsoBox(x0: gapMin, x1: gapMax, alt0: gAlt1, alt1: wallTop, z0: z0, z1: z1, nearCol: near, sideCol: side, topCol: top, into: &b)
        drawIsoBox(x0: gapMax, x1: xMax, alt0: 0, alt1: wallTop, z0: z0, z1: z1, nearCol: near, sideCol: side, topCol: top, into: &b)

        // Subtle armor plate seams
        for vx in stride(from: xMin + 8, to: xMax - 2, by: 9) {
            if vx >= gapMin && vx < gapMax {
                let b0 = Self.project(x: vx, alt: 0, z: z0), b1 = Self.project(x: vx, alt: gAlt0, z: z0)
                let t0 = Self.project(x: vx, alt: gAlt1, z: z0), t1 = Self.project(x: vx, alt: wallTop, z: z0)
                b.segment("white", from: b0, to: b1, thickness: 1.5, color: color(0.05, 0.07, 0.12, 0.65))
                b.segment("white", from: t0, to: t1, thickness: 1.5, color: color(0.05, 0.07, 0.12, 0.65))
            } else {
                let p0 = Self.project(x: vx, alt: 0, z: z0), p1 = Self.project(x: vx, alt: wallTop, z: z0)
                b.segment("white", from: p0, to: p1, thickness: 1.5, color: color(0.05, 0.07, 0.12, 0.65))
            }
        }

        // Recessed dark interior behind the pulsing crimson-orange energy field
        let f00 = Self.project(x: gapMin, alt: gAlt0, z: z0 + 0.3)
        let f10 = Self.project(x: gapMax, alt: gAlt0, z: z0 + 0.3)
        let f01 = Self.project(x: gapMin, alt: gAlt1, z: z0 + 0.3)
        b.quad(p00: f00, p10: f10, p01: f01, color: color(0.14, 0.02, 0.01, 0.55))

        // 5 sizzling deep crimson-orange HDR laser force-field beams (balanced so they glow crimson, not flat white!)
        let pulse = 0.85 + 0.22 * sin(Float(animTime) * 18.0)
        for beam in 0..<5 {
            let frac = Float(beam) / 4.0
            let alt = gAlt0 + 1.4 + frac * (gAlt1 - gAlt0 - 2.8)
            let pL = Self.project(x: gapMin, alt: alt, z: z0)
            let pR = Self.project(x: gapMax, alt: alt, z: z0)
            add.segment("white", from: pL, to: pR, thickness: 8.5, color: RGBA(2.2 * pulse, 0.22 * pulse, 0.04, 0))
            add.segment("white", from: pL, to: pR, thickness: 2.2, color: RGBA(2.8, 0.95, 0.28, 0))
        }
        // Glowing emitter nodes on both sides of the archway
        let eL = Self.project(x: gapMin, alt: (gAlt0 + gAlt1) * 0.5, z: z0)
        let eR = Self.project(x: gapMax, alt: (gAlt0 + gAlt1) * 0.5, z: z0)
        add.sprite("fx_glow", x: eL.x, y: eL.y, w: 46, h: 64, color: RGBA(2.8, 0.35, 0.08, 0))
        add.sprite("fx_glow", x: eR.x, y: eR.y, w: 46, h: 64, color: RGBA(2.8, 0.35, 0.08, 0))
    }

    // MARK: Vertical Arcade Zaxxon Altimeter (H - L)

    private func drawAltimeterHUD(into b: inout SpriteBatch) {
        let ax: Float = 26, ay: Float = 160, aw: Float = 24, ah: Float = 380
        b.rect(x: ax - 6, y: ay - 26, w: aw + 18, h: ah + 70, color: color(0.02, 0.04, 0.10, 0.78))
        b.rect(x: ax, y: ay, w: aw, h: ah, color: color(0.08, 0.14, 0.24, 0.9))
        b.text("ALT", x: ax + aw / 2, y: ay + ah + 26, size: 10, style: .mono, align: .center, color: color(0.75, 0.88, 1.0, 0.95))
        b.text("H", x: ax + aw / 2, y: ay + ah + 8, size: 13, style: .mono, align: .center, color: Self.bbcCyan)
        b.text("L", x: ax + aw / 2, y: ay - 18, size: 13, style: .mono, align: .center, color: Self.bbcYellow)

        // Highlight safe gate altitude bracket when approaching a wall or laser gate
        let maxAlt = Float(FortressData.playerMaxYExclusive - 1 - FortressData.groundY)
        if let nextWall = game.objects.filter({ $0.isPassThroughWall && $0.z >= 0 && $0.z <= 46 }).min(by: { $0.z < $1.z }) {
            let y0 = ay + max(0, min(1, Float(nextWall.minAlt) / maxAlt)) * ah
            let y1 = ay + max(0, min(1, Float(nextWall.maxAlt) / maxAlt)) * ah
            let bh = max(10, y1 - y0)
            let altSafe = game.playerAlt >= nextWall.minAlt && game.playerAlt < nextWall.maxAlt
            let bracketCol = altSafe ? color(0.15, 0.92, 0.36, 0.92) : color(1.0, 0.65, 0.12, 0.92)
            b.rect(x: ax + 2, y: y0, w: aw - 4, h: bh, color: bracketCol)

            let midY = y0 + bh * 0.5 - 5
            if altSafe {
                b.text("OK", x: ax + aw + 14, y: midY, size: 12, style: .mono, align: .left, color: Self.bbcGreen)
            } else {
                let blink = (Int(animTime * 6) % 2 == 0) ? 1.0 : Float(0.55)
                let label = (game.playerAlt < nextWall.minAlt) ? "UP" : "DN"
                b.text(label, x: ax + aw + 14, y: midY, size: 12, style: .mono, align: .left, color: color(1.0, 0.68, 0.14, blink))
            }
        }

        // Tick marks
        for i in 0...8 {
            let ty = ay + (Float(i) / 8.0) * ah
            b.rect(x: ax, y: ty, w: (i % 2 == 0) ? aw : aw * 0.55, h: 1.5, color: color(0.5, 0.7, 0.9, 0.5))
        }

        // Glowing cyan current altitude marker
        let frac = max(0, min(1, Float(game.playerAlt) / maxAlt))
        let my = ay + frac * ah
        b.rect(x: ax - 3, y: my - 4, w: aw + 12, h: 8, color: Self.bbcCyan)
        b.rect(x: ax, y: my - 1.5, w: aw + 6, h: 3, color: Self.bbcWhite)
    }

    /// What starts a game with the control chosen on F8.
    private var startPrompt: String {
        switch controlMode {
        case .joystick: return "PRESS SPACE, F1 OR ✕ / A TO PLAY"
        case .mouse: return "PRESS SPACE, F1 OR CLICK TO PLAY"
        default: return "PRESS SPACE OR F1 TO PLAY"
        }
    }

    // MARK: Hi-Res Title Screen

    private func drawHiResTitleOverlay(into b: inout SpriteBatch) {
        // Sleek top title banner — leaves the entire hero fortress & starfighter completely unobstructed!
        let navy = color(0.01, 0.02, 0.06, 0.94)
        TitlePanel.box(into: &b, x: 182, y: 582, w: 660, h: 118,
                       style: .ruled(top: Self.bbcCyan, bottom: color(0.95, 0.25, 0.22, 1), fill: navy, lineWidth: 4))
        b.text("FORTRESS", x: Self.picW * 0.5, y: 618, size: 70, style: .display, align: .center, color: Self.bbcWhite, tracking: 8)
        b.text("ZAXXON 2027 HI-RES EDITION", x: Self.picW * 0.5, y: 593, size: 14, style: .mono, align: .center, color: Self.bbcCyan, tracking: 2)

        if Int(animTime * 2.2) % 2 == 0 {
            let prompt = startPrompt
            TitlePanel.box(into: &b, x: 242, y: 526, w: 540, h: 40, style: .init(fill: navy))
            b.text(prompt, x: Self.picW * 0.5, y: 539, size: 18, style: .micro, align: .center, color: Self.bbcYellow)
        }

        // Compact horizontal Top-3 High Score strip anchored neatly below the action
        TitlePanel.box(into: &b, x: 78, y: 82, w: 868, h: 52, style: .init(fill: navy, top: color(0.95, 0.28, 0.22, 0.9)))
        b.text("TOP 3", x: 102, y: 101, size: 13, style: .mono, align: .left, color: color(1.0, 0.35, 0.28, 1))
        for i in 0..<min(3, game.highScores.entries.count) {
            let e = game.highScores.entries[i]
            let colX = Float(210 + i * 248)
            b.text(String(format: "%d. %06d %@", i + 1, e.score, e.name), x: colX, y: 100, size: 14, style: .micro, align: .left, color: i == 0 ? Self.bbcYellow : Self.bbcWhite)
        }

        TitlePanel.box(into: &b, x: 78, y: 38, w: 868, h: 34, style: .init(fill: navy))
        b.text("F4 MUSIC · F5 SCORES · F6 CONTROLS · F7 BRIEFING · F9 \(rulesMode.title) · F12 \(displayMode.title)", x: Self.picW * 0.5, y: 50, size: 13, style: .mono, align: .center, color: Self.bbcWhite)
    }

    // MARK: Authentic BBC Micro MODE 1 World (F12 off)

    private func drawBBCTitleBackground(into b: inout SpriteBatch) {
        let playY = Self.bottomBandH
        let playH = Self.picH - Self.topBandH - Self.bottomBandH
        b.rect(x: 0, y: playY, w: Self.picW, h: playH, color: Self.bbcBlue)
        let l0 = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: -4)
        let l1 = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: 54)
        let r0 = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: -4)
        let r1 = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: 54)
        b.segment("white", from: l0, to: l1, thickness: 3, color: Self.bbcWhite)
        b.segment("white", from: r0, to: r1, thickness: 3, color: Self.bbcWhite)
        let sp = Self.project(x: 24, alt: 0, z: -2)
        b.sprite("sprite_player_even_mask", x: sp.x, y: sp.y, w: 68, h: 42, color: Self.bbcBlack)
        b.sprite("sprite_player_even", x: sp.x, y: sp.y + 84, w: 72, h: 58)
        let ep = Self.project(x: 68, alt: 0, z: 32)
        b.sprite("sprite_fuel", x: ep.x + 12, y: ep.y + 34, w: 52, h: 84)
    }

    private func drawBBCWorld(into b: inout SpriteBatch) {
        let playY = Self.bottomBandH
        let playH = Self.picH - Self.topBandH - Self.bottomBandH
        let sky: RGBA = (game.phase == .playerDying)
            ? Self.bbcAllColours[(game.tickCount / 2) % Self.bbcAllColours.count]
            : ((game.sectorKind == .space) ? Self.bbcBlack : Self.bbcBlue)
        b.rect(x: 0, y: playY, w: Self.picW, h: playH, color: sky)

        if game.sectorKind != .space {
            let l0 = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: -2)
            let l1 = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: 50)
            let r0 = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: -2)
            let r1 = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: 50)
            b.segment("white", from: l0, to: l1, thickness: 3, color: Self.bbcWhite)
            b.segment("white", from: r0, to: r1, thickness: 3, color: Self.bbcWhite)
            for span in game.panelSpans {
                for k in 0..<(span.length * 2) {
                    let z = Float(span.startZ) + Float(k * 12)
                    guard z >= -14 && z <= 52 else { continue }
                    let p = Self.project(x: Float(FortressData.playerMinX) - 7, alt: 0, z: z)
                    b.sprite("sprite_panel", x: p.x, y: p.y + 40, w: 124, h: 212)
                }
            }
            for zTick in stride(from: 0, through: 48, by: 8) {
                let a = Self.project(x: Float(FortressData.playerMinX), alt: 0, z: Float(zTick))
                let c = Self.project(x: Float(FortressData.playerMaxXExclusive), alt: 0, z: Float(zTick))
                b.segment("white", from: a, to: c, thickness: 1.5, color: color(0.15, 0.25, 1.0, 0.55))
            }
            let pShadow = Self.project(x: Float(game.playerX), alt: 0, z: 0)
            b.sprite(game.isPlayerOddFrame ? "sprite_player_odd_mask" : "sprite_player_even_mask", x: pShadow.x, y: pShadow.y, w: 64, h: 40, color: Self.bbcBlack)
        }

        for obj in game.objects.sorted(by: { $0.z > $1.z }) {
            let z = Float(obj.z)
            guard z >= -4 && z <= 52 else { continue }
            switch obj.kind {
            case .fuel:
                let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                b.sprite(obj.destroyed ? (obj.explosionTimer > 0 ? "sprite_explosion_large" : "sprite_destroyed_large") : "sprite_fuel", x: p.x, y: p.y + 34, w: 52, h: 84)
            case .turret:
                let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                b.sprite(obj.destroyed ? (obj.explosionTimer > 0 ? "sprite_explosion_small" : "sprite_destroyed_small") : "sprite_turret", x: p.x, y: p.y + 26, w: 52, h: 68)
            case .silo:
                let p = Self.project(x: Float(obj.centerX), alt: 0, z: z)
                b.sprite(obj.destroyed ? "sprite_destroyed_small" : (obj.hasLaunchedRocket ? "sprite_silo_launched" : "sprite_silo"), x: p.x, y: p.y + 14, w: 50, h: 48)
            case .boss:
                let p = Self.project(x: Float(obj.centerX), alt: 4, z: z)
                b.sprite(obj.destroyed ? "sprite_explosion_large" : "sprite_boss", x: p.x, y: p.y + 34, w: obj.isMechBoss ? 110 : 68, h: obj.isMechBoss ? 136 : 88)
            case .smallWall:
                var x = Float(obj.minX)
                while x <= Float(obj.maxX) { drawWallColumn(x: x, altLo: 0, altHi: Float(obj.maxAlt), z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b); x += 2.2 }
            case .largeWall:
                var x = Float(FortressData.playerMinX)
                while x <= Float(FortressData.playerMaxXExclusive) {
                    let inGap = x >= Float(obj.minX) && x < Float(obj.maxX)
                    drawWallColumn(x: x, altLo: 0, altHi: inGap ? Float(obj.minAlt) : 66, z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
                    x += 2.0
                }
            case .electricWall:
                var x = Float(FortressData.playerMinX); var gi = 0
                while x <= Float(FortressData.playerMaxXExclusive) {
                    let inGap = x >= Float(obj.minX) && x < Float(obj.maxX)
                    if inGap {
                        drawWallColumn(x: x, altLo: 0, altHi: Float(obj.minAlt), z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
                        drawWallColumn(x: x, altLo: Float(obj.maxAlt), altHi: 62, z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
                        if obj.fenceActive && (game.tickCount % 2 == 0) && (gi % 2 == 0) {
                            let fp = Self.project(x: x, alt: Float(obj.minAlt + obj.maxAlt) * 0.5, z: z)
                            b.sprite("sprite_electric_fence", x: fp.x, y: fp.y, w: 16, h: 36)
                        }
                        gi += 1
                    } else {
                        drawWallColumn(x: x, altLo: 0, altHi: 62, z: z, fill: Self.bbcWhite, outline: Self.bbcBlack, into: &b)
                    }
                    x += 2.0
                }
            default: break
            }
        }
        for r in game.rockets {
            // One row back, level with its silo: the simulation moves a rocket once on the tick that launches it
            let p = Self.project(x: Float(r.x), alt: Float(r.alt), z: Float(r.z + 1))
            b.sprite(r.exploding ? "sprite_rocket_explosion" : ((game.tickCount % 2 == 0) ? "sprite_rocket_one" : "sprite_rocket_two"), x: p.x, y: p.y + 24, w: 34, h: 78)
        }
        for f in game.fighters {
            let p = Self.project(x: Float(f.x), alt: Float(f.y - Double(FortressData.groundY)), z: Float(f.z))
            b.sprite(f.exploding ? "sprite_fighter_explosion" : ((game.tickCount % 2 == 0) ? "sprite_fighter_even" : "sprite_fighter_odd"), x: p.x, y: p.y, w: 64, h: 78)
        }
        let pPos = Self.project(x: Float(game.playerX), alt: Float(game.playerAlt), z: 0)
        b.sprite(game.phase == .playerDying ? ((game.tickCount / 2) % 2 == 0 ? "sprite_player_explosion_one" : "sprite_player_explosion_two") : (game.isPlayerOddFrame ? "sprite_player_odd" : "sprite_player_even"), x: pPos.x, y: pPos.y, w: 68, h: 56)
        for m in game.playerMissiles {
            let p0 = Self.project(x: Float(m.x), alt: Float(m.y - FortressData.groundY), z: Float(m.z))
            let p1 = Self.project(x: Float(m.x), alt: Float(m.y - FortressData.groundY), z: Float(m.z + 3))
            b.segment("white", from: p0, to: p1, thickness: 6, color: Self.bbcWhite)
        }
        for em in game.enemyMissiles {
            let p = Self.project(x: Float(em.x), alt: Float(em.y - Double(FortressData.groundY)), z: Float(em.z))
            b.sprite((game.tickCount % 2 == 0) ? "sprite_enemy_missile_even" : "sprite_enemy_missile_odd", x: p.x, y: p.y, w: 32, h: 20)
        }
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

    // MARK: Shared BBC Frame HUD & Pages

    private func drawScoreLine(into b: inout SpriteBatch) {
        b.rect(x: 0, y: Self.picH - Self.topBandH, w: Self.picW, h: Self.topBandH, color: Self.bbcBlack)
        let snap = game.snapshot
        let baseY = Self.picH - 29
        b.text(String(format: "SCORE %06d", snap.score), x: 24, y: baseY, size: 22, style: .micro, align: .left, color: Self.bbcWhite)
        b.text(String(format: "HIGH %06d", snap.highScore), x: Self.picW * 0.5, y: baseY, size: 22, style: .micro, align: .center, color: Self.bbcYellow)
        let rightLabel = (snap.sectorKind == .space) ? "SPACE" : (snap.hardLoop ? "LEVEL \(snap.levelNumber)*" : snap.sectorKind.title)
        b.text(rightLabel, x: Self.picW - 24, y: baseY, size: 21, style: .micro, align: .right, color: snap.sectorKind == .fortress2 ? Self.bbcRed : Self.bbcCyan)
    }

    private func drawBottomHUD(into b: inout SpriteBatch, sprites: inout SpriteBatch) {
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.bottomBandH, color: Self.bbcBlack)
        let snap = game.snapshot
        let spares = max(0, min(6, snap.lives - 1))
        let shipIcon = (displayMode == .modern) ? "hires_player" : "sprite_player_even"
        for i in 0..<spares {
            sprites.sprite(shipIcon, x: 34 + Float(i) * 34, y: 12, w: 28, h: 18)
        }
        if spares == 0 {
            b.text("LAST SHIP", x: 22, y: 7, size: 12, style: .micro, align: .left, color: Self.bbcRed)
        }

        let px0: Float = 330, pw: Float = 260
        let frac = Float(snap.distanceInLevel) / Float(max(1, snap.totalLevelDistance))
        b.rect(x: px0, y: 8, w: pw, h: 8, color: color(0.18, 0.18, 0.28, 1))
        b.rect(x: px0, y: 8, w: pw * min(1, max(0, frac)), h: 8, color: snap.sectorKind == .fortress2 ? Self.bbcRed : Self.bbcCyan)
        let secTxt = (snap.sectorKind == .space) ? "DOGFIGHT" : "SEC \(snap.sectionIndex + 1)/\(snap.totalSections)"
        b.text(secTxt, x: px0 - 12, y: 6, size: 12, style: .micro, align: .right, color: Self.bbcWhite)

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

    private func drawBBCTitleOverlay(into b: inout SpriteBatch) {
        let rows: [RGBA] = [
            BBCTitle.yellow, BBCTitle.yellow, BBCTitle.red, BBCTitle.red,
            BBCTitle.white, BBCTitle.white, BBCTitle.cyan, BBCTitle.cyan,
        ]
        BBCTitle.draw("FORTRESS", into: &b, cx: Self.picW * 0.5, cy: 560, width: 760, maxPixel: 14, rows: rows)
        TitlePanel.box(into: &b, x: 180, y: 468, w: 664, h: 36, style: .solid)
        b.text("BBC MICRO (PACE SOFTWARE, 1983)", x: Self.picW * 0.5, y: 480, size: 18, style: .micro, align: .center, color: Self.bbcCyan)
        if Int(animTime * 2.2) % 2 == 0 {
            let prompt = startPrompt
            TitlePanel.box(into: &b, x: 200, y: 392, w: 624, h: 46, style: .solid)
            b.text(prompt, x: Self.picW * 0.5, y: 407, size: 21, style: .micro, align: .center, color: Self.bbcYellow)
        }
        TitlePanel.box(into: &b, x: 252, y: 170, w: 520, h: 190, style: .solid)
        b.text("THE TERRIFIC TEN — TOP 3", x: Self.picW * 0.5, y: 326, size: 18, style: .micro, align: .center, color: Self.bbcRed)
        for i in 0..<min(3, game.highScores.entries.count) {
            let e = game.highScores.entries[i]
            let rowY = Float(286 - i * 38)
            b.text(String(format: "%d.  %06d  %@", i + 1, e.score, e.name), x: 300, y: rowY, size: 20, style: .micro, align: .left, color: i == 0 ? Self.bbcYellow : Self.bbcWhite)
        }
        TitlePanel.box(into: &b, x: 120, y: 90, w: 784, h: 40, style: .solid)
        b.text("F5 HI-SCORES · F6 CONTROLS · F7 BRIEFING · F9 \(rulesMode.title) · F12 BBC", x: Self.picW * 0.5, y: 104, size: 14, style: .micro, align: .center, color: Self.bbcWhite)
    }

    private func drawPage(_ page: Page, into b: inout SpriteBatch, sprites: inout SpriteBatch, hiRes: Bool) {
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
                ("FLY (JOYSTICK)", "LEFT STICK / D-PAD + RUMBLE (F8)"),
                ("PAUSE / RESUME", "F2, ESC, P OR OPTIONS / ✕ TO RESUME"),
                ("SOUND / MUSIC", "F3 SOUND · F4 SYNTHWAVE MUSIC"),
                ("RULES MODE", "F9: ARCADE (ZAXXON) / BBC (1983)"),
                ("DISPLAY MODE", "F12 OR G: HI-RES / BBC MICRO"),
                ("FULLSCRN / END GAME", "F10 (CTRL+CMD+F) · F11 (END GAME / TITLE)"),
            ]
            for (i, row) in rows.enumerated() {
                let y = Float(566 - i * 40)
                b.text(row.0, x: 140, y: y, size: 17, style: .micro, align: .left, color: Self.bbcCyan)
                b.text(row.1, x: 430, y: y, size: 17, style: .micro, align: .left, color: Self.bbcWhite)
            }
            b.text("F8: \(controllerSession.statusText(showNoController: true))  ·  F9: \(rulesMode.title)  ·  F12: \(displayMode.title)", x: Self.picW * 0.5, y: 122, size: 16, style: .micro, align: .center, color: Self.bbcYellow)
        case .briefing:
            b.text("MISSION BRIEFING", x: Self.picW * 0.5, y: 632, size: 30, style: .title, align: .center, color: Self.bbcYellow)
            b.text("FORTRESS 1 → SPACE SECTOR → FORTRESS 2 & ZAXXON MECH", x: Self.picW * 0.5, y: 584, size: 16, style: .micro, align: .center, color: Self.bbcCyan)
            let scoring: [(String, String, String, String)] = [
                ("hires_rocket", "sprite_rocket_one", "ROCKET (IN FLIGHT)", "100 PTS"),
                ("hires_fuel", "sprite_fuel", "FUEL TANK (+12 / +11 FUEL)", "200 PTS"),
                ("hires_turret", "sprite_turret", "GUN TURRET", "300 PTS"),
                ("hires_silo", "sprite_silo", "ROCKET SILO", "300 PTS"),
                ("hires_fighter", "sprite_fighter_even", "ENEMY FIGHTER", "750 PTS"),
                ("hires_boss_mech", "sprite_boss", "ZAXXON MECH BOSS (8 HITS)", "10,000 PTS"),
            ]
            for (i, row) in scoring.enumerated() {
                let y = Float(534 - i * 44)
                if !hiRes { b.rect(x: 166, y: y - 12, w: 46, h: 40, color: Self.bbcBlue) }
                sprites.sprite(hiRes ? row.0 : row.1, x: 190, y: y + 8, w: hiRes ? 36 : 30, h: hiRes ? 36 : 34)
                b.text(row.2, x: 240, y: y, size: 17, style: .micro, align: .left, color: Self.bbcWhite)
                b.text(row.3, x: 860, y: y, size: 17, style: .micro, align: .right, color: Self.bbcYellow)
            }
            b.rect(x: 108, y: 172, w: 808, h: 74, color: color(0.06, 0.10, 0.24, 0.92))
            b.rect(x: 108, y: 244, w: 808, h: 2, color: Self.bbcCyan)
            b.text("WALLS & LASER GATES", x: Self.picW * 0.5, y: 224, size: 14, style: .micro, align: .center, color: Self.bbcYellow)
            b.text("MATCH ALTIMETER BAR TO BRACKET (GREEN = OK, AMBER UP/DN = CLIMB/DIVE)", x: Self.picW * 0.5, y: 202, size: 12, style: .micro, align: .center, color: Self.bbcWhite)
            b.text("ALIGN DECK RING WITH OPENING · FLY THROUGH THE PULSING BEAMS", x: Self.picW * 0.5, y: 182, size: 12, style: .micro, align: .center, color: Self.bbcGreen)
            b.text("SPACE SECTOR BONUS: +2,000  ·  EXTRA LIFE AT 10,000", x: Self.picW * 0.5, y: 146, size: 14, style: .micro, align: .center, color: Self.bbcGreen)
            b.text("USE F9 TO SWITCH BETWEEN ARCADE ZAXXON & 1983 BBC RULES", x: Self.picW * 0.5, y: 118, size: 13, style: .micro, align: .center, color: Self.bbcWhite)
        }
        b.text("PRESS ESC, ○/B OR SAME F-KEY TO CLOSE", x: Self.picW * 0.5, y: 86, size: 14, style: .micro, align: .center, color: color(0.65, 0.75, 0.9, 1))
    }

    private func drawCompletionScreen(into b: inout SpriteBatch, sprites: inout SpriteBatch, hiRes: Bool) {
        b.rect(x: 0, y: 0, w: Self.picW, h: Self.picH - Self.topBandH, color: hiRes ? color(0.02, 0.03, 0.09, 0.85) : Self.bbcBlack)
        b.text("AMCOM'S FORTRESS", x: Self.picW * 0.5, y: 540, size: 36, style: .title, align: .center, color: Self.bbcYellow)
        b.text(game.lastBonusText.isEmpty ? "NICE ONE!!" : game.lastBonusText, x: Self.picW * 0.5, y: 468, size: 28, style: .title, align: .center, color: Self.bbcCyan)
        sprites.sprite(hiRes ? "hires_player" : "sprite_player_even", x: Self.picW * 0.5, y: 365, w: hiRes ? 220 : 128, h: hiRes ? 140 : 104)
        b.text(game.rulesMode == .arcade ? "NEXT SECTOR INCOMING..." : "(NOW DO IT AGAIN!!)", x: Self.picW * 0.5, y: 260, size: 22, style: .micro, align: .center, color: Self.bbcRed)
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
        let statusLine = "F8: \(controllerSession.statusText(showNoController: false))  ·  F9: \(rulesMode.title)  ·  F12: \(displayMode.title)"
        switch controllerSession.pauseBanner {
        case .disconnected:
            b.rect(x: 152, y: 226, w: 720, h: 286, color: Self.bbcBlack)
            b.rect(x: 158, y: 232, w: 708, h: 274, color: color(0.04, 0.07, 0.18, 0.96))
            b.text("PAUSED", x: Self.picW * 0.5, y: 436, size: 38, style: .title, align: .center, color: Self.bbcYellow)
            b.text("CONTROLLER DISCONNECTED", x: Self.picW * 0.5, y: 386, size: 18, style: .micro, align: .center, color: color(1.0, 0.38, 0.24))
            b.text("RECONNECT CONTROLLER OR PRESS SPACE / F1 FOR KEYS", x: Self.picW * 0.5, y: 346, size: 13, style: .micro, align: .center, color: Self.bbcWhite)
            b.text("F11 TO END GAME (RETURN TO TITLE)", x: Self.picW * 0.5, y: 308, size: 14, style: .micro, align: .center, color: Self.bbcYellow)
            b.text(statusLine, x: Self.picW * 0.5, y: 262, size: 14, style: .micro, align: .center, color: Self.bbcCyan)
        case .reconnected:
            b.rect(x: 162, y: 226, w: 700, h: 286, color: Self.bbcBlack)
            b.rect(x: 168, y: 232, w: 688, h: 274, color: color(0.04, 0.07, 0.18, 0.96))
            b.text("PAUSED", x: Self.picW * 0.5, y: 436, size: 38, style: .title, align: .center, color: Self.bbcYellow)
            b.text("CONTROLLER RECONNECTED", x: Self.picW * 0.5, y: 386, size: 18, style: .micro, align: .center, color: color(0.45, 0.96, 0.44))
            b.text("PRESS F1, F2, SPACE OR ✕ / A / OPTIONS TO RESUME", x: Self.picW * 0.5, y: 346, size: 14, style: .micro, align: .center, color: Self.bbcWhite)
            b.text("F11 TO END GAME (RETURN TO TITLE)", x: Self.picW * 0.5, y: 308, size: 14, style: .micro, align: .center, color: Self.bbcYellow)
            b.text(statusLine, x: Self.picW * 0.5, y: 262, size: 14, style: .micro, align: .center, color: Self.bbcCyan)
        case .none:
            b.rect(x: 172, y: 238, w: 680, h: 262, color: Self.bbcBlack)
            b.rect(x: 178, y: 244, w: 668, h: 250, color: color(0.04, 0.07, 0.18, 0.96))
            b.text("PAUSED", x: Self.picW * 0.5, y: 418, size: 40, style: .title, align: .center, color: Self.bbcYellow)
            b.text("F1, F2, ESC OR ✕ / A / OPTIONS TO RESUME", x: Self.picW * 0.5, y: 358, size: 15, style: .micro, align: .center, color: Self.bbcWhite)
            b.text("F11 TO END GAME (RETURN TO TITLE)", x: Self.picW * 0.5, y: 320, size: 15, style: .micro, align: .center, color: Self.bbcYellow)
            b.text(statusLine, x: Self.picW * 0.5, y: 274, size: 15, style: .micro, align: .center, color: Self.bbcCyan)
        }
    }
}
