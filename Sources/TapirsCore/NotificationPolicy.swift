import Foundation

public enum QuotaNotificationEvent: Equatable, Sendable {
    case threshold(window: QuotaWindowSample, level: QuotaLevel)
    case reset(window: QuotaWindowSample)

    public var windowID: String {
        switch self {
        case .threshold(let window, _), .reset(let window):
            return window.id
        }
    }
}

public struct QuotaNotificationTracker: Equatable, Sendable {
    public private(set) var levels: [String: QuotaLevel]
    private var thresholds: QuotaThresholds

    public init(
        thresholds: QuotaThresholds,
        levels: [String: QuotaLevel] = [:]
    ) {
        self.thresholds = thresholds
        self.levels = levels
    }

    public mutating func updateThresholds(_ thresholds: QuotaThresholds) {
        self.thresholds = thresholds
    }

    public mutating func events(for snapshot: QuotaSnapshot) -> [QuotaNotificationEvent] {
        var events: [QuotaNotificationEvent] = []

        for window in snapshot.allWindows {
            let newLevel = window.level(thresholds: thresholds)
            guard newLevel != .unknown else {
                continue
            }

            let oldLevel = levels[window.id] ?? .normal

            if oldLevel.isKnownAlert, newLevel == .normal {
                events.append(.reset(window: window))
            } else if newLevel.isKnownAlert, newLevel.alertRank > oldLevel.alertRank {
                events.append(.threshold(window: window, level: newLevel))
            }

            levels[window.id] = newLevel
        }

        return events
    }
}
