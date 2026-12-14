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
        let candidates = collectCandidates(in: object, context: [], observedAt: observedAt)
        let windows = QuotaWindowKind.defaultKinds(for: account.provider).map { kind in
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
                accountDisplayName: account.displayTitle,
                provider: account.provider,
                kind: kind,
                remainingPercent: nil,
                observedAt: observedAt,
                errorMessage: "Window missing"
            )
        }

        return QuotaWindowSample(
            accountID: account.id,
            accountDisplayName: account.displayTitle,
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

    private static func collectCandidates(
        in object: Any,
        context: [String],
        observedAt: Date
    ) -> [WindowCandidate] {
        if let dictionary = object as? [String: Any] {
            var candidates: [WindowCandidate] = []

            if let candidate = candidate(from: dictionary, context: context, observedAt: observedAt) {
                candidates.append(candidate)
            }

            // Claude's breakdown percentages are shares of usage by client, not quota utilization.
            for key in dictionary.keys.sorted() where key != "seven_day_breakdown" {
                if let value = dictionary[key] {
                    candidates.append(contentsOf: collectCandidates(
                        in: value,
                        context: context + [key],
                        observedAt: observedAt
                    ))
                }
            }

            return candidates
        }

        if let array = object as? [Any] {
            return array.enumerated().flatMap { index, value in
                collectCandidates(in: value, context: context + ["\(index)"], observedAt: observedAt)
            }
        }

        return []
    }

    private static func candidate(
        from dictionary: [String: Any],
        context: [String],
        observedAt: Date
    ) -> WindowCandidate? {
        let kind = windowKind(from: dictionary, context: context)
        let remainingPercent = remainingPercent(from: dictionary)
        let resetAt = resetDate(
            in: dictionary,
            observedAt: observedAt,
            keys: [
                "resetAt",
                "reset_at",
                "resetsAt",
                "resets_at",
                "overageResetsAt",
                "overage_resets_at",
                "reset",
                "resetAfterSeconds",
                "reset_after_seconds",
                "retryAfterSeconds",
                "retry_after_seconds"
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
                "left_percent"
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
                "used_percentage",
                "utilization",
                "utilizationPercent",
                "utilization_percent",
                "percent"
            ]
        ), let used = percent(from: value) {
            return 100 - used
        }

        if let remaining = numberValue(
            in: dictionary,
            keys: [
                "remaining",
                "remainingAmount",
                "remaining_amount",
                "remainingTokens",
                "remaining_tokens",
                "remainingUsage",
                "remaining_usage"
            ]
        ), let limit = limitValue(from: dictionary), limit > 0 {
            return percent(fromRatio: remaining / limit)
        }

        if let used = numberValue(
            in: dictionary,
            keys: [
                "used",
                "usage",
                "current",
                "currentUsage",
                "current_usage",
                "consumed",
                "usedAmount",
                "used_amount",
                "usedTokens",
                "used_tokens",
                "usageCount",
                "usage_count"
            ]
        ), let limit = limitValue(from: dictionary), limit > 0 {
            return percent(fromRatio: 1 - (used / limit))
        }

        if let value = value(in: dictionary, keys: ["remaining"]) {
            return percent(from: value)
        }

        return nil
    }

    private static func windowKind(
        from dictionary: [String: Any],
        context: [String]
    ) -> QuotaWindowKind? {
        if containsNormalizedText("fable", in: dictionary) {
            return .fable
        }

        if let seconds = numberValue(
            in: dictionary,
            keys: [
                "windowDurationSeconds",
                "window_duration_seconds",
                "windowSeconds",
                "window_seconds",
                "limitWindowSeconds",
                "limit_window_seconds"
            ]
        ) {
            if abs(seconds - 18_000) < 1 {
                return .fiveHour
            }

            if abs(seconds - 604_800) < 1 {
                return .weekly
            }
        }

        if let minutes = numberValue(
            in: dictionary,
            keys: [
                "windowDurationMins",
                "window_duration_mins",
                "windowMinutes",
                "window_minutes",
                "limitWindowMinutes",
                "limit_window_minutes"
            ]
        ) {
            if abs(minutes - 300) < 0.1 {
                return .fiveHour
            }

            if abs(minutes - 10_080) < 0.1 {
                return .weekly
            }
        }

        if let milliseconds = numberValue(
            in: dictionary,
            keys: ["windowDurationMs", "window_duration_ms", "windowMilliseconds", "window_milliseconds"]
        ) {
            if abs(milliseconds - 18_000_000) < 1 {
                return .fiveHour
            }

            if abs(milliseconds - 604_800_000) < 1 {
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
            "kind",
            "group",
            "name",
            "displayName",
            "display_name",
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
            || normalized.contains("secondary_window")
            || normalized.contains("week") {
            return .weekly
        }

        if normalized.contains("five_hour")
            || normalized.contains("5_hour")
            || normalized.contains("5h")
            || normalized.contains("current_session")
            || normalized.contains("primary_window")
            || normalized.contains("session") {
            return .fiveHour
        }

        return nil
    }

    private static func containsNormalizedText(_ needle: String, in value: Any) -> Bool {
        if let string = JSONPath.string(from: value) {
            return normalize(string).contains(needle)
        }

        if let dictionary = value as? [String: Any] {
            return dictionary.values.contains { containsNormalizedText(needle, in: $0) }
        }

        if let array = value as? [Any] {
            return array.contains { containsNormalizedText(needle, in: $0) }
        }

        return false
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

    private static func limitValue(from dictionary: [String: Any]) -> Double? {
        numberValue(
            in: dictionary,
            keys: [
                "limit",
                "max",
                "maximum",
                "cap",
                "capacity",
                "quota",
                "total",
                "usageLimit",
                "usage_limit",
                "limitAmount",
                "limit_amount",
                "totalLimit",
                "total_limit",
                "maxUsage",
                "max_usage"
            ]
        )
    }

    private static func percent(from value: Any) -> Int? {
        guard let number = number(from: value) else {
            return nil
        }

        let percent = number > 0 && number <= 1 ? number * 100 : number
        return clampPercent(percent)
    }

    private static func percent(fromRatio ratio: Double) -> Int {
        clampPercent(ratio * 100)
    }

    private static func clampPercent(_ percent: Double) -> Int {
        Int(min(100, max(0, percent)).rounded())
    }

    private static func resetDate(in dictionary: [String: Any], observedAt: Date, keys: [String]) -> Date? {
        let relativeKeys = Set([
            "resetafterseconds",
            "retryafterseconds"
        ])
        let absoluteKeys = keys.filter { relativeKeys.contains(normalizeKey($0)) == false }

        if let date = dateValue(in: dictionary, keys: absoluteKeys) {
            return date
        }

        if let seconds = numberValue(
            in: dictionary,
            keys: ["resetAfterSeconds", "reset_after_seconds", "retryAfterSeconds", "retry_after_seconds"]
        ) {
            return observedAt.addingTimeInterval(seconds)
        }

        return dateValue(in: dictionary, keys: keys)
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
        if value is Bool {
            return nil
        }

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
