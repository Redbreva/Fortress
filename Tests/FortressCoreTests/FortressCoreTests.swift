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
}
