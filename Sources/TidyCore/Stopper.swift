import Darwin
import Foundation

/// A process and when it started. The number alone isn't enough, because macOS reuses it.
public struct ProcRef: Equatable, Hashable {
    public var pid: Int32, start: Double

    public init?(_ pid: Int32) {
        guard pid > 1, let s = Self.start(of: pid) else { return nil }
        self.pid = pid; start = s
    }

    static func start(of pid: Int32) -> Double? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_status != UInt32(SZOMB) else { return nil }
        return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6
    }

    public var isRunning: Bool { Self.start(of: pid) == start }
}

public enum StopResult: Equatable {
    /// It had already gone, or no longer qualifies, so nothing was touched.
    case changed
    case stopped(Int)
    /// It was asked to stop and is still running.
    case refused
}

enum Stopper {
    /// Asks processes to stop and waits to see that they did.
    /// `first` gets time to close its helpers itself. With `force`, whatever is left is then ended.
    static func stop(first: [Int32], then helpers: [Int32] = [], force: Bool, patience: TimeInterval = 10) -> StopResult {
        let me = getpid()
        let roots = first.filter { $0 != me }.compactMap(ProcRef.init), rest = helpers.filter { $0 != me && !first.contains($0) }.compactMap(ProcRef.init)
        guard !roots.isEmpty else { return .changed }
        func signal(_ list: [ProcRef], _ s: Int32) { for r in list where r.isRunning { kill(r.pid, s) } }
        func wait(_ list: [ProcRef], _ seconds: TimeInterval) -> [ProcRef] {
            let end = Date().addingTimeInterval(seconds)
            var left = list.filter(\.isRunning)
            while !left.isEmpty, Date() < end { usleep(100_000); left = left.filter(\.isRunning) }
            return left
        }
        signal(roots, SIGTERM)
        var left = wait(roots, patience)
        if !left.isEmpty, !force { return .refused }
        // Helpers usually follow on their own.
        left += wait(rest, 2)
        signal(left, SIGTERM)
        left = wait(left, 2)
        if force { signal(left, SIGKILL); left = wait(left, 2) }
        return left.isEmpty ? .stopped(roots.count + rest.count) : .refused
    }
}
