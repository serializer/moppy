import Foundation

public struct TrashedWorktree {
    var worktree: Worktree, trashed: URL, record: String, backup: URL
}

/// How to put something back. It lives only as long as Moppy is open.
public enum Undo {
    case relaunch([Launch])
    case boot(String)
    case startContainer(String)
    case worktrees([TrashedWorktree])
    case putBack(from: URL, to: String)
    case several([Undo])

    static var folder: URL { FileManager.default.temporaryDirectory.appending(path: "moppy-undo") }

    public func run() -> Bool {
        switch self {
        case .relaunch(let list): return !list.isEmpty && list.map { $0.start() }.allSatisfy { $0 }
        case .several(let list): return list.map { $0.run() }.allSatisfy { $0 }
        case .boot(let id): return Job().run("/usr/bin/xcrun", ["simctl", "boot", id]).status == 0
        case .startContainer(let id): return System.dockerPath().map { Job().run($0, ["start", id]).status == 0 } ?? false
        case .worktrees(let list): return list.map(System.restore).allSatisfy { $0 }
        case .putBack(let from, let to):
            return !FileManager.default.fileExists(atPath: to) && (try? FileManager.default.moveItem(at: from, to: URL(fileURLWithPath: to))) != nil
        }
    }
}

extension System {
    /// Puts a worktree and git's record of it back exactly as they were.
    static func restore(_ t: TrashedWorktree) -> Bool {
        let files = FileManager.default, path = t.worktree.path
        guard !files.fileExists(atPath: path), !files.fileExists(atPath: t.record), files.fileExists(atPath: t.trashed.path) else { return false }
        do {
            try files.createDirectory(atPath: (t.record as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try files.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try files.copyItem(at: t.backup, to: URL(fileURLWithPath: t.record))
            try files.moveItem(at: t.trashed, to: URL(fileURLWithPath: path))
            return true
        } catch { return false }
    }

    public static func shutDownSimulator(_ id: String) -> Bool { Job().run("/usr/bin/xcrun", ["simctl", "shutdown", id]).status == 0 }

    public static func deleteSimulator(_ id: String) -> Bool {
        _ = Job().run("/usr/bin/xcrun", ["simctl", "shutdown", id])
        return Job().run("/usr/bin/xcrun", ["simctl", "delete", id]).status == 0
    }
}
