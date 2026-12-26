import Foundation

/// A background process whose parent has exited, together with everything it started.
public struct Leftover: Equatable {
    public var name: String, pids: [Int32], memory: UInt64, age: TimeInterval
    public var origin: Origin?
}

public struct IdleApp: Equatable {
    public var id: String, name: String, memory: UInt64, unused: TimeInterval
    public init(id: String, name: String, memory: UInt64, unused: TimeInterval) {
        self.id = id; self.name = name; self.memory = memory; self.unused = unused
    }
}

/// Finds forgotten processes without knowing which tool started them. A process qualifies when it:
/// - was handed to launchd because its parent exited, but isn't a launchd service or an open app
/// - isn't part of macOS
/// - has run for as long as you chose, 12 hours at first, or for 30 minutes if the agent session that started it has ended
/// - has been idle for 30 minutes, and so have its children
public func leftovers(_ s: Snapshot) -> [Leftover] {
    let serving = Set(s.servers.flatMap(\.pids)) // these have their own rule
    let children = Dictionary(grouping: s.procs, by: \.parent)
    func tree(_ p: Proc) -> [Proc] { [p] + (children[p.pid] ?? []).flatMap(tree) }

    var groups: [String: Leftover] = [:]
    for p in s.procs where p.parent == 1 && p.age >= (s.origins[p.pid]?.ended == true ? Limits.endedAge : s.limits[.leftovers]) && !s.services.contains(p.pid) {
        guard !serving.contains(p.pid), !p.isSystem, !p.keepsSessions, !p.isGradleDaemon, p.helper == nil, p.simulatorID == nil else { continue }
        let all = tree(p)
        guard all.allSatisfy({ (s.idle[$0.pid] ?? 0) >= Limits.leftoverIdle }) else { continue }
        var g = groups[p.label] ?? Leftover(name: p.label, pids: [], memory: 0, age: 0)
        g.pids += all.map(\.pid)
        g.memory += all.reduce(0) { $0 + $1.memory }
        g.age = max(g.age, p.age)
        g.origin = g.origin ?? s.origins[p.pid]
        groups[p.label] = g
    }
    return groups.values.filter { !s.kept.contains($0.name) }.sorted { $0.memory > $1.memory }
}

extension Proc {
    var isSystem: Bool {
        ["/System/", "/Library/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Applications/"].contains { path.hasPrefix($0) }
    }

    /// These detach on purpose and can hold open terminals or keys.
    var keepsSessions: Bool {
        ["tmux", "screen", "zellij", "mosh-server", "ssh-agent", "gpg-agent", "ssh"]
            .contains { path.split(separator: "/").last.map(String.init) == $0 }
    }

    /// The script's name when an interpreter is running one, such as "server.js" instead of "node".
    public var label: String {
        let name = appName(path)
        let interpreters = ["node", "python", "ruby", "bun", "deno", "sh", "bash", "zsh", "perl"]
        guard interpreters.contains(where: { name.lowercased().hasPrefix($0) }), command.hasPrefix(path) else { return name }
        // Many tools use the same few script names, so those get their folder's name too.
        let common = ["run", "start", "main", "index", "server", "cli", "app", "daemon", "worker", "__main__"]
        let script = command.dropFirst(path.count).split(separator: " ").first { !$0.hasPrefix("-") }
        guard let parts = script?.split(separator: "/").map(String.init), let file = parts.last else { return name }
        return common.contains(file.components(separatedBy: ".")[0]) && parts.count > 1 ? parts.suffix(2).joined(separator: "/") : file
    }
}
