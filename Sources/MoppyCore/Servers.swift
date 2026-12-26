import Darwin
import Foundation

/// Something started from a project folder that is listening on one or more ports.
public struct Server: Equatable, Identifiable {
    public var pid: Int32, name: String, project: String, ports: [Int], age: TimeInterval, connected: Bool
    /// The listening process, and any it started.
    public var pids: [Int32]
    public var id: Int32 { pid }
}

public struct Sockets: Equatable {
    public var ports: Set<Int> = []
    /// Open connections, by local port, with the ports at the other end.
    public var open: [Int: Set<Int>] = [:]
    public init(ports: Set<Int> = [], open: [Int: Set<Int>] = [:]) { self.ports = ports; self.open = open }
}

/// Parses `lsof -iTCP -F pnT`.
public func parseSockets(_ output: String) -> [Int32: Sockets] {
    var result: [Int32: Sockets] = [:]
    var pid: Int32 = 0, name = ""
    for line in output.split(separator: "\n") {
        switch line.first {
        case "p": pid = Int32(line.dropFirst()) ?? 0
        case "n": name = String(line.dropFirst())
        case "T" where line.hasPrefix("TST="):
            let ends = name.components(separatedBy: "->").map { $0.split(separator: ":").last.flatMap { Int($0) } }
            guard let port = ends[0] else { continue }
            if line == "TST=LISTEN" { result[pid, default: Sockets()].ports.insert(port) }
            if line == "TST=ESTABLISHED", ends.count == 2, let far = ends[1] {
                result[pid, default: Sockets()].open[port, default: []].insert(far)
            }
        default: break
        }
    }
    return result
}

/// The project a folder belongs to, or nil for places that aren't projects, such as home, Library and tool folders.
public func projectName(_ folder: String, home: String) -> String? {
    guard folder.hasPrefix(home + "/") else { return nil }
    let parts = folder.dropFirst(home.count + 1).split(separator: "/").map(String.init)
    // Worktrees: ~/tool/worktrees/<project>/<id>, or <project>/.claude/worktrees/<id>.
    if let i = parts.firstIndex(where: { $0 == "worktrees" || $0 == ".worktrees" }) {
        let before = parts[..<i].last { !$0.hasPrefix(".") }
        return before ?? (i + 1 < parts.count ? parts[i + 1] : nil)
    }
    guard let first = parts.first, !first.hasPrefix("."), first != "Library" else { return nil }
    return parts.last
}

public func servers(_ procs: [Proc], sockets: [Int32: Sockets], services: Set<Int32>, folders: [Int32: String], home: String) -> [Server] {
    let byID = Dictionary(procs.map { ($0.pid, $0) }, uniquingKeysWith: { $1 })
    func listens(_ p: Proc) -> Bool {
        guard !p.isSystem, !p.isGradleDaemon, !services.contains(p.pid), sockets[p.pid]?.ports.isEmpty == false else { return false }
        return folders[p.pid].flatMap { projectName($0, home: home) } != nil
    }
    // A server that starts others, as the Firebase emulators do, is listed once.
    var found: [Int32: [Proc]] = [:]
    for p in procs where listens(p) {
        var root = p, next = byID[p.parent], steps = 0
        while let q = next, steps < 50 { if listens(q) { root = q }; next = byID[q.parent]; steps += 1 }
        found[root.pid, default: []].append(p)
    }
    return found.compactMap { pid, all in
        guard let root = byID[pid], let folder = folders[pid], let project = projectName(folder, home: home) else { return nil }
        let s = all.compactMap { sockets[$0.pid] }
        // Connections between the server's own parts don't mean anyone is using it.
        let own = Set(s.flatMap(\.open.keys))
        return Server(pid: pid, name: root.label, project: project, ports: Set(s.flatMap(\.ports)).sorted(), age: root.age,
                      connected: s.contains { x in x.open.contains { x.ports.contains($0) && !$1.isSubset(of: own) } }, pids: [pid] + all.map(\.pid).filter { $0 != pid }.sorted())
    }.sorted { ($0.project, $0.pid) < ($1.project, $1.pid) }
}

extension System {
    public static func servers(_ procs: [Proc], services: Set<Int32>) -> [Server] {
        let sockets = parseSockets(run("/usr/sbin/lsof", ["-nP", "-a", "-u", "\(getuid())", "-iTCP", "-F", "pnT"]))
        let folders = Dictionary(uniqueKeysWithValues: sockets.keys.compactMap { pid in folder(pid).map { (pid, $0) } })
        return MoppyCore.servers(procs, sockets: sockets, services: services, folders: folders,
                                home: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    /// Asks the kernel for a process's folder, which doesn't touch the folder or need permission to it.
    static func folder(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    }

    /// Stops a server if the same one is still listening. Its helpers get time to follow by themselves.
    public static func stop(_ server: Server) -> (result: StopResult, launches: [Launch]) {
        guard let now = servers(processes(), services: services()).first(where: { $0.pid == server.pid }),
              now.name == server.name, now.project == server.project, now.age >= server.age - 2 else { return (.changed, []) }
        let launch = Launch(server.pid)
        return (Stopper.stop(first: [server.pid], then: now.pids, force: true), launch.map { [$0] } ?? [])
    }
}
