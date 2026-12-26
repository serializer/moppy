import CoreGraphics
import Foundation

/// Something that would normally have a window, running without one: a simulator, an emulator or a headless browser.
public struct Hidden: Equatable, Identifiable {
    public enum Kind: Equatable { case simulator(String), program, machine }
    public var kind: Kind, name: String, pid: Int32, pids: [Int32], memory: UInt64, age: TimeInterval
    /// A tool that's connected to it, so it may be in use.
    public var user: String?
    public var origin: Origin?
    public init(kind: Kind, name: String, pid: Int32, pids: [Int32], memory: UInt64, age: TimeInterval, user: String? = nil, origin: Origin? = nil) {
        self.kind = kind; self.name = name; self.pid = pid; self.pids = pids; self.memory = memory; self.age = age; self.user = user; self.origin = origin
    }
    public var id: String { if case .simulator(let id) = kind { return "hidden-\(id)" }; return "hidden-\(pid)" }

    public var detail: String {
        "\(size(memory)), on for \(duration(age))" + (origin.map { $0.ended ? ", by \($0.agent) (ended)" : ", by \($0.agent)" } ?? "") + (user.map { ". \($0) is connected." } ?? "")
    }

    /// Nil when Moppy can't tell what it belongs to, so it only reports it.
    public var stop: Finding? {
        let warning = user.map { "Stop it? \($0) is connected, so something may be using it." } ?? "Stop it? Check that nothing is still using it."
        switch kind {
        case .simulator(let id): return Finding(id: self.id, title: name, detail: detail, button: "Shut down", confirm: warning, action: .shutDownSimulator(id))
        case .program: return Finding(id: id, title: name, detail: detail, button: "Stop", confirm: warning, action: .stopHidden(self))
        case .machine: return nil
        }
    }
}

extension Proc {
    /// Started without a window on purpose. A script that only passes the option on doesn't count.
    var isHeadless: Bool {
        guard !isShell, agentName == nil, label == appName(path), !command.contains(" --type="), simulatorID == nil else { return false }
        if program.hasSuffix("-headless") || ["headless_shell", "chrome-headless-shell"].contains(program) { return true }
        guard command.hasPrefix(path) else { return false }
        return command.dropFirst(path.count).split(separator: " ").contains { ["--headless", "-headless", "--no-window", "-no-window"].contains($0) || $0.hasPrefix("--headless=") }
    }
    var isEmulator: Bool { program.hasPrefix("qemu-system-") }
    var isSimulatorApp: Bool { path.hasSuffix("/Simulator.app/Contents/MacOS/Simulator") }

    var hiddenName: String {
        if isEmulator {
            let words = command.split(separator: " ").map(String.init)
            let device = words.firstIndex(of: "-avd").flatMap { $0 + 1 < words.count ? words[$0 + 1] : nil } ?? words.first { $0.hasPrefix("@") }.map { String($0.dropFirst()) }
            return device.map { "\($0.replacingOccurrences(of: "_", with: " ")) emulator" } ?? "Android emulator"
        }
        return ["headless_shell", "chrome-headless-shell"].contains(program) ? "Headless Chrome" : isHeadless && !label.lowercased().contains("headless") ? "\(label) (headless)" : label
    }
}

/// `windows` holds the processes that own a window, even a minimised one.
public func hidden(_ s: Snapshot) -> [Hidden] {
    let children = Dictionary(grouping: s.procs, by: \.parent), byID = Dictionary(s.procs.map { ($0.pid, $0) }, uniquingKeysWith: { $1 })
    let simulatorOpen = s.procs.contains { $0.isSimulatorApp && s.windows.contains($0.pid) }
    func qualifies(_ p: Proc) -> Bool { (p.isHeadless || p.isEmulator) && !s.windows.contains(p.pid) }
    func make(_ kind: Hidden.Kind, _ name: String, _ p: Proc, user: Proc? = nil) -> Hidden {
        let all = processTree(p, children)
        return Hidden(kind: kind, name: name, pid: p.pid, pids: all.map(\.pid), memory: all.reduce(0) { $0 + $1.memory }, age: p.age,
                      user: user?.label, origin: s.origins[p.pid] ?? user.flatMap { s.origins[$0.pid] })
    }
    return s.procs.compactMap { p -> Hidden? in
        // Tests and builds start things for a moment, which isn't worth showing.
        guard p.age >= 60 else { return nil }
        if let id = p.simulatorID {
            guard !simulatorOpen else { return nil }
            let user = s.procs.first { $0.command.contains(id) && !$0.isShell && $0.agentName == nil && $0.simulatorID == nil && !$0.command.contains("/CoreSimulator/") }
            return make(.simulator(id), s.simulators.first { $0.id == id }?.name ?? "Simulator", p, user: user)
        }
        if qualifies(p) { return byID[p.parent].map(qualifies) == true ? nil : make(.program, p.hiddenName, p) }
        // Docker has its own section.
        if p.path.contains("com.apple.Virtualization.VirtualMachine"), s.docker == nil { return make(.machine, "A virtual machine", p) }
        return nil
    }.sorted { ($0.memory, $1.pid) > ($1.memory, $0.pid) }
}

extension System {
    /// Processes that own a normal window. This needs no permission, because it reads no titles.
    public static func windows() -> Set<Int32> {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, let b = w[kCGWindowBounds as String] as? [String: Double], (b["Width"] ?? 0) > 100, (b["Height"] ?? 0) > 100 else { return nil }
            return (w[kCGWindowOwnerPID as String] as? Int).map(Int32.init)
        })
    }

    /// Stops it if it's still the same program and still without a window.
    public static func stop(_ h: Hidden) -> (result: StopResult, launches: [Launch]) {
        var s = Snapshot()
        s.procs = processes(); s.windows = windows()
        guard let now = MoppyCore.hidden(s).first(where: { $0.pid == h.pid }), now.kind == .program, now.name == h.name, now.age >= h.age - 2 else { return (.changed, []) }
        let launch = Launch(h.pid)
        return (Stopper.stop(first: [h.pid], then: now.pids, force: true), launch.map { [$0] } ?? [])
    }
}
