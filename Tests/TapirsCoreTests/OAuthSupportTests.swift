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
