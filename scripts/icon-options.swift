// Icon explorations: writes assets/options/<name>.svg + .png and a contact sheet.
// Run from repo root: `swift scripts/icon-options.swift [contact-sheet.png]`
import AppKit
import CoreText

let fm = FileManager.default
try? fm.createDirectory(atPath: "assets/options", withIntermediateDirectories: true)
func f(_ v: Double) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".00", with: "") }
func f(_ v: CGFloat) -> String { f(Double(v)) }

// MARK: Glyph outlines

struct Glyphs { let d: String; let bounds: CGRect; let advance: CGFloat }

/// Text as an SVG path, positioned so its *ink* bounds are known (y grows downward).
func glyphs(_ text: String, font fontName: String, size: CGFloat, tracking: CGFloat = -0.01) -> Glyphs {
    let font = CTFontCreateWithName(fontName as CFString, size, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .kern: size * tracking]))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let n = CTRunGetGlyphCount(run)
        var g = [CGGlyph](repeating: 0, count: n), p = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRange(location: 0, length: n), &g)
        CTRunGetPositions(run, CFRange(location: 0, length: n), &p)
        let runFont = (CTRunGetAttributes(run) as! [CFString: Any])[kCTFontAttributeName] as! CTFont
        for i in 0..<n {
            if let gp = CTFontCreatePathForGlyph(runFont, g[i], nil) {
                path.addPath(gp, transform: CGAffineTransform(translationX: p[i].x, y: p[i].y))
            }
        }
    }
    // Flip to SVG space (y down).
    var flip = CGAffineTransform(scaleX: 1, y: -1)
    let flipped = path.copy(using: &flip)!
    var d = ""
    flipped.applyWithBlock { e in
        let p = e.pointee.points
        func pt(_ q: CGPoint) -> String { "\(f(q.x)) \(f(q.y))" }
        switch e.pointee.type {
        case .moveToPoint: d += "M\(pt(p[0]))"
        case .addLineToPoint: d += "L\(pt(p[0]))"
        case .addQuadCurveToPoint: d += "Q\(pt(p[0])) \(pt(p[1]))"
        case .addCurveToPoint: d += "C\(pt(p[0])) \(pt(p[1])) \(pt(p[2]))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    return Glyphs(d: d, bounds: flipped.boundingBoxOfPath, advance: CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
}

func firstFont(_ names: [String]) -> String { names.first { NSFont(name: $0, size: 10) != nil } ?? "HelveticaNeue-Bold" }
let bold = firstFont(["SFProDisplay-Bold", "HelveticaNeue-Bold"])
let heavy = firstFont(["SFProDisplay-Heavy", "SFProDisplay-Black", "HelveticaNeue-Bold"])
let rounded = firstFont(["SFProRounded-Heavy", "SFProRounded-Bold", heavy])

/// Places glyphs so their ink box is centred on (cx, cy).
func placed(_ g: Glyphs, cx: CGFloat, cy: CGFloat) -> String {
    "translate(\(f(cx - g.bounds.midX)) \(f(cy - g.bounds.midY)))"
}

// MARK: Shared pieces

let lit = "#ffffff", dim = "#4b4b4e"
let background = """
<linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#222224"/><stop offset="1" stop-color="#050505"/></linearGradient>
"""
let tile = """
<rect x="100" y="100" width="824" height="824" rx="185" fill="url(#bg)"/>
<rect x="101.5" y="101.5" width="821" height="821" rx="183.5" fill="none" stroke="#fff" stroke-opacity="0.09" stroke-width="3"/>
"""

/// Horizontal karaoke sweep: lit up to `split`, soft edge, dim after (user space).
func sweep(_ id: String, from x0: CGFloat, to x1: CGFloat, split: CGFloat, edge: CGFloat = 0.035) -> String {
    """
    <linearGradient id="\(id)" gradientUnits="userSpaceOnUse" x1="\(f(x0))" y1="0" x2="\(f(x1))" y2="0">
      <stop offset="0" stop-color="\(lit)"/><stop offset="\(f(split))" stop-color="\(lit)"/>
      <stop offset="\(f(min(split + edge, 1)))" stop-color="\(dim)"/><stop offset="1" stop-color="\(dim)"/>
    </linearGradient>
    """
}

/// Text sung up to global x = `splitX`: dim copy, then lit copy clipped to the left part.
var clipCounter = 0
func sung(_ d: String, transform: String, splitX: CGFloat) -> String {
    clipCounter += 1
    return """
    <clipPath id="sung\(clipCounter)"><rect x="0" y="0" width="\(f(splitX))" height="1024"/></clipPath>
    <path d="\(d)" transform="\(transform)" fill="\(dim)"/>
    <g clip-path="url(#sung\(clipCounter))"><path d="\(d)" transform="\(transform)" fill="\(lit)"/></g>
    """
}

func svg(_ defs: String, _ body: String) -> String {
    """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
    <defs>\(background)\(defs)</defs>
    \(tile)
    \(body)
    </svg>
    """
}

// Microphone (upright local coords, head at origin) – same construction as the shipped icon.
func microphone(at c: (CGFloat, CGFloat), rotation: CGFloat, scale: CGFloat, fill: String, band: String) -> String {
    """
    <g transform="translate(\(f(c.0)) \(f(c.1))) rotate(\(f(rotation))) scale(\(f(scale)))">
      <g fill="\(fill)">
        <circle r="112"/>
        <rect x="-84" y="124" width="168" height="32" rx="16"/>
        <path d="M-70 168 H70 L40 430 A40 40 0 0 1 -40 430 Z"/>
      </g>
      <clipPath id="mh\(Int(c.0))"><circle r="112"/></clipPath>
      <line x1="-112" y1="58" x2="112" y2="58" stroke="\(band)" stroke-width="16" clip-path="url(#mh\(Int(c.0)))"/>
    </g>
    """
}

// MARK: Options

var options: [(name: String, title: String, svg: String)] = []

// A — "Lyric lines": the name as two lyric lines, the current one being sung.
do {
    let size: CGFloat = 290
    let top = glyphs("Ely", font: bold, size: size)
    let bottom = glyphs("xar", font: bold, size: size)
    let x: CGFloat = 214
    let topY: CGFloat = 470, bottomY: CGFloat = 790 // baselines
    let defs = ""
    let body = """
    \(sung(top.d, transform: "translate(\(f(x)) \(f(topY)))", splitX: x + top.bounds.maxX + 20))
    <path d="\(bottom.d)" transform="translate(\(f(x)) \(f(bottomY)))" fill="\(dim)"/>
    """
    options.append(("a-lyric-lines", "A · Lyric lines", svg(defs, body)))
}

// B — "Sung E": a big monogram mid-sweep.
do {
    let g = glyphs("E", font: heavy, size: 640, tracking: 0)
    let t = placed(g, cx: 512, cy: 512)
    let x0 = 512 - g.bounds.width / 2
    options.append(("b-sung-e", "B · Sung E", svg("", sung(g.d, transform: t, splitX: x0 + g.bounds.width * 0.55))))
}

// C — "Mic + wordmark": the original logo, fitted to the tile.
do {
    let word = glyphs("Elyxar", font: bold, size: 170)
    let wx = 512 - word.bounds.midX, wy: CGFloat = 770
    let litPart = glyphs("Ely", font: bold, size: 170)
    let split = (litPart.advance - word.bounds.minX) / word.bounds.width
    let defs = ""
    let splitX = wx + word.bounds.minX + word.bounds.width * split
    let mic = microphone(at: (560, 300), rotation: 40, scale: 0.62, fill: lit, band: "#151516")
    // Cable: from handle end swoop under, ending in a round dot.
    let end = (560 - 0.62 * 436 * sin(40 * .pi / 180), 300 + 0.62 * 436 * cos(40 * .pi / 180))
    let cable = "<path d=\"M\(f(end.0)) \(f(end.1)) C\(f(end.0 - 50)) \(f(end.1 + 60)) \(f(end.0 + 20)) \(f(end.1 + 120)) \(f(end.0 + 120)) \(f(end.1 + 70)) S\(f(end.0 + 240)) \(f(end.1 + 30)) \(f(end.0 + 260)) \(f(end.1 + 96))\" fill=\"none\" stroke=\"\(lit)\" stroke-width=\"20\" stroke-linecap=\"round\"/>"
    // The cable changes from sung to unsung exactly above the Ely|xar split.
    let cableDim = cable.replacingOccurrences(of: "stroke=\"\(lit)\"", with: "stroke=\"\(dim)\"")
    let cableSplit = "\(cableDim)<clipPath id=\"cableLit\"><rect x=\"0\" y=\"0\" width=\"\(f(splitX))\" height=\"1024\"/></clipPath><g clip-path=\"url(#cableLit)\">\(cable)</g>"
    options.append(("c-mic-wordmark", "C · Mic + wordmark", svg(defs, "\(cableSplit)\(mic)\(sung(word.d, transform: "translate(\(f(wx)) \(f(wy)))", splitX: splitX))")))
}

// D — "Big mic": the current icon, larger and centred, line as the base.
do {
    let s: CGFloat = 1.16
    let headC: (CGFloat, CGFloat) = (566, 300)
    let a = 40 * CGFloat.pi / 180
    let he = (headC.0 - s * 424 * sin(a), headC.1 + s * 424 * cos(a))
    let lineY: CGFloat = 806
    let cable = "M\(f(he.0)) \(f(he.1)) C\(f(he.0 - 70 * sin(a) * 1.4)) \(f(he.1 + 80)) \(f(he.0 - 40)) \(f(lineY)) \(f(he.0 + 50)) \(f(lineY)) H600"
    let body = """
    <path d="M\(f(he.0 + 50)) \(f(lineY)) H824" stroke="\(dim)" stroke-width="40" stroke-linecap="round"/>
    <path d="\(cable)" fill="none" stroke="\(lit)" stroke-width="40" stroke-linecap="round" stroke-linejoin="round"/>
    \(microphone(at: headC, rotation: 40, scale: s, fill: lit, band: "#141415"))
    """
    options.append(("d-big-mic", "D · Big mic", svg("", body)))
}

// E — "Rounded e": friendly lowercase monogram, sung with the mic-head dot as the progress head.
do {
    let g = glyphs("e", font: rounded, size: 760, tracking: 0)
    let t = placed(g, cx: 512, cy: 500)
    let x0 = 512 - g.bounds.width / 2
    let defs = ""
    let body = """
    \(sung(g.d, transform: t, splitX: x0 + g.bounds.width * 0.56))
    <rect x="300" y="822" width="424" height="34" rx="17" fill="\(dim)"/>
    <rect x="300" y="822" width="238" height="34" rx="17" fill="\(lit)"/>
    """
    options.append(("e-rounded-e", "E · Rounded e", svg(defs, body)))
}

// F — "Mic in a lyric": the mic sits on the first lyric line, name on the next.
do {
    let word = glyphs("Elyxar", font: bold, size: 150)
    let wx = 512 - word.bounds.midX
    let litPart = glyphs("Ely", font: bold, size: 150)
    let split = (litPart.advance - word.bounds.minX) / word.bounds.width
    let defs = ""
    let splitX = wx + word.bounds.minX + word.bounds.width * split
    let body = """
    \(microphone(at: (512, 300), rotation: 0, scale: 0.58, fill: lit, band: "#151516"))
    <rect x="250" y="600" width="524" height="22" rx="11" fill="\(dim)"/>
    <rect x="250" y="600" width="300" height="22" rx="11" fill="\(lit)"/>
    \(sung(word.d, transform: "translate(\(f(wx)) 800)", splitX: splitX))
    """
    options.append(("f-mic-lyric", "F · Mic on the line", svg(defs, body)))
}

// MARK: Write + render

func render(_ svgText: String, _ px: Int) -> NSBitmapImageRep {
    let image = NSImage(data: Data(svgText.utf8))!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for option in options {
    try! option.svg.write(toFile: "assets/options/\(option.name).svg", atomically: true, encoding: .utf8)
    try! render(option.svg, 512).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "assets/options/\(option.name).png"))
}

// Contact sheet: 3×2, each at 400px with a label, plus a 64px and 32px preview.
if CommandLine.arguments.count > 1 {
    let cell = 440, cols = 3, rows = 2
    let sheet = NSImage(size: NSSize(width: cell * cols, height: (cell + 70) * rows))
    sheet.lockFocus()
    NSColor(white: 0.93, alpha: 1).setFill()
    NSRect(origin: .zero, size: sheet.size).fill()
    for (i, option) in options.enumerated() {
        let col = i % cols, row = rows - 1 - i / cols
        let x = CGFloat(col * cell), y = CGFloat(row * (cell + 70))
        func put(_ rep: NSBitmapImageRep, _ r: NSRect) {
            let img = NSImage(size: rep.size); img.addRepresentation(rep)
            img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
        }
        put(render(option.svg, 400), NSRect(x: x + 20, y: y + 70, width: 400, height: 400))
        put(render(option.svg, 128), NSRect(x: x + 300, y: y + 16, width: 64, height: 64))
        put(render(option.svg, 64), NSRect(x: x + 376, y: y + 32, width: 32, height: 32))
        (option.title as NSString).draw(at: NSPoint(x: x + 34, y: y + 36), withAttributes: [
            .font: NSFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: NSColor.black])
    }
    sheet.unlockFocus()
    let tiff = sheet.tiffRepresentation!
    try! NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
// `ELYXAR_ICON=<option-name> swift scripts/icon-options.swift` makes that option the app icon.
if let chosen = ProcessInfo.processInfo.environment["ELYXAR_ICON"], let option = options.first(where: { $0.name == chosen }) {
    try! option.svg.write(toFile: "assets/icon.svg", atomically: true, encoding: .utf8)
    try! render(option.svg, 1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "assets/icon-1024.png"))
    let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ElyxarOption.iconset")
    try? fm.removeItem(at: iconset)
    try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
    for base in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
            try! render(option.svg, base * scale).representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
        }
    }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    task.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
    try! task.run(); task.waitUntilExit()
    try? fm.removeItem(at: iconset)
    print("App icon set to \(chosen)")
}
print("Wrote \(options.count) options to assets/options (fonts: \(bold), \(heavy), \(rounded))")
