import Foundation

public enum QuotaWindowKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case fiveHour = "5h"
    case weekly = "1w"
    case fable

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fiveHour, .weekly:
            return rawValue
        case .fable:
            return "Fable"
        }
    }

    static func defaultKinds(for provider: QuotaProviderKind) -> [QuotaWindowKind] {
        switch provider {
        case .claude:
            return [.fiveHour, .weekly, .fable]
        case .codex, .localSnapshot, .mock:
            return [.fiveHour, .weekly]
        }
    }

    var alternateKeys: [String] {
        switch self {
        case .fiveHour:
            return ["5h", "fiveHour", "five_hour", "five-hour", "fiveHourLimit"]
        case .weekly:
            return ["1w", "weekly", "week", "oneWeek", "one_week", "weeklyLimit"]
        case .fable:
            return ["fable", "claudeFable", "claude_fable", "fableLimit", "fable_limit"]
        }
    }
}

public enum QuotaProviderKind: String, Codable, Hashable, Sendable {
    case claude
    case codex
    case localSnapshot
    case mock
}

public enum OAuthTokenRequestFormat: String, Codable, Sendable {
    case formURLEncoded
    case json
}

public struct KeychainCredentialConfig: Codable, Equatable, Sendable {
    public var service: String
    public var account: String?

    public init(service: String, account: String? = nil) {
        self.service = service
        self.account = account
    }
}

public struct OAuthProviderConfig: Codable, Equatable, Sendable {
    public var authorizationURL: String
    public var tokenURL: String
    public var clientID: String
    public var scopes: [String]
    public var redirectURI: String?
    public var redirectHost: String
    public var redirectPort: UInt16?
    public var redirectPath: String
    public var additionalAuthorizeParameters: [String: String]
    public var manualCodeEntry: Bool?
    public var tokenRequestFormat: OAuthTokenRequestFormat?

    public init(
        authorizationURL: String,
        tokenURL: String,
        clientID: String,
        scopes: [String] = [],
        redirectURI: String? = nil,
        redirectHost: String = "127.0.0.1",
        redirectPort: UInt16? = nil,
        redirectPath: String = "/callback",
        additionalAuthorizeParameters: [String: String] = [:],
        manualCodeEntry: Bool? = nil,
        tokenRequestFormat: OAuthTokenRequestFormat? = nil
    ) {
        self.authorizationURL = authorizationURL
        self.tokenURL = tokenURL
        self.clientID = clientID
        self.scopes = scopes
        self.redirectURI = redirectURI
        self.redirectHost = redirectHost
        self.redirectPort = redirectPort
        self.redirectPath = redirectPath
        self.additionalAuthorizeParameters = additionalAuthorizeParameters
        self.manualCodeEntry = manualCodeEntry
        self.tokenRequestFormat = tokenRequestFormat
    }
}

public struct DirectQuotaConfig: Codable, Equatable, Sendable {
    public var authPath: String?
    public var authPaths: [String]?
    public var metadataPath: String?
    public var accessTokenPath: String?
    public var refreshTokenPath: String?
    public var idTokenPath: String?
    public var expiresAtPath: String?
    public var accountIDPath: String?
    public var organizationIDPath: String?
    public var baseURL: String?
    public var quotaPath: String?
    public var quotaPaths: [String]?
    public var environmentTokenNames: [String]?
    public var keychainItems: [KeychainCredentialConfig]?
    public var headers: [String: String]?
    public var oauth: OAuthProviderConfig?

    public init(
        authPath: String? = nil,
        authPaths: [String]? = nil,
        metadataPath: String? = nil,
        accessTokenPath: String? = nil,
        refreshTokenPath: String? = nil,
        idTokenPath: String? = nil,
        expiresAtPath: String? = nil,
        accountIDPath: String? = nil,
        organizationIDPath: String? = nil,
        baseURL: String? = nil,
        quotaPath: String? = nil,
        quotaPaths: [String]? = nil,
        environmentTokenNames: [String]? = nil,
        keychainItems: [KeychainCredentialConfig]? = nil,
        headers: [String: String]? = nil,
        oauth: OAuthProviderConfig? = nil
    ) {
        self.authPath = authPath
        self.authPaths = authPaths
        self.metadataPath = metadataPath
        self.accessTokenPath = accessTokenPath
        self.refreshTokenPath = refreshTokenPath
        self.idTokenPath = idTokenPath
        self.expiresAtPath = expiresAtPath
        self.accountIDPath = accountIDPath
        self.organizationIDPath = organizationIDPath
        self.baseURL = baseURL
        self.quotaPath = quotaPath
        self.quotaPaths = quotaPaths
        self.environmentTokenNames = environmentTokenNames
        self.keychainItems = keychainItems
        self.headers = headers
        self.oauth = oauth
    }
}

public enum QuotaLevel: String, Codable, CaseIterable, Sendable {
    case unknown
    case normal
    case warning
    case critical
    case exhausted

    public static func level(for remainingPercent: Int?, thresholds: QuotaThresholds) -> QuotaLevel {
        guard let remainingPercent else {
            return .unknown
        }

        if remainingPercent <= 0 {
            return .exhausted
        }

        if remainingPercent <= thresholds.critical {
            return .critical
        }

        if remainingPercent <= thresholds.warning {
            return .warning
        }

        return .normal
    }

    public var alertRank: Int {
        switch self {
        case .unknown:
            return -1
        case .normal:
            return 0
        case .warning:
            return 1
        case .critical:
            return 2
        case .exhausted:
            return 3
        }
    }

    public var isKnownAlert: Bool {
        alertRank > 0
    }
}

public struct QuotaThresholds: Codable, Equatable, Sendable {
    public var warning: Int
    public var critical: Int

    public init(warning: Int = 30, critical: Int = 10) {
        self.warning = max(critical, warning)
        self.critical = max(0, critical)
    }
}

public struct AccountConfig: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var provider: QuotaProviderKind
    public var displayName: String
    public var enabled: Bool
    public var snapshotPath: String?
    public var direct: DirectQuotaConfig?

    public init(
        id: String,
        provider: QuotaProviderKind,
        displayName: String,
        enabled: Bool = true,
        snapshotPath: String? = nil,
        direct: DirectQuotaConfig? = nil
    ) {
        self.id = id
        self.provider = provider
        self.displayName = displayName
        self.enabled = enabled
        self.snapshotPath = snapshotPath
        self.direct = direct
    }

    public var providerDisplayName: String {
        switch provider {
        case .claude:
            return "Claude"
        case .codex:
            return "Codex"
        case .localSnapshot:
            return "Snapshot"
        case .mock:
            return "Mock"
        }
    }

    public var editableAccountName: String {
        normalizedAccountName ?? ""
    }

    public var displayTitle: String {
        switch provider {
        case .claude, .codex:
            guard let name = normalizedAccountName else {
                return providerDisplayName
            }

            return "\(providerDisplayName) (\(name))"
        case .localSnapshot, .mock:
            return displayName
        }
    }

    public mutating func setAccountName(_ name: String) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        displayName = trimmedName
    }

    private var normalizedAccountName: String? {
        let rawName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        guard rawName.isEmpty == false else {
            return nil
        }

        let providerName = providerDisplayName

        if rawName == providerName {
            return nil
        }

        let wrappedPrefix = "\(providerName) ("
        if rawName.hasPrefix(wrappedPrefix), rawName.hasSuffix(")") {
            let start = rawName.index(rawName.startIndex, offsetBy: wrappedPrefix.count)
            let end = rawName.index(before: rawName.endIndex)
            let wrappedName = rawName[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            return wrappedName.isEmpty ? nil : wrappedName
        }

        let legacyPrefix = "\(providerName) "
        if rawName.hasPrefix(legacyPrefix) {
            let legacyName = rawName.dropFirst(legacyPrefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
            return legacyName.isEmpty ? nil : legacyName
        }

        return rawName
    }
}

public struct TapirsConfig: Codable, Equatable, Sendable {
    public static let defaultRefreshIntervalSeconds: TimeInterval = 300
    static let legacyDefaultRefreshIntervalSeconds: TimeInterval = 600

    public var warningThreshold: Int
    public var criticalThreshold: Int
    public var refreshIntervalSeconds: TimeInterval
    public var staleAfterSeconds: TimeInterval
    public var launchAtLogin: Bool
    public var trayWindowID: String?
    public var accounts: [AccountConfig]

    public init(
        warningThreshold: Int = 30,
        criticalThreshold: Int = 10,
        refreshIntervalSeconds: TimeInterval = TapirsConfig.defaultRefreshIntervalSeconds,
        staleAfterSeconds: TimeInterval = 300,
        launchAtLogin: Bool = false,
        trayWindowID: String? = nil,
        accounts: [AccountConfig] = TapirsConfig.defaultAccounts()
    ) {
        self.warningThreshold = warningThreshold
        self.criticalThreshold = criticalThreshold
        self.refreshIntervalSeconds = refreshIntervalSeconds
        self.staleAfterSeconds = staleAfterSeconds
        self.launchAtLogin = launchAtLogin
        self.trayWindowID = trayWindowID
        self.accounts = accounts
    }

    public var thresholds: QuotaThresholds {
        QuotaThresholds(warning: warningThreshold, critical: criticalThreshold)
    }

    public static func defaultAccounts() -> [AccountConfig] {
        []
    }
}

public extension DirectQuotaConfig {
    static let claudeDefault = DirectQuotaConfig(
        authPath: "~/Library/Application Support/Tapirs/claude-auth.json",
        metadataPath: "~/.claude.json",
        accessTokenPath: "accessToken",
        refreshTokenPath: "refreshToken",
        idTokenPath: "idToken",
        expiresAtPath: "expiresAt",
        organizationIDPath: "oauthAccount.organizationUuid",
        baseURL: "https://api.anthropic.com",
        quotaPath: "/api/oauth/usage",
        quotaPaths: [
            "/api/oauth/usage"
        ],
        environmentTokenNames: ["CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_AUTH_TOKEN"],
        keychainItems: [
            KeychainCredentialConfig(service: ".claudeAiOauth"),
            KeychainCredentialConfig(service: "Claude Code"),
            KeychainCredentialConfig(service: "Claude")
        ],
        headers: ["Accept": "application/json"],
        oauth: OAuthProviderConfig(
            authorizationURL: "https://claude.com/cai/oauth/authorize",
            tokenURL: "https://platform.claude.com/v1/oauth/token",
            clientID: "9d1c250a-e61b-44d9-88ed-5944d1962f5e",
            scopes: [
                "org:create_api_key",
                "user:profile",
                "user:inference",
                "user:sessions:claude_code",
                "user:mcp_servers",
                "user:file_upload"
            ],
            redirectURI: "https://platform.claude.com/oauth/code/callback",
            redirectPath: "/callback",
            additionalAuthorizeParameters: ["code": "true"],
            manualCodeEntry: true,
            tokenRequestFormat: .json
        )
    )

    static func codexDefault(authPaths: [String]) -> DirectQuotaConfig {
        DirectQuotaConfig(
            authPaths: authPaths,
            accessTokenPath: "tokens.access_token",
            refreshTokenPath: "tokens.refresh_token",
            idTokenPath: "tokens.id_token",
            accountIDPath: "tokens.account_id",
            baseURL: "https://chatgpt.com/backend-api",
            quotaPath: "/wham/usage",
            quotaPaths: [
                "/wham/usage",
                "/api/codex/usage",
                "/codex/usage"
            ],
            headers: ["Accept": "application/json"],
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
                redirectPort: 1455,
                redirectPath: "/auth/callback",
                additionalAuthorizeParameters: [
                    "id_token_add_organizations": "true",
                    "codex_cli_simplified_flow": "true",
                    "originator": "Codex Desktop"
                ]
            )
        )
    }

    static func defaults(for account: AccountConfig) -> DirectQuotaConfig? {
        switch account.provider {
        case .claude:
            return .claudeDefault
        case .codex:
            let managedAuthPath = "~/Library/Application Support/Tapirs/\(account.id)-auth.json"

            if account.id == "codex-b" {
                return .codexDefault(
                    authPaths: [
                        "~/Library/Application Support/Tapirs/codex-b-auth.json"
                    ]
                )
            }

            if account.id == "codex-a" {
                return .codexDefault(
                    authPaths: [
                        managedAuthPath
                    ]
                )
            }

            return .codexDefault(authPaths: [managedAuthPath])
        case .localSnapshot, .mock:
            return nil
        }
    }

    func overlaying(_ base: DirectQuotaConfig) -> DirectQuotaConfig {
        let resolvedBaseURL = isKnownStaleClaudeQuotaBaseURL ? base.baseURL : baseURL ?? base.baseURL

        return DirectQuotaConfig(
            authPath: authPath ?? base.authPath,
            authPaths: authPaths ?? base.authPaths,
            metadataPath: metadataPath ?? base.metadataPath,
            accessTokenPath: accessTokenPath ?? base.accessTokenPath,
            refreshTokenPath: refreshTokenPath ?? base.refreshTokenPath,
            idTokenPath: idTokenPath ?? base.idTokenPath,
            expiresAtPath: expiresAtPath ?? base.expiresAtPath,
            accountIDPath: accountIDPath ?? base.accountIDPath,
            organizationIDPath: organizationIDPath ?? base.organizationIDPath,
            baseURL: resolvedBaseURL,
            quotaPath: quotaPath ?? base.quotaPath,
            quotaPaths: quotaPaths ?? base.quotaPaths,
            environmentTokenNames: environmentTokenNames ?? base.environmentTokenNames,
            keychainItems: keychainItems ?? base.keychainItems,
            headers: (base.headers ?? [:]).merging(headers ?? [:]) { _, override in override },
            oauth: OAuthProviderConfig.resolved(override: oauth, base: base.oauth)
        )
    }

    private var isKnownStaleClaudeQuotaBaseURL: Bool {
        baseURL == "https://claude.ai"
    }
}

private extension OAuthProviderConfig {
    static func resolved(override: OAuthProviderConfig?, base: OAuthProviderConfig?) -> OAuthProviderConfig? {
        guard let override else {
            return base
        }

        guard let base else {
            return override
        }

        if override.isKnownStaleClaudeDefault || override.isKnownStaleCodexDefault {
            return base
        }

        var resolved = override
        resolved.redirectPort = resolved.redirectPort ?? base.redirectPort
        resolved.tokenRequestFormat = resolved.tokenRequestFormat ?? base.tokenRequestFormat
        return resolved
    }

    var isKnownStaleClaudeDefault: Bool {
        authorizationURL == "https://platform.claude.com/oauth/authorize"
            || tokenURL == "https://claude.ai/v1/oauth/token"
            || clientID == "https://claude.ai/oauth/claude-code-client-metadata"
    }

    var isKnownStaleCodexDefault: Bool {
        clientID == "app_EMoamEEZ73f0CkXaXp7hrann"
            && tokenURL == "https://auth.openai.com/api/accounts/oauth/token"
    }
}

public struct QuotaWindowSample: Identifiable, Equatable, Sendable {
    public var accountID: String
    public var accountDisplayName: String
    public var provider: QuotaProviderKind
    public var kind: QuotaWindowKind
    public var remainingPercent: Int?
    public var resetAt: Date?
    public var observedAt: Date?
    public var errorMessage: String?

    public init(
        accountID: String,
        accountDisplayName: String,
        provider: QuotaProviderKind,
        kind: QuotaWindowKind,
        remainingPercent: Int?,
        resetAt: Date? = nil,
        observedAt: Date? = nil,
        errorMessage: String? = nil
    ) {
        self.accountID = accountID
        self.accountDisplayName = accountDisplayName
        self.provider = provider
        self.kind = kind
        self.remainingPercent = remainingPercent.map { min(100, max(0, $0)) }
        self.resetAt = resetAt
        self.observedAt = observedAt
        self.errorMessage = errorMessage
    }

    public var id: String {
        "\(accountID):\(kind.rawValue)"
    }

    public func level(thresholds: QuotaThresholds) -> QuotaLevel {
        QuotaLevel.level(for: remainingPercent, thresholds: thresholds)
    }
}

public struct AccountQuota: Identifiable, Equatable, Sendable {
    public var id: String
    public var displayName: String
    public var provider: QuotaProviderKind
    public var windows: [QuotaWindowSample]
    public var errorMessage: String?

    public init(
        id: String,
        displayName: String,
        provider: QuotaProviderKind,
        windows: [QuotaWindowSample],
        errorMessage: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.provider = provider
        self.windows = windows
        self.errorMessage = errorMessage
    }
}

public struct QuotaSnapshot: Equatable, Sendable {
    public var accounts: [AccountQuota]
    public var refreshedAt: Date?

    public init(accounts: [AccountQuota], refreshedAt: Date? = nil) {
        self.accounts = accounts
        self.refreshedAt = refreshedAt
    }

    public static func empty(refreshedAt: Date? = nil) -> QuotaSnapshot {
        QuotaSnapshot(accounts: [], refreshedAt: refreshedAt)
    }

    public var allWindows: [QuotaWindowSample] {
        accounts.flatMap(\.windows)
    }

    public var lowestRemainingPercent: Int? {
        mostConstrainedWindow?.remainingPercent
    }

    public func window(id: String?) -> QuotaWindowSample? {
        guard let id else {
            return nil
        }

        return allWindows.first { $0.id == id }
    }

    public func trayWindow(selectedID: String?) -> QuotaWindowSample? {
        window(id: selectedID) ?? mostConstrainedWindow
    }

    public var mostConstrainedWindow: QuotaWindowSample? {
        allWindows
            .filter { $0.remainingPercent != nil }
            .sorted { lhs, rhs in
                let left = lhs.remainingPercent ?? Int.max
                let right = rhs.remainingPercent ?? Int.max

                if left != right {
                    return left < right
                }

                return lhs.id < rhs.id
            }
            .first
    }

    public func merging(
        _ updatedSnapshot: QuotaSnapshot,
        replacingProviders providers: Set<QuotaProviderKind>,
        accountOrder: [String]
    ) -> QuotaSnapshot {
        let preservedAccounts = accounts.filter { providers.contains($0.provider) == false }
        let orderByID = Dictionary(uniqueKeysWithValues: accountOrder.enumerated().map { ($1, $0) })
        let mergedAccounts = (preservedAccounts + updatedSnapshot.accounts).sorted { lhs, rhs in
            let leftIndex = orderByID[lhs.id] ?? Int.max
            let rightIndex = orderByID[rhs.id] ?? Int.max

            if leftIndex != rightIndex {
                return leftIndex < rightIndex
            }

            return lhs.id < rhs.id
        }

        return QuotaSnapshot(
            accounts: mergedAccounts,
            refreshedAt: updatedSnapshot.refreshedAt ?? refreshedAt
        )
    }

    public func mergingKnownWindows(from updatedAccount: AccountQuota) -> QuotaSnapshot {
        var mergedAccounts = accounts

        if let accountIndex = mergedAccounts.firstIndex(where: { $0.id == updatedAccount.id }) {
            var existingAccount = mergedAccounts[accountIndex]

            for updatedWindow in updatedAccount.windows
                where updatedWindow.remainingPercent != nil || updatedWindow.resetAt != nil {
                if let windowIndex = existingAccount.windows.firstIndex(where: {
                    $0.kind == updatedWindow.kind
                }) {
                    existingAccount.windows[windowIndex] = updatedWindow
                } else {
                    existingAccount.windows.append(updatedWindow)
                }
            }

            existingAccount.displayName = updatedAccount.displayName
            existingAccount.errorMessage = nil
            mergedAccounts[accountIndex] = existingAccount
        } else {
            mergedAccounts.append(updatedAccount)
        }

        let newestObservation = updatedAccount.windows.compactMap(\.observedAt).max()
        return QuotaSnapshot(
            accounts: mergedAccounts,
            refreshedAt: maxDate(refreshedAt, newestObservation)
        )
    }

    private func maxDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case let (.some(left), .some(right)):
            return max(left, right)
        case let (.some(left), .none):
            return left
        case let (.none, .some(right)):
            return right
        case (.none, .none):
            return nil
        }
    }
}
