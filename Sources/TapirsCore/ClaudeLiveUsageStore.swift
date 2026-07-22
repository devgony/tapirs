import Foundation

public enum ClaudeLiveUsageError: Error, LocalizedError {
    case invalidStatusLinePayload

    public var errorDescription: String? {
        switch self {
        case .invalidStatusLinePayload:
            return "Claude status line did not contain rate-limit usage"
        }
    }
}

public struct ClaudeLiveUsageStore {
    public static let notificationName = Notification.Name("dev.hyx.tapirs.claude-live-usage")

    public let directoryURL: URL
    private let fileManager: FileManager

    public init(directoryURL: URL? = nil, fileManager: FileManager = .default) throws {
        self.fileManager = fileManager

        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            self.directoryURL = try ConfigManager.defaultConfigURL(fileManager: fileManager)
                .deletingLastPathComponent()
                .appendingPathComponent("Claude Live Usage", isDirectory: true)
        }
    }

    @discardableResult
    public func ingest(_ data: Data, accountID: String, observedAt: Date = Date()) throws -> Bool {
        let account = AccountConfig(
            id: accountID,
            provider: .claude,
            displayName: "Claude"
        )

        guard Self.quota(from: data, account: account, observedAt: observedAt) != nil else {
            return false
        }

        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try data.write(to: snapshotURL(for: accountID), options: .atomic)
        return true
    }

    public func quota(
        for account: AccountConfig,
        now: Date = Date(),
        maximumAge: TimeInterval? = nil
    ) throws -> AccountQuota? {
        guard account.provider == .claude else {
            return nil
        }

        let url = snapshotURL(for: account.id)
        let values = try url.resourceValues(forKeys: [.contentModificationDateKey])
        let observedAt = values.contentModificationDate ?? now

        if let maximumAge, now.timeIntervalSince(observedAt) > maximumAge {
            return nil
        }

        let data = try Data(contentsOf: url)
        return Self.quota(from: data, account: account, observedAt: observedAt)
    }

    public static func quota(
        from data: Data,
        account: AccountConfig,
        observedAt: Date = Date()
    ) -> AccountQuota? {
        guard account.provider == .claude,
              let parsed = try? FlexibleQuotaParser.parse(
                  data: data,
                  account: account,
                  observedAt: observedAt
              ),
              parsed.parsedWindowCount > 0 else {
            return nil
        }

        let knownWindows = parsed.windows.filter { window in
            window.remainingPercent != nil || window.resetAt != nil
        }

        guard knownWindows.isEmpty == false else {
            return nil
        }

        return AccountQuota(
            id: account.id,
            displayName: account.displayTitle,
            provider: account.provider,
            windows: knownWindows,
            errorMessage: nil
        )
    }

    public func snapshotURL(for accountID: String) -> URL {
        directoryURL.appendingPathComponent("\(safeFilename(accountID))-statusline.json")
    }

    private func safeFilename(_ accountID: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let sanitizedScalars = accountID.unicodeScalars.map { scalar -> Character in
            allowed.contains(scalar) ? Character(String(scalar)) : "-"
        }
        let sanitized = String(sanitizedScalars)
        return sanitized.isEmpty ? "claude" : sanitized
    }
}
