import Foundation

/// A background process whose parent has exited, together with everything it started.
public struct Leftover: Equatable {
    public var name: String, pids: [Int32], memory: UInt64, age: TimeInterval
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
/// - has run for half a day, and it and its children have been idle for 30 minutes
public func leftovers(_ s: Snapshot) -> [Leftover] {
    let children = Dictionary(grouping: s.procs, by: \.parent)
    func tree(_ p: Proc) -> [Proc] { [p] + (children[p.pid] ?? []).flatMap(tree) }

    var groups: [String: Leftover] = [:]
    for p in s.procs where p.parent == 1 && p.age >= Limits.leftoverAge && !s.services.contains(p.pid) {
        guard !p.isSystem, !p.keepsSessions, !p.isGradleDaemon, !p.isSymbolUpload, p.simulatorID == nil else { continue }
        let all = tree(p)
        guard all.allSatisfy({ (s.idle[$0.pid] ?? 0) >= Limits.leftoverIdle }) else { continue }
        var g = groups[p.label] ?? Leftover(name: p.label, pids: [], memory: 0, age: 0)
        g.pids += all.map(\.pid)
        g.memory += all.reduce(0) { $0 + $1.memory }
        g.age = max(g.age, p.age)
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
        let script = command.dropFirst(path.count).split(separator: " ").first { !$0.hasPrefix("-") }
        return script.flatMap { $0.split(separator: "/").last.map(String.init) } ?? name
    }
}
