import Foundation

public struct QuotaRefreshService: Sendable {
    public var config: TapirsConfig
    public var authenticatedProvider: AuthenticatedQuotaProvider
    public var localSnapshotProvider: LocalSnapshotProvider
    public var mockProvider: MockQuotaProvider

    public init(
        config: TapirsConfig,
        authenticatedProvider: AuthenticatedQuotaProvider = AuthenticatedQuotaProvider(),
        localSnapshotProvider: LocalSnapshotProvider = LocalSnapshotProvider(),
        mockProvider: MockQuotaProvider = MockQuotaProvider()
    ) {
        self.config = config
        self.authenticatedProvider = authenticatedProvider
        self.localSnapshotProvider = localSnapshotProvider
        self.mockProvider = mockProvider
    }

    public func refresh(
        providers: Set<QuotaProviderKind>? = nil,
        now: Date = Date()
    ) async -> QuotaSnapshot {
        var accounts: [AccountQuota] = []

        for account in config.accounts where account.enabled
            && (providers?.contains(account.provider) ?? true) {
            let provider: any QuotaProvider

            switch account.provider {
            case .claude, .codex:
                provider = authenticatedProvider
            case .localSnapshot:
                provider = localSnapshotProvider
            case .mock:
                provider = mockProvider
            }

            let quota = await provider.quota(for: account, now: now)
            accounts.append(quota)
        }

        return QuotaSnapshot(accounts: accounts, refreshedAt: now)
    }
}
