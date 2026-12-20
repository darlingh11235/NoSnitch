#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO

// Renders a 1024x1024 macOS Tahoe/Sequoia "Deep-Space Liquid Glass Shield + Sentinel Iris" icon
// with genuine transparent outer margins and continuous superellipse squircle geometry.

func continuousSquirclePath(in rect: CGRect, cornerRadius: CGFloat) -> CGPath {
    // Smooth superellipse-like continuous rounded rect
    let path = CGMutablePath()
    let minX = rect.minX, midX = rect.midX, maxX = rect.maxX
    let minY = rect.minY, maxY = rect.maxY
    let r = min(cornerRadius, rect.width * 0.45)
    let k: CGFloat = 0.62 // Higher curvature continuity than circular arc

    path.move(to: CGPoint(x: midX, y: maxY))
    path.addLine(to: CGPoint(x: maxX - r, y: maxY))
    path.addCurve(
        to: CGPoint(x: maxX, y: maxY - r),
        control1: CGPoint(x: maxX - r * (1 - k), y: maxY),
        control2: CGPoint(x: maxX, y: maxY - r * (1 - k))
    )
    path.addLine(to: CGPoint(x: maxX, y: minY + r))
    path.addCurve(
        to: CGPoint(x: maxX - r, y: minY),
        control1: CGPoint(x: maxX, y: minY + r * (1 - k)),
        control2: CGPoint(x: maxX - r * (1 - k), y: minY)
    )
    path.addLine(to: CGPoint(x: minX + r, y: minY))
    path.addCurve(
        to: CGPoint(x: minX, y: minY + r),
        control1: CGPoint(x: minX + r * (1 - k), y: minY),
        control2: CGPoint(x: minX, y: minY + r * (1 - k))
    )
    path.addLine(to: CGPoint(x: minX, y: maxY - r))
    path.addCurve(
        to: CGPoint(x: minX + r, y: maxY),
        control1: CGPoint(x: minX, y: maxY - r * (1 - k)),
        control2: CGPoint(x: minX + r * (1 - k), y: maxY)
    )
    path.closeSubpath()
    return path
}

func shieldPath(center: CGPoint, scale: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let cx = center.x
    let cy = center.y
    let topY = cy + 275 * scale
    let shoulderY = cy + 205 * scale
    let midY = cy - 30 * scale
    let bottomY = cy - 295 * scale
    let halfW = 242 * scale

    p.move(to: CGPoint(x: cx, y: topY))
    p.addCurve(
        to: CGPoint(x: cx + halfW, y: shoulderY),
        control1: CGPoint(x: cx + 82 * scale, y: topY - 12 * scale),
        control2: CGPoint(x: cx + 178 * scale, y: shoulderY + 22 * scale)
    )
    p.addCurve(
        to: CGPoint(x: cx, y: bottomY),
        control1: CGPoint(x: cx + halfW + 10 * scale, y: midY + 45 * scale),
        control2: CGPoint(x: cx + 142 * scale, y: bottomY + 86 * scale)
    )
    p.addCurve(
        to: CGPoint(x: cx - halfW, y: shoulderY),
        control1: CGPoint(x: cx - 142 * scale, y: bottomY + 86 * scale),
        control2: CGPoint(x: cx - halfW - 10 * scale, y: midY + 45 * scale)
    )
    p.addCurve(
        to: CGPoint(x: cx, y: topY),
        control1: CGPoint(x: cx - 178 * scale, y: shoulderY + 22 * scale),
        control2: CGPoint(x: cx - 82 * scale, y: topY - 12 * scale)
    )
    p.closeSubpath()
    return p
}

func eyeContourPath(center: CGPoint, width: CGFloat, height: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let left = CGPoint(x: center.x - width / 2, y: center.y)
    let right = CGPoint(x: center.x + width / 2, y: center.y)
    p.move(to: left)
    p.addCurve(
        to: right,
        control1: CGPoint(x: center.x - width * 0.24, y: center.y + height * 0.68),
        control2: CGPoint(x: center.x + width * 0.24, y: center.y + height * 0.68)
    )
    p.addCurve(
        to: left,
        control1: CGPoint(x: center.x + width * 0.24, y: center.y - height * 0.68),
        control2: CGPoint(x: center.x - width * 0.24, y: center.y - height * 0.68)
    )
    p.closeSubpath()
    return p
}

func renderMasterIcon(pixelSize: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    let cs = CGColorSpaceCreateDeviceRGB()

    let s = CGFloat(pixelSize) / 1024.0
    let fullRect = CGRect(x: 0, y: 0, width: CGFloat(pixelSize), height: CGFloat(pixelSize))
    ctx.clear(fullRect)

    // Apple macOS icon grid inset: 824x824 inside 1024x1024 canvas (100pt margin each side)
    let iconRect = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let squircle = continuousSquirclePath(in: iconRect, cornerRadius: 186 * s)

    // 1. Soft ambient drop shadow outside squircle
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -18 * s),
        blur: 36 * s,
        color: CGColor(red: 0.02, green: 0.04, blue: 0.12, alpha: 0.52)
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.07, blue: 0.16, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip all interior layers to the macOS squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // 2. Deep-Space Midnight Aurora Base Gradient
    let baseGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.09, green: 0.13, blue: 0.28, alpha: 1.0),
            CGColor(red: 0.05, green: 0.07, blue: 0.17, alpha: 1.0),
            CGColor(red: 0.03, green: 0.04, blue: 0.10, alpha: 1.0),
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        baseGrad,
        start: CGPoint(x: iconRect.minX, y: iconRect.maxY),
        end: CGPoint(x: iconRect.maxX, y: iconRect.minY),
        options: []
    )

    // 3. Ambient Aurora Light Orbs (Cyan-Teal top-left, Indigo-Violet bottom-right, Warm Amber subtle core)
    func drawRadialGlow(center: CGPoint, radius: CGFloat, r: CGFloat, g: CGFloat, b: CGFloat, alpha: CGFloat) {
        let grad = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(red: r, green: g, blue: b, alpha: alpha),
                CGColor(red: r, green: g, blue: b, alpha: alpha * 0.35),
                CGColor(red: r, green: g, blue: b, alpha: 0.0),
            ] as CFArray,
            locations: [0.0, 0.45, 1.0]
        )!
        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    drawRadialGlow(center: CGPoint(x: 270 * s, y: 780 * s), radius: 440 * s, r: 0.10, g: 0.76, b: 0.92, alpha: 0.40)
    drawRadialGlow(center: CGPoint(x: 770 * s, y: 260 * s), radius: 460 * s, r: 0.46, g: 0.24, b: 0.96, alpha: 0.38)
    drawRadialGlow(center: CGPoint(x: 512 * s, y: 520 * s), radius: 310 * s, r: 0.12, g: 0.88, b: 0.76, alpha: 0.22)

    // 4. Subtle Concentric Radar Rings on Canvas
    let center = CGPoint(x: 512 * s, y: 512 * s)
    for ringRadius in [295.0, 365.0] {
        ctx.saveGState()
        ctx.addArc(center: center, radius: CGFloat(ringRadius) * s, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.setStrokeColor(CGColor(red: 0.55, green: 0.82, blue: 1.0, alpha: 0.08))
        ctx.setLineWidth(2.0 * s)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // 5. Outer Liquid Glass Shield Shadow & Body
    let outerShield = shieldPath(center: CGPoint(x: 512 * s, y: 510 * s), scale: s)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -16 * s),
        blur: 34 * s,
        color: CGColor(red: 0.0, green: 0.02, blue: 0.08, alpha: 0.65)
    )
    ctx.addPath(outerShield)
    ctx.setFillColor(CGColor(red: 0.12, green: 0.20, blue: 0.36, alpha: 0.42))
    ctx.fillPath()
    ctx.restoreGState()

    // Liquid Glass Shield Refraction Fill
    ctx.saveGState()
    ctx.addPath(outerShield)
    ctx.clip()

    let shieldGlassGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.65, green: 0.90, blue: 1.0, alpha: 0.34),
            CGColor(red: 0.22, green: 0.45, blue: 0.78, alpha: 0.20),
            CGColor(red: 0.14, green: 0.18, blue: 0.40, alpha: 0.32),
            CGColor(red: 0.35, green: 0.78, blue: 0.95, alpha: 0.24),
        ] as CFArray,
        locations: [0.0, 0.38, 0.75, 1.0]
    )!
    ctx.drawLinearGradient(
        shieldGlassGrad,
        start: CGPoint(x: 310 * s, y: 800 * s),
        end: CGPoint(x: 710 * s, y: 210 * s),
        options: []
    )

    // Left-half subtle glassfacet sheen (classic privacy shield duality, ultra-smooth)
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 0, width: 512 * s, height: 1024 * s))
    let facetGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.16),
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.02),
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        facetGrad,
        start: CGPoint(x: 270 * s, y: 780 * s),
        end: CGPoint(x: 512 * s, y: 240 * s),
        options: []
    )
    ctx.restoreGState()

    // Inner chamber dark glass inset
    let innerShield = shieldPath(center: CGPoint(x: 512 * s, y: 510 * s), scale: s * 0.87)
    ctx.addPath(innerShield)
    ctx.setFillColor(CGColor(red: 0.04, green: 0.08, blue: 0.18, alpha: 0.46))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(outerShield)
    ctx.setLineWidth(5.0 * s)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rimGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.85),
            CGColor(red: 0.48, green: 0.92, blue: 1.0, alpha: 0.55),
            CGColor(red: 0.45, green: 0.35, blue: 0.95, alpha: 0.25),
            CGColor(red: 0.80, green: 0.96, blue: 1.0, alpha: 0.60),
        ] as CFArray,
        locations: [0.0, 0.35, 0.72, 1.0]
    )!
    ctx.drawLinearGradient(
        rimGrad,
        start: CGPoint(x: 300 * s, y: 800 * s),
        end: CGPoint(x: 720 * s, y: 215 * s),
        options: []
    )
    ctx.restoreGState()

    // 6. Sentinel Iris ("侦测之眼") at Shield Optical Center
    let eyeCenter = CGPoint(x: 512 * s, y: 528 * s)
    let eyePath = eyeContourPath(center: eyeCenter, width: 304 * s, height: 174 * s)

    // Eye outer luminous halo
    drawRadialGlow(center: eyeCenter, radius: 170 * s, r: 0.12, g: 0.92, b: 0.85, alpha: 0.38)

    // Eye glass chamber fill
    ctx.saveGState()
    ctx.addPath(eyePath)
    ctx.clip()
    let eyeChamberGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.03, green: 0.07, blue: 0.16, alpha: 0.92),
            CGColor(red: 0.07, green: 0.19, blue: 0.32, alpha: 0.88),
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        eyeChamberGrad,
        start: CGPoint(x: eyeCenter.x, y: eyeCenter.y + 90 * s),
        end: CGPoint(x: eyeCenter.x, y: eyeCenter.y - 90 * s),
        options: []
    )

    // Glowing Cyan-Emerald Iris Disc
    let irisRadius = 66 * s
    let irisGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.42, green: 0.98, blue: 0.92, alpha: 1.0),
            CGColor(red: 0.08, green: 0.78, blue: 0.88, alpha: 1.0),
            CGColor(red: 0.10, green: 0.40, blue: 0.76, alpha: 1.0),
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawRadialGradient(
        irisGrad,
        startCenter: CGPoint(x: eyeCenter.x - 10 * s, y: eyeCenter.y + 12 * s),
        startRadius: 6 * s,
        endCenter: eyeCenter,
        endRadius: irisRadius,
        options: []
    )

    // Optical Aperture Ring inside Iris
    ctx.addArc(center: eyeCenter, radius: 50 * s, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.45))
    ctx.setLineWidth(2.2 * s)
    ctx.strokePath()

    // Deep Obsidian Pupil
    ctx.addArc(center: eyeCenter, radius: 27 * s, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.setFillColor(CGColor(red: 0.03, green: 0.05, blue: 0.11, alpha: 0.96))
    ctx.fillPath()

    // Live Amber Sensor Alert Dot + Crisp Glass Specular Catchlight
    let alertDotCenter = CGPoint(x: eyeCenter.x + 24 * s, y: eyeCenter.y - 18 * s)
    drawRadialGlow(center: alertDotCenter, radius: 22 * s, r: 1.0, g: 0.62, b: 0.14, alpha: 0.85)
    ctx.addArc(center: alertDotCenter, radius: 7.5 * s, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.setFillColor(CGColor(red: 1.0, green: 0.72, blue: 0.22, alpha: 1.0))
    ctx.fillPath()

    // Primary White Lens Catchlight
    ctx.addArc(
        center: CGPoint(x: eyeCenter.x - 21 * s, y: eyeCenter.y + 21 * s),
        radius: 12.5 * s,
        startAngle: 0,
        endAngle: .pi * 2,
        clockwise: false
    )
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.92))
    ctx.fillPath()

    ctx.addArc(
        center: CGPoint(x: eyeCenter.x - 8 * s, y: eyeCenter.y + 31 * s),
        radius: 4.5 * s,
        startAngle: 0,
        endAngle: .pi * 2,
        clockwise: false
    )
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.65))
    ctx.fillPath()
    ctx.restoreGState()

    // Eye Contour Glass Rim
    ctx.saveGState()
    ctx.addPath(eyePath)
    ctx.setLineWidth(4.5 * s)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let eyeRimGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 0.88, green: 0.99, blue: 1.0, alpha: 0.92),
            CGColor(red: 0.22, green: 0.88, blue: 0.94, alpha: 0.75),
            CGColor(red: 0.68, green: 0.94, blue: 1.0, alpha: 0.85),
        ] as CFArray,
        locations: [0.0, 0.5, 1.0]
    )!
    ctx.drawLinearGradient(
        eyeRimGrad,
        start: CGPoint(x: eyeCenter.x - 150 * s, y: eyeCenter.y + 70 * s),
        end: CGPoint(x: eyeCenter.x + 150 * s, y: eyeCenter.y - 70 * s),
        options: []
    )
    ctx.restoreGState()

    // 7. Outer Squircle Specular Glass Bevel Border
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setLineWidth(5.0 * s)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let outerBevel = CGGradient(
        colorsSpace: cs,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.50),
            CGColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 0.18),
            CGColor(red: 0.45, green: 0.35, blue: 0.95, alpha: 0.22),
        ] as CFArray,
        locations: [0.0, 0.5, 1.0]
    )!
    ctx.drawLinearGradient(
        outerBevel,
        start: CGPoint(x: iconRect.minX, y: iconRect.maxY),
        end: CGPoint(x: iconRect.maxX, y: iconRect.minY),
        options: []
    )
    ctx.restoreGState()

    ctx.restoreGState() // End squircle clip
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let args = CommandLine.arguments
let outputDir = args.count > 1 ? args[1] : FileManager.default.currentDirectoryPath + "/Resources"
let fm = FileManager.default
try fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

let icnsPath = (outputDir as NSString).appendingPathComponent("AppIcon.icns")
let icnsURL = URL(fileURLWithPath: icnsPath)

let icnsSpecs: [(pixelSize: Int, dpi: Int)] = [
    (16, 72),
    (32, 144),
    (32, 72),
    (64, 144),
    (128, 72),
    (256, 144),
    (256, 72),
    (512, 144),
    (512, 72),
    (1024, 144),
]

guard let dest = CGImageDestinationCreateWithURL(
    icnsURL as CFURL,
    "com.apple.icns" as CFString,
    icnsSpecs.count,
    nil
) else {
    fatalError("Failed to create CGImageDestination for icns")
}

for spec in icnsSpecs {
    let rep = renderMasterIcon(pixelSize: spec.pixelSize)
    guard let cgImg = rep.cgImage else {
        fatalError("Failed to obtain CGImage for \(spec.pixelSize)")
    }
    let props: [CFString: Any] = [
        kCGImagePropertyDPIWidth: spec.dpi,
        kCGImagePropertyDPIHeight: spec.dpi,
    ]
    CGImageDestinationAddImage(dest, cgImg, props as CFDictionary)
}

guard CGImageDestinationFinalize(dest) else {
    fatalError("Failed to finalize AppIcon.icns")
}
print("Generated \(icnsPath)")
