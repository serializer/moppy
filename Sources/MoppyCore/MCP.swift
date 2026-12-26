import Darwin
import Foundation

public typealias JSON = [String: Any]

func encode(_ j: JSON) -> Data { ((try? JSONSerialization.data(withJSONObject: j, options: [.sortedKeys])) ?? Data("{}".utf8)) + Data("\n".utf8) }

/// One question and one answer per connection, over a socket only this user can open.
public enum Channel {
    public static var path: String {
        FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Application Support/Moppy/moppy.sock"
    }

    private static func withAddress<T>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T? {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: path.utf8) }
        return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }

    private static func prepare(_ fd: Int32) {
        var on: Int32 = 1, wait = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
    }

    private static func readLine(_ fd: Int32) -> JSON? {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while data.count < 1 << 20, data.last != 10 {
            let n = read(fd, &buffer, buffer.count)
            guard n > 0 else { break }
            data.append(contentsOf: buffer[..<n])
        }
        return try? JSONSerialization.jsonObject(with: data) as? JSON
    }

    private static func send(_ fd: Int32, _ j: JSON) {
        let data = encode(j)
        data.withUnsafeBytes { raw in
            var at = 0
            while at < raw.count { let n = write(fd, raw.baseAddress! + at, raw.count - at); if n <= 0 { return }; at += n }
        }
    }

    public static func ask(_ question: JSON, path: String = Channel.path) -> JSON? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        prepare(fd)
        guard withAddress(path, { connect(fd, $0, $1) }) == 0 else { return nil }
        send(fd, question)
        return readLine(fd)
    }

    /// Answers questions on a background thread until the app quits.
    @discardableResult
    public static func listen(path: String = Channel.path, _ answer: @escaping (JSON) -> JSON) -> Bool {
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0, withAddress(path, { bind(fd, $0, $1) }) == 0, chmod(path, 0o600) == 0, Darwin.listen(fd, 8) == 0 else { return false }
        Thread.detachNewThread {
            while true {
                let c = accept(fd, nil, nil)
                guard c >= 0 else { if errno == EINTR || errno == ECONNABORTED { continue }; return }
                prepare(c)
                var user = uid_t(), group = gid_t()
                if getpeereid(c, &user, &group) == 0, user == getuid(), let q = readLine(c) { send(c, answer(q)) }
                close(c)
            }
        }
        return true
    }
}

/// The Model Context Protocol over standard input and output. It holds no power itself: every call goes to the running app.
public final class MCPServer {
    private let app: (JSON) -> JSON?
    private let patience: TimeInterval
    private var client = "An agent"

    public init(patience: TimeInterval = 45, app: @escaping (JSON) -> JSON?) { self.patience = patience; self.app = app }

    private static func ruleSchema(approval: Bool) -> JSON {
        var properties: JSON = [
            "name": ["type": "string", "description": "The tool's name, up to 40 characters."],
            "note": ["type": "string", "description": "One plain sentence for the user: what stays running and why it's safe to stop. Up to 200 characters."],
            "program": ["type": "string", "description": "The executable's exact name, without its folder. Needed unless contains is specific enough."],
            "contains": ["type": "array", "items": ["type": "string"], "description": "Text that must all appear in the full command. Required for general runtimes such as node, python or java."],
            "source": ["type": "string", "description": "An https link to documentation that supports the note."],
        ]
        if approval { properties["user_approved"] = ["type": "boolean", "description": "True only if the user has said yes to this rule in this conversation."] }
        return ["type": "object", "required": approval ? ["name", "note", "user_approved"] : ["name", "note"], "properties": properties]
    }

    static let tools: [JSON] = [
        ["name": "moppy_status",
         "description": "Check how strained this Mac is before starting subagents, builds, simulators or servers. Returns a health score, live memory, CPU, GPU and network use, advice on whether there's room for more work, and a list of idle things that could be cleaned up, each with an id.",
         "inputSchema": ["type": "object", "properties": JSON()] as JSON,
         "annotations": ["readOnlyHint": true]],
        ["name": "moppy_cleanup",
         "description": "Clean up one item from moppy_status. The user must approve each item first. Ask them in this conversation, naming the item and its warning, and set user_approved to true only after they say yes to that item. An earlier general instruction or your own judgement isn't approval. If you can't ask them here, set it to false: a prompt then appears in Moppy on the Mac, and this waits up to 45 seconds. If the result is 'waiting', carry on and call moppy_check_request later. If they decline, leave the item running and don't use kill or similar commands instead.",
         "inputSchema": ["type": "object", "required": ["item", "reason", "user_approved"], "properties": [
            "item": ["type": "string", "description": "An item id from moppy_status."],
            "reason": ["type": "string", "description": "One short sentence: why freeing this helps now."],
            "user_approved": ["type": "boolean", "description": "True only if the user has said yes to this item in this conversation."],
         ] as JSON] as JSON,
         "annotations": ["readOnlyHint": false, "destructiveHint": true]],
        ["name": "moppy_preview_rule",
         "description": "Test a rule before suggesting it. A rule teaches Moppy to recognise one developer tool's background helper, so it can offer to stop it after 2 idle hours. Returns any problem with the rule, and what it matches now. First check how the helper appears in `ps`, and read the tool's documentation to confirm that it's safe to stop and starts again when needed.",
         "inputSchema": ruleSchema(approval: false), "annotations": ["readOnlyHint": true]],
        ["name": "moppy_add_rule",
         "description": "Add a rule to Moppy. Preview it first, then tell the user what it matches and what stopping it means. Set user_approved to true only after they say yes to this rule in this conversation. Otherwise the rule opens in Moppy for them to review.",
         "inputSchema": ruleSchema(approval: true), "annotations": ["readOnlyHint": false, "destructiveHint": false]],
        ["name": "moppy_pause",
         "description": "Stop a server, simulator or container for now and start it again later, for example to free memory for a build. Use an item id from moppy_status. The same approval rules as moppy_cleanup apply. Call moppy_resume to see its id and to start it again. Pauses last only while Moppy is open.",
         "inputSchema": ["type": "object", "required": ["item", "user_approved"], "properties": [
            "item": ["type": "string", "description": "An item id from moppy_status."],
            "minutes": ["type": "integer", "description": "Start it again after this many minutes, up to 1440. Leave out to wait for moppy_resume."],
            "user_approved": ["type": "boolean", "description": "True only if the user has said yes to pausing this item in this conversation."]] as JSON] as JSON,
         "annotations": ["readOnlyHint": false, "destructiveHint": true]],
        ["name": "moppy_resume",
         "description": "Start something that moppy_pause stopped. Leave out id to list what's paused.",
         "inputSchema": ["type": "object", "properties": ["id": ["type": "string", "description": "The id from moppy_pause."]] as JSON] as JSON,
         "annotations": ["readOnlyHint": false, "destructiveHint": false]],
        ["name": "moppy_automation",
         "description": "List, create or remove cleanups that repeat by themselves. They only stop idle things that can be started again. For one piece of work, set expires_hours so the automation ends with it. Before creating one, tell the user when it runs, what it cleans up, and whether it asks first. You can remove only automations you created.",
         "inputSchema": ["type": "object", "required": ["action"], "properties": [
            "action": ["type": "string", "enum": ["list", "create", "remove"]],
            "name": ["type": "string", "description": "Up to 40 characters."],
            "when": ["type": "string", "enum": ["idle", "daily", "session_ends", "strained"], "description": "idle: once something has been idle for `hours`. daily: at `time`. session_ends: after the agent session that started it ends. strained: when the health score is below 60."],
            "hours": ["type": "integer", "description": "For idle, from 1 to 168."],
            "time": ["type": "string", "description": "For daily, 24-hour local time such as 19:00."],
            "what": ["type": "array", "items": ["type": "string", "enum": Automation.allowed.map(\.rawValue)]],
            "mode": ["type": "string", "enum": ["ask", "auto"], "description": "ask shows a prompt in Moppy each time. auto acts without asking. Use ask unless the user wants otherwise."],
            "expires_hours": ["type": "integer", "description": "End the automation after this many hours."],
            "user_approved": ["type": "boolean", "description": "For create: true only if the user has said yes to this automation in this conversation."]] as JSON] as JSON,
         "annotations": ["readOnlyHint": false, "destructiveHint": false]],
        ["name": "moppy_check_request",
         "description": "See whether the user has answered an earlier cleanup request.",
         "inputSchema": ["type": "object", "required": ["request"], "properties": [
            "request": ["type": "string", "description": "The request id from moppy_cleanup."]] as JSON] as JSON,
         "annotations": ["readOnlyHint": true]],
    ]

    /// Returns the reply to one message, or nil for notifications.
    public func respond(to m: JSON) -> JSON? {
        guard let id = m["id"], let method = m["method"] as? String else { return nil }
        let p = m["params"] as? JSON ?? [:]
        func result(_ r: JSON) -> JSON { ["jsonrpc": "2.0", "id": id, "result": r] }
        switch method {
        case "initialize":
            if let c = p["clientInfo"] as? JSON, let name = (c["title"] ?? c["name"]) as? String, !name.isEmpty { client = name }
            return result(["protocolVersion": p["protocolVersion"] as? String ?? "2025-06-18", "capabilities": ["tools": JSON()],
                           "serverInfo": ["name": "moppy", "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"],
                           "instructions": "Call moppy_status before starting several subagents or heavy builds. If memory is tight, suggest a cleanup to the user, and call moppy_cleanup once they approve."])
        case "ping": return result([:])
        case "tools/list": return result(["tools": Self.tools])
        case "tools/call":
            let (text, failed) = call(p["name"] as? String ?? "", p["arguments"] as? JSON ?? [:])
            return result(["content": [["type": "text", "text": text]], "isError": failed])
        default: return ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found"]]
        }
    }

    private func call(_ tool: String, _ a: JSON) -> (String, Bool) {
        var question: JSON
        switch tool {
        case "moppy_status": question = ["do": "status"]
        case "moppy_cleanup":
            guard let item = a["item"] as? String, let reason = a["reason"] as? String else { return ("Both item and reason are needed.", true) }
            question = ["do": "request", "item": item, "reason": reason, "agent": client,
                        "approved": a["user_approved"] as? Bool ?? false]
        case "moppy_check_request":
            guard let id = a["request"] as? String else { return ("request is needed.", true) }
            question = ["do": "check", "request": id]
        case "moppy_pause", "moppy_resume", "moppy_automation":
            question = a.merging(["do": String(tool.dropFirst("moppy_".count)), "agent": client, "approved": a["user_approved"] as? Bool ?? false]) { $1 }
        case "moppy_preview_rule", "moppy_add_rule":
            question = ["do": tool == "moppy_add_rule" ? "add_rule" : "preview_rule", "name": a["name"] as? String ?? "", "note": a["note"] as? String ?? "",
                        "program": a["program"] as? String ?? "", "contains": a["contains"] as? [String] ?? [], "source": a["source"] as? String ?? "",
                        "approved": a["user_approved"] as? Bool ?? false]
        default: return ("There is no tool with that name.", true)
        }
        question["caller"] = Int(getppid())
        guard var answer = app(question) else { return ("Moppy isn't running. Ask the user to open it.", true) }
        let end = Date().addingTimeInterval(patience)
        while tool == "moppy_cleanup", ["waiting", "running"].contains(answer["state"] as? String ?? ""),
              let id = answer["request"] as? String, Date() < end {
            Thread.sleep(forTimeInterval: 0.5)
            guard let next = app(["do": "check", "request": id]) else { return ("Moppy quit before the user answered.", true) }
            answer = next
        }
        let text = (try? JSONSerialization.data(withJSONObject: answer, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        return (text, answer["error"] != nil)
    }

    public func run() {
        while let line = Swift.readLine() {
            guard let m = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? JSON, let reply = respond(to: m) else { continue }
            FileHandle.standardOutput.write(encode(reply))
        }
    }
}
