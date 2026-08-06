import Foundation

protocol OAuthTokenRefreshing: Sendable {
    func refreshToken(
        account: AccountConfig,
        refreshToken: String,
        now: Date
    ) async throws -> OAuthTokenResponse

    func saveToken(
        _ token: OAuthTokenResponse,
        preserving credentials: DirectCredentials,
        for account: AccountConfig,
        now: Date
    ) throws
}

extension OAuthLoginService: OAuthTokenRefreshing {}

public struct AuthenticatedQuotaProvider: QuotaProvider {
    private let credentialResolver: DirectCredentialResolver
    private let oauthService: any OAuthTokenRefreshing
    private let refreshCoordinator: OAuthRefreshCoordinator

    public init() {
        self.init(
            credentialResolver: DirectCredentialResolver(),
            oauthService: OAuthLoginService()
        )
    }

    init(
        credentialResolver: DirectCredentialResolver = DirectCredentialResolver(),
        oauthService: any OAuthTokenRefreshing = OAuthLoginService(),
        refreshCoordinator: OAuthRefreshCoordinator = .shared
    ) {
        self.credentialResolver = credentialResolver
        self.oauthService = oauthService
        self.refreshCoordinator = refreshCoordinator
    }

    public func quota(for account: AccountConfig, now: Date = Date()) async -> AccountQuota {
        guard let directConfig = directConfig(for: account) else {
            return unknownAccount(
                account,
                observedAt: now,
                errorMessage: "No direct quota source configured"
            )
        }

        var credentials = credentialResolver.credentials(for: account, config: directConfig)
        var refreshWarning: String?

        if credentials.shouldRefresh(now: now) {
            do {
                let outcome = try await refreshedCredentials(
                    for: account,
                    config: directConfig,
                    now: now
                )
                credentials = outcome.credentials
                refreshWarning = outcome.warning
            } catch {
                return unknownAccount(
                    account,
                    observedAt: now,
                    errorMessage: Self.refreshErrorMessage(error)
                )
            }
        }

        guard let accessToken = credentials.accessToken, accessToken.isEmpty == false else {
            return unknownAccount(
                account,
                observedAt: now,
                errorMessage: credentials.resolutionError ?? "No OAuth token found"
            )
        }

        let urls = endpointURLs(config: directConfig, credentials: credentials)

        guard urls.isEmpty == false else {
            return unknownAccount(
                account,
                observedAt: now,
                errorMessage: "Quota endpoint is not configured"
            )
        }

        var firstErrorMessage: String?

        for url in urls {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 20
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue(TapirsUserAgent.value, forHTTPHeaderField: "User-Agent")

            for (header, value) in directConfig.headers ?? [:] {
                request.setValue(value, forHTTPHeaderField: header)
            }

            if account.provider == .codex, let accountID = credentials.accountID, accountID.isEmpty == false {
                request.setValue(accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
            }

            do {
                let (data, response) = try await URLSession.shared.data(for: request)

                guard let httpResponse = response as? HTTPURLResponse else {
                    firstErrorMessage = firstErrorMessage ?? "Invalid quota response"
                    continue
                }

                guard (200..<300).contains(httpResponse.statusCode) else {
                    firstErrorMessage = firstErrorMessage ?? endpointErrorMessage(response: httpResponse)
                    continue
                }

                let parsed = try FlexibleQuotaParser.parse(data: data, account: account, observedAt: now)

                guard parsed.parsedWindowCount > 0 else {
                    firstErrorMessage = firstErrorMessage ?? "No quota windows found"
                    continue
                }

                return AccountQuota(
                    id: account.id,
                    displayName: account.displayTitle,
                    provider: account.provider,
                    windows: parsed.windows,
                    errorMessage: refreshWarning
                )
            } catch {
                firstErrorMessage = firstErrorMessage ?? "Could not refresh quota"
            }
        }

        return unknownAccount(
            account,
            observedAt: now,
            errorMessage: firstErrorMessage ?? "Could not refresh quota"
        )
    }

    private func refreshedCredentials(
        for account: AccountConfig,
        config: DirectQuotaConfig,
        now: Date
    ) async throws -> OAuthRefreshOutcome {
        let resolver = credentialResolver
        let service = oauthService

        return try await refreshCoordinator.refresh(accountID: account.id) {
            // Re-read inside the coordinator so a refresh another trigger already
            // finished is reused instead of spending the rotated token again.
            let stored = resolver.credentials(for: account, config: config)

            guard stored.shouldRefresh(now: now), let attemptedToken = stored.refreshToken else {
                return OAuthRefreshOutcome(credentials: stored)
            }

            let refreshed: OAuthTokenResponse

            do {
                refreshed = try await service.refreshToken(
                    account: account,
                    refreshToken: attemptedToken,
                    now: now
                )
            } catch {
                // A reconnect can replace the stored token while this request is in
                // flight, which makes the failure describe a token nobody uses.
                let replacement = resolver.credentials(for: account, config: config)

                guard replacement.refreshToken == attemptedToken else {
                    return OAuthRefreshOutcome(credentials: replacement)
                }

                throw error
            }

            let latest = resolver.credentials(for: account, config: config)

            // Saving now would overwrite a token that a reconnect just wrote.
            guard latest.refreshToken == attemptedToken else {
                return OAuthRefreshOutcome(credentials: latest)
            }

            do {
                try service.saveToken(refreshed, preserving: latest, for: account, now: now)
            } catch {
                // The provider already rotated the token, so the stored one is spent
                // and the next trigger cannot refresh until the account reconnects.
                NSLog("Tapirs could not persist the refreshed token for \(account.id)")

                return OAuthRefreshOutcome(
                    credentials: latest.applying(refreshed),
                    warning: "Credentials could not be saved; reconnect in Settings"
                )
            }

            return OAuthRefreshOutcome(
                credentials: resolver.credentials(for: account, config: config)
            )
        }
    }

    private static func refreshErrorMessage(_ error: Error) -> String {
        if let loginError = error as? OAuthLoginError,
           case .refreshTokenRejected = loginError {
            return "Sign-in expired; reconnect in Settings"
        }

        return "OAuth refresh failed: \(error.localizedDescription)"
    }

    private func endpointErrorMessage(response: HTTPURLResponse) -> String {
        var message = "Usage endpoint returned HTTP \(response.statusCode)"

        if (response.statusCode == 422 || response.statusCode == 429),
           let retryAfter = retryAfterValue(from: response) {
            message += "; retry after \(retryAfter)"
        }

        return message
    }

    private func retryAfterValue(from response: HTTPURLResponse) -> String? {
        for (key, value) in response.allHeaderFields {
            guard String(describing: key).caseInsensitiveCompare("Retry-After") == .orderedSame else {
                continue
            }

            let rawValue = String(describing: value)
            guard let seconds = Int(rawValue.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                return rawValue
            }

            if seconds < 60 {
                return "\(seconds)s"
            }

            let minutes = Int((Double(seconds) / 60).rounded(.up))
            return "\(minutes)m"
        }

        return nil
    }

    private func directConfig(for account: AccountConfig) -> DirectQuotaConfig? {
        let defaultConfig = DirectQuotaConfig.defaults(for: account)

        if let direct = account.direct, let defaultConfig {
            return direct.overlaying(defaultConfig)
        }

        return account.direct ?? defaultConfig
    }

    private func endpointURLs(config: DirectQuotaConfig, credentials: DirectCredentials) -> [URL] {
        guard let baseURL = config.baseURL else {
            return []
        }

        let paths = endpointPaths(config: config)

        return paths.compactMap { quotaPath in
            var path = quotaPath

            if path.contains(":orgUUID") {
                guard let organizationID = credentials.organizationID, organizationID.isEmpty == false else {
                    return nil
                }

                path = path.replacingOccurrences(of: ":orgUUID", with: organizationID)
            }

            if path.hasPrefix("https://") || path.hasPrefix("http://") {
                return URL(string: path)
            }

            let normalizedBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
            return URL(string: normalizedBase + normalizedPath)
        }
    }

    private func endpointPaths(config: DirectQuotaConfig) -> [String] {
        var paths = config.quotaPaths ?? []

        if let quotaPath = config.quotaPath {
            paths.insert(quotaPath, at: 0)
        }

        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    private func unknownAccount(
        _ account: AccountConfig,
        observedAt: Date,
        errorMessage: String
    ) -> AccountQuota {
        let windows = QuotaWindowKind.defaultKinds(for: account.provider).map { kind in
            QuotaWindowSample(
                accountID: account.id,
                accountDisplayName: account.displayTitle,
                provider: account.provider,
                kind: kind,
                remainingPercent: nil,
                observedAt: observedAt,
                errorMessage: errorMessage
            )
        }

        return AccountQuota(
            id: account.id,
            displayName: account.displayTitle,
            provider: account.provider,
            windows: windows,
            errorMessage: errorMessage
        )
    }
}
