import XCTest
@testable import TapirsCore

final class DirectCredentialResolverTests: XCTestCase {
    func testReadsCodexAuthJSONFields() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let authURL = directory.appendingPathComponent("auth.json")

        let json = """
        {
          "tokens": {
            "access_token": "codex-access-token",
            "account_id": "account-123"
          }
        }
        """
        try json.data(using: .utf8)?.write(to: authURL)

        let account = AccountConfig(
            id: "codex-a",
            provider: .codex,
            displayName: "Codex A",
            direct: DirectQuotaConfig.codexDefault(authPaths: [authURL.path])
        )
        let resolver = DirectCredentialResolver(environment: [:], keychainReader: EmptyKeychainReader())

        let credentials = resolver.credentials(
            for: account,
            config: account.direct ?? DirectQuotaConfig.codexDefault(authPaths: [])
        )

        XCTAssertEqual(credentials.accessToken, "codex-access-token")
        XCTAssertEqual(credentials.accountID, "account-123")
        XCTAssertNil(credentials.resolutionError)
    }

    func testEnvironmentTokenWinsForClaude() {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude",
            direct: .claudeDefault
        )
        let resolver = DirectCredentialResolver(
            environment: ["CLAUDE_CODE_OAUTH_TOKEN": "env-token"],
            keychainReader: EmptyKeychainReader()
        )

        let credentials = resolver.credentials(
            for: account,
            config: account.direct ?? .claudeDefault
        )

        XCTAssertEqual(credentials.accessToken, "env-token")
    }

    func testBearerPrefixIsRemovedFromEnvironmentToken() {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude",
            direct: .claudeDefault
        )
        let resolver = DirectCredentialResolver(
            environment: ["CLAUDE_CODE_OAUTH_TOKEN": "Bearer env-token"],
            keychainReader: EmptyKeychainReader()
        )

        let credentials = resolver.credentials(
            for: account,
            config: account.direct ?? .claudeDefault
        )

        XCTAssertEqual(credentials.accessToken, "env-token")
    }
}

private struct EmptyKeychainReader: KeychainCredentialReading {
    func password(service: String, account: String?) -> String? {
        nil
    }
}
