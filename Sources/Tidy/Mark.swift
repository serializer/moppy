import AppKit

/// Tidy's mark: nine dots in perfect order, with five of them forming a T.
enum Mark {
    private static func isLetter(_ column: Int, _ row: Int) -> Bool { row == 0 || column == 1 }

    private static func draw(in box: NSRect, letter: NSColor, rest: NSColor) {
        let step = box.width / 3
        for column in 0..<3 {
            for row in 0..<3 {
                let solid = isLetter(column, row), r = step * (solid ? 0.41 : 0.2)
                (solid ? letter : rest).setFill()
                let x = box.minX + (Double(column) + 0.5) * step, y = box.maxY - (Double(row) + 0.5) * step
                NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
            }
        }
    }

    static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { box in
            draw(in: box.insetBy(dx: 0.5, dy: 0.5), letter: .black, rest: .black.withAlphaComponent(0.55))
            return true
        }
        image.isTemplate = true
        return image
    }()

    /// Writes the sizes `iconutil` needs to make an app icon.
    static func writeIconset(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = points * scale, size = Double(px)
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                // Apple's grid: an 824-point tile in a 1024-point canvas.
                let tile = NSRect(x: 0, y: 0, width: size, height: size).insetBy(dx: size * 0.0977, dy: size * 0.0977)
                let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
                NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.23, blue: 0.20, alpha: 1),
                           ending: NSColor(srgbRed: 0.04, green: 0.10, blue: 0.09, alpha: 1))?.draw(in: shape, angle: -90)
                let mint = NSColor(srgbRed: 0.47, green: 0.93, blue: 0.75, alpha: 1)
                draw(in: tile.insetBy(dx: tile.width * 0.19, dy: tile.width * 0.19), letter: mint, rest: mint.withAlphaComponent(0.35))
                NSGraphicsContext.restoreGraphicsState()
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}
