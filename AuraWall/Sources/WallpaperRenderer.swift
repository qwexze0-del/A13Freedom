import CoreGraphics
import Foundation

enum WallpaperRenderer {
    static func draw(in ctx: CGContext, size: CGSize, time: Double, config: WallpaperConfig) {
        let rect = CGRect(origin: .zero, size: size)
        let colors = config.palette.colors
        let t = time * config.speed
        let glow = CGFloat(max(0.25, min(1.3, config.intensity)))

        ctx.saveGState()
        drawLinearGradient(in: ctx, rect: rect, top: colors.bgTop, bottom: colors.bgBottom)

        switch config.preset {
        case .aurora:
            drawStarfield(in: ctx, size: size, t: t, count: 60, alphaScale: 0.7 * glow)
            drawAuroraRibbons(in: ctx, size: size, t: t, colors: colors, glow: glow)
        case .plasma:
            drawPlasmaOrbs(in: ctx, size: size, t: t, colors: colors, glow: glow)
        case .cyberGrid:
            drawCyberGrid(in: ctx, size: size, t: t, colors: colors, glow: glow)
        case .nebula:
            drawStarfield(in: ctx, size: size, t: t * 0.5, count: 90, alphaScale: 0.9 * glow)
            drawNebulaRings(in: ctx, size: size, t: t, colors: colors, glow: glow)
        case .ember:
            drawPlasmaOrbs(in: ctx, size: size, t: t * 0.35, colors: colors, glow: glow * 0.45)
            drawEmbers(in: ctx, size: size, t: t, colors: colors, glow: glow)
        }
        ctx.restoreGState()
    }

    private static func drawLinearGradient(in ctx: CGContext, rect: CGRect, top: CGColor, bottom: CGColor) {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let gradient = CGGradient(
            colorsSpace: space,
            colors: [top, bottom] as CFArray,
            locations: [0.0, 1.0]
        ) else { return }

        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.minY),
            end: CGPoint(x: rect.midX, y: rect.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    private static func drawRadialOrb(
        in ctx: CGContext,
        center: CGPoint,
        radius: CGFloat,
        color: CGColor,
        alpha: CGFloat
    ) {
        let space = CGColorSpaceCreateDeviceRGB()
        let inner = color.copy(alpha: min(1.0, alpha)) ?? color
        let mid = color.copy(alpha: min(1.0, alpha * 0.38)) ?? color
        let outer = color.copy(alpha: 0.0) ?? color
        guard let gradient = CGGradient(
            colorsSpace: space,
            colors: [inner, mid, outer] as CFArray,
            locations: [0.0, 0.45, 1.0]
        ) else { return }

        ctx.saveGState()
        ctx.setBlendMode(.screen)
        ctx.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: radius,
            options: []
        )
        ctx.restoreGState()
    }

    private static func drawStarfield(in ctx: CGContext, size: CGSize, t: Double, count: Int, alphaScale: CGFloat) {
        ctx.saveGState()
        for i in 0..<count {
            let seed = Double(i) * 1.6180339
            let x = CGFloat((sin(seed * 12.9898) * 0.5 + 0.5)) * size.width
            let y = CGFloat((cos(seed * 78.233) * 0.5 + 0.5)) * size.height
            let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * 2.2 + seed * 5.0))
            let radius = CGFloat(1.0 + Double(i % 3)) * (size.width / 420.0)
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: CGFloat(twinkle) * alphaScale * 0.7))
            ctx.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        ctx.restoreGState()
    }

    private static func drawAuroraRibbons(
        in ctx: CGContext,
        size: CGSize,
        t: Double,
        colors: (bgTop: CGColor, bgBottom: CGColor, primary: CGColor, secondary: CGColor, accent: CGColor),
        glow: CGFloat
    ) {
        let palette = [colors.primary, colors.secondary, colors.accent]
        for layer in 0..<3 {
            let phase = t * (0.7 + Double(layer) * 0.25) + Double(layer) * 1.9
            let baseY = size.height * CGFloat(0.28 + Double(layer) * 0.14)
            let amp = size.height * 0.08
            let steps = 18

            let path = CGMutablePath()
            for step in 0...steps {
                let frac = Double(step) / Double(steps)
                let x = CGFloat(frac) * size.width
                let wave = sin(frac * .pi * 2.2 + phase) * 0.65 + cos(frac * .pi * 4.0 - phase * 0.8) * 0.35
                let y = baseY + CGFloat(wave) * amp
                if step == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }

            ctx.saveGState()
            ctx.setBlendMode(.screen)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            let color = palette[layer]
            for widthFactor in [0.16, 0.07, 0.025] as [CGFloat] {
                let alpha = (widthFactor < 0.04 ? 0.55 : 0.20) * glow
                ctx.addPath(path)
                ctx.setStrokeColor(color.copy(alpha: min(1.0, alpha)) ?? color)
                ctx.setLineWidth(size.width * widthFactor)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
    }

    private static func drawPlasmaOrbs(
        in ctx: CGContext,
        size: CGSize,
        t: Double,
        colors: (bgTop: CGColor, bgBottom: CGColor, primary: CGColor, secondary: CGColor, accent: CGColor),
        glow: CGFloat
    ) {
        let orbColors = [colors.primary, colors.secondary, colors.accent, colors.primary, colors.secondary]
        for i in 0..<orbColors.count {
            let phase = t * (0.55 + Double(i) * 0.13) + Double(i) * 1.3
            let cx = size.width * CGFloat(0.5 + 0.34 * cos(phase))
            let cy = size.height * CGFloat(0.5 + 0.36 * sin(phase * 0.85 + Double(i)))
            let radius = size.width * CGFloat(0.58 + 0.14 * sin(t + Double(i)))
            drawRadialOrb(in: ctx, center: CGPoint(x: cx, y: cy), radius: radius, color: orbColors[i], alpha: 0.62 * glow)
        }
    }

    private static func drawCyberGrid(
        in ctx: CGContext,
        size: CGSize,
        t: Double,
        colors: (bgTop: CGColor, bgBottom: CGColor, primary: CGColor, secondary: CGColor, accent: CGColor),
        glow: CGFloat
    ) {
        let horizonY = size.height * 0.54
        let sunCenter = CGPoint(x: size.width * 0.5, y: horizonY - size.width * 0.16)
        let sunRadius = size.width * 0.28

        // Glowing synthwave sun
        drawRadialOrb(in: ctx, center: sunCenter, radius: sunRadius * 2.1, color: colors.accent, alpha: 0.55 * glow)
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: sunCenter.x - sunRadius, y: sunCenter.y - sunRadius, width: sunRadius * 2, height: sunRadius * 2))
        ctx.clip()
        drawLinearGradient(
            in: ctx,
            rect: CGRect(x: sunCenter.x - sunRadius, y: sunCenter.y - sunRadius, width: sunRadius * 2, height: sunRadius * 2),
            top: colors.accent,
            bottom: colors.primary
        )
        // Retro horizontal cutouts
        ctx.setFillColor(colors.bgTop)
        for band in 0..<5 {
            let y = sunCenter.y + sunRadius * CGFloat(0.15 + Double(band) * 0.17)
            let h = sunRadius * CGFloat(0.03 + Double(band) * 0.015)
            ctx.fill(CGRect(x: sunCenter.x - sunRadius, y: y, width: sunRadius * 2, height: h))
        }
        ctx.restoreGState()

        // Perspective grid below horizon
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: horizonY, width: size.width, height: size.height - horizonY))
        ctx.setBlendMode(.screen)
        ctx.setLineWidth(max(1.2, size.width / 320.0))

        let vp = CGPoint(x: size.width * 0.5, y: horizonY)
        ctx.setStrokeColor(colors.secondary.copy(alpha: min(1.0, 0.72 * glow)) ?? colors.secondary)
        for ray in -7...7 {
            let bottomX = size.width * 0.5 + CGFloat(ray) * size.width * 0.22
            ctx.move(to: vp)
            ctx.addLine(to: CGPoint(x: bottomX, y: size.height))
            ctx.strokePath()
        }

        let gridRows = 12
        let scroll = t.truncatingRemainder(dividingBy: 1.0)
        for row in 0..<gridRows {
            let norm = (Double(row) + scroll) / Double(gridRows)
            let depth = pow(norm, 2.2)
            let y = horizonY + CGFloat(depth) * (size.height - horizonY)
            ctx.setStrokeColor(colors.primary.copy(alpha: min(1.0, CGFloat(0.2 + 0.7 * depth) * glow)) ?? colors.primary)
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: size.width, y: y))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private static func drawNebulaRings(
        in ctx: CGContext,
        size: CGSize,
        t: Double,
        colors: (bgTop: CGColor, bgBottom: CGColor, primary: CGColor, secondary: CGColor, accent: CGColor),
        glow: CGFloat
    ) {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.48)
        drawRadialOrb(in: ctx, center: center, radius: size.width * 0.7, color: colors.primary, alpha: 0.5 * glow)

        let ringColors = [colors.secondary, colors.accent, colors.primary]
        for idx in 0..<3 {
            let baseR = size.width * CGFloat(0.24 + Double(idx) * 0.14)
            let angleOffset = t * (0.6 - Double(idx) * 0.18)
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: CGFloat(angleOffset))
            ctx.scaleBy(x: 1.15, y: 0.58)
            ctx.setBlendMode(.screen)
            ctx.setStrokeColor(ringColors[idx].copy(alpha: min(1.0, 0.75 * glow)) ?? ringColors[idx])
            ctx.setLineWidth(size.width * 0.02)
            ctx.strokeEllipse(in: CGRect(x: -baseR, y: -baseR, width: baseR * 2, height: baseR * 2))
            ctx.restoreGState()
        }
    }

    private static func drawEmbers(
        in ctx: CGContext,
        size: CGSize,
        t: Double,
        colors: (bgTop: CGColor, bgBottom: CGColor, primary: CGColor, secondary: CGColor, accent: CGColor),
        glow: CGFloat
    ) {
        for i in 0..<34 {
            let seed = Double(i) * 2.39996
            let speed = 0.18 + Double(i % 5) * 0.05
            let progress = (seed + t * speed).truncatingRemainder(dividingBy: 1.0)
            let y = size.height * CGFloat(1.05 - progress * 1.15)
            let sway = sin(t * 1.8 + seed * 3.0) * Double(size.width) * 0.06
            let x = size.width * CGFloat(0.08 + 0.84 * ((sin(seed * 9.1) * 0.5) + 0.5)) + CGFloat(sway)
            let radius = size.width * CGFloat(0.015 + Double(i % 4) * 0.012)
            let emberColor = (i % 2 == 0) ? colors.accent : colors.primary
            drawRadialOrb(in: ctx, center: CGPoint(x: x, y: y), radius: radius * 3.2, color: emberColor, alpha: 0.75 * glow)
        }
    }
}
