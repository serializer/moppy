import Foundation

public struct Crash: Equatable {
    public var name: String, count: Int
}

/// A login item in your own LaunchAgents folder whose program no longer exists.
public struct BrokenItem: Equatable {
    public var name: String, file: String
}

/// Counts crash reports, named like "App-2026-01-31-120000.ips", from the last week.
public func crashes(_ files: [String], now: Date) -> [Crash] {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "yyyy-MM-dd-HHmmss"
    var counts: [String: Int] = [:]
    for f in files where f.hasSuffix(".ips") {
        let base = f.dropLast(4)
        guard base.count > 18, let date = format.date(from: String(base.suffix(17))), now.timeIntervalSince(date) < 7 * 86400 else { continue }
        counts[String(base.dropLast(18)), default: 0] += 1
    }
    return counts.filter { $0.value >= Limits.crashes }.map { Crash(name: $0.key, count: $0.value) }.sorted { $0.name < $1.name }
}

extension System {
    static let crashFolder = FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Logs/DiagnosticReports"
    static let agentsFolder = FileManager.default.homeDirectoryForCurrentUser.path + "/Library/LaunchAgents"

    public static func recentCrashes() -> [Crash] {
        crashes((try? FileManager.default.contentsOfDirectory(atPath: crashFolder)) ?? [], now: Date())
    }

    public static func brokenItems(in folder: String? = nil) -> [BrokenItem] {
        let folder = folder ?? agentsFolder
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".plist") }.sorted().compactMap { f in
            guard let d = NSDictionary(contentsOfFile: "\(folder)/\(f)"),
                  let program = d["Program"] as? String ?? (d["ProgramArguments"] as? [String])?.first,
                  // A bare name is looked up in the path, and a disk that isn't connected may come back.
                  program.hasPrefix("/"), !program.hasPrefix("/Volumes/"), !FileManager.default.fileExists(atPath: program) else { return nil }
            return BrokenItem(name: String(program.split(separator: "/").last ?? "Something"), file: "\(folder)/\(f)")
        }
    }

    /// Unloads a broken login item and moves its file to the Trash.
    public static func remove(_ item: BrokenItem) -> URL? {
        guard brokenItems().contains(item) else { return nil }
        run("/bin/launchctl", ["bootout", "gui/\(getuid())", item.file])
        var trashed: NSURL?
        return (try? FileManager.default.trashItem(at: URL(fileURLWithPath: item.file), resultingItemURL: &trashed)) == nil ? nil : trashed as URL?
    }

    public static func showCrashes() { run("/usr/bin/open", [crashFolder]) }
}
