import AppKit
import CoreGraphics
import CoreText
import FortressCore
import ImageIO
import simd

struct AtlasRect {
    var pixel: CGRect
    var uv: SIMD4<Float>
}

enum FontStyle: CaseIterable {
    case body, title, micro, display, mono

    var pixelSize: Int {
        switch self {
        case .body: return 36
        case .title: return 48
        case .micro: return 32
        case .display: return 48
        case .mono: return 28
        }
    }

    var fontName: String {
        return "Menlo-Bold"
    }
}

struct GlyphInfo {
    var rect: AtlasRect
    var cell: CGSize
    var advance: CGFloat
    var pad: CGFloat
    var descentPad: CGFloat
}

/// Packs all decoded BBC Micro MODE 1 sprites, embedded 2027 Hi-Res PNG cutouts,
/// procedural FX glow/smoke/ring/shadow/hazard textures, UI fonts, and white texel.
final class Atlas {
    let size = 2048
    let pixels: [UInt8]
    private(set) var rects: [String: AtlasRect] = [:]
    private(set) var glyphs: [FontStyle: [Character: GlyphInfo]] = [:]

    init(size: Int, pixels: [UInt8], rects: [String: AtlasRect], glyphs: [FontStyle: [Character: GlyphInfo]]) {
        self.pixels = pixels
        self.rects = rects
        self.glyphs = glyphs
    }

    func rect(_ name: String) -> AtlasRect {
        rects[name] ?? rects["white"]!
    }

    static func build() -> Atlas {
        let size = 2048
        var buf = [UInt8](repeating: 0, count: size * size * 4)
        var rects: [String: AtlasRect] = [:]
        var curX = 2, curY = 2, rowH = 0

        func reserve(w: Int, h: Int) -> (Int, Int) {
            if curX + w + 4 > size {
                curX = 2
                curY += rowH + 4
                rowH = 0
            }
            let ox = curX, oy = curY
            curX += w + 4
            rowH = max(rowH, h)
            return (ox, oy)
        }

        func putPixel(_ x: Int, _ y: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) {
            guard x >= 0, x < size, y >= 0, y < size else { return }
            let i = (y * size + x) * 4
            buf[i] = r; buf[i + 1] = g; buf[i + 2] = b; buf[i + 3] = a
        }

        func makeRect(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> AtlasRect {
            let f = Float(size)
            let uv = SIMD4<Float>(Float(x) / f, Float(y) / f, Float(x + w) / f, Float(y + h) / f)
            return AtlasRect(pixel: CGRect(x: x, y: y, width: w, height: h), uv: uv)
        }

        // 1. Solid white 8x8 tile (Batch.rect samples the centre texel)
        let (wx, wy) = reserve(w: 8, h: 8)
        for yy in wy..<(wy + 8) {
            for xx in wx..<(wx + 8) {
                putPixel(xx, yy, 255, 255, 255, 255)
            }
        }
        rects["white"] = makeRect(wx, wy, 8, 8)

        // 2. Pack every decoded BBC MODE 1 sprite (colour 0 = transparent)
        let pal = FortressData.gameplayPalette
        for (name, sp) in FortressSpritesData.all.sorted(by: { $0.key < $1.key }) {
            let (ox, oy) = reserve(w: sp.width, h: sp.height)
            for ry in 0..<sp.height {
                for rx in 0..<sp.width {
                    let idx = Int(sp.pixels[ry * sp.width + rx])
                    if idx == 0 {
                        putPixel(ox + rx, oy + ry, 0, 0, 0, 0)
                    } else {
                        let c = pal[idx]
                        putPixel(ox + rx, oy + ry, c.r, c.g, c.b, 255)
                    }
                }
            }
            rects[name] = makeRect(ox, oy, sp.width, sp.height)

            // The silo after launch: the BBC fills its 4 x 4 centre with colour 2 (unplot_new_rocket, &26ca)
            if name == "sprite_silo" {
                let (lx, ly) = reserve(w: sp.width, h: sp.height)
                for ry in 0..<sp.height {
                    for rx in 0..<sp.width {
                        let isCentre = (4..<8).contains(rx) && (4..<8).contains(ry)
                        let idx = isCentre ? 2 : Int(sp.pixels[ry * sp.width + rx])
                        guard idx != 0 else { continue }
                        putPixel(lx + rx, ly + ry, pal[idx].r, pal[idx].g, pal[idx].b, 255)
                    }
                }
                rects["sprite_silo_launched"] = makeRect(lx, ly, sp.width, sp.height)
            }

            // Also generate solid-white shadow mask silhouettes for aircraft (tinted black on draw)
            if name == "sprite_player_odd" || name == "sprite_player_even" ||
                name == "sprite_fighter_even" || name == "sprite_fighter_odd" {
                let (sx, sy) = reserve(w: sp.width, h: sp.height)
                for ry in 0..<sp.height {
                    for rx in 0..<sp.width {
                        let idx = Int(sp.pixels[ry * sp.width + rx])
                        if idx != 0 {
                            putPixel(sx + rx, sy + ry, 255, 255, 255, 255)
                        }
                    }
                }
                rects[name + "_mask"] = makeRect(sx, sy, sp.width, sp.height)
            }
        }

        // 3. Pack embedded 2027 Hi-Res painted PNG cutouts (from SpriteBankData.swift)
        let cs = CGColorSpaceCreateDeviceRGB()
        for (name, b64) in HiResSpriteBank.base64PNGs.sorted(by: { $0.key < $1.key }) {
            guard let data = Data(base64Encoded: b64),
                  let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
            let w = cg.width, h = cg.height
            let (ox, oy) = reserve(w: w, h: h)
            var tmp = [UInt8](repeating: 0, count: w * h * 4)
            tmp.withUnsafeMutableBytes { raw in
                if let ctx = CGContext(
                    data: raw.baseAddress, width: w, height: h,
                    bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                }
            }
            for ry in 0..<h {
                for rx in 0..<w {
                    let si = (ry * w + rx) * 4
                    putPixel(ox + rx, oy + ry, tmp[si], tmp[si + 1], tmp[si + 2], tmp[si + 3])
                }
            }
            rects[name] = makeRect(ox, oy, w, h)
        }

        // 4. Procedural soft FX textures (glow, shadow, smoke, spark, ring)
        do {
            // fx_glow: radial Gaussian glow
            let gsz = 128
            let (gx, gy) = reserve(w: gsz, h: gsz)
            for ry in 0..<gsz {
                for rx in 0..<gsz {
                    let dx = (Float(rx) + 0.5) / Float(gsz) * 2 - 1
                    let dy = (Float(ry) + 0.5) / Float(gsz) * 2 - 1
                    let r = min(1, (dx * dx + dy * dy).squareRoot())
                    let a = exp(-r * r * 4.5) * (1 - r)
                    let v = UInt8(max(0, min(255, a * 255)))
                    putPixel(gx + rx, gy + ry, v, v, v, v)
                }
            }
            rects["fx_glow"] = makeRect(gx, gy, gsz, gsz)

            // fx_shadow: soft elliptical contact shadow
            let (shx, shy) = reserve(w: gsz, h: gsz)
            for ry in 0..<gsz {
                for rx in 0..<gsz {
                    let dx = (Float(rx) + 0.5) / Float(gsz) * 2 - 1
                    let dy = (Float(ry) + 0.5) / Float(gsz) * 2 - 1
                    let r = min(1, (dx * dx + dy * dy).squareRoot())
                    let a = pow(max(0, 1 - r), 1.6)
                    let v = UInt8(max(0, min(255, a * 255)))
                    putPixel(shx + rx, shy + ry, v, v, v, v)
                }
            }
            rects["fx_shadow"] = makeRect(shx, shy, gsz, gsz)

            // fx_smoke: fluffy multi-lobe smoke puff
            let (smx, smy) = reserve(w: gsz, h: gsz)
            for ry in 0..<gsz {
                for rx in 0..<gsz {
                    let dx = (Float(rx) + 0.5) / Float(gsz) * 2 - 1
                    let dy = (Float(ry) + 0.5) / Float(gsz) * 2 - 1
                    let ang = atan2(dy, dx)
                    let wobble = 0.82 + 0.14 * sin(ang * 5.0) + 0.08 * cos(ang * 3.0 + 1.1)
                    let r = (dx * dx + dy * dy).squareRoot() / wobble
                    let a = max(0, 1 - r * r)
                    let v = UInt8(max(0, min(255, a * a * 255)))
                    putPixel(smx + rx, smy + ry, v, v, v, v)
                }
            }
            rects["fx_smoke"] = makeRect(smx, smy, gsz, gsz)

            // fx_ring: crisp expanding shockwave ring
            let (rgx, rgy) = reserve(w: gsz, h: gsz)
            for ry in 0..<gsz {
                for rx in 0..<gsz {
                    let dx = (Float(rx) + 0.5) / Float(gsz) * 2 - 1
                    let dy = (Float(ry) + 0.5) / Float(gsz) * 2 - 1
                    let r = (dx * dx + dy * dy).squareRoot()
                    let ring = exp(-pow((r - 0.80) / 0.09, 2))
                    let v = UInt8(max(0, min(255, ring * 255)))
                    putPixel(rgx + rx, rgy + ry, v, v, v, v)
                }
            }
            rects["fx_ring"] = makeRect(rgx, rgy, gsz, gsz)

            // fx_spark: hot tapered spark streak
            let sw = 96, sh = 32
            let (spx, spy) = reserve(w: sw, h: sh)
            for ry in 0..<sh {
                for rx in 0..<sw {
                    let nx = (Float(rx) + 0.5) / Float(sw) * 2 - 1
                    let ny = (Float(ry) + 0.5) / Float(sh) * 2 - 1
                    let d = (nx * nx * 0.9 + ny * ny * 1.4).squareRoot()
                    let a = max(0, 1 - d)
                    let v = UInt8(max(0, min(255, a * a * 255)))
                    putPixel(spx + rx, spy + ry, v, v, v, v)
                }
            }
            rects["fx_spark"] = makeRect(spx, spy, sw, sh)
        }

        // 5. Rasterize crisp bitmap fonts into remaining atlas space
        var glyphs: [FontStyle: [Character: GlyphInfo]] = [:]
        let charset = Array(" !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~·—←→↑↓✕□○△")

        for style in FontStyle.allCases {
            var table: [Character: GlyphInfo] = [:]
            let pt = CGFloat(style.pixelSize)
            let font = CTFontCreateWithName(style.fontName as CFString, pt, nil)
            let ascent = ceil(CTFontGetAscent(font))
            let descent = ceil(CTFontGetDescent(font))
            let pad: CGFloat = 2
            let descPad = descent + pad
            let cellH = Int(ceil(ascent + descent + pad * 2))

            for ch in charset {
                var chars = Array(String(ch).utf16)
                var glyphID: CGGlyph = 0
                let ok = CTFontGetGlyphsForCharacters(font, &chars, &glyphID, chars.count)
                var adv = CGSize.zero
                if ok {
                    CTFontGetAdvancesForGlyphs(font, .horizontal, &glyphID, &adv, 1)
                } else {
                    adv.width = pt * 0.6
                }
                let advance = max(1, ceil(adv.width))
                let cellW = Int(advance + pad * 2)
                let (gx, gy) = reserve(w: cellW, h: cellH)
                if ch != " " && ok && gy + cellH < size {
                    var cellBuf = [UInt8](repeating: 0, count: cellW * cellH * 4)
                    cellBuf.withUnsafeMutableBytes { raw in
                        if let ctx = CGContext(
                            data: raw.baseAddress,
                            width: cellW, height: cellH,
                            bitsPerComponent: 8, bytesPerRow: cellW * 4,
                            space: cs,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                        ) {
                            ctx.setAllowsAntialiasing(true)
                            ctx.setShouldSmoothFonts(false)
                            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
                            var pos = CGPoint(x: pad, y: descPad)
                            CTFontDrawGlyphs(font, &glyphID, &pos, 1, ctx)
                        }
                    }
                    // Copy top-down into atlas buffer
                    for ry in 0..<cellH {
                        for rx in 0..<cellW {
                            let si = (ry * cellW + rx) * 4
                            let a = cellBuf[si + 3]
                            if a > 0 {
                                putPixel(gx + rx, gy + ry, cellBuf[si], cellBuf[si + 1], cellBuf[si + 2], a)
                            }
                        }
                    }
                }
                table[ch] = GlyphInfo(
                    rect: makeRect(gx, gy, cellW, cellH),
                    cell: CGSize(width: cellW, height: cellH),
                    advance: advance,
                    pad: pad,
                    descentPad: descPad
                )
            }
            glyphs[style] = table
        }

        return Atlas(size: size, pixels: buf, rects: rects, glyphs: glyphs)
    }
}
