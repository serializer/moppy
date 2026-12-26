import Foundation

/// One agent session and everything it has running.
public struct AgentWork: Equatable, Identifiable {
    public struct Item: Equatable, Identifiable {
        public var name: String, count: Int, memory: UInt64
        public var id: String { name }
        public init(name: String, count: Int, memory: UInt64) { self.name = name; self.count = count; self.memory = memory }
    }
    public var id: String, agent: String, project: String?, ended: Bool, memory: UInt64, items: [Item]
    public init(id: String, agent: String, project: String?, ended: Bool, memory: UInt64, items: [Item]) {
        self.id = id; self.agent = agent; self.project = project; self.ended = ended; self.memory = memory; self.items = items
    }
}

public func agentWork(_ s: Snapshot) -> [AgentWork] {
    // Two processes of the same session can be known by its id or only by the agent's process.
    var sessions: [Int32: String] = [:]
    for o in s.origins.values { if let pid = o.agentPID, let id = o.session { sessions[pid] = id } }
    func key(_ o: Origin) -> String { o.session ?? o.agentPID.map { sessions[$0] ?? "pid\($0)" } ?? o.agent }

    var found: [String: AgentWork] = [:]
    for p in s.procs {
        if let name = p.agentName, p.parent != 1 {
            let k = sessions[p.pid] ?? "pid\(p.pid)"
            var w = found[k] ?? AgentWork(id: k, agent: name, project: nil, ended: false, memory: 0, items: [])
            w.project = w.project ?? s.projects[p.pid]; w.memory += p.memory; w.ended = false
            found[k] = w
        } else if let o = s.origins[p.pid] {
            let k = key(o)
            var w = found[k] ?? AgentWork(id: k, agent: o.agent, project: nil, ended: o.ended, memory: 0, items: [])
            let name = p.isGradleDaemon ? "Gradle" : p.helper?.name ?? p.label
            if let i = w.items.firstIndex(where: { $0.name == name }) { w.items[i].count += 1; w.items[i].memory += p.memory }
            else { w.items.append(.init(name: name, count: 1, memory: p.memory)) }
            w.memory += p.memory
            w.project = w.project ?? s.servers.first { $0.pids.contains(p.pid) }?.project
            found[k] = w
        }
    }
    return found.values.map { w in var w = w; w.items.sort { ($0.memory, $1.name) > ($1.memory, $0.name) }; return w }
        .sorted { ($0.ended ? 1 : 0, $1.memory, $0.id) < ($1.ended ? 1 : 0, $0.memory, $1.id) }
}
