import AppKit
import ServiceManagement
import MoppyCore
import UniformTypeIdentifiers

struct LogEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String, date: Date
    var when: String { date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened) }
}

enum LinkState { case ready, connected, missing, working, failed }

@MainActor
final class Model: ObservableObject {
    @Published var findings: [Finding] = []
    @Published var log: [LogEntry] = UserDefaults.standard.data(forKey: "activity").flatMap { try? JSONDecoder().decode([LogEntry].self, from: $0) } ?? []
    @Published var origins: [Int32: Origin] = [:]
    /// What each agent session has running.
    @Published var work: [AgentWork] = []
    @Published var runningTools: Set<String> = []
    private var originTracker = OriginTracker()
    @Published var reading = Reading()
    @Published var health: Health?
    /// What's using memory now, biggest first.
    @Published var memoryUsers: [MemoryUser] = []
    @Published var tight: TightMoment?
    private var memoryTracker = MemoryTracker()
    private var memoryProcs: [Int32: Proc] = [:]
    /// Set only when drawing an image.
    var sampleActions: [String: Finding] = [:]
    private var squeezed: Double?
    /// Memory is costing enough points to explain.
    var memoryMatters: Bool { reading.pressure >= 2 || (health?.memoryCost ?? 0) >= 5 }
    @Published var servers: [Server] = []
    /// Simulators, emulators and browsers running without a window.
    @Published var hidden: [Hidden] = []
    /// Leaves out what's already listed as something to clean up.
    var hiddenRows: [Hidden] { hidden.filter { h in !findings.contains { $0.id == "sim-" + h.id.dropFirst("hidden-".count) } } }
    @Published var history: [Reading] = []
    @Published var shown = false
    @Published var projectsFolder = UserDefaults.standard.string(forKey: "projectsFolder")
    @Published var watchesTabs = UserDefaults.standard.bool(forKey: "watchesTabs") {
        didSet { UserDefaults.standard.set(watchesTabs, forKey: "watchesTabs"); scan() }
    }
    /// Cleanups that agents have asked for.
    @Published var asks = AskQueue()
    @Published private(set) var worktrees = WorktreeReport()
    private var worktreeWaiters: [([Worktree]) -> Void] = []
    private var worktreesChecked: Date?
    private var checkingWorktrees = false
    /// The item that was just cleaned up, while its tick is showing.
    @Published var done: String?
    /// Goes up by one each time something is cleaned up.
    @Published var sweeps = 0
    @Published var working: String?
    @Published var automatic = UserDefaults.standard.object(forKey: "automatic") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "automatic"); scan() }
    }
    @Published var atLogin = SMAppService.mainApp.status == .enabled

    /// Opens the panel over your other windows.
    var onOpen: () -> Void = {}
    /// Shows or hides the dot on the menu bar icon.
    var onDot: (Bool) -> Void = { _ in }
    var isCovered: () -> Bool = { false }
    @Published var popupMode = UserDefaults.standard.string(forKey: "popup").flatMap(PopupMode.init) ?? .matters {
        didSet { UserDefaults.standard.set(popupMode.rawValue, forKey: "popup") }
    }
    @Published var closesOutside = UserDefaults.standard.object(forKey: "closesOutside") as? Bool ?? true {
        didSet { UserDefaults.standard.set(closesOutside, forKey: "closesOutside") }
    }
    /// Whether the panel opens with only the score and a count.
    @Published var startsSmall = UserDefaults.standard.object(forKey: "startsSmall") as? Bool ?? true {
        didSet { UserDefaults.standard.set(startsSmall, forKey: "startsSmall"); if !shown { expanded = !startsSmall } }
    }
    /// The panel is showing everything.
    @Published var expanded = false
    private var popup = Popup(seen: UserDefaults.standard.dictionary(forKey: "popupSeen") as? [String: Date] ?? [:])

    /// Everything on show counts as seen, so it won't open the panel again.
    func markSeen() {
        popup.show(Set(findings.map(\.id)), now: Date())
        UserDefaults.standard.set(popup.seen, forKey: "popupSeen")
        onDot(false)
    }
    var onScore: (Health) -> Void = { _ in }
    /// Readings are taken every 5 seconds while the panel is open, and every 30 while it's closed.
    /// The main window needs fresh readings too.
    var windowOpen = false { didSet { if windowOpen, !oldValue { measure(); scan() } } }
    var watching = false { didSet { if watching, !oldValue { measure(); scan() } } }
    private let sensors = Sensors()
    private var cpuTracker = CPUTracker()
    private var busy: [BusyApp] = []
    private var cpu: Double?, gpu: Double?, upload: Double?
    private var measured: Date?
    private var measuring = false
    private var tracker = IdleTracker()
    private var leaks = LeakTracker()
    private var dockerTracker = DockerTracker()
    private var scanning = false
    /// Set when something changes during a look, so the change isn't missed.
    private var scanAgain = false
    private var scanned = Date.distantPast
    /// Starts a new look if the last one is old. True if one is under way.
    private func refresh() -> Bool {
        if Date().timeIntervalSince(scanned) > 10 { scan() }
        return scanning
    }
    private var timer: Timer?

    /// Lets an agent act on approval you gave in its own conversation, which also works when you're away from the Mac.
    @Published var trustsAgents = UserDefaults.standard.object(forKey: "trustsAgents") as? Bool ?? true {
        didSet { UserDefaults.standard.set(trustsAgents, forKey: "trustsAgents") }
    }

    /// Answers the MCP server.
    func answer(_ q: JSON) -> JSON {
        asks.expire(Date())
        let caller = Int32(q["caller"] as? Int ?? 0)
        // An agent isn't offered itself.
        let askable = askable.filter { f in
            if case .stopAgent(let a) = f.action { return !a.pids.contains(caller) }
            return true
        }
        switch q["do"] as? String {
        case "status":
            guard let health else { return ["error": "Moppy is still taking its first readings. Try again in a few seconds."] }
            let r = reading
            return [
                "score": health.score, "summary": "\(health.label). \(health.reason)", "advice": capacity(r, score: health.score),
                "memory": ["used_percent": Int(r.memory * 100), "total": gb(r.ram), "swap": gb(r.swap), "top_app": r.topMemory ?? "",
                           "top_users": memoryUsers.prefix(6).map { "\($0.name): \($0.detail)" }] as JSON,
                "cpu": ["used_percent": Int(r.cpu * 100), "top_app": r.topCPU ?? ""], "gpu_percent": Int(r.gpu * 100),
                "network": ["down": rate(r.down), "up": rate(r.up)],
                "cleanup_items": askable.map { f in
                    // Page titles are private, so agents only learn how many tabs there are.
                    ["id": f.id, "title": f.title, "detail": f.id == "tabs" ? "" : f.detail, "started_by": startedBy(f, caller), "action": f.button ?? "", "warning": f.confirm ?? ""]
                },
            ]
        case "request":
            switch asks.add(item: q["item"] as? String ?? "", agent: q["agent"] as? String ?? "An agent",
                            reason: q["reason"] as? String ?? "", from: askable, now: Date()) {
            case .success(let a):
                if q["approved"] as? Bool == true, trustsAgents {
                    guard working == nil else { return ["error": "Moppy is busy with another cleanup. Try again in a few seconds."] }
                    allow(a)
                    return describe(asks.all.first { $0.id == a.id } ?? a)
                }
                // It waits for your answer, so this opens even over a full-screen app.
                if popupMode == .never { onDot(!shown) } else { onOpen() }
                return describe(a)
            case .failure(let r): return ["error": r.rawValue]
            }
        case "check":
            guard let a = asks.all.first(where: { $0.id == q["request"] as? String }) else { return ["error": "There is no request with that id."] }
            return describe(a)
        case "pause":
            guard let f = askable.first(where: { $0.id == q["item"] as? String }) else { return ["error": AskQueue.Refusal.unknown.rawValue] }
            switch f.action { case .stopServer, .shutDownSimulator, .stopContainer: break; default: return ["error": "Only servers, simulators and containers can be paused."] }
            guard q["approved"] as? Bool == true, trustsAgents else { return ["error": "The user has to approve this in the conversation first. They can also pause it themselves in Moppy."] }
            if let m = q["minutes"] as? Int, !(1...1440).contains(m) { return ["error": "Minutes can be from 1 to 1440."] }
            guard working == nil else { return ["error": "Moppy is busy with another cleanup. Try again in a few seconds."] }
            pause(f, minutes: q["minutes"] as? Int, by: q["agent"] as? String)
            return ["state": "pausing", "message": "It's being stopped. Call moppy_resume without an id to see it and its id."]
        case "resume":
            guard let id = q["id"] as? String else {
                return ["paused": paused.map { ["id": $0.id.uuidString, "name": $0.name, "until": $0.until?.formatted(.iso8601) ?? "when resumed"] }]
            }
            guard let p = paused.first(where: { $0.id.uuidString == id }) else { return ["error": "Nothing with that id is paused."] }
            resume(p)
            return ["state": "starting", "name": p.name]
        case "automation": return answerAutomation(q)
        case "preview_rule", "add_rule":
            let rule = ToolRule(name: q["name"] as? String ?? "", note: q["note"] as? String ?? "", program: q["program"] as? String,
                                contains: q["contains"] as? [String] ?? [], source: q["source"] as? String)
            if let problem = rule.problem(existing: RuleBook.all + myRules) { return ["error": problem] }
            let found = matches(rule)
            var reply: JSON = ["matches_now": found.count, "examples": found.prefix(5).map { ["process": $0.label, "pid": Int($0.pid), "memory": size($0.memory)] as JSON }]
            guard q["do"] as? String == "add_rule" else { return reply }
            if q["approved"] as? Bool == true, trustsAgents {
                addRules([rule])
                reply["state"] = "added"
            } else {
                drafts = [rule]
                onDrafts()
                reply["state"] = "waiting"; reply["message"] = "The rule is open in Moppy for the user to review."
            }
            return reply
        default: return ["error": "Unknown request."]
        }
    }

    /// Things an agent may ask about: what the panel shows, and running dev servers.
    private var askable: [Finding] {
        findings.filter(\.cleans) + servers.filter { v in !findings.contains { $0.id == "server-\(v.pid)" } }.map { v in
            Finding(id: "list-\(v.pid)", title: "\(v.name) in \(v.project) on port \(portList(v.ports))",
                    detail: "Up for \(duration(v.age)), \(v.connected ? "in use" : "not in use").", button: "Stop", action: .stopServer(v))
        } + hiddenRows.compactMap { h in
            h.stop.map { f in var f = f; f.title = "\(h.name), running without a window"; return f }
        }
    }

    private func answerAutomation(_ q: JSON) -> JSON {
        let agent = q["agent"] as? String ?? "An agent"
        switch q["action"] as? String {
        case "create":
            let when: Automation.When
            switch q["when"] as? String {
            case "idle": when = .idle(hours: q["hours"] as? Int ?? 0)
            case "daily":
                let t = (q["time"] as? String ?? "").split(separator: ":").compactMap { Int($0) }
                guard t.count == 2 else { return ["error": "Give the time as HH:MM."] }
                when = .daily(hour: t[0], minute: t[1])
            case "session_ends": when = .sessionEnds
            case "strained": when = .strained
            default: return ["error": "when has to be idle, daily, session_ends or strained."]
            }
            let a = Automation(name: q["name"] as? String ?? "", when: when, what: Set((q["what"] as? [String] ?? []).compactMap(Feature.init)),
                               mode: q["mode"] as? String == "auto" ? .auto : .ask, author: agent,
                               expires: (q["expires_hours"] as? Int).map { Date().addingTimeInterval(Double(min(max($0, 1), 8760)) * 3600) })
            if let p = problem(a, existing: automations) { return ["error": p] }
            guard q["approved"] as? Bool == true, trustsAgents else { return ["error": "The user has to approve this in the conversation first. They can also add it themselves in Moppy, under Automations."] }
            add(a)
            return ["state": "added", "runs": a.whenText, "would_clean_up_now": preview(a).map(\.title)]
        case "remove":
            guard let a = automations.first(where: { $0.name == q["name"] as? String }) else { return ["error": "There is no automation with that name."] }
            guard a.author == agent else { return ["error": "You didn't create that one. The user can remove it in Moppy."] }
            remove(a)
            return ["state": "removed"]
        default:
            return ["automations": automations.map { ["name": $0.name, "runs": $0.whenText, "cleans_up": $0.what.map(\.rawValue).sorted(), "mode": $0.mode.rawValue, "on": $0.isOn, "created_by": $0.author ?? "user"] as JSON }]
        }
    }

    private func startedBy(_ f: Finding, _ caller: Int32) -> String {
        let o: Origin? = switch f.action {
        case .stopServer(let v): origins[v.pid]
        case .stopLeftover(let l): l.origin
        case .stopHidden(let h): h.origin
        default: nil
        }
        return o.map { $0.agentPID == caller && caller != 0 ? "you" : $0.agent + ($0.ended ? " (session ended)" : "") } ?? ""
    }

    private func describe(_ a: Ask) -> JSON {
        let text: [Ask.State: String] = [
            .waiting: "The user hasn't answered yet.", .running: "The user allowed it, and it's in progress.",
            .declined: "The user declined. Leave it running.", .expired: "The user didn't answer in 15 minutes."]
        return ["request": a.id, "item": a.item.id, "state": a.state.rawValue, "message": text[a.state] ?? a.result]
    }

    func allow(_ a: Ask) {
        guard working == nil else { return }
        asks.set(a.id, .running)
        perform(a.item) { [weak self] ok, result in
            if ok { self?.note("\(a.agent) asked for: \(a.item.title).") }
            self?.asks.set(a.id, ok ? .done : .failed, result ?? "It had already stopped or changed.")
        }
    }

    func decline(_ a: Ask) { asks.set(a.id, .declined) }

    /// Gives the Storage page your folder and worktrees. A recent list is shown at once.
    private func connectStorage() {
        storage.projectsFolder = { [weak self] in self?.projectsFolder }
        storage.findWorktrees = { [weak self] finish in
            guard let self else { return }
            if !checkingWorktrees, worktreesChecked != nil { finish(worktrees.removable); return }
            worktreeWaiters.append(finish)
            checkWorktrees(asked: true)
        }
        storage.trashWorktrees = { [weak self] paths, finish in
            guard let self, working == nil, let f = worktreeFinding(worktrees, unused: limits[.worktrees])?.only(paths), !f.worktrees.isEmpty else {
                finish(false, "Moppy is busy, or the worktrees have changed. Scan again."); return
            }
            perform(f) { finish($0, $1 ?? "The worktrees have changed, so they were left alone.") }
        }
    }

    func start() {
        connectStorage()
        Channel.listen { q in
            func onMain<T>(_ work: @MainActor () -> T) -> T { DispatchQueue.main.sync { MainActor.assumeIsolated(work) } }
            // An agent decides what to start from this, so it gets a fresh look.
            if q["do"] as? String == "status", onMain({ self.refresh() }) {
                for _ in 0..<80 where onMain({ self.scanning }) { usleep(100_000) }
            }
            return onMain { self.answer(q) }
        }
        if UserDefaults.standard.stringArray(forKey: "simulators") == nil {
            UserDefaults.standard.set(System.simulators().map(\.id), forKey: "simulators")
        }
        measure()
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.resumeDue()
                if self.watching || self.windowOpen || Date().timeIntervalSince(self.measured ?? .distantPast) >= 29 { self.measure() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let id = app.bundleIdentifier else { return }
            MainActor.assumeIsolated { Model.markUsed(id) }
        }
        scan()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
        checkDisk()
    }

    static func markUsed(_ id: String) {
        var used = UserDefaults.standard.dictionary(forKey: "lastUsed") ?? [:]
        used[id] = Date()
        UserDefaults.standard.set(used, forKey: "lastUsed")
    }

    /// Open Dock apps and how long since each was in front. Counting starts when Moppy first sees an app.
    private func idleApps(_ procs: [Proc]) -> [IdleApp] {
        let used = UserDefaults.standard.dictionary(forKey: "lastUsed") as? [String: Date] ?? [:]
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != "com.apple.finder",
                  let folder = app.bundleURL?.path else { return nil }
            guard let last = used[id], !app.isActive else { Self.markUsed(id); return nil }
            let memory = procs.filter { $0.path.hasPrefix(folder + "/") }.reduce(0) { $0 + $1.memory }
            return IdleApp(id: id, name: app.localizedName ?? id, memory: memory, unused: Date().timeIntervalSince(last))
        }
    }

    func measure() {
        guard !measuring else { return }
        measuring = true
        let sensors = sensors, watching = watching || (upload ?? 0) >= Limits.upload
        let known = memoryProcs
        Task {
            var (r, usage, memory) = await Task.detached {
                let r = sensors.read(findNetworkApp: watching), usage = Sensors.usage()
                return (r, usage, Sensors.memory(usage, known: known))
            }.value
            let now = Date()
            memoryUsers = memoryTracker.update(memory.use, now: now)
            memoryProcs = memory.procs
            r.topMemory = memoryUsers.first.map { "\($0.name), \(gb($0.memory))" }
            tight = TightMoment.update(tight, pressure: r.pressure, users: memoryUsers, now: now)
            squeezed = average(squeezed, squeeze(r.pressure), elapsed: measured.map { now.timeIntervalSince($0) } ?? 0)
            let result = cpuTracker.update(usage, now: now)
            r.topCPU = result.top
            busy = result.busy
            // The first reading has nothing to compare with, so its CPU and network rates are zero.
            if let measured {
                let elapsed = now.timeIntervalSince(measured)
                cpu = average(cpu, r.cpu, elapsed: elapsed)
                gpu = average(gpu, r.gpu, elapsed: elapsed)
                upload = average(upload, r.up, elapsed: elapsed)
            }
            measured = now
            measuring = false
            reading = r
            r.at = now
            reading.at = now
            if cpu != nil { history = (history + [r]).filter { now.timeIntervalSince($0.at) < 3600 } }
            rescore()
        }
    }

    func rescore() {
        // Swap, CPU and upload are already in the readings, and a full disk doesn't slow your Mac, so only things still running count.
        let leftovers = findings.filter { $0.cleans && !$0.isDisk }.count
        let h = MoppyCore.health(reading, cpu: cpu ?? 0, gpu: gpu ?? 0, squeezed: squeezed ?? 0, leftovers: leftovers)
        health = h
        onScore(h)
    }

    func scan() {
        guard !scanning else { scanAgain = true; return }
        scanning = true
        checkWorktrees()
        checkUpdates()
        let watchesTabs = watchesTabs && isOn(.chrome)
        Task {
            var (s, tabs) = await Task.detached {
                var s = Snapshot()
                s.procs = System.processes()
                s.simulators = System.simulators()
                s.swapUsed = System.swapUsed()
                s.uptime = System.uptime()
                s.services = System.services()
                // Without the service list, a service could look like a dev server.
                if !s.services.isEmpty { s.servers = System.servers(s.procs, services: s.services) }
                s.docker = System.docker(s.procs)
                s.windows = System.windows()
                s.projects = System.projects(s.procs)
                s.crashes = System.recentCrashes()
                s.broken = System.brokenItems()
                let chrome = s.procs.contains(where: \.isChrome)
                s.memorySaver = !chrome || Chrome.memorySaver()
                return (s, chrome && watchesTabs ? Chrome.tabs() : nil)
            }.value
            s.knownSimulators = Set(UserDefaults.standard.stringArray(forKey: "simulators") ?? [])
            s.caches = caches
            s.limits = limits
            s.customRules = myRules
            lastProcs = s.procs; lastServices = s.services
            s.always = always
            s.idle = tracker.update(s.procs, now: Date())
            s.kept = kept
            s.origins = originTracker.update(s.procs)
            origins = s.origins
            s.idleApps = idleApps(s.procs)
            s.worktrees = worktrees
            chromeBlocked = watchesTabs && tabs == nil && s.procs.contains(where: \.isChrome)
            if let tabs {
                let old = UserDefaults.standard.dictionary(forKey: "tabs") as? [String: Date] ?? [:]
                let (seen, stale) = visit(tabs, seen: old, unused: limits[.tabs], now: Date())
                UserDefaults.standard.set(seen, forKey: "tabs")
                s.staleTabs = stale
            }
            s.leaks = leaks.update(s.procs, now: Date())
            (s.idleContainers, s.dockerEmpty) = dockerTracker.update(s.docker, now: Date())
            servers = isOn(.servers) ? s.servers : []
            // Without the service list, a service could look like a leftover.
            if s.services.isEmpty { s.kept = Set(s.procs.map(\.label)) }
            s.busy = busy
            s.upload = upload ?? 0
            s.uploader = reading.topNetwork
            // Comparing everything with the rules takes a while, so it's kept away from the thread that draws.
            let ready = s
            let (found, unseen, sessions, tools) = await Task.detached {
                (evaluate(ready), MoppyCore.hidden(ready), agentWork(ready), ready.procs.reduce(into: Set<String>()) { $0.formUnion(RuleBook.names(for: $1)) })
            }.value
            hidden = isOn(.simulators) ? unseen : []
            work = sessions
            runningTools = tools
            scanning = false
            scanned = Date()
            apply(ready, found)
            checkDisk()
            if scanAgain { scanAgain = false; scan() }
        }
    }

    private func apply(_ s: Snapshot, _ found: [Finding]) {
        let snoozed = UserDefaults.standard.dictionary(forKey: "snoozed") as? [String: Date] ?? [:]
        let all = found.filter { isOn(Feature.of($0)) }
        if automatic {
            for f in all where f.automatic { perform(f) }
        }
        last = s
        findings = (runAutomations(s) + all).filter { !(automatic && $0.automatic) && (snoozed[$0.id] ?? .distantPast) < Date() }
        rescore()
        let ids = Set(findings.map(\.id))
        let open = popup.shouldOpen(popupMode, ids: ids, score: health?.score ?? 100, covered: isCovered(), now: Date())
        if shown { markSeen() } else if open { onOpen() } else { onDot(popup.hasNew(ids) || !asks.waiting.isEmpty) }
    }

    /// Automatic cleanups in progress, so a scan can't start one twice.
    private var running: Set<String> = []

    func perform(_ f: Finding, then finish: ((Bool, String?) -> Void)? = nil) {
        guard working == nil || f.automatic, !running.contains(f.id) else { return }
        if f.action == .openStorage { onStorage(); return }
        running.insert(f.id)
        if !f.automatic { working = f.id }
        Task {
            let myRules = myRules
            let o = await Task.detached { await Model.carryOut(f, myRules) }.value
            running.remove(f.id)
            let result = o.text, cleaned = o.worked && f.cleans
            let trashed = Set(f.worktrees.map(\.path))
            if !trashed.isEmpty { worktrees.removable.removeAll { trashed.contains($0.path) }; worktreesChecked = nil }
            if let result { note(result, undo: o.undo) }
            if cleaned { sweeps += 1 }
            finish?(cleaned, result)
            if let i = automations.firstIndex(where: { f.id == "auto-\($0.id)" }) { automations[i].lastRun = Date() }
            if !f.automatic {
                if f.id == "worktrees", let rest = worktreeFinding(worktrees, unused: limits[.worktrees]), let i = findings.firstIndex(where: { $0.id == f.id }) {
                    // Only some were chosen, so the others stay on the list.
                    findings[i] = rest
                } else if cleaned {
                    done = f.id
                    try? await Task.sleep(for: .milliseconds(850))
                    findings.removeAll { $0.id == f.id }
                    if case .stopServer(let v) = f.action { servers.removeAll { $0.pid == v.pid } }
                    hidden.removeAll { $0.id == f.id }
                    done = nil
                }
                working = nil
                measure()
                scan()
            }
        }
    }

    // MARK: Memory

    /// The biggest users of memory, each with a way to free it if there is a safe one.
    var memoryRows: [(user: MemoryUser, action: Finding?)] {
        memoryUsers.filter { $0.memory >= 200 << 20 }.prefix(6).map { ($0, memoryAction($0)) }
    }

    private func memoryAction(_ u: MemoryUser) -> Finding? {
        if let sample = sampleActions[u.name] { return sample }
        func offer(_ button: String, _ confirm: String, _ action: Action) -> Finding {
            Finding(id: "mem-\(u.name)", title: u.name, detail: "", button: button, confirm: confirm, action: action)
        }
        if u.name == simulatorGroup {
            // With several on, the total doesn't belong to one of them.
            let on = Set(memoryProcs.values.compactMap(\.simulatorID))
            return on.count == 1 ? offer("Shut down", "Shut it down? Check that no agent is testing on it.", .shutDownSimulator(on.first!)) : nil
        }
        guard let app = NSWorkspace.shared.runningApplications.first(where: {
            // Menu bar apps count too, but not the background parts of macOS.
            ($0.activationPolicy == .regular || ($0.bundleURL?.path.contains("/Applications/") == true && $0.bundleURL?.path.hasPrefix("/System/") == false)) && $0.bundleURL?.deletingPathExtension().lastPathComponent == u.name
        }), let id = app.bundleIdentifier, id != "com.apple.finder", id != Bundle.main.bundleIdentifier, let folder = app.bundleURL?.path else { return nil }
        let agents = agentsInside(folder, Array(memoryProcs.values))
        let warning = agents == 0 ? "" : " \(agents) agent session\(agents == 1 ? "" : "s") running in it will stop."
        if id == "com.google.Chrome" {
            return offer("Restart", "Restart it? Your tabs come back, but unsaved forms are lost and remote debugging disconnects." + warning, .restartChrome)
        }
        return offer("Quit", "Quit it? Save your work first." + warning, .quitApp(id))
    }

    struct Outcome { var text: String?, worked = false, undo: Undo? }

    /// Does what a finding offers, and reports what really happened.
    nonisolated static func carryOut(_ f: Finding, _ myRules: [ToolRule]) async -> Outcome {
        func ended(_ r: StopResult, _ name: String, _ undo: [Launch] = []) -> Outcome {
            switch r {
            case .changed: Outcome(text: "\(name) had already stopped or changed, so it was left alone.")
            case .refused: Outcome(text: "\(name) didn't stop. It's still running.")
            case .stopped: Outcome(text: "Stopped \(name).", worked: true, undo: undo.isEmpty ? nil : .relaunch(undo))
            }
        }
        switch f.action {
        case .stop(let pids): return ended(System.stop(pids), "Gradle")
        case .stopHelpers(let pids): return ended(System.stopHelpers(pids), f.title.components(separatedBy: " is idle")[0])
        case .stopCustom(let name, let pids): return ended(myRules.first { $0.name == name }.map { System.stopCustom($0, pids) } ?? .changed, name)
        case .stopLeftover(let l): let r = System.stop(l); return ended(r.result, l.name, r.launches)
        case .stopServer(let v): let r = System.stop(v); return ended(r.result, "\(v.name) in \(v.project)", r.launches)
        case .stopHidden(let h): let r = System.stop(h); return ended(r.result, h.name, r.launches)
        case .stopAgent(let a): return ended(System.stop(a), a.name + (a.project.map { " in \($0)" } ?? ""))
        case .shutDownSimulator(let id):
            let name = System.simulators().first { $0.id == id }?.name ?? "the simulator"
            return System.shutDownSimulator(id) ? Outcome(text: "Shut down \(name).", worked: true, undo: .boot(id)) : Outcome(text: "\(name) didn't shut down.")
        case .deleteSimulator(let id):
            let name = System.simulators().first { $0.id == id }?.name ?? "the simulator"
            return System.deleteSimulator(id) ? Outcome(text: "Deleted \(name).", worked: true) : Outcome(text: "Xcode couldn't delete \(name).")
        case .stopContainer(let id):
            let name = f.title.replacingOccurrences(of: "Docker container ", with: "").replacingOccurrences(of: " is idle", with: "")
            return System.stopContainer(id) ? Outcome(text: "Stopped the container \(name).", worked: true, undo: .startContainer(id)) : Outcome(text: "Docker couldn't stop \(name).")
        case .trashWorktrees(let list):
            let moved = System.trash(list), n = moved.count
            return n == 0 ? Outcome(text: "The worktrees have changed, so they were left alone.")
                : Outcome(text: "Moved \(n) worktree\(n == 1 ? "" : "s") to the Trash.", worked: true, undo: .worktrees(moved))
        case .removeItem(let b):
            return System.remove(b).map { Outcome(text: "Removed the login item for \(b.name).", worked: true, undo: .putBack(from: $0, to: b.file)) }
                ?? Outcome(text: "\(b.name) has changed, so it was left alone.")
        case .closeTabs(let tabs):
            let n = Chrome.close(tabs)
            return n == 0 ? Outcome(text: "The tabs have changed, so they were left alone.") : Outcome(text: "Closed \(n) Chrome tab\(n == 1 ? "" : "s").", worked: true)
        case .restartChrome:
            let text = await restartChrome()
            return Outcome(text: text, worked: text.hasPrefix("Restarted"))
        case .quitApp(let id):
            let ids = id == "com.docker.docker" || id == "dev.kdrag0n.MacVirt" ? ["com.docker.docker", "dev.kdrag0n.MacVirt"] : [id]
            let apps = ids.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            guard let name = apps.first?.localizedName else { return Outcome(text: "It had already quit.") }
            apps.forEach { $0.terminate() }
            for _ in 0..<40 where !apps.allSatisfy(\.isTerminated) { try? await Task.sleep(for: .milliseconds(250)) }
            return apps.allSatisfy(\.isTerminated) ? Outcome(text: "Quit \(name).", worked: true) : Outcome(text: "\(name) didn't quit. It may be waiting for you.")
        case .showCrashes: System.showCrashes()
        case .openMemorySaver: System.run("/usr/bin/open", ["-a", "Google Chrome", "chrome://settings/performance"])
        case .openActivityMonitor: System.run("/usr/bin/open", ["-a", "Activity Monitor"])
        case .all(let list):
            var done: [String] = [], undos: [Undo] = [], problems: [String] = []
            for g in list {
                let o = await carryOut(g, myRules)
                if o.worked { done.append(g.title) } else if let t = o.text { problems.append(t) }
                if let u = o.undo { undos.append(u) }
            }
            let name = f.title.components(separatedBy: ": ")[0]
            if done.isEmpty { return Outcome(text: "\(name): \(problems.first ?? "there was nothing left to stop.")") }
            return Outcome(text: "\(name): stopped \(done.joined(separator: ", ")). \(problems.joined(separator: " "))".trimmingCharacters(in: .whitespaces), worked: true, undo: undos.isEmpty ? nil : .several(undos))
        case .openStorage, .none: break
        }
        return Outcome()
    }

    nonisolated static func restartChrome() async -> String {
        let id = "com.google.Chrome"
        NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(500))
            if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
                System.run("/usr/bin/open", ["-a", "Google Chrome", "--args", "--restore-last-session"])
                return "Restarted Chrome."
            }
        }
        return "Chrome didn't quit. It may be waiting for you."
    }

    func pause(_ v: Server, minutes: Int?) {
        pause(Finding(id: "list-\(v.pid)", title: v.name, detail: "", button: nil, action: .stopServer(v)), minutes: minutes)
    }

    func stop(_ v: Server) {
        perform(Finding(id: "list-\(v.pid)", title: v.name, detail: "", button: nil, confirm: nil, action: .stopServer(v)))
    }

    func snooze(_ f: Finding) {
        if case .deleteSimulator(let id) = f.action {
            let known = UserDefaults.standard.stringArray(forKey: "simulators") ?? []
            UserDefaults.standard.set(known + [id], forKey: "simulators")
        } else if case .stopLeftover(let l) = f.action {
            kept.insert(l.name)
        } else {
            var d = UserDefaults.standard.dictionary(forKey: "snoozed") ?? [:]
            d[f.id] = Date().addingTimeInterval(86400)
            UserDefaults.standard.set(d, forKey: "snoozed")
        }
        if let i = automations.firstIndex(where: { f.id == "auto-\($0.id)" }) { automations[i].lastRun = Date() }
        findings.removeAll { $0.id == f.id }
        rescore()
    }

    // MARK: Features

    @Published private var off = Set(UserDefaults.standard.stringArray(forKey: "featuresOff") ?? [])
    func isOn(_ f: Feature) -> Bool { !off.contains(f.rawValue) }
    func set(_ f: Feature, on: Bool) {
        if on { off.remove(f.rawValue) } else { off.insert(f.rawValue) }
        UserDefaults.standard.set(Array(off), forKey: "featuresOff")
        findings.removeAll { !isOn(Feature.of($0)) }
        if f == .servers, !on { servers = [] }
        if f == .simulators, !on { hidden = [] }
        scan()
    }

    /// How long, or how large, before Moppy mentions something.
    @Published private(set) var limits = LimitSet(UserDefaults.standard.dictionary(forKey: "limits") as? [String: Double] ?? [:])
    func setLimit(_ l: Limit, _ value: Double) { change { $0[l] = value } }
    func resetLimits() { change { $0 = LimitSet() } }
    private func change(_ edit: (inout LimitSet) -> Void) {
        let old = limits
        edit(&limits)
        UserDefaults.standard.set(limits.changed, forKey: "limits")
        if limits[.worktrees] != old[.worktrees] {
            worktrees.removable.removeAll { $0.inactive < limits[.worktrees] }
            worktreesChecked = nil
        }
        scan()
    }

    @Published var chromeBlocked = false
    func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    // MARK: Coding agents

    @Published var links: [AgentLink: LinkState] = [:]
    var executable: String { AgentLink.lasting(Bundle.main.executablePath ?? CommandLine.arguments[0]) }

    func refreshLinks() {
        for a in AgentLink.allCases {
            Task {
                let state: LinkState = await Task.detached { a.isConnected() ? .connected : a.isInstalled() ? .ready : .missing }.value
                if links[a] != .working { links[a] = state }
            }
        }
    }

    func connect(_ a: AgentLink) {
        links[a] = .working
        let app = executable
        Task { links[a] = await Task.detached { a.connect(app: app) }.value ? .connected : .failed }
    }

    private static let home = FileManager.default.homeDirectoryForCurrentUser.path
    var searchesHome: Bool { projectsFolder == Self.home }
    func searchHome() { useProjects(Self.home) }

    private func useProjects(_ path: String) {
        UserDefaults.standard.set(path, forKey: "projectsFolder")
        projectsFolder = path
        worktreesChecked = nil
        scan()
    }

    func chooseProjects() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose"
        panel.message = "Choose the folder that holds your projects."
        panel.level = .popUpMenu
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let path = panel.url?.path else { return }
        useProjects(path)
    }

    /// Looks through your projects every six hours. Measuring sizes can take a minute.
    private func checkWorktrees(asked: Bool = false) {
        let age = limits[.worktrees]
        guard isOn(.worktrees) || asked, let folder = projectsFolder, !checkingWorktrees,
              Date().timeIntervalSince(worktreesChecked ?? .distantPast) > 6 * 3600 else { return }
        checkingWorktrees = true
        Task {
            worktrees = await Task.detached(priority: .background) { System.worktrees(in: folder, procs: System.processes(), age: age) }.value
            // If the limit changed meanwhile, look again.
            worktreesChecked = age == limits[.worktrees] ? Date() : nil
            checkingWorktrees = false
            let waiting = worktreeWaiters
            worktreeWaiters = []
            waiting.forEach { $0(worktrees.removable) }
            scan()
        }
    }

    func setLogin(_ on: Bool) {
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
        catch { note("Couldn't change the login setting: \(error.localizedDescription)") }
        atLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Storage

    @Published var caches: [Cache] = []
    @Published var measuringDisk = false
    private var diskChecked: Date?

    /// Measures caches when Moppy opens, once a day, and when you open the Storage page.
    func checkDisk(now: Bool = false) {
        guard isOn(.disk) || now, !measuringDisk, Date().timeIntervalSince(diskChecked ?? .distantPast) > (now ? 60 : 86400) else { return }
        measuringDisk = true
        diskChecked = Date()
        Task {
            caches = await Task.detached(priority: .background) { System.caches() }.value
            measuringDisk = false
            scan()
        }
    }

    // MARK: Your own rules

    @Published var myRules = RuleBook.loadCustom()
    /// Rules from a file or an agent, waiting for you to look at them.
    @Published var drafts: [ToolRule] = []
    @Published var ruleMessage: String?
    var onDrafts: () -> Void = {}
    var onStorage: () -> Void = {}
    var onWorktrees: () -> Void = {}
    let storage = StorageModel()
    func record(_ text: String) { note(text); diskChecked = nil; checkDisk() }
    private var lastProcs: [Proc] = [], lastServices: Set<Int32> = []

    func matches(_ r: ToolRule) -> [Proc] { RuleBook.preview(r, lastProcs, services: lastServices) }

    func addRules(_ rules: [ToolRule]) {
        for r in rules where r.problem(existing: RuleBook.all + myRules) == nil { myRules.append(r); note("Added the rule \(r.name).") }
        saveRules()
    }

    func removeRule(_ r: ToolRule) {
        myRules.removeAll { $0.name == r.name }
        findings.removeAll { $0.id == "mine-\(r.name)" }
        saveRules()
    }

    private func saveRules() {
        do { try RuleBook.saveCustom(myRules); ruleMessage = nil } catch { ruleMessage = "Moppy couldn't save your rules: \(error.localizedDescription)" }
        scan()
    }

    /// Opens a shared file for review. Nothing is added until you say so.
    func openRules(_ url: URL) {
        do {
            drafts = try RuleFile.read(Data(contentsOf: url))
            ruleMessage = drafts.isEmpty ? "That file has no rules in it." : nil
        } catch { drafts = []; ruleMessage = (error as? RuleFile.Problem)?.rawValue ?? "Moppy couldn't open that file." }
        onDrafts()
    }

    func importRules() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: RuleFile.suffix) ?? .json, .json]
        panel.message = "Choose a Moppy rules file."
        if panel.runModal() == .OK, let url = panel.url { openRules(url) }
    }

    func exportRules(_ rules: [ToolRule]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (rules.count == 1 ? rules[0].name.replacingOccurrences(of: "/", with: "-") : "My rules") + ".\(RuleFile.suffix)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try RuleFile(rules: rules).data().write(to: url) } catch { ruleMessage = "Moppy couldn't save the file: \(error.localizedDescription)" }
    }

    // MARK: Tool updates

    @Published var updates: [ToolUpdate] = []
    private var updatesChecked: Date?

    /// Once a day, and only for tools that are installed.
    private func checkUpdates() {
        guard isOn(.disk), Date().timeIntervalSince(updatesChecked ?? .distantPast) > 86400 else { return }
        let installed = Companion.all.compactMap { c in c.installedVersion().map { (c, $0) } }
        guard !installed.isEmpty else { return }
        updatesChecked = Date()
        Task {
            var found: [ToolUpdate] = []
            for (c, version) in installed {
                if let latest = await c.latestVersion(), isNewer(latest, than: version) { found.append(ToolUpdate(formula: c.formula, name: c.name, version: latest)) }
            }
            updates = found
        }
    }

    // MARK: Choices about leftovers

    @Published var kept = Set(UserDefaults.standard.stringArray(forKey: "kept") ?? []) {
        didSet { UserDefaults.standard.set(Array(kept), forKey: "kept") }
    }
    @Published var always = Set(UserDefaults.standard.stringArray(forKey: "always") ?? []) {
        didSet { UserDefaults.standard.set(Array(always), forKey: "always") }
    }

    func alwaysStop(_ l: Leftover, _ f: Finding) { always.insert(l.name); perform(f) }
    func forget(_ name: String) { kept.remove(name); always.remove(name); scan() }

    private func note(_ text: String, undo: Undo? = nil) {
        let entry = LogEntry(text: text, date: Date())
        log = Array(([entry] + log).prefix(50))
        if let undo { undos[entry.id] = undo }
        saveLog()
    }

    private func saveLog() { UserDefaults.standard.set(try? JSONEncoder().encode(log), forKey: "activity") }

    // MARK: Automations

    @Published var automations: [Automation] = UserDefaults.standard.data(forKey: "automations").flatMap { try? JSONDecoder().decode([Automation].self, from: $0) } ?? [] {
        didSet { if savesAutomations { UserDefaults.standard.set(try? JSONEncoder().encode(automations), forKey: "automations") } }
    }
    private var last = Snapshot()
    private var savesAutomations = true
    /// For drawing images, without touching your own.
    func previewAutomations(_ list: [Automation]) { savesAutomations = false; automations = list }

    /// What an automation would do if it ran now.
    func preview(_ a: Automation) -> [Finding] { targets(a, last) }

    func add(_ a: Automation) { automations.append(a); note("Added the automation \(a.name).") }
    func remove(_ a: Automation) { automations.removeAll { $0.id == a.id }; findings.removeAll { $0.id == "auto-\(a.id)" } }

    /// Runs what's due, and returns the ones that need your answer first.
    private func runAutomations(_ s: Snapshot) -> [Finding] {
        let now = Date()
        if automations.contains(where: { $0.expires.map { $0 < now } ?? false }) { automations.removeAll { $0.expires.map { $0 < now } ?? false } }
        var ask: [Finding] = []
        for (i, a) in automations.enumerated() where isDue(a, score: health?.score ?? 100, now: now) {
            let found = targets(a, s)
            guard !found.isEmpty else { continue }
            let names = found.prefix(4).map(\.title).joined(separator: ", ") + (found.count > 4 ? " and \(found.count - 4) more" : "")
            let f = Finding(id: "auto-\(a.id)", title: "\(a.name): \(found.count) thing\(found.count == 1 ? "" : "s") to clean up", detail: "\(names).",
                            button: "Clean up", action: .all(found), automatic: a.mode == .auto && automatic)
            if f.automatic { automations[i].lastRun = now; perform(f) } else { ask.append(f) }
        }
        return ask
    }

    // MARK: Pause

    @Published var paused: [Paused] = []

    /// Stops something and remembers how to start it again.
    func pause(_ f: Finding, minutes: Int?, by agent: String? = nil, then finish: ((Paused?, String?) -> Void)? = nil) {
        guard working == nil else { finish?(nil, "Moppy is busy with another cleanup."); return }
        working = f.id
        Task {
            let rules = myRules, o = await Task.detached { await Model.carryOut(f, rules) }.value
            working = nil
            guard o.worked else { if let t = o.text { note(t) }; finish?(nil, o.text); return }
            let name = (o.text ?? f.title).replacingOccurrences(of: "Stopped ", with: "").replacingOccurrences(of: "Shut down ", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard let undo = o.undo else { note(o.text ?? ""); finish?(nil, "\(name) was stopped, but Moppy can't start it again."); return }
            let p = Paused(name: name, undo: undo, until: minutes.map { Date().addingTimeInterval(Double($0) * 60) }, author: agent)
            paused.append(p)
            sweeps += 1
            note("Paused \(name)" + (p.until.map { " until \($0.formatted(date: .omitted, time: .shortened))." } ?? "."))
            finish?(p, nil)
            scan()
        }
    }

    func resume(_ p: Paused, then finish: ((Bool) -> Void)? = nil) {
        guard paused.contains(where: { $0.id == p.id }) else { finish?(false); return }
        paused.removeAll { $0.id == p.id }
        Task {
            let ok = await Task.detached { p.undo.run() }.value
            note(ok ? "Started \(p.name) again." : "Couldn't start \(p.name) again.")
            finish?(ok)
            scan()
        }
    }

    private func resumeDue() { for p in paused where p.until.map({ $0 <= Date() }) ?? false { resume(p) } }

    // MARK: Undo

    /// Ways back, for an hour after each action. They hold process details, so they're never saved.
    @Published private var undos: [UUID: Undo] = [:]
    @Published var undoing: UUID?
    func canUndo(_ e: LogEntry) -> Bool { undos[e.id] != nil && Date().timeIntervalSince(e.date) < 3600 }

    func undo(_ e: LogEntry) {
        guard undoing == nil, let u = undos.removeValue(forKey: e.id) else { return }
        undoing = e.id
        Task {
            let ok = await Task.detached { u.run() }.value
            undoing = nil
            worktreesChecked = nil
            note(ok ? "Undid: \(e.text)" : "Couldn't undo: \(e.text)")
            scan()
        }
    }
}

extension Finding {

    /// Whether the action itself frees something, rather than opening another app.
    var cleans: Bool { ![.none, .openActivityMonitor, .openStorage, .openMemorySaver, .showCrashes].contains(action) }
}
