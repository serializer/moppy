import SwiftUI

/// The mop appears only when there's something to sweep: after a cleanup, and once in the welcome.
enum Mop {
    static let sweep: TimeInterval = 2.2
    /// Where the edge of a cleaning wave is, for a sweep from 0 to 1.
    static func front(_ sweep: Double, width: Double) -> Double { sweep * (width + 160) - 80 }
    /// Back and forth strokes, in mop widths, on top of the way forward.
    static func scrub(_ time: Double) -> Double { 0.42 * sin(time * 8.4) }

    /// Draws the mop standing on `floor`. `path` gives its place after some seconds. The handle leads each stroke,
    /// and the strands follow the speed of a moment ago, so they swing behind it.
    static func draw(_ context: GraphicsContext, at time: Double, path: (Double) -> Double, floor: Double, size: Double, swing: Double = 0, blink: Double = 0, edge: Bool) {
        func speed(_ t: Double) -> Double { (path(t + 0.01) - path(t - 0.01)) / 0.02 / size }
        func limit(_ v: Double, _ most: Double) -> Double { min(most, max(-most, v)) }
        let x = path(time)
        context.fill(Path(ellipseIn: CGRect(x: x - size * 0.36, y: floor - size * 0.045, width: size * 0.72, height: size * 0.09)), with: .color(.black.opacity(0.22)))
        context.withCGContext { c in
            c.translateBy(x: x - size / 2, y: floor - size * 0.9); c.scaleBy(x: size / 100, y: size / 100)
            Mark.draw(c, tilt: 7 + limit(speed(time) * 3.2, 17), sway: limit(-speed(time - 0.07) * 6.5, 24) + swing, blink: blink, edge: edge)
        }
    }
}

/// Crosses once each time something is cleaned up, scrubbing as it goes, in step with the wave in the dots.
struct MopSweep: View {
    var sweeps: Int
    /// Draws one moment, for images.
    var fixed: Double?
    @State private var start: Date?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let fixed { mop(fixed) }
            else if let start {
                TimelineView(.animation) { t in mop(t.date.timeIntervalSince(start) / Mop.sweep) }
            }
        }
        .onChange(of: sweeps) {
            guard !still else { return }
            let now = Date()
            start = now
            DispatchQueue.main.asyncAfter(deadline: .now() + Mop.sweep + 0.1) { if start == now { start = nil } }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func mop(_ t: Double) -> some View {
        Canvas { context, size in
            guard t >= 0, t <= 1 else { return }
            let mop = size.height * 0.72
            Mop.draw(context, at: t * Mop.sweep, path: { Mop.front($0 / Mop.sweep * 1.12 - 0.06, width: size.width) + Mop.scrub($0) * mop },
                     floor: size.height - 8, size: mop, edge: scheme == .light)
        }
    }
}

/// The welcome picture: the mop scrubs the mess into order, steps back, and waits. Click to make a mess again.
struct WelcomeSweep: View {
    /// Draws one moment, for images.
    var fixed: Double?
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.drawsImage) private var drawsImage
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let fixed { picture(fixed) } else if still || drawsImage { picture(60) }
            else { TimelineView(.animation(minimumInterval: 1 / 60)) { t in picture(t.date.timeIntervalSince(start)) } }
        }
        .contentShape(Rectangle())
        .onTapGesture { if Date().timeIntervalSince(start) > 4.8 { start = Date() } }
        .accessibilityHidden(true)
    }

    private static func ease(_ t: Double) -> Double { let u = min(1, max(0, t)); return u * u * (3 - 2 * u) }
    /// From 0 to 1 across the picture.
    private static func way(_ t: Double) -> Double { -0.22 + 1.07 * ease((t - 0.4) / 2.8) - 0.13 * ease((t - 3.3) / 0.9) }
    /// Strokes while it works, which die down once it has arrived.
    private static func scrub(_ t: Double) -> Double { Mop.scrub(t) * (t < 3 ? 1 : exp(-(t - 3) * 2.4)) }

    private func picture(_ t: Double) -> some View {
        Canvas { context, size in
            let mop = size.height * 0.68
            func path(_ t: Double) -> Double { Self.way(t) * size.width + Self.scrub(t) * mop }
            // Once the mop has reached the far side, the wave carries on without it.
            let wave = Self.way(min(t, 3.2)) * size.width + max(0, t - 2.8) * 500
            var f = FieldFrame(disorder: 0, phase: still || drawsImage ? 1 : t * 1.1, before: 0.85)
            f.sweep = wave < size.width + 80 ? (wave + 80) / (size.width + 160) : nil
            f.pointer = CGPoint(x: path(t), y: size.height - mop * 0.45); f.pointerStrength = 1; f.reach = mop * 0.42
            DotField.draw(context, size: size, frame: f, color: Tone.good.color, fades: false)
            let blink = (t - 5).truncatingRemainder(dividingBy: 3.7)
            Mop.draw(context, at: t, path: path, floor: size.height - 10, size: mop, swing: still || drawsImage ? 0 : 1.2 * sin(t * 1.3),
                     blink: t > 5 && blink < 0.16 ? 1 - abs(blink - 0.08) / 0.08 : 0, edge: scheme == .light)
        }
        .clipped()
    }
}
