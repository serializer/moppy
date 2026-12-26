import Foundation

/// A cleanup an agent has asked for. The user approves it in the agent's conversation or in Moppy's panel.
public struct Ask: Equatable, Identifiable {
    public enum State: String { case waiting, running, done, declined, failed, expired }
    public var id: String, agent: String, reason: String, item: Finding, asked: Date
    public var state = State.waiting
    public var result = ""
}

public struct AskQueue {
    public static let lifetime: TimeInterval = 15 * 60, limit = 5
    public private(set) var all: [Ask] = []
    public init() {}
    public var waiting: [Ask] { all.filter { $0.state == .waiting } }

    public enum Refusal: String, Error {
        case unknown = "There is no item with that id now. Call moppy_status for the current list."
        case full = "Several requests are already waiting for the user. Wait for those first."
        case declined = "The user declined this a moment ago. Don't ask again unless they bring it up."
    }

    /// Adds a request for something Moppy itself has found. Agents can't name processes or folders of their own.
    public mutating func add(item id: String, agent: String, reason: String, from items: [Finding], now: Date) -> Result<Ask, Refusal> {
        expire(now)
        if let same = all.first(where: { $0.item.id == id && $0.state == .waiting }) { return .success(same) }
        if all.contains(where: { $0.item.id == id && $0.state == .declined && now.timeIntervalSince($0.asked) < Self.lifetime }) { return .failure(.declined) }
        guard let item = items.first(where: { $0.id == id }) else { return .failure(.unknown) }
        guard waiting.count < Self.limit else { return .failure(.full) }
        let ask = Ask(id: UUID().uuidString, agent: Self.plain(agent, 40), reason: Self.plain(reason, 160), item: item, asked: now)
        all = Array((all + [ask]).suffix(50))
        return .success(ask)
    }

    public mutating func set(_ id: String, _ state: Ask.State, _ result: String = "") {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].state = state; all[i].result = result
    }

    public mutating func expire(_ now: Date) {
        for i in all.indices where all[i].state == .waiting && now.timeIntervalSince(all[i].asked) > Self.lifetime { all[i].state = .expired }
    }

    /// One short line, so an agent's text can't pass for part of the panel.
    static func plain(_ s: String, _ limit: Int) -> String {
        let line = s.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : String($0) }.joined()
        return line.count > limit ? line.prefix(limit) + "…" : line
    }
}

/// Advice for an agent deciding whether to start more work.
public func capacity(_ r: Reading, score: Int) -> String {
    if r.pressure >= 2 || score < 60 { return "Don't start more subagents or builds until memory is freed." }
    if r.memory > 0.85 || score < 80 { return "Memory is tight. Start one subagent or build at a time." }
    return "There's room for more subagents."
}
