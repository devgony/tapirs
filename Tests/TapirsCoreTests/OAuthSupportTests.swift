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
            redirectURI: "http://localhost:1455/auth/callback",
            state: "state-value",
            codeVerifier: "verifier-value"
        )
        let components = try XCTUnwrap(URLComponents(url: preparation.authorizationURL, resolvingAgainstBaseURL: false))
        let authorizationURL = preparation.authorizationURL.absoluteString
        let queryNames = (components.queryItems ?? []).map(\.name)
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item in
            item.value.map { (item.name, $0) }
        })

        XCTAssertEqual(queryNames, [
            "response_type",
            "client_id",
            "redirect_uri",
            "scope",
            "code_challenge",
            "code_challenge_method",
            "id_token_add_organizations",
            "codex_cli_simplified_flow",
            "state",
            "originator"
        ])
        XCTAssertEqual(components.scheme, "https")
        XCTAssertEqual(components.host, "auth.openai.com")
        XCTAssertEqual(components.path, "/oauth/authorize")
        XCTAssertEqual(query["response_type"], "code")
        XCTAssertEqual(query["client_id"], "app_EMoamEEZ73f0CkXaXp7hrann")
        XCTAssertEqual(query["redirect_uri"], "http://localhost:1455/auth/callback")
        XCTAssertEqual(query["state"], "state-value")
        XCTAssertEqual(query["code_challenge_method"], "S256")
        XCTAssertEqual(query["codex_cli_simplified_flow"], "true")
        XCTAssertEqual(query["originator"], "Codex Desktop")
        XCTAssertTrue(authorizationURL.contains("redirect_uri=http%3A%2F%2Flocalhost%3A1455%2Fauth%2Fcallback"))
        XCTAssertFalse(authorizationURL.contains("redirect_uri=http://localhost:1455/auth/callback"))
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
        XCTAssertEqual(oauth.redirectPort, 1455)
        XCTAssertEqual(oauth.redirectPath, "/auth/callback")
    }

    func testExistingCodexOAuthConfigInheritsRedirectPort() throws {
        let account = AccountConfig(
            id: "codex-a",
            provider: .codex,
            displayName: "Codex A",
            direct: DirectQuotaConfig(
                oauth: OAuthProviderConfig(
                    authorizationURL: "https://auth.openai.com/oauth/authorize",
                    tokenURL: "https://auth.openai.com/oauth/token",
                    clientID: "app_EMoamEEZ73f0CkXaXp7hrann",
                    scopes: [
                        "openid",
                        "profile",
                        "email",
                        "offline_access",
                        "api.connectors.read",
                        "api.connectors.invoke"
                    ],
                    redirectHost: "localhost",
                    redirectPath: "/auth/callback",
                    additionalAuthorizeParameters: [
                        "id_token_add_organizations": "true",
                        "codex_cli_simplified_flow": "true",
                        "originator": "Codex Desktop"
                    ]
                )
            )
        )

        let oauth = try XCTUnwrap(account.resolvedDirectConfig?.oauth)

        XCTAssertEqual(oauth.redirectPort, 1455)
    }

    func testClaudeDefaultOAuthUsesManualCodeFlow() throws {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude"
        )
        let oauth = try XCTUnwrap(account.resolvedDirectConfig?.oauth)

        XCTAssertEqual(oauth.authorizationURL, "https://claude.com/cai/oauth/authorize")
        XCTAssertEqual(oauth.tokenURL, "https://platform.claude.com/v1/oauth/token")
        XCTAssertEqual(oauth.clientID, "9d1c250a-e61b-44d9-88ed-5944d1962f5e")
        XCTAssertEqual(oauth.redirectURI, "https://platform.claude.com/oauth/code/callback")
        XCTAssertEqual(oauth.manualCodeEntry, true)
        XCTAssertEqual(oauth.tokenRequestFormat, .json)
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
        XCTAssertTrue(preparation.authorizationURL.absoluteString.contains("redirect_uri=https%3A%2F%2Fplatform.claude.com%2Foauth%2Fcode%2Fcallback"))
    }

    func testBuildsClaudeTokenExchangeRequestAsJSON() throws {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude"
        )
        let service = OAuthLoginService()

        let request = try service.makeExchangeCodeRequest(
            account: account,
            code: "auth-code",
            redirectURI: "https://platform.claude.com/oauth/code/callback",
            codeVerifier: "verifier-value",
            state: "state-value"
        )
        let body = try XCTUnwrap(request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])

        XCTAssertEqual(request.url?.absoluteString, "https://platform.claude.com/v1/oauth/token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(object["grant_type"], "authorization_code")
        XCTAssertEqual(object["code"], "auth-code")
        XCTAssertEqual(object["redirect_uri"], "https://platform.claude.com/oauth/code/callback")
        XCTAssertEqual(object["client_id"], "9d1c250a-e61b-44d9-88ed-5944d1962f5e")
        XCTAssertEqual(object["code_verifier"], "verifier-value")
        XCTAssertEqual(object["state"], "state-value")
    }

    func testBuildsCodexTokenExchangeRequestAsForm() throws {
        let account = AccountConfig(
            id: "codex-a",
            provider: .codex,
            displayName: "Codex A"
        )
        let service = OAuthLoginService()

        let request = try service.makeExchangeCodeRequest(
            account: account,
            code: "auth-code",
            redirectURI: "http://localhost:1455/auth/callback",
            codeVerifier: "verifier-value",
            state: "state-value"
        )
        let body = String(data: try XCTUnwrap(request.httpBody), encoding: .utf8)

        XCTAssertEqual(request.url?.absoluteString, "https://auth.openai.com/oauth/token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        XCTAssertTrue(body?.contains("grant_type=authorization_code") == true)
        XCTAssertTrue(body?.contains("code=auth-code") == true)
        XCTAssertTrue(body?.contains("code_verifier=verifier-value") == true)
        XCTAssertTrue(body?.contains("redirect_uri=http%3A%2F%2Flocalhost%3A1455%2Fauth%2Fcallback") == true)
        XCTAssertTrue(body?.contains("state=state-value") == false)
    }

    func testBuildsClaudeRefreshRequestAsJSON() throws {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude"
        )
        let service = OAuthLoginService()

        let request = try service.makeRefreshTokenRequest(
            account: account,
            refreshToken: "refresh-value"
        )
        let body = try XCTUnwrap(request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: String])

        XCTAssertEqual(request.url?.absoluteString, "https://platform.claude.com/v1/oauth/token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(object["grant_type"], "refresh_token")
        XCTAssertEqual(object["refresh_token"], "refresh-value")
        XCTAssertEqual(object["client_id"], "9d1c250a-e61b-44d9-88ed-5944d1962f5e")
        XCTAssertNil(object["scope"])
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), "Tapirs/0.1")
    }

    func testSaveTokenPersistsRotatedRefreshToken() throws {
        let authURL = try makeTemporaryAuthURL()
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude",
            direct: DirectQuotaConfig(authPath: authURL.path)
        )
        let service = OAuthLoginService()

        try service.saveToken(
            OAuthTokenResponse(
                accessToken: "rotated-access-token",
                refreshToken: "rotated-refresh-token",
                expiresAt: Date(timeIntervalSince1970: 3_600)
            ),
            for: account,
            now: Date(timeIntervalSince1970: 0)
        )
        let stored = try JSONSerialization.jsonObject(with: Data(contentsOf: authURL)) as? [String: Any]

        XCTAssertEqual(stored?["accessToken"] as? String, "rotated-access-token")
        XCTAssertEqual(stored?["refreshToken"] as? String, "rotated-refresh-token")
    }

    func testSaveTokenKeepsPreviousRefreshTokenWhenResponseOmitsOne() throws {
        let authURL = try makeTemporaryAuthURL()
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude",
            direct: DirectQuotaConfig(authPath: authURL.path)
        )
        let service = OAuthLoginService()

        try service.saveToken(
            OAuthTokenResponse(accessToken: "rotated-access-token"),
            preserving: DirectCredentials(refreshToken: "previous-refresh-token"),
            for: account,
            now: Date(timeIntervalSince1970: 0)
        )
        let stored = try JSONSerialization.jsonObject(with: Data(contentsOf: authURL)) as? [String: Any]

        XCTAssertEqual(stored?["refreshToken"] as? String, "previous-refresh-token")
    }

    private func makeTemporaryAuthURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("claude-auth.json")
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
        XCTAssertEqual(oauth.tokenURL, "https://platform.claude.com/v1/oauth/token")
        XCTAssertEqual(oauth.clientID, "9d1c250a-e61b-44d9-88ed-5944d1962f5e")
        XCTAssertEqual(oauth.tokenRequestFormat, .json)
    }

    func testStaleClaudeAIEndpointIsReplaced() throws {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude",
            direct: DirectQuotaConfig(
                oauth: OAuthProviderConfig(
                    authorizationURL: "https://claude.com/cai/oauth/authorize",
                    tokenURL: "https://claude.ai/v1/oauth/token",
                    clientID: "9d1c250a-e61b-44d9-88ed-5944d1962f5e",
                    redirectURI: "https://platform.claude.com/oauth/code/callback",
                    manualCodeEntry: true
                )
            )
        )
        let oauth = try XCTUnwrap(account.resolvedDirectConfig?.oauth)

        XCTAssertEqual(oauth.tokenURL, "https://platform.claude.com/v1/oauth/token")
        XCTAssertEqual(oauth.tokenRequestFormat, .json)
    }

    func testStaleClaudeQuotaBaseURLIsReplaced() throws {
        let account = AccountConfig(
            id: "claude",
            provider: .claude,
            displayName: "Claude",
            direct: DirectQuotaConfig(
                baseURL: "https://claude.ai"
            )
        )
        let direct = try XCTUnwrap(account.resolvedDirectConfig)

        XCTAssertEqual(direct.baseURL, "https://api.anthropic.com")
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

    func testParsesAccountNameFromTokenResponse() throws {
        let data = """
        {
          "access_token": "access",
          "email": "person@example.com"
        }
        """.data(using: .utf8)!

        let token = try OAuthTokenParser.parse(data: data, now: Date(timeIntervalSince1970: 100))

        XCTAssertEqual(token.accountName, "person@example.com")
    }

    func testParsesAccountNameFromIDToken() throws {
        let idToken = makeUnsignedJWT(payload: [
            "email": "codex@example.com",
            "name": "Codex User",
            "https://api.openai.com/account_id": "account-from-id-token"
        ])
        let data = """
        {
          "access_token": "access",
          "id_token": "\(idToken)"
        }
        """.data(using: .utf8)!

        let token = try OAuthTokenParser.parse(data: data, now: Date(timeIntervalSince1970: 100))

        XCTAssertEqual(token.accountName, "codex@example.com")
        XCTAssertEqual(token.accountID, "account-from-id-token")
    }

    func testCallbackServerStartsWithLoopbackRedirectURI() throws {
        let server = OAuthCallbackServer()

        let redirectURI = try server.start(path: "/auth/callback")
        server.cancel()

        XCTAssertTrue(redirectURI.hasPrefix("http://127.0.0.1:"))
        XCTAssertTrue(redirectURI.hasSuffix("/auth/callback"))
    }

    func testCallbackServerUsesRequestedRedirectPort() {
        XCTAssertEqual(
            OAuthCallbackServer.redirectURI(
                host: "localhost",
                path: "/auth/callback",
                port: 1455
            ),
            "http://localhost:1455/auth/callback"
        )
    }
}

private func makeUnsignedJWT(payload: [String: String]) -> String {
    let headerData = try! JSONSerialization.data(withJSONObject: ["alg": "none"])
    let payloadData = try! JSONSerialization.data(withJSONObject: payload)
    return [
        base64URLEncoded(headerData),
        base64URLEncoded(payloadData),
        ""
    ].joined(separator: ".")
}

private func base64URLEncoded(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}
