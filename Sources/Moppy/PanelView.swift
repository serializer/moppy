import SwiftUI
import MoppyCore

struct PanelView: View {
    @ObservedObject var model: Model
    /// Set only when drawing an image.
    var fixed: FieldFrame?
    var resized: (CGSize) -> Void = { _ in }
    var settings: () -> Void = {}
    var close: () -> Void
    @State private var listHeight = 0.0
    /// Goes up when the pointer enters or leaves the panel, which keeps the dots moving.
    @State private var interest = 0
    /// Set once you open or close the memory list yourself. Until then it opens when memory matters.
    @State private var memoryChoice: Bool?
    private var showsMemory: Bool { memoryChoice ?? model.memoryMatters }
    @Environment(\.accessibilityReduceMotion) private var still

    static let width = 360.0, smallWidth = 290.0, margin = 24.0
    private let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    private var tone: Tone { Tone(score: model.health?.score ?? 100) }
    private var spring: Animation { still ? .easeOut(duration: 0.15) : .spring(duration: 0.45, bounce: 0.18) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            hero
            if model.expanded {
                Group {
                    readings.padding(.horizontal, 20).padding(.bottom, 18)
                    if fixed == nil {
                        ScrollView {
                            list.onGeometryChange(for: Double.self) { $0.size.height } action: { h in
                                if listHeight == 0 { withAnimation(spring) { listHeight = h } } else { listHeight = h }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(height: min(listHeight, 380))
                    } else {
                        list
                    }
                    footer
                }
                .frame(width: Self.width).transition(.opacity)
            } else {
                small.frame(width: Self.smallWidth).transition(.opacity)
            }
        }
        .frame(width: model.expanded ? Self.width : Self.smallWidth, alignment: .top)
        .onHover { _ in interest += 1 }
        .modifier(Surface(shape: shape, flat: fixed != nil))
        .animation(spring, value: model.findings)
        .animation(spring, value: model.servers.map(\.id))
        .animation(spring, value: model.hiddenRows.map(\.id))
        .animation(spring, value: model.asks.waiting.map(\.id))
        .animation(spring, value: model.done)
        .animation(spring, value: showsMemory)
        .animation(spring, value: model.expanded)
        .animation(.easeInOut(duration: 0.6), value: tone)
        .padding(Self.margin)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resized($0) }
        .onExitCommand(perform: close)
    }

    // MARK: Small

    /// Only how much there is to do. Anything waiting for your answer still shows in full.
    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.asks.waiting) { a in VStack(spacing: 0) { line; askRow(a) }.transition(leaving) }
            ForEach(model.findings.filter { $0.id.hasPrefix("auto-") }) { row($0) }
            line
            Button { model.expanded = true } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(count).font(.system(size: 13, weight: .semibold)).contentTransition(.numericText())
                        if let also { Text(also).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20).padding(.vertical, 14).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Show everything").accessibilityHint("Shows everything")
        }
    }

    private var count: String {
        let n = model.findings.count
        return n == 0 ? "Nothing needs your attention" : "\(n) thing\(n == 1 ? "" : "s") to look at"
    }

    private var also: String? {
        if model.memoryMatters, let u = model.memoryUsers.first { return "\(u.name) is using the most memory, \(size(u.memory))." }
        let hidden = model.hiddenRows.count, servers = model.servers.count
        let parts = (servers > 0 ? ["\(servers) dev server\(servers == 1 ? "" : "s")"] : []) + (hidden > 0 ? ["\(hidden) without a window"] : [])
        return parts.isEmpty ? nil : "Running: " + parts.joined(separator: ", ")
    }

    // MARK: Score

    private var hero: some View {
        let score = model.health?.score, large = model.expanded
        return ZStack(alignment: .bottomLeading) {
            DotFieldView(disorder: Double(100 - (score ?? 100)) / 100, sweeps: model.sweeps, color: tone.color,
                         visible: model.shown, interest: interest, fixed: fixed)
            VStack(alignment: .leading, spacing: 0) {
                Text(score.map(String.init) ?? "–")
                    .font(.system(size: large ? 64 : 46, weight: .semibold, design: .rounded)).monospacedDigit().tracking(large ? -2 : -1.4)
                    .contentTransition(.numericText(value: Double(score ?? 0)))
                    .animation(spring, value: score)
                Text(model.health?.label ?? "Checking").font(.system(size: 15, weight: .semibold)).foregroundStyle(tone.color)
                Text(model.health?.reason ?? "Taking the first readings.")
                    .font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 2)
            }
            .padding(.horizontal, 20).padding(.bottom, large ? 18 : 14)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
        }
        .frame(height: large ? 164 : 122)
        .contentShape(Rectangle())
        .onTapGesture { if !large { model.expanded = true } }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 0) {
                if large {
                    Button { model.expanded = false } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(IconButtonStyle()).help("Show less").accessibilityLabel("Show less").transition(.opacity)
                }
                Button(action: close) { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle()).help("Close").accessibilityLabel("Close")
            }
            .padding(10)
        }
    }

    // MARK: Readings

    private var readings: some View {
        let r = model.reading, h = Array(model.history.suffix(40))
        let traffic = h.map { $0.down + $0.up }
        return VStack(spacing: 9) {
            Button { memoryChoice = !showsMemory } label: {
                HStack(spacing: 6) {
                    reading("Memory", "\(percent(r.memory))", h.map(\.memory), 1, model.memoryUsers.first?.name)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(showsMemory ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(showsMemory ? "Hide what's using memory" : "Show what's using memory")
            .accessibilityHint(showsMemory ? "Hides what's using memory" : "Shows what's using memory")
            reading("Swap", gb(r.swap), h.map { Double($0.swap) / Double($0.ram) }, 0.5, nil)
            reading("CPU", percent(r.cpu), h.map(\.cpu), 1, r.topCPU)
            reading("GPU", percent(r.gpu), h.map(\.gpu), 1, nil)
            reading("Network", rate(r.down + r.up), traffic, max(1e6, traffic.max() ?? 0), r.topNetwork)
                .help("Down \(rate(r.down)), up \(rate(r.up))")
        }
        .font(.system(size: 13))
    }

    private func reading(_ name: String, _ value: String, _ values: [Double], _ ceiling: Double, _ detail: String?) -> some View {
        HStack(spacing: 0) {
            Text(name).foregroundStyle(.secondary).frame(width: 66, alignment: .leading)
            Text(value).monospacedDigit().frame(width: 76, alignment: .leading)
            Sparkline(values: values, ceiling: ceiling, color: tone.color).frame(width: 60, height: 18)
            Text(detail ?? "").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 10)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Things to clean up

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.asks.waiting) { a in
                VStack(spacing: 0) { line; askRow(a) }.transition(leaving)
            }
            if showsMemory {
                MemoryList(model: model, tone: tone).padding(.horizontal, 20).padding(.vertical, 16).overlay(alignment: .top) { line }.transition(.opacity)
            }
            ForEach(model.findings.filter { !$0.isDisk }) { row($0) }
            if model.findings.contains(where: \.isDisk) {
                VStack(spacing: 0) {
                    line
                    DiskTitle().padding(.horizontal, 20).padding(.top, 16)
                }
                .transition(leaving)
                ForEach(Array(model.findings.filter(\.isDisk).enumerated()), id: \.element.id) { n, f in row(f, lined: n > 0) }
            }
            if model.findings.isEmpty, model.asks.waiting.isEmpty {
                VStack(spacing: 0) {
                    line
                    Text("Nothing needs your attention.").font(.system(size: 13)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 16)
                }
                .transition(.opacity)
            }
            if !model.paused.isEmpty {
                VStack(alignment: .leading, spacing: 12) { ForEach(model.paused) { PausedRow(model: model, p: $0) } }
                    .padding(.horizontal, 20).padding(.vertical, 16).overlay(alignment: .top) { line }.transition(leaving)
            }
            if !model.hiddenRows.isEmpty {
                HiddenList(model: model, tone: tone).padding(.horizontal, 20).padding(.vertical, 16).overlay(alignment: .top) { line }.transition(leaving)
            }
            if !model.servers.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Dev servers").font(.system(size: 13, weight: .semibold))
                    ForEach(model.servers) { serverRow($0).transition(leaving) }
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .overlay(alignment: .top) { line }
            }
        }
    }

    private func row(_ f: Finding, lined: Bool = true) -> some View {
        VStack(spacing: 0) {
            if lined { line }
            FindingRow(model: model, f: f, tone: tone, fixed: fixed != nil).padding(.horizontal, 20)
        }
        .transition(leaving)
    }

    private var line: some View { Rectangle().fill(.primary.opacity(0.08)).frame(height: 1).padding(.horizontal, 20) }

    private var leaving: AnyTransition {
        still ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: -8)),
                                       removal: .opacity.combined(with: .offset(x: 40)))
    }

    /// A request from a coding agent. Its own words are quoted, so they can't be mistaken for Moppy's.
    private func askRow(_ a: Ask) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkle").font(.system(size: 14, weight: .medium)).foregroundStyle(tone.color).frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(a.agent) asks to clean something up").font(.system(size: 13, weight: .semibold))
                Text(a.item.title + ".").font(.system(size: 12))
                Text("\u{201C}\(a.reason)\u{201D}").font(.system(size: 12)).foregroundStyle(.secondary)
                if let warning = a.item.confirm { Text(warning).font(.system(size: 12)).foregroundStyle(.secondary) }
                HStack(spacing: 8) {
                    Button(a.item.button ?? "Allow") { model.allow(a) }.buttonStyle(PillStyle(kind: .primary))
                    Button("Don't allow") { model.decline(a) }.buttonStyle(PillStyle(kind: .quiet))
                }
                .disabled(model.working != nil)
                .padding(.top, 8)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.vertical, 16)
    }

    private func serverRow(_ v: Server) -> some View {
        let id = "list-\(v.pid)"
        return HStack(spacing: 12) {
            Circle().fill(v.connected ? tone.color : .primary.opacity(0.25)).frame(width: 7, height: 7).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(v.project) on \(portList(v.ports))").font(.system(size: 13)).lineLimit(1)
                Text("\(v.name), \(duration(v.age)), \(v.connected ? "in use" : "not in use")" + (model.origins[v.pid].map { ", by \($0.agent)" } ?? "")).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .lineLimit(2)
            .help("Ports \(v.ports.map(String.init).joined(separator: ", ")). " + (model.origins[v.pid]?.sentence ?? ""))
            Spacer(minLength: 0)
            if model.done == id { DoneMark(color: tone.color) }
            else if model.working == id { ProgressView().controlSize(.small) }
            else {
                Menu {
                    Button("For 1 hour") { model.pause(v, minutes: 60) }
                    Button("For 4 hours") { model.pause(v, minutes: 240) }
                    Button("Until I resume it") { model.pause(v, minutes: nil) }
                } label: { Image(systemName: "pause.fill") }
                    .menuStyle(.button).menuIndicator(.hidden).buttonStyle(IconButtonStyle()).fixedSize().disabled(model.working != nil)
                    .help("Pause").accessibilityLabel("Pause \(v.name) in \(v.project)")
                Button("Stop") { model.stop(v) }.buttonStyle(PillStyle(kind: .quiet)).disabled(model.working != nil)
                    .accessibilityLabel("Stop \(v.name) in \(v.project)")
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            line.padding(.horizontal, -20)
            HStack(spacing: 8) {
                Toggle("Clean up automatically", isOn: $model.automatic).toggleStyle(SwitchStyle())
                    .font(.system(size: 13))
                    .help("Stops Gradle after \(duration(model.limits[.gradle])) idle, and leftovers you've chosen to always stop.")
                Spacer()
                Button { model.measure(); model.scan() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(IconButtonStyle()).help("Check now").accessibilityLabel("Check now")
                Button(action: settings) { Image(systemName: "macwindow") }
                    .buttonStyle(IconButtonStyle()).help("Open Moppy").accessibilityLabel("Open Moppy")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(IconButtonStyle()).help("Quit Moppy").accessibilityLabel("Quit Moppy")
            }
            if let last = model.log.first {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(last.when): \(last.text)").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    UndoButton(model: model, entry: last)
                }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 16)
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}

/// Liquid Glass where macOS has it, a blurred material elsewhere.
private struct Surface: ViewModifier {
    var shape: RoundedRectangle
    /// Images can't capture blur, so they get a solid fill.
    var flat: Bool

    func body(content: Content) -> some View {
        if flat {
            content.background(Color(nsColor: .windowBackgroundColor), in: shape).clipShape(shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.1)))
        } else {
            let base = content.clipShape(shape)
            if #available(macOS 26, *) {
                base.background(Color(nsColor: .windowBackgroundColor).opacity(0.55), in: shape).glassEffect(.regular, in: shape)
            } else {
                base.background(.thickMaterial, in: shape).overlay(shape.strokeBorder(.primary.opacity(0.1)))
                    .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
            }
        }
    }
}

struct UndoButton: View {
    @ObservedObject var model: Model
    var entry: LogEntry
    var body: some View {
        if model.undoing == entry.id { ProgressView().controlSize(.mini) }
        else if model.canUndo(entry) { Button("Undo") { model.undo(entry) }.buttonStyle(PillStyle(kind: .quiet)).accessibilityLabel("Undo: \(entry.text)") }
    }
}

/// One finding with its actions, used in the panel and the main window.
struct FindingRow: View {
    @ObservedObject var model: Model
    var f: Finding
    var tone: Tone
    var fixed = false
    @State private var asking = false
    /// The worktree list is open, and the ones ticked in it.
    @State private var opened = false
    @Environment(\.opensReviews) private var opensReviews
    private var reviewing: Bool { opened || opensReviews }
    @State private var chosen: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var still

    /// Worktrees are chosen one by one. Everything else is one action.
    private var worktrees: [Worktree] { if case .trashWorktrees(let list) = f.action { list } else { [] } }
    private var picked: Finding { worktrees.isEmpty ? f : f.only(chosen) }

    private func change(_ on: Bool) { withAnimation(still ? .easeOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.15)) { asking = on } }

    var body: some View {
        let done = model.done == f.id
        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                if done { DoneMark(color: tone.color, drawnAlready: fixed) } else {
                    Image(systemName: symbol(f)).font(.system(size: 14, weight: .medium))
                        .foregroundStyle(asking ? Tone.strained.color : .secondary)
                }
            }
            .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(f.title).font(.system(size: 13, weight: .semibold))
                Text(asking ? f.confirm ?? "" : f.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                if reviewing { WorktreePicker(list: worktrees, chosen: $chosen, color: tone.color).disabled(asking || model.working != nil).padding(.top, 8).transition(.opacity) }
                HStack(spacing: 8) {
                    if !worktrees.isEmpty, !reviewing {
                        Button("Review") { withAnimation(still ? .easeOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.15)) { opened = true } }.buttonStyle(PillStyle(kind: .primary))
                    } else if let label = worktrees.isEmpty ? f.button : trashLabel {
                        Button {
                            if f.confirm != nil, !asking { change(true) } else { change(false); model.perform(picked); chosen = [] }
                        } label: {
                            HStack(spacing: 6) {
                                if model.working == f.id, !done { ProgressView().controlSize(.mini) }
                                Text(label)
                            }
                        }
                        .buttonStyle(PillStyle(kind: asking ? .danger : .primary))
                        .disabled(!worktrees.isEmpty && picked.worktrees.isEmpty)
                    }
                    if asking, case .stopLeftover(let l) = f.action {
                        Button("Always stop") { change(false); model.alwaysStop(l, f) }.buttonStyle(PillStyle(kind: .quiet))
                            .help("Stops it now, and by itself whenever it's left behind again.")
                    }
                    Button(asking ? "Cancel" : reviewing ? "Close" : canKeep(f) ? "Keep" : "Not today") {
                        if asking { change(false) } else if reviewing { withAnimation(.easeOut(duration: 0.2)) { opened = false; chosen = [] } } else { model.snooze(f) }
                    }
                    .buttonStyle(PillStyle(kind: .quiet))
                    if let link = f.link, !asking {
                        Button(link.title) { NSWorkspace.shared.open(link.url) }
                            .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary).padding(.leading, 4)
                            .help(link.url.host() ?? "").accessibilityHint("Opens a web page")
                    }
                }
                .disabled(model.working != nil)
                .padding(.top, 8)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .opacity(done ? 0.6 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 16)
    }

    private var trashLabel: String {
        let list = picked.worktrees
        return list.isEmpty ? "Move to Trash" : "Move \(list.count) to Trash, \(size(list.reduce(0) { $0 + $1.size }))"
    }

    private func symbol(_ f: Finding) -> String {
        switch f.action {
        case .stop: "hammer"
        case .shutDownSimulator, .deleteSimulator: "iphone"
        case .restartChrome: "globe"
        case .openStorage: "internaldrive"
        case .removeItem: "exclamationmark.triangle"
        case .showCrashes: "bolt.trianglebadge.exclamationmark"
        case .openActivityMonitor: f.id == "upload" ? "arrow.up.circle" : f.id.hasPrefix("leak") ? "chart.line.uptrend.xyaxis" : "cpu"
        case .stopLeftover: "moon.zzz"
        case .quitApp: f.id == "docker" ? "shippingbox" : "macwindow"
        case .stopServer: "network"
        case .stopHidden: "eye.slash"
        case .stopContainer: "shippingbox"
        case .stopHelpers, .stopCustom: "hammer"
        case .stopAgent: "terminal"
        case .trashWorktrees: "arrow.triangle.branch"
        case .closeTabs, .openMemorySaver: "globe"
        case .all: "clock.arrow.2.circlepath"
        case .none: f.id.hasPrefix("many-") ? "square.stack.3d.up" : "memorychip"
        }
    }

    /// "Keep" is permanent. Everything else comes back tomorrow.
    private func canKeep(_ f: Finding) -> Bool {
        switch f.action {
        case .deleteSimulator, .stopLeftover: true
        default: false
        }
    }
}

/// Old worktrees to tick, the biggest first. None are ticked at the start.
private struct WorktreePicker: View {
    var list: [Worktree]
    @Binding var chosen: Set<String>
    var color: Color

    var body: some View {
        let all = Set(list.map(\.path)).isSubset(of: chosen)
        VStack(alignment: .leading, spacing: 0) {
            Button(all ? "Select none" : "Select all") { chosen = all ? [] : Set(list.map(\.path)) }
                .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(color).padding(.bottom, 4)
            ForEach(list) { w in
                let on = chosen.contains(w.path)
                Button { if on { chosen.remove(w.path) } else { chosen.insert(w.path) } } label: {
                    HStack(spacing: 9) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15)).foregroundStyle(on ? AnyShapeStyle(color) : AnyShapeStyle(.tertiary))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(w.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                            Text("Unused for \(duration(w.inactive))").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Text(size(w.size)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(w.path).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct PausedRow: View {
    @ObservedObject var model: Model
    var p: Paused
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "pause.circle").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.system(size: 13)).lineLimit(1)
                Text(p.until.map { "Paused until \($0.formatted(date: .omitted, time: .shortened))" } ?? "Paused").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Resume") { model.resume(p) }.buttonStyle(PillStyle(kind: .quiet)).accessibilityLabel("Resume \(p.name)")
        }
    }
}
