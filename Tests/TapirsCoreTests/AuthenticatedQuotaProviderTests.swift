import XCTest
@testable import TapirsCore

final class AuthenticatedQuotaProviderTests: XCTestCase {
    private let expiredNow = Date(timeIntervalSince1970: 1_783_212_369)

    func testExpiredTokenStopsAfterRefreshFailure() async throws {
        let authURL = try makeAuthFile(accessToken: "expired-access-token")
        let account = makeAccount(provider: .claude, authURL: authURL)
        let provider = makeProvider(oauthService: FailingOAuthTokenRefresher())

        let quota = await provider.quota(for: account, now: expiredNow)

        XCTAssertEqual(
            quota.errorMessage,
            "OAuth refresh failed: Token endpoint returned HTTP 429: Rate limited. Please try again later."
        )
        XCTAssertTrue(quota.windows.allSatisfy { $0.remainingPercent == nil })
    }

    func testRejectedRefreshTokenAsksForReconnect() async throws {
        let authURL = try makeAuthFile(accessToken: "expired-access-token")
        let account = makeAccount(provider: .claude, authURL: authURL)
        let provider = makeProvider(oauthService: RejectingOAuthTokenRefresher())

        let quota = await provider.quota(for: account, now: expiredNow)

        XCTAssertEqual(quota.errorMessage, "Sign-in expired; reconnect in Settings")
        XCTAssertTrue(quota.windows.allSatisfy { $0.remainingPercent == nil })
    }

    func testUnsavedRefreshStillUsesTheRefreshedAccessToken() async throws {
        let authURL = try makeAuthFile(accessToken: nil)
        let account = makeAccount(provider: .mock, authURL: authURL)
        let provider = makeProvider(oauthService: UnwritableOAuthTokenRefresher())

        let quota = await provider.quota(for: account, now: expiredNow)

        XCTAssertEqual(quota.errorMessage, "Quota endpoint is not configured")
    }

    func testUnsavedRefreshWarnsWhileKeepingQuotaWindows() async throws {
        URLProtocol.registerClass(StubQuotaURLProtocol.self)
        defer { URLProtocol.unregisterClass(StubQuotaURLProtocol.self) }

        let authURL = try makeAuthFile(accessToken: "expired-access-token")
        let account = AccountConfig(
            id: "codex-a",
            provider: .codex,
            displayName: "Codex A",
            direct: DirectQuotaConfig(authPath: authURL.path, baseURL: "https://quota.test")
        )
        let provider = makeProvider(oauthService: UnwritableOAuthTokenRefresher())

        let quota = await provider.quota(for: account, now: expiredNow)

        XCTAssertEqual(quota.errorMessage, "Credentials could not be saved; reconnect in Settings")
        XCTAssertEqual(quota.windows.first { $0.kind == .fiveHour }?.remainingPercent, 82)
        XCTAssertEqual(quota.windows.first { $0.kind == .weekly }?.remainingPercent, 31)
    }

    func testReconnectDuringFailedRefreshReplacesTheStaleFailure() async throws {
        let authURL = try makeAuthFile(accessToken: "expired-access-token")
        let account = makeAccount(provider: .mock, authURL: authURL)
        let provider = makeProvider(
            oauthService: ReconnectingOAuthTokenRefresher(authURL: authURL, succeeds: false)
        )

        let quota = await provider.quota(for: account, now: expiredNow)

        XCTAssertEqual(quota.errorMessage, "Quota endpoint is not configured")
    }

    func testReconnectDuringRefreshIsNotOverwritten() async throws {
        let authURL = try makeAuthFile(accessToken: "expired-access-token")
        let account = makeAccount(provider: .mock, authURL: authURL)
        let provider = makeProvider(
            oauthService: ReconnectingOAuthTokenRefresher(authURL: authURL, succeeds: true)
        )

        let quota = await provider.quota(for: account, now: expiredNow)
        let stored = try JSONSerialization.jsonObject(with: Data(contentsOf: authURL)) as? [String: String]

        XCTAssertEqual(quota.errorMessage, "Quota endpoint is not configured")
        XCTAssertEqual(stored?["refreshToken"], "reconnected-refresh-token")
    }

    func testConcurrentRefreshesShareOneTokenRequest() async throws {
        let authURL = try makeAuthFile(accessToken: "expired-access-token")
        let account = makeAccount(provider: .mock, authURL: authURL)
        let coordinator = OAuthRefreshCoordinator()
        let recorder = RefreshCallRecorder()
        let entered = AsyncSignal()
        let release = AsyncSignal()
        let provider = makeProvider(
            oauthService: GatedOAuthTokenRefresher(
                recorder: recorder,
                entered: entered,
                release: release
            ),
            refreshCoordinator: coordinator
        )

        async let first = provider.quota(for: account, now: expiredNow)
        await entered.wait()
        async let second = provider.quota(for: account, now: expiredNow)

        let joined = await waitUntil { await coordinator.coalescedRefreshCount == 1 }
        await release.signal()
        _ = await (first, second)

        let refreshCount = await recorder.count
        XCTAssertTrue(joined)
        XCTAssertEqual(refreshCount, 1)
    }

    func testRefreshFailureMapsInvalidGrantToRejectedRefreshToken() throws {
        let body = #"{"error": "invalid_grant", "error_description": "Refresh token expired"}"#
        let data = try XCTUnwrap(body.data(using: .utf8))

        let error = OAuthLoginService.refreshFailure(status: 400, data: data)

        guard case let .refreshTokenRejected(message) = error else {
            return XCTFail("Expected refreshTokenRejected but got \(error)")
        }

        XCTAssertEqual(message, "Refresh token expired")
    }

    func testRefreshFailureKeepsHTTPStatusForOtherErrors() throws {
        let body = #"{"type": "error", "error": {"type": "rate_limit_error", "message": "Too many requests"}}"#
        let data = try XCTUnwrap(body.data(using: .utf8))

        let error = OAuthLoginService.refreshFailure(status: 429, data: data)

        guard case let .tokenEndpointHTTPStatus(status, message) = error else {
            return XCTFail("Expected tokenEndpointHTTPStatus but got \(error)")
        }

        XCTAssertEqual(status, 429)
        XCTAssertEqual(message, "Too many requests")
    }

    private func makeAuthFile(accessToken: String?) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let authURL = directory.appendingPathComponent("auth.json")

        try writeAuthFile(
            at: authURL,
            accessToken: accessToken,
            refreshToken: "refresh-token",
            expiresAt: "2026-07-04T20:33:17Z"
        )

        return authURL
    }

    private func makeAccount(provider: QuotaProviderKind, authURL: URL) -> AccountConfig {
        AccountConfig(
            id: "claude",
            provider: provider,
            displayName: "Claude",
            direct: DirectQuotaConfig(authPath: authURL.path)
        )
    }

    private func makeProvider(
        oauthService: any OAuthTokenRefreshing,
        refreshCoordinator: OAuthRefreshCoordinator = OAuthRefreshCoordinator()
    ) -> AuthenticatedQuotaProvider {
        AuthenticatedQuotaProvider(
            credentialResolver: DirectCredentialResolver(
                environment: [:],
                keychainReader: EmptyAuthenticatedProviderKeychainReader()
            ),
            oauthService: oauthService,
            refreshCoordinator: refreshCoordinator
        )
    }
}

private func writeAuthFile(
    at url: URL,
    accessToken: String?,
    refreshToken: String,
    expiresAt: String
) throws {
    var fields = ["refreshToken": refreshToken, "expiresAt": expiresAt]

    if let accessToken {
        fields["accessToken"] = accessToken
    }

    try JSONSerialization.data(withJSONObject: fields).write(to: url)
}

private func refreshedToken(now: Date) -> OAuthTokenResponse {
    OAuthTokenResponse(
        accessToken: "refreshed-access-token",
        refreshToken: "rotated-refresh-token",
        expiresAt: now.addingTimeInterval(3_600)
    )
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

private struct RejectingOAuthTokenRefresher: OAuthTokenRefreshing {
    func refreshToken(
        account: AccountConfig,
        refreshToken: String,
        now: Date
    ) async throws -> OAuthTokenResponse {
        throw OAuthLoginError.refreshTokenRejected("Refresh token expired")
    }

    func saveToken(
        _ token: OAuthTokenResponse,
        preserving credentials: DirectCredentials,
        for account: AccountConfig,
        now: Date
    ) throws {}
}

private struct UnwritableOAuthTokenRefresher: OAuthTokenRefreshing {
    func refreshToken(
        account: AccountConfig,
        refreshToken: String,
        now: Date
    ) async throws -> OAuthTokenResponse {
        refreshedToken(now: now)
    }

    func saveToken(
        _ token: OAuthTokenResponse,
        preserving credentials: DirectCredentials,
        for account: AccountConfig,
        now: Date
    ) throws {
        throw OAuthLoginError.couldNotWriteToken
    }
}

private struct ReconnectingOAuthTokenRefresher: OAuthTokenRefreshing {
    let authURL: URL
    let succeeds: Bool

    func refreshToken(
        account: AccountConfig,
        refreshToken: String,
        now: Date
    ) async throws -> OAuthTokenResponse {
        try writeAuthFile(
            at: authURL,
            accessToken: "reconnected-access-token",
            refreshToken: "reconnected-refresh-token",
            expiresAt: "2099-01-01T00:00:00Z"
        )

        guard succeeds else {
            throw OAuthLoginError.refreshTokenRejected("Refresh token expired")
        }

        return refreshedToken(now: now)
    }

    func saveToken(
        _ token: OAuthTokenResponse,
        preserving credentials: DirectCredentials,
        for account: AccountConfig,
        now: Date
    ) throws {
        throw OAuthLoginError.couldNotWriteToken
    }
}

private struct GatedOAuthTokenRefresher: OAuthTokenRefreshing {
    let recorder: RefreshCallRecorder
    let entered: AsyncSignal
    let release: AsyncSignal

    func refreshToken(
        account: AccountConfig,
        refreshToken: String,
        now: Date
    ) async throws -> OAuthTokenResponse {
        await recorder.record()
        await entered.signal()
        await release.wait()
        return refreshedToken(now: now)
    }

    func saveToken(
        _ token: OAuthTokenResponse,
        preserving credentials: DirectCredentials,
        for account: AccountConfig,
        now: Date
    ) throws {}
}

private actor RefreshCallRecorder {
    private(set) var count = 0

    func record() {
        count += 1
    }
}

private final class StubQuotaURLProtocol: URLProtocol {
    private static let body = """
    {
      "rateLimits": [
        {
          "limitId": "session",
          "usedPercent": 18,
          "windowDurationMins": 300,
          "resetsAt": "2026-07-04T20:05:00Z"
        },
        {
          "limitId": "weekly",
          "usedPercent": 69,
          "windowDurationMins": 10080,
          "resetsAt": "2026-07-10T00:00:00Z"
        }
      ]
    }
    """

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "quota.test"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: 200,
                  httpVersion: "HTTP/1.1",
                  headerFields: ["Content-Type": "application/json"]
              ),
              let data = Self.body.data(using: .utf8) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private struct EmptyAuthenticatedProviderKeychainReader: KeychainCredentialReading {
    func password(service: String, account: String?) -> String? {
        nil
    }
}
