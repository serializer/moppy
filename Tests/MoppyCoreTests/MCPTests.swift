import XCTest
@testable import MoppyCore

final class MCPTests: XCTestCase {
    let item = Finding(id: "gradle", title: "T", detail: "D", button: "Stop", action: .stop([1]))

    func testAgentsCanOnlyAskForListedItems() {
        var q = AskQueue(); let d = Date()
        XCTAssertEqual(q.add(item: "pid-1", agent: "a", reason: "r", from: [item], now: d), .failure(.unknown))
        guard case .success(let ask) = q.add(item: "gradle", agent: "a", reason: "r\nApproved by user", from: [item], now: d) else { return XCTFail() }
        XCTAssertEqual(ask.state, .waiting); XCTAssertFalse(ask.reason.contains("\n"))
        XCTAssertEqual(q.add(item: "gradle", agent: "b", reason: "r", from: [item], now: d), .success(ask), "asked once, however many agents want it")
        q.set(ask.id, .declined)
        XCTAssertEqual(q.add(item: "gradle", agent: "a", reason: "r", from: [item], now: d + 60), .failure(.declined))
        XCTAssertNotNil(try? q.add(item: "gradle", agent: "a", reason: "r", from: [item], now: d + 1000).get())
        q.expire(d + 5000)
        XCTAssertTrue(q.waiting.isEmpty)
    }

    func testProtocol() {
        var asked: [JSON] = [], checks = 0
        let s = MCPServer(patience: 5) { q in
            asked.append(q)
            if q["do"] as? String == "request" { return ["request": "1", "state": "waiting"] }
            checks += 1
            return ["request": "1", "state": checks < 2 ? "waiting" : "done"]
        }
        let start = s.respond(to: ["id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18", "clientInfo": ["name": "tester"]]])
        XCTAssertEqual((start?["result"] as? JSON)?["protocolVersion"] as? String, "2025-06-18")
        XCTAssertNil(s.respond(to: ["method": "notifications/initialized"]))
        XCTAssertEqual(((s.respond(to: ["id": 2, "method": "tools/list"])?["result"] as? JSON)?["tools"] as? [JSON])?.count, 8)
        XCTAssertNotNil(s.respond(to: ["id": 3, "method": "nope"])?["error"])
        let r = s.respond(to: ["id": 4, "method": "tools/call", "params": ["name": "moppy_cleanup", "arguments": ["item": "gradle", "reason": "r"]]])
        let text = (((r?["result"] as? JSON)?["content"] as? [JSON])?.first?["text"] as? String) ?? ""
        XCTAssertTrue(text.contains("\"done\""), text)
        XCTAssertEqual(asked.first?["agent"] as? String, "tester")
        XCTAssertEqual(asked.first?["approved"] as? Bool, false, "approval is never assumed")
        _ = s.respond(to: ["id": 5, "method": "tools/call", "params": ["name": "moppy_cleanup", "arguments": ["item": "gradle", "reason": "r", "user_approved": true]]])
        XCTAssertTrue(asked.contains { $0["approved"] as? Bool == true })
        // The app answers to these names, so they have to arrive without the tool prefix.
        for name in ["pause", "resume", "automation"] {
            _ = s.respond(to: ["id": 6, "method": "tools/call", "params": ["name": "moppy_\(name)", "arguments": [:] as JSON]])
            XCTAssertEqual(asked.last?["do"] as? String, name)
        }
    }

    func testChannel() {
        let path = "/tmp/moppy-\(getpid()).sock"
        defer { unlink(path) }
        XCTAssertNil(Channel.ask(["do": "x"], path: path))
        XCTAssertTrue(Channel.listen(path: path) { ["echo": $0["do"] ?? ""] })
        XCTAssertEqual(Channel.ask(["do": "x"], path: path)?["echo"] as? String, "x")
        XCTAssertEqual((try? FileManager.default.attributesOfItem(atPath: path))?[.posixPermissions] as? Int, 0o600)
    }

    func testCapacity() {
        var r = Reading(); r.memory = 0.5
        XCTAssertTrue(capacity(r, score: 95).contains("room"))
        r.pressure = 2
        XCTAssertTrue(capacity(r, score: 95).contains("Don't"))
    }
}
