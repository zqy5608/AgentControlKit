import AgentControlGitSafety
import XCTest

final class AgentGitWorkspaceSafetyTests: XCTestCase {
    func testReadOnlyActionsDoNotRequireConfirmation() {
        let policy = AgentGitWorkspaceSafetyPolicy()

        let decision = policy.decision(for: .diff)

        XCTAssertEqual(decision.risk, .readOnly)
        XCTAssertTrue(decision.isAllowedByDefault)
        XCTAssertFalse(decision.requiresExplicitConfirmation)
    }

    func testRemoteMutationsAreBlockedByDefault() {
        let policy = AgentGitWorkspaceSafetyPolicy()

        let decision = policy.decision(for: .push)

        XCTAssertEqual(decision.risk, .remoteMutation)
        XCTAssertFalse(decision.isAllowedByDefault)
        XCTAssertTrue(decision.requiresExplicitConfirmation)
    }

    func testDestructiveActionsRequireExplicitOptIn() {
        let policy = AgentGitWorkspaceSafetyPolicy(allowsDestructiveActions: true)

        let decision = policy.decision(for: .hardResetToRemote)

        XCTAssertEqual(decision.risk, .destructive)
        XCTAssertTrue(decision.isAllowedByDefault)
        XCTAssertTrue(decision.requiresExplicitConfirmation)
    }
}
