import Foundation

public struct QuotaRefreshService: Sendable {
    public var config: TapirsConfig
    public var localSnapshotProvider: LocalSnapshotProvider
    public var mockProvider: MockQuotaProvider

    public init(
        config: TapirsConfig,
        localSnapshotProvider: LocalSnapshotProvider = LocalSnapshotProvider(),
        mockProvider: MockQuotaProvider = MockQuotaProvider()
    ) {
        self.config = config
        self.localSnapshotProvider = localSnapshotProvider
        self.mockProvider = mockProvider
    }

    public func refresh(now: Date = Date()) async -> QuotaSnapshot {
        var accounts: [AccountQuota] = []

        for account in config.accounts where account.enabled {
            let provider: any QuotaProvider = account.provider == .mock
                ? mockProvider
                : localSnapshotProvider
            let quota = await provider.quota(for: account, now: now)
            accounts.append(quota)
        }

        return QuotaSnapshot(accounts: accounts, refreshedAt: now)
    }
}
