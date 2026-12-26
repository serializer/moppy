import SwiftUI

/// What the dot display shows. Each page has its own, and most are drawn from live data.
enum Board: Equatable {
    /// A sweep that lights one block for each thing being watched.
    case radar(watching: Int, found: Int)
    case bars([Double])
    case lines(Int)
    case lock(open: Bool)
    case prompt
    case pulse([Double])
    case field(Double)
    /// Loads travelling along one belt for each automation.
    case belts(Int)
    /// Moppy's M, with light passing over it.
    case letter

    private static let shut = ["..#####..", ".#.....#.", ".#.....#.", "#########", "#########", "####.####", "####.####", "#########", "#########"]
    private static let ajar = ["..#####..", ".#.....#.", ".#.......", "#########", "#########", "####.####", "####.####", "#########", "#########"]
    private static let m = ["##.....##", "###...###", "####.####", "##.###.##", "##..#..##", "##.....##", "##.....##", "##.....##", "##.....##"]
    private static let chevron = ["#....", ".#...", "..#..", "...#.", "..#..", ".#...", "#...."]

    private static func noise(_ i: Int, _ j: Int) -> Double { let v = sin(Double(i * 127 + j * 311)) * 43758.5453; return v - v.rounded(.down) }

    private static func picture(_ rows: [String], _ i: Int, _ j: Int, _ columns: Int, _ height: Int, shift: Int = 0) -> Double {
        let x = i - (columns - rows[0].count) / 2 - shift, y = j - (height - rows.count) / 2
        guard y >= 0, y < rows.count, x >= 0, x < rows[y].count else { return 0 }
        return rows[y][rows[y].index(rows[y].startIndex, offsetBy: x)] == "#" ? 1 : 0
    }

    /// How lit one dot is, from 0 to 1.
    func level(_ i: Int, _ j: Int, _ columns: Int, _ rows: Int, _ t: Double) -> Double {
        let x = Double(i) / Double(max(1, columns - 1))
        switch self {
        case .radar(let watching, let found):
            let cell = 3, a = i / cell, b = j / cell, n = b * (columns / cell) + a
            guard i % cell < 2, j % cell < 2, n < watching else { return 0.02 }
            let behind = (t * 0.22 - x).truncatingRemainder(dividingBy: 1), glow = exp(-(behind < 0 ? behind + 1 : behind) * 5)
            return n < found ? 0.75 + 0.25 * sin(t * 4) : 0.28 + 0.6 * glow
        case .bars(let values):
            guard !values.isEmpty else { return 0.1 + 0.1 * sin(Double(i) * 0.5 - t * 2) }
            let slot = max(2, columns / values.count), n = i / slot
            guard n < values.count, i % slot < slot - 1 else { return 0 }
            let height = max(1, values[n] * Double(rows)), y = Double(rows - j)
            return y <= height ? 0.55 + 0.4 * (y / Double(rows)) + 0.08 * sin(t * 2 + Double(n)) : y <= height + 1 ? 0.12 : 0
        case .lines(let count):
            guard j % 2 == 0, j / 2 < count else { return 0 }
            let length = 0.35 + 0.6 * Self.noise(j, 3), typed = min(1, max(0, (t * 0.9 - Double(j) * 0.14)))
            let end = length * typed
            return x > end ? 0 : x > end - 0.05 && typed < 1 ? 1 : i % 7 == 6 ? 0 : 0.5 + 0.2 * sin(t + Double(j))
        case .lock(let open):
            return Self.picture(open ? Self.ajar : Self.shut, i, j, columns, rows) * (0.8 + 0.2 * sin(t * 1.6 - Double(j) * 0.4))
        case .prompt:
            let cursor = j == rows / 2 + 3 && i >= columns / 2 && i < columns / 2 + 6
            return max(Self.picture(Self.chevron, i, j, columns, rows, shift: -6) * 0.95, cursor && t.truncatingRemainder(dividingBy: 1.1) < 0.6 ? 1 : 0)
        case .pulse(let values):
            let n = values.count - columns + i
            let v = n >= 0 && n < values.count ? values[n] : 0, middle = Double(rows - 1) / 2
            let reach = max(0.4, v * middle), d = abs(Double(j) - middle)
            return d <= reach ? 0.5 + 0.5 * x : 0
        case .belts(let count):
            let lanes = max(1, min(count, 4)), lane = j * lanes / rows, height = rows / lanes, y = j - lane * height
            guard y >= height / 2 - 1, y <= height / 2 else { return 0 }
            let speed = 5 + Double(lane) * 1.7, spot = (Double(i) - t * speed - Double(lane) * 7).truncatingRemainder(dividingBy: 13), at = spot < 0 ? spot + 13 : spot
            return count == 0 ? 0.12 : at < 5 ? 0.45 + 0.55 * (at / 5) : 0.06
        case .letter:
            return Self.picture(Self.m, i, j, columns, rows) * (0.62 + 0.38 * max(0, sin(t * 1.8 - Double(i + j) * 0.28)))
        case .field(let disorder):
            let wave = sin(Double(i) * 0.33 + Double(j) * 0.25 - t * 2.1) * 0.65 + sin(Double(i) * 0.2 - Double(j) * 0.55 + t * 1.3) * 0.35
            return max(0, 0.38 + 0.36 * wave - (Self.noise(i, j) < disorder ? 0.35 : 0))
        }
    }
}

@MainActor
private final class BoardMotion: ObservableObject {
    @Published private(set) var resting = false
    private var began = Date(), last: Date?, quietAt = Date().addingTimeInterval(20)
    private var old: Board?, changed = Date()
    private var glow = 0.0
    var pointer: CGPoint?, inside = false

    func wake() { quietAt = Date().addingTimeInterval(20); if resting { last = nil; resting = false } }

    /// Only a different kind of picture gets the sweep. New numbers in the same picture just appear.
    func change(from board: Board, to new: Board) {
        guard board.kind != new.kind else { return }
        old = board; changed = Date(); began = Date()
        wake()
    }

    func advance(_ now: Date) -> (time: Double, old: Board?, sweep: Double, glow: Double) {
        let dt = min(0.1, last.map { now.timeIntervalSince($0) } ?? 0)
        last = now
        glow += ((inside ? 1 : 0) - glow) * (1 - exp(-dt * 9))
        let sweep = now.timeIntervalSince(changed) / 0.75
        if sweep >= 1 { old = nil }
        if now > quietAt, !resting { Task { @MainActor in self.resting = Date() > self.quietAt } }
        return (now.timeIntervalSince(began), old, sweep, glow)
    }
}

extension Board {
    var kind: Int {
        switch self { case .radar: 0; case .bars: 1; case .lines: 2; case .lock(let o): o ? 3 : 4; case .prompt: 5; case .pulse: 6; case .field: 7; case .belts: 8; case .letter: 9 }
    }
}

/// A fixed grid of dots that shows a picture by lighting some of them, like a station sign.
struct DotBoard: View {
    var board: Board
    var color: Color
    var spacing = 10.0
    @StateObject private var motion = BoardMotion()
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.drawsImage) private var drawsImage

    var body: some View {
        Group {
            if still || drawsImage {
                Canvas { draw($0, $1, time: 3, old: nil, sweep: 1, glow: 0) }
            } else {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: motion.resting)) { t in
                    let f = motion.advance(t.date)
                    Canvas { draw($0, $1, time: f.time, old: f.old, sweep: f.sweep, glow: f.glow) }
                }
                .onContinuousHover { phase in
                    if case .active(let p) = phase { motion.pointer = p; motion.inside = true } else { motion.inside = false }
                    motion.wake()
                }
            }
        }
        .onChange(of: board) { old, new in motion.change(from: old, to: new) }
        .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, time: Double, old: Board?, sweep: Double, glow: Double) {
        let columns = Int(size.width / spacing), rows = Int(size.height / spacing), front = sweep * Double(columns + 8) - 4
        var layers = [Path](repeating: Path(), count: 13)
        for i in 0..<columns {
            for j in 0..<rows {
                var v = (Double(i) > front ? old : nil).map { $0.level(i, j, columns, rows, time + 9) } ?? board.level(i, j, columns, rows, time)
                if old != nil { v = max(v, exp(-pow((Double(i) - front) / 1.6, 2))) }
                let c = CGPoint(x: (Double(i) + 0.5) * spacing, y: (Double(j) + 0.5) * spacing)
                if glow > 0.01, let q = motion.pointer { v = max(v, exp(-pow(hypot(c.x - q.x, c.y - q.y) / 26, 2)) * 0.9 * glow) }
                v = min(1, max(0, v))
                let r = spacing * (0.12 + 0.24 * v)
                layers[Int(((0.13 + 0.87 * v) * 12).rounded())].addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            }
        }
        for (n, p) in layers.enumerated().dropFirst() where !p.isEmpty { context.fill(p, with: .color(color.opacity(Double(n) / 12))) }
    }
}
