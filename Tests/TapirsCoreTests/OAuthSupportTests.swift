import XCTest
@testable import TapirsCore

final class OAuthSupportTests: XCTestCase {
    func testPKCECodeChallengeMatchesRFCExample() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"

        XCTAssertEqual(
            OAuthPKCE.codeChallenge(for: verifier),
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        )
    }

    func testBuildsCodexAuthorizationURL() throws {
        let account = AccountConfig(
            id: "codex-a",
            provider: .codex,
            displayName: "Codex A"
        )
        let service = OAuthLoginService()

        let preparation = try service.prepareLogin(
            account: account,
            redirectURI: "http://127.0.0.1:1455/auth/callback",
            state: "state-value",
            codeVerifier: "verifier-value"
        )
        let components = try XCTUnwrap(URLComponents(url: preparation.authorizationURL, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })

        XCTAssertEqual(components.scheme, "https")
        XCTAssertEqual(components.host, "auth.openai.com")
        XCTAssertEqual(components.path, "/oauth/authorize")
        XCTAssertEqual(query["response_type"], "code")
        XCTAssertEqual(query["client_id"], "app_EMoamEEZ73f0CkXaXp7hrann")
        XCTAssertEqual(query["redirect_uri"], "http://127.0.0.1:1455/auth/callback")
        XCTAssertEqual(query["state"], "state-value")
        XCTAssertEqual(query["code_challenge_method"], "S256")
        XCTAssertEqual(query["codex_cli_simplified_flow"], "true")
    }

    func testCodexDefaultOAuthUsesCodexLoginShape() throws {
        let account = AccountConfig(
            id: "codex-a",
            provider: .codex,
            displayName: "Codex A"
        )

        let oauth = try XCTUnwrap(account.resolvedDirectConfig?.oauth)

        XCTAssertEqual(oauth.authorizationURL, "https://auth.openai.com/oauth/authorize")
        XCTAssertEqual(oauth.tokenURL, "https://auth.openai.com/oauth/token")
        XCTAssertEqual(oauth.redirectHost, "localhost")
        XCTAssertEqual(oauth.redirectPath, "/auth/callback")
    }

    func testClaudeDefaultOAuthUsesManualCodeFlow() throws {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude"
        )
        let oauth = try XCTUnwrap(account.resolvedDirectConfig?.oauth)

        XCTAssertEqual(oauth.authorizationURL, "https://claude.com/cai/oauth/authorize")
        XCTAssertEqual(oauth.tokenURL, "https://claude.ai/v1/oauth/token")
        XCTAssertEqual(oauth.clientID, "9d1c250a-e61b-44d9-88ed-5944d1962f5e")
        XCTAssertEqual(oauth.redirectURI, "https://platform.claude.com/oauth/code/callback")
        XCTAssertEqual(oauth.manualCodeEntry, true)
        XCTAssertEqual(oauth.additionalAuthorizeParameters["code"], "true")
        XCTAssertTrue(oauth.scopes.contains("user:sessions:claude_code"))
    }

    func testBuildsClaudeManualCodeAuthorizationURL() throws {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude"
        )
        let oauth = try XCTUnwrap(account.resolvedDirectConfig?.oauth)
        let redirectURI = try XCTUnwrap(oauth.redirectURI)
        let service = OAuthLoginService()

        let preparation = try service.prepareLogin(
            account: account,
            redirectURI: redirectURI,
            state: "state-value",
            codeVerifier: "verifier-value"
        )
        let components = try XCTUnwrap(URLComponents(url: preparation.authorizationURL, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })

        XCTAssertEqual(components.scheme, "https")
        XCTAssertEqual(components.host, "claude.com")
        XCTAssertEqual(components.path, "/cai/oauth/authorize")
        XCTAssertEqual(query["code"], "true")
        XCTAssertEqual(query["client_id"], "9d1c250a-e61b-44d9-88ed-5944d1962f5e")
        XCTAssertEqual(query["redirect_uri"], "https://platform.claude.com/oauth/code/callback")
        XCTAssertEqual(query["scope"], "org:create_api_key user:profile user:inference user:sessions:claude_code user:mcp_servers user:file_upload")
        XCTAssertEqual(query["code_challenge_method"], "S256")
    }

    func testManualOAuthCodeParserParsesCallbackURL() {
        let code = ManualOAuthCodeParser.parse(
            "https://platform.claude.com/oauth/code/callback?code=auth-code&state=state-value",
            expectedState: "state-value"
        )

        XCTAssertEqual(code, ManualOAuthCode(code: "auth-code", state: "state-value"))
    }

    func testManualOAuthCodeParserParsesCodeAndStateText() {
        let code = ManualOAuthCodeParser.parse(
            "auth-code#state-value",
            expectedState: "state-value"
        )

        XCTAssertEqual(code, ManualOAuthCode(code: "auth-code", state: "state-value"))
    }

    func testManualOAuthCodeParserParsesStateBeforeCode() {
        let code = ManualOAuthCodeParser.parse(
            "state-value auth-code",
            expectedState: "state-value"
        )

        XCTAssertEqual(code, ManualOAuthCode(code: "auth-code", state: "state-value"))
    }

    func testTokenEndpointErrorDescriptionIncludesBody() {
        let error = OAuthLoginError.tokenEndpointHTTPStatus(400, "invalid_grant")

        XCTAssertEqual(
            error.errorDescription,
            "Token endpoint returned HTTP 400: invalid_grant"
        )
    }

    func testStaleClaudeOAuthDefaultIsReplaced() throws {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude",
            direct: DirectQuotaConfig(
                oauth: OAuthProviderConfig(
                    authorizationURL: "https://platform.claude.com/oauth/authorize",
                    tokenURL: "https://platform.claude.com/v1/oauth/token",
                    clientID: "https://claude.ai/oauth/claude-code-client-metadata"
                )
            )
        )
        let oauth = try XCTUnwrap(account.resolvedDirectConfig?.oauth)

        XCTAssertEqual(oauth.authorizationURL, "https://claude.com/cai/oauth/authorize")
        XCTAssertEqual(oauth.tokenURL, "https://claude.ai/v1/oauth/token")
        XCTAssertEqual(oauth.clientID, "9d1c250a-e61b-44d9-88ed-5944d1962f5e")
    }

    func testParsesTokenResponse() throws {
        let data = """
        {
          "access_token": "access",
          "refresh_token": "refresh",
          "id_token": "id",
          "token_type": "Bearer",
          "expires_in": 3600,
          "account_id": "account-123"
        }
        """.data(using: .utf8)!
        let now = Date(timeIntervalSince1970: 100)

        let token = try OAuthTokenParser.parse(data: data, now: now)

        XCTAssertEqual(token.accessToken, "access")
        XCTAssertEqual(token.refreshToken, "refresh")
        XCTAssertEqual(token.idToken, "id")
        XCTAssertEqual(token.tokenType, "Bearer")
        XCTAssertEqual(token.expiresAt, Date(timeIntervalSince1970: 3700))
        XCTAssertEqual(token.accountID, "account-123")
    }

    func testCallbackServerStartsWithLoopbackRedirectURI() throws {
        let server = OAuthCallbackServer()

        let redirectURI = try server.start(path: "/auth/callback")
        server.cancel()

        XCTAssertTrue(redirectURI.hasPrefix("http://127.0.0.1:"))
        XCTAssertTrue(redirectURI.hasSuffix("/auth/callback"))
    }
}
