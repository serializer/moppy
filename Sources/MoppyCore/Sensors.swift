import Darwin
import Foundation
import IOKit

/// Takes readings. CPU and network are measured between one call and the next.
public final class Sensors: @unchecked Sendable {
    private var ticks: (busy: Double, total: Double)?
    private var bytes: (down: UInt64, up: UInt64, at: Date)?
    public init() {}

    public func read(findNetworkApp: Bool) -> Reading {
        var r = Reading()
        r.ram = ProcessInfo.processInfo.physicalMemory
        r.swap = System.swapUsed()
        r.memory = Self.memoryUsed(of: r.ram)
        r.gpu = Self.gpu()
        r.hot = [.serious, .critical].contains(ProcessInfo.processInfo.thermalState)
        var level: Int32 = 1, n = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &n, nil, 0) == 0 { r.pressure = Int(level) }

        if let t = Self.cpuTicks() {
            if let old = ticks, t.total > old.total { r.cpu = (t.busy - old.busy) / (t.total - old.total) }
            ticks = t
        }
        let b = Self.network(), now = Date()
        if let old = bytes, now > old.at, b.down >= old.down, b.up >= old.up {
            let s = now.timeIntervalSince(old.at)
            r.down = Double(b.down - old.down) / s; r.up = Double(b.up - old.up) / s
        }
        bytes = (b.down, b.up, now)
        if findNetworkApp, r.down + r.up > 200_000 {
            r.topNetwork = parseNettop(System.run("/usr/bin/nettop", ["-P", "-x", "-d", "-L", "2", "-s", "1", "-J", "bytes_in,bytes_out"]))
        }
        return r
    }

    /// CPU time of every process, including other users'.
    public static func usage() -> [Usage] {
        System.run("/bin/ps", ["-Axo", "pid=,time=,comm="]).split(separator: "\n").compactMap { line in
            let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard f.count == 3, let pid = Int32(f[0]) else { return nil }
            let path = f[2].trimmingCharacters(in: .whitespaces)
            return Usage(pid: pid, cpu: parseElapsed(String(f[1])), name: appName(path), path: path)
        }
    }

    /// Memory of each of your own processes, named by the app or tool it belongs to.
    /// `known` holds the processes seen last time, so only new ones are looked up.
    public static func memory(_ list: [Usage], known: [Int32: Proc]) -> (use: [(name: String, memory: UInt64)], procs: [Int32: Proc]) {
        let mine = list.map { ($0, System.usage($0.pid).0) }.filter { $0.1 > 0 }
        let new = mine.filter { known[$0.0.pid]?.path != $0.0.path }.map(\.0.pid)
        var procs = known
        if !new.isEmpty { for p in System.processes(only: new) { procs[p.pid] = p } }
        let live = Set(mine.map(\.0.pid))
        procs = procs.filter { live.contains($0.key) }
        return (mine.map { (memoryGroup($0.0.path, procs[$0.0.pid]), $0.1) }, procs)
    }

    private static func cpuTicks() -> (busy: Double, total: Double)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        let busy = Double(t.0) + Double(t.1) + Double(t.3)
        return (busy, busy + Double(t.2))
    }

    /// App, wired and compressed memory, as Activity Monitor counts "Memory Used".
    private static func memoryUsed(of ram: UInt64) -> Double {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return 0 }
        let pages = Double(info.internal_page_count) - Double(info.purgeable_count) + Double(info.wire_count) + Double(info.compressor_page_count)
        return min(1, max(0, pages * Double(vm_kernel_page_size) / Double(ram)))
    }

    private static func gpu() -> Double {
        var list: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &list) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(list) }
        var best = 0.0
        while case let item = IOIteratorNext(list), item != 0 {
            defer { IOObjectRelease(item) }
            let stats = IORegistryEntryCreateCFProperty(item, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any]
            best = max(best, (stats?["Device Utilization %"] as? Double ?? 0) / 100)
        }
        return best
    }

    /// Totals for Wi-Fi and Ethernet. VPN tunnels are left out because their traffic also passes through these.
    private static func network() -> (down: UInt64, up: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0 else { return (0, 0) }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 6, &buf, &size, nil, 0) == 0 else { return (0, 0) }
        var down: UInt64 = 0, up: UInt64 = 0, at = 0
        buf.withUnsafeBytes { raw in
            while at + MemoryLayout<if_msghdr>.size <= size {
                let head = raw.loadUnaligned(fromByteOffset: at, as: if_msghdr.self)
                guard head.ifm_msglen > 0 else { break }
                if Int32(head.ifm_type) == RTM_IFINFO2, at + MemoryLayout<if_msghdr2>.size <= size {
                    let m = raw.loadUnaligned(fromByteOffset: at, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(m.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                        down += m.ifm_data.ifi_ibytes; up += m.ifm_data.ifi_obytes
                    }
                }
                at += Int(head.ifm_msglen)
            }
        }
        return (down, up)
    }
}
