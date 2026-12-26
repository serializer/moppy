import Foundation

public struct Worktree: Equatable, Identifiable {
    public var repo: String, path: String, inactive: TimeInterval, size: UInt64
    public var id: String { path }
    public init(repo: String, path: String, inactive: TimeInterval, size: UInt64) { self.repo = repo; self.path = path; self.inactive = inactive; self.size = size }
    public var name: String { "\(URL(fileURLWithPath: repo).lastPathComponent)/\(URL(fileURLWithPath: path).lastPathComponent)" }
}

public struct WorktreeReport: Equatable {
    /// Inactive, with nothing that exists only there.
    public var removable: [Worktree] = []
    /// Inactive, but with uncommitted changes or commits that aren't on any branch.
    public var unsaved = 0
    public init(removable: [Worktree] = [], unsaved: Int = 0) { self.removable = removable; self.unsaved = unsaved }
}

/// The biggest are listed first. You can trash some of them and keep the rest.
public func worktreeFinding(_ r: WorktreeReport, unused: TimeInterval) -> Finding? {
    let old = r.removable.sorted { ($0.size, $1.path) > ($1.size, $0.path) }
    guard !old.isEmpty else { return nil }
    let names = old.prefix(3).map(\.name).joined(separator: ", ") + (old.count > 3 ? " and \(old.count - 3) more" : "")
    let kept = r.unsaved == 0 ? "" : " \(r.unsaved) with unsaved work \(r.unsaved == 1 ? "isn't" : "aren't") included."
    return Finding(id: "worktrees", title: "\(old.count) old worktree\(old.count == 1 ? " is" : "s are") using \(size(old.reduce(0) { $0 + $1.size }))",
                   detail: "Unused for \(Limit.worktrees.text(unused)) or more, with everything committed: \(names).\(kept)",
                   button: "Move to Trash",
                   confirm: "Branches and commits stay. Files git ignores, such as .env, go to the Trash too. Agent threads that used these folders will need new ones.",
                   action: .trashWorktrees(old))
}

extension Finding {
    /// The worktrees this would trash, including ones inside an automation.
    public var worktrees: [Worktree] {
        switch action {
        case .trashWorktrees(let list): list
        case .all(let list): list.flatMap(\.worktrees)
        default: []
        }
    }

    /// The same cleanup for only some of its worktrees.
    public func only(_ paths: Set<String>) -> Finding {
        var f = self
        f.action = .trashWorktrees(worktrees.filter { paths.contains($0.path) })
        return f
    }
}

extension System {
    /// `--no-optional-locks` keeps this from getting in the way of git commands you run.
    private static func git(_ repo: String, _ args: String...) -> (ok: Bool, text: String) {
        let marker = "\u{1}ok"
        let out = run("/bin/sh", ["-c", "/usr/bin/git --no-optional-locks -C \"$0\" \"$@\" && printf '\(marker)'", repo] + args)
        return out.hasSuffix(marker) ? (true, String(out.dropLast(marker.count))) : (false, out)
    }

    /// Folders that don't hold projects. Leaving out Downloads and media also avoids needless permission prompts.
    private static let skipped: Set<String> = ["Library", "Applications", "Downloads", "Movies", "Music", "Pictures", "Public",
                                               "node_modules", "Pods", "build", "dist", "target", "vendor", "venv", "DerivedData"]

    /// Git repositories in a folder and the folders inside it. It doesn't look inside a repository, hidden folders or links.
    static func repositories(in folder: String, depth: Int = 6) -> [String] {
        let url = URL(fileURLWithPath: folder)
        var directory: ObjCBool = false
        if FileManager.default.fileExists(atPath: folder + "/.git", isDirectory: &directory) { return directory.boolValue ? [folder] : [] }
        guard depth > 0 else { return [] }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return items.filter { u in
            guard let v = try? u.resourceValues(forKeys: keys) else { return false }
            return v.isDirectory == true && v.isSymbolicLink != true && v.isPackage != true && !skipped.contains(u.lastPathComponent)
        }.sorted { $0.path < $1.path }.flatMap { repositories(in: folder + "/" + $0.lastPathComponent, depth: depth - 1) }
    }

    /// True only if everything in the worktree is committed and reachable from a branch or tag.
    private static func isSaved(_ path: String) -> Bool {
        let status = git(path, "status", "--porcelain", "--untracked-files=normal")
        let refs = git(path, "for-each-ref", "--contains", "HEAD", "--count=1", "--format=x")
        return status.ok && status.text.isEmpty && refs.ok && !refs.text.isEmpty
    }

    private static func isInUse(_ path: String, _ procs: [Proc]) -> Bool {
        procs.contains { p in folder(p.pid).map { $0 == path || $0.hasPrefix(path + "/") } ?? false }
    }

    /// Time since the last commit, checkout, or staging in a worktree.
    private static func inactive(_ path: String, now: Date) -> TimeInterval? {
        guard let dir = record(of: path) else { return nil }
        let dates = ["HEAD", "index", "logs/HEAD"].compactMap {
            (try? FileManager.default.attributesOfItem(atPath: "\(dir)/\($0)"))?[.modificationDate] as? Date
        }
        return dates.max().map { now.timeIntervalSince($0) }
    }

    public static func worktrees(in folder: String, procs: [Proc], age: TimeInterval = Limit.worktrees.standard, now: Date = Date()) -> WorktreeReport {
        var report = WorktreeReport()
        for repo in repositories(in: folder) {
            let blocks = git(repo, "worktree", "list", "--porcelain").text.components(separatedBy: "\n\n")
                .map { $0.split(separator: "\n").map(String.init) }.filter { $0.first?.hasPrefix("worktree ") == true }
            let paths = blocks.map { String($0[0].dropFirst("worktree ".count)) }
            // The first is the repository itself.
            for (lines, path) in zip(blocks, paths).dropFirst() {
                guard !lines.contains(where: { $0.hasPrefix("locked") || $0.hasPrefix("prunable") }),
                      !paths.contains(where: { $0.hasPrefix(path + "/") }),
                      let idle = inactive(path, now: now), idle >= age, !isInUse(path, procs) else { continue }
                guard isSaved(path) else { report.unsaved += 1; continue }
                let kb = UInt64(run("/usr/bin/nice", ["-n", "15", "/usr/bin/du", "-sk", path]).prefix { $0.isNumber }) ?? 0
                report.removable.append(Worktree(repo: repo, path: path, inactive: idle, size: kb * 1024))
            }
        }
        return report
    }

    /// Moves worktrees to the Trash, then tells git they're gone. Branches and commits stay in the repository.
    public static func trash(_ list: [Worktree]) -> [TrashedWorktree] {
        let procs = processes(), files = FileManager.default
        return list.compactMap { w in
            guard isSaved(w.path), !isInUse(w.path, procs), let record = record(of: w.path) else { return nil }
            // Git's record of the worktree is copied first, so undo can bring back both.
            let backup = Undo.folder.appending(path: UUID().uuidString)
            try? files.createDirectory(at: Undo.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard (try? files.copyItem(at: URL(fileURLWithPath: record), to: backup)) != nil else { return nil }
            var trashed: NSURL?
            guard (try? files.trashItem(at: URL(fileURLWithPath: w.path), resultingItemURL: &trashed)) != nil, let trashed else { return nil }
            _ = git(w.repo, "worktree", "remove", "--force", w.path) // the folder has already moved, so this only clears git's record
            return TrashedWorktree(worktree: w, trashed: trashed as URL, record: record, backup: backup)
        }
    }

    private static func record(of path: String) -> String? {
        guard let link = try? String(contentsOfFile: path + "/.git", encoding: .utf8), link.hasPrefix("gitdir: ") else { return nil }
        return link.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
