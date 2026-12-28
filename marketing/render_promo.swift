import Foundation
import AVFoundation
import CoreGraphics
import AppKit

// MARK: - Config
let width = 1080
let height = 1920
let fps: Int32 = 30
let durationSeconds: Double = 20.0
let totalFrames = Int(durationSeconds * Double(fps))

let fm = FileManager.default
let cwd = fm.currentDirectoryPath
let assetsDir = "\(cwd)/marketing/assets"
let outputPath = "\(cwd)/marketing/localeyes_promo_20s.mp4"
let previewDir = "\(cwd)/marketing/previews"

try? fm.createDirectory(atPath: previewDir, withIntermediateDirectories: true)
if fm.fileExists(atPath: outputPath) {
    try? fm.removeItem(atPath: outputPath)
}

func loadCGImage(_ path: String) -> CGImage {
    guard let img = NSImage(contentsOfFile: path),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        fatalError("Failed to load image at \(path)")
    }
    return cg
}

let exploreImg = loadCGImage("\(assetsDir)/sim18_current.png")
let apartmentImg = loadCGImage("\(assetsDir)/apartment_walkthrough_bg.jpg")
let appIconImg = loadCGImage("\(assetsDir)/app_icon.jpg")

// MARK: - Math & Easing
func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double {
    return min(max(x, lo), hi)
}

func easeOutCubic(_ t: Double) -> Double {
    let x = clamp(t)
    return 1.0 - pow(1.0 - x, 3.0)
}

func easeInOutQuad(_ t: Double) -> Double {
    let x = clamp(t)
    return x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2
}

func progress(_ time: Double, start: Double, dur: Double) -> Double {
    return clamp((time - start) / dur)
}

// MARK: - Drawing Helpers (Top-Down Coordinates)
func rgba(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1.0) -> NSColor {
    return NSColor(srgbRed: CGFloat(r/255.0), green: CGFloat(g/255.0), blue: CGFloat(b/255.0), alpha: CGFloat(a))
}

let colorCream = rgba(248, 247, 244)
let colorDarkBg = rgba(11, 17, 32)
let colorInk = rgba(15, 23, 42)
let colorInkSec = rgba(71, 85, 105)
let colorCobalt = rgba(37, 99, 235)
let colorGreen = rgba(16, 185, 129)
let colorAmber = rgba(245, 158, 11)
let colorRed = rgba(239, 68, 68)
let colorBorder = rgba(226, 232, 240)

func drawRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, fill: NSColor? = nil, stroke: NSColor? = nil, lineWidth: CGFloat = 1, shadowAlpha: Double = 0, shadowBlur: CGFloat = 30, shadowOffsetY: CGFloat = 16) {
    ctx.saveGState()
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    if shadowAlpha > 0 {
        ctx.setShadow(offset: CGSize(width: 0, height: -shadowOffsetY), blur: shadowBlur, color: NSColor(white: 0, alpha: CGFloat(shadowAlpha)).cgColor)
    }
    if let f = fill {
        ctx.addPath(path)
        ctx.setFillColor(f.cgColor)
        ctx.fillPath()
    }
    ctx.restoreGState()

    if let s = stroke {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(s.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

func drawText(_ text: String, in rect: CGRect, size: CGFloat, weight: NSFont.Weight = .bold, color: NSColor, align: NSTextAlignment = .center, lineSpacing: CGFloat = 4, alpha: Double = 1.0) {
    let style = NSMutableParagraphStyle()
    style.alignment = align
    style.lineSpacing = lineSpacing
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color.withAlphaComponent(color.alphaComponent * CGFloat(alpha)),
        .paragraphStyle: style
    ]
    let attrStr = NSAttributedString(string: text, attributes: attrs)
    attrStr.draw(in: rect)
}

func measureTextWidth(_ text: String, size: CGFloat, weight: NSFont.Weight = .bold) -> CGFloat {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let attrs: [NSAttributedString.Key: Any] = [.font: font]
    return (text as NSString).size(withAttributes: attrs).width
}

func drawPill(_ ctx: CGContext, text: String, centerX: CGFloat, y: CGFloat, fontSize: CGFloat, bg: NSColor, fg: NSColor, padX: CGFloat = 28, padY: CGFloat = 12, alpha: Double = 1.0, dotColor: NSColor? = nil) {
    let tw = measureTextWidth(text, size: fontSize, weight: .bold)
    let dotExtra: CGFloat = dotColor != nil ? 26 : 0
    let w = tw + padX * 2 + dotExtra
    let h = fontSize + padY * 2 + 4
    let rect = CGRect(x: centerX - w/2, y: y, width: w, height: h)
    drawRoundedRect(ctx, rect: rect, radius: h/2, fill: bg.withAlphaComponent(bg.alphaComponent * CGFloat(alpha)))
    if let dc = dotColor {
        ctx.saveGState()
        ctx.setFillColor(dc.withAlphaComponent(CGFloat(alpha)).cgColor)
        ctx.fillEllipse(in: CGRect(x: rect.minX + padX - 2, y: rect.midY - 7, width: 14, height: 14))
        ctx.restoreGState()
    }
    let textRect = CGRect(x: rect.minX + padX + dotExtra, y: rect.minY + padY - 1, width: tw + 4, height: fontSize + 8)
    drawText(text, in: textRect, size: fontSize, weight: .bold, color: fg, align: .left, alpha: alpha)
}

// Draw CGImage properly oriented in a flipped (top-down) NSGraphicsContext
func drawImageTopDown(_ ctx: CGContext, image: CGImage, in rect: CGRect, aspectFill: Bool = true, scale: CGFloat = 1.0, offsetX: CGFloat = 0, offsetY: CGFloat = 0) {
    ctx.saveGState()
    ctx.clip(to: rect)

    let imgW = CGFloat(image.width)
    let imgH = CGFloat(image.height)
    let scaleX = rect.width / imgW
    let scaleY = rect.height / imgH
    let baseScale = aspectFill ? max(scaleX, scaleY) : min(scaleX, scaleY)
    let finalScale = baseScale * scale
    let drawW = imgW * finalScale
    let drawH = imgH * finalScale
    let drawX = rect.midX - drawW / 2 + offsetX
    let drawY = rect.midY - drawH / 2 + offsetY

    // Flip locally around the draw rect so CGImage draws upright
    ctx.translateBy(x: 0, y: drawY + drawH)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(image, in: CGRect(x: drawX, y: 0, width: drawW, height: drawH))
    ctx.restoreGState()
}

func drawPhoneFrame(_ ctx: CGContext, screenRect: CGRect, cornerRadius: CGFloat = 52, drawContent: (CGContext, CGRect) -> Void) {
    let bezel: CGFloat = 16
    let outerRect = screenRect.insetBy(dx: -bezel, dy: -bezel)
    // Outer shadow + phone body
    drawRoundedRect(ctx, rect: outerRect, radius: cornerRadius + bezel * 0.7, fill: rgba(20, 24, 34), stroke: rgba(75, 85, 105, 0.7), lineWidth: 3, shadowAlpha: 0.35, shadowBlur: 48, shadowOffsetY: 24)

    // Clipped screen
    ctx.saveGState()
    let clipPath = CGPath(roundedRect: screenRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.addPath(clipPath)
    ctx.clip()
    drawContent(ctx, screenRect)
    ctx.restoreGState()

    // Dynamic Island
    let islandW: CGFloat = 136
    let islandH: CGFloat = 34
    let islandRect = CGRect(x: screenRect.midX - islandW/2, y: screenRect.minY + 14, width: islandW, height: islandH)
    drawRoundedRect(ctx, rect: islandRect, radius: islandH/2, fill: rgba(10, 12, 18))
}

// MARK: - Scene Renderers

func renderScene1(_ ctx: CGContext, t: Double, opacity: Double) {
    ctx.saveGState()
    ctx.setAlpha(CGFloat(opacity))

    let full = CGRect(x: 0, y: 0, width: width, height: height)
    let zoom = 1.02 + 0.07 * easeInOutQuad(t / 4.0)
    drawImageTopDown(ctx, image: apartmentImg, in: full, aspectFill: true, scale: CGFloat(zoom))

    // Rich dark scrim for high-contrast editorial typography
    let colors = [rgba(11, 17, 32, 0.78).cgColor, rgba(11, 17, 32, 0.62).cgColor, rgba(11, 17, 32, 0.88).cgColor] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.48, 1.0])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: CGFloat(height)), options: [])

    // Badge
    let p0 = easeOutCubic(progress(t, start: 0.1, dur: 0.5))
    drawPill(ctx, text: "REMOTE RENTING · USED CARS", centerX: 540, y: 540 + CGFloat((1 - p0) * 30), fontSize: 24, bg: rgba(255, 255, 255, 0.14), fg: rgba(255, 255, 255, 0.95), padX: 28, padY: 12, alpha: p0, dotColor: colorAmber)

    // Main Hook Headline
    let p1 = easeOutCubic(progress(t, start: 0.25, dur: 0.6))
    drawText("Renting in a\nnew city?", in: CGRect(x: 80, y: 650 + CGFloat((1 - p1) * 45), width: 920, height: 280), size: 96, weight: .heavy, color: .white, align: .center, lineSpacing: 8, alpha: p1)

    // Punchline
    let p2 = easeOutCubic(progress(t, start: 1.25, dur: 0.6))
    let pillW: CGFloat = 820
    let pillY: CGFloat = 980 + CGFloat((1 - p2) * 35)
    drawRoundedRect(ctx, rect: CGRect(x: 540 - pillW/2, y: pillY, width: pillW, height: 112), radius: 28, fill: colorCobalt.withAlphaComponent(CGFloat(p2)))
    drawText("Don't wire a deposit blind.", in: CGRect(x: 100, y: pillY + 26, width: 880, height: 70), size: 48, weight: .bold, color: .white, align: .center, alpha: p2)

    // Subtext
    let p3 = easeOutCubic(progress(t, start: 2.0, dur: 0.6))
    drawText("Photos lie. Brokers rush.\nHire independent local eyes on-site.", in: CGRect(x: 110, y: 1160 + CGFloat((1 - p3) * 25), width: 860, height: 140), size: 36, weight: .medium, color: rgba(226, 232, 240), align: .center, lineSpacing: 10, alpha: p3)

    ctx.restoreGState()
}

func renderScene2(_ ctx: CGContext, t: Double, opacity: Double) {
    ctx.saveGState()
    ctx.setAlpha(CGFloat(opacity))

    // Warm cream background
    ctx.setFillColor(colorCream.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    let pHead = easeOutCubic(progress(t, start: 0.0, dur: 0.55))
    drawPill(ctx, text: "STEP 1", centerX: 540, y: 120 + CGFloat((1 - pHead) * 20), fontSize: 24, bg: colorCobalt.withAlphaComponent(0.12), fg: colorCobalt, padX: 28, padY: 10, alpha: pHead)

    drawText("Post a 30-min live walkthrough", in: CGRect(x: 60, y: 196 + CGFloat((1 - pHead) * 25), width: 960, height: 90), size: 54, weight: .heavy, color: colorInk, align: .center, alpha: pHead)

    drawText("Apartments  ·  Used Cars  ·  Any Location", in: CGRect(x: 60, y: 278 + CGFloat((1 - pHead) * 20), width: 960, height: 50), size: 30, weight: .medium, color: colorInkSec, align: .center, alpha: pHead)

    // Real App Screenshot inside iPhone Frame
    let pPhone = easeOutCubic(progress(t, start: 0.15, dur: 0.75))
    let phoneW: CGFloat = 650
    let phoneH: CGFloat = 1380
    let phoneX: CGFloat = (CGFloat(width) - phoneW) / 2
    let phoneY: CGFloat = 385 + CGFloat((1 - pPhone) * 140)
    let screenRect = CGRect(x: phoneX, y: phoneY, width: phoneW, height: phoneH)

    drawPhoneFrame(ctx, screenRect: screenRect, cornerRadius: 50) { sctx, srect in
        let subtleZoom = 1.0 + 0.035 * easeInOutQuad(progress(t, start: 1.0, dur: 3.5))
        drawImageTopDown(sctx, image: exploreImg, in: srect, aspectFill: true, scale: CGFloat(subtleZoom))
    }

    // Floating highlight callout card pointing at map/request
    let pCallout = easeOutCubic(progress(t, start: 1.6, dur: 0.55))
    if pCallout > 0.01 {
        let cy: CGFloat = 1620 + CGFloat((1 - pCallout) * 30)
        let cw: CGFloat = 760
        let ch: CGFloat = 112
        let crect = CGRect(x: 540 - cw/2, y: cy, width: cw, height: ch)
        drawRoundedRect(ctx, rect: crect, radius: 26, fill: rgba(255, 255, 255, 0.96 * pCallout), stroke: colorCobalt.withAlphaComponent(CGFloat(0.25 * pCallout)), lineWidth: 2, shadowAlpha: 0.16 * pCallout, shadowBlur: 24, shadowOffsetY: 10)
        drawText("Fixed transparent pricing — starting at $49", in: CGRect(x: crect.minX + 20, y: crect.minY + 34, width: cw - 40, height: 50), size: 32, weight: .bold, color: colorInk, align: .center, alpha: pCallout)
    }

    ctx.restoreGState()
}

func renderScene3(_ ctx: CGContext, t: Double, opacity: Double) {
    ctx.saveGState()
    ctx.setAlpha(CGFloat(opacity))

    // Deep studio dark background
    ctx.setFillColor(colorDarkBg.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    let pHead = easeOutCubic(progress(t, start: 0.0, dur: 0.5))
    drawPill(ctx, text: "STEP 2 · LIVE VERIFICATION", centerX: 540, y: 112 + CGFloat((1 - pHead) * 20), fontSize: 24, bg: colorGreen.withAlphaComponent(0.18), fg: colorGreen, padX: 28, padY: 10, alpha: pHead, dotColor: colorGreen)

    drawText("Watch live with GPS proof", in: CGRect(x: 60, y: 190 + CGFloat((1 - pHead) * 25), width: 960, height: 85), size: 58, weight: .heavy, color: .white, align: .center, alpha: pHead)

    drawText("Anti-scam location & server timestamp watermarks", in: CGRect(x: 60, y: 270 + CGFloat((1 - pHead) * 20), width: 960, height: 48), size: 28, weight: .medium, color: rgba(148, 163, 184), align: .center, alpha: pHead)

    // Phone mockup showing live apartment walkthrough + real LocalEyes HUD
    let pPhone = easeOutCubic(progress(t, start: 0.1, dur: 0.65))
    let phoneW: CGFloat = 660
    let phoneH: CGFloat = 1320
    let phoneX: CGFloat = (CGFloat(width) - phoneW) / 2
    let phoneY: CGFloat = 360 + CGFloat((1 - pPhone) * 100)
    let screenRect = CGRect(x: phoneX, y: phoneY, width: phoneW, height: phoneH)

    drawPhoneFrame(ctx, screenRect: screenRect, cornerRadius: 50) { sctx, srect in
        // Live handheld walkthrough motion (gentle zoom + pan)
        let walkP = t / 6.0
        let zoom = 1.06 + 0.12 * walkP
        let panX = sin(walkP * Double.pi) * 22.0
        let panY = -walkP * 28.0
        drawImageTopDown(sctx, image: apartmentImg, in: srect, aspectFill: true, scale: CGFloat(zoom), offsetX: CGFloat(panX), offsetY: CGFloat(panY))

        // Top gradient for HUD readability
        let topGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgba(0, 0, 0, 0.55).cgColor, rgba(0, 0, 0, 0.0).cgColor] as CFArray, locations: [0.0, 1.0])!
        sctx.drawLinearGradient(topGrad, start: CGPoint(x: 0, y: srect.minY), end: CGPoint(x: 0, y: srect.minY + 260), options: [])

        // Subtle diagonal anti-prerecorded watermark (exact LocalEyes CallScreen style)
        sctx.saveGState()
        sctx.translateBy(x: srect.midX, y: srect.midY)
        sctx.rotate(by: -0.45)
        drawText("LocalEyes · LIVE · LE-1042-8F3A", in: CGRect(x: -360, y: -160, width: 720, height: 60), size: 30, weight: .bold, color: rgba(255, 255, 255, 0.16), align: .center)
        drawText("ON-SITE GPS VERIFIED · 2026-12-27 UTC", in: CGRect(x: -360, y: 120, width: 720, height: 60), size: 26, weight: .bold, color: rgba(255, 255, 255, 0.14), align: .center)
        sctx.restoreGState()

        // Watermark #1: Green ON-SITE VERIFIED GPS Pill (top-left)
        let distMeters = t < 2.0 ? 14 : (t < 4.2 ? 12 : 11)
        let pulse = 0.65 + 0.35 * sin(t * 6.0)
        let gpsRect = CGRect(x: srect.minX + 24, y: srect.minY + 76, width: 326, height: 50)
        drawRoundedRect(sctx, rect: gpsRect, radius: 25, fill: colorGreen.withAlphaComponent(0.92))
        sctx.saveGState()
        sctx.setFillColor(rgba(255, 255, 255, pulse).cgColor)
        sctx.fillEllipse(in: CGRect(x: gpsRect.minX + 16, y: gpsRect.midY - 6, width: 12, height: 12))
        sctx.restoreGState()
        drawText("ON-SITE VERIFIED · \(distMeters)m", in: CGRect(x: gpsRect.minX + 36, y: gpsRect.minY + 13, width: 280, height: 30), size: 21, weight: .heavy, color: .white, align: .left)

        // Watermark #2: Server-Anchored Live Ticking UTC Timestamp (top-right)
        let sec = 8 + Int(floor(t))
        let timeStr = String(format: "LIVE  14:22:%02d UTC", sec)
        let utcRect = CGRect(x: srect.maxX - 270, y: srect.minY + 76, width: 246, height: 50)
        drawRoundedRect(sctx, rect: utcRect, radius: 25, fill: rgba(15, 23, 42, 0.72), stroke: rgba(255, 255, 255, 0.22), lineWidth: 1.5)
        drawText(timeStr, in: CGRect(x: utcRect.minX + 12, y: utcRect.minY + 13, width: 222, height: 30), size: 20, weight: .bold, color: .white, align: .center)

        // Proof Code Pill right below GPS pill
        let proofRect = CGRect(x: srect.minX + 24, y: srect.minY + 138, width: 236, height: 38)
        drawRoundedRect(sctx, rect: proofRect, radius: 19, fill: rgba(15, 23, 42, 0.62))
        drawText("PROOF · LE-1042-8F3A", in: CGRect(x: proofRect.minX + 14, y: proofRect.minY + 8, width: 210, height: 24), size: 17, weight: .semibold, color: rgba(226, 232, 240), align: .left)

        // Bottom live call controls bar
        let barY = srect.maxY - 128
        let barRect = CGRect(x: srect.midX - 180, y: barY, width: 360, height: 88)
        drawRoundedRect(sctx, rect: barRect, radius: 44, fill: rgba(15, 23, 42, 0.72), stroke: rgba(255, 255, 255, 0.16), lineWidth: 1.5)

        // Mic button
        drawRoundedRect(sctx, rect: CGRect(x: barRect.minX + 28, y: barRect.midY - 28, width: 56, height: 56), radius: 28, fill: rgba(255, 255, 255, 0.16))
        drawText("MIC", in: CGRect(x: barRect.minX + 28, y: barRect.midY - 10, width: 56, height: 22), size: 14, weight: .bold, color: .white, align: .center)

        // End call red button
        drawRoundedRect(sctx, rect: CGRect(x: barRect.midX - 34, y: barRect.midY - 34, width: 68, height: 68), radius: 34, fill: colorRed)
        drawText("END", in: CGRect(x: barRect.midX - 34, y: barRect.midY - 11, width: 68, height: 24), size: 15, weight: .heavy, color: .white, align: .center)

        // Cam button
        drawRoundedRect(sctx, rect: CGRect(x: barRect.maxX - 84, y: barRect.midY - 28, width: 56, height: 56), radius: 28, fill: rgba(255, 255, 255, 0.16))
        drawText("CAM", in: CGRect(x: barRect.maxX - 84, y: barRect.midY - 10, width: 56, height: 22), size: 14, weight: .bold, color: .white, align: .center)
    }

    // Bottom punchline callout
    let pNote = easeOutCubic(progress(t, start: 1.6, dur: 0.55))
    drawPill(ctx, text: "Impossible to fake with pre-recorded video", centerX: 540, y: 1742 + CGFloat((1 - pNote) * 24), fontSize: 28, bg: rgba(255, 255, 255, 0.12), fg: .white, padX: 32, padY: 16, alpha: pNote, dotColor: colorGreen)

    ctx.restoreGState()
}

func renderScene4(_ ctx: CGContext, t: Double, opacity: Double) {
    ctx.saveGState()
    ctx.setAlpha(CGFloat(opacity))

    ctx.setFillColor(colorCream.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    // Top Escrow Trust Card
    let p1 = easeOutCubic(progress(t, start: 0.1, dur: 0.6))
    let cardW: CGFloat = 880
    let cardH: CGFloat = 320
    let cardY: CGFloat = 330 + CGFloat((1 - p1) * 40)
    let cardRect = CGRect(x: 540 - cardW/2, y: cardY, width: cardW, height: cardH)
    drawRoundedRect(ctx, rect: cardRect, radius: 36, fill: .white, stroke: colorBorder, lineWidth: 2, shadowAlpha: 0.08, shadowBlur: 32, shadowOffsetY: 14)

    drawPill(ctx, text: "STRIPE ESCROW PROTECTED", centerX: 540, y: cardRect.minY + 42, fontSize: 24, bg: colorGreen.withAlphaComponent(0.12), fg: colorGreen, padX: 28, padY: 10, alpha: p1, dotColor: colorGreen)

    drawText("You only pay after the\nlive walkthrough.", in: CGRect(x: cardRect.minX + 40, y: cardRect.minY + 122, width: cardW - 80, height: 160), size: 54, weight: .heavy, color: colorInk, align: .center, lineSpacing: 8, alpha: p1)

    // Brand Lockup (Real App Icon + LocalEyes)
    let p2 = easeOutCubic(progress(t, start: 0.85, dur: 0.65))
    let iconSize: CGFloat = 176
    let iconY: CGFloat = 820 + CGFloat((1 - p2) * 35)
    let iconRect = CGRect(x: 540 - iconSize/2, y: iconY, width: iconSize, height: iconSize)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 32, color: NSColor(white: 0, alpha: CGFloat(0.18 * p2)).cgColor)
    let iconPath = CGPath(roundedRect: iconRect, cornerWidth: 40, cornerHeight: 40, transform: nil)
    ctx.addPath(iconPath)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(iconPath)
    ctx.clip()
    ctx.setAlpha(CGFloat(opacity * p2))
    drawImageTopDown(ctx, image: appIconImg, in: iconRect, aspectFill: true)
    ctx.restoreGState()

    drawText("LocalEyes", in: CGRect(x: 80, y: iconY + 210, width: 920, height: 95), size: 78, weight: .heavy, color: colorInk, align: .center, alpha: p2)

    drawText("Independent local eyes before you sign or wire.", in: CGRect(x: 100, y: iconY + 312, width: 880, height: 80), size: 34, weight: .medium, color: colorInkSec, align: .center, alpha: p2)

    // Engagement CTA Pill
    let p3 = easeOutCubic(progress(t, start: 1.6, dur: 0.6))
    let ctaY: CGFloat = 1480 + CGFloat((1 - p3) * 28)
    drawPill(ctx, text: "Would you use this? Comment your city ↓", centerX: 540, y: ctaY, fontSize: 32, bg: colorCobalt, fg: .white, padX: 40, padY: 22, alpha: p3)

    ctx.restoreGState()
}

// MARK: - AVAssetWriter Setup
let outURL = URL(fileURLWithPath: outputPath)
let writer = try AVAssetWriter(outputURL: outURL, fileType: .mp4)

let videoSettings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 8_000_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
    ]
]

let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
writerInput.expectsMediaDataInRealTime = false

let pixelBufferAttrs: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
    kCVPixelBufferCGImageCompatibilityKey as String: true,
    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
]

let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: writerInput, sourcePixelBufferAttributes: pixelBufferAttrs)
writer.add(writerInput)
writer.startWriting()
writer.startSession(atSourceTime: .zero)

let colorSpace = CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
let previewFrames: Set<Int> = [75, 195, 360, 540] // 2.5s, 6.5s, 12.0s, 18.0s

print("Rendering \(totalFrames) frames (\(durationSeconds)s @ \(fps)fps)...")

for frameIdx in 0..<totalFrames {
    autoreleasepool {
        while !writerInput.isReadyForMoreMediaData {
            usleep(2000)
        }

        var pbOut: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool else { fatalError("No pixelBufferPool") }
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOut)
        guard let pb = pbOut else { fatalError("Failed to create pixel buffer") }

        CVPixelBufferLockBaseAddress(pb, [])
        let baseAddr = CVPixelBufferGetBaseAddress(pb)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)

        let ctx = CGContext(data: baseAddr, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo)!

        // Flip to top-down coordinates for clean UI layout
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx

        let time = Double(frameIdx) / Double(fps)
        let fadeDur = 0.35

        // Scene 1: 0.0 -> 4.0
        if time < 4.0 {
            let alpha = time > (4.0 - fadeDur) ? 1.0 - (time - (4.0 - fadeDur)) / fadeDur : 1.0
            renderScene1(ctx, t: time, opacity: clamp(alpha))
        }
        // Scene 2: 3.65 -> 9.0
        if time >= (4.0 - fadeDur) && time < 9.0 {
            let localT = max(0, time - 4.0)
            let fadeIn = clamp((time - (4.0 - fadeDur)) / fadeDur)
            let fadeOut = time > (9.0 - fadeDur) ? 1.0 - (time - (9.0 - fadeDur)) / fadeDur : 1.0
            renderScene2(ctx, t: localT, opacity: min(fadeIn, clamp(fadeOut)))
        }
        // Scene 3: 8.65 -> 15.0
        if time >= (9.0 - fadeDur) && time < 15.0 {
            let localT = max(0, time - 9.0)
            let fadeIn = clamp((time - (9.0 - fadeDur)) / fadeDur)
            let fadeOut = time > (15.0 - fadeDur) ? 1.0 - (time - (15.0 - fadeDur)) / fadeDur : 1.0
            renderScene3(ctx, t: localT, opacity: min(fadeIn, clamp(fadeOut)))
        }
        // Scene 4: 14.65 -> 20.0
        if time >= (15.0 - fadeDur) {
            let localT = max(0, time - 15.0)
            let fadeIn = clamp((time - (15.0 - fadeDur)) / fadeDur)
            renderScene4(ctx, t: localT, opacity: fadeIn)
        }

        NSGraphicsContext.restoreGraphicsState()

        if previewFrames.contains(frameIdx), let cgImg = ctx.makeImage() {
            let rep = NSBitmapImageRep(cgImage: cgImg)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(previewDir)/frame_\(frameIdx).png"))
            }
        }

        CVPixelBufferUnlockBaseAddress(pb, [])

        let pts = CMTime(value: CMTimeValue(frameIdx), timescale: fps)
        adaptor.append(pb, withPresentationTime: pts)
    }
}

writerInput.markAsFinished()
let sem = DispatchSemaphore(value: 0)
writer.finishWriting {
    sem.signal()
}
sem.wait()

if writer.status == .completed {
    print("SUCCESS: \(outputPath)")
} else {
    fatalError("Writer failed: \(String(describing: writer.error))")
}
