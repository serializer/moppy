import AppKit

/// How the mop's face looks. 1 is happy, 0 is worried.
struct Mood: Equatable {
    var joy: Double
    init(joy: Double) { self.joy = joy }
    init(score: Int) { joy = min(1, max(0, Double(score - 40) / 45)) }
    /// The menu bar has room for three faces only.
    var step: Int { joy >= 0.88 ? 2 : joy >= 0.44 ? 1 : 0 }
    static let happy = Mood(joy: 1)
}

/// Moppy's logo: a mop with a face. Everything is drawn on a 100-point square with the origin at the top left.
enum Mark {
    private static func colour(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
    }
    private static let ink = colour(0x0D2F2A)

    /// Strands fall from under the collar. The outer ones are drawn first.
    private static func strands(_ c: CGContext, top: Double, x: [Double], end: [Double], width: Double, sway: Double = 0, colours: [CGColor]) {
        c.setLineCap(.round); c.setLineWidth(width)
        for i in x.indices.sorted(by: { abs(x[$0] - 50) > abs(x[$1] - 50) }) {
            let d = x[i] - 50, swing = sway * (1 + abs(d) / 60)
            c.setStrokeColor(colours[i % colours.count])
            c.move(to: CGPoint(x: 50 + d * 0.28, y: top))
            c.addCurve(to: CGPoint(x: x[i] + swing, y: end[i]), control1: CGPoint(x: 50 + d * 0.95, y: top + 3), control2: CGPoint(x: x[i] + swing * 0.2, y: top + 18))
            c.strokePath()
        }
    }

    /// The full-colour mop. `tilt` leans the handle, `sway` pulls the strands sideways, and `blink` closes the eyes.
    /// `edge` outlines the strands, so white shows on a light background.
    static func draw(_ c: CGContext, tilt: Double = 7, sway: Double = 0, blink: Double = 0, edge: Bool = false) {
        c.saveGState()
        c.translateBy(x: 50, y: 55); c.rotate(by: tilt * .pi / 180); c.translateBy(x: -50, y: -55)
        c.setLineCap(.round); c.setLineWidth(8); c.setStrokeColor(colour(0xF2B263))
        c.move(to: CGPoint(x: 50, y: -160)); c.addLine(to: CGPoint(x: 50, y: 30)); c.strokePath()
        let x = [17.0, 28, 39, 50, 61, 72, 83], end = [70.0, 79, 76, 83, 77, 81, 71]
        if edge { strands(c, top: 38, x: x, end: end, width: 16.4, sway: sway, colours: [colour(0x8CCBB9)]) }
        strands(c, top: 38, x: x, end: end, width: 13.4, sway: sway, colours: [colour(0xFFFFFF), colour(0xDDF5EE)])
        c.setFillColor(colour(0x0B4F45))
        c.addPath(CGPath(roundedRect: CGRect(x: 34.5, y: 24, width: 31, height: 13.5), cornerWidth: 6.75, cornerHeight: 6.75, transform: nil)); c.fillPath()

        c.translateBy(x: sway * 0.35, y: 0) // the face leans with the strands
        c.setFillColor(colour(0xFF9E8F, 0.75))
        for x in [30.0, 70] { c.fillEllipse(in: CGRect(x: x - 4.2, y: 65.1, width: 8.4, height: 4.8)) }
        let open = max(0.12, 1 - blink)
        for x in [38.5, 61.5] {
            c.setFillColor(ink); c.fillEllipse(in: CGRect(x: x - 5.2, y: 58 - 6.6 * open, width: 10.4, height: 13.2 * open))
            if open > 0.5 { c.setFillColor(colour(0xFFFFFF)); c.fillEllipse(in: CGRect(x: x - 0.2, y: 53.6, width: 3.8, height: 3.8)) }
        }
        c.setStrokeColor(ink); c.setLineWidth(2.7)
        c.move(to: CGPoint(x: 45.2, y: 65.4)); c.addQuadCurve(to: CGPoint(x: 54.8, y: 65.4), control: CGPoint(x: 50, y: 69.8)); c.strokePath()
        c.restoreGState()
    }

    /// One colour, with the eyes cut out.
    private static func silhouette(_ c: CGContext, step: Int) {
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.setLineCap(.round); c.setLineWidth(10); c.setStrokeColor(.black)
        c.move(to: CGPoint(x: 50, y: 5)); c.addLine(to: CGPoint(x: 50, y: 28)); c.strokePath()
        strands(c, top: 34, x: [14, 26, 38, 50, 62, 74, 86], end: [78, 88, 84, 92, 84, 88, 78], width: 14.5, colours: [.black])
        c.setBlendMode(.clear)
        for x in [36.0, 64] {
            switch step {
            case 2: c.fillEllipse(in: CGRect(x: x - 7, y: 51, width: 14, height: 17))
            case 1: c.addPath(CGPath(roundedRect: CGRect(x: x - 9, y: 57, width: 18, height: 8), cornerWidth: 4, cornerHeight: 4, transform: nil)); c.fillPath()
            default:
                let side = x < 50 ? -1.0 : 1.0
                c.setLineWidth(9)
                c.move(to: CGPoint(x: x + side * 7, y: 66)); c.addLine(to: CGPoint(x: x - side * 5, y: 54)); c.strokePath()
            }
        }
        c.endTransparencyLayer()
    }

    /// The menu bar icon. With `dot`, there's something new.
    static func menuBar(_ mood: Mood = .happy, dot: Bool = false) -> NSImage {
        let step = mood.step
        let image = NSImage(size: NSSize(width: dot ? 24 : 18, height: 18), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.saveGState(); c.scaleBy(x: 0.18, y: 0.18)
            silhouette(c, step: step)
            c.restoreGState()
            if dot { c.setFillColor(.black); c.fillEllipse(in: CGRect(x: 19, y: 1, width: 5, height: 5)) }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The app icon, drawn at any size.
    private static func icon(pixels px: Int) -> CGImage? {
        let size = Double(px)
        guard let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: size); c.scaleBy(x: size / 100, y: -size / 100)
        // Apple's grid: an 824-point tile in a 1024-point canvas.
        let tile = CGRect(x: 0, y: 0, width: 100, height: 100).insetBy(dx: 9.77, dy: 9.77)
        c.addPath(CGPath(roundedRect: tile, cornerWidth: tile.width * 0.225, cornerHeight: tile.width * 0.225, transform: nil)); c.clip()
        let shades = CGGradient(colorsSpace: nil, colors: [colour(0x3FD3AE), colour(0x17A588)] as CFArray, locations: nil)!
        c.drawLinearGradient(shades, start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])
        c.translateBy(x: tile.minX, y: tile.minY); c.scaleBy(x: tile.width / 100, y: tile.height / 100)
        draw(c)
        return c.makeImage()
    }

    static func icon(_ points: Double) -> NSImage {
        icon(pixels: Int(points * 2)).map { NSImage(cgImage: $0, size: NSSize(width: points, height: points)) } ?? NSImage()
    }

    /// Writes the sizes `iconutil` needs to make an app icon.
    static func writeIconset(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                guard let image = icon(pixels: points * scale) else { continue }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}
