import Foundation

/// One reading of the Mac. Fractions run from 0 to 1, network rates are bytes per second.
public struct Reading: Equatable {
    public var cpu = 0.0, gpu = 0.0, memory = 0.0
    public var down = 0.0, up = 0.0
    public var swap: UInt64 = 0, ram: UInt64 = 1
    /// 1 is normal, 2 is a warning, 4 is critical, as macOS reports it.
    public var pressure = 1
    public var hot = false
    public var at = Date(timeIntervalSince1970: 0)
    public var topCPU: String?, topMemory: String?, topNetwork: String?
    public init() {}
}

public struct Health: Equatable {
    public var score: Int, label: String, reason: String
    /// Points lost to memory alone.
    public var memoryCost: Int
    public init(score: Int, label: String, reason: String, memoryCost: Int = 0) { self.score = score; self.label = label; self.reason = reason; self.memoryCost = memoryCost }
}

/// Scores strain, not activity: a short burst of work costs nothing, so `cpu`, `gpu` and `squeezed` are five-minute averages.
/// macOS can turn its memory warning on and off every few seconds, so counting it live would make the score jump.
public func health(_ r: Reading, cpu: Double, gpu: Double, squeezed: Double, leftovers: Int) -> Health {
    func over(_ v: Double, _ from: Double, _ to: Double) -> Double { min(max((v - from) / (to - from), 0), 1) }
    let costs: [(Double, String)] = [
        (over(Double(r.swap) / Double(r.ram), 0.05, 0.5) * 30, "Memory has spilled to disk."),
        ((r.pressure >= 4 ? 1 : squeezed) * 35, r.pressure >= 4 ? "Memory is running out." : r.pressure >= 2 ? "Memory is tight." : "Memory was tight a moment ago."),
        (over(cpu, 0.5, 1) * 20, "The CPU has been busy for a while."),
        (over(gpu, 0.6, 1) * 10, "The GPU has been busy for a while."),
        (r.hot ? 15 : 0, "Your Mac is hot and slowing down."),
        (Double(min(leftovers, 4) * 5), leftovers == 1 ? "One thing needs cleaning up." : "\(leftovers) things need cleaning up."),
    ]
    let score = max(0, 100 - Int(costs.reduce(0) { $0 + $1.0 }.rounded()))
    let worst = costs.max { $0.0 < $1.0 }!
    return Health(score: score, label: score >= 80 ? "Good" : score >= 60 ? "Fair" : "Strained",
                  reason: worst.0 >= 3 ? worst.1 : "Everything is running normally.", memoryCost: Int((costs[0].0 + costs[1].0).rounded()))
}

/// Moves `old` toward `new` so that it reflects roughly the last five minutes.
public func average(_ old: Double?, _ new: Double, elapsed: TimeInterval) -> Double {
    guard let old else { return new }
    return old + (new - old) * (1 - exp(-elapsed / 300))
}

public struct Usage: Equatable {
    public var pid: Int32, cpu: TimeInterval, name: String, path: String
    public init(pid: Int32, cpu: TimeInterval, name: String, path: String = "") { self.pid = pid; self.cpu = cpu; self.name = name; self.path = path }
}

public struct BusyApp: Equatable {
    public var pid: Int32, name: String, duration: TimeInterval
}

/// Finds the busiest app now, and processes that have kept a core busy without a break.
public struct CPUTracker {
    private var last: [Int32: Usage] = [:]
    private var seen: Date?
    private var since: [Int32: Date] = [:]
    public init() {}

    public mutating func update(_ list: [Usage], now: Date) -> (top: String?, busy: [BusyApp]) {
        defer { last = Dictionary(list.map { ($0.pid, $0) }, uniquingKeysWith: { $1 }); seen = now }
        guard let seen, now > seen else { return (nil, []) }
        let elapsed = now.timeIntervalSince(seen)
        var cores: [String: Double] = [:], still: [Int32: Date] = [:], busy: [BusyApp] = []
        for u in list {
            guard let old = last[u.pid], old.name == u.name, u.cpu >= old.cpu else { continue }
            let load = (u.cpu - old.cpu) / elapsed
            cores[u.name, default: 0] += load
            if load > 0.8 {
                let start = since[u.pid] ?? seen
                still[u.pid] = start
                busy.append(BusyApp(pid: u.pid, name: u.name, duration: now.timeIntervalSince(start)))
            }
        }
        since = still
        let top = cores.max { $0.value < $1.value }
        return (top.flatMap { $0.value > 0.02 ? $0.key : nil }, busy)
    }
}

/// "/Applications/Google Chrome.app/…/Helper" becomes "Google Chrome".
public func appName(_ path: String) -> String {
    if let r = path.range(of: ".app/") {
        return String(path[..<r.lowerBound].split(separator: "/").last ?? "")
    }
    return String(path.split(separator: "/").last ?? "")
}

public func rate(_ bytes: Double) -> String {
    bytes >= 1e6 ? String(format: "%.1f MB/s", bytes / 1e6) : "\(Int(bytes / 1e3)) KB/s"
}

/// Reads `nettop -P -x -d -L 2` and returns the busiest app in the second sample.
public func parseNettop(_ output: String) -> String? {
    guard let sample = output.components(separatedBy: "bytes_in").last else { return nil }
    var totals: [String: Double] = [:]
    for line in sample.split(separator: "\n") {
        let f = line.split(separator: ",")
        guard f.count >= 3, let i = Double(f[1]), let o = Double(f[2]), let dot = f[0].lastIndex(of: ".") else { continue }
        totals[String(f[0][..<dot]).trimmingCharacters(in: .whitespaces), default: 0] += i + o
    }
    return totals.max { $0.value < $1.value }.flatMap { $0.value > 0 ? $0.key : nil }
}
