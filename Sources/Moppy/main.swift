import AppKit
import SwiftUI
import MoppyCore

// `Moppy --mcp` lets coding agents read the score and ask for cleanups, through the running app.
if CommandLine.arguments.contains("--mcp") {
    MCPServer { Channel.ask($0) }.run()
    exit(0)
}

// `Moppy --report` prints what it sees and changes nothing.
if CommandLine.arguments.contains("--report") {
    var s = Snapshot()
    s.procs = System.processes(); s.simulators = System.simulators()
    s.knownSimulators = Set(s.simulators.map(\.id))
    s.swapUsed = System.swapUsed(); s.uptime = System.uptime()
    s.services = System.services()
    s.crashes = System.recentCrashes(); s.broken = System.brokenItems()
    s.windows = System.windows()
    s.idle = Dictionary(s.procs.map { ($0.pid, $0.age) }, uniquingKeysWith: { $1 }) // assumes everything is idle
    s.servers = System.servers(s.procs, services: s.services)
    var tracker = OriginTracker()
    s.origins = tracker.update(s.procs)
    for (pid, o) in s.origins.sorted(by: { $0.key < $1.key }) where s.procs.first(where: { $0.pid == pid })?.parent == 1 { print("origin \(pid) \(s.procs.first { $0.pid == pid }?.label ?? ""): \(o.agent), ended: \(o.ended)") }
    for v in s.servers { print("server \(v.project) \(v.ports) \(v.name), \(duration(v.age)), connected: \(v.connected)") }
    let daemons = s.procs.filter(\.isGradleDaemon)
    print("processes \(s.procs.count), build running: \(s.procs.contains { $0.isBuild })")
    for d in daemons { print("gradle/kotlin \(d.pid) \(gb(d.memory)) cpu \(Int(d.cpu))s") }
    for f in evaluate(s) { print("- \(f.title) | \(f.detail)") }
    for h in hidden(s) { print("no window: \(h.name) | \(h.detail)") }
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        let m = Model()
        m.measure()
        let end = Date() + 10
        while m.memoryUsers.isEmpty, Date() < end { RunLoop.main.run(until: Date() + 0.1) }
        for r in m.memoryRows { print("memory \(r.user.name), \(r.user.count): \(r.user.detail) | \(r.action.map { "\($0.button ?? ""): \($0.confirm ?? "")" } ?? "no action")") }
    }
    exit(0)
}

// `Moppy --iconset folder` is used by build.sh.
if let i = CommandLine.arguments.firstIndex(of: "--iconset"), CommandLine.arguments.count > i + 1 {
    Mark.writeIconset(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    exit(0)
}

// `Moppy --render folder` draws the panel with made-up data: one image per state, and the frames of a cleanup.
if let i = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > i + 1 {
    MainActor.assumeIsolated { Preview.render(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
    exit(0)
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    var item: NSStatusItem!
    var panel: FloatingPanel!
    private var host: NSView!
    private var dot = false { didSet { if dot != oldValue { drawIcon() } } }
    private var mood = Mood.happy { didSet { if mood.step != oldValue.step { drawIcon() } } }
    private func drawIcon() { item.button?.image = Mark.menuBar(mood, dot: dot) }

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = Mark.menuBar()
        item.button?.setAccessibilityLabel("Moppy")
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        item.button?.target = self
        item.button?.action = #selector(toggle)

        let view = PanelView(model: model, resized: { [weak self] in self?.fit($0) }, settings: { [weak self] in self?.openSettings() }, close: { [weak self] in self?.hide() })
        let host = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).ignoresSafeArea())
        host.sizingOptions = []
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: PanelView.width + 2 * PanelView.margin, height: 600),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let box = NSView()
        box.wantsLayer = true
        host.wantsLayer = true
        host.autoresizingMask = [.width, .height]
        host.frame = box.bounds
        box.addSubview(host)
        panel.contentView = box
        self.host = host
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // the panel draws its own, so it can animate
        panel.hidesOnDeactivate = false
        model.onOpen = { [weak self] in if UserDefaults.standard.bool(forKey: "welcomed") { self?.show(byItself: true) } }
        model.onDot = { [weak self] on in
            self?.dot = on
            self?.item.button?.setAccessibilityLabel(on ? "Moppy, something new" : "Moppy")
        }
        model.isCovered = { AppDelegate.isFullScreen }
        model.onDrafts = { [weak self] in self?.openSettings(.rules) }
        model.onStorage = { [weak self] in
            self?.openSettings(.storage)
            if Mole.isInstalled { self?.model.storage.open(.caches) }
        }
        model.onWorktrees = { [weak self] in
            self?.openSettings(.storage)
            self?.model.storage.open(.worktrees)
        }
        model.onScore = { [weak self] h in
            self?.item.button?.title = " \(h.score)"
            self?.mood = Mood(score: h.score)
            self?.item.button?.toolTip = "Moppy: \(h.label). \(h.reason)"
        }
        model.start()
        if !UserDefaults.standard.bool(forKey: "welcomed") { openWelcome() }
    }

    private var window: NSWindow?

    func application(_ sender: NSApplication, open urls: [URL]) {
        if let url = urls.first(where: { $0.pathExtension == RuleFile.suffix }) { model.openRules(url) }
    }

    func openSettings(_ page: SettingsPage = .overview) {
        hide()
        present(SettingsView(model: model, page: page), title: "Moppy")
    }

    private func openWelcome() {
        present(WelcomeView(model: model) { [weak self] in
            UserDefaults.standard.set(true, forKey: "welcomed")
            self?.window?.close()
            self?.show()
        }, title: "Welcome to Moppy")
    }

    private func present<V: View>(_ view: V, title: String) {
        window?.close()
        let host = NSHostingController(rootView: view)
        host.safeAreaRegions = [] // the content runs under the hidden title bar
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        w.title = title
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    /// Opening Moppy again from Finder or Spotlight shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if UserDefaults.standard.bool(forKey: "welcomed") { show() } else { openWelcome() }
        return false
    }

    @objc func toggle() { model.shown ? hide() : show() }

    func hide() {
        guard model.shown else { return }
        model.shown = false
        model.watching = false
        clicks.forEach(NSEvent.removeMonitor)
        clicks = []
        move(in: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [self] in
            // It changes size while hidden, so the next opening is already right.
            if !model.shown { panel.orderOut(nil); host.layer?.removeAllAnimations(); model.expanded = !model.startsSmall }
        }
    }

    /// Appears on the screen you're using, above full-screen apps, without taking focus.
    func show(byItself: Bool = false) {
        screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        place(height: panel.frame.height)
        guard !model.shown else { panel.orderFrontRegardless(); return }
        if model.expanded == model.startsSmall { model.expanded = !model.startsSmall }
        model.shown = true
        watchClicks(after: byItself ? 2 : 0)
        move(in: true)
        panel.orderFrontRegardless()
        // Looking at everything takes work, so it waits until the panel has opened.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            guard model.shown else { return }
            model.watching = true
            model.markSeen()
        }
    }

    private var clicks: [Any] = []

    /// A click anywhere else closes the panel. If it opened by itself, clicks you were already making don't count for a moment.
    private func watchClicks(after wait: TimeInterval) {
        let from = Date().addingTimeInterval(wait), kinds: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        // The menu bar icon opens and closes the panel itself.
        func outside() -> Bool { model.closesOutside && Date() >= from && !(item.button?.window?.frame.contains(NSEvent.mouseLocation) ?? false) }
        clicks = [
            NSEvent.addGlobalMonitorForEvents(matching: kinds) { [weak self] _ in MainActor.assumeIsolated { if outside() { self?.hide() } } },
            NSEvent.addLocalMonitorForEvents(matching: kinds) { [weak self] e in
                MainActor.assumeIsolated { if let self, e.window != nil, e.window !== self.panel, e.window?.level != .popUpMenu, outside() { self.hide() } }
                return e
            },
        ].compactMap { $0 }
    }

    /// Opens or closes the panel from its top right corner. Core Animation runs this outside the app,
    /// so new readings arriving halfway can't cut it short, as they did when SwiftUI ran it.
    private func move(in opening: Bool) {
        guard let layer = host.layer else { return }
        layer.removeAllAnimations()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = opening ? 0 : 1; fade.toValue = opening ? 1 : 0
        fade.duration = opening ? 0.2 : 0.15
        fade.timingFunction = CAMediaTimingFunction(name: opening ? .easeOut : .easeIn)
        fade.fillMode = .both; fade.isRemovedOnCompletion = opening
        layer.add(fade, forKey: "fade")
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let size = layer.bounds.size, right = size.width - PanelView.margin, top = layer.isGeometryFlipped || host.isFlipped ? PanelView.margin : size.height - PanelView.margin
        var small = CATransform3DMakeTranslation(right, top, 0)
        small = CATransform3DScale(small, 0.94, 0.94, 1)
        small = CATransform3DTranslate(small, -right, -top, 0)
        let grow: CABasicAnimation
        if opening {
            let spring = CASpringAnimation(perceptualDuration: 0.4, bounce: 0.15)
            spring.duration = spring.settlingDuration
            grow = spring
        } else {
            grow = CABasicAnimation()
            grow.duration = 0.15; grow.timingFunction = CAMediaTimingFunction(name: .easeIn)
        }
        grow.keyPath = "transform"
        grow.fromValue = opening ? small : CATransform3DIdentity; grow.toValue = opening ? CATransform3DIdentity : small
        grow.fillMode = .both; grow.isRemovedOnCompletion = opening
        layer.add(grow, forKey: "grow")
    }

    /// True while a full-screen app is on the main screen: it fills the screen and the menu bar is gone.
    private static var isFullScreen: Bool {
        guard let screen = NSScreen.main, let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        func layer(_ w: [String: Any]) -> Int { w[kCGWindowLayer as String] as? Int ?? -1 }
        if list.contains(where: { layer($0) == Int(CGWindowLevelForKey(.mainMenuWindow)) && $0[kCGWindowOwnerName as String] as? String == "Window Server" }) { return false }
        return list.contains { w in
            guard layer(w) == 0, w[kCGWindowOwnerPID as String] as? Int32 == front, let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return false }
            return b.width >= screen.frame.width && b.height >= screen.frame.height - screen.safeAreaInsets.top - 1
        }
    }

    private var screen: NSScreen?
    private var wanted = 0.0

    /// Grows the window at once but shrinks it only after the content has finished moving, so nothing is cut off.
    private func fit(_ size: CGSize) {
        wanted = size.height
        if size.height > panel.frame.height { place(height: size.height) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
            if size.height == wanted, wanted < panel.frame.height { place(height: wanted) }
        }
    }

    private func place(height: Double) {
        guard let area = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let width = panel.frame.width, inset = 12 - PanelView.margin
        panel.setFrame(NSRect(x: area.maxX - width - inset, y: area.maxY - height - inset, width: width, height: height), display: true)
    }
}

// One copy at a time, even if there are two on this Mac. The one that's running shows itself instead.
if let id = Bundle.main.bundleIdentifier,
   let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0.processIdentifier != getpid() }), let url = other.bundleURL {
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = [url.path]
    try? open.run()
    open.waitUntilExit()
    exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
