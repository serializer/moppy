import Foundation

/// A separate tool that Moppy can install and keep up to date through Homebrew.
public struct Companion: Identifiable {
    public var id: String { formula }
    public var name: String, formula: String, about: String, license: String, page: URL

    public static let mole = Companion(
        name: "Mole", formula: "mole",
        about: "Mole is a free, open-source command-line cleaner for Mac. Moppy uses it to find and clear caches, and to measure your disk. It's made by a different developer, who isn't connected with Moppy. It stays a separate program that Moppy runs for you, and it needs no Terminal.",
        license: "GPL-3.0", page: URL(string: "https://github.com/tw93/Mole")!)
    public static let all = [mole]

    /// The newest version Homebrew has installed.
    public func installedVersion() -> String? {
        ["/opt/homebrew/Cellar", "/usr/local/Cellar"].flatMap { (try? FileManager.default.contentsOfDirectory(atPath: "\($0)/\(formula)")) ?? [] }
            .filter { $0.first?.isNumber == true }.max { isNewer($1, than: $0) }
    }

    /// Reads Homebrew's public catalogue. The request carries nothing about you or your Mac.
    public func latestVersion() async -> String? {
        var request = URLRequest(url: URL(string: "https://formulae.brew.sh/api/formula/\(formula).json")!, timeoutInterval: 15)
        request.setValue("Moppy", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession(configuration: .ephemeral).data(for: request),
              let d = try? JSONSerialization.jsonObject(with: data) as? JSON else { return nil }
        return (d["versions"] as? JSON)?["stable"] as? String
    }
}

/// Compares versions such as 1.9.0 and 1.10.0. Homebrew's own revisions, as in 1.9.0_1, are ignored.
public func isNewer(_ a: String, than b: String) -> Bool {
    func parts(_ v: String) -> [Int] { v.split(separator: "_")[0].split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
    let x = parts(a), y = parts(b)
    for i in 0..<max(x.count, y.count) {
        let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
        if p != q { return p > q }
    }
    return false
}

public struct ToolUpdate: Equatable {
    public var formula: String, name: String, version: String
    public init(formula: String, name: String, version: String) { self.formula = formula; self.name = name; self.version = version }
}
