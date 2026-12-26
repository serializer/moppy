import SwiftUI
import MoppyCore

enum SettingsPage: String, CaseIterable, Identifiable {
    case overview = "Overview", features = "Features", automations = "Automations", agents = "Agents", rules = "Rules", storage = "Storage", general = "General", access = "Access", activity = "Activity", about = "About"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.50percent"
        case .features: "square.grid.2x2"
        case .automations: "clock.arrow.2.circlepath"
        case .agents: "terminal"
        case .rules: "book.closed"
        case .storage: "internaldrive"
        case .general: "slider.horizontal.3"
        case .access: "lock.open"
        case .activity: "clock"
        case .about: "info.circle"
        }
    }
    var number: Int { Self.allCases.firstIndex(of: self)! }
}

struct SettingsView: View {
    @ObservedObject var model: Model
    @State var page = SettingsPage.overview
    @State private var forward = true
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.drawsImage) private var drawsImage

    private var tone: Tone { Tone(score: model.health?.score ?? 100) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                header
                content.id(page)
                    .transition(still ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: forward ? 18 : -18)), removal: .opacity))
            }
        }
        .frame(width: 880, height: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
        .onAppear { model.windowOpen = true }
        .onDisappear { model.windowOpen = false }
    }

    private func go(_ p: SettingsPage) {
        guard p != page else { return }
        forward = p.number > page.number
        withAnimation(still ? .easeOut(duration: 0.12) : .spring(duration: 0.38, bounce: 0.12)) { page = p }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 9) {
                Image(nsImage: Mark.menuBar(Mood(score: model.health?.score ?? 100))).renderingMode(.template).foregroundStyle(tone.color)
                Text("Moppy").font(.system(size: 15, weight: .semibold))
            }
            .padding(.leading, 11).padding(.bottom, 16)
            ForEach(SettingsPage.allCases) { p in SidebarItem(page: p, selected: page == p, count: count(p), space: space) { go(p) } }
            Spacer()
            if let h = model.health {
                Button { go(.overview) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("\(h.score)").font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText(value: Double(h.score)))
                        Text(h.label).font(.system(size: 12, weight: .medium)).foregroundStyle(tone.color)
                    }
                    .animation(.spring(duration: 0.4), value: h.score).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.leading, 11).help(h.reason)
            }
        }
        .padding(.horizontal, 12).padding(.top, 46).padding(.bottom, 18).frame(width: 188)
        .background(.primary.opacity(0.035))
    }

    private func count(_ p: SettingsPage) -> Int {
        switch p {
        case .overview: model.findings.count
        case .rules: model.drafts.count
        default: 0
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .bottom, spacing: 24) {
            VStack(alignment: .leading, spacing: 5) {
                Text(page.rawValue).font(.system(size: 30, weight: .semibold)).contentTransition(.opacity)
                Text(summary).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DotBoard(board: board, color: page == .overview ? tone.color : Tone.good.color)
            .frame(width: 320, height: 110)
            .overlay { MopSweep(sweeps: model.sweeps).clipped() }
        }
        .padding(.leading, 32).padding(.trailing, 28).padding(.top, 30).padding(.bottom, 20)
    }

    private var summary: String {
        let on = Feature.allCases.filter(model.isOn).count
        switch page {
        case .overview: return model.health?.reason ?? "Taking the first readings."
        case .features: return "Moppy is looking for \(on) of \(Feature.allCases.count) kinds of clutter."
        case .automations:
            let n = model.automations.filter(\.isOn).count
            return n == 0 ? "Have Moppy clean up on its own terms: at a time, after an agent, or when things get tight." : "\(n) running. They only stop idle things that can be started again."
        case .agents:
            let live = model.work.filter { !$0.ended }.count
            return live == 0 ? "No coding agents are running." : "\(live) session\(live == 1 ? " is" : "s are") running, using \(size(model.work.filter { !$0.ended }.reduce(0) { $0 + $1.memory }))."
        case .rules: return "How \(RuleBook.all.count + model.myRules.count) tools behave, so Moppy knows what's safe to stop."
        case .storage: return "\(size(drawsImage ? 228_000_000_000 : System.freeSpace())) free on this Mac."
        case .general: return "How Moppy opens, and what it does by itself."
        case .access: return "These are optional. Everything else works without them."
        case .activity: return model.log.isEmpty ? "Cleanups appear here." : "What Moppy has done. Most things can be undone for an hour."
        case .about: return "The Mac app that quits what you forgot."
        }
    }

    private var board: Board {
        switch page {
        case .overview: return .field(Double(100 - (model.health?.score ?? 100)) / 100)
        case .features: return .radar(watching: Feature.allCases.filter(model.isOn).count, found: Set(model.findings.map(Feature.of)).count)
        case .automations: return .belts(model.automations.filter(\.isOn).count)
        case .agents: return .prompt
        case .rules: return .lines(6)
        case .storage:
            let most = Double(model.caches.first?.size ?? 1)
            return .bars(model.caches.prefix(8).map { Double($0.size) / most })
        case .general: return .belts(3)
        case .access: return .lock(open: model.projectsFolder != nil && model.watchesTabs && !model.chromeBlocked)
        case .activity: return .pulse(model.history.map(\.cpu))
        case .about: return .field(0)
        }
    }

    @ViewBuilder private var content: some View {
        let inner = VStack(alignment: .leading, spacing: 0) {
            switch page {
            case .overview: Overview(model: model, tone: tone)
            case .features: FeatureList(model: model); ChoiceList(model: model)
            case .automations: AutomationList(model: model)
            case .rules: RuleList(model: model)
            case .storage: StorageList(model: model, storage: model.storage)
            case .general: GeneralList(model: model)
            case .access: AccessList(model: model)
            case .agents: WorkList(model: model); AgentList(model: model).padding(.top, 24)
            case .activity: ActivityList(model: model)
            case .about: AboutList()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 32).padding(.top, 6).padding(.bottom, 32)
        if drawsImage { Color.clear.overlay(alignment: .top) { inner.fixedSize(horizontal: false, vertical: true) }.clipped() }
        else { ScrollView { inner } }
    }
}

private struct SidebarItem: View {
    var page: SettingsPage
    var selected: Bool
    var count: Int
    var space: Namespace.ID
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: page.symbol).font(.system(size: 13, weight: .medium)).frame(width: 18)
                    .foregroundStyle(selected ? AnyShapeStyle(Tone.good.color) : AnyShapeStyle(.secondary)).symbolEffect(.bounce.down, value: selected)
                Text(page.rawValue).font(.system(size: 13, weight: selected ? .semibold : .regular))
                Spacer(minLength: 0)
                if count > 0 { Text("\(count)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Tone.fair.color).contentTransition(.numericText()) }
            }
            .padding(.horizontal, 11).frame(height: 33)
            .background {
                if selected { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(0.1)).matchedGeometryEffect(id: "page", in: space) }
                else if hovering { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(0.045)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .keyboardShortcut(KeyEquivalent(Character("\((page.number + 1) % 10)")), modifiers: .command)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Row<Trailing: View>: View {
    var symbol: String?
    var title: String, detail: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            if let symbol { Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 22) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) { Rectangle().fill(.primary.opacity(0.07)).frame(height: 1) }
    }
}

// MARK: Overview

private struct Overview: View {
    @ObservedObject var model: Model
    var tone: Tone
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Timeline(history: model.history, color: tone.color).rise(0)
            if model.memoryMatters { MemoryList(model: model, tone: tone, large: true).rise(1) }
            VStack(alignment: .leading, spacing: 0) {
                let now = model.findings.filter { !$0.isDisk }, disk = model.findings.filter(\.isDisk)
                if !now.isEmpty || disk.isEmpty { SectionTitle(now.isEmpty ? "Nothing needs your attention" : "Worth a look").rise(1) }
                ForEach(Array(now.enumerated()), id: \.element.id) { n, f in row(f, n + 2) }
                if !disk.isEmpty {
                    DiskTitle(large: true).padding(.top, now.isEmpty ? 0 : 26).rise(now.count + 2)
                    ForEach(Array(disk.enumerated()), id: \.element.id) { n, f in row(f, now.count + n + 3) }
                }
            }
            .animation(.spring(duration: 0.45), value: model.findings)
            if !model.hiddenRows.isEmpty { HiddenList(model: model, tone: tone, large: true).rise(3) }
            if !model.memoryMatters { MemoryList(model: model, tone: tone, large: true).rise(3) }
        }
    }

    private func row(_ f: Finding, _ n: Int) -> some View {
        FindingRow(model: model, f: f, tone: tone)
            .overlay(alignment: .bottom) { Rectangle().fill(.primary.opacity(0.07)).frame(height: 1) }
            .rise(n).transition(.opacity.combined(with: .offset(x: 40)))
    }
}

// MARK: Features

struct FeatureList: View {
    @ObservedObject var model: Model
    var showsLimits = true
    var body: some View {
        if showsLimits, !model.limits.changed.isEmpty {
            HStack(spacing: 10) {
                Text("You've changed \(model.limits.changed.count) of the limits.").font(.system(size: 13)).foregroundStyle(.secondary)
                Button("Use the standard ones") { model.resetLimits() }.buttonStyle(PillStyle(kind: .quiet))
            }
            .padding(.bottom, 12)
        }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(Array(Feature.allCases.enumerated()), id: \.element) { n, f in tile(f).rise(n) }
        }
    }

    private func tile(_ f: Feature) -> some View {
        let on = model.isOn(f), found = model.findings.filter { Feature.of($0) == f }.count
        return Tile(dimmed: !on) { hovering in
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Image(systemName: f.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(on ? AnyShapeStyle(Tone.good.color) : AnyShapeStyle(.secondary))
                        .symbolEffect(.bounce, value: hovering).frame(height: 22)
                    Spacer()
                    if on, found > 0 { Text("\(found) found").font(.system(size: 12, weight: .semibold)).foregroundStyle(Tone.fair.color) }
                    Toggle(f.title, isOn: Binding(get: { model.isOn(f) }, set: { model.set(f, on: $0) })).toggleStyle(SwitchStyle(showsLabel: false))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.title).font(.system(size: 14, weight: .semibold))
                    Text(f.detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if showsLimits, on {
                    let all = Limit.allCases.filter { $0.feature == f }
                    if !all.isEmpty { VStack(spacing: 6) { ForEach(all) { limit($0) } }.padding(.top, 2) }
                }
                if f == .worktrees, on, model.projectsFolder == nil { Button("Search my Mac") { model.searchHome() }.buttonStyle(PillStyle(kind: .quiet)) }
            }
        }
    }

    @ViewBuilder private func limit(_ l: Limit) -> some View {
        HStack {
            Text(l.label).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            if l == .tabs, !model.watchesTabs {
                Button("Turn on") { model.watchesTabs = true }.buttonStyle(PillStyle(kind: .quiet)).help("macOS will ask if Moppy can control Chrome").accessibilityLabel("Watch for unused tabs")
            } else {
                Menu {
                    ForEach(l.choices, id: \.self) { v in
                        Toggle(l.text(v) + (v == l.standard ? " (standard)" : ""), isOn: Binding(get: { model.limits[l] == v }, set: { _ in model.setLimit(l, v) }))
                    }
                } label: {
                    HStack(spacing: 5) { Text(l.text(model.limits[l])); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)) }
                }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(PillStyle(kind: .quiet)).fixedSize()
                .accessibilityLabel("\(l.label) \(l.text(model.limits[l]))")
            }
        }
    }
}

/// Leftovers you've decided about, so a choice can be undone.
private struct ChoiceList: View {
    @ObservedObject var model: Model
    var body: some View {
        let names = model.kept.union(model.always).sorted()
        if !names.isEmpty {
            SectionTitle("Your choices").padding(.top, 28).padding(.bottom, 4)
            ForEach(names, id: \.self) { name in
                Row(title: name, detail: model.always.contains(name) ? "Always stopped when it's left behind." : "Kept running.") {
                    Button("Forget") { model.forget(name) }.buttonStyle(PillStyle(kind: .quiet)).help("Ask about it again")
                }
            }
        }
    }
}

// MARK: Agents

/// Each session with what it started, as branches from one trunk.
private struct WorkList: View {
    @ObservedObject var model: Model
    @State private var open: Set<String> = []
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(model.work.prefix(12).enumerated()), id: \.element.id) { n, w in session(w).rise(n) }
        }
    }

    private func session(_ w: AgentWork) -> some View {
        let all = open.contains(w.id), shown = all ? w.items : Array(w.items.prefix(3)), most = max(1, w.items.first?.memory ?? 1)
        return Tile { _ in
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    Circle().fill(w.ended ? AnyShapeStyle(Tone.fair.color) : AnyShapeStyle(Tone.good.color)).frame(width: 8, height: 8)
                    Text(w.agent).font(.system(size: 14, weight: .semibold))
                    Text([w.project, w.ended ? "ended, but still has things running" : nil].compactMap { $0 }.joined(separator: ", ")).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Text(size(w.memory)).font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { n, item in
                    HStack(spacing: 10) {
                        Path { p in
                            p.move(to: CGPoint(x: 3.5, y: 0)); p.addLine(to: CGPoint(x: 3.5, y: 7))
                            p.addQuadCurve(to: CGPoint(x: 11, y: 13), control: CGPoint(x: 3.5, y: 13))
                            if n < shown.count - 1 { p.move(to: CGPoint(x: 3.5, y: 7)); p.addLine(to: CGPoint(x: 3.5, y: 26)) }
                        }
                        .stroke(.primary.opacity(0.2), lineWidth: 1).frame(width: 14, height: 26)
                        Text(item.name + (item.count > 1 ? " ×\(item.count)" : "")).font(.system(size: 12)).lineLimit(1).truncationMode(.middle).frame(width: 190, alignment: .leading)
                        GeometryReader { g in Capsule().fill(Tone.good.color.opacity(0.55)).frame(width: max(3, g.size.width * Double(item.memory) / Double(most)), height: 4).frame(maxHeight: .infinity) }
                        Text(size(item.memory)).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).frame(width: 62, alignment: .trailing)
                    }
                    .frame(height: 26)
                }
                .padding(.top, 2)
                if w.items.count > 3 {
                    Button(all ? "Show less" : "Show \(w.items.count - 3) more") {
                        withAnimation(.spring(duration: 0.35)) { if all { open.remove(w.id) } else { open.insert(w.id) } }
                    }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(.secondary).padding(.leading, 24).padding(.top, 5)
                }
            }
        }
    }
}

struct AgentList: View {
    @ObservedObject var model: Model
    var title = "Connect"
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !title.isEmpty { SectionTitle(title) }
            Text("Connected agents can check your Mac before they start more work, and clean up things you approve.")
                .font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) { ForEach(Array(AgentLink.allCases.enumerated()), id: \.element) { n, a in link(a).rise(n + 2) } }
            Row(symbol: "bubble.left", title: "Approve in chat",
                detail: "Agents can clean up an item after you say yes in their chat. When this is off, you approve in Moppy's panel.") {
                Toggle("Approve in chat", isOn: $model.trustsAgents).toggleStyle(SwitchStyle(showsLabel: false))
            }
            Row(symbol: "plus.square.on.square", title: "Other agents", detail: "Add this command as an MCP server.") {
                Button("Copy command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("\"\(model.executable)\" --mcp", forType: .string)
                }
                .buttonStyle(PillStyle(kind: .quiet)).help("\(model.executable) --mcp")
            }
        }
        .onAppear { model.refreshLinks() }
    }

    private func link(_ a: AgentLink) -> some View {
        let state = model.links[a]
        return Tile { _ in
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(nsImage: Mark.menuBar()).renderingMode(.template).foregroundStyle(state == .connected ? AnyShapeStyle(Tone.good.color) : AnyShapeStyle(.secondary))
                    LinkLine(connected: state == .connected, working: state == .working)
                    Image(systemName: "terminal").font(.system(size: 14, weight: .medium)).foregroundStyle(state == .connected ? AnyShapeStyle(Tone.good.color) : AnyShapeStyle(.secondary))
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.name).font(.system(size: 14, weight: .semibold))
                        Text(detail(state)).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if state == .ready || state == .failed { Button("Connect") { model.connect(a) }.buttonStyle(PillStyle(kind: .primary)).accessibilityLabel("Connect \(a.name)") }
                }
            }
        }
        .animation(.spring(duration: 0.4), value: state)
    }

    private func detail(_ s: LinkState?) -> String {
        switch s {
        case .connected: "Connected"
        case .missing: "Not installed on this Mac"
        case .failed: "That didn't work. Copy the command."
        case .working: "Connecting"
        case .ready: "Not connected"
        case nil: "Checking"
        }
    }
}

// MARK: Rules

struct RuleList: View {
    @ObservedObject var model: Model
    @State var making = false
    @State private var search = ""
    @State private var chosen: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let m = model.ruleMessage { Text(m).font(.system(size: 12, weight: .medium)).foregroundStyle(Tone.strained.color).padding(.bottom, 10) }
            if !model.drafts.isEmpty { review.padding(.bottom, 22).rise(0) }
            HStack(spacing: 8) {
                SectionTitle("Built in")
                Spacer()
                TextField("Search", text: $search, prompt: Text("Search tools")).textFieldStyle(.plain).font(.system(size: 12)).padding(.horizontal, 11).frame(width: 150, height: 26)
                    .background(.primary.opacity(0.07), in: Capsule())
            }
            Flow { ForEach(Array(tools.enumerated()), id: \.element.name) { n, r in chip(r).rise(n) } }.padding(.top, 12)
            if tools.isEmpty { Text("No tool matches that. You can add a rule for it below.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 4) }
            if let r = RuleBook.all.first(where: { $0.name == chosen }) { about(r).padding(.top, 12).id(r.name).transition(.opacity.combined(with: .offset(y: -8))) }

            HStack(spacing: 8) {
                SectionTitle("Yours")
                Spacer()
                if model.myRules.count > 1 { Button("Share all") { model.exportRules(model.myRules) }.buttonStyle(PillStyle(kind: .quiet)) }
                Button("Import") { model.importRules() }.buttonStyle(PillStyle(kind: .quiet))
                Button("New rule") { withAnimation(.spring(duration: 0.35)) { making = true } }.buttonStyle(PillStyle(kind: .primary)).disabled(making)
            }
            .padding(.top, 30).padding(.bottom, 4)
            if making { RuleForm(model: model) { withAnimation(.spring(duration: 0.3)) { making = false } }.transition(.opacity.combined(with: .offset(y: -10))) }
            ForEach(model.myRules) { r in
                Row(title: r.name, detail: r.note) {
                    HStack(spacing: 8) {
                        Button("Share") { model.exportRules([r]) }.buttonStyle(PillStyle(kind: .quiet)).accessibilityLabel("Share \(r.name)")
                        Button { withAnimation(.spring(duration: 0.3)) { model.removeRule(r) } } label: { Image(systemName: "trash") }.buttonStyle(IconButtonStyle()).help("Delete").accessibilityLabel("Delete \(r.name)")
                    }
                }
                .transition(.opacity.combined(with: .offset(x: 30)))
            }
            if model.myRules.isEmpty, !making {
                Text("None yet. You can also ask a connected agent, for example: \u{201C}Create a Moppy rule for our build server.\u{201D}")
                    .font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.vertical, 8)
            }
        }
    }

    /// Tools running now come first.
    private var tools: [ToolRule] {
        let found = RuleBook.all.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.note.localizedCaseInsensitiveContains(search) }
        return found.filter { model.runningTools.contains($0.name) } + found.filter { !model.runningTools.contains($0.name) }
    }

    private func chip(_ r: ToolRule) -> some View {
        let on = chosen == r.name, running = model.runningTools.contains(r.name)
        return Button { withAnimation(.spring(duration: 0.35, bounce: 0.2)) { chosen = on ? nil : r.name } } label: {
            HStack(spacing: 7) {
                if running { Circle().fill(on ? AnyShapeStyle(.background) : AnyShapeStyle(Tone.good.color)).frame(width: 6, height: 6) }
                Text(r.name).font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(on ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .padding(.horizontal, 13).frame(height: 31).background(on ? AnyShapeStyle(.primary) : AnyShapeStyle(.primary.opacity(0.07)), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).help(running ? "Running now" : "Not running").accessibilityAddTraits(on ? .isSelected : []).accessibilityValue(running ? "Running now" : "")
    }

    private func about(_ r: ToolRule) -> some View {
        Tile { _ in
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(r.note).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    Text(model.runningTools.contains(r.name) ? "Running on your Mac now." : "Not running on your Mac now.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let url = r.source { Button("Documentation") { NSWorkspace.shared.open(url) }.buttonStyle(PillStyle(kind: .quiet)).help(url.absoluteString) }
            }
        }
    }

    /// Shows what each new rule matches before anything is added.
    private var review: some View {
        let good = model.drafts.filter { $0.problem(existing: RuleBook.all + model.myRules) == nil }
        return VStack(alignment: .leading, spacing: 0) {
            Text(model.drafts.count == 1 ? "Add this rule?" : "Add these rules?").font(.system(size: 15, weight: .semibold))
            Text("Moppy asks each time before it stops something because of these. Add rules only from people you trust.")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 3)
            ForEach(Array(model.drafts.enumerated()), id: \.offset) { _, r in
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.name.isEmpty ? "Unnamed" : r.name).font(.system(size: 13, weight: .medium))
                    Text(r.note).font(.system(size: 12)).foregroundStyle(.secondary)
                    Text(looksFor(r)).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    if let p = r.problem(existing: RuleBook.all + model.myRules) {
                        Text("Can't be added. \(p)").font(.system(size: 12, weight: .medium)).foregroundStyle(Tone.strained.color)
                    } else { MatchText(found: model.matches(r)) }
                }
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
            }
            HStack(spacing: 8) {
                if !good.isEmpty { Button(good.count == 1 ? "Add rule" : "Add \(good.count) rules") { model.addRules(good); model.drafts = [] }.buttonStyle(PillStyle(kind: .primary)) }
                Button("Cancel") { model.drafts = [] }.buttonStyle(PillStyle(kind: .quiet))
            }
            .padding(.top, 14)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12)).padding(.top, 16)
    }

    private func looksFor(_ r: ToolRule) -> String {
        ([r.program.map { "program is \($0)" }] + (r.contains ?? []).map { "command has \($0)" }).compactMap { $0 }.joined(separator: ", ")
    }
}

private struct MatchText: View {
    var found: [Proc]
    var body: some View {
        let names = Set(found.map(\.label)).sorted().prefix(3).joined(separator: ", ")
        Text(found.isEmpty ? "Matches nothing running now." : "Matches \(found.count) running now: \(names).")
            .font(.system(size: 12, weight: .medium)).foregroundStyle(found.isEmpty ? Color.secondary : Tone.good.color)
    }
}

private struct RuleForm: View {
    @ObservedObject var model: Model
    var close: () -> Void
    @State private var name = ""
    @State private var note = ""
    @State private var program = ""
    @State private var text = ""
    @State private var source = ""

    private var rule: ToolRule { ToolRule(name: name, note: note, program: program, contains: [text], source: source) }

    var body: some View {
        let problem = rule.problem(existing: RuleBook.all + model.myRules), started = !name.isEmpty || !program.isEmpty || !text.isEmpty
        VStack(alignment: .leading, spacing: 10) {
            field("Name", "Our build server", $name)
            field("What it does", "Stays on after a build, and starts again when needed.", $note)
            field("Program", "buildd", $program)
            field("Command contains", "Optional, such as --serve", $text)
            field("Documentation", "Optional https link", $source)
            if started {
                if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(.secondary) } else { MatchText(found: model.matches(rule)) }
            }
            HStack(spacing: 8) {
                Button("Add rule") { model.addRules([rule]); close() }.buttonStyle(PillStyle(kind: .primary)).disabled(problem != nil)
                Button("Cancel", action: close).buttonStyle(PillStyle(kind: .quiet))
            }
            .padding(.top, 4)
        }
        .padding(16).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12)).padding(.vertical, 8)
    }

    private func field(_ label: String, _ hint: String, _ value: Binding<String>) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 118, alignment: .leading)
            TextField(label, text: value, prompt: Text(hint)).labelsHidden().textFieldStyle(.roundedBorder).font(.system(size: 12))
        }
    }
}

struct AccessList: View {
    @ObservedObject var model: Model

    private var projects: String {
        if model.searchesHome { return "Looking for old worktrees in your whole home folder." }
        if let p = model.projectsFolder { return "Looking for old worktrees in \((p as NSString).abbreviatingWithTildeInPath)." }
        return "Finds old worktrees in all your projects. macOS asks about Documents and Desktop."
    }

    var body: some View {
        Row(symbol: "arrow.triangle.branch", title: "Git projects", detail: projects) {
            HStack(spacing: 8) {
                Button("Choose folder") { model.chooseProjects() }.buttonStyle(PillStyle(kind: .quiet))
                if !model.searchesHome { Button("Search my Mac") { model.searchHome() }.buttonStyle(PillStyle(kind: .primary)) }
            }
        }
        Row(symbol: "globe", title: "Chrome tabs", detail: model.chromeBlocked
            ? "macOS is blocking access. Allow Moppy to control Chrome in Privacy & Security, under Automation."
            : "Lets Moppy see which tabs you use. macOS asks you to confirm. Page addresses aren't stored.") {
            HStack(spacing: 12) {
                if model.chromeBlocked { Button("Open Settings") { model.openAutomationSettings() }.buttonStyle(PillStyle(kind: .quiet)) }
                Toggle("Chrome tabs", isOn: $model.watchesTabs).toggleStyle(SwitchStyle(showsLabel: false))
            }
        }
    }
}

// MARK: General

private struct LoginRow: View {
    @ObservedObject var model: Model
    var body: some View {
        Row(symbol: "power", title: "Open at login", detail: "Keeps the score and cleanup running after a restart.") {
            Toggle("Open at login", isOn: Binding(get: { model.atLogin }, set: { model.setLogin($0) })).toggleStyle(SwitchStyle(showsLabel: false))
        }
    }
}

struct GeneralList: View {
    @ObservedObject var model: Model

    private func choice(_ title: String, _ value: String, _ options: [(name: String, on: Bool, choose: () -> Void)]) -> some View {
        Menu {
            ForEach(options, id: \.name) { o in Toggle(o.name, isOn: Binding(get: { o.on }, set: { _ in o.choose() })) }
        } label: {
            HStack(spacing: 5) { Text(value); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)) }
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(PillStyle(kind: .quiet)).fixedSize().accessibilityLabel("\(title), \(value)")
    }

    var body: some View {
        Row(symbol: "rectangle.expand.vertical", title: "Panel size when it opens", detail: model.startsSmall ? "Shows your score and how many things need a look. Click it to see everything." : "Shows everything. Use the arrow at the top to make it small.") {
            choice("Panel size when it opens", model.startsSmall ? "Small" : "Full", [("Small", model.startsSmall, { model.startsSmall = true }), ("Full", !model.startsSmall, { model.startsSmall = false })])
        }
        Row(symbol: "macwindow.on.rectangle", title: "Open over other windows", detail: model.popupMode.detail) {
            choice("Open over other windows", model.popupMode.title, PopupMode.allCases.map { m in (m.title, model.popupMode == m, { model.popupMode = m }) })
        }
        Row(symbol: "cursorarrow.click", title: "Close when you click outside", detail: model.closesOutside ? "The panel closes when you click anywhere else." : "The panel stays open until you close it.") {
            Toggle("Close when you click outside", isOn: $model.closesOutside).toggleStyle(SwitchStyle(showsLabel: false))
        }
        LoginRow(model: model)
        Row(symbol: "wand.and.stars", title: "Clean up automatically",
            detail: "Stops Gradle after \(duration(model.limits[.gradle])) idle, and leftovers you've chosen to always stop. Everything else waits for you.") {
            Toggle("Clean up automatically", isOn: $model.automatic).toggleStyle(SwitchStyle(showsLabel: false))
        }
    }
}

// MARK: Activity

struct ActivityList: View {
    @ObservedObject var model: Model

    private var days: [(day: Date, entries: [LogEntry])] {
        Dictionary(grouping: model.log) { Calendar.current.startOfDay(for: $0.date) }.map { ($0.key, $0.value) }.sorted { $0.day > $1.day }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(Array(days.enumerated()), id: \.element.day) { n, d in
                VStack(alignment: .leading, spacing: 0) {
                    SectionTitle(Calendar.current.isDateInToday(d.day) ? "Today" : Calendar.current.isDateInYesterday(d.day) ? "Yesterday" : d.day.formatted(date: .long, time: .omitted)).padding(.bottom, 8).rise(n)
                    ForEach(Array(d.entries.enumerated()), id: \.element.id) { k, e in entry(e, last: k == d.entries.count - 1).rise(n + k + 1) }
                }
            }
        }
        .animation(.spring(duration: 0.4), value: model.log)
    }

    private func entry(_ e: LogEntry, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Circle().fill(Tone.good.color).frame(width: 7, height: 7).padding(.top, 6)
                Rectangle().fill(.primary.opacity(last ? 0 : 0.13)).frame(width: 1)
            }
            .frame(width: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                Text(e.date.formatted(date: .omitted, time: .shortened)).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.bottom, 16)
            Spacer(minLength: 12)
            UndoButton(model: model, entry: e)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// First-run setup. Every step can be changed later in the main window.
struct WelcomeView: View {
    @ObservedObject var model: Model
    var finish: () -> Void
    @State var step = 0
    @State private var forward = true
    @Environment(\.drawsImage) private var drawsImage
    @Environment(\.accessibilityReduceMotion) private var still

    private var board: Board {
        switch step {
        case 0: .field(0)
        case 1: .radar(watching: Feature.allCases.filter(model.isOn).count, found: 0)
        case 2: .lock(open: model.projectsFolder != nil && model.watchesTabs)
        default: .prompt
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if step == 0 { WelcomeSweep() }
                else { DotBoard(board: board, color: Tone.good.color, spacing: 12) }
            }
            .frame(height: step == 0 ? 306 : 132)
                .padding(.horizontal, 18).padding(.top, step == 0 ? 0 : 28)
            Group {
                switch step {
                case 0: intro
                case 1: page("What should Moppy look for?", "Leave everything on if you're not sure. Moppy asks before it acts on most of these.") { FeatureList(model: model, showsLimits: false) }
                case 2: page("Give Moppy access", "These are optional. Everything else works without them.") { AccessList(model: model); LoginRow(model: model) }
                default: page("Connect your coding agents", nil) { AgentList(model: model, title: "") }
                }
            }
            .id(step)
            .transition(still ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: forward ? 30 : -30)), removal: .opacity))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    ForEach(0..<4) { n in Capsule().fill(n == step ? AnyShapeStyle(Tone.good.color) : AnyShapeStyle(.primary.opacity(0.18))).frame(width: n == step ? 20 : 7, height: 7) }
                }
                .accessibilityElement().accessibilityLabel("Step \(step + 1) of 4")
                Spacer()
                if step > 0 { Button("Back") { go(-1) }.buttonStyle(PillStyle(kind: .quiet)) }
                Button(step == 0 ? "Set up" : step == 3 ? "Done" : "Next") { step == 3 ? finish() : go(1) }.buttonStyle(PillStyle(kind: .primary)).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 32).padding(.vertical, 18)
        }
        .frame(width: 680, height: 620)
        .background(Color(nsColor: .windowBackgroundColor))
        .ignoresSafeArea()
    }

    private func go(_ by: Int) { forward = by > 0; withAnimation(still ? .easeOut(duration: 0.15) : .spring(duration: 0.5, bounce: 0.12)) { step += by } }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Keep your Mac clear for the work you're doing").font(.system(size: 34, weight: .semibold)).fixedSize(horizontal: false, vertical: true).rise(1)
            Text("Moppy finds what your tools leave running, and clears it with one click. The number in the menu bar shows how your Mac is coping, out of 100.")
                .font(.system(size: 15)).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true).rise(3)
        }
        .padding(.horizontal, 32).padding(.top, 28)
    }

    private func page<C: View>(_ title: String, _ detail: String?, @ViewBuilder _ content: () -> C) -> some View {
        let inner = VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 26, weight: .semibold)).padding(.bottom, 6)
            if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(.secondary) }
            content().padding(.top, 14)
        }
        .padding(.horizontal, 32).padding(.top, 18).padding(.bottom, 20)
        return Group { if drawsImage { Color.clear.overlay(alignment: .top) { inner.fixedSize(horizontal: false, vertical: true) }.clipped() } else { ScrollView { inner } } }
    }
}

private struct DrawsImageKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Scroll views and moving parts can't be captured, so images leave them out.
    var drawsImage: Bool { get { self[DrawsImageKey.self] } set { self[DrawsImageKey.self] = newValue } }
}
