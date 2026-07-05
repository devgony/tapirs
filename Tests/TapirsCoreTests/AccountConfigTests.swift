import XCTest
@testable import TapirsCore

final class AccountConfigTests: XCTestCase {
    func testCodexLegacyDisplayNameUsesAccountNameFormat() {
        let account = AccountConfig(
            id: "codex-a",
            provider: .codex,
            displayName: "Codex A"
        )

        XCTAssertEqual(account.editableAccountName, "A")
        XCTAssertEqual(account.displayTitle, "Codex (A)")
    }

    func testCodexAccountNameUsesProviderQualifiedDisplayTitle() {
        let account = AccountConfig(
            id: "codex-work",
            provider: .codex,
            displayName: "Work"
        )

        XCTAssertEqual(account.editableAccountName, "Work")
        XCTAssertEqual(account.displayTitle, "Codex (Work)")
    }

    func testClaudeWithoutAccountNameKeepsProviderDisplayTitle() {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude"
        )

        XCTAssertEqual(account.editableAccountName, "")
        XCTAssertEqual(account.displayTitle, "Claude")
    }

    func testDefaultAccountsAreUserManaged() {
        XCTAssertTrue(TapirsConfig.defaultAccounts().isEmpty)
    }
}
