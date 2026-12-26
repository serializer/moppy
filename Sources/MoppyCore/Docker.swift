import Foundation

public struct Container: Equatable {
    public var id: String, name: String, cpu: Double, memory: String, traffic: Double
}

public struct DockerState: Equatable {
    /// The app hosting Docker, when Moppy knows how to quit it.
    public var app: String?
    public var containers: [Container] = []
    public init(app: String? = nil, containers: [Container] = []) { self.app = app; self.containers = containers }
}

/// Parses `docker stats --no-stream --format '{{json .}}'`, or returns nil if any line isn't understood.
public func parseContainers(_ output: String) -> [Container]? {
    var all: [Container] = []
    for line in output.split(separator: "\n") {
        guard let d = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: String],
              let id = d["ID"], let name = d["Name"], let cpu = d["CPUPerc"].flatMap({ Double($0.dropLast()) }) else { return nil }
        let traffic = (d["NetIO"] ?? "").components(separatedBy: " / ").reduce(0) { $0 + bytes($1) }
        all.append(Container(id: id, name: name, cpu: cpu,
                             memory: (d["MemUsage"] ?? "").components(separatedBy: " / ")[0], traffic: traffic))
    }
    return all
}

private func bytes(_ s: String) -> Double {
    let n = Double(s.prefix { $0.isNumber || $0 == "." }) ?? 0
    let unit = s.drop { $0.isNumber || $0 == "." }.uppercased()
    return n * (["KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12][unit] ?? 1)
}

/// Tracks how long each container has had almost no CPU use or network traffic, and how long Docker has been empty.
public struct DockerTracker {
    private var last: [String: (traffic: Double, since: Date)] = [:]
    private var emptySince: Date?
    public init() {}

    public mutating func update(_ s: DockerState?, now: Date) -> (idle: [String: TimeInterval], empty: TimeInterval) {
        guard let s else { last = [:]; emptySince = nil; return ([:], 0) }
        emptySince = s.containers.isEmpty ? emptySince ?? now : nil
        var next: [String: (traffic: Double, since: Date)] = [:]
        for c in s.containers {
            // A few KB between checks is only network housekeeping. Docker rounds large totals to about 1%.
            let old = last[c.id], quiet = old.map { abs(c.traffic - $0.traffic) < 20_000 } ?? false
            next[c.id] = (c.traffic, quiet && c.cpu < 2 ? old!.since : now)
        }
        last = next
        return (next.mapValues { now.timeIntervalSince($0.since) }, emptySince.map { now.timeIntervalSince($0) } ?? 0)
    }
}

extension System {
    static let dockerPaths = ["/usr/local/bin/docker", "/opt/homebrew/bin/docker",
                              "/Applications/Docker.app/Contents/Resources/bin/docker",
                              FileManager.default.homeDirectoryForCurrentUser.path + "/.orbstack/bin/docker"]

    static func dockerPath() -> String? { dockerPaths.first { FileManager.default.isExecutableFile(atPath: $0) } }

    /// Returns nil unless Docker is already running, so checking never starts it.
    public static func docker(_ procs: [Proc], path: String? = nil) -> DockerState? {
        func has(_ s: String) -> Bool { procs.contains { $0.path.contains(s) } }
        let app = has("/Docker.app/") ? "com.docker.docker" : has("/OrbStack.app/") ? "dev.kdrag0n.MacVirt" : nil
        guard app != nil || has("limactl") || has("colima"), let docker = path ?? dockerPath() else { return nil }
        // Without this check, an engine that doesn't answer would look like one with no containers.
        guard run(docker, ["version", "--format", "{{.Server.Version}}"]).contains(".") else { return nil }
        return parseContainers(run(docker, ["stats", "--no-stream", "--format", "{{json .}}"])).map { DockerState(app: app, containers: $0) }
    }

    /// Stops a container without removing it, so `docker start` brings it back.
    public static func stopContainer(_ id: String) -> Bool {
        dockerPath().map { Job().run($0, ["stop", id]).status == 0 } ?? false
    }
}
