import SwiftUI

enum Tone {
    case good, fair, strained

    init(score: Int) { self = score >= 80 ? .good : score >= 60 ? .fair : .strained }

    var color: Color {
        switch self {
        case .good: Self.pair(dark: (0.42, 0.88, 0.71), light: (0.04, 0.50, 0.37))
        case .fair: Self.pair(dark: (1.00, 0.76, 0.40), light: (0.68, 0.40, 0.02))
        case .strained: Self.pair(dark: (1.00, 0.53, 0.47), light: (0.78, 0.20, 0.17))
        }
    }

    private static func pair(dark: (Double, Double, Double), light: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) {
            let c = $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

struct PillStyle: ButtonStyle {
    enum Kind { case primary, quiet, danger }
    var kind: Kind

    func makeBody(configuration: Configuration) -> some View { Pill(kind: kind, configuration: configuration) }

    private struct Pill: View {
        var kind: Kind
        var configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
                .foregroundStyle(text)
                .padding(.horizontal, 12).frame(height: 26)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .opacity(enabled ? 1 : 0.45)
                .onHover { hovering = $0 }
                .animation(.spring(duration: 0.22), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
        }

        private var text: Color {
            switch kind {
            case .primary, .danger: Color(nsColor: .windowBackgroundColor)
            case .quiet: .primary
            }
        }

        private var fill: Color {
            switch kind {
            case .primary: .primary.opacity(hovering ? 1 : 0.88)
            case .danger: Tone.strained.color.opacity(hovering ? 1 : 0.9)
            case .quiet: .primary.opacity(hovering ? 0.16 : 0.08)
            }
        }
    }
}

/// The system switch turns grey in a window without focus, and this panel doesn't take focus when it appears.
struct SwitchStyle: ToggleStyle {
    var showsLabel = true
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                Capsule().fill(configuration.isOn ? Tone.good.color : .primary.opacity(0.18))
                    .frame(width: 30, height: 18)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).shadow(color: .black.opacity(0.2), radius: 1, y: 0.5).padding(2)
                    }
                if showsLabel { configuration.label }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(duration: 0.28, bounce: 0.2), value: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Icon(configuration: configuration) }

    private struct Icon: View {
        var configuration: Configuration
        @State private var hovering = false
        var body: some View {
            configuration.label
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(.primary.opacity(hovering ? 0.12 : 0), in: Circle())
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.9 : 1)
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.15), value: hovering)
        }
    }
}

/// The last few minutes of one reading.
struct Sparkline: View {
    var values: [Double]
    /// The value that reaches the top. Percentages use 1, so a calm line looks calm.
    var ceiling: Double
    var color: Color

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let step = (size.width - 4) / Double(values.count - 1)
            let points = values.enumerated().map { i, v in
                CGPoint(x: Double(i) * step, y: size.height - 2 - min(1, max(0, v / max(ceiling, 0.0001))) * (size.height - 4))
            }
            var line = Path()
            line.move(to: points[0])
            for (a, b) in zip(points, points.dropFirst()) {
                let mid = (a.x + b.x) / 2
                line.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
            }
            var area = line
            area.addLine(to: CGPoint(x: points.last!.x, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.28), color.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            let end = points.last!
            context.fill(Path(ellipseIn: CGRect(x: end.x - 1.9, y: end.y - 1.9, width: 3.8, height: 3.8)), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

/// A tick that draws itself when something has been cleaned up.
struct DoneMark: View {
    var color: Color
    var drawnAlready = false
    @State private var drawn = 0.0
    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 3, y: 9.5)); p.addLine(to: CGPoint(x: 7, y: 13.5)); p.addLine(to: CGPoint(x: 15, y: 4.5))
        }
        .trim(from: 0, to: drawnAlready ? 1 : drawn)
        .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        .frame(width: 18, height: 18)
        .onAppear { withAnimation(.easeOut(duration: 0.35)) { drawn = 1 } }
        .accessibilityLabel("Done")
    }
}
