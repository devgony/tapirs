import Foundation

public protocol QuotaProvider: Sendable {
    func quota(for account: AccountConfig, now: Date) async -> AccountQuota
}

public struct LocalSnapshotProvider: QuotaProvider {
    public init() {}

    public func quota(for account: AccountConfig, now: Date = Date()) async -> AccountQuota {
        guard let snapshotPath = account.snapshotPath, snapshotPath.isEmpty == false else {
            return unknownAccount(
                account,
                observedAt: now,
                errorMessage: "No snapshot path configured"
            )
        }

        let snapshotURL = PathExpander.expandTilde(in: snapshotPath)

        guard FileManager.default.fileExists(atPath: snapshotURL.path) else {
            return unknownAccount(
                account,
                observedAt: now,
                errorMessage: "Snapshot not found"
            )
        }

        do {
            let data = try Data(contentsOf: snapshotURL)
            let document = try ConfigManager.decoder.decode(QuotaSnapshotDocument.self, from: data)
            let observedAt = document.observedAt ?? now

            let windows = QuotaWindowKind.defaultKinds(for: account.provider).map { kind in
                makeWindow(
                    account: account,
                    kind: kind,
                    document: document,
                    fallbackObservedAt: observedAt
                )
            }

            return AccountQuota(
                id: account.id,
                displayName: account.displayTitle,
                provider: account.provider,
                windows: windows,
                errorMessage: nil
            )
        } catch {
            return unknownAccount(
                account,
                observedAt: now,
                errorMessage: "Could not read snapshot"
            )
        }
    }

    private func makeWindow(
        account: AccountConfig,
        kind: QuotaWindowKind,
        document: QuotaSnapshotDocument,
        fallbackObservedAt: Date
    ) -> QuotaWindowSample {
        guard let window = document.window(for: kind) else {
            return QuotaWindowSample(
                accountID: account.id,
                accountDisplayName: account.displayTitle,
                provider: account.provider,
                kind: kind,
                remainingPercent: nil,
                observedAt: fallbackObservedAt,
                errorMessage: "Window missing"
            )
        }

        return QuotaWindowSample(
            accountID: account.id,
            accountDisplayName: account.displayTitle,
            provider: account.provider,
            kind: kind,
            remainingPercent: window.remainingPercent,
            resetAt: window.resetAt,
            observedAt: window.observedAt ?? fallbackObservedAt,
            errorMessage: nil
        )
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

public struct MockQuotaProvider: QuotaProvider {
    public init() {}

    public func quota(for account: AccountConfig, now: Date = Date()) async -> AccountQuota {
        let seed = abs(account.id.unicodeScalars.map { Int($0.value) }.reduce(0, +))
        let fiveHour = max(0, min(100, 85 - seed % 70))
        let weekly = max(0, min(100, 65 - seed % 45))

        let windows = [
            QuotaWindowSample(
                accountID: account.id,
                accountDisplayName: account.displayTitle,
                provider: account.provider,
                kind: .fiveHour,
                remainingPercent: fiveHour,
                resetAt: now.addingTimeInterval(60 * 60 * 3),
                observedAt: now
            ),
            QuotaWindowSample(
                accountID: account.id,
                accountDisplayName: account.displayTitle,
                provider: account.provider,
                kind: .weekly,
                remainingPercent: weekly,
                resetAt: now.addingTimeInterval(60 * 60 * 24 * 3),
                observedAt: now
            )
        ]

        return AccountQuota(
            id: account.id,
            displayName: account.displayTitle,
            provider: account.provider,
            windows: windows
        )
    }
}

struct QuotaSnapshotDocument: Decodable {
    var displayName: String?
    var observedAt: Date?
    var windows: [String: QuotaWindowDocument]
    var quotas: [String: QuotaWindowDocument]
    var fiveHour: QuotaWindowDocument?
    var weekly: QuotaWindowDocument?
    var fable: QuotaWindowDocument?

    enum CodingKeys: String, CodingKey {
        case displayName
        case observedAt
        case observed_at
        case windows
        case quotas
        case fiveHour
        case five_hour
        case weekly
        case fable
        case fiveHourRaw = "5h"
        case weeklyRaw = "1w"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        observedAt = try container.decodeIfPresent(Date.self, forKey: .observedAt)
            ?? container.decodeIfPresent(Date.self, forKey: .observed_at)
        windows = try container.decodeIfPresent([String: QuotaWindowDocument].self, forKey: .windows) ?? [:]
        quotas = try container.decodeIfPresent([String: QuotaWindowDocument].self, forKey: .quotas) ?? [:]
        fiveHour = try container.decodeIfPresent(QuotaWindowDocument.self, forKey: .fiveHour)
            ?? container.decodeIfPresent(QuotaWindowDocument.self, forKey: .five_hour)
            ?? container.decodeIfPresent(QuotaWindowDocument.self, forKey: .fiveHourRaw)
        weekly = try container.decodeIfPresent(QuotaWindowDocument.self, forKey: .weekly)
            ?? container.decodeIfPresent(QuotaWindowDocument.self, forKey: .weeklyRaw)
        fable = try container.decodeIfPresent(QuotaWindowDocument.self, forKey: .fable)
    }

    func window(for kind: QuotaWindowKind) -> QuotaWindowDocument? {
        for key in kind.alternateKeys {
            if let window = windows[key] ?? quotas[key] {
                return window
            }
        }

        switch kind {
        case .fiveHour:
            return fiveHour
        case .weekly:
            return weekly
        case .fable:
            return fable
        }
    }
}

struct QuotaWindowDocument: Decodable {
    var remainingPercent: Int?
    var resetAt: Date?
    var observedAt: Date?

    enum CodingKeys: String, CodingKey {
        case remainingPercent
        case remaining_percent
        case remaining
        case remainingPct
        case remaining_pct
        case percentRemaining
        case percent_remaining
        case leftPercent
        case left_percent
        case resetAt
        case reset_at
        case resetsAt
        case resets_at
        case reset
        case observedAt
        case observed_at
        case updatedAt
        case updated_at
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        remainingPercent = try Self.decodeInt(
            from: container,
            keys: [
                .remainingPercent,
                .remaining_percent,
                .remaining,
                .remainingPct,
                .remaining_pct,
                .percentRemaining,
                .percent_remaining,
                .leftPercent,
                .left_percent
            ]
        )
        resetAt = try Self.decodeDate(
            from: container,
            keys: [.resetAt, .reset_at, .resetsAt, .resets_at, .reset]
        )
        observedAt = try Self.decodeDate(
            from: container,
            keys: [.observedAt, .observed_at, .updatedAt, .updated_at]
        )
    }

    private static func decodeInt(
        from container: KeyedDecodingContainer<CodingKeys>,
        keys: [CodingKeys]
    ) throws -> Int? {
        for key in keys {
            if let value = try container.decodeIfPresent(Int.self, forKey: key) {
                return value
            }

            if let value = try container.decodeIfPresent(Double.self, forKey: key) {
                return Int(value.rounded())
            }

            if let value = try container.decodeIfPresent(String.self, forKey: key),
               let integer = Int(value.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return integer
            }
        }

        return nil
    }

    private static func decodeDate(
        from container: KeyedDecodingContainer<CodingKeys>,
        keys: [CodingKeys]
    ) throws -> Date? {
        for key in keys {
            if let date = try container.decodeIfPresent(Date.self, forKey: key) {
                return date
            }

            if let timestamp = try container.decodeIfPresent(Double.self, forKey: key) {
                return Date(timeIntervalSince1970: timestamp)
            }

            if let rawValue = try container.decodeIfPresent(String.self, forKey: key),
               let date = TapirsDateParser.parse(rawValue) {
                return date
            }
        }

        return nil
    }
}
