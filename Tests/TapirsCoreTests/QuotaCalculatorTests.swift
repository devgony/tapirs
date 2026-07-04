import XCTest
@testable import TapirsCore

final class QuotaCalculatorTests: XCTestCase {
    func testMostConstrainedWindowIgnoresUnknownValues() {
        let snapshot = QuotaSnapshot(
            accounts: [
                AccountQuota(
                    id: "claude",
                    displayName: "Claude",
                    provider: .claude,
                    windows: [
                        QuotaWindowSample(
                            accountID: "claude",
                            accountDisplayName: "Claude",
                            provider: .claude,
                            kind: .fiveHour,
                            remainingPercent: 82
                        ),
                        QuotaWindowSample(
                            accountID: "claude",
                            accountDisplayName: "Claude",
                            provider: .claude,
                            kind: .weekly,
                            remainingPercent: nil
                        )
                    ]
                ),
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
                            remainingPercent: 9
                        )
                    ]
                )
            ]
        )

        XCTAssertEqual(snapshot.lowestRemainingPercent, 9)
        XCTAssertEqual(snapshot.mostConstrainedWindow?.id, "codex-b:5h")
    }

    func testTrayWindowUsesSelectionOrFallsBackToMostConstrained() {
        let snapshot = QuotaSnapshot(
            accounts: [
                AccountQuota(
                    id: "claude",
                    displayName: "Claude",
                    provider: .claude,
                    windows: [
                        QuotaWindowSample(
                            accountID: "claude",
                            accountDisplayName: "Claude",
                            provider: .claude,
                            kind: .fiveHour,
                            remainingPercent: 64
                        ),
                        QuotaWindowSample(
                            accountID: "claude",
                            accountDisplayName: "Claude",
                            provider: .claude,
                            kind: .fable,
                            remainingPercent: 97
                        )
                    ]
                ),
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
                            remainingPercent: 9
                        )
                    ]
                )
            ]
        )

        XCTAssertEqual(snapshot.trayWindow(selectedID: nil)?.id, "codex-b:5h")
        XCTAssertEqual(snapshot.trayWindow(selectedID: "claude:fable")?.remainingPercent, 97)
        XCTAssertEqual(snapshot.trayWindow(selectedID: "missing:5h")?.id, "codex-b:5h")
    }

    func testQuotaLevelsMatchPRDThresholds() {
        let thresholds = QuotaThresholds(warning: 30, critical: 10)

        XCTAssertEqual(QuotaLevel.level(for: nil, thresholds: thresholds), .unknown)
        XCTAssertEqual(QuotaLevel.level(for: 31, thresholds: thresholds), .normal)
        XCTAssertEqual(QuotaLevel.level(for: 30, thresholds: thresholds), .warning)
        XCTAssertEqual(QuotaLevel.level(for: 11, thresholds: thresholds), .warning)
        XCTAssertEqual(QuotaLevel.level(for: 10, thresholds: thresholds), .critical)
        XCTAssertEqual(QuotaLevel.level(for: 1, thresholds: thresholds), .critical)
        XCTAssertEqual(QuotaLevel.level(for: 0, thresholds: thresholds), .exhausted)
    }
}
