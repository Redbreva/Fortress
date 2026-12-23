import XCTest
@testable import FortressCore

final class FortressCoreTests: XCTestCase {
    private func makeTestGame() -> FortressGame {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fortress_test_\(UUID().uuidString).json")
        return FortressGame(highScores: HighScores(fileURL: url))
    }

    func testLevelDataIntegrity() {
        let lv1 = FortressLevelsData.level1
        XCTAssertEqual(lv1.sections.count, 10)
        XCTAssertEqual(lv1.totalDistance, 962)
        XCTAssertTrue(lv1.sections.last?.endsLevel == true)

        let lv1Counts = lv1.sections.flatMap(\.events).reduce(into: [LevelEventType: Int]()) { $0[$1.type, default: 0] += 1 }
        XCTAssertEqual(lv1Counts[.fuel], 25)
        XCTAssertEqual(lv1Counts[.silo], 41)
        XCTAssertEqual(lv1Counts[.turret], 27)
        XCTAssertEqual(lv1Counts[.fighter], 8)
        XCTAssertEqual(lv1Counts[.largeWall], 1)
        XCTAssertEqual(lv1Counts[.electricWall], 2)
        XCTAssertEqual(lv1Counts[.smallWall], 3)
        XCTAssertEqual(lv1Counts[.boss], 2)

        let lv2 = FortressLevelsData.level2
        XCTAssertEqual(lv2.sections.count, 10)
        XCTAssertEqual(lv2.totalDistance, 1069)
        XCTAssertTrue(lv2.sections.last?.endsLevel == true)
    }

    func testSpritesAndPanelImported() {
        XCTAssertGreaterThanOrEqual(FortressSpritesData.all.count, 40)
        XCTAssertNotNil(FortressSpritesData.all["sprite_player_odd"])
        XCTAssertNotNil(FortressSpritesData.all["sprite_player_even"])
        XCTAssertNotNil(FortressSpritesData.all["sprite_panel"])
        XCTAssertEqual(FortressSpritesData.all["sprite_panel"]?.width, 56)
        XCTAssertEqual(FortressSpritesData.all["sprite_panel"]?.height, 104)
        XCTAssertNotNil(FortressSpritesData.all["digit_0"])
        XCTAssertNotNil(FortressSpritesData.all["digit_9"])
    }

    func testPlayerMovementBounds() {
        let g = makeTestGame()
        g.startNewGame()

        for _ in 0..<40 {
            g.stepTick(input: InputState(left: true, down: true))
        }
        XCTAssertEqual(g.playerX, FortressData.playerMinX)
        XCTAssertEqual(g.playerY, FortressData.playerMinY)

        for _ in 0..<60 {
            g.stepTick(input: InputState(right: true, up: true))
        }
        XCTAssertLessThan(g.playerX, FortressData.playerMaxXExclusive)
        XCTAssertLessThan(g.playerY, FortressData.playerMaxYExclusive)
    }

    func testFuelDrainIsConstantRegardlessOfAltitude() {
        let lowGame = makeTestGame()
        lowGame.startNewGame()
        let highGame = makeTestGame()
        highGame.startNewGame()

        // Climb highGame to max altitude
        for _ in 0..<20 {
            highGame.stepTick(input: InputState(up: true))
        }
        XCTAssertGreaterThan(highGame.playerY, lowGame.playerY)

        // Compare drain over 30 ticks starting from identical fuel
        let lowStart = lowGame.fuel
        let highStart = highGame.fuel
        let diffStart = highStart - lowStart
        for _ in 0..<30 {
            lowGame.stepTick(input: InputState())
            highGame.stepTick(input: InputState())
        }
        XCTAssertEqual(highGame.fuel - lowGame.fuel, diffStart)
    }

    func testScoringAndSingleExtraLife() {
        let g = makeTestGame()
        g.startNewGame()
        XCTAssertEqual(g.lives, 3)

        g.addScore(9900)
        XCTAssertEqual(g.lives, 3)
        g.addScore(100)
        XCTAssertEqual(g.lives, 4)
        XCTAssertTrue(g.extraLifeAwarded)

        // Second 10,000 must NOT grant another life (authentic BBC suppress_extra_life)
        g.addScore(10000)
        XCTAssertEqual(g.lives, 4)
    }

    func testCourseLoopDifficultyTransition() {
        var c = CourseCursor()
        XCTAssertEqual(c.levelNumber, 1)
        XCTAssertFalse(c.isHardLoop)
        XCTAssertEqual(c.effectiveCourseNumber, 1)

        c.advanceToNextLevel()
        XCTAssertEqual(c.levelNumber, 2)
        XCTAssertFalse(c.isHardLoop)
        XCTAssertEqual(c.effectiveCourseNumber, 2)

        c.advanceToNextLevel()
        XCTAssertEqual(c.levelNumber, 3)
        XCTAssertTrue(c.isHardLoop)
        XCTAssertEqual(c.effectiveCourseNumber, 1)
        XCTAssertEqual(c.difficulty, 0x0C)
    }

    func testHighScoresDefaultsAndInsertion() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fortress_hs_\(UUID().uuidString).json")
        let hs = HighScores(fileURL: url)
        XCTAssertEqual(hs.entries.count, 10)
        XCTAssertEqual(hs.highest, 10000)
        XCTAssertEqual(hs.entries.first?.name, "Amcom")

        XCTAssertTrue(hs.qualifies(12500))
        let rank = hs.insert(score: 12500, name: "MARK")
        XCTAssertEqual(rank, 0)
        XCTAssertEqual(hs.highest, 12500)
        XCTAssertEqual(hs.entries.count, 10)
    }

    func testLargeAndElectricWallApertureConstants() {
        XCTAssertEqual(FortressData.largeWallAperture.minX, 0x23)
        XCTAssertEqual(FortressData.largeWallAperture.maxX, 0x35)
        XCTAssertEqual(FortressData.largeWallAperture.minAlt, 0x30)
        XCTAssertEqual(FortressData.largeWallAperture.maxAlt, 0x40)

        XCTAssertEqual(FortressData.electricWallAperture.minX, 0x1B)
        XCTAssertEqual(FortressData.electricWallAperture.maxX, 0x33)
        XCTAssertEqual(FortressData.electricWallAperture.minAlt, 0x20)
        XCTAssertEqual(FortressData.electricWallAperture.maxAlt, 0x28)
    }

    func testArcadeCourseProgressionIncludesSpaceSector() {
        var c = CourseCursor()
        XCTAssertEqual(c.sectorKind, .fortress1)
        XCTAssertEqual(c.levelNumber, 1)
        XCTAssertFalse(c.isHardLoop)

        c.advanceToNextLevel(rulesMode: .arcade)
        XCTAssertEqual(c.sectorKind, .space)
        XCTAssertEqual(c.spaceTicksRemaining, 180)

        c.advanceToNextLevel(rulesMode: .arcade)
        XCTAssertEqual(c.sectorKind, .fortress2)
        XCTAssertEqual(c.levelNumber, 2)
        XCTAssertFalse(c.isHardLoop)

        c.advanceToNextLevel(rulesMode: .arcade)
        XCTAssertEqual(c.sectorKind, .fortress1)
        XCTAssertEqual(c.levelNumber, 3)
        XCTAssertTrue(c.isHardLoop)
        XCTAssertEqual(c.difficulty, 0x0C)
    }

    func testBBCRulesSkipSpaceSector() {
        var c = CourseCursor()
        XCTAssertEqual(c.sectorKind, .fortress1)
        c.advanceToNextLevel(rulesMode: .bbc)
        XCTAssertEqual(c.sectorKind, .fortress2)
        XCTAssertEqual(c.levelNumber, 2)
        c.advanceToNextLevel(rulesMode: .bbc)
        XCTAssertEqual(c.sectorKind, .fortress1)
        XCTAssertEqual(c.levelNumber, 3)
        XCTAssertTrue(c.isHardLoop)
    }

    func testSpaceSectorCompletionBonusAndTransition() {
        let g = makeTestGame()
        g.configureSnapshotScene("space")
        XCTAssertEqual(g.rulesMode, .arcade)
        XCTAssertEqual(g.sectorKind, .space)
        let startScore = g.score

        var cleared = false
        var sawSpaceClearAudio = false
        for tick in 0..<400 {
            let phaseX = (tick / 14) % 2 == 0
            let phaseY = (tick / 18) % 2 == 0
            let input = InputState(left: !phaseX, right: phaseX, up: phaseY, down: !phaseY, fireHeld: (tick % 4 == 0), firePressed: (tick % 4 == 0))
            g.stepTick(input: input)
            if g.consumeAudioEvents().contains(.spaceClear) {
                sawSpaceClearAudio = true
            }
            if g.sectorKind == .fortress2 {
                cleared = true
                break
            }
        }
        XCTAssertTrue(cleared, "phase=\(g.phase) lives=\(g.lives) fuel=\(g.fuel) spaceLeft=\(g.course.spaceTicksRemaining) score=\(g.score)")
        XCTAssertEqual(g.sectorKind, .fortress2)
        XCTAssertGreaterThanOrEqual(g.score, startScore + 2000)
        XCTAssertEqual(g.lastBonusText, "SPACE SECTOR CLEAR +2000")
        XCTAssertTrue(sawSpaceClearAudio)
    }

    func testZaxxonMechBossEightHitDefeat() {
        let g = makeTestGame()
        g.configureSnapshotScene("mech_boss")
        XCTAssertEqual(g.rulesMode, .arcade)
        XCTAssertEqual(g.sectorKind, .fortress2)
        XCTAssertEqual(g.bossMaxEnergy, 8)
        XCTAssertTrue(g.snapshot.isMechBossActive)

        // Reset boss energy directly via fresh hit sequence from 5 remaining HP.
        // We fire/step player missiles aligned with the Mech Boss at (x=45, y=groundY+22, z=24).
        let startScore = g.score
        let startHP = g.bossEnergy
        XCTAssertEqual(startHP, 5)

        // Move player to align with Mech Boss center X (36..54 -> 44) and fire repeatedly.
        var hits = 0
        for tick in 0..<120 {
            if g.phase == .levelComplete { break }
            let wantRight = g.playerX < 44
            let wantLeft = g.playerX > 44
            let wantUp = g.playerAlt < 20
            let wantDown = g.playerAlt > 22
            let fire = (tick % 4 == 0)
            g.stepTick(input: InputState(left: wantLeft, right: wantRight, up: wantUp, down: wantDown, fireHeld: fire, firePressed: fire))
            let events = g.consumeAudioEvents()
            if events.contains(.shieldHit) { hits += 1 }
        }
        XCTAssertGreaterThanOrEqual(hits, 1)
        XCTAssertEqual(g.bossEnergy, 0)
        XCTAssertEqual(g.phase, .levelComplete)
        XCTAssertEqual(g.score, startScore + 10_000)
        XCTAssertEqual(g.lastBonusText, "ZAXXON MECH DESTROYED +10000")
    }

    /// The Hi-Res picture starts a rocket level with its silo by stepping back this first move (GameScene.RocketPose).
    func testSiloLaunchEmptiesSiloAndStartsRocketOneMoveIn() {
        let g = FortressGame()
        g.configureSnapshotScene("silo_launch")
        let idle = InputState()
        g.stepTick(input: idle)
        XCTAssertTrue(g.rockets.isEmpty)
        XCTAssertFalse(g.objects[0].hasLaunchedRocket)
        while g.rockets.isEmpty && g.tickCount < 20 { g.stepTick(input: idle) }
        XCTAssertEqual(g.rockets.count, 1)
        XCTAssertTrue(g.objects[0].hasLaunchedRocket)
        XCTAssertFalse(g.objects[1].hasLaunchedRocket)
        XCTAssertEqual(g.rockets[0].alt, 2)
        XCTAssertEqual(g.rockets[0].z, g.objects[0].z - 1)
        XCTAssertEqual(Double(g.rockets[0].x), g.objects[0].centerX)
    }
}
