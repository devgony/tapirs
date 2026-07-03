import Foundation

struct ParsedQuotaWindows: Equatable, Sendable {
    var windows: [QuotaWindowSample]
    var parsedWindowCount: Int
}

enum FlexibleQuotaParser {
    static func parse(data: Data, account: AccountConfig, observedAt: Date) throws -> ParsedQuotaWindows {
        let object = try JSONSerialization.jsonObject(with: data)
        return parse(object: object, account: account, observedAt: observedAt)
    }

    static func parse(object: Any, account: AccountConfig, observedAt: Date) -> ParsedQuotaWindows {
        let candidates = collectCandidates(in: object, context: [])
        let windows = QuotaWindowKind.allCases.map { kind in
            makeWindow(
                kind: kind,
                candidates: candidates,
                account: account,
                observedAt: observedAt
            )
        }

        return ParsedQuotaWindows(
            windows: windows,
            parsedWindowCount: candidates.filter { $0.kind != nil }.count
        )
    }

    private static func makeWindow(
        kind: QuotaWindowKind,
        candidates: [WindowCandidate],
        account: AccountConfig,
        observedAt: Date
    ) -> QuotaWindowSample {
        guard let candidate = bestCandidate(for: kind, in: candidates) else {
            return QuotaWindowSample(
                accountID: account.id,
                accountDisplayName: account.displayName,
                provider: account.provider,
                kind: kind,
                remainingPercent: nil,
                observedAt: observedAt,
                errorMessage: "Window missing"
            )
        }

        return QuotaWindowSample(
            accountID: account.id,
            accountDisplayName: account.displayName,
            provider: account.provider,
            kind: kind,
            remainingPercent: candidate.remainingPercent,
            resetAt: candidate.resetAt,
            observedAt: candidate.observedAt ?? observedAt,
            errorMessage: nil
        )
    }

    private static func bestCandidate(
        for kind: QuotaWindowKind,
        in candidates: [WindowCandidate]
    ) -> WindowCandidate? {
        candidates
            .filter { $0.kind == kind }
            .sorted { lhs, rhs in
                switch (lhs.remainingPercent, rhs.remainingPercent) {
                case let (.some(left), .some(right)) where left != right:
                    return left < right
                case (.some, .none):
                    return true
                case (.none, .some):
                    return false
                default:
                    break
                }

                switch (lhs.resetAt, rhs.resetAt) {
                case let (.some(left), .some(right)) where left != right:
                    return left < right
                case (.some, .none):
                    return true
                case (.none, .some):
                    return false
                default:
                    return lhs.context < rhs.context
                }
            }
            .first
    }

    private static func collectCandidates(in object: Any, context: [String]) -> [WindowCandidate] {
        if let dictionary = object as? [String: Any] {
            var candidates: [WindowCandidate] = []

            if let candidate = candidate(from: dictionary, context: context) {
                candidates.append(candidate)
            }

            for key in dictionary.keys.sorted() {
                if let value = dictionary[key] {
                    candidates.append(contentsOf: collectCandidates(in: value, context: context + [key]))
                }
            }

            return candidates
        }

        if let array = object as? [Any] {
            return array.enumerated().flatMap { index, value in
                collectCandidates(in: value, context: context + ["\(index)"])
            }
        }

        return []
    }

    private static func candidate(
        from dictionary: [String: Any],
        context: [String]
    ) -> WindowCandidate? {
        let kind = windowKind(from: dictionary, context: context)
        let remainingPercent = remainingPercent(from: dictionary)
        let resetAt = dateValue(
            in: dictionary,
            keys: [
                "resetAt",
                "reset_at",
                "resetsAt",
                "resets_at",
                "overageResetsAt",
                "overage_resets_at",
                "reset"
            ]
        )
        let observedAt = dateValue(
            in: dictionary,
            keys: ["observedAt", "observed_at", "updatedAt", "updated_at", "createdAt", "created_at"]
        )

        guard kind != nil, remainingPercent != nil || resetAt != nil else {
            return nil
        }

        return WindowCandidate(
            kind: kind,
            remainingPercent: remainingPercent,
            resetAt: resetAt,
            observedAt: observedAt,
            context: context.joined(separator: ".")
        )
    }

    private static func remainingPercent(from dictionary: [String: Any]) -> Int? {
        if let value = value(
            in: dictionary,
            keys: [
                "remainingPercent",
                "remaining_percent",
                "remainingPct",
                "remaining_pct",
                "percentRemaining",
                "percent_remaining",
                "remainingPercentage",
                "remaining_percentage",
                "leftPercent",
                "left_percent",
                "remaining"
            ]
        ) {
            return percent(from: value)
        }

        if let value = value(
            in: dictionary,
            keys: [
                "usedPercent",
                "used_percent",
                "percentUsed",
                "percent_used",
                "usedPercentage",
                "used_percentage"
            ]
        ), let used = percent(from: value) {
            return 100 - used
        }

        return nil
    }

    private static func windowKind(
        from dictionary: [String: Any],
        context: [String]
    ) -> QuotaWindowKind? {
        if let minutes = numberValue(
            in: dictionary,
            keys: ["windowDurationMins", "window_duration_mins", "windowMinutes", "window_minutes"]
        ) {
            if abs(minutes - 300) < 0.1 {
                return .fiveHour
            }

            if abs(minutes - 10_080) < 0.1 {
                return .weekly
            }
        }

        let identityKeys = [
            "rateLimitType",
            "rate_limit_type",
            "limitId",
            "limit_id",
            "limitName",
            "limit_name",
            "name",
            "type",
            "window",
            "duration"
        ]
        let identityValues = identityKeys.compactMap { key -> String? in
            guard let rawValue = value(in: dictionary, keys: [key]) else {
                return nil
            }

            return JSONPath.string(from: rawValue)
        }
        let normalized = normalize((context + identityValues).joined(separator: " "))

        if normalized.contains("seven_day")
            || normalized.contains("7_day")
            || normalized.contains("weekly")
            || normalized.contains("current_week")
            || normalized.contains("one_week")
            || normalized.contains("1w")
            || normalized.contains("week") {
            return .weekly
        }

        if normalized.contains("five_hour")
            || normalized.contains("5_hour")
            || normalized.contains("5h")
            || normalized.contains("current_session")
            || normalized.contains("session") {
            return .fiveHour
        }

        return nil
    }

    private static func value(in dictionary: [String: Any], keys: [String]) -> Any? {
        for key in keys {
            if let exact = dictionary[key] {
                return exact
            }
        }

        let normalizedKeys = Set(keys.map(normalizeKey))

        for (key, value) in dictionary where normalizedKeys.contains(normalizeKey(key)) {
            return value
        }

        return nil
    }

    private static func percent(from value: Any) -> Int? {
        guard let number = number(from: value) else {
            return nil
        }

        let percent = number > 0 && number <= 1 ? number * 100 : number
        return Int(percent.rounded())
    }

    private static func dateValue(in dictionary: [String: Any], keys: [String]) -> Date? {
        guard let value = value(in: dictionary, keys: keys) else {
            return nil
        }

        if let date = value as? Date {
            return date
        }

        if let rawValue = value as? String {
            return TapirsDateParser.parse(rawValue)
        }

        if let timestamp = number(from: value) {
            if timestamp > 10_000_000_000 {
                return Date(timeIntervalSince1970: timestamp / 1_000)
            }

            return Date(timeIntervalSince1970: timestamp)
        }

        return nil
    }

    private static func numberValue(in dictionary: [String: Any], keys: [String]) -> Double? {
        guard let value = value(in: dictionary, keys: keys) else {
            return nil
        }

        return number(from: value)
    }

    private static func number(from value: Any) -> Double? {
        if let value = value as? Double {
            return value
        }

        if let value = value as? Int {
            return Double(value)
        }

        if let value = value as? NSNumber {
            return value.doubleValue
        }

        if let value = value as? String {
            return Double(value.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return nil
    }

    private static func normalize(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
    }

    private static func normalizeKey(_ value: String) -> String {
        normalize(value)
            .replacingOccurrences(of: "_", with: "")
    }
}

private struct WindowCandidate: Equatable, Sendable {
    var kind: QuotaWindowKind?
    var remainingPercent: Int?
    var resetAt: Date?
    var observedAt: Date?
    var context: String
}
