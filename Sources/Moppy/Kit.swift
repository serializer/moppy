import SwiftUI
import MoppyCore

/// Items rise into place one after another when a page opens.
struct Rise: ViewModifier {
    var n: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.drawsImage) private var drawsImage
    func body(content: Content) -> some View {
        content.opacity(shown || drawsImage ? 1 : 0).offset(y: shown || drawsImage || still ? 0 : 14)
            .onAppear { withAnimation(still ? .easeOut(duration: 0.15) : .spring(duration: 0.5, bounce: 0.2).delay(Double(min(n, 14)) * 0.035)) { shown = true } }
    }
}

extension View {
    func rise(_ n: Int) -> some View { modifier(Rise(n: n)) }
}

/// A surface that lifts a little under the pointer. It must not handle taps itself, or a button around it never gets them.
struct Tile<Content: View>: View {
    var dimmed = false
    @ViewBuilder var content: (Bool) -> Content
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content(hovering)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(14)
            .background(.primary.opacity(hovering ? 0.085 : 0.045), in: shape)
            .opacity(dimmed ? 0.55 : 1)
            .offset(y: hovering && !still ? -2 : 0)
            .contentShape(shape)
            .onHover { hovering = $0 }
            .animation(.spring(duration: 0.3, bounce: 0.25), value: hovering)
            .animation(.easeOut(duration: 0.25), value: dimmed)
    }
}

/// Lays items out in lines, moving to the next when one is full.
struct Flow: Layout {
    var gap = 8.0
    private func place(_ views: Subviews, _ width: Double) -> (points: [CGPoint], size: CGSize) {
        var x = 0.0, y = 0.0, line = 0.0, points: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + gap; line = 0 }
            points.append(CGPoint(x: x, y: y)); x += s.width + gap; line = max(line, s.height)
        }
        return (points, CGSize(width: width, height: y + line))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(subviews, proposal.width ?? 600).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(subviews, b.width).points) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
}

/// Dots running between Moppy and an agent. They flow once the two are connected.
struct LinkLine: View {
    var connected: Bool
    var working: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.drawsImage) private var drawsImage
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || drawsImage || !(connected || working))) { t in
            Canvas { context, size in
                let now = still || drawsImage ? 0.4 : t.date.timeIntervalSinceReferenceDate, n = Int(size.width / 9)
                for i in 0..<n {
                    let x = Double(i) / Double(max(1, n - 1)), head = (now * (working ? 1.4 : 0.6)).truncatingRemainder(dividingBy: 1.3)
                    let lit = connected || working ? exp(-pow((x - head) / 0.13, 2)) : 0, r = 1.4 + 1.4 * lit
                    context.fill(Path(ellipseIn: CGRect(x: (Double(i) + 0.5) * 9 - r, y: size.height / 2 - r, width: r * 2, height: r * 2)),
                                 with: .color(connected || working ? Tone.good.color.opacity(0.35 + 0.65 * lit) : .primary.opacity(0.18)))
                }
            }
        }
        .frame(height: 10).accessibilityHidden(true)
    }
}

struct SectionTitle: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 15, weight: .semibold)) }
}
