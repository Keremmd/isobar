// Renders Isobar's app icon: an aneroid barometer dial whose face is a map of isobars, with a
// brass needle swinging toward low pressure. No text.
//
//   swift tools/icon/make-icon.swift Isobar/Resources/Assets.xcassets/AppIcon.appiconset
//
// Writes three 1024×1024 PNGs: AppIcon.png (opaque, no alpha channel), AppIcon-Dark.png
// (transparent background, for the system's dark icon) and AppIcon-Tinted.png (grayscale on
// black, which the system tints). Palette from Shared/Theme.swift.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let side = CGFloat(size)
let center = CGPoint(x: side / 2, y: side / 2)

struct RGB {
    var r: CGFloat, g: CGFloat, b: CGFloat
    init(_ hex: UInt32) {
        r = CGFloat((hex >> 16) & 0xFF) / 255
        g = CGFloat((hex >> 8) & 0xFF) / 255
        b = CGFloat(hex & 0xFF) / 255
    }
    func cg(_ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }
    /// Rec. 709 luma, for the tinted variant.
    var gray: RGB {
        var g = RGB(0)
        let l = 0.2126 * r + 0.7152 * self.g + 0.0722 * b
        g.r = l; g.g = l; g.b = l
        return g
    }
}

enum Variant: String, CaseIterable {
    case standard = "AppIcon"
    case dark = "AppIcon-Dark"
    case tinted = "AppIcon-Tinted"
}

struct Palette {
    var top: RGB, bottom: RGB, face: RGB, isobar: RGB, brass: RGB, brassDeep: RGB, hubCenter: RGB

    static func of(_ variant: Variant) -> Palette {
        let base = Palette(top: RGB(0x1A2633), bottom: RGB(0x0A1017), face: RGB(0x0E1720),
                           isobar: RGB(0xE8EDF2), brass: RGB(0xE3C690), brassDeep: RGB(0xA9823F),
                           hubCenter: RGB(0x0B121A))
        switch variant {
        case .standard, .dark: return base
        case .tinted:
            return Palette(top: RGB(0x000000), bottom: RGB(0x000000), face: RGB(0x141414),
                           isobar: RGB(0xFFFFFF), brass: base.brass.gray, brassDeep: base.brassDeep.gray,
                           hubCenter: RGB(0x000000))
        }
    }
}

/// A closed, gently wobbling contour around `c`: one isobar.
func isobar(center c: CGPoint, radius: CGFloat, wobble: CGFloat, phase: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let steps = 360
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let r = radius * (1 + wobble * sin(2 * t + phase) + wobble * 0.6 * sin(3 * t - phase * 1.7))
        let p = CGPoint(x: c.x + r * cos(t), y: c.y + r * sin(t))
        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    path.closeSubpath()
    return path
}

/// A point at `angle` (degrees, 0 = right, counter-clockwise, y up) and `radius` from the centre.
func polar(_ angle: CGFloat, _ radius: CGFloat) -> CGPoint {
    let a = angle * .pi / 180
    return CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
}

func render(_ variant: Variant) -> CGImage {
    let palette = Palette.of(variant)
    let opaque = variant != .dark
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let info = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: info)!
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Background: navy, lighter at the top, like a lit instrument face.
    if opaque {
        let gradient = CGGradient(colorsSpace: space, colors: [palette.top.cg(), palette.bottom.cg()] as CFArray,
                                  locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: side / 2, y: side), end: CGPoint(x: side / 2, y: 0), options: [])
    } else {
        ctx.clear(CGRect(x: 0, y: 0, width: side, height: side))
    }

    // Dial face.
    let faceRadius: CGFloat = 352
    let faceRect = CGRect(x: center.x - faceRadius, y: center.y - faceRadius, width: faceRadius * 2, height: faceRadius * 2)
    ctx.setFillColor(palette.face.cg(opaque ? 0.85 : 0.6))
    ctx.fillEllipse(in: faceRect)

    // Isobars around a low-pressure centre below and left of the hub, clipped to the face.
    ctx.saveGState()
    ctx.addEllipse(in: faceRect.insetBy(dx: 6, dy: 6))
    ctx.clip()
    let low = CGPoint(x: center.x - 70, y: center.y - 95)
    let radii: [CGFloat] = [70, 150, 235, 325, 420]
    for (i, r) in radii.enumerated() {
        let drift = CGFloat(i) * 16
        let c = CGPoint(x: low.x + drift, y: low.y + drift * 1.2)
        ctx.addPath(isobar(center: c, radius: r, wobble: 0.07, phase: 0.6 + CGFloat(i) * 0.35))
        ctx.setStrokeColor(palette.isobar.cg(0.32 - CGFloat(i) * 0.04))
        ctx.setLineWidth(10)
        ctx.strokePath()
    }
    ctx.restoreGState()

    // Brass bezel.
    let bezelGradient = CGGradient(colorsSpace: space, colors: [palette.brass.cg(), palette.brassDeep.cg()] as CFArray,
                                   locations: [0, 1])!
    ctx.saveGState()
    let outer = CGPath(ellipseIn: faceRect.insetBy(dx: -30, dy: -30), transform: nil)
    let inner = CGPath(ellipseIn: faceRect, transform: nil)
    let ring = CGMutablePath()
    ring.addPath(outer)
    ring.addPath(inner)
    ctx.addPath(ring)
    ctx.clip(using: .evenOdd)
    ctx.drawLinearGradient(bezelGradient, start: CGPoint(x: side * 0.3, y: side * 0.85),
                           end: CGPoint(x: side * 0.7, y: side * 0.15), options: [])
    ctx.restoreGState()

    // Ticks on a 270° scale, open at the bottom: from 225° (lower left) clockwise to -45°.
    ctx.setLineCap(.round)
    for i in 0...18 {
        let angle = 225 - CGFloat(i) * 15
        let major = i % 3 == 0
        ctx.move(to: polar(angle, faceRadius - 22))
        ctx.addLine(to: polar(angle, faceRadius - (major ? 76 : 50)))
        ctx.setStrokeColor(palette.brass.cg(major ? 0.95 : 0.6))
        ctx.setLineWidth(major ? 14 : 8)
        ctx.strokePath()
    }

    // Needle toward the low side of the scale (falling pressure), with a short tail.
    let needleAngle: CGFloat = 200
    let tip = polar(needleAngle, faceRadius - 70)
    let tail = polar(needleAngle + 180, 92)
    let perpendicular = (needleAngle + 90) * .pi / 180
    let half: CGFloat = 19
    let offset = CGPoint(x: half * cos(perpendicular), y: half * sin(perpendicular))
    let needle = CGMutablePath()
    needle.move(to: tip)
    needle.addLine(to: CGPoint(x: center.x + offset.x, y: center.y + offset.y))
    needle.addLine(to: tail)
    needle.addLine(to: CGPoint(x: center.x - offset.x, y: center.y - offset.y))
    needle.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(needle)
    ctx.setFillColor(palette.brass.cg())
    ctx.fillPath()
    ctx.restoreGState()

    // Hub.
    ctx.setFillColor(palette.brass.cg())
    ctx.fillEllipse(in: CGRect(x: center.x - 46, y: center.y - 46, width: 92, height: 92))
    ctx.setFillColor(palette.hubCenter.cg())
    ctx.fillEllipse(in: CGRect(x: center.x - 17, y: center.y - 17, width: 34, height: 34))

    return ctx.makeImage()!
}

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
for variant in Variant.allCases {
    let url = outDir.appendingPathComponent("\(variant.rawValue).png")
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, render(variant), nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(url.path)") }
    print("wrote \(url.path)")
}
