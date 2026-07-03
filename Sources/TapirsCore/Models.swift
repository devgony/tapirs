import Foundation

public enum QuotaWindowKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case fiveHour = "5h"
    case weekly = "1w"

    public var id: String { rawValue }

    public var displayName: String { rawValue }

    var alternateKeys: [String] {
        switch self {
        case .fiveHour:
            return ["5h", "fiveHour", "five_hour", "five-hour", "fiveHourLimit"]
        case .weekly:
            return ["1w", "weekly", "week", "oneWeek", "one_week", "weeklyLimit"]
        }
    }
}

public enum QuotaProviderKind: String, Codable, Sendable {
    case claude
    case codex
    case localSnapshot
    case mock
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

    public init(
        id: String,
        provider: QuotaProviderKind,
        displayName: String,
        enabled: Bool = true,
        snapshotPath: String? = nil
    ) {
        self.id = id
        self.provider = provider
        self.displayName = displayName
        self.enabled = enabled
        self.snapshotPath = snapshotPath
    }
}

public struct TapirsConfig: Codable, Equatable, Sendable {
    public var warningThreshold: Int
    public var criticalThreshold: Int
    public var refreshIntervalSeconds: TimeInterval
    public var staleAfterSeconds: TimeInterval
    public var launchAtLogin: Bool
    public var accounts: [AccountConfig]

    public init(
        warningThreshold: Int = 30,
        criticalThreshold: Int = 10,
        refreshIntervalSeconds: TimeInterval = 600,
        staleAfterSeconds: TimeInterval = 300,
        launchAtLogin: Bool = false,
        accounts: [AccountConfig] = TapirsConfig.defaultAccounts()
    ) {
        self.warningThreshold = warningThreshold
        self.criticalThreshold = criticalThreshold
        self.refreshIntervalSeconds = refreshIntervalSeconds
        self.staleAfterSeconds = staleAfterSeconds
        self.launchAtLogin = launchAtLogin
        self.accounts = accounts
    }

    public var thresholds: QuotaThresholds {
        QuotaThresholds(warning: warningThreshold, critical: criticalThreshold)
    }

    public static func defaultAccounts() -> [AccountConfig] {
        [
            AccountConfig(
                id: "claude",
                provider: .claude,
                displayName: "Claude",
                snapshotPath: "~/Library/Application Support/Tapirs/claude-quota.json"
            ),
            AccountConfig(
                id: "codex-a",
                provider: .codex,
                displayName: "Codex A",
                snapshotPath: "~/Library/Application Support/Tapirs/codex-a-quota.json"
            ),
            AccountConfig(
                id: "codex-b",
                provider: .codex,
                displayName: "Codex B",
                snapshotPath: "~/Library/Application Support/Tapirs/codex-b-quota.json"
            )
        ]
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
}
