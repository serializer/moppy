import Darwin
import Foundation

/// A file of shared rules. The format is versioned, so later versions of Moppy can still read old files.
public struct RuleFile: Codable {
    public static let version = 1, suffix = "moppyrules"
    public var moppy_rules: Int, rules: [ToolRule]
    public init(rules: [ToolRule]) { moppy_rules = Self.version; self.rules = rules }

    public enum Problem: String, Error { case unreadable = "This isn't a Moppy rules file.", newer = "This file needs a newer version of Moppy.", large = "This file has too many rules." }

    public static func read(_ data: Data) throws -> [ToolRule] {
        guard data.count < 1 << 20, let head = try? JSONSerialization.jsonObject(with: data) as? JSON, let v = head["moppy_rules"] as? Int else { throw Problem.unreadable }
        guard v <= version else { throw Problem.newer }
        guard let file = try? JSONDecoder().decode(RuleFile.self, from: data) else { throw Problem.unreadable }
        guard file.rules.count <= 100 else { throw Problem.large }
        return file.rules
    }

    public func data() -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(self)) ?? Data()
    }
}

extension ToolRule {
    /// Makes a rule from plain fields, as the form and agents provide them.
    public init(name: String, note: String, program: String?, contains: [String], source: String?) {
        func clean(_ s: String?) -> String? { s?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty }
        self.init(name: clean(name) ?? "", kind: .helper, note: clean(note) ?? "", source: clean(source).flatMap(URL.init(string:)),
                  contains: contains.compactMap(clean).nonEmpty, program: clean(program))
    }

    /// Why a rule from outside Moppy can't be used, or nil if it can. Such rules can only offer to stop
    /// a specific idle helper, so anything broader is turned away.
    public func problem(existing: [ToolRule]) -> String? {
        if kind != .helper || starts != nil || ends != nil || programs != nil || many != nil || limit_gb != nil { return "It uses options that only Moppy's own rules can." }
        if name.isEmpty || name.count > 40 { return "It needs a name of up to 40 characters." }
        if note.isEmpty || note.count > 200 { return "It needs a description of up to 200 characters." }
        if (name + note + (confirm ?? "")).unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) || (confirm?.count ?? 0) > 200 { return "Its text can't be shown." }
        if let source, source.scheme != "https" { return "Its link has to start with https." }
        if existing.contains(where: { $0.name.lowercased() == name.lowercased() }) { return "There's already a rule named \(name)." }
        let words = contains ?? []
        if program == nil && words.isEmpty { return "It needs a program name, or text from the command." }
        if words.contains(where: { $0.count < 4 }) || program.map({ $0.count < 2 || $0.contains("/") }) == true { return "Its program name or text is too short to be safe." }
        if program == nil, words.allSatisfy({ $0.count < 8 }) { return "Without a program name, it needs at least 8 characters of text from the command." }
        // These run almost anything, so the name alone says nothing.
        let general = ["node", "python", "python3", "ruby", "java", "bun", "deno", "perl", "php", "dotnet", "beam.smp"]
        if let program, general.contains(program.lowercased()), words.isEmpty { return "\(program) runs many different things. Add text from the command as well." }
        return nil
    }
}

extension String { var nonEmpty: String? { isEmpty ? nil : self } }
extension Array { var nonEmpty: Self? { isEmpty ? nil : self } }

extension Proc {
    /// Custom rules never apply to macOS, installed apps, services, terminals or coding agents, whatever they say.
    func allowsCustomRules(_ services: Set<Int32>) -> Bool {
        !isSystem && !keepsSessions && !isGradleDaemon && !isChrome && agentName == nil && !services.contains(pid) && !command.contains(".app/Contents/MacOS/")
    }
}

extension RuleBook {
    /// What a rule would apply to now.
    public static func preview(_ r: ToolRule, _ procs: [Proc], services: Set<Int32>) -> [Proc] {
        procs.filter { !$0.isShell && $0.allowsCustomRules(services) && r.matches($0) }
    }

    static var file: URL { FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Moppy/my-rules.\(RuleFile.suffix)") }

    /// Rules that no longer pass the checks are skipped, in case the file was edited by hand.
    public static func loadCustom(from url: URL? = nil) -> [ToolRule] {
        guard let data = try? Data(contentsOf: url ?? file), let rules = try? RuleFile.read(data) else { return [] }
        return rules.reduce(into: []) { ok, r in if r.problem(existing: all + ok) == nil { ok.append(r) } }
    }

    public static func saveCustom(_ rules: [ToolRule], to url: URL? = nil) throws {
        let url = url ?? file
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try RuleFile(rules: rules).data().write(to: url, options: .atomic)
    }
}

func customFindings(_ s: Snapshot, building: Bool) -> [Finding] {
    guard !building, !s.services.isEmpty else { return [] }
    return s.customRules.compactMap { r in
        let idle = RuleBook.preview(r, s.procs, services: s.services).filter { $0.helper == nil && (s.idle[$0.pid] ?? 0) >= s.limits[.tools] }
        guard !idle.isEmpty else { return nil }
        return Finding(id: "mine-\(r.name)", title: "\(r.name) is idle and using \(size(idle.reduce(0) { $0 + $1.memory }))", detail: r.note,
                       button: "Stop", confirm: r.confirm ?? "Stop \(idle.count == 1 ? "it" : "\(idle.count) processes")? This comes from a rule you added.",
                       action: .stopCustom(r.name, idle.map(\.pid)), link: r.source.map { Link(title: "Why?", url: $0) })
    }
}

extension System {
    /// Checks everything again before stopping, because time has passed since the rule matched.
    public static func stopCustom(_ rule: ToolRule, _ pids: [Int32]) -> StopResult {
        let services = services()
        guard !services.isEmpty, rule.problem(existing: RuleBook.all) == nil else { return .changed }
        return Stopper.stop(first: RuleBook.preview(rule, processes(), services: services).filter { pids.contains($0.pid) && $0.age >= Limit.tools.choices[0] }.map(\.pid), force: true)
    }
}
