import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 5 else {
    fputs("Usage: generate-dmg-assets.swift <version> <brandDir> <backgroundOutPath> <readmeOutPath>\n", stderr)
    exit(1)
}

let version = CommandLine.arguments[1]
let brandDir = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let backgroundOutURL = URL(fileURLWithPath: CommandLine.arguments[3])
let readmeOutURL = URL(fileURLWithPath: CommandLine.arguments[4])

let canvasWidth: CGFloat = 720
let canvasHeight: CGFloat = 480
let scale: CGFloat = 2

func flippedRect(_ x: CGFloat, _ yTop: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
    NSRect(x: x, y: canvasHeight - yTop - height, width: width, height: height)
}

func color(_ hex: UInt32, alpha: CGFloat = 1.0) -> NSColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func makeRetinaBitmap(widthPt: CGFloat, heightPt: CGFloat, scale: CGFloat) -> NSBitmapImageRep {
    let pxW = Int(widthPt * scale)
    let pxH = Int(heightPt * scale)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: widthPt, height: heightPt)
    return rep
}

func drawCenteredText(
    _ text: String,
    centerX: CGFloat,
    yTop: CGFloat,
    font: NSFont,
    color textColor: NSColor,
    tracking: CGFloat = 0
) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: textColor,
        .kern: tracking
    ]
    let attr = NSAttributedString(string: text, attributes: attrs)
    let size = attr.size()
    let origin = NSPoint(x: centerX - size.width / 2.0, y: canvasHeight - yTop - size.height)
    attr.draw(at: origin)
}

func drawPill(
    _ text: String,
    centerX: CGFloat,
    yTop: CGFloat,
    height: CGFloat,
    horizontalPadding: CGFloat,
    font: NSFont,
    textColor: NSColor,
    fillColor: NSColor,
    strokeColor: NSColor? = nil,
    tracking: CGFloat = 0.8
) -> NSRect {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: textColor,
        .kern: tracking
    ]
    let attr = NSAttributedString(string: text, attributes: attrs)
    let textSize = attr.size()
    let pillWidth = textSize.width + horizontalPadding * 2.0
    let rect = flippedRect(centerX - pillWidth / 2.0, yTop, pillWidth, height)
    let path = NSBezierPath(roundedRect: rect, xRadius: height / 2.0, yRadius: height / 2.0)
    fillColor.setFill()
    path.fill()
    if let strokeColor {
        strokeColor.setStroke()
        path.lineWidth = 1.0
        path.stroke()
    }
    let textOrigin = NSPoint(
        x: rect.midX - textSize.width / 2.0,
        y: rect.midY - textSize.height / 2.0 - 0.5
    )
    attr.draw(at: textOrigin)
    return rect
}

// MARK: - 1. Generate Retina DMG Background Image

func renderBackground() -> NSImage {
    let rep = makeRetinaBitmap(widthPt: canvasWidth, heightPt: canvasHeight, scale: scale)
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.interpolationQuality = .high

    // Warm Ivory (#F5F3EF) Monochrome Brand Kit canvas so Obsidian app icon & Finder labels pop crisply
    color(0xF5F3EF).setFill()
    NSRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight).fill()

    if let radial = NSGradient(colors: [
        color(0xFAF8F5, alpha: 1.0),
        color(0xF5F3EF, alpha: 0.96),
        color(0xEAE6DE, alpha: 1.0)
    ]) {
        radial.draw(
            fromCenter: NSPoint(x: canvasWidth / 2.0, y: canvasHeight * 0.62),
            radius: 0,
            toCenter: NSPoint(x: canvasWidth / 2.0, y: canvasHeight * 0.50),
            radius: 500,
            options: [.drawsAfterEndingLocation]
        )
    }

    // Subtle micro-grid dot texture for editorial craft
    color(0x141414, alpha: 0.045).setFill()
    var gx: CGFloat = 24
    while gx < canvasWidth - 16 {
        var gy: CGFloat = 20
        while gy < canvasHeight - 16 {
            NSBezierPath(ovalIn: flippedRect(gx, gy, 1.5, 1.5)).fill()
            gy += 24
        }
        gx += 24
    }

    // Header: Obsidian Brand Logo + Version subtitle
    let logoURL = brandDir.appendingPathComponent("Logo-Obsidian.png")
    if let logoImage = NSImage(contentsOf: logoURL) {
        let aspect = logoImage.size.width / max(1, logoImage.size.height)
        let logoH: CGFloat = 28
        let logoW = logoH * aspect
        let logoRect = flippedRect((canvasWidth - logoW) / 2.0, 22, logoW, logoH)
        logoImage.draw(in: logoRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    } else {
        drawCenteredText(
            "Daymark",
            centerX: canvasWidth / 2.0,
            yTop: 22,
            font: NSFont.systemFont(ofSize: 22, weight: .semibold),
            color: color(0x141414)
        )
    }

    drawCenteredText(
        "Version \(version)   ·   Drag to Applications, then read the guide below",
        centerX: canvasWidth / 2.0,
        yTop: 58,
        font: NSFont.systemFont(ofSize: 12, weight: .regular),
        color: color(0x525252)
    )

    // Left & Right Icon Pedestals (140pt wide so center arrow badge has generous margins)
    let pedestalWidth: CGFloat = 140
    let pedestalHeight: CGFloat = 142
    let leftPedestal = flippedRect(195 - pedestalWidth / 2.0, 102, pedestalWidth, pedestalHeight)
    let rightPedestal = flippedRect(525 - pedestalWidth / 2.0, 102, pedestalWidth, pedestalHeight)

    for (index, rect) in [leftPedestal, rightPedestal].enumerated() {
        let path = NSBezierPath(roundedRect: rect, xRadius: 18, yRadius: 18)
        color(0x141414, alpha: index == 0 ? 0.035 : 0.05).setFill()
        path.fill()
        color(0x141414, alpha: index == 0 ? 0.14 : 0.28).setStroke()
        path.lineWidth = 1.25
        if index == 1 {
            let dash: [CGFloat] = [5, 4]
            path.setLineDash(dash, count: 2, phase: 0)
        }
        path.stroke()
    }

    // Step 1 Badge + Sleek Obsidian Drag Arrow between pedestals
    _ = drawPill(
        "STEP 1 · DRAG TO INSTALL",
        centerX: 360,
        yTop: 132,
        height: 22,
        horizontalPadding: 11,
        font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
        textColor: color(0xF5F3EF),
        fillColor: color(0x141414),
        strokeColor: nil,
        tracking: 0.9
    )

    let arrowYTop: CGFloat = 178
    let arrowY = canvasHeight - arrowYTop
    let arrowStartX: CGFloat = 304
    let arrowEndX: CGFloat = 416

    let linePath = NSBezierPath()
    linePath.move(to: NSPoint(x: arrowStartX, y: arrowY))
    linePath.line(to: NSPoint(x: arrowEndX - 10, y: arrowY))
    linePath.lineWidth = 2.4
    linePath.lineCapStyle = .round
    color(0x141414, alpha: 0.90).setStroke()
    linePath.stroke()

    let headPath = NSBezierPath()
    headPath.move(to: NSPoint(x: arrowEndX - 12, y: arrowY + 7.5))
    headPath.line(to: NSPoint(x: arrowEndX, y: arrowY))
    headPath.line(to: NSPoint(x: arrowEndX - 12, y: arrowY - 7.5))
    headPath.lineWidth = 2.4
    headPath.lineCapStyle = .round
    headPath.lineJoinStyle = .round
    color(0x141414, alpha: 0.90).setStroke()
    headPath.stroke()

    drawCenteredText(
        "Drop onto Applications",
        centerX: 360,
        yTop: 196,
        font: NSFont.systemFont(ofSize: 11, weight: .medium),
        color: color(0x525252)
    )

    // Highlighted Step 2 Card (Bottom section: yTop 266 .. 454)
    let cardRect = flippedRect(54, 266, canvasWidth - 108, 188)
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 16, yRadius: 16)
    color(0xFFFBF2, alpha: 0.98).setFill()
    cardPath.fill()

    // Crisp amber highlight border around the Read Me box so nobody skips it
    color(0xD97706, alpha: 0.72).setStroke()
    cardPath.lineWidth = 1.6
    cardPath.stroke()

    // Soft warm amber top wash inside card
    if let topGlow = NSGradient(colors: [
        color(0xF59E0B, alpha: 0.16),
        color(0xF59E0B, alpha: 0.0)
    ]) {
        NSGraphicsContext.saveGraphicsState()
        cardPath.addClip()
        topGlow.draw(
            in: flippedRect(54, 266, canvasWidth - 108, 62),
            angle: -90
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    // Header pill centered at top of the Step 2 box
    _ = drawPill(
        "STEP 2 · READ BEFORE FIRST LAUNCH",
        centerX: 360,
        yTop: 278,
        height: 22,
        horizontalPadding: 12,
        font: NSFont.systemFont(ofSize: 10, weight: .bold),
        textColor: color(0xFFFFFF),
        fillColor: color(0xD97706),
        strokeColor: nil,
        tracking: 0.8
    )

    // Soft spotlight behind centered Read Me icon at (360, 360)
    if let iconSpot = NSGradient(colors: [
        color(0xF59E0B, alpha: 0.24),
        color(0xF59E0B, alpha: 0.0)
    ]) {
        iconSpot.draw(
            fromCenter: NSPoint(x: 360, y: canvasHeight - 360),
            radius: 0,
            toCenter: NSPoint(x: 360, y: canvasHeight - 360),
            radius: 76,
            options: []
        )
    }

    // Left callout inside Step 2 box
    let leftGuideParagraph = NSMutableParagraphStyle()
    leftGuideParagraph.alignment = .right
    leftGuideParagraph.lineSpacing = 3
    let leftGuide = NSAttributedString(
        string: "Double-click this file for\nthe interactive guide +\n1-click Terminal fix",
        attributes: [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: color(0x141414),
            .paragraphStyle: leftGuideParagraph
        ]
    )
    let leftSize = leftGuide.size()
    leftGuide.draw(at: NSPoint(x: 270 - leftSize.width, y: canvasHeight - 336 - leftSize.height))

    let pArrowY = canvasHeight - 360
    let pPath = NSBezierPath()
    pPath.move(to: NSPoint(x: 280, y: pArrowY))
    pPath.line(to: NSPoint(x: 298, y: pArrowY))
    pPath.move(to: NSPoint(x: 292, y: pArrowY + 4.5))
    pPath.line(to: NSPoint(x: 298, y: pArrowY))
    pPath.line(to: NSPoint(x: 292, y: pArrowY - 4.5))
    pPath.lineWidth = 1.8
    pPath.lineCapStyle = .round
    pPath.lineJoinStyle = .round
    color(0xD97706).setStroke()
    pPath.stroke()

    // Right callout inside Step 2 box
    let rightGuideParagraph = NSMutableParagraphStyle()
    rightGuideParagraph.alignment = .left
    rightGuideParagraph.lineSpacing = 3
    let rightGuide = NSAttributedString(
        string: "Opens in your browser\nwith a Copy button and\nOpen Anyway steps",
        attributes: [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: color(0x525252),
            .paragraphStyle: rightGuideParagraph
        ]
    )
    let rightSize = rightGuide.size()
    rightGuide.draw(at: NSPoint(x: 446, y: canvasHeight - 336 - rightSize.height))

    NSGraphicsContext.restoreGraphicsState()
    let img = NSImage(size: NSSize(width: canvasWidth, height: canvasHeight))
    img.addRepresentation(rep)
    return img
}

// MARK: - 2. Generate High-Contrast Custom README File Icon

func renderReadmeIcon() -> NSImage {
    let iconSize: CGFloat = 512
    let rep = makeRetinaBitmap(widthPt: iconSize, heightPt: iconSize, scale: 1)
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx

    let docRect = NSRect(x: 78, y: 36, width: 356, height: 440)
    let foldSize: CGFloat = 76
    let radius: CGFloat = 28

    // Soft drop shadow
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
    shadow.shadowBlurRadius = 18
    shadow.shadowOffset = NSSize(width: 0, height: -8)
    shadow.set()

    // Document silhouette with folded top-right corner
    let docPath = NSBezierPath()
    docPath.move(to: NSPoint(x: docRect.minX + radius, y: docRect.minY))
    docPath.line(to: NSPoint(x: docRect.maxX - radius, y: docRect.minY))
    docPath.curve(
        to: NSPoint(x: docRect.maxX, y: docRect.minY + radius),
        controlPoint1: NSPoint(x: docRect.maxX, y: docRect.minY),
        controlPoint2: NSPoint(x: docRect.maxX, y: docRect.minY)
    )
    docPath.line(to: NSPoint(x: docRect.maxX, y: docRect.maxY - foldSize))
    docPath.line(to: NSPoint(x: docRect.maxX - foldSize, y: docRect.maxY))
    docPath.line(to: NSPoint(x: docRect.minX + radius, y: docRect.maxY))
    docPath.curve(
        to: NSPoint(x: docRect.minX, y: docRect.maxY - radius),
        controlPoint1: NSPoint(x: docRect.minX, y: docRect.maxY),
        controlPoint2: NSPoint(x: docRect.minX, y: docRect.maxY)
    )
    docPath.line(to: NSPoint(x: docRect.minX, y: docRect.minY + radius))
    docPath.curve(
        to: NSPoint(x: docRect.minX + radius, y: docRect.minY),
        controlPoint1: NSPoint(x: docRect.minX, y: docRect.minY),
        controlPoint2: NSPoint(x: docRect.minX, y: docRect.minY)
    )
    docPath.close()

    color(0xFFFFFF).setFill()
    docPath.fill()

    NSShadow().set()

    color(0x141414, alpha: 0.16).setStroke()
    docPath.lineWidth = 3.0
    docPath.stroke()

    // Corner fold triangle
    let foldPath = NSBezierPath()
    foldPath.move(to: NSPoint(x: docRect.maxX - foldSize, y: docRect.maxY))
    foldPath.line(to: NSPoint(x: docRect.maxX - foldSize, y: docRect.maxY - foldSize))
    foldPath.line(to: NSPoint(x: docRect.maxX, y: docRect.maxY - foldSize))
    foldPath.close()
    color(0xD8D4CC).setFill()
    foldPath.fill()

    // Warm Amber highlight banner at top of document
    let bannerRect = NSRect(x: docRect.minX + 26, y: docRect.maxY - 122, width: docRect.width - 96, height: 52)
    let bannerPath = NSBezierPath(roundedRect: bannerRect, xRadius: 12, yRadius: 12)
    color(0xF59E0B).setFill()
    bannerPath.fill()

    let badgeAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 24, weight: .heavy),
        .foregroundColor: color(0x141414),
        .kern: 1.5
    ]
    let badgeText = NSAttributedString(string: "OPEN ME", attributes: badgeAttrs)
    let badgeSize = badgeText.size()
    badgeText.draw(at: NSPoint(
        x: bannerRect.midX - badgeSize.width / 2.0,
        y: bannerRect.midY - badgeSize.height / 2.0 - 1
    ))

    // Title + 3 crisp checklist rows inside the icon
    let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 28, weight: .bold),
        .foregroundColor: color(0x141414)
    ]
    let titleText = NSAttributedString(string: "Setup Guide", attributes: titleAttrs)
    titleText.draw(at: NSPoint(x: docRect.minX + 30, y: docRect.maxY - 178))

    for row in 0..<3 {
        let y = docRect.maxY - 236 - CGFloat(row * 56)
        let bulletRect = NSRect(x: docRect.minX + 32, y: y, width: 28, height: 28)
        let bulletPath = NSBezierPath(ovalIn: bulletRect)
        color(0x141414).setFill()
        bulletPath.fill()

        let numAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 17, weight: .bold),
            .foregroundColor: color(0xF5F3EF)
        ]
        let num = NSAttributedString(string: "\(row + 1)", attributes: numAttrs)
        let nSize = num.size()
        num.draw(at: NSPoint(
            x: bulletRect.midX - nSize.width / 2.0,
            y: bulletRect.midY - nSize.height / 2.0
        ))

        let lineWidth: CGFloat = row == 1 ? 210 : (row == 2 ? 175 : 225)
        let lineRect = NSRect(x: docRect.minX + 76, y: y + 8, width: lineWidth, height: 12)
        let line = NSBezierPath(roundedRect: lineRect, xRadius: 6, yRadius: 6)
        color(0x303030, alpha: 0.72).setFill()
        line.fill()
    }

    // Bottom footer bar inside document icon
    let footAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 18, weight: .semibold),
        .foregroundColor: color(0x737373)
    ]
    let footText = NSAttributedString(string: "Daymark v\(version)", attributes: footAttrs)
    footText.draw(at: NSPoint(x: docRect.minX + 30, y: docRect.minY + 26))

    NSGraphicsContext.restoreGraphicsState()
    let img = NSImage(size: NSSize(width: iconSize, height: iconSize))
    img.addRepresentation(rep)
    return img
}

// MARK: - 3. Build Interactive Setup Guide (OPEN ME FIRST.html)

func buildInteractiveHTMLGuide() -> Data {
    let commandText = "xattr -cr /Applications/Daymark.app && open /Applications/Daymark.app"
    let html = """
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="UTF-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1.0" />
      <title>Daymark \(version) — Setup Guide</title>
      <style>
        :root {
          --bg: #F5F3EF;
          --surface: #FFFFFF;
          --surface-soft: #EFECE6;
          --ink: #141414;
          --ink-secondary: #525252;
          --border: rgba(20, 20, 20, 0.12);
          --accent: #D97706;
          --accent-soft: rgba(217, 119, 6, 0.11);
          --accent-border: rgba(217, 119, 6, 0.42);
          --code-bg: #141414;
          --code-ink: #F5F3EF;
          --btn-bg: #F5F3EF;
          --btn-ink: #141414;
          --btn-done-bg: #16A34A;
          --btn-done-ink: #FFFFFF;
        }
        @media (prefers-color-scheme: dark) {
          :root {
            --bg: #141414;
            --surface: #1D1D1D;
            --surface-soft: #262626;
            --ink: #F5F3EF;
            --ink-secondary: #A3A3A3;
            --border: rgba(245, 243, 239, 0.14);
            --accent: #F59E0B;
            --accent-soft: rgba(245, 158, 11, 0.12);
            --accent-border: rgba(245, 158, 11, 0.42);
            --code-bg: #0D0D0D;
            --code-ink: #F5F3EF;
            --btn-bg: #F5F3EF;
            --btn-ink: #141414;
          }
        }
        * { box-sizing: border-box; margin: 0; padding: 0; }
        body {
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Inter", sans-serif;
          background: var(--bg);
          color: var(--ink);
          line-height: 1.55;
          padding: 40px 20px 64px;
        }
        .container {
          max-width: 680px;
          margin: 0 auto;
        }
        .header {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 16px;
          margin-bottom: 24px;
        }
        .brand {
          display: flex;
          align-items: center;
          gap: 12px;
        }
        .logo-mark {
          width: 34px;
          height: 34px;
          border-radius: 9px;
          background: var(--ink);
          color: var(--bg);
          display: grid;
          place-items: center;
          flex-shrink: 0;
        }
        h1 {
          font-size: 22px;
          font-weight: 700;
          letter-spacing: -0.02em;
        }
        .subtitle {
          font-size: 13px;
          color: var(--ink-secondary);
          margin-top: 2px;
        }
        .badge {
          font-size: 11px;
          font-weight: 700;
          letter-spacing: 0.06em;
          text-transform: uppercase;
          padding: 5px 10px;
          border-radius: 999px;
          background: var(--accent-soft);
          color: var(--accent);
          border: 1px solid var(--accent-border);
          white-space: nowrap;
        }
        .card {
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: 16px;
          padding: 20px 22px;
          margin-bottom: 16px;
        }
        .card.highlight {
          border-color: var(--accent-border);
          box-shadow: 0 8px 28px rgba(0, 0, 0, 0.05);
        }
        .step-row {
          display: flex;
          align-items: center;
          gap: 10px;
          margin-bottom: 10px;
        }
        .step-num {
          width: 24px;
          height: 24px;
          border-radius: 999px;
          background: var(--ink);
          color: var(--bg);
          font-size: 12px;
          font-weight: 700;
          display: inline-grid;
          place-items: center;
          font-variant-numeric: tabular-nums;
          flex-shrink: 0;
        }
        .step-num.amber {
          background: var(--accent);
          color: #141414;
        }
        h2 {
          font-size: 16px;
          font-weight: 650;
          letter-spacing: -0.01em;
        }
        p, li {
          font-size: 14px;
          color: var(--ink-secondary);
        }
        strong { color: var(--ink); font-weight: 600; }
        .command-box {
          margin: 14px 0 12px;
          background: var(--code-bg);
          color: var(--code-ink);
          border-radius: 12px;
          padding: 14px 16px;
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 14px;
          flex-wrap: wrap;
          border: 1px solid rgba(255,255,255,0.1);
        }
        code {
          font-family: ui-monospace, "SF Mono", Menlo, monospace;
          font-size: 12.5px;
          line-height: 1.45;
          word-break: break-all;
          user-select: all;
        }
        .copy-btn {
          appearance: none;
          border: none;
          background: var(--btn-bg);
          color: var(--btn-ink);
          font-size: 13px;
          font-weight: 600;
          padding: 9px 15px;
          border-radius: 9px;
          cursor: pointer;
          transition: transform 0.12s ease, opacity 0.15s ease, background 0.2s ease;
          white-space: nowrap;
        }
        .copy-btn:hover { opacity: 0.92; }
        .copy-btn:active { transform: scale(0.97); }
        .copy-btn.copied {
          background: var(--btn-done-bg);
          color: var(--btn-done-ink);
        }
        .shortcut-strip {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(175px, 1fr));
          gap: 10px;
          margin-top: 12px;
        }
        .mini-step {
          background: var(--surface-soft);
          border-radius: 10px;
          padding: 10px 12px;
          font-size: 12.5px;
          color: var(--ink-secondary);
        }
        kbd {
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
          font-size: 11.5px;
          font-weight: 600;
          color: var(--ink);
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: 5px;
          padding: 1px 6px;
        }
        ol {
          margin: 10px 0 0 20px;
          display: grid;
          gap: 6px;
        }
        .divider {
          height: 1px;
          background: var(--border);
          margin: 18px 0;
        }
        .footer {
          text-align: center;
          font-size: 12.5px;
          color: var(--ink-secondary);
          margin-top: 22px;
        }
      </style>
    </head>
    <body>
      <main class="container">
        <header class="header">
          <div class="brand">
            <div class="logo-mark" aria-hidden="true">
              <svg width="20" height="20" viewBox="0 0 24 24" fill="none">
                <circle cx="12" cy="4.8" r="2.1" fill="currentColor"/>
                <circle cx="17.1" cy="6.9" r="1.8" stroke="currentColor" stroke-width="1.6"/>
                <circle cx="19.2" cy="12" r="2.1" fill="currentColor"/>
                <circle cx="17.1" cy="17.1" r="2.1" fill="currentColor"/>
                <circle cx="12" cy="19.2" r="2.1" fill="currentColor"/>
                <circle cx="6.9" cy="17.1" r="2.1" fill="currentColor"/>
                <circle cx="4.8" cy="12" r="2.1" fill="currentColor"/>
                <circle cx="6.9" cy="6.9" r="2.1" fill="currentColor"/>
              </svg>
            </div>
            <div>
              <h1>Install Daymark \(version)</h1>
              <p class="subtitle">Requires macOS 14.0 (Sonoma) or newer · 100% offline</p>
            </div>
          </div>
          <span class="badge">One-Time Setup</span>
        </header>

        <section class="card">
          <div class="step-row">
            <span class="step-num">1</span>
            <h2>Move Daymark into Applications first</h2>
          </div>
          <p>
            In the installer window, drag <strong>Daymark</strong> onto the <strong>Applications</strong> folder.
            Do not launch Daymark directly from the disk image window, or Launch at Login and permissions won't stick.
          </p>
        </section>

        <section class="card highlight">
          <div class="step-row">
            <span class="step-num amber">2</span>
            <h2>10-Second First Launch Fix (Recommended)</h2>
          </div>
          <p>
            Because Daymark is currently distributed directly without a paid Apple Developer ID certificate, macOS may block it on first open (or skip showing <em>Open Anyway</em>).
            Click <strong>Copy Command</strong> below to unlock and launch it cleanly in one paste:
          </p>

          <div class="command-box">
            <code id="fix-command">\(commandText)</code>
            <button class="copy-btn" id="copy-btn" type="button">Copy Command</button>
          </div>

          <div class="shortcut-strip">
            <div class="mini-step">
              <strong>1. Open Terminal</strong><br/>
              Press <kbd>⌘ Space</kbd>, type <strong>Terminal</strong>, press <kbd>Return</kbd>
            </div>
            <div class="mini-step">
              <strong>2. Paste &amp; Run</strong><br/>
              Press <kbd>⌘ V</kbd>, then press <kbd>Return</kbd>
            </div>
            <div class="mini-step">
              <strong>3. Done forever</strong><br/>
              Daymark opens right away — never needed again
            </div>
          </div>

          <div class="divider"></div>

          <p><strong>Prefer System Settings instead of Terminal?</strong></p>
          <ol>
            <li>Open <strong>Applications</strong> and double-click <strong>Daymark</strong>.</li>
            <li>When macOS shows a security popup, click <strong>Done</strong> (or <strong>OK</strong>).</li>
            <li>Open <strong>System Settings</strong> &rarr; <strong>Privacy &amp; Security</strong>, scroll down to <strong>Security</strong>, and click <strong>Open Anyway</strong>.</li>
          </ol>
        </section>

        <section class="card">
          <div class="step-row">
            <span class="step-num">3</span>
            <h2>Find Daymark in Your Top-Right Menu Bar</h2>
          </div>
          <p>
            Once running, look for the <strong>Daymark dot-ring icon</strong> in the top-right menu bar next to Wi-Fi and your clock.
            Click it anytime to check off habits, manage Apple Reminders &amp; Calendar, run a Focus timer, or open Settings to change wallpapers.
          </p>
        </section>

        <p class="footer">
          100% private &amp; local — your habits, check-ins, and wallpapers stay on your Mac.
        </p>
      </main>

      <script>
        (function () {
          const btn = document.getElementById("copy-btn");
          const cmd = document.getElementById("fix-command").textContent.trim();

          function showCopied() {
            btn.textContent = "Copied! Paste in Terminal";
            btn.classList.add("copied");
            setTimeout(() => {
              btn.textContent = "Copy Command";
              btn.classList.remove("copied");
            }, 2600);
          }

          function fallbackCopy(text) {
            const area = document.createElement("textarea");
            area.value = text;
            area.setAttribute("readonly", "");
            area.style.position = "fixed";
            area.style.opacity = "0";
            document.body.appendChild(area);
            area.select();
            try {
              document.execCommand("copy");
              showCopied();
            } finally {
              document.body.removeChild(area);
            }
          }

          btn.addEventListener("click", () => {
            if (navigator.clipboard && navigator.clipboard.writeText) {
              navigator.clipboard.writeText(cmd).then(showCopied).catch(() => fallbackCopy(cmd));
            } else {
              fallbackCopy(cmd);
            }
          });
        })();
      </script>
    </body>
    </html>
    """
    return Data(html.utf8)
}

// MARK: - Write Outputs

let fileManager = FileManager.default
try fileManager.createDirectory(at: backgroundOutURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try fileManager.createDirectory(at: readmeOutURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let bgImage = renderBackground()
guard let bgRep = bgImage.representations.compactMap({ $0 as? NSBitmapImageRep }).first,
      let bgPNG = bgRep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode background PNG\n", stderr)
    exit(1)
}
try bgPNG.write(to: backgroundOutURL)

let htmlData = buildInteractiveHTMLGuide()
try htmlData.write(to: readmeOutURL)

let readmeIcon = renderReadmeIcon()
NSWorkspace.shared.setIcon(readmeIcon, forFile: readmeOutURL.path, options: [])
