import XCTest
@testable import TapirsCore

final class AuthenticatedQuotaProviderTests: XCTestCase {
    func testExpiredTokenStopsAfterRefreshFailure() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let authURL = directory.appendingPathComponent("claude-auth.json")

        let json = """
        {
          "accessToken": "expired-access-token",
          "refreshToken": "refresh-token",
          "expiresAt": "2026-07-04T20:33:17Z"
        }
        """
        try XCTUnwrap(json.data(using: .utf8)).write(to: authURL)

        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude",
            direct: DirectQuotaConfig(authPath: authURL.path)
        )
        let provider = AuthenticatedQuotaProvider(
            credentialResolver: DirectCredentialResolver(
                environment: [:],
                keychainReader: EmptyAuthenticatedProviderKeychainReader()
            ),
            oauthService: FailingOAuthTokenRefresher()
        )

        let quota = await provider.quota(
            for: account,
            now: Date(timeIntervalSince1970: 1_783_212_369)
        )

        XCTAssertEqual(
            quota.errorMessage,
            "OAuth refresh failed: Token endpoint returned HTTP 429: Rate limited. Please try again later."
        )
        XCTAssertTrue(quota.windows.allSatisfy { $0.remainingPercent == nil })
    }
}

private struct FailingOAuthTokenRefresher: OAuthTokenRefreshing {
    func refreshToken(
        account: AccountConfig,
        refreshToken: String,
        now: Date
    ) async throws -> OAuthTokenResponse {
        throw OAuthLoginError.tokenEndpointHTTPStatus(429, "Rate limited. Please try again later.")
    }

    func saveToken(
        _ token: OAuthTokenResponse,
        preserving credentials: DirectCredentials,
        for account: AccountConfig,
        now: Date
    ) throws {}
}

private struct EmptyAuthenticatedProviderKeychainReader: KeychainCredentialReading {
    func password(service: String, account: String?) -> String? {
        nil
    }
}
