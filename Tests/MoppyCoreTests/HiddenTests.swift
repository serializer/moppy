import XCTest
@testable import MoppyCore

final class HiddenTests: XCTestCase {
    let id = "00000000-1111-2222-3333-444444444444"
    func proc(_ pid: Int32, _ command: String, parent: Int32 = 1, age: Double = 7200, memory: UInt64 = 1 << 30, path: String? = nil) -> Proc {
        Proc(pid: pid, parent: parent, age: age, memory: memory, command: command, path: path ?? String(command.split(separator: " ")[0]))
    }
    var sim: Proc { proc(1000, "launchd_sim /Users/me/Library/Developer/CoreSimulator/Devices/\(id)/data/x.plist", path: "launchd_sim") }

    func testASimulatorWithoutTheSimulatorApp() {
        var s = Snapshot()
        s.simulators = [Simulator(id: id, name: "iPhone")]; s.knownSimulators = [id]
        s.procs = [sim, proc(1001, "/x/CoreSimulator/News", parent: 1000)]
        let h = hidden(s)
        XCTAssertEqual(h.map(\.detail), ["2.0 GB, on for 2 hours"]); XCTAssertEqual(h[0].stop?.action, .shutDownSimulator(id))
        XCTAssertEqual(evaluate(s).map(\.id), ["sim-\(id)"])

        s.procs.append(proc(9, "/x/simulator-server ios --id \(id)"))
        XCTAssertEqual(hidden(s)[0].user, "simulator-server")
        XCTAssertTrue(evaluate(s).isEmpty, "something is connected, so the usual limit applies")

        s.procs.append(proc(10, "/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app/Contents/MacOS/Simulator"))
        XCTAssertEqual(hidden(s).count, 1, "the app is open but has no window")
        s.windows = [10]
        XCTAssertTrue(hidden(s).isEmpty)
    }

    func testHeadlessPrograms() {
        var s = Snapshot()
        s.procs = [
            proc(11, "/sdk/qemu-system-aarch64-headless -avd Pixel_10_Pro -no-window"), proc(12, "/sdk/qemu-system-aarch64 -avd Pixel_9"),
            proc(13, "/pw/chrome-headless-shell --headless"), proc(14, "/pw/chrome-headless-shell --type=renderer --headless", parent: 13),
            proc(15, "/usr/bin/soffice --headless", age: 5), proc(16, "/usr/bin/soffice --headless --convert-to pdf"),
        ]
        XCTAssertEqual(Set(hidden(s).map(\.name)), ["Pixel 10 Pro emulator", "Pixel 9 emulator", "Headless Chrome", "soffice (headless)"])
        XCTAssertEqual(hidden(s).first { $0.pid == 13 }?.pids, [13, 14])
        s.windows = [12]
        XCTAssertFalse(hidden(s).contains { $0.pid == 12 })
    }

    func testTextThatOnlyMentionsHeadless() {
        var s = Snapshot()
        s.procs = [proc(11, "/bin/zsh -c chrome --headless"), proc(12, "/x/claude run with --headless please"), proc(13, "/bin/node /x/docs-mcp --headless"),
                   proc(14, "/x/tool --headless-mode-off"), proc(15, "/usr/bin/grep --headless")]
        XCTAssertEqual(hidden(s).map(\.name), [])
    }

    func testAVirtualMachineIsOnlyReported() {
        var s = Snapshot()
        s.procs = [proc(11, "/System/x/com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/com.apple.Virtualization.VirtualMachine")]
        XCTAssertEqual(hidden(s).map(\.name), ["A virtual machine"]); XCTAssertNil(hidden(s)[0].stop)
    }

    func testStoppingARealOne() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sleep"); p.arguments = ["30"]
        try p.run(); defer { p.terminate() }
        let h = Hidden(kind: .program, name: "sleep", pid: p.processIdentifier, pids: [p.processIdentifier], memory: 0, age: 0)
        XCTAssertEqual(System.stop(h).result, .changed)
        XCTAssertTrue(p.isRunning, "it isn't headless, so it's left alone")
    }
}
