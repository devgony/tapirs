import CryptoKit
import Foundation
import Network
import Security

public enum OAuthLoginError: Error, LocalizedError, Sendable {
    case missingOAuthConfig
    case couldNotStartCallbackServer
    case couldNotOpenBrowser
    case invalidAuthorizationURL
    case callbackError(String)
    case stateMismatch
    case missingAuthorizationCode
    case tokenEndpointHTTPStatus(Int, String?)
    case refreshTokenRejected(String?)
    case tokenResponseMissingAccessToken
    case couldNotWriteToken

    public var errorDescription: String? {
        switch self {
        case .missingOAuthConfig:
            return "OAuth is not configured for this account."
        case .couldNotStartCallbackServer:
            return "Could not start the OAuth callback server."
        case .couldNotOpenBrowser:
            return "Could not open the OAuth sign-in page."
        case .invalidAuthorizationURL:
            return "Could not build the authorization URL."
        case let .callbackError(error):
            return "OAuth callback failed: \(error)"
        case .stateMismatch:
            return "OAuth state did not match."
        case .missingAuthorizationCode:
            return "OAuth callback did not include an authorization code."
        case let .tokenEndpointHTTPStatus(status, message):
            if let message, message.isEmpty == false {
                return "Token endpoint returned HTTP \(status): \(message)"
            }
            return "Token endpoint returned HTTP \(status)."
        case let .refreshTokenRejected(message):
            if let message, message.isEmpty == false {
                return "Sign-in expired (\(message)). Reconnect this account."
            }
            return "Sign-in expired. Reconnect this account."
        case .tokenResponseMissingAccessToken:
            return "Token response did not include an access token."
        case .couldNotWriteToken:
            return "Could not save the OAuth token."
        }
    }
}

public struct OAuthLoginPreparation: Equatable, Sendable {
    public var authorizationURL: URL
    public var redirectURI: String
    public var state: String
    public var codeVerifier: String

    public init(
        authorizationURL: URL,
        redirectURI: String,
        state: String,
        codeVerifier: String
    ) {
        self.authorizationURL = authorizationURL
        self.redirectURI = redirectURI
        self.state = state
        self.codeVerifier = codeVerifier
    }
}

public struct OAuthCallback: Equatable, Sendable {
    public var code: String?
    public var state: String?
    public var error: String?

    public init(code: String?, state: String?, error: String?) {
        self.code = code
        self.state = state
        self.error = error
    }
}

public struct OAuthTokenResponse: Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String?
    public var idToken: String?
    public var tokenType: String?
    public var scope: String?
    public var expiresAt: Date?
    public var accountID: String?
    public var accountName: String?
    public var rawFields: [String: String]

    public init(
        accessToken: String,
        refreshToken: String? = nil,
        idToken: String? = nil,
        tokenType: String? = nil,
        scope: String? = nil,
        expiresAt: Date? = nil,
        accountID: String? = nil,
        accountName: String? = nil,
        rawFields: [String: String] = [:]
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.idToken = idToken
        self.tokenType = tokenType
        self.scope = scope
        self.expiresAt = expiresAt
        self.accountID = accountID
        self.accountName = accountName
        self.rawFields = rawFields
    }
}

public struct OAuthLoginService: Sendable {
    public init() {}

    public func prepareLogin(
        account: AccountConfig,
        redirectURI: String,
        state: String? = nil,
        codeVerifier: String? = nil
    ) throws -> OAuthLoginPreparation {
        guard let config = account.resolvedDirectConfig?.oauth else {
            throw OAuthLoginError.missingOAuthConfig
        }

        let state = state ?? OAuthPKCE.randomURLSafeString(byteCount: 32)
        let codeVerifier = codeVerifier ?? OAuthPKCE.randomURLSafeString(byteCount: 64)

        guard var components = URLComponents(string: config.authorizationURL) else {
            throw OAuthLoginError.invalidAuthorizationURL
        }

        let codeChallenge = OAuthPKCE.codeChallenge(for: codeVerifier)
        let queryItems = authorizeQueryItems(
            account: account,
            config: config,
            redirectURI: redirectURI,
            state: state,
            codeChallenge: codeChallenge
        )

        components.percentEncodedQuery = OAuthPercentEncoder.encodeQueryItems(queryItems)

        guard let authorizationURL = components.url else {
            throw OAuthLoginError.invalidAuthorizationURL
        }

        return OAuthLoginPreparation(
            authorizationURL: authorizationURL,
            redirectURI: redirectURI,
            state: state,
            codeVerifier: codeVerifier
        )
    }

    private func authorizeQueryItems(
        account: AccountConfig,
        config: OAuthProviderConfig,
        redirectURI: String,
        state: String,
        codeChallenge: String
    ) -> [URLQueryItem] {
        if account.provider == .codex {
            return codexAuthorizeQueryItems(
                config: config,
                redirectURI: redirectURI,
                state: state,
                codeChallenge: codeChallenge
            )
        }

        var queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]

        if config.scopes.isEmpty == false {
            queryItems.append(URLQueryItem(name: "scope", value: config.scopes.joined(separator: " ")))
        }

        for (key, value) in config.additionalAuthorizeParameters.sorted(by: { $0.key < $1.key }) {
            queryItems.append(URLQueryItem(name: key, value: value))
        }

        return queryItems
    }

    private func codexAuthorizeQueryItems(
        config: OAuthProviderConfig,
        redirectURI: String,
        state: String,
        codeChallenge: String
    ) -> [URLQueryItem] {
        var queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI)
        ]

        if config.scopes.isEmpty == false {
            queryItems.append(URLQueryItem(name: "scope", value: config.scopes.joined(separator: " ")))
        }

        queryItems.append(contentsOf: [
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ])

        var remainingParameters = config.additionalAuthorizeParameters
        for key in ["id_token_add_organizations", "codex_cli_simplified_flow"] {
            if let value = remainingParameters.removeValue(forKey: key) {
                queryItems.append(URLQueryItem(name: key, value: value))
            }
        }

        queryItems.append(URLQueryItem(name: "state", value: state))

        if let originator = remainingParameters.removeValue(forKey: "originator") {
            queryItems.append(URLQueryItem(name: "originator", value: originator))
        }

        for (key, value) in remainingParameters.sorted(by: { $0.key < $1.key }) {
            queryItems.append(URLQueryItem(name: key, value: value))
        }

        return queryItems
    }

    public func exchangeCode(
        account: AccountConfig,
        code: String,
        redirectURI: String,
        codeVerifier: String,
        state: String? = nil,
        now: Date = Date()
    ) async throws -> OAuthTokenResponse {
        let request = try makeExchangeCodeRequest(
            account: account,
            code: code,
            redirectURI: redirectURI,
            codeVerifier: codeVerifier,
            state: state
        )

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw OAuthLoginError.tokenEndpointHTTPStatus(-1, nil)
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            throw OAuthLoginError.tokenEndpointHTTPStatus(
                httpResponse.statusCode,
                Self.tokenErrorMessage(from: data)
            )
        }

        return try OAuthTokenParser.parse(data: data, now: now)
    }

    public func refreshToken(
        account: AccountConfig,
        refreshToken: String,
        now: Date = Date()
    ) async throws -> OAuthTokenResponse {
        let request = try makeRefreshTokenRequest(
            account: account,
            refreshToken: refreshToken
        )

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw OAuthLoginError.tokenEndpointHTTPStatus(-1, nil)
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            throw Self.refreshFailure(status: httpResponse.statusCode, data: data)
        }

        return try OAuthTokenParser.parse(data: data, now: now)
    }

    func makeExchangeCodeRequest(
        account: AccountConfig,
        code: String,
        redirectURI: String,
        codeVerifier: String,
        state: String? = nil
    ) throws -> URLRequest {
        guard let config = account.resolvedDirectConfig?.oauth else {
            throw OAuthLoginError.missingOAuthConfig
        }

        var values = [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirectURI,
            "client_id": config.clientID,
            "code_verifier": codeVerifier
        ]

        if let state, config.resolvedTokenRequestFormat == .json {
            values["state"] = state
        }

        return try makeTokenRequest(config: config, values: values)
    }

    func makeRefreshTokenRequest(
        account: AccountConfig,
        refreshToken: String
    ) throws -> URLRequest {
        guard let config = account.resolvedDirectConfig?.oauth else {
            throw OAuthLoginError.missingOAuthConfig
        }

        let values = [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": config.clientID
        ]

        return try makeTokenRequest(config: config, values: values)
    }

    private func makeTokenRequest(
        config: OAuthProviderConfig,
        values: [String: String]
    ) throws -> URLRequest {
        guard let tokenURL = URL(string: config.tokenURL) else {
            throw OAuthLoginError.invalidAuthorizationURL
        }

        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Cloudflare fronts the Claude token endpoint and rejects some default
        // client signatures with error 1010, so send a stable agent of our own.
        request.setValue(TapirsUserAgent.value, forHTTPHeaderField: "User-Agent")

        switch config.resolvedTokenRequestFormat {
        case .formURLEncoded:
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = OAuthFormEncoder.encode(values)
        case .json:
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: values)
        }

        return request
    }

    static func refreshFailure(status: Int, data: Data) -> OAuthLoginError {
        let message = tokenErrorMessage(from: data)

        // RFC 6749 reserves invalid_grant for a refresh token that is expired,
        // revoked, or unknown, which only a new sign-in can resolve.
        if tokenErrorCode(from: data) == "invalid_grant" {
            return .refreshTokenRejected(message)
        }

        return .tokenEndpointHTTPStatus(status, message)
    }

    private static func tokenErrorCode(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        return JSONPath.firstString(in: object, paths: ["error", "error.type", "error_code"])?
            .lowercased()
    }

    private static func tokenErrorMessage(from data: Data) -> String? {
        guard let raw = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            raw.isEmpty == false else {
            return nil
        }

        if let object = try? JSONSerialization.jsonObject(with: data),
           let dictionary = object as? [String: Any],
           let message = JSONPath.firstString(
               in: dictionary,
               paths: ["error_description", "error.message", "message", "error"]
           ) {
            return truncatedErrorMessage(message)
        }

        return truncatedErrorMessage(raw)
    }

    private static func truncatedErrorMessage(_ message: String) -> String {
        let compact = message
            .split(whereSeparator: \.isNewline)
            .joined(separator: " ")

        if compact.count <= 400 {
            return compact
        }

        return "\(compact.prefix(400))..."
    }

    func saveToken(
        _ token: OAuthTokenResponse,
        preserving credentials: DirectCredentials,
        for account: AccountConfig,
        now: Date = Date()
    ) throws {
        var merged = token
        merged.refreshToken = merged.refreshToken ?? credentials.refreshToken
        merged.idToken = merged.idToken ?? credentials.idToken
        merged.accountID = merged.accountID ?? credentials.accountID
        try saveToken(merged, for: account, now: now)
    }

    public func saveToken(
        _ token: OAuthTokenResponse,
        for account: AccountConfig,
        now: Date = Date()
    ) throws {
        guard let directConfig = account.resolvedDirectConfig,
              let authPath = directConfig.primaryWritableAuthPath else {
            throw OAuthLoginError.couldNotWriteToken
        }

        let url = PathExpander.expandTilde(in: authPath)
        let document = OAuthTokenDocumentBuilder.document(
            for: account,
            token: token,
            observedAt: now
        )

        guard let data = try? ConfigManager.encoder.encode(document) else {
            throw OAuthLoginError.couldNotWriteToken
        }

        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        do {
            try data.write(to: url, options: .atomic)
        } catch {
            // An atomic write creates a sibling temporary file, so it fails when
            // only the token file itself is writable. A dropped refresh token
            // forces a full re-login, so retry in place before giving up.
            NSLog("Tapirs atomic token write failed, retrying in place: \(error.localizedDescription)")

            do {
                try data.write(to: url)
            } catch {
                throw OAuthLoginError.couldNotWriteToken
            }
        }
    }
}

private extension OAuthProviderConfig {
    var resolvedTokenRequestFormat: OAuthTokenRequestFormat {
        if let tokenRequestFormat {
            return tokenRequestFormat
        }

        if tokenURL == "https://platform.claude.com/v1/oauth/token" {
            return .json
        }

        return .formURLEncoded
    }
}

public struct ManualOAuthCode: Equatable, Sendable {
    public var code: String
    public var state: String?

    public init(code: String, state: String? = nil) {
        self.code = code
        self.state = state
    }
}

public enum ManualOAuthCodeParser {
    public static func parse(_ value: String, expectedState: String? = nil) -> ManualOAuthCode {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)

        if let parsed = parseURL(trimmed) {
            return parsed
        }

        if let parsed = parseKeyValueText(trimmed) {
            return parsed
        }

        if let expectedState,
           let parsed = parseAroundExpectedState(trimmed, expectedState: expectedState) {
            return parsed
        }

        return ManualOAuthCode(code: trimmed, state: nil)
    }

    private static func parseURL(_ value: String) -> ManualOAuthCode? {
        guard let components = URLComponents(string: value) else {
            return nil
        }

        if let parsed = manualCode(from: components.queryItems) {
            return parsed
        }

        guard let fragment = components.fragment else {
            return nil
        }

        if let parsed = parseQueryString(fragment) {
            return parsed
        }

        if let queryStart = fragment.firstIndex(of: "?") {
            let query = fragment[fragment.index(after: queryStart)...]
            return parseQueryString(String(query))
        }

        return nil
    }

    private static func parseKeyValueText(_ value: String) -> ManualOAuthCode? {
        let queryLike = value
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { $0.isEmpty == false }
            .joined(separator: "&")
            .replacingOccurrences(of: ";", with: "&")

        if let parsed = parseQueryString(queryLike) {
            return parsed
        }

        let code = firstMatch(
            pattern: #"(?i)\b(?:authorization_code|authorizationcode|code)\b\s*[:=]\s*([^\s&#]+)"#,
            in: value
        )
        let state = firstMatch(
            pattern: #"(?i)\bstate\b\s*[:=]\s*([^\s&#]+)"#,
            in: value
        )

        guard let code, code.isEmpty == false else {
            return nil
        }

        return ManualOAuthCode(code: code, state: state)
    }

    private static func parseAroundExpectedState(
        _ value: String,
        expectedState: String
    ) -> ManualOAuthCode? {
        guard expectedState.isEmpty == false else {
            return nil
        }

        var separators = CharacterSet.whitespacesAndNewlines
        separators.insert(charactersIn: "#:;,")

        let tokens = value
            .components(separatedBy: separators)
            .map { token in
                token.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            }
            .filter { $0.isEmpty == false }

        guard let stateIndex = tokens.firstIndex(of: expectedState) else {
            return nil
        }

        let code: String?
        if stateIndex > tokens.startIndex,
           isLabel(tokens[tokens.index(before: stateIndex)]) == false {
            code = tokens[tokens.index(before: stateIndex)]
        } else if tokens.index(after: stateIndex) < tokens.endIndex,
                  isLabel(tokens[tokens.index(after: stateIndex)]) == false {
            code = tokens[tokens.index(after: stateIndex)]
        } else {
            code = tokens.first { token in
                token != expectedState && isLabel(token) == false
            }
        }

        guard let code, code.isEmpty == false else {
            return nil
        }

        return ManualOAuthCode(code: code, state: expectedState)
    }

    private static func parseQueryString(_ value: String) -> ManualOAuthCode? {
        guard value.contains("="),
              let components = URLComponents(string: "tapirs://manual?\(value)") else {
            return nil
        }

        return manualCode(from: components.queryItems)
    }

    private static func manualCode(from queryItems: [URLQueryItem]?) -> ManualOAuthCode? {
        guard let queryItems else {
            return nil
        }

        let code = queryItems.first { item in
            isCodeKey(item.name)
        }?.value
        let state = queryItems.first { item in
            item.name.caseInsensitiveCompare("state") == .orderedSame
        }?.value

        guard let code, code.isEmpty == false else {
            return nil
        }

        return ManualOAuthCode(code: code, state: state)
    }

    private static func firstMatch(pattern: String, in value: String) -> String? {
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }

        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        guard let match = expression.firstMatch(in: value, range: range),
              match.numberOfRanges > 1,
              let matchRange = Range(match.range(at: 1), in: value) else {
            return nil
        }

        return String(value[matchRange])
    }

    private static func isCodeKey(_ value: String) -> Bool {
        switch value.lowercased() {
        case "code", "authorization_code", "authorizationcode":
            return true
        default:
            return false
        }
    }

    private static func isLabel(_ value: String) -> Bool {
        switch value.lowercased() {
        case "code", "authorization", "authorization_code", "authorizationcode", "state":
            return true
        default:
            return false
        }
    }
}

public final class OAuthCallbackServer: @unchecked Sendable {
    private var listener: NWListener?
    private var continuation: CheckedContinuation<OAuthCallback, Error>?
    private var pendingCallback: OAuthCallback?
    private let queue = DispatchQueue(label: "dev.hyx.tapirs.oauth-callback")

    public init() {}

    public func start(path: String, host: String = "127.0.0.1", port: UInt16? = nil) throws -> String {
        let requestedPort = NWEndpoint.Port(rawValue: port ?? 0)!
        let listener = try NWListener(using: .tcp, on: requestedPort)
        self.listener = listener

        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection: connection, expectedPath: path)
        }

        listener.start(queue: queue)

        if let port {
            return Self.redirectURI(host: host, path: path, port: port)
        }

        guard let listenerPort = listener.port else {
            throw OAuthLoginError.couldNotStartCallbackServer
        }

        return Self.redirectURI(host: host, path: path, port: listenerPort.rawValue)
    }

    static func redirectURI(host: String, path: String, port: UInt16) -> String {
        "http://\(host):\(port)\(path)"
    }

    public func waitForCallback() async throws -> OAuthCallback {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                if let pendingCallback = self.pendingCallback {
                    self.pendingCallback = nil
                    continuation.resume(returning: pendingCallback)
                    return
                }

                self.continuation = continuation
            }
        }
    }

    public func cancel() {
        queue.async {
            self.listener?.cancel()
            self.listener = nil
            self.continuation = nil
        }
    }

    private func handle(connection: NWConnection, expectedPath: String) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else {
                return
            }

            let callback = data
                .flatMap { String(data: $0, encoding: .utf8) }
                .flatMap { Self.parseCallback(from: $0, expectedPath: expectedPath) }

            let response: String

            if callback == nil {
                response = Self.httpResponse(
                    status: "400 Bad Request",
                    title: "Tapirs OAuth failed",
                    message: "The callback URL was not recognized."
                )
            } else {
                response = Self.httpResponse(
                    status: "200 OK",
                    title: "Tapirs is connected",
                    message: "You can close this window and return to Tapirs."
                )
            }

            connection.send(
                content: response.data(using: .utf8),
                completion: .contentProcessed { _ in
                    connection.cancel()
                }
            )

            if let callback {
                self.listener?.cancel()
                self.listener = nil
                if let continuation = self.continuation {
                    self.continuation = nil
                    continuation.resume(returning: callback)
                } else {
                    self.pendingCallback = callback
                }
            }
        }
    }

    private static func parseCallback(from request: String, expectedPath: String) -> OAuthCallback? {
        guard let firstLine = request.components(separatedBy: "\r\n").first else {
            return nil
        }

        let parts = firstLine.split(separator: " ")

        guard parts.count >= 2 else {
            return nil
        }

        let target = String(parts[1])

        guard var components = URLComponents(string: "http://127.0.0.1\(target)"),
              components.path == expectedPath else {
            return nil
        }

        let queryItems = components.queryItems ?? []
        let code = queryItems.first { $0.name == "code" }?.value
        let state = queryItems.first { $0.name == "state" }?.value
        let error = queryItems.first { $0.name == "error" }?.value
            ?? queryItems.first { $0.name == "error_description" }?.value

        components.queryItems = nil
        return OAuthCallback(code: code, state: state, error: error)
    }

    private static func httpResponse(status: String, title: String, message: String) -> String {
        let body = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <title>\(title)</title>
        <style>
        body { font: -apple-system-body; margin: 48px; color: #1d1d1f; }
        main { max-width: 560px; }
        </style>
        </head>
        <body><main><h1>\(title)</h1><p>\(message)</p></main></body>
        </html>
        """

        return """
        HTTP/1.1 \(status)\r
        Content-Type: text/html; charset=utf-8\r
        Content-Length: \(body.utf8.count)\r
        Connection: close\r
        \r
        \(body)
        """
    }
}

enum TapirsUserAgent {
    static let value = "Tapirs/0.1"
}

enum OAuthPKCE {
    static func randomURLSafeString(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URLEncoded(Data(bytes))
    }

    static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URLEncoded(Data(digest))
    }

    private static func base64URLEncoded(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

enum OAuthFormEncoder {
    static func encode(_ values: [String: String]) -> Data {
        values
            .sorted { $0.key < $1.key }
            .map { key, value in
                "\(OAuthPercentEncoder.encode(key))=\(OAuthPercentEncoder.encode(value))"
            }
            .joined(separator: "&")
            .data(using: .utf8) ?? Data()
    }
}

enum OAuthPercentEncoder {
    static func encodeQueryItems(_ queryItems: [URLQueryItem]) -> String {
        queryItems
            .map { item in
                "\(encode(item.name))=\(encode(item.value ?? ""))"
            }
            .joined(separator: "&")
    }

    static func encode(_ value: String) -> String {
        var encoded = ""

        for byte in value.utf8 {
            if isUnreserved(byte) {
                encoded.append(Character(UnicodeScalar(byte)))
            } else {
                encoded.append(String(format: "%%%02X", byte))
            }
        }

        return encoded
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x41...0x5A, 0x61...0x7A, 0x30...0x39, 0x2D, 0x2E, 0x5F, 0x7E:
            return true
        default:
            return false
        }
    }
}

enum OAuthTokenParser {
    static func parse(data: Data, now: Date) throws -> OAuthTokenResponse {
        let object = try JSONSerialization.jsonObject(with: data)

        guard let dictionary = object as? [String: Any],
              let accessToken = JSONPath.firstString(
                  in: dictionary,
                  paths: ["access_token", "accessToken"]
              ) else {
            throw OAuthLoginError.tokenResponseMissingAccessToken
        }

        let expiresAt = expiresAt(from: dictionary, now: now)
        let idToken = JSONPath.firstString(in: dictionary, paths: ["id_token", "idToken"])
        let accountID = JSONPath.firstString(
            in: dictionary,
            paths: ["account_id", "accountId", "account.id", "tokens.account_id"]
        ) ?? idToken.flatMap(JWTClaims.accountID)
        let accountName = accountName(from: dictionary) ?? idToken.flatMap(JWTClaims.accountName)

        return OAuthTokenResponse(
            accessToken: accessToken,
            refreshToken: JSONPath.firstString(in: dictionary, paths: ["refresh_token", "refreshToken"]),
            idToken: idToken,
            tokenType: JSONPath.firstString(in: dictionary, paths: ["token_type", "tokenType"]),
            scope: JSONPath.string(in: dictionary, path: "scope"),
            expiresAt: expiresAt,
            accountID: accountID,
            accountName: accountName,
            rawFields: stringFields(from: dictionary)
        )
    }

    private static func accountName(from dictionary: [String: Any]) -> String? {
        JSONPath.firstString(
            in: dictionary,
            paths: [
                "email",
                "account.email",
                "user.email",
                "profile.email",
                "preferred_username",
                "account.name",
                "account.display_name",
                "user.name",
                "profile.name",
                "name",
                "display_name",
                "displayName",
                "username",
                "login"
            ]
        )
    }

    private static func expiresAt(from dictionary: [String: Any], now: Date) -> Date? {
        if let expiresAt = JSONPath.firstString(in: dictionary, paths: ["expires_at", "expiresAt"]),
           let date = TapirsDateParser.parse(expiresAt) {
            return date
        }

        if let expiresIn = JSONPath.value(in: dictionary, path: "expires_in") as? NSNumber {
            return now.addingTimeInterval(expiresIn.doubleValue)
        }

        if let expiresIn = JSONPath.value(in: dictionary, path: "expiresIn") as? NSNumber {
            return now.addingTimeInterval(expiresIn.doubleValue)
        }

        return nil
    }

    private static func stringFields(from dictionary: [String: Any]) -> [String: String] {
        var fields: [String: String] = [:]

        for (key, value) in dictionary {
            if let string = JSONPath.string(from: value) {
                fields[key] = string
            }
        }

        return fields
    }
}

enum OAuthTokenDocumentBuilder {
    static func document(
        for account: AccountConfig,
        token: OAuthTokenResponse,
        observedAt: Date
    ) -> OAuthTokenDocument {
        switch account.provider {
        case .codex:
            return OAuthTokenDocument(
                authMode: "chatgpt",
                accessToken: nil,
                refreshToken: nil,
                idToken: nil,
                tokenType: token.tokenType,
                scope: token.scope,
                expiresAt: token.expiresAt,
                lastRefresh: observedAt,
                tokens: OAuthTokenSet(
                    accessToken: token.accessToken,
                    refreshToken: token.refreshToken,
                    idToken: token.idToken,
                    accountID: token.accountID
                )
            )
        case .claude:
            return OAuthTokenDocument(
                authMode: nil,
                accessToken: token.accessToken,
                refreshToken: token.refreshToken,
                idToken: token.idToken,
                tokenType: token.tokenType,
                scope: token.scope,
                expiresAt: token.expiresAt,
                lastRefresh: observedAt,
                tokens: nil
            )
        case .localSnapshot, .mock:
            return OAuthTokenDocument(
                authMode: nil,
                accessToken: token.accessToken,
                refreshToken: token.refreshToken,
                idToken: token.idToken,
                tokenType: token.tokenType,
                scope: token.scope,
                expiresAt: token.expiresAt,
                lastRefresh: observedAt,
                tokens: nil
            )
        }
    }
}

struct OAuthTokenDocument: Codable, Equatable {
    var authMode: String?
    var accessToken: String?
    var refreshToken: String?
    var idToken: String?
    var tokenType: String?
    var scope: String?
    var expiresAt: Date?
    var lastRefresh: Date?
    var tokens: OAuthTokenSet?

    enum CodingKeys: String, CodingKey {
        case authMode = "auth_mode"
        case accessToken
        case refreshToken
        case idToken
        case tokenType
        case scope
        case expiresAt
        case lastRefresh = "last_refresh"
        case tokens
    }
}

struct OAuthTokenSet: Codable, Equatable {
    var accessToken: String
    var refreshToken: String?
    var idToken: String?
    var accountID: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case idToken = "id_token"
        case accountID = "account_id"
    }
}

enum JWTClaims {
    static func accountID(from idToken: String) -> String? {
        string(
            in: idToken,
            keys: [
                "account_id",
                "accountId",
                "https://api.openai.com/account_id",
                "https://api.openai.com/accountId"
            ]
        )
    }

    static func accountName(from idToken: String) -> String? {
        string(
            in: idToken,
            keys: [
                "email",
                "preferred_username",
                "name",
                "nickname",
                "https://api.openai.com/email",
                "https://api.openai.com/name"
            ]
        )
    }

    private static func string(in idToken: String, keys: [String]) -> String? {
        guard let object = payloadObject(from: idToken) else {
            return nil
        }

        if let dictionary = object as? [String: Any] {
            for key in keys {
                if let value = JSONPath.string(from: dictionary[key] as Any) {
                    return value
                }
            }
        }

        return JSONPath.firstString(in: object, paths: keys)
    }

    private static func payloadObject(from idToken: String) -> Any? {
        let segments = idToken.split(separator: ".")

        guard segments.count >= 2,
              let payloadData = base64URLDecode(String(segments[1])) else {
            return nil
        }

        return try? JSONSerialization.jsonObject(with: payloadData)
    }

    private static func base64URLDecode(_ value: String) -> Data? {
        var base64 = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        let padding = (4 - base64.count % 4) % 4
        base64.append(String(repeating: "=", count: padding))
        return Data(base64Encoded: base64)
    }
}

public extension AccountConfig {
    var resolvedDirectConfig: DirectQuotaConfig? {
        guard let defaults = DirectQuotaConfig.defaults(for: self) else {
            return direct
        }

        return direct?.overlaying(defaults) ?? defaults
    }
}

extension DirectQuotaConfig {
    var primaryWritableAuthPath: String? {
        if let authPath, authPath.isTapirsWritableAuthPath {
            return authPath
        }

        return authPaths?.first { $0.isTapirsWritableAuthPath }
    }
}

private extension String {
    var isTapirsWritableAuthPath: Bool {
        switch self {
        case "~/.codex/auth.json", "~/.codex-b/auth.json":
            return false
        default:
            return true
        }
    }
}
