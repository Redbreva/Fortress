import Foundation

/// Deterministic 25 Hz BBC Micro Fortress simulation matching the 1983 PACE/Amcom
/// 6502 rules verified in Fortress_BBC_Disassembly.
public final class FortressGame {
    public private(set) var phase: GamePhase = .title
    public var rulesMode: RulesMode = .arcade
    public private(set) var course = CourseCursor()
    public let highScores: HighScores
    public var sectorKind: SectorKind { course.sectorKind }

    // Player state
    public private(set) var playerX: Int = FortressData.playerStartX
    public private(set) var playerY: Int = FortressData.playerStartY
    public var playerAlt: Int { playerY - FortressData.groundY }
    public var isPlayerOddFrame: Bool { (playerX & 2) != 0 }

    public private(set) var score: Int = 0
    public private(set) var lives: Int = FortressData.initialLives
    public private(set) var fuel: Int = FortressData.initialFuel
    public private(set) var fuelDrainCooldown: Int = FortressData.fuelDrainCooldownTicks
    public private(set) var bossEnergy: Int = FortressData.initialBossEnergy
    public private(set) var bossMaxEnergy: Int = FortressData.initialBossEnergy
    public private(set) var extraLifeAwarded = false
    public private(set) var tickCount: Int = 0
    public private(set) var phaseTimer: Int = 0
    public private(set) var spaceFightersDestroyed: Int = 0
    public private(set) var lastBonusText: String = ""

    // Saved checkpoint score/extra-life mirroring zero page &03-&07
    private var fireCooldown: Int = 0
    private var nextID: Int = 1

    // World entities
    public private(set) var objects: [WorldObject] = []
    public private(set) var playerMissiles: [PlayerMissile] = []
    public private(set) var enemyMissiles: [EnemyMissile] = []
    public private(set) var rockets: [Rocket] = []
    public private(set) var fighters: [Fighter] = []
    public private(set) var wallSparks: [WallSpark] = []
    public private(set) var panelSpans: [PanelSpan] = []

    // Pending one-shot audio events for the app layer to consume each frame
    public private(set) var pendingAudio: [AudioEvent] = []
    public var enginePitch: Int = 0x11

    // Deterministic RNG (matches spirit of &12c6 LFSR for snapshot/test determinism)
    private var rngState: UInt32 = 0x1983_CAFE

    // Fixed timestep accumulator
    private var accumulator: Double = 0
    /// Interpolation fraction (0..<1) within the current 25 Hz tick for silky 60/120 Hz Hi-Res motion.
    public var subTickProgress: Double { min(1.0, max(0.0, accumulator / FortressData.tickInterval)) }

    // Snapshot / test helper flags
    public var scrollSpeedZ: Int = 1

    public init(highScores: HighScores = HighScores()) {
        self.highScores = highScores
    }

    public func consumeAudioEvents() -> [AudioEvent] {
        defer { pendingAudio.removeAll(keepingCapacity: true) }
        return pendingAudio
    }

    public var snapshot: GameSnapshot {
        let isSpace = (course.sectorKind == .space)
        let mechActive = objects.contains { $0.isMechBoss && !$0.destroyed }
        return GameSnapshot(
            phase: phase,
            rulesMode: rulesMode,
            sectorKind: course.sectorKind,
            levelNumber: course.levelNumber,
            effectiveCourse: course.effectiveCourseNumber,
            hardLoop: course.isHardLoop,
            score: score,
            highScore: max(score, highScores.highest),
            lives: lives,
            fuel: fuel,
            bossEnergy: bossEnergy,
            bossMaxEnergy: bossMaxEnergy,
            isMechBossActive: mechActive,
            sectionIndex: isSpace ? 0 : course.sectionIndex,
            totalSections: isSpace ? 1 : course.currentLevel.sections.count,
            distanceInLevel: course.totalDistanceTraveled,
            totalLevelDistance: isSpace ? course.spaceTotalTicks : course.currentLevel.totalDistance,
            playerX: playerX,
            playerY: playerY,
            playerAlt: playerAlt
        )
    }

    // MARK: Lifecycle

    public func startNewGame() {
        course.resetToNewGame()
        score = 0
        lives = FortressData.initialLives
        extraLifeAwarded = false
        spaceFightersDestroyed = 0
        lastBonusText = ""
        bossMaxEnergy = FortressData.initialBossEnergy
        bossEnergy = bossMaxEnergy
        startLevel(warpFromCheckpoint: false)
    }

    private func startLevel(warpFromCheckpoint: Bool) {
        clearWorldEntities()
        playerX = FortressData.playerStartX
        playerY = FortressData.playerStartY
        fuel = FortressData.initialFuel
        fuelDrainCooldown = FortressData.fuelDrainCooldownTicks
        enginePitch = 0x11
        fireCooldown = 0
        if course.sectorKind == .fortress2 && rulesMode == .arcade {
            bossMaxEnergy = 8
        } else {
            bossMaxEnergy = FortressData.initialBossEnergy
        }
        bossEnergy = bossMaxEnergy
        if course.sectorKind != .space {
            // Seed initial visible fortress deck strip so the corridor isn't empty on tick 0.
            panelSpans.append(PanelSpan(id: allocID(), startZ: 4, length: 4))
        }
        if warpFromCheckpoint {
            phase = .checkpointWarp
            phaseTimer = FortressData.checkpointWarpTicks
        } else {
            phase = .playing
            phaseTimer = 0
        }
    }

    private func clearWorldEntities() {
        objects.removeAll(keepingCapacity: true)
        playerMissiles.removeAll(keepingCapacity: true)
        enemyMissiles.removeAll(keepingCapacity: true)
        rockets.removeAll(keepingCapacity: true)
        fighters.removeAll(keepingCapacity: true)
        wallSparks.removeAll(keepingCapacity: true)
        panelSpans.removeAll(keepingCapacity: true)
    }

    public func togglePause() {
        if phase == .playing {
            phase = .paused
        } else if phase == .paused {
            phase = .playing
        }
    }

    /// F11 during a game: goes to high-score entry if qualified, otherwise straight to title.
    public func abandonToHighScoreOrTitle() {
        if phase == .title || phase == .gameOver || phase == .highScoreEntry {
            phase = .title
            return
        }
        if highScores.qualifies(score) {
            phase = .highScoreEntry
        } else {
            phase = .title
        }
    }

    public func submitHighScore(name: String) {
        highScores.insert(score: score, name: name)
        phase = .title
    }

    public func returnToTitle() {
        phase = .title
    }

    // MARK: Update Loop (25 Hz fixed timestep)

    public func advance(dt: Double, input: InputState) {
        guard phase != .paused, phase != .title, phase != .highScoreEntry, phase != .gameOver else {
            return
        }
        accumulator += min(dt, 0.1)
        let step = FortressData.tickInterval
        while accumulator >= step {
            accumulator -= step
            stepTick(input: input)
            if phase == .paused || phase == .highScoreEntry || phase == .gameOver {
                accumulator = 0
                break
            }
        }
    }

    /// Advance exactly one 25 Hz BBC simulation tick (exposed for deterministic unit tests).
    public func stepTick(input: InputState) {
        tickCount += 1

        switch phase {
        case .playing:
            updatePlaying(input: input)
        case .playerDying:
            phaseTimer -= 1
            if phaseTimer <= 0 {
                lives -= 1
                if lives <= 0 {
                    if highScores.qualifies(score) {
                        phase = .highScoreEntry
                    } else {
                        phase = .gameOver
                    }
                } else {
                    course.rewindToCheckpoint()
                    startLevel(warpFromCheckpoint: true)
                }
            }
        case .checkpointWarp:
            phaseTimer -= 1
            if phaseTimer <= 0 {
                phase = .playing
            }
        case .levelComplete:
            phaseTimer -= 1
            if phaseTimer <= 0 {
                course.advanceToNextLevel(rulesMode: rulesMode)
                startLevel(warpFromCheckpoint: false)
            }
        default:
            break
        }
    }

    private func updatePlaying(input: InputState) {
        // 1. Spawn level events (or Space Sector fighter squadrons in Arcade mode)
        if course.sectorKind == .space {
            if course.spaceTicksRemaining % 14 == 0 && fighters.count < 4 {
                let fx = Double(FortressData.playerMinX + 4 + Int(nextRand() % 38))
                let fy = Double(FortressData.playerMinY + 6 + Int(nextRand() % 38))
                fighters.append(Fighter(id: allocID(), x: fx, y: fy, z: 50))
            }
            if course.stepSpaceTick() {
                addScore(2000)
                lastBonusText = "SPACE SECTOR CLEAR +2000"
                pendingAudio.append(.spaceClear)
                course.advanceToNextLevel(rulesMode: rulesMode)
                startLevel(warpFromCheckpoint: false)
                return
            }
        } else {
            let events = course.stepTick()
            for ev in events {
                spawnEvent(ev)
            }
        }

        // 2. Player movement (locked if out of fuel, diving -3/tick to ground)
        updatePlayer(input: input)

        // 3. Scroll world entities toward player (z -= scrollSpeedZ)
        scrollWorld()

        // 4. Player weapons
        if fireCooldown > 0 { fireCooldown -= 1 }
        if fuel > 0 && (input.firePressed || input.fireHeld) && fireCooldown == 0 && playerMissiles.count < 4 {
            firePlayerMissile()
            fireCooldown = 4
        }
        updatePlayerMissiles()

        // 5. Enemies (silos, rockets, turrets, enemy missiles, fighters, electric fence, mech boss)
        updateElectricFences()
        updateSilosAndRockets()
        updateTurretsAndEnemyMissiles()
        updateMechBoss()
        updateFighters()
        updateExplosions()

        // 6. Collisions
        if checkPlayerCollisions() {
            triggerPlayerDeath()
            return
        }

        // 7. Fuel drain (slowed slightly in Space Sector so dogfighting feels fair)
        if course.sectorKind != .space || (tickCount % 2 == 0) {
            updateFuel()
        }
        if fuel == 0 && playerY < FortressData.groundCrashY {
            triggerPlayerDeath()
        }
    }

    // MARK: Spawning

    private func spawnEvent(_ ev: LevelEvent) {
        switch ev.type {
        case .panelRun:
            panelSpans.append(PanelSpan(id: allocID(), startZ: 46, length: max(1, ev.paramL)))
        case .fuel:
            let fy = ev.foregroundY
            let minX = 0x14 + fy / 2
            let z = 0x20 - fy / 8 + 18
            objects.append(WorldObject(
                id: allocID(), kind: .fuel, z: z,
                minX: minX, maxX: minX + 12, minAlt: 0, maxAlt: 20
            ))
        case .turret:
            let fy = ev.foregroundY
            let minX = 0x14 + fy / 2
            let z = 0x20 - fy / 8 + 18
            objects.append(WorldObject(
                id: allocID(), kind: .turret, z: z,
                minX: minX, maxX: minX + 12, minAlt: 0, maxAlt: 20,
                turretFireCooldown: course.isHardLoop ? 14 : 22
            ))
        case .silo:
            let fy = ev.foregroundY
            let minX = 0x14 + fy / 2 - 1
            let z = 0x20 - fy / 8 + 19
            objects.append(WorldObject(
                id: allocID(), kind: .silo, z: z,
                minX: minX, maxX: minX + 12, minAlt: 0, maxAlt: 0, // Silo cannot collide with flying ship (&1b2b)
                siloFireMode: ev.paramL
            ))
        case .smallWall:
            let fyAdj = (ev.foregroundY - 0x20) & 0xFF
            let minX = 0x17 + fyAdj / 2
            let maxX = minX + 0x1F + ev.paramL * 8
            let z = 0x1F - fyAdj / 8 + 18
            objects.append(WorldObject(
                id: allocID(), kind: .smallWall, z: z,
                minX: minX, maxX: maxX, minAlt: 0, maxAlt: 20
            ))
        case .largeWall:
            let ap = FortressData.largeWallAperture
            objects.append(WorldObject(
                id: allocID(), kind: .largeWall, z: ap.z + 18,
                minX: ap.minX, maxX: ap.maxX, minAlt: ap.minAlt, maxAlt: ap.maxAlt
            ))
        case .electricWall:
            let ap = FortressData.electricWallAperture
            objects.append(WorldObject(
                id: allocID(), kind: .electricWall, z: ap.z + 18,
                minX: ap.minX, maxX: ap.maxX, minAlt: ap.minAlt, maxAlt: ap.maxAlt,
                fenceDelayRemaining: FortressData.electricFenceDelayTicks,
                fenceActive: false
            ))
        case .boss:
            let isMech = (rulesMode == .arcade && course.sectorKind == .fortress2)
            // In Arcade Fortress 2, replace twin cores with one towering Zaxxon Mech Boss
            if isMech && objects.contains(where: { $0.isMechBoss }) { return }
            let fy = isMech ? 44 : ev.foregroundY
            let minX = isMech ? 34 : (0x14 + fy / 2)
            let z = isMech ? 36 : (0x20 - fy / 8 + 18)
            objects.append(WorldObject(
                id: allocID(), kind: .boss, z: z,
                minX: minX, maxX: isMech ? minX + 18 : minX + 12,
                minAlt: 0, maxAlt: isMech ? 42 : 20,
                isMechBoss: isMech,
                bossFireCooldown: isMech ? 18 : 0
            ))
        case .fighter:
            if fighters.count < 2 {
                let fy = 18 + Int(nextRand() % 36)
                fighters.append(Fighter(
                    id: allocID(),
                    x: Double(min(FortressData.playerMaxXExclusive - 4, 24 + fy)),
                    y: Double(FortressData.playerStartY + 18 + Int(nextRand() % 20)),
                    z: 48
                ))
            }
        case .checkpoint:
            break
        }
    }

    // MARK: Player

    private func updatePlayer(input: InputState) {
        if fuel == 0 {
            // Out-of-fuel dive (&1cf2): -3 per tick toward ground (&90), raises engine pitch
            if playerY - FortressData.playerStepY >= FortressData.groundY {
                playerY -= FortressData.playerStepY
            } else {
                playerY = FortressData.groundY
            }
            enginePitch = min(0x40, enginePitch + 1)
            return
        }

        // Optional pointer-target steering (F8 = MOUSE) clamped to authentic ±2 X / ±3 Y per tick
        var moveLeft = input.left
        var moveRight = input.right
        var moveUp = input.up
        var moveDown = input.down

        if !moveLeft && !moveRight, let tx = input.targetWorldX {
            if tx < playerX - 1 { moveLeft = true }
            else if tx > playerX + 1 { moveRight = true }
        }
        if !moveUp && !moveDown, let ty = input.targetWorldY {
            if ty > playerY + 1 { moveUp = true }
            else if ty < playerY - 1 { moveDown = true }
        }

        if moveUp {
            let nextY = playerY + FortressData.playerStepY
            if nextY < FortressData.playerMaxYExclusive {
                playerY = nextY
                enginePitch = max(0x04, enginePitch - 1)
            }
        }
        if moveDown {
            let nextY = playerY - FortressData.playerStepY
            if nextY >= FortressData.playerMinY {
                playerY = nextY
                enginePitch = min(0x40, enginePitch + 1)
            }
        }
        if moveRight {
            let nextX = playerX + FortressData.playerStepX
            if nextX < FortressData.playerMaxXExclusive {
                playerX = nextX
            }
        }
        if moveLeft {
            let nextX = playerX - FortressData.playerStepX
            if nextX >= FortressData.playerMinX {
                playerX = nextX
            }
        }
    }

    private func firePlayerMissile() {
        playerMissiles.append(PlayerMissile(id: allocID(), x: playerX, y: playerY, z: 2))
        pendingAudio.append(.fire)
    }

    // MARK: World & Enemies

    private func scrollWorld() {
        for i in objects.indices {
            objects[i].z -= scrollSpeedZ
        }
        objects.removeAll { $0.z < -8 }

        for i in panelSpans.indices {
            panelSpans[i].startZ -= Double(scrollSpeedZ)
        }
        panelSpans.removeAll { $0.startZ + Double($0.length * 26) < -12 }

        for i in wallSparks.indices {
            wallSparks[i].z -= scrollSpeedZ
        }
    }

    private func updateElectricFences() {
        for i in objects.indices where objects[i].kind == .electricWall && !objects[i].fenceActive {
            if objects[i].fenceDelayRemaining > 0 {
                objects[i].fenceDelayRemaining -= 1
                if objects[i].fenceDelayRemaining == 0 {
                    objects[i].fenceActive = true
                    pendingAudio.append(.electricFenceActivated)
                }
            }
        }
    }

    private func updatePlayerMissiles() {
        var remaining: [PlayerMissile] = []
        for var m in playerMissiles {
            m.z += 4
            if m.z > 58 { continue }
            var hit = false

            // Check fighters first
            for fi in fighters.indices where !fighters[fi].exploding {
                if abs(Double(m.z) - fighters[fi].z) <= 5 &&
                    abs(Double(m.x) - fighters[fi].x) <= 7 &&
                    abs(Double(m.y) - fighters[fi].y) <= 10 {
                    fighters[fi].exploding = true
                    fighters[fi].explosionTimer = 10
                    if course.sectorKind == .space { spaceFightersDestroyed += 1 }
                    addScore(FortressData.scoreFighter)
                    pendingAudio.append(.explosion)
                    hit = true
                    break
                }
            }

            // Check rockets
            if !hit {
                for ri in rockets.indices where !rockets[ri].exploding {
                    if abs(m.z - rockets[ri].z) <= 4 &&
                        abs(m.x - rockets[ri].x) <= 5 &&
                        abs((m.y - FortressData.groundY) - rockets[ri].alt) <= 12 {
                        rockets[ri].ttl = 2
                        addScore(FortressData.scoreRocket)
                        pendingAudio.append(.explosion)
                        hit = true
                        break
                    }
                }
            }

            // Check world objects (fuel, turret, silo, boss, walls)
            if !hit {
                let mAlt = m.y - FortressData.groundY
                for oi in objects.indices where !objects[oi].destroyed {
                    let obj = objects[oi]
                    guard abs(m.z - obj.z) <= 4 else { continue }
                    if obj.isPassThroughWall {
                        let insideOpening = m.x >= obj.minX && m.x < obj.maxX && mAlt >= obj.minAlt && mAlt < obj.maxAlt
                        if !insideOpening {
                            wallSparks.append(WallSpark(id: allocID(), x: m.x, y: m.y, z: m.z, timer: 5))
                            hit = true
                            break
                        }
                        continue
                    }
                    let yHitTop = (obj.kind == .silo) ? 10 : obj.maxAlt
                    if m.x >= obj.minX - 2 && m.x <= obj.maxX + 2 && mAlt >= obj.minAlt && mAlt <= yHitTop {
                        handleMissileHit(objectIndex: oi)
                        hit = true
                        break
                    }
                }
            }

            if !hit {
                remaining.append(m)
            }
        }
        playerMissiles = remaining
    }

    private func handleMissileHit(objectIndex idx: Int) {
        let obj = objects[idx]
        switch obj.kind {
        case .fuel:
            objects[idx].destroyed = true
            objects[idx].explosionTimer = 10
            let refill = course.isHardLoop ? FortressData.fuelRefillHardLoop : FortressData.fuelRefillNormal
            fuel = min(FortressData.maxFuel, fuel + refill)
            addScore(FortressData.scoreFuel)
            pendingAudio.append(.explosion)
        case .turret:
            objects[idx].destroyed = true
            objects[idx].explosionTimer = 10
            addScore(FortressData.scoreTurret)
            pendingAudio.append(.explosion)
        case .silo:
            objects[idx].destroyed = true
            objects[idx].explosionTimer = 10
            addScore(FortressData.scoreSilo)
            pendingAudio.append(.explosion)
        case .boss:
            bossEnergy -= 1
            pendingAudio.append(obj.isMechBoss ? .shieldHit : .bossHit)
            wallSparks.append(WallSpark(id: allocID(), x: Int(obj.centerX), y: FortressData.groundY + (obj.isMechBoss ? 22 : 10), z: obj.z, timer: 6))
            if bossEnergy <= 0 {
                objects[idx].destroyed = true
                objects[idx].explosionTimer = obj.isMechBoss ? 22 : 14
                addScore(obj.isMechBoss ? 10_000 : FortressData.scoreBoss)
                lastBonusText = obj.isMechBoss ? "ZAXXON MECH DESTROYED +10000" : ""
                pendingAudio.append(.levelComplete)
                phase = .levelComplete
                phaseTimer = 55
            }
        case .smallWall:
            wallSparks.append(WallSpark(id: allocID(), x: obj.minX + 6, y: FortressData.groundY + 8, z: obj.z, timer: 5))
        default:
            break
        }
    }

    private func updateSilosAndRockets() {
        for i in objects.indices where objects[i].kind == .silo && !objects[i].destroyed && !objects[i].hasLaunchedRocket {
            let obj = objects[i]
            let mode = obj.siloFireMode
            if mode >= 0xC0 { continue } // Never fires
            let shouldFire: Bool
            if (mode & 0x80) != 0 {
                shouldFire = obj.z <= (mode & 0x7F) + 8
            } else {
                shouldFire = obj.z <= 28 && obj.z >= 10 && abs(Int(obj.centerX) - playerX) <= 18
            }
            if shouldFire {
                objects[i].hasLaunchedRocket = true
                rockets.append(Rocket(id: allocID(), x: Int(obj.centerX), alt: 0, z: obj.z, ttl: 26))
            }
        }

        for i in rockets.indices {
            rockets[i].z -= scrollSpeedZ
            if !rockets[i].exploding {
                rockets[i].alt += 2
            }
            rockets[i].ttl -= 1
        }
        rockets.removeAll { $0.ttl <= 0 || $0.z < -6 }
    }

    private func updateTurretsAndEnemyMissiles() {
        for i in objects.indices where objects[i].kind == .turret && !objects[i].destroyed {
            guard objects[i].z > 6 && objects[i].z < 40 else { continue }
            objects[i].turretFireCooldown -= 1
            if objects[i].turretFireCooldown <= 0 {
                let obj = objects[i]
                let startX = obj.centerX
                let startY = Double(FortressData.groundY + 10)
                let startZ = Double(obj.z)
                let dx = Double(playerX) - startX
                let dy = Double(playerY) - startY
                let dz = -startZ
                let len = max(1.0, (dx * dx + dy * dy + dz * dz).squareRoot())
                let speed = course.isHardLoop ? 2.4 : 1.9
                enemyMissiles.append(EnemyMissile(
                    id: allocID(),
                    x: startX, y: startY, z: startZ,
                    vx: dx / len * speed, vy: dy / len * speed, vz: dz / len * speed
                ))
                objects[i].turretFireCooldown = course.isHardLoop ? 18 : 28
            }
        }

        for i in enemyMissiles.indices {
            enemyMissiles[i].x += enemyMissiles[i].vx
            enemyMissiles[i].y += enemyMissiles[i].vy
            enemyMissiles[i].z += enemyMissiles[i].vz
        }
        enemyMissiles.removeAll { $0.z < -4 || $0.z > 60 || $0.y < Double(FortressData.groundY - 10) || $0.y > 230 }
    }

    private func updateMechBoss() {
        for i in objects.indices where objects[i].isMechBoss && !objects[i].destroyed {
            // Keep the Mech Boss menacingly ahead at z >= 14 while firing aimed missiles
            if objects[i].z < 14 { objects[i].z = 14 }
            objects[i].bossFireCooldown -= 1
            if objects[i].bossFireCooldown <= 0 {
                let obj = objects[i]
                let startX = obj.centerX
                let startY = Double(FortressData.groundY + 26)
                let startZ = Double(obj.z)
                let dx = Double(playerX) - startX
                let dy = Double(playerY) - startY
                let dz = -startZ
                let len = max(1.0, (dx * dx + dy * dy + dz * dz).squareRoot())
                let speed = course.isHardLoop ? 2.6 : 2.1
                enemyMissiles.append(EnemyMissile(
                    id: allocID(), x: startX, y: startY, z: startZ,
                    vx: dx / len * speed, vy: dy / len * speed, vz: dz / len * speed
                ))
                objects[i].bossFireCooldown = course.isHardLoop ? 12 : 18
            }
        }
    }

    private func updateFighters() {
        for i in fighters.indices {
            if fighters[i].exploding {
                fighters[i].explosionTimer -= 1
                continue
            }
            fighters[i].z -= course.isHardLoop ? 1.5 : 1.2
            // Gentle homing in X and Y
            let dx = Double(playerX) - fighters[i].x
            let dy = Double(playerY) - fighters[i].y
            fighters[i].x += max(-1.2, min(1.2, dx * 0.14))
            fighters[i].y += max(-1.2, min(1.2, dy * 0.14))

            if !fighters[i].hasFired && fighters[i].z <= 28 && fighters[i].z >= 10 {
                fighters[i].hasFired = true
                let f = fighters[i]
                let vz = course.isHardLoop ? -2.8 : -2.3
                enemyMissiles.append(EnemyMissile(
                    id: allocID(), x: f.x, y: f.y, z: f.z,
                    vx: max(-0.8, min(0.8, dx * 0.08)),
                    vy: max(-0.8, min(0.8, dy * 0.08)),
                    vz: vz
                ))
            }
        }
        fighters.removeAll { ($0.exploding && $0.explosionTimer <= 0) || $0.z < -8 }
    }

    private func updateExplosions() {
        for i in objects.indices where objects[i].explosionTimer > 0 {
            objects[i].explosionTimer -= 1
        }
        for i in wallSparks.indices {
            wallSparks[i].timer -= 1
        }
        wallSparks.removeAll { $0.timer <= 0 }
    }

    // MARK: Collisions (verified from &1ff7-&207e)

    public func checkPlayerCollisions() -> Bool {
        let alt = playerAlt

        // Objects at z == 0 (allow slight window for 1-tick steps)
        for obj in objects where !obj.destroyed && obj.z == 0 {
            if obj.isPassThroughWall {
                let insideOpening =
                    playerX >= obj.minX && playerX < obj.maxX &&
                    alt >= obj.minAlt && alt < obj.maxAlt
                if !insideOpening {
                    return true
                }
            } else {
                // Regular solid object (&2027-&2042)
                if alt >= obj.minAlt && alt < obj.maxAlt &&
                    playerX >= obj.minX && playerX < obj.maxX {
                    return true
                }
            }
        }

        // Rockets
        for r in rockets where !r.exploding && abs(r.z) <= 1 {
            if abs(playerX - r.x) <= 5 && abs(alt - r.alt) <= 9 {
                return true
            }
        }

        // Fighters
        for f in fighters where !f.exploding && abs(f.z) <= 2.0 {
            if abs(Double(playerX) - f.x) <= 7 && abs(Double(playerY) - f.y) <= 9 {
                return true
            }
        }

        // Enemy missiles
        for em in enemyMissiles where abs(em.z) <= 1.8 {
            if abs(Double(playerX) - em.x) <= 5 && abs(Double(playerY) - em.y) <= 7 {
                return true
            }
        }

        return false
    }

    private func triggerPlayerDeath() {
        phase = .playerDying
        phaseTimer = FortressData.deathExplosionTicks
        pendingAudio.append(.playerDeath)
    }

    // MARK: Fuel & Scoring (&29a3, &2a31)

    public func updateFuel() {
        fuelDrainCooldown -= 1
        if fuelDrainCooldown > 0 {
            emitLowFuelWarningIfNeeded()
            return
        }
        fuelDrainCooldown = FortressData.fuelDrainCooldownTicks
        if fuel > 0 {
            fuel -= 1
            if fuel < FortressData.fuelCrashSnapThreshold {
                fuel = 0
            }
        }
        emitLowFuelWarningIfNeeded()
    }

    private func emitLowFuelWarningIfNeeded() {
        if fuel > 0 && fuel <= FortressData.fuelLowWarningThreshold && (fuelDrainCooldown & 1) == 0 {
            pendingAudio.append(.lowFuelWarning)
        }
    }

    public func addScore(_ points: Int) {
        let before = score
        score += points
        if !extraLifeAwarded && before < FortressData.extraLifeThreshold && score >= FortressData.extraLifeThreshold {
            extraLifeAwarded = true
            lives += 1
        }
    }

    // MARK: Snapshot Setup Helpers

    /// Populate a deterministic mid-level combat scene for `--snapshot` visual inspection.
    public func configureSnapshotScene(_ kind: String) {
        startNewGame()
        switch kind {
        case "level1":
            course.jumpToSection(1)
            playerX = 36
            playerY = 172
            fuel = 44
            score = 1850
            objects = [
                WorldObject(id: allocID(), kind: .largeWall, z: 34, minX: 35, maxX: 53, minAlt: 48, maxAlt: 64),
                WorldObject(id: allocID(), kind: .fuel, z: 16, minX: 25, maxX: 37, minAlt: 0, maxAlt: 20),
                WorldObject(id: allocID(), kind: .turret, z: 22, minX: 46, maxX: 58, minAlt: 0, maxAlt: 20),
                WorldObject(id: allocID(), kind: .silo, z: 12, minX: 50, maxX: 62, minAlt: 0, maxAlt: 0, hasLaunchedRocket: true),
                WorldObject(id: allocID(), kind: .fuel, z: 28, minX: 30, maxX: 42, minAlt: 0, maxAlt: 20),
            ]
            rockets = [Rocket(id: allocID(), x: 56, alt: 16, z: 11, ttl: 18)]
            playerMissiles = [PlayerMissile(id: allocID(), x: 36, y: 172, z: 10)]
            panelSpans = [PanelSpan(id: allocID(), startZ: -4, length: 4)]
        case "silo_launch":
            // Two loaded silos: the nearer one fires on the third tick, the other never does
            playerX = 30
            playerY = 176
            objects = [
                WorldObject(id: allocID(), kind: .silo, z: 23, minX: 36, maxX: 48, minAlt: 0, maxAlt: 0, siloFireMode: 0x80 + 12),
                WorldObject(id: allocID(), kind: .silo, z: 34, minX: 36, maxX: 48, minAlt: 0, maxAlt: 0, siloFireMode: 0xC0),
            ]
            panelSpans = [PanelSpan(id: allocID(), startZ: -4, length: 4)]
        case "electric":
            course.jumpToSection(5)
            playerX = 38
            playerY = 178
            fuel = 36
            score = 6400
            objects = [
                WorldObject(id: allocID(), kind: .electricWall, z: 18, minX: 27, maxX: 51, minAlt: 32, maxAlt: 40, fenceDelayRemaining: 0, fenceActive: true),
                WorldObject(id: allocID(), kind: .fuel, z: 8, minX: 28, maxX: 40, minAlt: 0, maxAlt: 20),
            ]
            fighters = [Fighter(id: allocID(), x: 52, y: 186, z: 26)]
            panelSpans = [PanelSpan(id: allocID(), startZ: -6, length: 4)]
        case "boss":
            course.jumpToSection(9)
            playerX = 40
            playerY = 166
            fuel = 28
            score = 12450
            extraLifeAwarded = true
            lives = 4
            bossEnergy = 2
            objects = [
                WorldObject(id: allocID(), kind: .boss, z: 20, minX: 34, maxX: 46, minAlt: 0, maxAlt: 20),
                WorldObject(id: allocID(), kind: .boss, z: 32, minX: 34, maxX: 46, minAlt: 0, maxAlt: 20),
                WorldObject(id: allocID(), kind: .turret, z: 14, minX: 24, maxX: 36, minAlt: 0, maxAlt: 20),
            ]
            playerMissiles = [PlayerMissile(id: allocID(), x: 40, y: 166, z: 14)]
            panelSpans = [PanelSpan(id: allocID(), startZ: -6, length: 4)]
        case "space":
            rulesMode = .arcade
            course.enterSector(.space, levelNumber: 1)
            playerX = 36
            playerY = 176
            fuel = 48
            score = 8650
            panelSpans = []
            fighters = [
                Fighter(id: allocID(), x: 46, y: 184, z: 24),
                Fighter(id: allocID(), x: 28, y: 170, z: 34),
                Fighter(id: allocID(), x: 56, y: 162, z: 18),
            ]
            playerMissiles = [PlayerMissile(id: allocID(), x: 36, y: 176, z: 10)]
            enemyMissiles = [EnemyMissile(id: allocID(), x: 44, y: 180, z: 14, vx: -0.6, vy: -0.3, vz: -1.8)]
        case "mech_boss":
            rulesMode = .arcade
            course.enterSector(.fortress2, levelNumber: 2)
            course.jumpToSection(9)
            playerX = 34
            playerY = 170
            fuel = 40
            score = 21400
            extraLifeAwarded = true
            lives = 4
            bossMaxEnergy = 8
            bossEnergy = 5
            objects = [
                WorldObject(id: allocID(), kind: .boss, z: 24, minX: 36, maxX: 54, minAlt: 0, maxAlt: 42, isMechBoss: true, bossFireCooldown: 12),
                WorldObject(id: allocID(), kind: .fuel, z: 12, minX: 25, maxX: 37, minAlt: 0, maxAlt: 20),
                WorldObject(id: allocID(), kind: .turret, z: 18, minX: 54, maxX: 66, minAlt: 0, maxAlt: 20),
            ]
            playerMissiles = [PlayerMissile(id: allocID(), x: 34, y: 170, z: 14)]
            panelSpans = [PanelSpan(id: allocID(), startZ: -6, length: 4)]
        case "completion":
            score = 17450
            phase = .levelComplete
            phaseTimer = 40
        case "paused":
            configureSnapshotScene("level1")
            phase = .paused
        default:
            break
        }
    }

    // MARK: Helpers

    private func allocID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    private func nextRand() -> UInt32 {
        rngState ^= rngState << 13
        rngState ^= rngState >> 17
        rngState ^= rngState << 5
        return rngState
    }
}
