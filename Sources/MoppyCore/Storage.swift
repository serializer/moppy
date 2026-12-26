import Foundation

/// A folder that tools fill up and can rebuild.
public struct Cache: Equatable, Codable {
    public var name: String, size: UInt64
    public init(name: String, size: UInt64) { self.name = name; self.size = size }
}

/// A command that can be stopped partway.
public final class Job: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var stopped = false
    public init() {}
    public var isStopped: Bool { lock.withLock { stopped } }

    public func cancel() { lock.withLock { stopped = true; process?.terminate() } }

    public func run(_ path: String, _ args: [String]) -> (status: Int32, text: String) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.environment = ProcessInfo.processInfo.environment.merging(
            ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", "HOMEBREW_NO_ENV_HINTS": "1", "NONINTERACTIVE": "1"]) { $1 }
        let started: Bool = lock.withLock {
            guard !stopped, (try? p.run()) != nil else { return false }
            process = p
            return true
        }
        guard started else { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        lock.withLock { process = nil }
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

/// Something Mole's preview says it can clear.
public struct Junk: Equatable, Identifiable {
    public var path: String, section: String, size: UInt64
    public init(path: String, section: String, size: UInt64) { self.path = path; self.section = section; self.size = size }
    public var id: String { path }
    public var name: String { path.split(separator: "/").suffix(1).joined() }
    public var folder: String { ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath }
}

/// Reads sizes such as "394.7MB", which Mole counts in thousands.
func parseSize(_ s: Substring) -> UInt64 {
    let n = Double(s.prefix { $0.isNumber || $0 == "." }) ?? 0, unit = s.drop { $0.isNumber || $0 == "." }.prefix(2).uppercased()
    return UInt64(n * (["KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12][unit] ?? 1))
}

/// Reads the list that `mo clean --dry-run` leaves behind.
public func parsePreview(_ text: String) -> [Junk] {
    var section = "", found: [Junk] = []
    for line in text.split(separator: "\n") {
        if line.hasPrefix("=== "), line.hasSuffix(" ===") { section = String(line.dropFirst(4).dropLast(4)) }
        guard line.hasPrefix("/"), let mark = line.range(of: "  # ", options: .backwards) else { continue }
        found.append(Junk(path: String(line[..<mark.lowerBound]), section: section, size: parseSize(line[mark.upperBound...])))
    }
    return found
}

/// Runs Mole, a separate program, for you. Moppy contains none of its code.
public enum Mole {
    static let home = FileManager.default.homeDirectoryForCurrentUser.path
    static var program: String? { ["/opt/homebrew/bin/mo", "/usr/local/bin/mo"].first { FileManager.default.isExecutableFile(atPath: $0) } }
    static var brew: String? { ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) } }
    static var keepFile: String { home + "/.config/mole/whitelist" }
    static let trash = home + "/.Trash"

    public static var isInstalled: Bool { program != nil }
    public static var hasHomebrew: Bool { brew != nil }

    public static func install(_ job: Job) -> Bool { _ = brew.map { job.run($0, ["install", "mole"]) }; return isInstalled }
    public static func update(_ job: Job) -> Bool { brew.map { job.run($0, ["upgrade", "mole"]).status == 0 } ?? false }

    /// Finds what could be cleared, without clearing it. Nil means it failed or was stopped.
    public static func preview(_ job: Job) -> [Junk]? {
        guard let program else { return nil }
        let list = home + "/.config/mole/clean-list.txt", began = Date()
        guard job.run(program, ["clean", "--dry-run"]).status == 0, !job.isStopped,
              // An old list would describe a different moment.
              let changed = (try? FileManager.default.attributesOfItem(atPath: list))?[.modificationDate] as? Date, changed >= began.addingTimeInterval(-1),
              let text = try? String(contentsOfFile: list, encoding: .utf8) else { return nil }
        return parsePreview(text).filter { $0.path != trash }
    }

    // MARK: What to keep

    /// Mole's own protections. A saved keep file replaces them, so they have to be written back into it.
    static func defaults() -> [String]? {
        guard let base = ["/opt/homebrew", "/usr/local"].map({ $0 + "/opt/mole/libexec/lib/core/base.sh" }).first(where: FileManager.default.fileExists) else { return nil }
        let out = System.run("/bin/bash", ["-c", "source \"$0\" >/dev/null 2>&1; printf '%s\\n' \"${DEFAULT_WHITELIST_PATTERNS[@]}\"", base])
        let lines = out.split(separator: "\n").map(String.init)
        return lines.count > 3 && lines.contains { $0.hasPrefix("/") } ? lines : nil
    }

    /// Adds and removes lines, and leaves everything else in the file as it was.
    static func edited(_ text: String, keep: Set<String>, release: Set<String>) -> String {
        func full(_ l: String) -> String { let t = l.trimmingCharacters(in: .whitespaces); return t.hasPrefix("~/") ? home + t.dropFirst(1) : t }
        var lines = text.components(separatedBy: "\n").filter { !release.contains(full($0)) }
        while lines.last?.isEmpty == true { lines.removeLast() }
        let have = Set(lines.map(full))
        return (lines + keep.subtracting(have).sorted()).joined(separator: "\n") + "\n"
    }

    static func keep(_ paths: Set<String>, release: Set<String> = []) -> Bool {
        let now: String
        if FileManager.default.fileExists(atPath: keepFile) {
            guard let text = try? String(contentsOfFile: keepFile, encoding: .utf8) else { return false }
            now = text
        } else {
            guard let d = defaults() else { return false }
            now = d.joined(separator: "\n")
        }
        try? FileManager.default.createDirectory(atPath: (keepFile as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        return (try? edited(now, keep: paths, release: release).write(toFile: keepFile, atomically: true, encoding: .utf8)) != nil
    }

    /// Clears everything Mole finds except `kept`, which it also leaves alone in future.
    /// The Trash is protected unless you ask, because it's how things Moppy removed can be put back.
    /// Returns what was freed, or nil if nothing was run.
    public static func clean(keeping kept: Set<String>, emptyTrash: Bool, _ job: Job) -> UInt64? {
        guard let program, keep(emptyTrash ? kept : kept.union([trash]), release: emptyTrash ? [trash] : []) else { return nil }
        defer { if emptyTrash { _ = keep([trash]) } }
        let before = lastRun()
        _ = job.run(program, ["clean"])
        guard let after = lastRun(), after.id != before?.id else { return nil }
        return after.size
    }

    private static func lastRun() -> (id: String, size: UInt64)? {
        guard let program, let d = try? JSONSerialization.jsonObject(with: Data(System.run(program, ["history", "--json", "--limit", "1"]).utf8)) as? JSON,
              let s = (d["sessions"] as? [JSON])?.first, let id = s["run_id"] as? String else { return nil }
        return (id, parseSize(Substring(s["size"] as? String ?? "")))
    }

    // MARK: What's using space

    public struct Entry: Equatable, Identifiable {
        public var name: String, path: String, size: UInt64, isFolder: Bool, isWhole: Bool
        public var id: String { path + name }
        public init(name: String, path: String, size: UInt64, isFolder: Bool, isWhole: Bool = true) {
            self.name = name; self.path = path; self.size = size; self.isFolder = isFolder; self.isWhole = isWhole
        }
    }

    static func parseUsage(_ data: Data) -> [Entry]? {
        guard let d = try? JSONSerialization.jsonObject(with: data) as? JSON, let list = d["entries"] as? [JSON] else { return nil }
        return list.compactMap { e in
            guard let name = e["name"] as? String, let path = e["path"] as? String, let size = e["size"] as? NSNumber, size.uint64Value > 0 else { return nil }
            return Entry(name: name, path: path, size: size.uint64Value, isFolder: e["is_dir"] as? Bool ?? false, isWhole: e["scan_status"] as? String == "complete")
        }.sorted { $0.size > $1.size }
    }

    /// Sizes inside a folder, or an overview of the whole disk.
    public static func usage(of folder: String?, _ job: Job) -> [Entry]? {
        program.flatMap { parseUsage(Data(job.run($0, ["analyze", "--json"] + (folder.map { [$0] } ?? [])).text.utf8)) }
    }
}

extension System {
    /// Sizes of common caches. These folders need no privacy permission, unlike a full Mole scan,
    /// whose prompts can hold up other apps until they're answered.
    public static func caches() -> [Cache] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let known = [
            ("Xcode", "Library/Developer/Xcode/DerivedData"), ("Gradle", ".gradle/caches"), ("npm", ".npm"), ("pnpm", "Library/pnpm/store"),
            ("Yarn", "Library/Caches/Yarn"), ("Bun", ".bun/install/cache"), ("uv", ".cache/uv"), ("pip", "Library/Caches/pip"),
            ("Cargo", ".cargo/registry"), ("Go", "Library/Caches/go-build"), ("Homebrew", "Library/Caches/Homebrew"),
            ("CocoaPods", "Library/Caches/CocoaPods"), ("Swift packages", "Library/Caches/org.swift.swiftpm"),
            ("Android Studio", "Library/Caches/Google"), ("JetBrains", "Library/Caches/JetBrains"), ("Playwright", "Library/Caches/ms-playwright"),
            ("Hugging Face", ".cache/huggingface"),
        ].filter { FileManager.default.fileExists(atPath: "\(home)/\($0.1)") }
        let sizes = diskUse(known.map { "\(home)/\($0.1)" }, Job())
        return known.compactMap { name, path in sizes["\(home)/\(path)"].map { Cache(name: name, size: $0) } }
            .filter { $0.size > 50 << 20 }.sorted { $0.size > $1.size }
    }

    static func diskUse(_ paths: [String], _ job: Job) -> [String: UInt64] {
        guard !paths.isEmpty else { return [:] }
        var sizes: [String: UInt64] = [:]
        for line in job.run("/usr/bin/nice", ["-n", "10", "/usr/bin/du", "-sk"] + paths).text.split(separator: "\n") {
            let f = line.split(separator: "\t", maxSplits: 1)
            if f.count == 2, let kb = UInt64(f[0].trimmingCharacters(in: .whitespaces)) { sizes[String(f[1])] = kb * 1024 }
        }
        return sizes
    }

    public static func freeSpace() -> UInt64 {
        let v = try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return UInt64(max(0, v?.volumeAvailableCapacityForImportantUsage ?? 0))
    }
}
