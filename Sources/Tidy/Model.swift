import AppKit
import ServiceManagement
import TidyCore

@MainActor
final class Model: ObservableObject {
    @Published var findings: [Finding] = []
    @Published var log: [String] = UserDefaults.standard.stringArray(forKey: "log") ?? []
    @Published var reading = Reading()
    @Published var health: Health?
    @Published var working: String?
    @Published var automatic = UserDefaults.standard.object(forKey: "automatic") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "automatic"); scan() }
    }
    @Published var atLogin = SMAppService.mainApp.status == .enabled

    var onNew: () -> Void = {}
    var onScore: (Health) -> Void = { _ in }
    /// Readings are taken every 5 seconds while the panel is open, and every 30 while it's closed.
    var watching = false { didSet { if watching { measure() } } }
    private let sensors = Sensors()
    private var cpuTracker = CPUTracker()
    private var busy: [BusyApp] = []
    private var cpu: Double?, gpu: Double?, upload: Double?
    private var measured: Date?
    private var measuring = false
    private var tracker = IdleTracker()
    private var announced: Set<String> = []
    private var scanning = false
    private var timer: Timer?

    func start() {
        if UserDefaults.standard.stringArray(forKey: "simulators") == nil {
            UserDefaults.standard.set(System.simulators().map(\.id), forKey: "simulators")
        }
        measure()
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.watching || Date().timeIntervalSince(self.measured ?? .distantPast) >= 29 { self.measure() }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let id = app.bundleIdentifier else { return }
            MainActor.assumeIsolated { Model.markUsed(id) }
        }
        scan()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
        checkDisk()
    }

    static func markUsed(_ id: String) {
        var used = UserDefaults.standard.dictionary(forKey: "lastUsed") ?? [:]
        used[id] = Date()
        UserDefaults.standard.set(used, forKey: "lastUsed")
    }

    /// Open Dock apps and how long since each was in front. Counting starts when Tidy first sees an app.
    private func idleApps(_ procs: [Proc]) -> [IdleApp] {
        let used = UserDefaults.standard.dictionary(forKey: "lastUsed") as? [String: Date] ?? [:]
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != "com.apple.finder",
                  let folder = app.bundleURL?.path else { return nil }
            guard let last = used[id], !app.isActive else { Self.markUsed(id); return nil }
            let memory = procs.filter { $0.path.hasPrefix(folder + "/") }.reduce(0) { $0 + $1.memory }
            return IdleApp(id: id, name: app.localizedName ?? id, memory: memory, unused: Date().timeIntervalSince(last))
        }
    }

    func measure() {
        guard !measuring else { return }
        measuring = true
        let sensors = sensors, watching = watching || (upload ?? 0) >= Limits.upload
        Task {
            var (r, usage) = await Task.detached {
                var r = sensors.read(findNetworkApp: watching)
                let usage = Sensors.usage()
                r.topMemory = Sensors.topMemory(usage)
                return (r, usage)
            }.value
            let now = Date()
            let result = cpuTracker.update(usage, now: now)
            r.topCPU = result.top
            busy = result.busy
            // The first reading has nothing to compare with, so its CPU and network rates are zero.
            if let measured {
                let elapsed = now.timeIntervalSince(measured)
                cpu = average(cpu, r.cpu, elapsed: elapsed)
                gpu = average(gpu, r.gpu, elapsed: elapsed)
                upload = average(upload, r.up, elapsed: elapsed)
            }
            measured = now
            measuring = false
            reading = r
            rescore()
        }
    }

    func rescore() {
        // Swap, CPU and upload are already in the readings, so only cleanup items count as leftovers.
        let leftovers = findings.filter { $0.action != .none && $0.action != .openActivityMonitor }.count
        let h = TidyCore.health(reading, cpu: cpu ?? 0, gpu: gpu ?? 0, leftovers: leftovers)
        health = h
        onScore(h)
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
                s.services = System.services()
                return s
            }.value
            s.knownSimulators = Set(UserDefaults.standard.stringArray(forKey: "simulators") ?? [])
            s.reclaimable = UInt64(UserDefaults.standard.double(forKey: "reclaimable"))
            s.idle = tracker.update(s.procs, now: Date())
            s.kept = Set(UserDefaults.standard.stringArray(forKey: "kept") ?? [])
            s.idleApps = idleApps(s.procs)
            // Without the service list, a service could look like a leftover.
            if s.services.isEmpty { s.kept = Set(s.procs.map(\.label)) }
            s.busy = busy
            s.upload = upload ?? 0
            s.uploader = reading.topNetwork
            scanning = false
            apply(s)
            checkDisk()
        }
    }

    private func apply(_ s: Snapshot) {
        let snoozed = UserDefaults.standard.dictionary(forKey: "snoozed") as? [String: Date] ?? [:]
        let all = evaluate(s)
        if automatic {
            for f in all where f.automatic { perform(f) }
        }
        findings = all.filter { !(automatic && $0.automatic) && (snoozed[$0.id] ?? .distantPast) < Date() }
        rescore()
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
                    try? "#!/bin/zsh\nexport PATH=/opt/homebrew/bin:/usr/local/bin:$PATH\nif ! command -v mo >/dev/null; then if ! command -v brew >/dev/null; then echo 'Tidy uses Mole to clean up. Get it at https://github.com/tw93/Mole'; exit 1; fi; read -q '?Tidy uses Mole to clean up. Install it with Homebrew? (y/n) ' || exit 1; echo; brew install mole || exit 1; fi\nmo clean --dry-run\necho\necho 'Mole deletes permanently and empties the Trash.'\nread -q '?Clean these now? (y/n) ' && echo && mo clean\n".write(to: file, atomically: true, encoding: .utf8)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
                    System.run("/usr/bin/open", [file.path])
                    return "Opened Mole."
                case .stopLeftover(let l):
                    let n = System.stop(l)
                    return n == 0 ? "\(l.name) had already stopped or changed, so it was left alone." : "Stopped \(l.name)."
                case .quitApp(let id):
                    NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
                    return "Asked \(f.title.replacingOccurrences(of: "You haven't used ", with: "").components(separatedBy: " for ")[0]) to quit."
                case .openActivityMonitor:
                    System.run("/usr/bin/open", ["-a", "Activity Monitor"]); return nil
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
        } else if case .stopLeftover(let l) = f.action {
            let kept = UserDefaults.standard.stringArray(forKey: "kept") ?? []
            UserDefaults.standard.set(kept + [l.name], forKey: "kept")
        } else {
            var d = UserDefaults.standard.dictionary(forKey: "snoozed") ?? [:]
            d[f.id] = Date().addingTimeInterval(86400)
            UserDefaults.standard.set(d, forKey: "snoozed")
        }
        findings.removeAll { $0.id == f.id }
        rescore()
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
