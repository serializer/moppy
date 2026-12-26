import AppKit
import SwiftUI

/// Everything needed to draw one moment of the dot field.
struct FieldFrame {
    /// 0 is a perfect grid, 1 is fully scattered.
    var disorder = 0.0
    /// Moves the scattered dots. It stands still once the field settles.
    var phase = 0.0
    /// Position of the cleaning wave, from 0 (left edge) to 1 (gone), or nil when there isn't one.
    var sweep: Double?
    var before = 0.0
    var pointer: CGPoint?
    var pointerStrength = 0.0
    /// How far around the pointer dots are pushed away.
    var reach = 30.0
    /// Strength of the slow swell that crosses the grid, from 0 to 1.
    var swell = 1.0
}

enum DotField {
    static let spacing = 13.0

    /// A fixed pseudo-random number from -1 to 1 for each dot, so the field looks the same every time.
    private static func noise(_ i: Int, _ j: Int, _ seed: Int) -> Double {
        let v = sin(Double(i * 127 + j * 311 + seed * 74)) * 43758.5453
        return (v - v.rounded(.down)) * 2 - 1
    }

    static func draw(_ context: GraphicsContext, size: CGSize, frame f: FieldFrame, color: Color, fades: Bool = true) {
        let columns = Int(size.width / spacing), rows = Int(size.height / spacing)
        let left = (size.width - Double(columns - 1) * spacing) / 2, top = (size.height - Double(rows - 1) * spacing) / 2
        let front = f.sweep.map { Mop.front($0, width: size.width) }

        // Dots of similar strength are filled together, which is far cheaper than one by one.
        var layers = [Path](repeating: Path(), count: 13)
        for i in 0..<columns {
            for j in 0..<rows {
                let home = CGPoint(x: left + Double(i) * spacing, y: top + Double(j) * spacing)
                let a = noise(i, j, 1), b = noise(i, j, 2), c = noise(i, j, 3)
                var disorder = f.disorder, lift = 0.0
                if let front {
                    // Dots stay messy until the wave reaches them, then settle behind it.
                    let ahead = 1 / (1 + exp(-(home.x - front) / 10))
                    disorder = f.disorder + (f.before - f.disorder) * ahead
                    lift = exp(-pow((home.x - front) / 26, 2))
                }
                // Some dots never leave the grid, so the order stays readable underneath.
                let loose = max(0, abs(c) - 0.25) / 0.75 * disorder * 30
                var p = CGPoint(x: home.x + (a + 0.7 * sin(f.phase + b * 6)) * loose,
                                y: home.y + (b + 0.7 * cos(f.phase * 0.8 + a * 6)) * loose)
                let wave = sin(home.x * 0.028 + home.y * 0.021 - f.phase * 1.15) * 0.65 + sin(home.x * 0.017 - home.y * 0.045 + f.phase * 0.7) * 0.35
                p.x += wave * 1.6 * f.swell; p.y += wave * 3.2 * f.swell
                if let q = f.pointer, f.pointerStrength > 0.01 {
                    let dx = p.x - q.x, dy = p.y - q.y, d = max(1, hypot(dx, dy))
                    let push = exp(-pow(d / f.reach, 2)) * 11 * (f.reach / 30) * f.pointerStrength
                    p.x += dx / d * push; p.y += dy / d * push
                    lift = max(lift, exp(-pow(d / (f.reach * 1.33), 2)) * 0.5 * f.pointerStrength)
                }
                let radius = 1.5 + 0.5 * abs(c) * disorder + 1.6 * lift + 0.75 * wave * f.swell
                // Fades out behind the score, the line of text below it, and the close button.
                let text = min(1, max(0, (p.y - (size.height - 62)) / 16))
                let start = 0.24 + 0.42 * text
                // The full panel has a second button beside the first.
                let button = min(hypot(p.x - (size.width - 23), p.y - 23), size.height > 140 ? hypot(p.x - (size.width - 49), p.y - 23) : .infinity)
                let corner = min(1, max(0, (button - 15) / 12))
                let fade = min(1, max(0, (p.x / size.width - start) / (0.4 - 0.15 * text))) * corner
                let shown = fades ? fade : 1
                let strength = (0.42 + 0.2 * abs(a) + 0.3 * wave * f.swell) * shown + lift * 0.5 * shown
                let layer = Int((min(1, max(0, strength)) * 12).rounded())
                layers[layer].addEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
            }
        }
        for (n, path) in layers.enumerated().dropFirst() where !path.isEmpty {
            context.fill(path, with: .color(color.opacity(Double(n) / 12)))
        }
    }
}

/// Moves the field between states. A reference type, because it advances while drawing.
@MainActor
final class FieldMotion: ObservableObject {
    @Published private(set) var resting = false
    private var frame = FieldFrame(disorder: 1)
    private var target = 1.0
    private var last: Date?
    private var sweepStart: Date?
    static let awake: TimeInterval = 25
    private var quietAt = Date().addingTimeInterval(awake)
    private var pointerInside = false

    func settle(to disorder: Double) {
        // The score moves by a point or two all the time. That isn't worth redrawing for, so it waits for the next wake.
        let small = abs(disorder - target) < 0.03
        target = disorder
        if !small { wake() }
    }

    func sweep() {
        frame.before = frame.disorder
        sweepStart = Date()
        wake()
    }

    func point(at p: CGPoint?) {
        pointerInside = p != nil
        if let p { frame.pointer = p }
        wake()
    }

    /// Runs for a while after you open or touch the panel, then stops redrawing so an open panel costs nothing.
    func wake() {
        quietAt = Date().addingTimeInterval(Self.awake)
        if resting { last = nil; resting = false }
    }

    func advance(to now: Date) -> FieldFrame {
        let dt = min(0.1, last.map { now.timeIntervalSince($0) } ?? 0)
        last = now
        let ease = { (rate: Double) in 1 - exp(-dt * rate) }
        if let start = sweepStart {
            let t = now.timeIntervalSince(start) / Mop.sweep
            frame.sweep = t < 1 ? t : nil
            frame.disorder = target
            if t >= 1 { sweepStart = nil }
        } else {
            frame.disorder += (target - frame.disorder) * ease(2.6)
        }
        let left = quietAt.timeIntervalSince(now)
        let energy = min(1, max(0, left / 3))
        frame.phase += dt * 1.9 * (0.3 + 0.7 * energy)
        frame.swell += (energy - frame.swell) * ease(3)
        frame.pointerStrength += ((pointerInside ? 1 : 0) - frame.pointerStrength) * ease(9)
        if left < 0, !resting { Task { @MainActor in self.resting = Date() > self.quietAt } }
        return frame
    }
}

struct DotFieldView: View {
    var disorder: Double
    var sweeps: Int
    var color: Color
    var visible: Bool
    var interest = 0
    /// Draws one fixed moment, for images.
    var fixed: FieldFrame?
    /// Leaves room for the score.
    var fades = true
    @StateObject private var motion = FieldMotion()
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            if let frame = fixed ?? (still ? FieldFrame(disorder: disorder, swell: 0) : nil) {
                Canvas { DotField.draw($0, size: $1, frame: frame, color: color, fades: fades) }
            } else {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: motion.resting || !visible)) { time in
                    let frame = motion.advance(to: time.date)
                    Canvas { DotField.draw($0, size: $1, frame: frame, color: color, fades: fades) }
                }
                .onContinuousHover { phase in
                    if case .active(let p) = phase { motion.point(at: p) } else { motion.point(at: nil) }
                }
            }
        }
        .onAppear { motion.settle(to: disorder) }
        .onChange(of: disorder) { motion.settle(to: disorder) }
        .onChange(of: sweeps) { motion.sweep() }
        .onChange(of: interest) { motion.wake() }
        .onChange(of: visible) { if visible { motion.wake() } }
        .accessibilityHidden(true)
    }
}
