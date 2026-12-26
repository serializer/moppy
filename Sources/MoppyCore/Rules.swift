import Foundation

public struct Proc: Equatable {
    public var pid: Int32, parent: Int32, age: TimeInterval, cpu: TimeInterval, memory: UInt64, command: String
    /// The executable alone. `command` also has the arguments.
    public var path: String
    public init(pid: Int32, parent: Int32 = 0, age: TimeInterval, cpu: TimeInterval = 0, memory: UInt64 = 0,
                command: String, path: String = "") {
        self.parent = parent; self.path = path
        self.pid = pid; self.age = age; self.cpu = cpu; self.memory = memory; self.command = command
    }
    public var isGradleDaemon: Bool {
        executable.hasSuffix("/java") &&
            (command.contains("org.gradle.launcher.daemon.bootstrap.GradleDaemon")
                || command.contains("org.jetbrains.kotlin.daemon.KotlinCompileDaemon"))
    }
    public var isChrome: Bool { command.hasPrefix("/Applications/Google Chrome.app/") }
    /// Any sign of a build in progress. Deliberately broad: a false match only delays cleanup.
    public var isBuild: Bool {
        ["gradlew", "gradle-wrapper.jar", "GradleWrapperMain", "gradle-cli-main", "org.gradle.launcher.GradleMain"]
            .contains { command.contains($0) } || executable.hasSuffix("/xcodebuild")
    }
    /// UDID, when this process is the root of a booted simulator.
    public var simulatorID: String? {
        guard command.hasPrefix("launchd_sim "), let r = command.range(of: "/CoreSimulator/Devices/") else { return nil }
        return String(command[r.upperBound...].prefix(36))
    }
    private var executable: String { command.components(separatedBy: " -").first ?? command }
}

public struct Simulator: Equatable {
    public var id: String, name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct Snapshot {
    public var procs: [Proc] = []
    public var simulators: [Simulator] = []
    public var knownSimulators: Set<String> = []
    public var idle: [Int32: TimeInterval] = [:]
    public var swapUsed: UInt64 = 0
    public var uptime: TimeInterval = 0
    public var caches: [Cache] = []
    public var customRules: [ToolRule] = []
    /// Leftovers you chose to always stop.
    public var always: Set<String> = []
    public var crashes: [Crash] = []
    public var broken: [BrokenItem] = []
    public var busy: [BusyApp] = []
    /// Five-minute average, in bytes per second.
    public var upload = 0.0
    public var uploader: String?
    /// Processes launchd manages, including open apps.
    public var services: Set<Int32> = []
    /// Leftovers you chose to keep.
    public var kept: Set<String> = []
    public var idleApps: [IdleApp] = []
    public var servers: [Server] = []
    public var leaks: [Leak] = []
    public var docker: DockerState?
    public var idleContainers: [String: TimeInterval] = [:]
    public var dockerEmpty: TimeInterval = 0
    /// Project names of running agents, by process.
    public var projects: [Int32: String] = [:]
    /// Which agent started a process, by process.
    public var origins: [Int32: Origin] = [:]
    public var worktrees = WorktreeReport()
    public var staleTabs: [Tab] = []
    public var memorySaver = true
    /// Processes that own a window.
    public var windows: Set<Int32> = []
    public var limits = LimitSet()
    public init() {}
}

public indirect enum Action: Equatable {
    case stop([Int32])
    case shutDownSimulator(String)
    case deleteSimulator(String)
    case restartChrome
    case openStorage
    /// Several at once, from an automation.
    case all([Finding])
    case stopCustom(String, [Int32])
    case removeItem(BrokenItem)
    case showCrashes
    case stopLeftover(Leftover)
    case quitApp(String)
    case stopServer(Server)
    case stopHidden(Hidden)
    case stopContainer(String)
    case stopHelpers([Int32])
    case stopAgent(Agent)
    case trashWorktrees([Worktree])
    case closeTabs([Tab])
    case openMemorySaver
    case openActivityMonitor
    case none
}

public struct Link: Equatable {
    public var title: String, url: URL
    public init(title: String, url: URL) { self.title = title; self.url = url }
}

public struct Finding: Identifiable, Equatable {
    public var id: String, title: String, detail: String, button: String?
    public var confirm: String?
    public var action: Action
    public var automatic = false
    public var link: Link?

    public init(id: String, title: String, detail: String, button: String?, confirm: String? = nil,
                action: Action, automatic: Bool = false, link: Link? = nil) {
        self.id = id; self.title = title; self.detail = detail; self.button = button
        self.confirm = confirm; self.action = action; self.automatic = automatic; self.link = link
    }
}

/// Limits that stay fixed. The ones you can change are in `Limit`.
public enum Limits {
    public static let crashes = 3
    public static let swap: UInt64 = 6 << 30
    public static let leftoverIdle: TimeInterval = 30 * 60
    /// Things left by a session that has ended don't need long to be sure about.
    public static let endedAge: TimeInterval = 30 * 60
    public static let appMemory: UInt64 = 300 << 20
    public static let busy: TimeInterval = 10 * 60
    public static let upload = 1e6
}

public func gb(_ bytes: UInt64) -> String { String(format: "%.1f GB", Double(bytes) / 1_073_741_824) }

public func portList(_ ports: [Int]) -> String {
    ports.prefix(3).map(String.init).joined(separator: ", ") + (ports.count > 3 ? " and \(ports.count - 3) more" : "")
}

public func size(_ bytes: UInt64) -> String { bytes >= 1 << 30 ? gb(bytes) : "\(max(1, bytes >> 20)) MB" }

public func evaluate(_ s: Snapshot) -> [Finding] {
    var out: [Finding] = []
    let building = s.procs.contains { $0.isBuild }

    let idle = s.procs.filter { $0.isGradleDaemon && (s.idle[$0.pid] ?? 0) >= s.limits[.gradle] }
    if !building, !idle.isEmpty {
        out.append(Finding(id: "gradle", title: "Idle Gradle is holding \(gb(idle.reduce(0) { $0 + $1.memory }))",
                           detail: "No build is running. The next build starts a little slower.",
                           button: "Stop Gradle", action: .stop(idle.map(\.pid)), automatic: true))
    }

    out += toolFindings(s, building: building) + customFindings(s, building: building)

    for l in leftovers(s) {
        let count = l.pids.count == 1 ? "It's" : "\(l.pids.count) processes are"
        out.append(Finding(id: "left-\(l.name)", title: "\(l.name) was left running",
                           detail: "\(count) idle, using \(size(l.memory)), and up to \(duration(l.age)) old. " + (l.origin?.sentence ?? "What started it has quit."),
                           button: "Stop", confirm: "Stop it? If another tool still uses it, that tool may need a restart.",
                           action: .stopLeftover(l), automatic: s.always.contains(l.name)))
    }

    for b in s.broken {
        out.append(Finding(id: "broken-\(b.file)", title: "\(b.name) can't start",
                           detail: "It's set to open by itself, but the program is gone. It was probably left by an app you deleted.",
                           button: "Remove", action: .removeItem(b)))
    }

    for c in s.crashes {
        out.append(Finding(id: "crash-\(c.name)", title: "\(c.name) crashed \(c.count) times this week",
                           detail: "Updating it is the first thing to try.",
                           button: "Show reports", action: .showCrashes))
    }

    for a in idleAgents(s) {
        out.append(Finding(id: "agent-\(a.pid)", title: "\(a.name)\(a.project.map { " in \($0)" } ?? "") is idle",
                           detail: "It's done nothing for \(duration(a.idle)) and is using \(size(a.memory)).",
                           button: "Stop", confirm: "Stop this session? Most agents can resume it later, but unsent text is lost.",
                           action: .stopAgent(a)))
    }

    let old = s.worktrees.removable
    if !old.isEmpty {
        let names = old.prefix(3).map(\.name).joined(separator: ", ") + (old.count > 3 ? " and \(old.count - 3) more" : "")
        let kept = s.worktrees.unsaved == 0 ? "" : " \(s.worktrees.unsaved) with unsaved work \(s.worktrees.unsaved == 1 ? "isn't" : "aren't") included."
        out.append(Finding(id: "worktrees", title: "\(old.count) old worktree\(old.count == 1 ? " is" : "s are") using \(size(old.reduce(0) { $0 + $1.size }))",
                           detail: "Unused for \(Limit.worktrees.text(s.limits[.worktrees])) or more, with everything committed: \(names).\(kept)",
                           button: "Move to Trash",
                           confirm: "Branches and commits stay. Files git ignores, such as .env, go to the Trash too. Agent threads that used these folders will need new ones.",
                           action: .trashWorktrees(old)))
    }

    if !s.staleTabs.isEmpty {
        let n = s.staleTabs.count, titles = s.staleTabs.prefix(3).map { "\u{201C}\($0.title.prefix(28))\u{201D}" }.joined(separator: ", ")
        out.append(Finding(id: "tabs", title: "\(n) Chrome tab\(n == 1 ? "" : "s") not opened for \(Limit.tabs.text(s.limits[.tabs]))",
                           detail: titles + (n > 3 ? " and \(n - 3) more." : "."),
                           button: n == 1 ? "Close it" : "Close \(n) tabs",
                           confirm: "This can include pinned tabs. You can reopen them from Chrome's history.",
                           action: .closeTabs(s.staleTabs)))
    }
    if !s.memorySaver {
        out.append(Finding(id: "saver", title: "Chrome's Memory Saver is off",
                           detail: "Turn it on to free memory from tabs you aren't using.",
                           button: "Open setting", action: .openMemorySaver))
    }

    for v in s.servers where v.age >= (s.origins[v.pid]?.ended == true ? Limits.endedAge : s.limits[.servers]) && !v.connected
        && v.pids.allSatisfy({ (s.idle[$0] ?? 0) >= Limits.leftoverIdle }) {
        out.append(Finding(id: "server-\(v.pid)", title: "\(v.project) has a server nobody is using",
                           detail: "\(v.name) has been on port \(portList(v.ports)) for \(duration(v.age)). Nothing is connected to it." + (s.origins[v.pid].map { " " + $0.sentence } ?? ""),
                           button: "Stop", action: .stopServer(v)))
    }

    for c in s.docker?.containers ?? [] {
        guard let idle = s.idleContainers[c.id], idle >= s.limits[.containers] else { continue }
        out.append(Finding(id: "container-\(c.id)", title: "Docker container \(c.name) is idle",
                           detail: "No real activity for \(duration(idle)), using \(c.memory). Stopping it keeps its data.",
                           button: "Stop", action: .stopContainer(c.id)))
    }
    if let app = s.docker?.app, s.dockerEmpty >= s.limits[.containers] {
        out.append(Finding(id: "docker", title: "Docker is on with no containers running",
                           detail: "It's been empty for \(duration(s.dockerEmpty)) but still reserves memory.",
                           button: "Quit Docker", action: .quitApp(app)))
    }

    var leaking: Set<String> = []
    for l in s.leaks where leaking.insert(l.name).inserted {
        out.append(Finding(id: "leak-\(l.name)", title: "\(l.name) keeps using more memory",
                           detail: "One process grew from \(size(l.from)) to \(size(l.to)) in 3 hours. Restarting the app usually fixes it.",
                           button: "Open Activity Monitor", action: .openActivityMonitor))
    }

    for app in s.idleApps where app.unused >= s.limits[.apps] && app.memory >= Limits.appMemory {
        out.append(Finding(id: "app-\(app.id)", title: "You haven't used \(app.name) for \(duration(app.unused))",
                           detail: "It's still open and using \(size(app.memory)).",
                           button: "Quit", action: .quitApp(app.id)))
    }

    for sim in s.simulators where !s.knownSimulators.contains(sim.id) {
        out.append(Finding(id: "new-\(sim.id)", title: "New simulator: \(sim.name)",
                           detail: "It was created after Moppy was set up, possibly by an agent.",
                           button: "Delete", confirm: "Delete it and all its app data?",
                           action: .deleteSimulator(sim.id)))
    }

    if !building {
        let unseen = hidden(s)
        for p in s.procs {
            guard let id = p.simulatorID else { continue }
            // One you can't see, with nothing connected to it, is easy to forget.
            let h = unseen.first { $0.id == "hidden-\(id)" }, forgotten = h != nil && h?.user == nil
            guard p.age >= (forgotten ? min(3600, s.limits[.simulators]) : s.limits[.simulators]) else { continue }
            let name = s.simulators.first { $0.id == id }?.name ?? "Simulator"
            out.append(Finding(id: "sim-\(id)", title: "\(name) has been on for \(duration(p.age))",
                               detail: (h.map { "It has no window and is using \(size($0.memory)). " + ($0.user.map { "\($0) is connected to it. " } ?? "") } ?? "") + "Check that no agent is testing on it.",
                               button: "Shut down", action: .shutDownSimulator(id)))
        }
    }

    let chrome = s.procs.filter(\.isChrome).reduce(0) { $0 + $1.memory }
    if Double(chrome) >= s.limits[.chrome] {
        out.append(Finding(id: "chrome", title: "Chrome is using \(gb(chrome))",
                           detail: "Restarting it brings your tabs back and frees leaked memory.",
                           button: "Restart Chrome",
                           confirm: "Unsaved forms will be lost, and any remote debugging will disconnect.",
                           action: .restartChrome))
    }

    if s.swapUsed >= Limits.swap {
        out.append(Finding(id: "swap", title: "\(gb(s.swapUsed)) has spilled from memory to disk",
                           detail: s.uptime > 14 * 86400
                               ? "Your Mac has been on for \(duration(s.uptime)). Restart it when you can."
                               : "Close an app or simulator you aren't using.",
                           button: nil, action: .none))
    }

    let cached = s.caches.reduce(0) { $0 + $1.size }
    if Double(cached) >= s.limits[.caches] {
        let top = s.caches.prefix(3).map { "\($0.name) \(size($0.size))" }.joined(separator: ", ")
        out.append(Finding(id: "disk", title: "Caches are using \(gb(cached))",
                           detail: "\(top).", button: "Review", action: .openStorage))
    }

    if !building {
        var named: Set<String> = []
        for app in s.busy where app.duration >= Limits.busy && named.insert(app.name).inserted {
            out.append(Finding(id: "busy-\(app.name)", title: "\(app.name) has been busy for \(Int(app.duration / 60)) minutes",
                               detail: "It's keeping a CPU core working. If you don't expect that, take a look.",
                               button: "Open Activity Monitor", action: .openActivityMonitor))
        }
    }

    if s.upload >= Limits.upload {
        out.append(Finding(id: "upload", title: "\(s.uploader ?? "Something") is uploading a lot",
                           detail: "Your Mac has averaged \(rate(s.upload)) over the last few minutes.",
                           button: "Open Activity Monitor", action: .openActivityMonitor))
    }
    return out
}

public func duration(_ t: TimeInterval) -> String {
    let h = Int(t / 3600)
    if h == 0 { let m = max(1, Int(t / 60)); return m == 1 ? "1 minute" : "\(m) minutes" }
    if h >= 48 { return "\(h / 24) days" }
    return h == 1 ? "1 hour" : "\(h) hours"
}

/// Tracks how long each process has used almost no CPU.
public struct IdleTracker {
    private var last: [Int32: (cpu: TimeInterval, seen: Date, since: Date)] = [:]
    public init() {}

    public mutating func update(_ procs: [Proc], now: Date) -> [Int32: TimeInterval] {
        var next = last, result: [Int32: TimeInterval] = [:]
        next.removeAll()
        for p in procs {
            guard let old = last[p.pid], p.cpu >= old.cpu, p.age >= now.timeIntervalSince(old.seen) - 2 else {
                next[p.pid] = (p.cpu, now, now); continue
            }
            // Idle daemons still do small periodic checks, about 0.2% of a core.
            let busy = p.cpu - old.cpu > max(1, now.timeIntervalSince(old.seen) * 0.01)
            let since = busy ? now : old.since
            next[p.pid] = (p.cpu, now, since)
            result[p.pid] = now.timeIntervalSince(since)
        }
        last = next
        return result
    }
}

/// Parses ps etime: [[dd-]hh:]mm:ss
public func parseElapsed(_ s: String) -> TimeInterval {
    let parts = s.split(separator: "-")
    let days = parts.count == 2 ? Double(parts[0]) ?? 0 : 0
    return days * 86400 + (parts.last ?? "").split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) }
}
