import Foundation

/// When the panel opens by itself, over your other windows.
public enum PopupMode: String, CaseIterable {
    case always, matters, never

    public var title: String {
        switch self { case .always: "Always"; case .matters: "When it matters"; case .never: "Never" }
    }
    public var detail: String {
        switch self {
        case .always: "The panel opens for anything new Moppy finds, even over full-screen apps."
        case .matters: "The panel opens if your score is under \(Popup.strained), or if an agent or automation needs your OK. Otherwise the menu bar icon gets a dot."
        case .never: "The menu bar icon gets a dot when there's something new. Agent requests wait there for 15 minutes."
        }
    }
}

/// Decides when to open the panel, and remembers what you've been shown.
public struct Popup {
    public static let strained = 60
    /// Something that goes away and comes back within this time isn't new.
    static let memory: TimeInterval = 20 * 3600

    public private(set) var seen: [String: Date]
    public init(seen: [String: Date] = [:]) { self.seen = seen }

    public func hasNew(_ ids: Set<String>) -> Bool { !ids.allSatisfy { seen[$0] != nil } }

    /// Call this after each look. `covered` is true while a full-screen app is in front; what's held back then can still open the panel later.
    public mutating func shouldOpen(_ mode: PopupMode, ids: Set<String>, score: Int, covered: Bool, now: Date) -> Bool {
        seen = seen.filter { now.timeIntervalSince($0.value) < Self.memory }
        for id in ids where seen[id] != nil { seen[id] = now }
        let new = ids.filter { seen[$0] == nil }
        switch mode {
        case .always: return !new.isEmpty
        case .matters: return !covered && (new.contains { $0.hasPrefix("auto-") } || (score < Self.strained && !new.isEmpty))
        case .never: return false
        }
    }

    /// Call this when the panel is open, however it was opened.
    public mutating func show(_ ids: Set<String>, now: Date) { for id in ids { seen[id] = now } }
}
