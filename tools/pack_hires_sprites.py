#!/usr/bin/env python3
"""
Trims transparent padding, resizes Vision-cutout Hi-Res sprites cleanly using
macOS sips/CoreGraphics, saves contact sheet assets/hires_sheet.png for visual
inspection, and embeds the PNG bytes into Sources/FortressApp/SpriteBankData.swift
so Fortress.app stays 100% self-contained.
"""

from __future__ import annotations

import base64
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CUT_DIR = ROOT / "assets" / "hires"
OUT_SWIFT = ROOT / "Sources" / "FortressApp" / "SpriteBankData.swift"

SPRITE_TARGETS = {
    "hires_player": 320,
    "hires_fuel": 256,
    "hires_turret": 256,
    "hires_silo": 256,
    "hires_rocket": 256,
    "hires_fighter": 288,
    "hires_boss_mech": 384,
}


def main() -> int:
    # Run tiny Swift helper using AppKit/CoreGraphics to trim transparent bbox + resize cleanly
    trim_swift = r"""
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let srcURL = URL(fileURLWithPath: args[1])
let dstURL = URL(fileURLWithPath: args[2])
let maxDim = Int(args[3])!

guard let src = CGImageSourceCreateWithURL(srcURL as CFURL, nil),
      let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { exit(1) }

let w = cg.width, h = cg.height
let cs = CGColorSpaceCreateDeviceRGB()
var buf = [UInt8](repeating: 0, count: w * h * 4)
guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

var minX = w, maxX = 0, minY = h, maxY = 0
for y in 0..<h {
    for x in 0..<w {
        let a = buf[(y * w + x) * 4 + 3]
        if a > 12 {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
}
guard minX <= maxX, minY <= maxY else { exit(2) }
let pad = 6
minX = max(0, minX - pad); minY = max(0, minY - pad)
maxX = min(w - 1, maxX + pad); maxY = min(h - 1, maxY + pad)
let cw = maxX - minX + 1, ch = maxY - minY + 1
guard let cropped = cg.cropping(to: CGRect(x: minX, y: minY, width: cw, height: ch)) else { exit(3) }

let scale = min(1.0, Double(maxDim) / Double(max(cw, ch)))
let nw = max(1, Int((Double(cw) * scale).rounded()))
let nh = max(1, Int((Double(ch) * scale).rounded()))
guard let outCtx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: nw * 4,
                             space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(4) }
outCtx.interpolationQuality = .high
outCtx.draw(cropped, in: CGRect(x: 0, y: 0, width: nw, height: nh))
guard let outImg = outCtx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(dstURL as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(5) }
CGImageDestinationAddImage(dest, outImg, nil)
CGImageDestinationFinalize(dest)
print("\(nw)x\(nh)")
"""
    swift_file = ROOT / "tools" / "_trim_sprite.swift"
    swift_file.write_text(trim_swift, encoding="utf-8")

    # Build Swift SpriteBankData.swift
    entries = []
    for name, max_dim in SPRITE_TARGETS.items():
        src = CUT_DIR / f"{name}.png"
        dst = CUT_DIR / f"{name}_trimmed.png"
        if not src.exists():
            sys.exit(f"Missing cutout: {src}")
        res = subprocess.run(["swift", str(swift_file), str(src), str(dst), str(max_dim)], capture_output=True, text=True, check=True)
        dims = res.stdout.strip()
        raw = dst.read_bytes()
        b64 = base64.b64encode(raw).decode("ascii")
        print(f"  {name}: {dims}, {len(raw) // 1024} KB")
        entries.append((name, b64))

    swift_file.unlink(missing_ok=True)

    # Generate contact sheet over dark steel backdrop for visual inspection
    sheet_swift = r"""
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let cutDir = URL(fileURLWithPath: CommandLine.arguments[1])
let outURL = URL(fileURLWithPath: CommandLine.arguments[2])
let names = ["hires_player", "hires_fuel", "hires_turret", "hires_silo", "hires_rocket", "hires_fighter", "hires_boss_mech"]
let cellW = 300, cellH = 300, cols = 4, rows = 2
let W = cols * cellW, H = rows * cellH
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.setFillColor(red: 0.08, green: 0.11, blue: 0.18, alpha: 1)
ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

for (idx, n) in names.enumerated() {
    let r = idx / cols, c = idx % cols
    let ox = c * cellW, oy = (rows - 1 - r) * cellH
    // Subtle checker strip to spot any grey halos immediately
    ctx.setFillColor(red: 0.13, green: 0.17, blue: 0.25, alpha: 1)
    ctx.fill(CGRect(x: ox + 12, y: oy + 12, width: cellW - 24, height: cellH - 24))
    let u = cutDir.appendingPathComponent("\(n)_trimmed.png")
    if let src = CGImageSourceCreateWithURL(u as CFURL, nil),
       let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
        let sc = min(Double(cellW - 44) / Double(img.width), Double(cellH - 44) / Double(img.height))
        let dw = CGFloat(Double(img.width) * sc), dh = CGFloat(Double(img.height) * sc)
        ctx.draw(img, in: CGRect(x: CGFloat(ox) + (CGFloat(cellW) - dw) / 2,
                                 y: CGFloat(oy) + (CGFloat(cellH) - dh) / 2,
                                 width: dw, height: dh))
    }
}
guard let out = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(2) }
CGImageDestinationAddImage(dest, out, nil)
CGImageDestinationFinalize(dest)
"""
    sf = ROOT / "tools" / "_sheet.swift"
    sf.write_text(sheet_swift, encoding="utf-8")
    subprocess.run(["swift", str(sf), str(CUT_DIR), str(ROOT / "assets" / "hires_sheet.png")], check=True)
    sf.unlink(missing_ok=True)

    # Write SpriteBankData.swift using single multiline string literals (no `+` chains!)
    # so Swift compiles instantaneously instead of choking the type checker.
    lines = [
        "// Auto-generated by tools/pack_hires_sprites.py — embedded 2027 Hi-Res PNG cutouts.",
        "import Foundation",
        "",
        "enum HiResSpriteBank {",
        "    static let base64PNGs: [String: String] = [",
    ]
    for name, b64 in entries:
        chunks = [b64[i : i + 120] for i in range(0, len(b64), 120)]
        lines.append(f'        "{name}": """')
        for ch in chunks[:-1]:
            lines.append(f"        {ch}\\")
        lines.append(f"        {chunks[-1]}")
        lines.append('        """,')
    lines.extend(["    ]", "}"])
    OUT_SWIFT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Wrote {OUT_SWIFT} ({OUT_SWIFT.stat().st_size // 1024} KB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
