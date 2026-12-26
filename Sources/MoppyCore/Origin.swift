import Darwin
import Foundation

/// Which coding agent started a process.
public struct Origin: Equatable, Codable {
    public var agent: String, session: String?, agentPID: Int32?
    /// True only when Moppy knows which session it was and that it's gone.
    public var ended = false
    public init(agent: String, session: String? = nil, agentPID: Int32? = nil, ended: Bool = false) {
        self.agent = agent; self.session = session; self.agentPID = agentPID; self.ended = ended
    }
    public var sentence: String { ended ? "\(agent) started it, and that session has ended." : "\(agent) started it." }
}

/// How a process was started: its program, arguments, environment and folder. Kept in memory only,
/// because an environment can hold passwords.
public struct Launch {
    var path: String, arguments: [String], environment: [String: String], folder: String

    init?(_ pid: Int32) {
        // macOS hides the environment of its own programs. Without it, a restart wouldn't be the same.
        guard let raw = Launch.read(pid), !raw.environment.isEmpty, let folder = System.folder(pid) else { return nil }
        var buffer = [CChar](repeating: 0, count: 4096)
        path = proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : raw.path
        arguments = Array(raw.arguments.dropFirst())
        // These belong to one Claude session and mean nothing to a process started later.
        environment = raw.environment.filter { !$0.key.hasPrefix("CLAUDE_CODE_MESSAGING") }
        self.folder = folder
    }

    /// Starts it again, and checks that it's still there a moment later.
    func start() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.environment = environment
        p.currentDirectoryURL = URL(fileURLWithPath: folder)
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        Thread.sleep(forTimeInterval: 1.5)
        return p.isRunning
    }

    /// macOS allows this only for your own processes.
    static func read(_ pid: Int32) -> (path: String, arguments: [String], environment: [String: String])? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid], size = 1 << 20
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &data, &size, nil, 0) == 0, size > 4 else { return nil }
        return parse(data[..<size])
    }

    /// The layout is a count, the program, padding, the arguments, then the environment, each ending in a zero.
    static func parse(_ data: ArraySlice<UInt8>) -> (path: String, arguments: [String], environment: [String: String])? {
        guard data.count > 4 else { return nil }
        let count = data.prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        var at = data.startIndex + 4
        func next() -> String? {
            guard at < data.endIndex, let end = data[at...].firstIndex(of: 0) else { return nil }
            defer { at = end + 1 }
            return String(decoding: data[at..<end], as: UTF8.self)
        }
        guard let path = next() else { return nil }
        while at < data.endIndex, data[at] == 0 { at += 1 }
        var arguments: [String] = [], environment: [String: String] = [:]
        for _ in 0..<count { guard let a = next() else { return nil }; arguments.append(a) }
        while let e = next(), !e.isEmpty { if let i = e.firstIndex(of: "=") { environment[String(e[..<i])] = String(e[e.index(after: i)...]) } }
        return (path, arguments, environment)
    }
}

/// Reads the marks agents leave in the environment of what they start.
func origin(from e: [String: String]) -> Origin? {
    if e["CLAUDECODE"] == "1" { return Origin(agent: "Claude Code", session: e["CLAUDE_CODE_SESSION_ID"], agentPID: e["CLAUDE_PID"].flatMap { Int32($0) }) }
    if let id = e["CODEX_THREAD_ID"] { return Origin(agent: "Codex", session: id) }
    if e["CODEX_SANDBOX"] != nil || e["CODEX_SANDBOX_NETWORK_DISABLED"] != nil { return Origin(agent: "Codex") }
    if e["GEMINI_CLI"] == "1" { return Origin(agent: "Gemini CLI") }
    return nil
}

/// Remembers who started what, so the answer survives the agent quitting.
public struct OriginTracker {
    struct Known { var start: Double, origin: Origin? }
    private var known: [Int32: Known] = [:]
    public init() {}

    public mutating func update(_ procs: [Proc]) -> [Int32: Origin] {
        update(procs, start: ProcRef.start) { Launch.read($0).flatMap { origin(from: $0.environment) } }
    }

    mutating func update(_ procs: [Proc], start: (Int32) -> Double?, read: (Int32) -> Origin?) -> [Int32: Origin] {
        let byID = Dictionary(procs.map { ($0.pid, $0) }, uniquingKeysWith: { $1 })
        var next: [Int32: Known] = [:]
        for p in procs where !p.isSystem && p.agentName == nil {
            guard let began = start(p.pid) else { continue }
            if let k = known[p.pid], k.start == began, k.origin != nil { next[p.pid] = k; continue }
            var found = known[p.pid]?.start == began ? nil : read(p.pid)
            // Agents that leave no mark can still be seen while they're the parent.
            var q = byID[p.parent], steps = 0
            while found == nil, let a = q, steps < 50 {
                if let name = a.agentName { found = Origin(agent: name, agentPID: a.pid) }
                q = byID[a.parent]; steps += 1
            }
            next[p.pid] = Known(start: began, origin: found)
        }
        known = next

        let agents = procs.filter { $0.agentName != nil }
        var alive: [Int32: Bool] = [:]
        for a in agents { alive[a.pid] = true }
        // A resumed session has a new process but the same id.
        let resumed = Set(next.values.compactMap(\.origin).filter { $0.agentPID.map { alive[$0] == true } ?? false }.compactMap(\.session))
        return next.compactMapValues { k in
            guard var o = k.origin else { return nil }
            if let pid = o.agentPID, alive[pid] != true, !(o.session.map { id in resumed.contains(id) || agents.contains { $0.command.contains(id) } } ?? false) { o.ended = true }
            return o
        }
    }
}
