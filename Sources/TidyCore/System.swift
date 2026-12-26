import Darwin
import Foundation

public enum System {
    @discardableResult
    public static func run(_ path: String, _ args: [String]) -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env
        guard (try? p.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    public static func processes() -> [Proc] {
        run("/bin/ps", ["-U", "\(getuid())", "-xo", "pid=,etime=,command="]).split(separator: "\n").compactMap { line in
            let f = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard f.count == 3, let pid = Int32(f[0]) else { return nil }
            let (mem, cpu) = usage(pid)
            return Proc(pid: pid, age: parseElapsed(String(f[1])), cpu: cpu, memory: mem,
                        command: f[2].trimmingCharacters(in: .whitespaces))
        }
    }

    private static let tick: Double = {
        var t = mach_timebase_info_data_t()
        mach_timebase_info(&t)
        return Double(t.numer) / Double(t.denom) / 1e9
    }()

    static func usage(_ pid: Int32) -> (UInt64, TimeInterval) {
        var info = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? (info.ri_phys_footprint, Double(info.ri_user_time + info.ri_system_time) * tick) : (0, 0)
    }

    public static func swapUsed() -> UInt64 {
        var x = xsw_usage(), n = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &x, &n, nil, 0) == 0 ? x.xsu_used : 0
    }

    /// Time since boot, including sleep. systemUptime leaves sleep out.
    public static func uptime() -> TimeInterval {
        var t = timeval(), n = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &t, &n, nil, 0) == 0 else { return 0 }
        return Date().timeIntervalSince1970 - Double(t.tv_sec)
    }

    public static func simulators() -> [Simulator] {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Developer/CoreSimulator/Devices")
        let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return items.compactMap { url in
            guard let d = NSDictionary(contentsOf: url.appending(path: "device.plist")),
                  let name = d["name"] as? String else { return nil }
            return Simulator(id: url.lastPathComponent, name: name)
        }.sorted { $0.name < $1.name }
    }

    /// Size of rebuildable caches. These folders need no privacy permission, unlike a full Mole scan,
    /// whose prompts can block other apps until they are answered.
    public static func cacheSize() -> UInt64 {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = [".cache/uv", ".npm/_cacache", "Library/Developer/Xcode/DerivedData", "Library/Caches/Homebrew",
                     "Library/Caches/CocoaPods", "Library/Caches/org.swift.swiftpm"].map { "\(home)/\($0)" }
        return run("/usr/bin/nice", ["-n", "15", "/usr/bin/du", "-sk"] + paths).split(separator: "\n")
            .compactMap { UInt64($0.prefix { $0.isNumber }) }.reduce(0, +) * 1024
    }

    /// Stops only processes that still qualify, so a reused PID or a new build is never hit.
    public static func stop(_ pids: [Int32]) -> Int {
        let now = processes()
        let building = now.contains { $0.isBuild }
        return now.filter { p in
            pids.contains(p.pid) && ((p.isGradleDaemon && !building) || (p.isSymbolUpload && p.age >= Limits.uploadAge))
        }.filter { kill($0.pid, SIGTERM) == 0 }.count
    }
}
