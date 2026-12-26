import AppKit
import MoppyCore

/// State for the Storage page. Scans start only when you ask, because some make macOS ask for access.
@MainActor
final class StorageModel: ObservableObject {
    enum Tool: String, CaseIterable, Identifiable {
        case caches, installers, output, worktrees, apps, usage
        var id: String { rawValue }
        var needsMole: Bool { self == .caches || self == .usage }
        var title: String {
            switch self {
            case .caches: "Clear caches and logs"
            case .installers: "Remove old installers"
            case .output: "Clear old build output"
            case .worktrees: "Remove old worktrees"
            case .apps: "Remove apps"
            case .usage: "See what's using space"
            }
        }
        var detail: String {
            switch self {
            case .caches: "Files that apps rebuild when they need them, and leftovers from apps you've removed."
            case .installers: "Disk images and packages in Downloads and on your desktop."
            case .output: "Folders such as node_modules and build, in projects you haven't used for two weeks."
            case .worktrees: "Git worktrees you no longer use, with everything committed."
            case .apps: "See when you last opened each app, and remove the ones you don't use."
            case .usage: "Browse your disk by size."
            }
        }
        /// These look through your projects folder.
        var needsProjects: Bool { self == .output || self == .worktrees }
        var symbol: String {
            switch self {
            case .caches: "sparkles"
            case .installers: "shippingbox"
            case .output: "hammer"
            case .worktrees: "arrow.triangle.branch"
            case .apps: "macwindow"
            case .usage: "chart.bar.xaxis"
            }
        }
    }

    enum Phase: Equatable { case ready, busy(String), done(String), failed(String) }

    @Published var tool: Tool?
    @Published var phase = Phase.ready
    @Published var junk: [Junk] = []
    @Published var items: [Disposable] = []
    /// Unticked items.
    @Published var kept: Set<String> = []
    @Published var emptyTrash = false
    @Published var usage: [Mole.Entry] = []
    @Published var trail: [(name: String, path: String?)] = []
    @Published var hasMole = Mole.isInstalled
    @Published var settingUp = false
    @Published var setupFailed = false
    var projectsFolder: () -> String? = { nil }
    var chooseProjects: () -> Void = {}
    /// The app keeps track of worktrees itself, so this page asks it.
    var findWorktrees: (@escaping ([Worktree]) -> Void) -> Void = { _ in }
    var trashWorktrees: (Set<String>, @escaping (Bool, String) -> Void) -> Void = { _, _ in }
    private var job = Job()

    var chosenSize: UInt64 { tool == .caches ? junk.filter { !kept.contains($0.path) }.reduce(0) { $0 + $1.size } : items.filter { !kept.contains($0.path) }.reduce(0) { $0 + $1.size } }
    var chosen: [Disposable] { items.filter { !kept.contains($0.path) } }

    func open(_ t: Tool) {
        tool = t
        phase = .ready; junk = []; items = []; kept = []; usage = []; emptyTrash = false
        trail = [("This Mac", nil)]
        if !t.needsProjects || projectsFolder() != nil { scan() }
    }

    func back() { job.cancel(); tool = nil }

    func stop() { job.cancel(); phase = .failed("Stopped.") }

    private func work<T>(_ message: String, _ run: @escaping @Sendable (Job) -> T, then finish: @escaping (T) -> Void) {
        job.cancel()
        let mine = Job()
        job = mine
        phase = .busy(message)
        Task {
            let result = await Task.detached { run(mine) }.value
            guard job === mine, !mine.isStopped else { return }
            finish(result)
        }
    }

    func scan() {
        guard let tool else { return }
        switch tool {
        case .caches:
            work("Looking for files to clear. This takes about a minute, and macOS may ask for access to some folders.", { Mole.preview($0) }) { found in
                self.junk = (found ?? []).sorted { $0.size > $1.size }
                self.phase = found == nil ? .failed("The scan didn't finish. Try again.") : .ready
            }
        case .installers: list("Looking for installers.") { _ in System.installers() }
        case .output:
            guard let folder = projectsFolder() else { return }
            list("Looking through your projects. This can take a minute.") { System.buildOutput(in: folder, $0) }
        case .worktrees:
            job.cancel()
            phase = .busy("Looking through your projects. This can take a minute.")
            let mine = Job()
            job = mine
            findWorktrees { found in
                guard self.job === mine, !mine.isStopped else { return }
                let home = NSHomeDirectory()
                self.items = found.sorted { $0.size > $1.size }.map {
                    Disposable(path: $0.path, name: $0.name, detail: "Unused for \(duration($0.inactive)), \($0.path.hasPrefix(home) ? "~" + $0.path.dropFirst(home.count) : $0.path)", size: $0.size)
                }
                self.kept = Set(self.items.map(\.path))
                self.phase = .ready
            }
        case .apps: list("Measuring your apps.", ticked: false) { System.apps($0) }
        case .usage: browse(trail.last?.path ?? nil)
        }
    }

    private func list(_ message: String, ticked: Bool = true, _ find: @escaping @Sendable (Job) -> [Disposable]) {
        work(message, find) { found in
            self.items = found
            self.kept = ticked ? [] : Set(found.map(\.path))
            self.phase = .ready
        }
    }

    func enter(_ e: Mole.Entry) { trail.append((e.name, e.path)); browse(e.path) }
    func go(to n: Int) { trail = Array(trail.prefix(n + 1)); browse(trail[n].path) }

    private func browse(_ path: String?) {
        usage = []
        work(path == nil ? "Measuring your disk. This takes about half a minute." : "Measuring.", { Mole.usage(of: path, $0) }) { found in
            self.usage = found ?? []
            self.phase = found == nil ? .failed("Moppy couldn't read that folder.") : .ready
        }
    }

    func toggleAll() { kept = chosen.count == items.count ? Set(items.map(\.path)) : [] }
    func toggle(_ path: String) { if kept.contains(path) { kept.remove(path) } else { kept.insert(path) } }

    func act(log: @escaping (String) -> Void) {
        if tool == .caches {
            let kept = kept, trash = emptyTrash
            work("Clearing. Keep Moppy open.", { Mole.clean(keeping: kept, emptyTrash: trash, $0) }) { freed in
                self.junk = []
                if let freed { log("Cleared \(size(freed)) of caches."); self.phase = .done("Cleared \(size(freed)).") }
                else { self.phase = .failed("Nothing was cleared. Scan again to see what's there.") }
            }
        } else if tool == .worktrees {
            let paths = Set(chosen.map(\.path))
            phase = .busy("Moving to the Trash.")
            trashWorktrees(paths) { ok, message in
                self.phase = ok ? .done(message + " You can undo this for an hour, under Activity.") : .failed(message)
                if ok { self.items.removeAll { paths.contains($0.path) } }
            }
        } else {
            let list = chosen, running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleURL?.path })
            let ready = list.filter { !running.contains($0.path) }, open = list.count - ready.count
            guard !ready.isEmpty else { phase = .failed(open == 1 ? "Quit \(list[0].name) first." : "Quit those apps first."); return }
            phase = .busy("Moving to the Trash.")
            // Finder does the moving, so macOS can ask for your password when an app needs it.
            NSWorkspace.shared.recycle(ready.map { URL(fileURLWithPath: $0.path) }) { moved, _ in
                Task { @MainActor in
                    let gone = Set(moved.keys.map(\.path)), done = ready.filter { gone.contains($0.path) }
                    self.items.removeAll { gone.contains($0.path) }
                    if done.isEmpty { self.phase = .failed("macOS didn't allow that."); return }
                    let total = size(done.reduce(0) { $0 + $1.size })
                    log("Moved \(done.count == 1 ? done[0].name : "\(done.count) items") to the Trash, \(total).")
                    self.phase = .done("Moved \(total) to the Trash." + (open > 0 ? " Apps that are open were left." : "")
                        + (self.tool == .apps && self.hasMole ? " Clear caches and logs next to remove what they left behind." : ""))
                }
            }
        }
    }

    func setUpMole(update: Bool, then finish: @escaping (Bool) -> Void) {
        settingUp = true; setupFailed = false
        Task {
            let ok = await Task.detached { update ? Mole.update(Job()) : Mole.install(Job()) }.value
            settingUp = false; setupFailed = !ok; hasMole = Mole.isInstalled
            finish(ok)
        }
    }
}
