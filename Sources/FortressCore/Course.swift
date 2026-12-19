import Foundation

/// Tracks playback position inside Level 1 (&0a00) or Level 2 (&0c00), checkpoints,
/// and loop progression (Level 1 -> Level 2 -> Level 1 hard loop with difficulty = 0x0c).
public struct CourseCursor: Sendable {
    public private(set) var levelNumber: Int = 1       // 1, 2, 3, ...
    public private(set) var difficulty: Int = 0         // 0 on Levels 1-2; 0x0c from Level 3 onward
    public private(set) var sectorKind: SectorKind = .fortress1
    public private(set) var spaceTicksRemaining: Int = 0
    public let spaceTotalTicks: Int = 180
    public private(set) var sectionIndex: Int = 0
    public private(set) var eventIndex: Int = 0
    public private(set) var distanceSinceCheckpoint: Int = 0
    public private(set) var reachedCheckpoint: Bool = false

    // Saved checkpoint state
    public private(set) var checkpointSection: Int = 0

    public var currentLevel: LevelDefinition {
        (sectorKind == .fortress2) ? FortressLevelsData.level2 : FortressLevelsData.level1
    }

    public var effectiveCourseNumber: Int {
        currentLevel.number
    }

    public var isHardLoop: Bool {
        difficulty != 0
    }

    public var currentSection: LevelSection {
        let idx = min(sectionIndex, currentLevel.sections.count - 1)
        return currentLevel.sections[idx]
    }

    public var totalDistanceTraveled: Int {
        if sectorKind == .space {
            return max(0, spaceTotalTicks - spaceTicksRemaining)
        }
        let sec = currentSection
        return min(currentLevel.totalDistance, sec.startDistance + distanceSinceCheckpoint)
    }

    public init() {}

    public mutating func resetToNewGame() {
        levelNumber = 1
        difficulty = 0
        sectorKind = .fortress1
        spaceTicksRemaining = 0
        sectionIndex = 0
        eventIndex = 0
        distanceSinceCheckpoint = 0
        reachedCheckpoint = false
        checkpointSection = 0
    }

    public mutating func advanceToNextLevel(rulesMode: RulesMode = .bbc) {
        if rulesMode == .arcade {
            switch sectorKind {
            case .fortress1:
                sectorKind = .space
                spaceTicksRemaining = spaceTotalTicks
            case .space:
                sectorKind = .fortress2
                levelNumber = max(2, levelNumber + 1)
            case .fortress2:
                sectorKind = .fortress1
                levelNumber += 1
                difficulty = 0x0C
            }
        } else {
            if levelNumber == 1 {
                levelNumber = 2
                sectorKind = .fortress2
            } else {
                // Level 2 -> Level 1 with difficulty = 0x0c (harder loop, repeats forever).
                levelNumber += 1
                difficulty = 0x0C
                sectorKind = (levelNumber % 2 == 1) ? .fortress1 : .fortress2
            }
        }
        sectionIndex = 0
        eventIndex = 0
        distanceSinceCheckpoint = 0
        reachedCheckpoint = false
        checkpointSection = 0
    }

    public mutating func enterSector(_ kind: SectorKind, levelNumber lv: Int = 1) {
        sectorKind = kind
        levelNumber = lv
        spaceTicksRemaining = (kind == .space) ? spaceTotalTicks : 0
        sectionIndex = 0
        eventIndex = 0
        distanceSinceCheckpoint = 0
        checkpointSection = 0
        reachedCheckpoint = false
    }

    public mutating func stepSpaceTick() -> Bool {
        guard sectorKind == .space else { return false }
        spaceTicksRemaining -= 1
        return spaceTicksRemaining <= 0
    }

    public mutating func jumpToSection(_ idx: Int) {
        let clamped = max(0, min(idx, currentLevel.sections.count - 1))
        sectionIndex = clamped
        eventIndex = 0
        distanceSinceCheckpoint = 0
        checkpointSection = clamped
        reachedCheckpoint = clamped > 0
    }

    public mutating func rewindToCheckpoint() {
        sectionIndex = checkpointSection
        eventIndex = 0
        distanceSinceCheckpoint = 0
    }

    /// Advances by 1 scroll tick and returns all level events due at this distance.
    public mutating func stepTick() -> [LevelEvent] {
        guard sectionIndex < currentLevel.sections.count else { return [] }
        var emitted: [LevelEvent] = []
        let sec = currentLevel.sections[sectionIndex]
        while eventIndex < sec.events.count {
            let ev = sec.events[eventIndex]
            if ev.distanceSinceCheckpoint <= distanceSinceCheckpoint {
                eventIndex += 1
                if ev.type == .checkpoint {
                    if !ev.isEndOfLevel && sectionIndex + 1 < currentLevel.sections.count {
                        sectionIndex += 1
                        eventIndex = 0
                        distanceSinceCheckpoint = 0
                        checkpointSection = sectionIndex
                        reachedCheckpoint = true
                    }
                    emitted.append(ev)
                    return emitted
                }
                emitted.append(ev)
            } else {
                break
            }
        }
        distanceSinceCheckpoint += 1
        return emitted
    }
}
