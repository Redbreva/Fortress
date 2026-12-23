import Foundation
import simd

struct Particle {
    var pos: SIMD2<Float>
    var vel: SIMD2<Float>
    var sizeStart: Float
    var sizeEnd: Float
    var age: Float
    var life: Float
    var colorStart: RGBA
    var colorEnd: RGBA
    var sprite: String
    var additive: Bool
    var rotation: Float
    var spin: Float
    var drift = SIMD2<Float>.zero   // Steady movement on top of `vel`, such as the deck scrolling past
}

struct DeckCrater {
    var worldX: Float
    var worldZ: Float
    var radius: Float
    var age: Float
}

/// 60/120 Hz particle & camera FX engine for Hi-Res mode (zero impact on BBC Micro mode).
final class EffectsManager {
    private(set) var particles: [Particle] = []
    private(set) var craters: [DeckCrater] = []
    private(set) var shakeIntensity: Float = 0
    private(set) var flashIntensity: Float = 0
    private(set) var flashColor = SIMD3<Float>(1, 0.85, 0.6)
    private var rng: UInt32 = 0x2027_BEEB
    /// How fast the deck moves across the picture: 25 rows a second
    private static let deckDrift = SIMD2<Float>(-GameScene.isoZtoSX, -GameScene.isoZtoSY) * 25

    func clear() {
        particles.removeAll(keepingCapacity: true)
        craters.removeAll(keepingCapacity: true)
        shakeIntensity = 0
        flashIntensity = 0
    }

    func update(dt: Float, scrollZ: Float) {
        shakeIntensity = max(0, shakeIntensity - dt * 2.8)
        flashIntensity = max(0, flashIntensity - dt * 3.4)

        var alive: [Particle] = []
        alive.reserveCapacity(particles.count)
        for var p in particles {
            p.age += dt
            if p.age >= p.life { continue }
            p.pos += (p.vel + p.drift) * dt
            p.vel *= max(0, 1.0 - dt * 1.4)
            p.rotation += p.spin * dt
            alive.append(p)
        }
        particles = alive

        for i in craters.indices {
            craters[i].worldZ -= scrollZ
            craters[i].age += dt
        }
        craters.removeAll { $0.worldZ < -8 || $0.age > 18 }
    }

    func addShake(_ amount: Float) {
        shakeIntensity = min(1.0, shakeIntensity + amount)
    }

    func addFlash(_ amount: Float, color c: SIMD3<Float> = SIMD3(1, 0.75, 0.45)) {
        flashIntensity = min(0.85, max(flashIntensity, amount))
        flashColor = c
    }

    func addCrater(worldX: Float, worldZ: Float, radius: Float) {
        craters.append(DeckCrater(worldX: worldX, worldZ: worldZ, radius: radius, age: 0))
    }

    /// Twin cyan-blue ion thruster plumes trailing diagonally down-left behind the player ship.
    func spawnThruster(pos: SIMD2<Float>) {
        guard particles.count < 900 else { return }
        for offset in [SIMD2<Float>(-22, -11), SIMD2<Float>(-10, -21)] {
            let jitter = SIMD2<Float>(rf(-3, 3), rf(-3, 3))
            let vel = SIMD2<Float>(-140 + rf(-28, 18), -88 + rf(-20, 14))
            particles.append(Particle(
                pos: pos + offset + jitter,
                vel: vel,
                sizeStart: rf(12, 18),
                sizeEnd: 3,
                age: 0,
                life: rf(0.14, 0.24),
                colorStart: RGBA(0.55, 1.9, 2.8, 0),   // HDR cyan additive glow
                colorEnd: RGBA(0.08, 0.45, 1.2, 0),
                sprite: "fx_glow",
                additive: true,
                rotation: 0,
                spin: 0
            ))
        }
    }

    func spawnMuzzleFlash(pos: SIMD2<Float>) {
        particles.append(Particle(
            pos: pos,
            vel: .zero,
            sizeStart: 36,
            sizeEnd: 6,
            age: 0,
            life: 0.08,
            colorStart: RGBA(1.2, 2.6, 3.2, 0),
            colorEnd: RGBA(0.1, 0.6, 1.0, 0),
            sprite: "fx_glow",
            additive: true,
            rotation: 0,
            spin: 0
        ))
    }

    func spawnRocketTrail(pos: SIMD2<Float>) {
        guard particles.count < 900 else { return }
        particles.append(Particle(
            pos: pos + SIMD2(rf(-3, 3), -24),
            vel: SIMD2(rf(-14, 14), rf(-80, -45)),
            sizeStart: 12,
            sizeEnd: 26,
            age: 0,
            life: rf(0.28, 0.45),
            colorStart: RGBA(0.75, 0.72, 0.70, 0.55),
            colorEnd: RGBA(0.25, 0.25, 0.28, 0.0),
            sprite: "fx_smoke",
            additive: false,
            rotation: rf(0, 6.28),
            spin: rf(-2, 2),
            drift: Self.deckDrift
        ))
        particles.append(Particle(
            pos: pos + SIMD2(rf(-2, 2), -20),
            vel: SIMD2(rf(-12, 12), rf(-95, -60)),
            sizeStart: 14,
            sizeEnd: 2,
            age: 0,
            life: 0.14,
            colorStart: RGBA(2.8, 1.5, 0.35, 0),
            colorEnd: RGBA(1.0, 0.25, 0.05, 0),
            sprite: "fx_glow",
            additive: true,
            rotation: 0,
            spin: 0,
            drift: Self.deckDrift
        ))
    }

    /// Smoke rolling out over the rim while a rocket climbs out of its silo.
    func spawnSiloSmoke(mouth: SIMD2<Float>) {
        guard particles.count < 900 else { return }
        let side: Float = rf(-1, 1)
        particles.append(Particle(
            pos: mouth + SIMD2(side * 19, rf(-9, 1)),
            vel: SIMD2(side * 75, rf(4, 30)),
            sizeStart: 22,
            sizeEnd: 52,
            age: 0,
            life: rf(0.45, 0.8),
            colorStart: RGBA(0.42, 0.40, 0.38, 0.45),
            colorEnd: RGBA(0.0, 0.0, 0.0, 0.0),
            sprite: "fx_smoke",
            additive: false,
            rotation: rf(0, 6.28),
            spin: rf(-1.5, 1.5),
            drift: Self.deckDrift
        ))
    }

    func spawnExplosion(pos: SIMD2<Float>, scale: Float = 1.0) {
        addShake(0.22 * scale)
        addFlash(0.25 * min(1.5, scale), color: SIMD3(1.0, 0.55, 0.25))

        // 1. White-hot HDR flash core
        particles.append(Particle(
            pos: pos,
            vel: .zero,
            sizeStart: 64 * scale,
            sizeEnd: 140 * scale,
            age: 0,
            life: 0.18,
            colorStart: RGBA(3.5, 2.8, 1.8, 0),
            colorEnd: RGBA(1.6, 0.45, 0.05, 0),
            sprite: "fx_glow",
            additive: true,
            rotation: 0,
            spin: 0
        ))

        // 2. Expanding shockwave ring
        particles.append(Particle(
            pos: pos,
            vel: .zero,
            sizeStart: 18 * scale,
            sizeEnd: 155 * scale,
            age: 0,
            life: 0.36,
            colorStart: RGBA(2.4, 1.35, 0.45, 0),
            colorEnd: RGBA(0.8, 0.2, 0.0, 0),
            sprite: "fx_ring",
            additive: true,
            rotation: 0,
            spin: 0
        ))

        // 3. Fireball puffs + drifting smoke
        let puffCount = Int(8 * scale)
        for _ in 0..<max(4, puffCount) {
            let ang = rf(0, 6.283)
            let spd = rf(20, 95) * scale
            particles.append(Particle(
                pos: pos + SIMD2(cos(ang), sin(ang)) * rf(2, 12) * scale,
                vel: SIMD2(cos(ang) * spd, sin(ang) * spd),
                sizeStart: rf(18, 30) * scale,
                sizeEnd: rf(42, 64) * scale,
                age: 0,
                life: rf(0.45, 0.85),
                colorStart: RGBA(1.4, 0.55, 0.12, 0.9),
                colorEnd: RGBA(0.14, 0.14, 0.16, 0.0),
                sprite: "fx_smoke",
                additive: false,
                rotation: rf(0, 6.28),
                spin: rf(-2.5, 2.5)
            ))
        }

        // 4. Hot flying sparks
        let sparkCount = Int(16 * scale)
        for _ in 0..<max(8, sparkCount) {
            let ang = rf(0, 6.283)
            let spd = rf(90, 290) * scale
            particles.append(Particle(
                pos: pos,
                vel: SIMD2(cos(ang) * spd, sin(ang) * spd),
                sizeStart: rf(14, 24) * scale,
                sizeEnd: 3,
                age: 0,
                life: rf(0.25, 0.55),
                colorStart: RGBA(3.2, 2.0, 0.65, 0),
                colorEnd: RGBA(1.2, 0.25, 0.02, 0),
                sprite: "fx_spark",
                additive: true,
                rotation: ang,
                spin: 0
            ))
        }
    }

    func draw(into batch: inout SpriteBatch, additiveBatch: inout SpriteBatch) {
        for p in particles {
            let t = p.age / max(0.001, p.life)
            let sz = p.sizeStart + (p.sizeEnd - p.sizeStart) * t
            let col = lerp(p.colorStart, p.colorEnd, t)
            let aspect: Float = (p.sprite == "fx_spark") ? 0.28 : 1.0
            if p.additive {
                additiveBatch.sprite(p.sprite, x: p.pos.x, y: p.pos.y, w: sz, h: sz * aspect, rotation: p.rotation, color: col)
            } else {
                batch.sprite(p.sprite, x: p.pos.x, y: p.pos.y, w: sz, h: sz * aspect, rotation: p.rotation, color: col)
            }
        }
    }

    private func rf(_ lo: Float, _ hi: Float) -> Float {
        rng ^= rng << 13
        rng ^= rng >> 17
        rng ^= rng << 5
        let u = Float(rng & 0x00FF_FFFF) / Float(0x0100_0000)
        return lo + (hi - lo) * u
    }
}
