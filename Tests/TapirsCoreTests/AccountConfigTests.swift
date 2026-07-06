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

    func testLegacyCodexADefaultUsesTapirsAuthOnly() throws {
        let account = AccountConfig(
            id: "codex-a",
            provider: .codex,
            displayName: "A"
        )

        let direct = try XCTUnwrap(account.resolvedDirectConfig)

        XCTAssertEqual(
            direct.authPaths,
            [
                "~/Library/Application Support/Tapirs/codex-a-auth.json"
            ]
        )
        XCTAssertEqual(
            direct.primaryWritableAuthPath,
            "~/Library/Application Support/Tapirs/codex-a-auth.json"
        )
    }

    func testLegacyCodexBDefaultUsesTapirsAuthOnly() throws {
        let account = AccountConfig(
            id: "codex-b",
            provider: .codex,
            displayName: "B"
        )

        let direct = try XCTUnwrap(account.resolvedDirectConfig)

        XCTAssertEqual(
            direct.authPaths,
            [
                "~/Library/Application Support/Tapirs/codex-b-auth.json"
            ]
        )
        XCTAssertEqual(
            direct.primaryWritableAuthPath,
            "~/Library/Application Support/Tapirs/codex-b-auth.json"
        )
    }

    func testCodexCLIAuthPathIsReadOnlyForOAuthWrites() {
        let direct = DirectQuotaConfig(authPaths: ["~/.codex/auth.json"])

        XCTAssertNil(direct.primaryWritableAuthPath)
    }
}
