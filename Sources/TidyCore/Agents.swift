import Foundation

public struct Agent: Equatable {
    public var pid: Int32, name: String, project: String?, pids: [Int32], memory: UInt64, idle: TimeInterval
}

let agentNames = ["claude": "Claude Code", "codex": "Codex", "gemini": "Gemini CLI", "opencode": "OpenCode", "cursor-agent": "Cursor Agent",
                  "aider": "Aider", "amp": "Amp", "goose": "Goose", "copilot": "Copilot CLI", "droid": "Droid", "qwen": "Qwen Code"]

extension Proc {
    var agentName: String? {
        guard !isSystem else { return nil }
        // Some run as a script, so the label is checked as well as the executable.
        if path.contains("/claude/versions/") { return "Claude Code" }
        return agentNames[path.split(separator: "/").last.map(String.init) ?? ""] ?? agentNames[label]
    }
}

func processTree(_ root: Proc, _ children: [Int32: [Proc]]) -> [Proc] {
    [root] + (children[root.pid] ?? []).flatMap { processTree($0, children) }
}

/// Coding agents that are open but, like everything they started, have done nothing for a while.
/// Detached ones have no session to go back to, so the leftovers rule handles those.
public func idleAgents(_ s: Snapshot) -> [Agent] {
    let byID = Dictionary(s.procs.map { ($0.pid, $0) }, uniquingKeysWith: { $1 }), children = Dictionary(grouping: s.procs, by: \.parent)
    return s.procs.compactMap { p in
        guard let name = p.agentName, p.parent != 1, byID[p.parent]?.agentName == nil else { return nil }
        let all = processTree(p, children), idle = all.map { s.idle[$0.pid] ?? 0 }.min() ?? 0
        guard idle >= s.limits[.agents] else { return nil }
        return Agent(pid: p.pid, name: name, project: s.projects[p.pid], pids: all.map(\.pid), memory: all.reduce(0) { $0 + $1.memory }, idle: idle)
    }.sorted { $0.memory > $1.memory }
}

extension System {
    /// Project names for running agents.
    public static func projects(_ procs: [Proc]) -> [Int32: String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return Dictionary(uniqueKeysWithValues: procs.filter { $0.agentName != nil }.compactMap { p in
            folder(p.pid).flatMap { projectName($0, home: home) }.map { (p.pid, $0) }
        })
    }

    /// Stops an agent if it's still the same one, then anything it left behind.
    /// An agent is never forced, because it may be saving your conversation.
    public static func stop(_ a: Agent) -> StopResult {
        guard let p = processes().first(where: { $0.pid == a.pid }), p.agentName == a.name, p.age >= Limit.agents.choices[0] else { return .changed }
        return Stopper.stop(first: [a.pid], then: a.pids, force: false)
    }

    /// Stops build helpers that still match.
    public static func stopHelpers(_ pids: [Int32]) -> StopResult {
        let now = processes()
        guard !now.contains(where: \.isBuild) else { return .changed }
        return Stopper.stop(first: now.filter { pids.contains($0.pid) && $0.helper != nil }.map(\.pid), force: true)
    }
}
