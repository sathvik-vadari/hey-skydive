// Draws the Hey Skydive app icon: a parachute canopy whose lines carry a microphone
// with voice waves, on a blue sky tile. Pure CoreGraphics + ImageIO, all vector, so
// every size is drawn fresh rather than scaled.
// Usage: make-icon <output.iconset directory>
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray,
               locations: stops.map(\.0))!
}

/// Draws in a 1024-unit, y-up space.
func draw(_ c: CGContext) {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)   // macOS icon grid: 824 pt body
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Tile with soft drop shadow
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.30))
    c.addPath(tilePath); c.setFillColor(rgb(0x2F7BF0)); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(tilePath); c.clip()

    // Sky: deep blue at the top to a bright horizon
    c.drawLinearGradient(gradient([(0, rgb(0xA8DEFF)), (0.45, rgb(0x4B9BF7)), (1, rgb(0x0F4FD8))]),
                         start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    // Sun glow
    c.drawRadialGradient(gradient([(0, rgb(0xFFFFFF, 0.45)), (1, rgb(0xFFFFFF, 0))]),
                         startCenter: CGPoint(x: 740, y: 800), startRadius: 0,
                         endCenter: CGPoint(x: 740, y: 800), endRadius: 300, options: [])
    // Clouds: each one a single union of circles with a flat base, filled once so overlaps don't show
    func cloud(_ puffs: [(CGFloat, CGFloat, CGFloat)], base: CGFloat, alpha: CGFloat) {
        let path = CGMutablePath()
        for (x, y, r) in puffs { path.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: base, width: 1024, height: 1024))
        c.addPath(path); c.setFillColor(rgb(0xFFFFFF, alpha)); c.fillPath()
        c.restoreGState()
    }
    cloud([(150, 190, 70), (235, 215, 90), (330, 185, 62)], base: 150, alpha: 0.6)
    cloud([(700, 175, 58), (790, 205, 88), (880, 180, 66)], base: 140, alpha: 0.6)
    cloud([(185, 545, 34), (235, 562, 46), (285, 545, 32)], base: 525, alpha: 0.35)

    let shadow = { c.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: rgb(0x0A2E8A, 0.35)) }

    // Canopy: elliptical dome with a scalloped hem of 5 panels
    let cx: CGFloat = 512, hemY: CGFloat = 610, rx: CGFloat = 250, ry: CGFloat = 185, panels = 5
    let hem = (0...panels).map { CGPoint(x: cx - rx + CGFloat($0) * 2 * rx / CGFloat(panels), y: hemY) }
    let canopy = CGMutablePath()
    canopy.move(to: hem[0])
    canopy.addArc(center: .zero, radius: 1, startAngle: .pi, endAngle: 0, clockwise: true,
                  transform: CGAffineTransform(translationX: cx, y: hemY).scaledBy(x: rx, y: ry))
    for i in stride(from: panels, to: 0, by: -1) {
        canopy.addQuadCurve(to: hem[i - 1], control: CGPoint(x: (hem[i].x + hem[i - 1].x) / 2, y: hemY + 34))
    }
    canopy.closeSubpath()

    c.saveGState(); shadow()
    c.addPath(canopy); c.setFillColor(rgb(0xFFFFFF)); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(canopy); c.clip()
    c.drawLinearGradient(gradient([(0, rgb(0xFFFFFF)), (1, rgb(0xDCEBFF))]),
                         start: CGPoint(x: 0, y: hemY + ry), end: CGPoint(x: 0, y: hemY), options: [])
    // Alternate panels tinted, wedges from a point above the apex
    let apex = CGPoint(x: cx, y: hemY + ry + 60)
    c.setFillColor(rgb(0x8EC2FF, 0.45))
    for i in stride(from: 1, to: panels, by: 2) {
        c.move(to: apex); c.addLine(to: hem[i]); c.addLine(to: hem[i + 1]); c.closePath()
    }
    c.fillPath()
    // Top highlight
    c.drawRadialGradient(gradient([(0, rgb(0xFFFFFF, 0.7)), (1, rgb(0xFFFFFF, 0))]),
                         startCenter: CGPoint(x: cx - 70, y: hemY + 140), startRadius: 0,
                         endCenter: CGPoint(x: cx - 70, y: hemY + 140), endRadius: 170, options: [])
    c.restoreGState()

    // Suspension lines converge on the microphone
    let micTop = CGPoint(x: cx, y: 418)
    c.setStrokeColor(rgb(0xFFFFFF, 0.9)); c.setLineWidth(6); c.setLineCap(.round)
    for p in hem { c.move(to: p); c.addLine(to: micTop) }
    c.strokePath()

    // Microphone: capsule, cradle, stem, base
    c.saveGState(); shadow()
    c.addPath(CGPath(roundedRect: CGRect(x: cx - 40, y: 300, width: 80, height: 128),
                     cornerWidth: 40, cornerHeight: 40, transform: nil))
    c.setFillColor(rgb(0xFFFFFF)); c.fillPath()
    c.setStrokeColor(rgb(0xFFFFFF)); c.setLineWidth(14); c.setLineCap(.round)
    c.addArc(center: CGPoint(x: cx, y: 352), radius: 68, startAngle: .pi * 1.06, endAngle: .pi * 1.94, clockwise: false)
    c.move(to: CGPoint(x: cx, y: 284)); c.addLine(to: CGPoint(x: cx, y: 236))
    c.move(to: CGPoint(x: cx - 46, y: 236)); c.addLine(to: CGPoint(x: cx + 46, y: 236))
    c.strokePath()
    c.restoreGState()

    // Voice waves on both sides
    c.setLineCap(.round)
    for (r, a, w) in [(112.0, 0.85, 12.0), (156, 0.55, 11)] as [(CGFloat, CGFloat, CGFloat)] {
        c.setStrokeColor(rgb(0xFFFFFF, a)); c.setLineWidth(w)
        for base in [0.0, CGFloat.pi] {
            c.addArc(center: CGPoint(x: cx, y: 362), radius: r, startAngle: base - 0.42, endAngle: base + 0.42, clockwise: false)
            c.strokePath()
        }
    }

    c.restoreGState()
    // Hairline edge for definition on light menus and Finder backgrounds
    c.addPath(tilePath); c.setStrokeColor(rgb(0x0A3A9A, 0.25)); c.setLineWidth(2); c.strokePath()
}

func png(_ px: Int, _ url: URL) {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    draw(c)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, c.makeImage()!, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(url.path)") }
}

guard CommandLine.arguments.count == 2 else { print("usage: make-icon <out.iconset>"); exit(2) }
let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
    png(pt, out.appendingPathComponent("icon_\(pt)x\(pt).png"))
    png(pt * 2, out.appendingPathComponent("icon_\(pt)x\(pt)@2x.png"))
}
