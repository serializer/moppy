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
                Text("Swap \(gb(model.swap))").font(.callout).monospacedDigit().foregroundStyle(.secondary)
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).accessibilityLabel("Close")
            }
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
                Button(asking ? "Cancel" : isNewSimulator(f) ? "Keep" : "Not today") {
                    if asking { confirming = nil } else { model.snooze(f) }
                }
                if model.working == f.id { ProgressView().controlSize(.small) }
            }
            .controlSize(.small).padding(.top, 4)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func isNewSimulator(_ f: Finding) -> Bool {
        if case .deleteSimulator = f.action { return true }
        return false
    }
}
