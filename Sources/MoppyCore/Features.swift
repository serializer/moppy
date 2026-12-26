import Foundation

/// The things Moppy looks for. Each can be turned off.
public enum Feature: String, CaseIterable, Identifiable, Codable {
    case builds, leftovers, agents, servers, docker, simulators, worktrees, chrome, apps, activity, disk
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .builds: "Idle build tools"
        case .leftovers: "Leftover processes"
        case .agents: "Idle coding agents"
        case .servers: "Dev servers"
        case .docker: "Docker"
        case .simulators: "Simulators and headless tools"
        case .worktrees: "Old git worktrees"
        case .chrome: "Chrome"
        case .apps: "Unused apps"
        case .activity: "Unusual activity"
        case .disk: "Storage"
        }
    }

    public var detail: String {
        switch self {
        case .builds: "Gradle, Bazel, .NET, Spring, Ollama and others that stay in memory, or run more copies than they need."
        case .leftovers: "Background processes left behind by something that has quit, and login items whose app is gone."
        case .agents: "Claude Code, Codex and other agents that are doing nothing."
        case .servers: "Servers running from your projects, and ones nobody is using."
        case .docker: "Containers with no activity, and Docker running with no containers."
        case .simulators: "Simulators left on, new ones that agents create, and emulators and browsers running without a window."
        case .worktrees: "Worktrees you no longer use, with everything committed."
        case .chrome: "High memory use, Memory Saver turned off, and tabs you haven't opened in a while."
        case .apps: "Apps that are open but haven't been in front for a while."
        case .activity: "Busy processes, memory leaks, repeated crashes, heavy uploads and high swap."
        case .disk: "Caches from developer tools that have grown large."
        }
    }

    public var symbol: String {
        switch self {
        case .builds: "hammer"
        case .leftovers: "moon.zzz"
        case .agents: "terminal"
        case .servers: "network"
        case .docker: "shippingbox"
        case .simulators: "iphone"
        case .worktrees: "arrow.triangle.branch"
        case .chrome: "globe"
        case .apps: "macwindow"
        case .activity: "waveform.path.ecg"
        case .disk: "internaldrive"
        }
    }

    public static func of(_ f: Finding) -> Feature {
        let kinds: [(Feature, [String])] = [
            (.builds, ["gradle", "helper-", "many-", "mine-"]), (.leftovers, ["left-", "broken-"]), (.agents, ["agent-"]), (.servers, ["server-", "list-"]),
            (.docker, ["container-", "docker"]), (.simulators, ["new-", "sim-", "hidden-"]), (.worktrees, ["worktrees"]), (.chrome, ["chrome", "tabs", "saver"]),
            (.apps, ["app-"]), (.disk, ["disk"]), (.activity, ["busy-", "upload", "leak-", "swap", "crash-"]),
        ]
        return kinds.first { $0.1.contains { f.id.hasPrefix($0) } }?.0 ?? .activity
    }
}

/// A coding agent that can use Moppy's MCP server.
public enum AgentLink: String, CaseIterable, Identifiable {
    case claude, codex
    public var id: String { rawValue }
    public var name: String { self == .claude ? "Claude Code" : "Codex" }

    public func command(app: String) -> String {
        let quoted = "'" + app.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return self == .claude ? "claude mcp add moppy --scope user -- \(quoted) --mcp" : "codex mcp add moppy -- \(quoted) --mcp"
    }

    /// Homebrew keeps each version in its own folder and removes old ones. This gives the path that stays the same.
    public static func lasting(_ path: String) -> String {
        path.replacingOccurrences(of: "/Cellar/([^/]+)/[^/]+/", with: "/opt/$1/", options: .regularExpression)
    }

    private static let setPath = "export PATH=\"$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH\"; "

    public func isInstalled() -> Bool { !System.run("/bin/zsh", ["-lc", Self.setPath + "command -v \(rawValue)"]).isEmpty }

    public func isConnected() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch self {
        case .claude:
            guard let data = try? Data(contentsOf: home.appending(path: ".claude.json")),
                  let d = try? JSONSerialization.jsonObject(with: data) as? JSON else { return false }
            return (d["mcpServers"] as? JSON)?["moppy"] != nil
        case .codex:
            return (try? String(contentsOf: home.appending(path: ".codex/config.toml"), encoding: .utf8))?.contains("[mcp_servers.moppy]") ?? false
        }
    }

    /// Uses the agent's own command, so its settings file is changed the way it expects.
    public func connect(app: String) -> Bool {
        System.run("/bin/zsh", ["-lc", Self.setPath + command(app: app)])
        return isConnected()
    }
}
