import AppKit
import SwiftUI
import TidyCore

// `Tidy --report` prints what it sees and changes nothing.
if CommandLine.arguments.contains("--report") {
    var s = Snapshot()
    s.procs = System.processes(); s.simulators = System.simulators()
    s.knownSimulators = Set(s.simulators.map(\.id))
    s.swapUsed = System.swapUsed(); s.uptime = System.uptime()
    let daemons = s.procs.filter(\.isGradleDaemon)
    print("processes \(s.procs.count), build running: \(s.procs.contains { $0.isBuild })")
    for d in daemons { print("gradle/kotlin \(d.pid) \(gb(d.memory)) cpu \(Int(d.cpu))s") }
    for f in evaluate(s) { print("- \(f.title) | \(f.detail)") }
    exit(0)
}

// `Tidy --render out.png` draws the panel with current findings, for checking the layout.
if let i = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > i + 1 {
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        let model = Model()
        var s = Snapshot()
        s.procs = System.processes(); s.swapUsed = System.swapUsed(); s.uptime = System.uptime()
        s.simulators = System.simulators() + [Simulator(id: "example", name: "Test iPhone")]
        s.knownSimulators = Set(s.simulators.dropLast().map(\.id))
        model.findings = evaluate(s)
        let view = NSHostingView(rootView: PanelView(model: model) {}.background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
    }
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

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "wind", accessibilityDescription: "Tidy")
        item.button?.target = self
        item.button?.action = #selector(toggle)

        let host = NSHostingController(rootView: PanelView(model: model) { [weak self] in self?.panel.orderOut(nil) })
        host.sizingOptions = .preferredContentSize
        panel = FloatingPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentViewController = host
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        model.onNew = { [weak self] in self?.show() }
        model.start()
    }

    @objc func toggle() { panel.isVisible ? panel.orderOut(nil) : show() }

    /// Appears on the screen you're using, above full-screen apps, without taking focus.
    func show() {
        target = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        place()
        panel.orderFrontRegardless()
    }

    private var target: NSScreen?
    private func place() {
        guard let area = target?.visibleFrame else { return }
        panel.setFrameTopLeftPoint(NSPoint(x: area.maxX - panel.frame.width - 12, y: area.maxY - 12))
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
