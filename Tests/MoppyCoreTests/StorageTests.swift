import XCTest
@testable import MoppyCore

final class StorageTests: XCTestCase {
    func testPreviewIsRead() {
        let text = "# Mole\n#   /Users/*/x\n=== App caches ===\n/U/a b  # 1.96GB\n/U/c # d  # 72KB\n=== Browsers ===\n/U/e  # size unknown\n# Summary\n"
        XCTAssertEqual(parsePreview(text), [Junk(path: "/U/a b", section: "App caches", size: 1_960_000_000), Junk(path: "/U/c # d", section: "App caches", size: 72_000),
                                            Junk(path: "/U/e", section: "Browsers", size: 0)])
    }

    func testKeepFileOnlyGainsAndLosesWhatWasAsked() {
        let old = "# mine\n~/.gradle/caches/*\nFINDER_METADATA\n~/.Trash\n", trash = Mole.home + "/.Trash"
        XCTAssertEqual(Mole.edited(old, keep: ["/a"], release: [trash]), "# mine\n~/.gradle/caches/*\nFINDER_METADATA\n/a\n")
        XCTAssertEqual(Mole.edited(old, keep: [trash], release: []), old, "already there in short form")
    }

    func testMolesOwnProtectionsCanBeRead() throws {
        guard Mole.isInstalled else { throw XCTSkip("Mole isn't installed") }
        let d = try XCTUnwrap(Mole.defaults())
        XCTAssertTrue(d.contains { $0.hasSuffix("/.ollama/models/*") }); XCTAssertTrue(d.contains("FINDER_METADATA"))
    }

    func testUsage() {
        let json = #"{"entries":[{"name":"a","path":"/a","size":5,"is_dir":true,"scan_status":"complete"},{"name":"b","path":"/b","size":9,"is_dir":false,"scan_status":"partial"},{"name":"c","path":"/c","size":0}]}"#
        XCTAssertEqual(Mole.parseUsage(Data(json.utf8)), [Mole.Entry(name: "b", path: "/b", size: 9, isFolder: false, isWhole: false), Mole.Entry(name: "a", path: "/a", size: 5, isFolder: true)])
        XCTAssertNil(Mole.parseUsage(Data()))
    }

    func testOnlyIgnoredOutputInOldProjectsIsListed() throws {
        let root = FileManager.default.temporaryDirectory.path + "/moppy-out-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: root) }
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        System.run("/bin/sh", ["-c", """
        cd '\(root)' && git init -q shop && cd shop && echo node_modules > .gitignore && mkdir -p node_modules web/node_modules build
        for d in node_modules web/node_modules build; do dd if=/dev/zero of=$d/f bs=1048576 count=12 2>/dev/null; done
        git add .gitignore
        """])
        XCTAssertTrue(System.buildOutput(in: root).isEmpty, "used recently")
        XCTAssertEqual(Set(System.buildOutput(in: root, age: 0).map(\.name)), ["shop/node_modules", "shop/web/node_modules"], "build isn't ignored, so it may be yours")
    }

    func testInstallers() throws {
        let dir = FileManager.default.temporaryDirectory.path + "/moppy-inst-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: dir) }
        try FileManager.default.createDirectory(atPath: dir + "/folder.pkg", withIntermediateDirectories: true)
        for f in ["A.dmg", "b.PKG", "photo.jpg"] { try "x".write(toFile: "\(dir)/\(f)", atomically: true, encoding: .utf8) }
        XCTAssertEqual(Set(System.installers(in: [dir]).map(\.name)), ["A.dmg", "b.PKG"])
    }

    func testAJobCanBeStopped() {
        let j = Job(), began = Date()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { j.cancel() }
        _ = j.run("/bin/sleep", ["20"])
        XCTAssertLessThan(Date().timeIntervalSince(began), 5); XCTAssertEqual(j.run("/bin/echo", ["x"]).status, -1)
    }
}
