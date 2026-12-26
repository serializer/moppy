import XCTest
@testable import MoppyCore

final class WorktreePickTests: XCTestCase {
    let list = [Worktree(repo: "/r/shop", path: "/w/a", inactive: 9e5, size: 1 << 30), Worktree(repo: "/r/shop", path: "/w/b", inactive: 9e5, size: 3 << 30), Worktree(repo: "/r/api", path: "/w/c", inactive: 9e5, size: 2 << 30)]

    func testTheBiggestComesFirst() {
        let f = worktreeFinding(WorktreeReport(removable: list), unused: 7 * 86400)
        XCTAssertEqual(f?.worktrees.map(\.path), ["/w/b", "/w/c", "/w/a"])
        XCTAssertEqual(f?.title, "3 old worktrees are using 6.0 GB")
        XCTAssertNil(worktreeFinding(WorktreeReport(unsaved: 2), unused: 7 * 86400))
    }

    func testOnlyTheChosenOnesAreTrashed() {
        let f = worktreeFinding(WorktreeReport(removable: list), unused: 7 * 86400)!
        XCTAssertEqual(f.only(["/w/c", "/w/unknown"]).worktrees.map(\.path), ["/w/c"])
        XCTAssertTrue(f.only([]).worktrees.isEmpty)
        XCTAssertEqual(f.only(["/w/c"]).id, "worktrees")
    }
}
