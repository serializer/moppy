import SwiftUI
import MoppyCore

/// Automations written as sentences. The parts you can change are the controls.
struct AutomationList: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.automatic, model.automations.contains(where: { $0.mode == .auto }) {
                HStack(spacing: 10) {
                    Text("Automatic cleanup is off, so these all ask first.").font(.system(size: 13)).foregroundStyle(.secondary)
                    Button("Turn on") { model.automatic = true }.buttonStyle(PillStyle(kind: .quiet))
                }
            }
            ForEach(Array(model.automations.enumerated()), id: \.element.id) { n, a in
                AutomationCard(model: model, a: Binding(get: { model.automations.first { $0.id == a.id } ?? a }, set: { new in
                    if let i = model.automations.firstIndex(where: { $0.id == a.id }) { model.automations[i] = new }
                })).rise(n).transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            let left = Automation.presets.filter { p in !model.automations.contains { $0.name == p.name } }
            if !left.isEmpty {
                SectionTitle(model.automations.isEmpty ? "Start with one of these" : "Add another").padding(.top, model.automations.isEmpty ? 0 : 18)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(Array(left.enumerated()), id: \.element.name) { n, p in preset(p).rise(n + model.automations.count) }
                }
            }
            if !model.paused.isEmpty {
                SectionTitle("Paused").padding(.top, 18)
                ForEach(model.paused) { PausedRow(model: model, p: $0) }
            }
        }
        .animation(.spring(duration: 0.42, bounce: 0.15), value: model.automations.map(\.id))
        .animation(.spring(duration: 0.4), value: model.paused.map(\.id))
    }

    private func preset(_ p: Automation) -> some View {
        Button {
            var a = p; a.id = UUID()
            model.add(a)
        } label: {
            Tile { hovering in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: p.when.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(Tone.good.color).symbolEffect(.bounce, value: hovering).frame(width: 24, height: 22)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.name).font(.system(size: 14, weight: .semibold))
                        Text(p.whenText.prefix(1).uppercased() + p.whenText.dropFirst() + ", " + p.what.names + ".").font(.system(size: 12)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(hovering ? 90 : 0)).padding(.top, 3)
                }
            }
        }
        .buttonStyle(.plain).accessibilityLabel("Add \(p.name)")
    }
}

private struct AutomationCard: View {
    @ObservedObject var model: Model
    @Binding var a: Automation

    var body: some View {
        let now = model.preview(a)
        Tile(dimmed: !a.isOn) { hovering in
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: a.when.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Tone.good.color)
                    Text(a.name).font(.system(size: 14, weight: .semibold))
                    if let who = a.author { Text("by \(who)").font(.system(size: 12)).foregroundStyle(.secondary) }
                    if let e = a.expires { Text("until \(e.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 12)).foregroundStyle(.secondary) }
                    Spacer()
                    Button { model.remove(a) } label: { Image(systemName: "trash") }.buttonStyle(IconButtonStyle()).opacity(hovering ? 1 : 0.35).help("Delete").accessibilityLabel("Delete \(a.name)")
                    Toggle(a.name, isOn: $a.isOn).toggleStyle(SwitchStyle(showsLabel: false))
                }
                Flow(gap: 7) {
                    when
                    Text(a.mode == .ask ? "offer to stop" : "stop").word()
                    ForEach(Automation.allowed) { f in thing(f) }
                    Picker("", selection: $a.mode) { Text("asking me first").tag(Automation.Mode.ask); Text("without asking").tag(Automation.Mode.auto) }.pill()
                }
                Text(now.isEmpty ? "Nothing to clean up right now." : "Would stop now: \(now.map(\.title).joined(separator: ", ")).")
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2).contentTransition(.opacity)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .animation(.spring(duration: 0.3), value: a)
    }

    @ViewBuilder private var when: some View {
        Picker("", selection: Binding(get: { a.when.kind }, set: { a.when = .standard($0) })) {
            Text("Every day").tag(0); Text("Once idle").tag(1); Text("When an agent session ends").tag(2); Text("When your Mac is strained").tag(3)
        }.pill()
        if case .daily(let h, let m) = a.when {
            Text("at").word()
            let now = h * 60 + m
            Picker("", selection: Binding(get: { now }, set: { a.when = .daily(hour: $0 / 60, minute: $0 % 60) })) {
                ForEach(Array(Set(stride(from: 0, to: 1440, by: 30)).union([now])).sorted(), id: \.self) { Text(clock($0)).tag($0) }
            }.pill()
        }
        if case .idle(let h) = a.when {
            Text("for").word()
            Picker("", selection: Binding(get: { h }, set: { a.when = .idle(hours: $0) })) { ForEach(Array(Set([1, 2, 4, 8, 24, h])).sorted(), id: \.self) { Text("\($0) hour\($0 == 1 ? "" : "s")").tag($0) } }.pill()
        }
    }

    private func clock(_ minutes: Int) -> String {
        (Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()).formatted(date: .omitted, time: .shortened)
    }

    private func thing(_ f: Feature) -> some View {
        let on = a.what.contains(f)
        return Button {
            if on { if a.what.count > 1 { a.what.remove(f) } } else { a.what.insert(f) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: f.symbol).font(.system(size: 11, weight: .medium))
                Text(f.short).font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(on ? AnyShapeStyle(Tone.good.color) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 11).frame(height: 28)
            .background(on ? AnyShapeStyle(Tone.good.color.opacity(0.16)) : AnyShapeStyle(.primary.opacity(0.04)), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private extension View {
    func word() -> some View { font(.system(size: 13)).foregroundStyle(.secondary).frame(height: 28) }
}
private extension Picker {
    func pill() -> some View { labelsHidden().pickerStyle(.menu).buttonStyle(.borderless).fixedSize().padding(.horizontal, 6).frame(height: 28).background(.primary.opacity(0.08), in: Capsule()) }
}

extension Automation.When {
    var kind: Int { switch self { case .daily: 0; case .idle: 1; case .sessionEnds: 2; case .strained: 3 } }
    static func standard(_ kind: Int) -> Self { [.daily(hour: 19, minute: 0), .idle(hours: 2), .sessionEnds, .strained][kind] }
    var symbol: String { switch self { case .daily: "sunset"; case .idle: "moon.zzz"; case .sessionEnds: "terminal"; case .strained: "gauge.with.dots.needle.67percent" } }
}

private extension Feature {
    var short: String {
        switch self { case .servers: "dev servers"; case .leftovers: "leftovers"; case .builds: "build tools"; case .simulators: "simulators"; case .docker: "containers"; case .worktrees: "worktrees"; default: title.lowercased() }
    }
}
private extension Set<Feature> {
    var names: String { ListFormatter.localizedString(byJoining: Automation.allowed.filter(contains).map(\.short)) }
}
