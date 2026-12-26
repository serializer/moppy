import SwiftUI

/// The mop appears only when there's something to sweep: after a cleanup, and once in the welcome.
enum Mop {
    static let sweep: TimeInterval = 1.5
    /// Where the edge of a cleaning wave is, for a sweep from 0 to 1.
    static func front(_ sweep: Double, width: Double) -> Double { sweep * (width + 160) - 80 }

    /// Draws the mop standing on `floor`. `speed` is from -1 to 1: the handle leads and the strands trail.
    static func draw(_ context: GraphicsContext, x: Double, floor: Double, size: Double, speed: Double, swing: Double = 0, blink: Double = 0, edge: Bool) {
        context.fill(Path(ellipseIn: CGRect(x: x - size * 0.36, y: floor - size * 0.045, width: size * 0.72, height: size * 0.09)), with: .color(.black.opacity(0.22)))
        context.withCGContext { c in
            c.translateBy(x: x - size / 2, y: floor - size * 0.9); c.scaleBy(x: size / 100, y: size / 100)
            Mark.draw(c, tilt: 7 + speed * 9, sway: -speed * 11 + swing, blink: blink, edge: edge)
        }
    }
}

/// Crosses once each time something is cleaned up, in step with the wave in the dots.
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
            Mop.draw(context, x: Mop.front(t, width: size.width), floor: size.height - 8, size: size.height * 0.72, speed: 0.9, swing: 3 * sin(t * 22), edge: scheme == .light)
        }
    }
}

/// The welcome picture: the mop wipes the mess into order, steps back, and waits. Click to make a mess again.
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
        .onTapGesture { if Date().timeIntervalSince(start) > 3.6 { start = Date() } }
        .accessibilityHidden(true)
    }

    private static func ease(_ t: Double) -> Double { let u = min(1, max(0, t)); return u * u * (3 - 2 * u) }
    /// From 0 to 1 across the picture.
    private static func place(_ t: Double) -> Double { -0.15 + 1.02 * ease((t - 0.5) / 2) - 0.15 * ease((t - 2.7) / 0.9) }

    private func picture(_ t: Double) -> some View {
        Canvas { context, size in
            let x = Self.place(t) * size.width, speed = max(-1, min(1, (Self.place(t + 0.02) - Self.place(t - 0.02)) / 0.04 / 0.7))
            // Once the mop has reached the far side, the wave carries on without it.
            let wave = x + max(0, t - 2.2) * 500
            let mop = size.height * 0.68
            var f = FieldFrame(disorder: 0, phase: still || drawsImage ? 1 : t * 1.1, before: 0.85)
            f.sweep = wave < size.width + 80 ? (wave + 80) / (size.width + 160) : nil
            f.pointer = CGPoint(x: x, y: size.height - mop * 0.45); f.pointerStrength = 1; f.reach = mop * 0.42
            DotField.draw(context, size: size, frame: f, color: Tone.good.color, fades: false)
            let blink = (t - 4).truncatingRemainder(dividingBy: 3.7), stop = t - 2.5
            Mop.draw(context, x: x, floor: size.height - 10, size: mop, speed: speed,
                     swing: still || drawsImage ? 0 : 1.2 * sin(t * 1.3) + (stop > 0 ? 7 * sin(stop * 9) * exp(-stop * 2.6) : 0),
                     blink: t > 4 && blink < 0.16 ? 1 - abs(blink - 0.08) / 0.08 : 0, edge: scheme == .light)
        }
        .clipped()
    }
}
