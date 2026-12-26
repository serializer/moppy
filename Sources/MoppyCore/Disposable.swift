import CoreServices
import Foundation

/// Something you might move to the Trash.
public struct Disposable: Equatable, Identifiable {
    public var path: String, name: String, detail: String, size: UInt64
    public var id: String { path }
    public init(path: String, name: String, detail: String, size: UInt64) { self.path = path; self.name = name; self.detail = detail; self.size = size }
}

public func ago(_ d: Date, now: Date = Date()) -> String {
    let days = Int(now.timeIntervalSince(d) / 86400)
    return days < 1 ? "today" : days < 60 ? "\(days) day\(days == 1 ? "" : "s") ago" : days < 730 ? "\(days / 30) months ago" : "\(days / 365) years ago"
}

extension System {
    /// Disk images and installer packages in the places downloads end up.
    public static func installers(in folders: [String]? = nil) -> [Disposable] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let kinds: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"], keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .addedToDirectoryDateKey, .isRegularFileKey]
        return (folders ?? ["\(home)/Downloads", "\(home)/Desktop"]).flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []).compactMap { u in
                guard kinds.contains(u.pathExtension.lowercased()), let v = try? u.resourceValues(forKeys: keys), v.isRegularFile == true else { return nil }
                let added = v.addedToDirectoryDate.map { ", added \(ago($0))" } ?? ""
                return Disposable(path: u.path, name: u.lastPathComponent, detail: URL(fileURLWithPath: folder).lastPathComponent + added, size: UInt64(v.totalFileAllocatedSize ?? 0))
            }
        }.sorted { $0.size > $1.size }
    }

    private static let outputs: Set<String> = ["node_modules", "target", ".build", "build", "dist", "out", ".next", ".nuxt", ".turbo", ".venv", "venv", "Pods",
                                               "DerivedData", ".gradle", ".dart_tool", ".svelte-kit", "__pycache__", ".pytest_cache", "coverage"]

    /// Build output in projects you haven't worked on lately. Only folders git ignores count, so nothing you committed is listed.
    public static func buildOutput(in root: String, age: TimeInterval = 14 * 86400, _ job: Job = Job(), now: Date = Date()) -> [Disposable] {
        let folders = processes().compactMap { folder($0.pid) }
        var found: [(path: String, project: String, used: Date)] = []
        for repo in repositories(in: root) where !job.isStopped {
            let dates = ["HEAD", "index", "logs/HEAD"].compactMap { (try? FileManager.default.attributesOfItem(atPath: "\(repo)/.git/\($0)"))?[.modificationDate] as? Date }
            guard let used = dates.max(), now.timeIntervalSince(used) >= age, !folders.contains(where: { $0 == repo || $0.hasPrefix(repo + "/") }) else { continue }
            var candidates: [String] = []
            func look(_ dir: String, _ depth: Int) {
                for name in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] {
                    let p = "\(dir)/\(name)"
                    guard (try? FileManager.default.attributesOfItem(atPath: p))?[.type] as? FileAttributeType == .typeDirectory else { continue }
                    if outputs.contains(name) { candidates.append(p) } else if depth > 0, !name.hasPrefix(".") { look(p, depth - 1) }
                }
            }
            look(repo, 3)
            guard !candidates.isEmpty else { continue }
            let ignored = Set(job.run("/usr/bin/git", ["--no-optional-locks", "-C", repo, "check-ignore", "--"] + candidates).text.split(separator: "\n").map(String.init))
            found += candidates.filter(ignored.contains).map { ($0, repo, used) }
        }
        let sizes = diskUse(found.map(\.path), job)
        return found.compactMap { f in
            guard let size = sizes[f.path], size > 10 << 20 else { return nil }
            let project = URL(fileURLWithPath: f.project).lastPathComponent
            return Disposable(path: f.path, name: "\(project)/\(f.path.dropFirst(f.project.count + 1))", detail: "Project last used \(ago(f.used))", size: size)
        }.sorted { $0.size > $1.size }
    }

    /// Apps you can remove, with when each was last opened.
    public static func apps(_ job: Job = Job()) -> [Disposable] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let all = ["/Applications", "\(home)/Applications"].flatMap { dir in
            ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".app") }.map { "\(dir)/\($0)" }
        }.filter { p in
            let id = Bundle(path: p)?.bundleIdentifier ?? ""
            return !id.hasPrefix("com.apple.") && id != "local.moppy.mac"
        }
        let sizes = diskUse(all, job)
        return all.map { p in
            let used = MDItemCreate(nil, p as CFString).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
            return Disposable(path: p, name: String(p.split(separator: "/").last!.dropLast(4)), detail: used.map { "Last opened \(ago($0))" } ?? "Never opened", size: sizes[p] ?? 0)
        }.sorted { $0.size > $1.size }
    }
}
