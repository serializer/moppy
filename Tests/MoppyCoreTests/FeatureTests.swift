import XCTest
@testable import MoppyCore

final class FeatureTests: XCTestCase {
    func testFindingsBelongToTheRightFeature() {
        func of(_ id: String) -> Feature { .of(Finding(id: id, title: "", detail: "", button: nil, action: .none)) }
        let expected: [String: Feature] = [
            "gradle": .builds, "helper-Nx": .builds, "many-Gradle": .builds, "broken-x": .leftovers, "crash-x": .activity, "upload": .activity, "left-x": .leftovers, "leak-x": .activity,
            "agent-1": .agents, "app-x": .apps, "server-1": .servers, "docker": .docker, "container-1": .docker, "new-1": .simulators, "sim-1": .simulators,
            "worktrees": .worktrees, "tabs": .chrome, "saver": .chrome, "chrome": .chrome, "disk": .disk, "swap": .activity, "busy-x": .activity]
        for (id, feature) in expected { XCTAssertEqual(of(id), feature, id) }
    }

    func testConnectCommandsQuoteThePath() {
        XCTAssertEqual(AgentLink.codex.command(app: "/A b/it's"), "codex mcp add moppy -- '/A b/it'\\''s' --mcp")
    }

    func testAgentLinkSurvivesAnUpgrade() {
        XCTAssertEqual(AgentLink.lasting("/opt/homebrew/Cellar/moppy/0.1.0/Moppy.app/Contents/MacOS/Moppy"), "/opt/homebrew/opt/moppy/Moppy.app/Contents/MacOS/Moppy")
        XCTAssertEqual(AgentLink.lasting("/Applications/Moppy.app/Contents/MacOS/Moppy"), "/Applications/Moppy.app/Contents/MacOS/Moppy")
    }
}
