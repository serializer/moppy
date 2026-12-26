import Foundation

/// An app, tool or simulator and all the memory its processes use, including what macOS has compressed or swapped.
public struct MemoryUser: Equatable, Identifiable {
    public var name: String, memory: UInt64, count: Int
    /// The change over the last few minutes, in bytes.
    public var change: Int64
    public var id: String { name }
    public init(name: String, memory: UInt64, count: Int = 1, change: Int64 = 0) { self.name = name; self.memory = memory; self.count = count; self.change = change }

    /// Smaller changes are normal and only distract.
    public static let notable: Int64 = 300 << 20
    public var detail: String {
        size(memory) + (change >= Self.notable ? ", up \(size(UInt64(change))) recently" : change <= -Self.notable ? ", down \(size(UInt64(-change))) recently" : "")
    }
}

/// Adds up memory by app, and notices what has grown.
public struct MemoryTracker {
    static let span: TimeInterval = 600
    private var samples: [(at: Date, totals: [String: UInt64])] = []
    public init() {}

    /// The biggest first.
    public mutating func update(_ list: [(name: String, memory: UInt64)], now: Date) -> [MemoryUser] {
        var totals: [String: UInt64] = [:], counts: [String: Int] = [:]
        for u in list where u.memory > 0 { totals[u.name, default: 0] += u.memory; counts[u.name, default: 0] += 1 }
        samples.removeAll { now.timeIntervalSince($0.at) > Self.span || $0.at > now }
        let before = samples.first?.totals
        samples.append((now, totals))
        return totals.map { name, memory in
            MemoryUser(name: name, memory: memory, count: counts[name] ?? 1, change: before.map { Int64(memory) - Int64($0[name] ?? 0) } ?? 0)
        }.sorted { ($0.memory, $1.name) > ($1.memory, $0.name) }
    }
}

/// The last time macOS warned about memory, and what had grown the most.
public struct TightMoment: Equatable {
    public var at: Date, name: String?, growth: Int64

    /// Keeps the biggest growth seen during one stretch of warnings.
    public static func update(_ old: TightMoment?, pressure: Int, users: [MemoryUser], now: Date) -> TightMoment? {
        guard pressure >= 2 else { return old.flatMap { now.timeIntervalSince($0.at) < 3600 ? $0 : nil } }
        let top = users.max { $0.change < $1.change }.flatMap { $0.change >= MemoryUser.notable ? $0 : nil }
        if let old, now.timeIntervalSince(old.at) < 300, old.growth >= top?.change ?? 0 { return TightMoment(at: now, name: old.name, growth: old.growth) }
        return TightMoment(at: now, name: top?.name, growth: top?.change ?? 0)
    }

    public func sentence(_ time: String) -> String {
        "Memory was tight at \(time)." + (name.map { " \($0) had just grown by \(size(UInt64(growth)))." } ?? "")
    }
}

/// How strongly macOS is warning about memory, from 0 to 1.
public func squeeze(_ pressure: Int) -> Double { pressure >= 4 ? 1 : pressure >= 2 ? 20.0 / 35 : 0 }

public let simulatorGroup = "iOS Simulator"

/// The name to add a process up under. `proc` has the arguments, and is nil for processes that aren't yours or are very new.
public func memoryGroup(_ path: String, _ proc: Proc?) -> String {
    if ["/CoreSimulator/", "/CoreSimulator.framework/", "/SimulatorKit.framework/", "/SimMetalHost", "/Simulator.app/"].contains(where: path.contains) { return simulatorGroup }
    guard let proc, proc.path == path else { return appName(path) }
    return proc.isGradleDaemon ? "Gradle" : proc.agentName ?? proc.helper?.name ?? proc.label
}

/// Agents running inside an app, such as a terminal. They stop when it quits.
public func agentsInside(_ folder: String, _ procs: [Proc]) -> Int {
    let byID = Dictionary(procs.map { ($0.pid, $0) }, uniquingKeysWith: { $1 })
    return procs.filter { p in
        guard p.agentName != nil, byID[p.parent]?.agentName == nil else { return false }
        var at = byID[p.parent], steps = 0
        while let q = at, steps < 50 { if q.path.hasPrefix(folder + "/") { return true }; at = byID[q.parent]; steps += 1 }
        return false
    }.count
}

extension Finding {
    /// Frees disk space, and does nothing for memory or speed.
    public var isDisk: Bool {
        switch action {
        case .openStorage, .trashWorktrees, .deleteSimulator: true
        case .all(let list): list.allSatisfy(\.isDisk)
        default: false
        }
    }
}
