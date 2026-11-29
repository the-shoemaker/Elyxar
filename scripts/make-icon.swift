// Generates Elyxar's brand assets from exact geometry:
//   assets/icon.svg       app icon (1024 grid, macOS squircle area 824pt)
//   assets/mark.svg       monochrome mark (microphone + lyric line), no background
//   assets/wordmark.svg   "Elyxar" as real glyph outlines ("Ely" lit, "xar" still to be sung)
//   assets/logo.svg       mark above wordmark on black
//   Resources/AppIcon.icns
// Run from the repo root: `swift scripts/make-icon.swift`
import AppKit
import CoreText

let fm = FileManager.default
try? fm.createDirectory(atPath: "assets", withIntermediateDirectories: true)

func f(_ v: Double) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".00", with: "") }

// MARK: Mark geometry (in 1024 space)

// Microphone drawn upright around the head centre, then rotated 40° clockwise.
let headCenter = (x: 596.0, y: 314.0)
let angle = 40.0 * .pi / 180
let headR = 112.0

func place(_ x: Double, _ y: Double) -> (Double, Double) {
    (headCenter.x + x * cos(angle) - y * sin(angle), headCenter.y + x * sin(angle) + y * cos(angle))
}

// Local (upright) shapes: head circle at origin; collar; tapered handle with a rounded end.
let collar = (top: 124.0, bottom: 156.0, half: 84.0)
let handle = (top: 168.0, bottom: 430.0, topHalf: 70.0, bottomHalf: 40.0)
let handleEnd = place(0, handle.bottom - 6) // starts under the handle, so the join is seamless
let cableDir = (x: -sin(angle), y: cos(angle)) // continues the handle axis

let lineY = 776.0
let lineStart = 300.0, lineSplit = 566.0, lineEnd = 800.0
let stroke = 36.0

let micGroup = """
<g transform="translate(\(f(headCenter.x)) \(f(headCenter.y))) rotate(40)">
  <circle cx="0" cy="0" r="\(f(headR))"/>
  <rect x="\(f(-collar.half))" y="\(f(collar.top))" width="\(f(collar.half * 2))" height="\(f(collar.bottom - collar.top))" rx="\(f((collar.bottom - collar.top) / 2))"/>
  <path d="M\(f(-handle.topHalf)) \(f(handle.top)) H\(f(handle.topHalf)) L\(f(handle.bottomHalf)) \(f(handle.bottom)) A\(f(handle.bottomHalf)) \(f(handle.bottomHalf)) 0 0 1 \(f(-handle.bottomHalf)) \(f(handle.bottom)) Z"/>
</g>
"""

// Grille band: a dark chord across the lower head (drawn on top, clipped to the head).
let grille = """
<clipPath id="head"><circle cx="\(f(headCenter.x))" cy="\(f(headCenter.y))" r="\(f(headR))"/></clipPath>
"""
let grilleBand: (String) -> String = { color in
    let a = place(-headR, 58), b = place(headR, 58)
    return "<line x1=\"\(f(a.0))\" y1=\"\(f(a.1))\" x2=\"\(f(b.0))\" y2=\"\(f(b.1))\" stroke=\"\(color)\" stroke-width=\"16\" clip-path=\"url(#head)\"/>"
}

// Cable: leaves the handle along its axis, swoops down and becomes the lyric line.
let c1 = (handleEnd.0 + cableDir.x * 86, handleEnd.1 + cableDir.y * 86)
let c2 = (lineStart - 34, lineY)
let cableLit = "M\(f(handleEnd.0)) \(f(handleEnd.1)) C\(f(c1.0)) \(f(c1.1)) \(f(c2.0)) \(f(c2.1)) \(f(lineStart + 40)) \(f(lineY)) H\(f(lineSplit))"

func markBody(lit: String, dim: String, cutout: String) -> String {
    // Unsung line first, then the sung cable on top (its round end reads as the progress head).
    """
    <path d="M\(f(lineStart + 40)) \(f(lineY)) H\(f(lineEnd))" fill="none" stroke="\(dim)" stroke-width="\(f(stroke))" stroke-linecap="round"/>
    <path d="\(cableLit)" fill="none" stroke="\(lit)" stroke-width="\(f(stroke))" stroke-linecap="round" stroke-linejoin="round"/>
    <g fill="\(lit)">\(micGroup)</g>
    \(grilleBand(cutout))
    """
}

// MARK: icon.svg

let iconSVG = """
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#222224"/>
      <stop offset="1" stop-color="#050505"/>
    </linearGradient>
    \(grille)
  </defs>
  <rect x="100" y="100" width="824" height="824" rx="185" fill="url(#bg)"/>
  <rect x="101.5" y="101.5" width="821" height="821" rx="183.5" fill="none" stroke="#ffffff" stroke-opacity="0.09" stroke-width="3"/>
  \(markBody(lit: "#ffffff", dim: "#4a4a4c", cutout: "#141415"))
</svg>
"""

// MARK: mark.svg (transparent background, cropped)

let markSVG = """
<svg xmlns="http://www.w3.org/2000/svg" width="640" height="640" viewBox="232 136 640 680">
  <defs>\(grille)</defs>
  \(markBody(lit: "#ffffff", dim: "#5a5a5c", cutout: "#000000"))
</svg>
"""

// MARK: wordmark.svg from real glyph outlines

func glyphPath(_ text: String, fontName: String, size: CGFloat) -> (path: CGPath, width: CGFloat, ascent: CGFloat) {
    let font = CTFontCreateWithName(fontName as CFString, size, nil)
    let attributed = NSAttributedString(string: text, attributes: [.font: font, .kern: -size * 0.01])
    let line = CTLineCreateWithAttributedString(attributed)
    let path = CGMutablePath()
    for run in (CTLineGetGlyphRuns(line) as! [CTRun]) {
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
        let runFont = (CTRunGetAttributes(run) as! [CFString: Any])[kCTFontAttributeName] as! CTFont
        for i in 0..<count {
            if let g = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) {
                path.addPath(g, transform: CGAffineTransform(translationX: positions[i].x, y: positions[i].y))
            }
        }
    }
    return (path, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)), CTFontGetAscent(font))
}

func svgPath(_ path: CGPath, flipY baseline: CGFloat, dx: CGFloat = 0) -> String {
    var d = ""
    path.applyWithBlock { pointer in
        let e = pointer.pointee
        let p = e.points
        func pt(_ q: CGPoint) -> String { "\(f(Double(q.x + dx))) \(f(Double(baseline - q.y)))" }
        switch e.type {
        case .moveToPoint: d += "M\(pt(p[0]))"
        case .addLineToPoint: d += "L\(pt(p[0]))"
        case .addQuadCurveToPoint: d += "Q\(pt(p[0])) \(pt(p[1]))"
        case .addCurveToPoint: d += "C\(pt(p[0])) \(pt(p[1])) \(pt(p[2]))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return d
}

let fontName = ["SFProDisplay-Bold", "SF Pro Display Bold", "HelveticaNeue-Bold"].first { NSFont(name: $0, size: 10) != nil } ?? "HelveticaNeue-Bold"
let size: CGFloat = 200
let lit = glyphPath("Ely", fontName: fontName, size: size)
let dim = glyphPath("xar", fontName: fontName, size: size)
let full = glyphPath("Elyxar", fontName: fontName, size: size)
let baseline = lit.ascent
let wordWidth = full.width
let wordHeight = baseline + size * 0.26
let wordmarkBody = """
<path fill="#ffffff" d="\(svgPath(lit.path, flipY: baseline))"/>
<path fill="#5a5a5c" d="\(svgPath(dim.path, flipY: baseline, dx: lit.width))"/>
"""
let wordmarkSVG = """
<svg xmlns="http://www.w3.org/2000/svg" width="\(f(Double(wordWidth)))" height="\(f(Double(wordHeight)))" viewBox="0 0 \(f(Double(wordWidth))) \(f(Double(wordHeight)))">
\(wordmarkBody)
</svg>
"""

// MARK: logo.svg (mark above wordmark, on black)

let logoW = 1000.0, logoH = 1000.0
let markScale = 0.62
let wordScale = 640 / Double(wordWidth)
let logoSVG = """
<svg xmlns="http://www.w3.org/2000/svg" width="\(f(logoW))" height="\(f(logoH))" viewBox="0 0 \(f(logoW)) \(f(logoH))">
  <defs>\(grille)</defs>
  <rect width="\(f(logoW))" height="\(f(logoH))" fill="#000000"/>
  <g transform="translate(\(f(logoW / 2 - 552 * markScale)) \(f(120 - 136 * markScale))) scale(\(f(markScale)))">
    \(markBody(lit: "#ffffff", dim: "#5a5a5c", cutout: "#000000"))
  </g>
  <g transform="translate(\(f(logoW / 2 - Double(wordWidth) * wordScale / 2)) 600) scale(\(f(wordScale)))">
    \(wordmarkBody)
  </g>
</svg>
"""

for (name, svg) in [("icon", iconSVG), ("mark", markSVG), ("wordmark", wordmarkSVG), ("logo", logoSVG)] {
    try! svg.write(toFile: "assets/\(name).svg", atomically: true, encoding: .utf8)
}

// MARK: Render icon.svg -> icns

guard let svgImage = NSImage(data: Data(iconSVG.utf8)) else { fatalError("NSImage could not load SVG (needs macOS 14+)") }

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    context.imageInterpolation = .high
    NSGraphicsContext.current = context
    svgImage.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Elyxar.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! render(base * scale).write(to: iconset.appendingPathComponent(name))
    }
}
try! render(1024).write(to: URL(fileURLWithPath: "assets/icon-1024.png"))
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! task.run(); task.waitUntilExit()
try? fm.removeItem(at: iconset)
print("Wrote assets/*.svg, assets/icon-1024.png, Resources/AppIcon.icns (font: \(fontName))")
