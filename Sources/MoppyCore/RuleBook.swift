import Darwin
import Foundation

/// What Moppy knows about one tool. The list is in Resources/rules.json, so adding a tool doesn't need code.
public struct ToolRule: Codable, Identifiable, Equatable {
    public enum Kind: String, Codable {
        /// Safe to stop when idle, because the tool starts it again when needed.
        case helper
        /// Has its own handling in code. Listed for its note, source and `many`.
        case builtin
        /// Several programs counted together. Moppy only reports these.
        case group
    }
    public struct Many: Codable, Equatable { var by: String, count: Int, title: String, tip: String }

    public var name: String, kind: Kind, note: String, source: URL?
    public var contains: [String]?
    var starts: String?, ends: String?
    public var program: String?
    var programs: [String]?, many: Many?, confirm: String?, tip: String?, limit_gb: Double?
    public var id: String { name }

    /// Every condition given must hold.
    public func matches(_ p: Proc) -> Bool {
        if p.isShell { return false }
        if let programs { return programs.contains(p.label) || programs.contains(p.program) }
        guard contains != nil || starts != nil || ends != nil || program != nil else { return false }
        return (contains ?? []).allSatisfy { word in p.command.withCString { strcasestr($0, word) != nil } }
            && (starts.map(p.command.hasPrefix) ?? true) && (ends.map(p.command.hasSuffix) ?? true) && (program.map { p.program == $0 } ?? true)
    }
}

public enum RuleBook {
    public static let all: [ToolRule] = (try? JSONDecoder().decode([ToolRule].self, from: Data(PackageResources.rules_json))) ?? []
    static let helpers = all.filter { $0.kind == .helper }

    private static let lock = NSLock()
    private static var known: [String: Set<String>] = [:]

    /// The built-in rules a process matches. Most processes are the same from one look to the next, so the answer is remembered.
    public static func names(for p: Proc) -> Set<String> {
        let key = p.path + "\0" + p.command
        lock.lock(); defer { lock.unlock() }
        if let names = known[key] { return names }
        if known.count > 5000 { known = [:] }
        let names = Set(all.filter { $0.matches(p) }.map(\.name))
        known[key] = names
        return names
    }
}

extension Proc {
    var program: String { path.split(separator: "/").last.map(String.init) ?? path }

    /// A shell or search whose text mentions a tool isn't that tool.
    var isShell: Bool { ["sh", "bash", "zsh", "fish", "grep", "rg", "pgrep", "tail", "less", "vim"].contains(program) }

    var helper: ToolRule? {
        let names = RuleBook.names(for: self)
        return names.isEmpty ? nil : RuleBook.helpers.first { names.contains($0.name) }
    }
}

/// Findings that come from the rule book.
func toolFindings(_ s: Snapshot, building: Bool) -> [Finding] {
    var out: [Finding] = []
    let known = s.procs.map { (proc: $0, names: RuleBook.names(for: $0), helper: $0.helper?.name) }.filter { !$0.names.isEmpty }
    for rule in RuleBook.all {
        let why = rule.source.map { Link(title: "Why?", url: $0) }
        let running = known.filter { rule.kind == .helper ? $0.helper == rule.name : $0.names.contains(rule.name) && (rule.kind != .builtin || $0.proc.isGradleDaemon) }.map(\.proc)

        if let m = rule.many {
            let n = m.by == "program" ? Set(running.map(\.path)).count : running.count
            if n >= m.count {
                out.append(Finding(id: "many-\(rule.name)", title: m.title.replacingOccurrences(of: "{n}", with: "\(n)"), detail: m.tip,
                                   button: nil, action: .none, link: why))
            }
        }
        if rule.kind == .helper, !building {
            let idle = running.filter { (s.idle[$0.pid] ?? 0) >= s.limits[.tools] }
            if !idle.isEmpty {
                out.append(Finding(id: "helper-\(rule.name)", title: "\(rule.name) is idle and using \(size(idle.reduce(0) { $0 + $1.memory }))",
                                   detail: rule.note, button: "Stop", confirm: rule.confirm, action: .stopHelpers(idle.map(\.pid)), link: why))
            }
        }
        if rule.kind == .group, let limit = rule.limit_gb {
            let used = running.reduce(0) { $0 + $1.memory }
            if Double(used) >= limit * 1_073_741_824 {
                out.append(Finding(id: "many-\(rule.name)", title: "\(running.count) \(rule.name.lowercased()) are using \(size(used))",
                                   detail: "\(rule.note) \(rule.tip ?? "")", button: nil, action: .none, link: why))
            }
        }
    }
    return out
}
