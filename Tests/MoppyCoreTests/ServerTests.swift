import XCTest
@testable import MoppyCore

final class ServerTests: XCTestCase {
    func proc(_ pid: Int32, parent: Int32 = 1, age: Double = 90000, memory: UInt64 = 0, _ path: String = "/opt/bin/node") -> Proc {
        Proc(pid: pid, parent: parent, age: age, memory: memory, command: path, path: path)
    }

    func testSockets() {
        let s = parseSockets("p1\nn*:3000\nTST=LISTEN\nn127.0.0.1:3000->127.0.0.1:9\nTST=ESTABLISHED\np2\nn[::1]:4000\nTST=LISTEN\nn1.1.1.1:55->2.2.2.2:443\nTST=ESTABLISHED\n")
        XCTAssertEqual(s, [1: Sockets(ports: [3000], open: [3000: [9]]), 2: Sockets(ports: [4000], open: [55: [443]])])
    }

    func testProjectNames() {
        func name(_ p: String) -> String? { projectName("/U/me" + p, home: "/U/me") }
        XCTAssertEqual(name("/code/shop"), "shop")
        XCTAssertEqual(name("/.tool/worktrees/shop/abc"), "shop")
        XCTAssertEqual(name("/code/shop/.claude/worktrees/agent-1/web"), "shop")
        for p in ["", "/.tool", "/Library/x"] { XCTAssertNil(name(p)) }
        XCTAssertNil(projectName("/", home: "/U/me"))
    }

    func testAServerAndItsHelpersAreListedOnce() {
        let sockets: [Int32: Sockets] = [5: Sockets(ports: [4000]), 7: Sockets(ports: [8080], open: [8080: [99]]), 8: Sockets(ports: [1]), 9: Sockets(ports: [2])]
        let folders: [Int32: String] = [5: "/h/shop", 7: "/h/shop", 8: "/h/shop", 9: "/h"]
        let v = servers([proc(5), proc(6, parent: 5), proc(7, parent: 6), proc(8), proc(9)], sockets: sockets, services: [8], folders: folders, home: "/h")
        XCTAssertEqual(v.map(\.pid), [5]); XCTAssertEqual(v[0].ports, [4000, 8080])
        XCTAssertEqual(v[0].pids, [5, 7]); XCTAssertTrue(v[0].connected)
    }

    func testConnectionsBetweenItsOwnPartsDontCount() {
        let sockets = [Int32(5): Sockets(ports: [4000], open: [60: [8080]]), 7: Sockets(ports: [8080], open: [8080: [60]])]
        let v = servers([proc(5), proc(7, parent: 5)], sockets: sockets, services: [], folders: [5: "/h/shop", 7: "/h/shop"], home: "/h")
        XCTAssertEqual(v.map(\.connected), [false])
    }

    func testOnlyUnusedServersAreReported() {
        func ids(age: Double, connected: Bool, idle: Double) -> [String] {
            var s = Snapshot(); s.idle = [5: idle]
            s.servers = [Server(pid: 5, name: "n", project: "p", ports: [1], age: age, connected: connected, pids: [5])]
            return evaluate(s).map(\.id)
        }
        XCTAssertEqual(ids(age: 90000, connected: false, idle: 3600), ["server-5"])
        XCTAssertEqual(ids(age: 60, connected: false, idle: 3600), [])
        XCTAssertEqual(ids(age: 90000, connected: true, idle: 3600), [])
        XCTAssertEqual(ids(age: 90000, connected: false, idle: 60), [])
    }

    func testFindsAndStopsARealServer() throws {
        let nc = Process()
        nc.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        nc.arguments = ["-l", "127.0.0.1", "48123"]
        nc.standardInput = Pipe()
        try nc.run()
        defer { if nc.isRunning { nc.terminate() } }
        Thread.sleep(forTimeInterval: 0.5)
        let found = System.servers(System.processes(), services: System.services()).first { $0.pid == nc.processIdentifier }
        // Projects outside the home folder aren't listed, so there's nothing to check there.
        guard let v = found else { throw XCTSkip("run the tests from a folder inside your home folder") }
        XCTAssertEqual(v.ports, [48123]); XCTAssertFalse(v.connected)
        XCTAssertEqual(System.stop(v).result, .stopped(1))
        nc.waitUntilExit() // Foundation notices a moment after the process has gone
        XCTAssertEqual(System.stop(v).result, .changed, "already gone")
    }

    func leaks(_ megabytes: [UInt64]) -> [Leak] {
        var t = LeakTracker(), out: [Leak] = []
        for (i, m) in megabytes.enumerated() {
            out = t.update([proc(1, memory: m << 20)], now: Date(timeIntervalSince1970: Double(i) * 1800 + 1_800_000))
        }
        return out
    }

    func testLeaksClimbWithoutComingBackDown() {
        XCTAssertEqual(leaks([600, 800, 1000, 1200, 1400, 1600]).count, 1)
        XCTAssertTrue(leaks([600, 800, 1000, 1200, 1400]).isEmpty, "too soon")
        XCTAssertTrue(leaks([600, 1600, 800, 1500, 900, 1600]).isEmpty, "rises and falls")
        XCTAssertTrue(leaks([2000, 2010, 2020, 2030, 2040, 2050]).isEmpty, "barely grows")
        XCTAssertTrue(leaks([100, 200, 300, 400, 500, 700]).isEmpty, "small")
    }

    let stats = #"{"BlockIO":"0B / 0B","CPUPerc":"0.02%","ID":"abc","MemPerc":"1%","MemUsage":"48.5MiB / 7.6GiB","Name":"db","NetIO":"1.5kB / 2MB","PIDs":"6"}"#

    func testDockerIsReadThroughTheCommand() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "docker-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        try "#!/bin/sh\n[ \"$1\" = version ] && echo 29.1.0 && exit\necho '\(stats)'\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let host = [proc(1, "/Applications/Docker.app/Contents/MacOS/com.docker.backend")]
        let d = System.docker(host, path: file.path)
        XCTAssertEqual(d, DockerState(app: "com.docker.docker", containers: [Container(id: "abc", name: "db", cpu: 0.02, memory: "48.5MiB", traffic: 2_001_500)]))
        XCTAssertNil(System.docker([], path: file.path), "Docker isn't running")
        XCTAssertNil(parseContainers("error"))
    }

    func testIdleContainers() {
        var t = DockerTracker(); let d = Date()
        func state(_ traffic: Double, _ cpu: Double = 0) -> DockerState {
            DockerState(app: "x", containers: [Container(id: "a", name: "db", cpu: cpu, memory: "1MiB", traffic: traffic)])
        }
        XCTAssertEqual(t.update(state(0), now: d).idle["a"], 0)
        XCTAssertEqual(t.update(state(1000), now: d + 10800).idle["a"], 10800)
        XCTAssertEqual(t.update(state(900_000), now: d + 10900).idle["a"], 0)
        XCTAssertEqual(t.update(state(900_000, 50), now: d + 11000).idle["a"], 0)
        XCTAssertEqual(t.update(DockerState(app: "x"), now: d + 12000).empty, 0)
        XCTAssertEqual(t.update(DockerState(app: "x"), now: d + 13000).empty, 1000)
        var s = Snapshot(); s.docker = state(0); s.idleContainers = ["a": 10800]
        XCTAssertEqual(evaluate(s).map(\.action), [.stopContainer("a")])
    }
}
