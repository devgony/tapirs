import XCTest
@testable import TapirsCore

final class NotificationPolicyTests: XCTestCase {
    func testThresholdNotificationsDeduplicateUntilReset() {
        var tracker = QuotaNotificationTracker(
            thresholds: QuotaThresholds(warning: 30, critical: 10)
        )

        let warningSnapshot = snapshot(remaining: 29)
        let firstEvents = tracker.events(for: warningSnapshot)
        let duplicateEvents = tracker.events(for: warningSnapshot)

        XCTAssertEqual(firstEvents.count, 1)
        XCTAssertEqual(duplicateEvents.count, 0)

        let criticalEvents = tracker.events(for: snapshot(remaining: 9))
        XCTAssertEqual(criticalEvents.count, 1)

        let resetEvents = tracker.events(for: snapshot(remaining: 88))
        XCTAssertEqual(resetEvents.count, 1)

        let secondWarningEvents = tracker.events(for: warningSnapshot)
        XCTAssertEqual(secondWarningEvents.count, 1)
    }

    private func snapshot(remaining: Int) -> QuotaSnapshot {
        QuotaSnapshot(
            accounts: [
                AccountQuota(
                    id: "codex-b",
                    displayName: "Codex B",
                    provider: .codex,
                    windows: [
                        QuotaWindowSample(
                            accountID: "codex-b",
                            accountDisplayName: "Codex B",
                            provider: .codex,
                            kind: .fiveHour,
                            remainingPercent: remaining
                        )
                    ]
                )
            ]
        )
    }
}
