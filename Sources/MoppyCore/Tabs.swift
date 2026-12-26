import CryptoKit
import Foundation

public struct Tab: Equatable, Codable {
    public var id: String, url: String, title: String, active: Bool
    public init(id: String, url: String, title: String, active: Bool) { self.id = id; self.url = url; self.title = title; self.active = active }
    /// Moppy stores this instead of the address, so your browsing isn't written to disk.
    public var key: String { SHA256.hash(data: Data(url.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() }
}

/// Remembers when each tab was last in front. Counting starts when Moppy first sees the tab.
public func visit(_ tabs: [Tab], seen: [String: Date], unused: TimeInterval = Limit.tabs.standard, now: Date) -> (seen: [String: Date], stale: [Tab]) {
    var next: [String: Date] = [:]
    let active = Set(tabs.filter(\.active).map(\.key))
    for t in tabs { next[t.key] = active.contains(t.key) ? now : seen[t.key] ?? now }
    return (next, tabs.filter { !$0.active && now.timeIntervalSince(next[$0.key]!) >= unused })
}

public enum Chrome {
    /// Leaves out private windows. Returns nil if Chrome is closed or access was refused.
    public static func tabs() -> [Tab]? {
        let script = """
        const c = Application("Google Chrome"), out = [];
        if (c.running()) for (const w of c.windows()) {
          if (w.mode() === "incognito") continue;
          const active = String(w.activeTab.id()), ids = w.tabs.id(), urls = w.tabs.url(), titles = w.tabs.title();
          ids.forEach((id, i) => out.push({id: String(id), url: urls[i] || "", title: titles[i] || "", active: String(id) === active}));
        }
        JSON.stringify(out)
        """
        let text = System.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", script])
        return try? JSONDecoder().decode([Tab].self, from: Data(text.utf8))
    }

    /// Closes tabs that still show the same page and aren't in front.
    public static func close(_ tabs: [Tab]) -> Int {
        guard let now = Chrome.tabs() else { return 0 }
        let ids = tabs.filter { t in now.contains { $0.id == t.id && $0.url == t.url && !$0.active } }.map(\.id)
        guard !ids.isEmpty, let list = try? String(decoding: JSONEncoder().encode(ids), as: UTF8.self) else { return 0 }
        let script = """
        const ids = new Set(\(list)); let n = 0;
        for (const w of Application("Google Chrome").windows())
          for (const t of w.tabs().reverse()) if (ids.has(String(t.id()))) { t.close(); n++; }
        n
        """
        return Int(System.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", script]).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    /// False only when Memory Saver is known to be off.
    public static func memorySaver() -> Bool {
        let file = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/Google/Chrome/Local State")
        guard let data = try? Data(contentsOf: file), let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let p = d["performance_tuning"] as? [String: Any], let m = p["high_efficiency_mode"] as? [String: Any],
              let state = m["state"] as? Int else { return true }
        return state != 0
    }
}
