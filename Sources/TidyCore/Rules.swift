import Foundation

public struct Proc: Equatable {
    public var pid: Int32, age: TimeInterval, cpu: TimeInterval, memory: UInt64, command: String
    public init(pid: Int32, age: TimeInterval, cpu: TimeInterval = 0, memory: UInt64 = 0, command: String) {
        self.pid = pid; self.age = age; self.cpu = cpu; self.memory = memory; self.command = command
    }
    public var isGradleDaemon: Bool {
        executable.hasSuffix("/java") &&
            (command.contains("org.gradle.launcher.daemon.bootstrap.GradleDaemon")
                || command.contains("org.jetbrains.kotlin.daemon.KotlinCompileDaemon"))
    }
    public var isSymbolUpload: Bool {
        command.contains("/firebase-ios-sdk/Crashlytics/upload-symbols --build-phase")
            || command.hasSuffix("/firebase-ios-sdk/Crashlytics/run")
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
    public var reclaimable: UInt64 = 0
    public init() {}
}

public enum Action: Equatable {
    case stop([Int32])
    case shutDownSimulator(String)
    case deleteSimulator(String)
    case restartChrome
    case openMole
    case none
}

public struct Finding: Identifiable, Equatable {
    public var id: String, title: String, detail: String, button: String?
    public var confirm: String?
    public var action: Action
    public var automatic = false
}

public enum Limits {
    public static let gradleIdle: TimeInterval = 30 * 60
    public static let uploadAge: TimeInterval = 24 * 3600
    public static let simulatorAge: TimeInterval = 6 * 3600
    public static let chrome: UInt64 = 8 << 30
    public static let swap: UInt64 = 6 << 30
    public static let disk: UInt64 = 10 << 30
}

public func gb(_ bytes: UInt64) -> String { String(format: "%.1f GB", Double(bytes) / 1_073_741_824) }

public func evaluate(_ s: Snapshot) -> [Finding] {
    var out: [Finding] = []
    let building = s.procs.contains { $0.isBuild }

    let idle = s.procs.filter { $0.isGradleDaemon && (s.idle[$0.pid] ?? 0) >= Limits.gradleIdle }
    if !building, !idle.isEmpty {
        out.append(Finding(id: "gradle", title: "Idle Gradle is holding \(gb(idle.reduce(0) { $0 + $1.memory }))",
                           detail: "No build is running. The next build starts a little slower.",
                           button: "Stop Gradle", action: .stop(idle.map(\.pid)), automatic: true))
    }

    let uploads = s.procs.filter { $0.isSymbolUpload && $0.age >= Limits.uploadAge }
    if !uploads.isEmpty {
        out.append(Finding(id: "uploads", title: "Crashlytics uploads are stuck",
                           detail: "\(uploads.count) processes have been running for over a day.",
                           button: "Stop them", action: .stop(uploads.map(\.pid)), automatic: true))
    }

    for sim in s.simulators where !s.knownSimulators.contains(sim.id) {
        out.append(Finding(id: "new-\(sim.id)", title: "New simulator: \(sim.name)",
                           detail: "It was created after Tidy was set up, possibly by an agent.",
                           button: "Delete", confirm: "Delete it and all its app data?",
                           action: .deleteSimulator(sim.id)))
    }

    if !building {
        for p in s.procs where p.age >= Limits.simulatorAge {
            guard let id = p.simulatorID else { continue }
            let name = s.simulators.first { $0.id == id }?.name ?? "Simulator"
            out.append(Finding(id: "sim-\(id)", title: "\(name) has been on for \(duration(p.age))",
                               detail: "Check that no agent is testing on it.",
                               button: "Shut down", action: .shutDownSimulator(id)))
        }
    }

    let chrome = s.procs.filter(\.isChrome).reduce(0) { $0 + $1.memory }
    if chrome >= Limits.chrome {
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

    if s.reclaimable >= Limits.disk {
        out.append(Finding(id: "disk", title: "Build caches have grown to \(gb(s.reclaimable))",
                           detail: "Opens Mole in Terminal with a preview. Nothing is deleted until you confirm.",
                           button: "Open Mole", action: .openMole))
    }
    return out
}

public func duration(_ t: TimeInterval) -> String {
    let h = Int(t / 3600)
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
