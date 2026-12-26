import SwiftUI
import MoppyCore

/// The last hour in four lanes on one time axis. Pointing at it shows what was happening then.
struct Timeline: View {
    var history: [Reading]
    var color: Color
    @State private var at: Double?

    private struct Lane { var name: String, value: (Reading) -> String, height: (Reading) -> Double, app: (Reading) -> String? }

    private var lanes: [Lane] {
        let most = max(1e6, history.map { $0.down + $0.up }.max() ?? 0)
        return [
            Lane(name: "Memory", value: { "\(Int($0.memory * 100))%" }, height: { $0.memory }, app: { $0.topMemory }),
            Lane(name: "CPU", value: { "\(Int($0.cpu * 100))%" }, height: { $0.cpu }, app: { $0.topCPU }),
            Lane(name: "GPU", value: { "\(Int($0.gpu * 100))%" }, height: { $0.gpu }, app: { _ in nil }),
            Lane(name: "Network", value: { rate($0.down + $0.up) }, height: { ($0.down + $0.up) / most }, app: { $0.topNetwork }),
        ]
    }

    private func reading(_ fraction: Double?) -> Reading? {
        guard let fraction, let first = history.first, let last = history.last else { return history.last }
        let t = first.at.addingTimeInterval(last.at.timeIntervalSince(first.at) * fraction)
        return history.min { abs($0.at.timeIntervalSince(t)) < abs($1.at.timeIntervalSince(t)) }
    }

    var body: some View {
        let r = reading(at)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("What's been happening").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(at == nil ? "Now" : r?.at.formatted(date: .omitted, time: .standard) ?? "").font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            }
            ForEach(lanes, id: \.name) { lane in
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(lane.name).font(.system(size: 12)).foregroundStyle(.secondary)
                        Text(r.map(lane.value) ?? "–").font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    .frame(width: 84, alignment: .leading)
                    chart(lane).frame(height: 40)
                    Text(r.flatMap(lane.app) ?? "").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(width: 128, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func chart(_ lane: Lane) -> some View {
        GeometryReader { g in
            Canvas { context, size in
                guard history.count > 1, let first = history.first, let last = history.last else { return }
                let span = max(1, last.at.timeIntervalSince(first.at))
                let points = history.map { CGPoint(x: $0.at.timeIntervalSince(first.at) / span * size.width, y: size.height - 2 - min(1, max(0, lane.height($0))) * (size.height - 5)) }
                var line = Path(); line.addLines(points)
                var area = line
                area.addLine(to: CGPoint(x: size.width, y: size.height)); area.addLine(to: CGPoint(x: 0, y: size.height))
                context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.3), color.opacity(0.02)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                if let at, let r = reading(at), let n = history.firstIndex(of: r) {
                    let p = points[n]
                    context.stroke(Path { $0.move(to: CGPoint(x: p.x, y: 0)); $0.addLine(to: CGPoint(x: p.x, y: size.height)) }, with: .color(.primary.opacity(0.35)), lineWidth: 1)
                    context.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(color))
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { if case .active(let p) = $0 { at = min(1, max(0, p.x / max(1, g.size.width))) } else { at = nil } }
        }
    }
}
