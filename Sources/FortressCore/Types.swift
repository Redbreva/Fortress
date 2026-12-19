import Foundation

/// Input merged each frame from keyboard, optional mouse (F8), or optional controller (F8).
public struct InputState: Sendable {
    public var left = false
    public var right = false
    public var up = false
    public var down = false
    public var fireHeld = false
    public var firePressed = false
    /// Optional target world coordinates when F8 = MOUSE (clamped to ±2 X / ±3 Y per tick).
    public var targetWorldX: Int?
    public var targetWorldY: Int?

    public init(
        left: Bool = false,
        right: Bool = false,
        up: Bool = false,
        down: Bool = false,
        fireHeld: Bool = false,
        firePressed: Bool = false,
        targetWorldX: Int? = nil,
        targetWorldY: Int? = nil
    ) {
        self.left = left
        self.right = right
        self.up = up
        self.down = down
        self.fireHeld = fireHeld
        self.firePressed = firePressed
        self.targetWorldX = targetWorldX
        self.targetWorldY = targetWorldY
    }
}

/// Selectable via F9: authentic 1983 BBC Micro rules vs enhanced Sega Arcade Zaxxon rules.
public enum RulesMode: String, CaseIterable, Sendable {
    case arcade, bbc

    public var title: String {
        switch self {
        case .arcade: return "ARCADE"
        case .bbc: return "BBC"
        }
    }
}

/// Active environment sector (Arcade mode includes the Space Sector between Fortress 1 and Fortress 2).
public enum SectorKind: String, Equatable, Sendable {
    case fortress1, space, fortress2

    public var title: String {
        switch self {
        case .fortress1: return "FORTRESS 1"
        case .space: return "SPACE SECTOR"
        case .fortress2: return "FORTRESS 2"
        }
    }
}

public enum GamePhase: Equatable, Sendable {
    case title
    case playing
    case paused
    case playerDying
    case checkpointWarp
    case levelComplete
    case highScoreEntry
    case gameOver
}

public enum EntityKind: Int, Sendable {
    case fuel = 1
    case turret = 2
    case silo = 3
    case electricWall = 4
    case largeWall = 5
    case smallWall = 6
    case rocket = 7
    case boss = 8
    case fighter = 9
}

/// Active entity inside the isometric fortress corridor.
public struct WorldObject: Identifiable, Sendable {
    public let id: Int
    public var kind: EntityKind
    public var z: Int          // Distance ahead of player (0 = player plane, >0 = ahead, <0 = behind)
    public var minX: Int
    public var maxX: Int
    public var minAlt: Int     // Relative to groundY (playerAlt = playerY - groundY)
    public var maxAlt: Int
    public var destroyed = false
    public var explosionTimer = 0
    // Silo / turret metadata
    public var siloFireMode: Int = 0
    public var hasLaunchedRocket = false
    public var turretFireCooldown = 0
    // Electric wall metadata
    public var fenceDelayRemaining = 0
    public var fenceActive = false
    // Stage 2 Arcade Zaxxon Mech Boss
    public var isMechBoss = false
    public var bossFireCooldown = 0

    public init(
        id: Int,
        kind: EntityKind,
        z: Int,
        minX: Int,
        maxX: Int,
        minAlt: Int,
        maxAlt: Int,
        destroyed: Bool = false,
        explosionTimer: Int = 0,
        siloFireMode: Int = 0,
        hasLaunchedRocket: Bool = false,
        turretFireCooldown: Int = 0,
        fenceDelayRemaining: Int = 0,
        fenceActive: Bool = false,
        isMechBoss: Bool = false,
        bossFireCooldown: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.z = z
        self.minX = minX
        self.maxX = maxX
        self.minAlt = minAlt
        self.maxAlt = maxAlt
        self.destroyed = destroyed
        self.explosionTimer = explosionTimer
        self.siloFireMode = siloFireMode
        self.hasLaunchedRocket = hasLaunchedRocket
        self.turretFireCooldown = turretFireCooldown
        self.fenceDelayRemaining = fenceDelayRemaining
        self.fenceActive = fenceActive
        self.isMechBoss = isMechBoss
        self.bossFireCooldown = bossFireCooldown
    }

    public var isPassThroughWall: Bool {
        kind == .largeWall || kind == .electricWall
    }

    public var centerX: Double { Double(minX + maxX) * 0.5 }
}

public struct PlayerMissile: Identifiable, Sendable {
    public let id: Int
    public var x: Int
    public var y: Int          // World Y (groundY + alt)
    public var z: Int
}

public struct EnemyMissile: Identifiable, Sendable {
    public let id: Int
    public var x: Double
    public var y: Double
    public var z: Double
    public var vx: Double
    public var vy: Double
    public var vz: Double
}

public struct Rocket: Identifiable, Sendable {
    public let id: Int
    public var x: Int
    public var alt: Int
    public var z: Int
    public var ttl: Int        // Counts down; <= 1 shows explosion
    public var exploding: Bool { ttl <= 2 }
}

public struct Fighter: Identifiable, Sendable {
    public let id: Int
    public var x: Double
    public var y: Double       // World Y
    public var z: Double
    public var hasFired = false
    public var exploding = false
    public var explosionTimer = 0
}

public struct WallSpark: Identifiable, Sendable {
    public let id: Int
    public var x: Int
    public var y: Int
    public var z: Int
    public var timer: Int
}

public struct PanelSpan: Identifiable, Sendable {
    public let id: Int
    public var startZ: Double  // Leading edge (nearest to player)
    public var length: Int     // Number of 26-tick repeating panels
}

/// One-shot and continuous audio cues emitted from FortressCore for the SN76489 synth.
public enum AudioEvent: Equatable, Sendable {
    case fire
    case explosion
    case lowFuelWarning
    case playerDeath
    case electricFenceActivated
    case bossHit
    case shieldHit
    case spaceClear
    case levelComplete
}

public struct GameSnapshot: Sendable {
    public let phase: GamePhase
    public let rulesMode: RulesMode
    public let sectorKind: SectorKind
    public let levelNumber: Int      // 1, 2, 3, ...
    public let effectiveCourse: Int  // 1 or 2
    public let hardLoop: Bool        // true from level 3 onward (difficulty != 0)
    public let score: Int
    public let highScore: Int
    public let lives: Int
    public let fuel: Int
    public let bossEnergy: Int
    public let bossMaxEnergy: Int
    public let isMechBossActive: Bool
    public let sectionIndex: Int
    public let totalSections: Int
    public let distanceInLevel: Int
    public let totalLevelDistance: Int
    public let playerX: Int
    public let playerY: Int
    public let playerAlt: Int
}
