import AppKit
import CoreGraphics
import FortressCore
import ImageIO
import UniformTypeIdentifiers

enum IconRenderer {
    static func renderPNG(to url: URL, size: Int = 1024) {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: size, height: size,
            bitsPerComponent: 8, bytesPerRow: size * 4, space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        let s = CGFloat(size)
        // Rounded macOS app icon background in authentic BBC Blue + subtle navy bevel
        let rect = CGRect(x: s * 0.06, y: s * 0.06, width: s * 0.88, height: s * 0.88)
        let path = CGPath(roundedRect: rect, cornerWidth: s * 0.19, cornerHeight: s * 0.19, transform: nil)
        ctx.addPath(path)
        ctx.clip()

        ctx.setFillColor(red: 0.0, green: 0.0, blue: 0.92, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))

        // Crisp isometric white/red fortress stripes across lower right
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        let wall = CGMutablePath()
        wall.move(to: CGPoint(x: s * 0.04, y: s * 0.16))
        wall.addLine(to: CGPoint(x: s * 0.96, y: s * 0.62))
        wall.addLine(to: CGPoint(x: s * 0.96, y: s * 0.42))
        wall.addLine(to: CGPoint(x: s * 0.04, y: s * -0.04))
        wall.closeSubpath()
        ctx.addPath(wall)
        ctx.fillPath()

        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        let stripe = CGMutablePath()
        stripe.move(to: CGPoint(x: s * 0.04, y: s * 0.08))
        stripe.addLine(to: CGPoint(x: s * 0.96, y: s * 0.54))
        stripe.addLine(to: CGPoint(x: s * 0.96, y: s * 0.48))
        stripe.addLine(to: CGPoint(x: s * 0.04, y: s * 0.02))
        stripe.closeSubpath()
        ctx.addPath(stripe)
        ctx.fillPath()

        // Draw authentic player ship bitmap scaled crisp nearest-neighbour
        if let ship = FortressSpritesData.all["sprite_player_even"] {
            ctx.interpolationQuality = .none
            let px = s * 0.042
            let ox = s * 0.18
            let oy = s * 0.72
            let pal = FortressData.gameplayPalette
            for ry in 0..<ship.height {
                for rx in 0..<ship.width {
                    let idx = Int(ship.pixels[ry * ship.width + rx])
                    if idx == 0 { continue }
                    let c = pal[idx]
                    ctx.setFillColor(red: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)
                    ctx.fill(CGRect(x: ox + CGFloat(rx) * px, y: oy - CGFloat(ry + 1) * px, width: px + 0.5, height: px + 0.5))
                }
            }
        }

        // Bold border ring
        ctx.resetClip()
        ctx.addPath(path)
        ctx.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 0.55)
        ctx.setLineWidth(s * 0.022)
        ctx.strokePath()

        guard let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return
        }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }
}
