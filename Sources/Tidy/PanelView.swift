import SwiftUI
import TidyCore

struct PanelView: View {
    @ObservedObject var model: Model
    var close: () -> Void
    @State private var confirming: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Tidy").font(.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).accessibilityLabel("Close")
            }
            if let h = model.health { score(h) }
            readings
            Divider()
            if model.findings.isEmpty {
                Text("Nothing needs your attention.").foregroundStyle(.secondary)
            }
            ForEach(model.findings) { f in
                row(f)
                if f.id != model.findings.last?.id { Divider() }
            }
            if let last = model.log.first {
                Divider()
                Text(last).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .help(model.log.prefix(15).joined(separator: "\n"))
            }
            Divider()
            HStack {
                Toggle("Clean up automatically", isOn: $model.automatic)
                    .help("Stops Gradle after 30 idle minutes and Crashlytics uploads stuck for a day.")
                Spacer()
                Menu {
                    Toggle("Open at login", isOn: Binding(get: { model.atLogin }, set: { model.setLogin($0) }))
                    Button("Check now") { model.scan() }
                    Divider()
                    Button("Quit Tidy") { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            }
            .toggleStyle(.checkbox).font(.callout)
        }
        .padding(16)
        .frame(width: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator))
    }

    private func score(_ h: Health) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(h.score)").font(.system(size: 40, weight: .semibold)).monospacedDigit()
            VStack(alignment: .leading, spacing: 2) {
                Text(h.label).fontWeight(.medium)
                    .foregroundStyle(h.score >= 80 ? Color.green : h.score >= 60 ? .orange : .red)
                Text(h.reason).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .help("Out of 100. Swap, memory pressure, heat, leftovers, and five-minute CPU and GPU averages lower it.")
    }

    private var readings: some View {
        let r = model.reading
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            reading("Memory", percent(r.memory), r.topMemory)
            reading("Swap", gb(r.swap), nil)
            reading("CPU", percent(r.cpu), r.topCPU)
            reading("GPU", percent(r.gpu), nil)
            reading("Network", "↓ \(rate(r.down))", "↑ \(rate(r.up))" + (r.topNetwork.map { ", \($0)" } ?? ""))
        }
        .font(.callout)
    }

    private func reading(_ name: String, _ value: String, _ detail: String?) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
            Text(detail ?? "").foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
        }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    private func row(_ f: Finding) -> some View {
        let asking = confirming == f.id
        return VStack(alignment: .leading, spacing: 4) {
            Text(f.title).fontWeight(.medium)
            Text(asking ? f.confirm ?? "" : f.detail).font(.callout).foregroundStyle(.secondary)
            HStack {
                if let label = f.button {
                    Button(label) {
                        if f.confirm != nil, !asking { confirming = f.id } else { confirming = nil; model.perform(f) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(asking ? .red : .accentColor)
                    .disabled(model.working != nil)
                }
                Button(asking ? "Cancel" : canKeep(f) ? "Keep" : "Not today") {
                    if asking { confirming = nil } else { model.snooze(f) }
                }
                if model.working == f.id { ProgressView().controlSize(.small) }
            }
            .controlSize(.small).padding(.top, 4)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "Keep" is permanent. Everything else comes back tomorrow.
    private func canKeep(_ f: Finding) -> Bool {
        switch f.action {
        case .deleteSimulator, .stopLeftover: return true
        default: return false
        }
    }
}
