import BBCFrame
import CoreGraphics
import simd

typealias RGBA = SIMD4<Float>

/// sRGB hex-ish colour helper → linear, premultiplied.
func color(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1, intensity: Float = 1) -> RGBA {
    func lin(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
    return RGBA(lin(r) * intensity * a, lin(g) * intensity * a, lin(b) * intensity * a, a)
}

/// Additive version of a colour (alpha 0 in premultiplied space).
func glow(_ c: RGBA, _ k: Float = 1) -> RGBA { RGBA(c.x * k, c.y * k, c.z * k, 0) }

func lerp(_ a: RGBA, _ b: RGBA, _ t: Float) -> RGBA { a + (b - a) * t }

enum TextAlign { case left, center, right }

/// Collects sprite instances for one layer.
struct SpriteBatch {
    var items: [SpriteInstance] = []
    let atlas: Atlas

    init(atlas: Atlas) {
        self.atlas = atlas
        items.reserveCapacity(8000)
    }

    mutating func sprite(_ name: String, x: Float, y: Float, w: Float, h: Float, rotation: Float = 0, color c: RGBA = RGBA(1, 1, 1, 1)) {
        let r = atlas.rect(name)
        items.append(SpriteInstance(posSize: SIMD4(x, y, w, h), uv: r.uv, color: c, extra: SIMD4(rotation, 0, 0, 0)))
    }

    /// A sprite drawn only above a floor line that can curve: `floor` gives its height at a distance from the sprite's
    /// middle. The sprite is cut into upright columns, each trimmed to the floor.
    mutating func spriteAbove(_ name: String, x: Float, y: Float, w: Float, h: Float, columns: Int, color c: RGBA,
                              floor: (Float) -> Float) {
        let uv = atlas.rect(name).uv
        let cw = w / Float(columns), top = y + h / 2
        for i in 0..<columns {
            let dx = -w / 2 + (Float(i) + 0.5) * cw
            let bottom = max(y - h / 2, floor(dx))
            guard bottom < top else { continue }
            let u0 = uv.x + (uv.z - uv.x) * Float(i) / Float(columns)
            let u1 = uv.x + (uv.z - uv.x) * Float(i + 1) / Float(columns)
            let v1 = uv.y + (uv.w - uv.y) * (top - bottom) / h
            items.append(SpriteInstance(posSize: SIMD4(x + dx, (top + bottom) / 2, cw, top - bottom),
                                        uv: SIMD4(u0, uv.y, u1, v1), color: c, extra: SIMD4(0, 0, 0, 0)))
        }
    }

    /// Stretches a sprite between two points (beams, cables, streaks).
    mutating func segment(_ name: String, from a: SIMD2<Float>, to b: SIMD2<Float>, thickness: Float, color c: RGBA) {
        let d = b - a
        let len = simd_length(d)
        guard len > 0.01 else { return }
        let mid = (a + b) * 0.5
        sprite(name, x: mid.x, y: mid.y, w: len, h: thickness, rotation: atan2f(d.y, d.x), color: c)
    }

    /// A solid rectangle. It samples only the middle of the white sprite, so a large one keeps hard edges instead of
    /// blending in the atlas texels around the sprite.
    mutating func rect(x: Float, y: Float, w: Float, h: Float, color c: RGBA) {
        let uv = atlas.rect("white").uv
        let mid = SIMD2((uv.x + uv.z) / 2, (uv.y + uv.w) / 2)
        items.append(SpriteInstance(posSize: SIMD4(x + w / 2, y + h / 2, w, h), uv: SIMD4(mid.x, mid.y, mid.x, mid.y), color: c,
                                    extra: SIMD4(0, 0, 0, 0)))
    }

    /// Exact parallelogram / isometric face spanning from corner p00 along edge vectors (p10 - p00) and (p01 - p00).
    mutating func quad(p00: SIMD2<Float>, p10: SIMD2<Float>, p01: SIMD2<Float>, color c: RGBA) {
        let u = p10 - p00
        let v = p01 - p00
        let center = p00 + 0.5 * u + 0.5 * v
        let uv = atlas.rect("white").uv
        let mid = SIMD2((uv.x + uv.z) / 2, (uv.y + uv.w) / 2)
        items.append(SpriteInstance(posSize: SIMD4(center.x, center.y, u.x, u.y),
                                    uv: SIMD4(mid.x, mid.y, mid.x, mid.y),
                                    color: c,
                                    extra: SIMD4(v.x, v.y, 0, 1)))
    }

    func textWidth(_ s: String, size: Float, style: FontStyle = .body, tracking: Float = 0) -> Float {
        guard let table = atlas.glyphs[style] else { return 0 }
        let scale = size / Float(style.pixelSize)
        var w: Float = 0
        for ch in s {
            if let g = table[ch] { w += Float(g.advance) * scale + tracking }
        }
        return max(0, w - tracking)
    }

    /// Draws text with its baseline at y.
    mutating func text(_ s: String, x: Float, y: Float, size: Float, style: FontStyle = .body, align: TextAlign = .left,
                       color c: RGBA, tracking: Float = 0) {
        guard let table = atlas.glyphs[style] else { return }
        let scale = size / Float(style.pixelSize)
        var pen = x
        switch align {
        case .left: break
        case .center: pen -= textWidth(s, size: size, style: style, tracking: tracking) / 2
        case .right: pen -= textWidth(s, size: size, style: style, tracking: tracking)
        }
        for ch in s {
            guard let g = table[ch] else { continue }
            if ch != " " {
                let w = Float(g.cell.width) * scale, h = Float(g.cell.height) * scale
                let left = pen - Float(g.pad) * scale
                let bottom = y - Float(g.descentPad) * scale
                items.append(SpriteInstance(posSize: SIMD4(left + w / 2, bottom + h / 2, w, h), uv: g.rect.uv, color: c,
                                            extra: .zero))
            }
            pen += Float(g.advance) * scale + tracking
        }
    }

    /// Draws text vertically sheared onto an isometric plane (e.g. wall decals aligned to wall slope `dy / dx`).
    mutating func shearedText(_ s: String, x: Float, y: Float, size: Float, style: FontStyle = .mono, align: TextAlign = .center,
                              color c: RGBA, shearY: Float, tracking: Float = 0) {
        guard let table = atlas.glyphs[style] else { return }
        let scale = size / Float(style.pixelSize)
        var pen = x
        switch align {
        case .left: break
        case .center: pen -= textWidth(s, size: size, style: style, tracking: tracking) / 2
        case .right: pen -= textWidth(s, size: size, style: style, tracking: tracking)
        }
        for ch in s {
            guard let g = table[ch] else { continue }
            if ch != " " {
                let w = Float(g.cell.width) * scale, h = Float(g.cell.height) * scale
                let left = pen - Float(g.pad) * scale
                let bottom = y - Float(g.descentPad) * scale
                let gx = left + w / 2
                let gy = bottom + h / 2 + (gx - x) * shearY
                items.append(SpriteInstance(posSize: SIMD4(gx, gy, w, h), uv: g.rect.uv, color: c,
                                            extra: SIMD4(0, shearY, 0, 0)))
            }
            pen += Float(g.advance) * scale + tracking
        }
    }

    /// Text with a soft additive glow underneath.
    mutating func glowText(_ s: String, x: Float, y: Float, size: Float, style: FontStyle = .display, align: TextAlign = .center,
                           color c: RGBA, glowStrength: Float = 0.6, tracking: Float = 0) {
        let w = textWidth(s, size: size, style: style, tracking: tracking)
        var cx = x
        switch align {
        case .left: cx = x + w / 2
        case .center: break
        case .right: cx = x - w / 2
        }
        if glowStrength > 0 {
            sprite("dot", x: cx, y: y + size * 0.3, w: w * 1.3 + size * 2, h: size * 2.2, color: glow(c, glowStrength * 0.25))
        }
        text(s, x: x, y: y, size: size, style: style, align: align, color: c, tracking: tracking)
    }
}

extension SpriteBatch: BBCFrameDrawer {
    mutating func bbcRect(x: Float, y: Float, w: Float, h: Float, color: BBCRGBA) {
        rect(x: x, y: y, w: w, h: h, color: color)
    }

    mutating func bbcCenteredText(_ text: String, x: Float, y: Float, size: Float, color: BBCRGBA) {
        self.text(text, x: x, y: y, size: size, style: .mono, align: .center, color: color)
    }
}
