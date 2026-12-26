import Foundation

/// A limit you can change. Times are in seconds and sizes in bytes.
public enum Limit: String, CaseIterable, Identifiable {
    case gradle, tools, leftovers, agents, servers, containers, simulators, worktrees, tabs, chrome, apps, caches
    public var id: String { rawValue }

    public var feature: Feature {
        switch self {
        case .gradle, .tools: .builds
        case .leftovers: .leftovers
        case .agents: .agents
        case .servers: .servers
        case .containers: .docker
        case .simulators: .simulators
        case .worktrees: .worktrees
        case .tabs, .chrome: .chrome
        case .apps: .apps
        case .caches: .disk
        }
    }

    public var label: String {
        switch self {
        case .gradle: "Gradle idle for"
        case .tools: "Other tools idle for"
        case .leftovers: "Running for"
        case .agents, .containers: "Idle for"
        case .servers: "Unused after"
        case .simulators: "On for"
        case .worktrees, .apps: "Unused for"
        case .tabs: "Tabs not opened for"
        case .chrome: "Using more than"
        case .caches: "Larger than"
        }
    }

    public var isSize: Bool { self == .chrome || self == .caches }

    public var standard: Double { choices[standardIndex] }

    /// The shortest choices still leave time for something that's only paused between uses.
    public var choices: [Double] {
        let hour = 3600.0, day = 86400.0, gb = 1_073_741_824.0
        switch self {
        case .gradle: return [10 / 60, 0.5, 1, 2, 4].map { $0 * hour }
        case .tools, .agents: return [0.5, 1, 2, 4, 8, 24].map { $0 * hour }
        case .leftovers: return [1, 3, 6, 12, 24, 48].map { $0 * hour }
        case .servers: return [1, 2, 4, 6, 12, 24, 72].map { $0 * hour }
        case .containers: return [1, 3, 6, 12, 24, 72].map { $0 * hour }
        case .simulators: return [1, 3, 6, 12, 24].map { $0 * hour }
        case .worktrees: return [2, 3, 7, 14, 30, 60, 90].map { $0 * day }
        case .tabs: return [1, 2, 3, 5, 7, 14, 30, 60, 90].map { $0 * day }
        case .apps: return [0.5, 1, 2, 3, 7, 14].map { $0 * day }
        case .chrome: return [2, 4, 6, 8, 12, 16, 24].map { $0 * gb }
        case .caches: return [2, 5, 10, 20, 50, 100].map { $0 * gb }
        }
    }

    private var standardIndex: Int {
        switch self {
        case .gradle: 1
        case .leftovers, .servers, .chrome: 3
        case .containers: 1
        default: 2
        }
    }

    public func text(_ value: Double) -> String {
        if isSize { return "\(Int(value / 1_073_741_824)) GB" }
        return value == 86400 ? "1 day" : duration(value)
    }
}

/// The limits in use. Anything you haven't changed, and any value that isn't a choice, is the standard one.
public struct LimitSet: Equatable {
    public private(set) var changed: [String: Double] = [:]
    public init(_ saved: [String: Double] = [:]) {
        for l in Limit.allCases { if let v = saved[l.rawValue] { self[l] = v } }
    }
    public subscript(_ l: Limit) -> Double {
        get { changed[l.rawValue] ?? l.standard }
        set { changed[l.rawValue] = l.choices.contains(newValue) && newValue != l.standard ? newValue : nil }
    }
}
