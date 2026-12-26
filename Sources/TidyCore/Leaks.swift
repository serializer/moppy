import Foundation

public struct Leak: Equatable {
    public var name: String, from: UInt64, to: UInt64
}

/// Spots processes whose memory climbs for three hours without coming back down.
/// It compares the lowest point of each half hour, so normal rises and falls don't count.
public struct LeakTracker {
    static let slot: TimeInterval = 30 * 60, slots = 6
    static let minimum: UInt64 = 1 << 30, growth: UInt64 = 500 << 20

    private var history: [Int32: (label: String, low: [Int: UInt64])] = [:]
    public init() {}

    public mutating func update(_ procs: [Proc], now: Date) -> [Leak] {
        let current = Int(now.timeIntervalSince1970 / Self.slot)
        var next: [Int32: (label: String, low: [Int: UInt64])] = [:], leaks: [Leak] = []
        // Build daemons fill the heap they're given and stop there.
        for p in procs where p.memory > 100 << 20 && !p.isGradleDaemon {
            var h = history[p.pid] ?? (label: p.label, low: [:])
            if h.label != p.label { h = (label: p.label, low: [:]) } // a reused PID
            h.low = h.low.filter { $0.key > current - Self.slots }
            h.low[current] = min(h.low[current] ?? .max, p.memory)
            next[p.pid] = h
            let lows = ((current - Self.slots + 1)...current).compactMap { h.low[$0] }
            guard lows.count == Self.slots, let first = lows.first, let last = lows.last,
                  last >= Self.minimum, last - min(first, last) >= Self.growth, Double(last) >= Double(first) * 1.5,
                  zip(lows, lows.dropFirst()).allSatisfy({ $0 < $1 }) else { continue }
            leaks.append(Leak(name: p.label, from: first, to: p.memory))
        }
        history = next
        return leaks
    }
}
