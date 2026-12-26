import SwiftUI
import MoppyCore

/// What's using memory, and what you can do about it.
struct MemoryList: View {
    @ObservedObject var model: Model
    var tone: Tone
    var large = false

    var body: some View {
        let rows = model.memoryRows, most = Double(rows.first?.user.memory ?? 1)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if large { SectionTitle("What's using memory") } else { Text("What's using memory").font(.system(size: 13, weight: .semibold)) }
                if let t = model.tight, model.reading.pressure < 2 {
                    Text(t.sentence(t.at.formatted(date: .omitted, time: .shortened))).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(rows, id: \.user.id) { StopRow(model: model, name: $0.user.name, detail: $0.user.detail, stands: $0.user.change >= MemoryUser.notable, action: $0.action, share: Double($0.user.memory) / most, tone: tone) }
            if rows.isEmpty { Text("Taking the first readings.").font(.system(size: 12)).foregroundStyle(.secondary) }
            HStack(spacing: 8) {
                Text("Includes compressed memory.").font(.system(size: 11)).foregroundStyle(.secondary)
                    .help("macOS squeezes or swaps memory that isn't in use, so these can add up to more than your Mac has.")
                Spacer(minLength: 0)
                Button("Activity Monitor") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")) }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Things you'd otherwise only find in Activity Monitor.
struct HiddenList: View {
    @ObservedObject var model: Model
    var tone: Tone
    var large = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if large { SectionTitle("Running without a window") } else { Text("Running without a window").font(.system(size: 13, weight: .semibold)) }
            ForEach(model.hiddenRows) { StopRow(model: model, name: $0.name, detail: $0.detail, action: $0.stop, tone: tone) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One thing with a button that asks before it acts.
private struct StopRow: View {
    @ObservedObject var model: Model
    var name: String, detail: String
    /// Draws the detail in the panel's colour.
    var stands = false
    var action: Finding?
    /// How long its bar is, from 0 to 1.
    var share: Double?
    var tone: Tone
    @State private var asking = false
    @Environment(\.accessibilityReduceMotion) private var still

    private func change(_ on: Bool) { withAnimation(still ? .easeOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.15)) { asking = on } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                    Text(detail).font(.system(size: 12)).monospacedDigit().foregroundStyle(stands ? AnyShapeStyle(tone.color) : AnyShapeStyle(.secondary))
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let action {
                    if model.done == action.id { DoneMark(color: tone.color) }
                    else if model.working == action.id { ProgressView().controlSize(.small) }
                    else if !asking {
                        Button(action.button ?? "") { change(true) }.buttonStyle(PillStyle(kind: .quiet)).disabled(model.working != nil)
                            .accessibilityLabel("\(action.button ?? "") \(name)")
                    }
                }
            }
            if asking, let action {
                Text(action.confirm ?? "").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button(action.button ?? "") { change(false); model.perform(action) }.buttonStyle(PillStyle(kind: .danger)).disabled(model.working != nil)
                    Button("Cancel") { change(false) }.buttonStyle(PillStyle(kind: .quiet))
                }
            }
            if let share {
                Capsule().fill(.primary.opacity(0.08)).frame(height: 3)
                    .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(tone.color.opacity(0.75)).frame(width: max(3, g.size.width * share)) } }
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Keeps things that only free disk space apart from what's slowing your Mac.
struct DiskTitle: View {
    var large = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if large { SectionTitle("Disk space") } else { Text("Disk space").font(.system(size: 13, weight: .semibold)) }
            Text("These free storage, not memory. They don't affect your score.").font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
