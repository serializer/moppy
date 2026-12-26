import AppKit
import ServiceManagement
import TidyCore

@MainActor
final class Model: ObservableObject {
    @Published var findings: [Finding] = []
    @Published var log: [String] = UserDefaults.standard.stringArray(forKey: "log") ?? []
    @Published var swap = System.swapUsed()
    @Published var working: String?
    @Published var automatic = UserDefaults.standard.object(forKey: "automatic") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "automatic"); scan() }
    }
    @Published var atLogin = SMAppService.mainApp.status == .enabled

    var onNew: () -> Void = {}
    private var tracker = IdleTracker()
    private var announced: Set<String> = []
    private var scanning = false
    private var timer: Timer?

    func start() {
        if UserDefaults.standard.stringArray(forKey: "simulators") == nil {
            UserDefaults.standard.set(System.simulators().map(\.id), forKey: "simulators")
        }
        scan()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
        checkDisk()
    }

    func scan() {
        guard !scanning else { return }
        scanning = true
        Task {
            var s = await Task.detached {
                var s = Snapshot()
                s.procs = System.processes()
                s.simulators = System.simulators()
                s.swapUsed = System.swapUsed()
                s.uptime = System.uptime()
                return s
            }.value
            s.knownSimulators = Set(UserDefaults.standard.stringArray(forKey: "simulators") ?? [])
            s.reclaimable = UInt64(UserDefaults.standard.double(forKey: "reclaimable"))
            s.idle = tracker.update(s.procs, now: Date())
            scanning = false
            apply(s)
            checkDisk()
        }
    }

    private func apply(_ s: Snapshot) {
        swap = s.swapUsed
        let snoozed = UserDefaults.standard.dictionary(forKey: "snoozed") as? [String: Date] ?? [:]
        let all = evaluate(s)
        if automatic {
            for f in all where f.automatic { perform(f) }
        }
        findings = all.filter { !(automatic && $0.automatic) && (snoozed[$0.id] ?? .distantPast) < Date() }
        let ids = Set(findings.map(\.id))
        let fresh = !ids.subtracting(announced).isEmpty
        announced = ids
        if fresh { onNew() }
    }

    func perform(_ f: Finding) {
        guard working == nil || f.automatic else { return }
        if !f.automatic { working = f.id }
        Task {
            let result: String? = await Task.detached {
                switch f.action {
                case .stop(let pids):
                    let n = System.stop(pids)
                    return n == 0 ? nil : "\(f.title). Stopped \(n)."
                case .shutDownSimulator(let id):
                    System.run("/usr/bin/xcrun", ["simctl", "shutdown", id]); return "Shut down a simulator."
                case .deleteSimulator(let id):
                    System.run("/usr/bin/xcrun", ["simctl", "shutdown", id])
                    System.run("/usr/bin/xcrun", ["simctl", "delete", id]); return "Deleted a simulator."
                case .restartChrome:
                    return await Model.restartChrome()
                case .openMole:
                    let file = FileManager.default.temporaryDirectory.appending(path: "tidy-mole.command")
                    try? "#!/bin/zsh\nexport PATH=/opt/homebrew/bin:/usr/local/bin:$PATH\nif ! command -v mo >/dev/null; then echo 'Install Mole first: brew install mole'; exit 1; fi\nmo clean --dry-run\necho\necho 'Mole deletes permanently and empties the Trash.'\nread -q '?Clean these now? (y/n) ' && echo && mo clean\n".write(to: file, atomically: true, encoding: .utf8)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
                    System.run("/usr/bin/open", [file.path])
                    return "Opened Mole."
                case .none: return nil
                }
            }.value
            if let result { note(result) }
            if case .openMole = f.action { UserDefaults.standard.set(0.0, forKey: "reclaimable") }
            if !f.automatic { working = nil; scan() }
        }
    }

    nonisolated static func restartChrome() async -> String {
        let id = "com.google.Chrome"
        NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(500))
            if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
                System.run("/usr/bin/open", ["-a", "Google Chrome", "--args", "--restore-last-session"])
                return "Restarted Chrome."
            }
        }
        return "Chrome didn't quit. It may be waiting for you."
    }

    func snooze(_ f: Finding) {
        if case .deleteSimulator(let id) = f.action {
            let known = UserDefaults.standard.stringArray(forKey: "simulators") ?? []
            UserDefaults.standard.set(known + [id], forKey: "simulators")
        } else {
            var d = UserDefaults.standard.dictionary(forKey: "snoozed") ?? [:]
            d[f.id] = Date().addingTimeInterval(86400)
            UserDefaults.standard.set(d, forKey: "snoozed")
        }
        findings.removeAll { $0.id == f.id }
    }

    func setLogin(_ on: Bool) {
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
        catch { note("Couldn't change the login setting: \(error.localizedDescription)") }
        atLogin = SMAppService.mainApp.status == .enabled
    }

    /// Measures build caches once a day.
    private func checkDisk() {
        let last = UserDefaults.standard.object(forKey: "diskChecked") as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 86400 else { return }
        UserDefaults.standard.set(Date(), forKey: "diskChecked")
        Task {
            let bytes = await Task.detached(priority: .background) {
                System.cacheSize()
            }.value
            UserDefaults.standard.set(Double(bytes), forKey: "reclaimable")
            scan()
        }
    }

    private func note(_ text: String) {
        log.insert("\(Date().formatted(date: .abbreviated, time: .shortened)): \(text)", at: 0)
        log = Array(log.prefix(50))
        UserDefaults.standard.set(log, forKey: "log")
    }
}
