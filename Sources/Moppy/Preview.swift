import AppKit
import SwiftUI
import MoppyCore

@MainActor
enum Preview {
    static func render(to folder: URL) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for dark in [true, false] {
            for (name, score) in [("good", 97), ("fair", 71), ("strained", 34)] {
                let m = sample(score)
                save(m, FieldFrame(disorder: Double(100 - score) / 100, phase: 1), dark, folder.appending(path: "\(name)-\(dark ? "dark" : "light").png"))
            }
        }
        for (name, score) in [("good", 97), ("fair", 71), ("strained", 34)] {
            let m = sample(score)
            m.expanded = false
            save(m, FieldFrame(disorder: Double(100 - score) / 100, phase: 1), true, folder.appending(path: "small-\(name).png"))
        }
        let asking = sample(71)
        _ = asking.asks.add(item: "gradle", agent: "Claude Code", reason: "I want to run three subagents, and memory is tight.", from: asking.findings, now: Date())
        asking.findings = []
        save(asking, FieldFrame(disorder: 0.29, phase: 1), true, folder.appending(path: "asking-dark.png"))
        let m = sample(71)
        m.log = [LogEntry(text: "Restarted Chrome.", date: Date()), LogEntry(text: "Stopped vite in shop.", date: Date() - 90000)]
        m.work = [AgentWork(id: "a", agent: "Claude Code", project: "shop", ended: false, memory: 5_400_000_000, items: [
            .init(name: "Gradle", count: 2, memory: 3_900_000_000), .init(name: "vite", count: 1, memory: 700_000_000), .init(name: "docs-mcp", count: 1, memory: 90_000_000), .init(name: "esbuild", count: 1, memory: 40_000_000)]),
            AgentWork(id: "b", agent: "Codex", project: "api", ended: true, memory: 420_000_000, items: [.init(name: "server.js", count: 1, memory: 420_000_000)])]
        m.previewAutomations([Automation(name: "End of day", when: .daily(hour: 19, minute: 0), what: [.servers, .simulators]), Automation(name: "After an agent", when: .sessionEnds, what: [.servers, .leftovers], mode: .auto)])
        m.runningTools = ["Gradle", "Watchman", "Language servers"]
        m.caches = [Cache(name: "Gradle", size: 9 << 30), Cache(name: "Xcode", size: 6 << 30), Cache(name: "npm", size: 4 << 30), Cache(name: "uv", size: 2 << 30)]
        m.links = [.claude: .connected, .codex: .ready]
        m.myRules = [ToolRule(name: "Build server", note: "Stays on after a build, and starts again when needed.", program: "buildd", contains: [], source: nil)]
        m.drafts = [ToolRule(name: "Asset watcher", note: "Watches images and rebuilds them. Safe to stop when you aren't editing.", program: "assetd", contains: ["--watch"], source: nil)]
        for p in SettingsPage.allCases { image(SettingsView(model: m, page: p).environment(\.drawsImage, true), true, folder.appending(path: "settings-\(p).png")) }
        func storage(_ name: String, _ change: (StorageModel) -> Void) {
            let s = m.storage
            s.phase = .ready; s.kept = []; s.junk = []; s.items = []; s.usage = []; s.trail = [("This Mac", nil)]
            change(s)
            image(SettingsView(model: m, page: .storage).environment(\.drawsImage, true), true, folder.appending(path: "storage-\(name).png"))
        }
        let home = "/Users/me/Library/Caches/"
        storage("caches") { s in
            s.tool = .caches
            s.junk = [("Homebrew", "Developer tools", 4.1e9), ("CocoaPods", "Developer tools", 1.9e9), ("Browser", "Browsers", 1.2e9), ("Notes app", "Application Support", 3e8)]
                .map { Junk(path: home + $0.0, section: $0.1, size: UInt64($0.2)) }
            s.kept = [home + "Browser"]
        }
        storage("apps") { s in
            s.tool = .apps
            s.items = [("Video Editor", "Last opened 7 months ago", 5.2e9), ("Old Browser", "Never opened", 9e8), ("Notes", "Last opened today", 3e8)]
                .map { Disposable(path: "/Applications/\($0.0).app", name: $0.0, detail: $0.1, size: UInt64($0.2)) }
            s.kept = ["/Applications/Notes.app"]
        }
        storage("worktrees") { s in
            s.tool = .worktrees
            s.items = [("shop/fix-login", 12, 3.1), ("shop/new-cart", 20, 2.2), ("api/rate-limits", 31, 1.4), ("api/import-tool", 44, 0.9), ("site/dark-mode", 58, 0.6)]
                .map { Disposable(path: "/Users/me/worktrees/\($0.0)", name: $0.0, detail: "Unused for \($0.1) days, ~/worktrees/\($0.0)", size: UInt64($0.2 * 1e9)) }
            s.kept = Set(s.items.dropFirst(2).map(\.path))
        }
        storage("usage") { s in
            s.tool = .usage; s.trail = [("This Mac", nil), ("Library", "/x")]
            s.usage = [("Developer", 4.2e10), ("Application Support", 2.1e10), ("Caches", 1.4e10), ("Containers", 6e9)].map { Mole.Entry(name: $0.0, path: "/x/" + $0.0, size: UInt64($0.1), isFolder: true) }
        }
        for n in 0..<4 { image(WelcomeView(model: m, finish: {}, step: n).environment(\.drawsImage, true), n % 2 == 0, folder.appending(path: "welcome-\(n).png")) }
        for n in 0..<120 {
            image(WelcomeSweep(fixed: Double(n) / 20).frame(width: 644, height: 306).background(Color(nsColor: .windowBackgroundColor)), true, folder.appending(path: String(format: "welcome-frame-%03d.png", n)))
        }
        for n in 0..<95 {
            let t = Double(n) / 25, m = sample(t < 1 ? 71 : 92, cleaned: t >= 1.9)
            if t >= 1, t < 1.9 { m.done = m.findings.first?.id }
            let sweep = (t - 1) / Mop.sweep
            save(m, FieldFrame(disorder: t < 1 ? 0.29 : 0.08, phase: t * 1.9, sweep: sweep >= 0 && sweep < 1 ? sweep : nil, before: 0.29),
                 true, folder.appending(path: String(format: "frame-%03d.png", n)))
        }
    }

    private static func sample(_ score: Int, cleaned: Bool = false) -> Model {
        let m = Model()
        m.shown = true
        m.expanded = true
        m.log = []
        let strain = Double(100 - score) / 100
        m.history = (0..<40).map { i in
            var r = Reading(); let x = Double(i)
            r.ram = 16 << 30; r.at = Date().addingTimeInterval((x - 39) * 60)
            r.memory = 0.45 + strain * 0.6 + 0.02 * sin(x / 5)
            r.swap = UInt64(strain * 8e9 * (0.7 + x / 130))
            r.cpu = 0.08 + strain * 0.7 * abs(sin(x / 4)) + 0.04 * abs(sin(x * 1.7))
            r.gpu = 0.06 + strain * 0.3 * abs(cos(x / 6))
            r.down = 4e5 * abs(sin(x / 3) * cos(x / 7)); r.up = 6e4
            r.topMemory = "Browser, 4.2 GB"; r.topCPU = "Editor"
            return r
        }
        m.reading = m.history.last!
        let reason = score >= 80 ? "Everything is running normally." : score >= 60 ? "Memory has spilled to disk." : "Memory is running out."
        m.health = Health(score: score, label: score >= 80 ? "Good" : score >= 60 ? "Fair" : "Strained", reason: reason, memoryCost: score < 60 ? 40 : 0)
        m.memoryUsers = [MemoryUser(name: "Browser", memory: 4_500_000_000, change: 1_300_000_000), MemoryUser(name: "Gradle", memory: 3_330_000_000),
                         MemoryUser(name: "Claude Code", memory: 1_400_000_000), MemoryUser(name: "Editor", memory: 900_000_000)]
        for (name, button) in [("Browser", "Restart"), ("Editor", "Quit")] { m.sampleActions[name] = Finding(id: "mem-\(name)", title: name, detail: "", button: button, confirm: "", action: .none) }
        if score < 80 || cleaned == false && score == 92 {
            m.findings = [Finding(id: "gradle", title: "Idle Gradle is holding 3.1 GB", detail: "No build is running. The next build starts a little slower.",
                                  button: "Stop Gradle", action: .stop([]))]
        }
        if score < 60 {
            m.findings.append(Finding(id: "container", title: "Docker container postgres is idle",
                                      detail: "No real activity for 9 hours, using 212MiB. Stopping it keeps its data.", button: "Stop", action: .stopContainer("")))
        }
        m.servers = MoppyCore.servers([Proc(pid: 5, age: 7200, command: "/bin/node /x/vite", path: "/bin/node")],
                                     sockets: [5: Sockets(ports: [5173], open: [5173: [9]])], services: [], folders: [5: "/h/shop"], home: "/h")
        m.origins = [5: Origin(agent: "Claude Code")]
        if score < 60 { m.hidden = [Hidden(kind: .simulator("A"), name: "iPhone 17 Pro", pid: 6, pids: [6], memory: 2_900_000_000, age: 20_000, user: nil, origin: Origin(agent: "Codex"))] }
        return m
    }

    private static func save(_ m: Model, _ frame: FieldFrame, _ dark: Bool, _ file: URL) {
        image(PanelView(model: m, fixed: frame, close: {}), dark, file)
    }

    private static func image<V: View>(_ content: V, _ dark: Bool, _ file: URL) {
        let view = NSHostingView(rootView: content), box = NSView()
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.backgroundColor = .clear
        // Captured through a plain view, because a hosting view that scrolls can be drawn offset.
        window.contentView = box
        box.addSubview(view)
        window.setContentSize(view.fittingSize)
        view.frame = box.bounds
        view.layoutSubtreeIfNeeded()
        guard let rep = box.bitmapImageRepForCachingDisplay(in: box.bounds) else { return }
        box.cacheDisplay(in: box.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }
}
