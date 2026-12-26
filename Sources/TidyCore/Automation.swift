import Foundation

/// A cleanup that repeats by itself.
public struct Automation: Codable, Equatable, Identifiable {
    public enum When: Codable, Equatable {
        /// As soon as something has been idle this many hours.
        case idle(hours: Int)
        case daily(hour: Int, minute: Int)
        /// When the agent session that started something has ended.
        case sessionEnds
        /// When the score is below 60.
        case strained
    }
    public enum Mode: String, Codable { case ask, auto }

    public var id = UUID()
    public var name: String, when: When, what: Set<Feature>, mode: Mode
    public var isOn = true
    /// The agent that set it up, if one did.
    public var author: String?
    /// For automations made for one piece of work.
    public var expires: Date?
    public var lastRun: Date?

    /// Only things that can be started again or put back. Agents, tabs, apps and files are never automated.
    public static let allowed: [Feature] = [.servers, .leftovers, .builds, .simulators, .docker, .worktrees]

    public init(name: String, when: When, what: Set<Feature>, mode: Mode = .ask, author: String? = nil, expires: Date? = nil) {
        self.name = name; self.when = when; self.what = what.intersection(Self.allowed); self.mode = mode; self.author = author; self.expires = expires
    }

    public static let presets = [
        Automation(name: "End of day", when: .daily(hour: 19, minute: 0), what: [.servers, .simulators, .builds, .docker]),
        Automation(name: "After an agent", when: .sessionEnds, what: [.servers, .leftovers]),
        Automation(name: "Under strain", when: .strained, what: [.builds, .servers, .simulators]),
        Automation(name: "Left alone", when: .idle(hours: 2), what: [.servers, .builds, .docker]),
    ]
}

/// Why an automation can't be used, or nil if it can.
public func problem(_ a: Automation, existing: [Automation]) -> String? {
    if a.name.isEmpty || a.name.count > 40 || a.name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) { return "It needs a name of up to 40 characters." }
    if existing.contains(where: { $0.id != a.id && $0.name.lowercased() == a.name.lowercased() }) { return "There's already an automation named \(a.name)." }
    if a.what.isEmpty { return "It needs at least one thing to clean up." }
    switch a.when {
    case .idle(let h) where !(1...168).contains(h): return "Idle hours can be from 1 to 168."
    case .daily(let h, let m) where !(0...23).contains(h) || !(0...59).contains(m): return "That isn't a time of day."
    default: return nil
    }
}

/// What an automation would clean up now. Whatever it asks for, nothing busy, connected or part of a running build is included.
public func targets(_ a: Automation, _ s: Snapshot) -> [Finding] {
    var need: TimeInterval = 5 * 60
    if case .idle(let h) = a.when { need = Double(h) * 3600 }
    let ended = a.when == .sessionEnds, building = s.procs.contains { $0.isBuild }
    func quiet(_ pids: [Int32]) -> Bool { !pids.isEmpty && pids.allSatisfy { (s.idle[$0] ?? 0) >= need } }
    func from(_ pid: Int32) -> Bool { !ended || s.origins[pid]?.ended == true }
    var out: [Finding] = []

    if a.what.contains(.servers) {
        for v in s.servers where !v.connected && quiet(v.pids) && from(v.pid) {
            out.append(Finding(id: "server-\(v.pid)", title: "\(v.name) in \(v.project)", detail: "", button: nil, action: .stopServer(v)))
        }
    }
    if a.what.contains(.leftovers) {
        for l in leftovers(s) where quiet(l.pids) && (!ended || l.origin?.ended == true) {
            out.append(Finding(id: "left-\(l.name)", title: l.name, detail: "", button: nil, action: .stopLeftover(l)))
        }
    }
    if a.what.contains(.builds), !building, !ended {
        let gradle = s.procs.filter { $0.isGradleDaemon && quiet([$0.pid]) }.map(\.pid)
        if !gradle.isEmpty { out.append(Finding(id: "gradle", title: "Gradle", detail: "", button: nil, action: .stop(gradle))) }
        // A helper with a warning holds something that would be lost, so it's never automated.
        for (name, all) in Dictionary(grouping: s.procs.filter { $0.helper != nil && $0.helper?.confirm == nil && quiet([$0.pid]) }, by: { $0.helper!.name }).sorted(by: { $0.key < $1.key }) {
            out.append(Finding(id: "helper-\(name)", title: name, detail: "", button: nil, action: .stopHelpers(all.map(\.pid))))
        }
    }
    if a.what.contains(.simulators), !building, !ended {
        for p in s.procs where p.age >= max(need, 30 * 60) {
            guard let id = p.simulatorID else { continue }
            out.append(Finding(id: "sim-\(id)", title: s.simulators.first { $0.id == id }?.name ?? "Simulator", detail: "", button: nil, action: .shutDownSimulator(id)))
        }
    }
    if a.what.contains(.docker), !ended {
        for c in s.docker?.containers ?? [] where (s.idleContainers[c.id] ?? 0) >= max(need, 30 * 60) {
            out.append(Finding(id: "container-\(c.id)", title: "Docker container \(c.name)", detail: "", button: nil, action: .stopContainer(c.id)))
        }
    }
    if a.what.contains(.worktrees), !ended, !s.worktrees.removable.isEmpty {
        let n = s.worktrees.removable.count
        out.append(Finding(id: "worktrees", title: "\(n) old worktree\(n == 1 ? "" : "s")", detail: "", button: nil, action: .trashWorktrees(s.worktrees.removable)))
    }
    return out
}

/// Whether it's time for an automation. A daily one that was missed runs when the Mac next wakes that day.
public func isDue(_ a: Automation, score: Int, now: Date, calendar: Calendar = .current) -> Bool {
    guard a.isOn, a.expires.map({ now < $0 }) ?? true else { return false }
    switch a.when {
    case .idle, .sessionEnds: return true
    case .strained: return score < 60 && now.timeIntervalSince(a.lastRun ?? .distantPast) > 30 * 60
    case .daily(let h, let m):
        guard let time = calendar.date(bySettingHour: h, minute: m, second: 0, of: now) else { return false }
        return now >= time && (a.lastRun ?? .distantPast) < time
    }
}

extension Automation {
    public var whenText: String {
        switch when {
        case .idle(let h): return "after \(h) idle hour\(h == 1 ? "" : "s")"
        case .daily(let h, let m):
            let d = Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
            return "every day at \(d.formatted(date: .omitted, time: .shortened))"
        case .sessionEnds: return "when an agent session ends"
        case .strained: return "when your Mac is strained"
        }
    }
}

/// Something stopped for now, to be started again.
public struct Paused: Identifiable {
    public var id = UUID()
    public var name: String, undo: Undo, until: Date?, author: String?
    public init(name: String, undo: Undo, until: Date?, author: String? = nil) { self.name = name; self.undo = undo; self.until = until; self.author = author }
}
