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

    func testProviderRefreshMergePreservesOtherProvidersAndAccountOrder() {
        let original = QuotaSnapshot(
            accounts: [
                account(id: "claude", provider: .claude, remaining: 80),
                account(id: "codex", provider: .codex, remaining: 60)
            ],
            refreshedAt: Date(timeIntervalSince1970: 100)
        )
        let codexRefresh = QuotaSnapshot(
            accounts: [account(id: "codex", provider: .codex, remaining: 45)],
            refreshedAt: Date(timeIntervalSince1970: 200)
        )

        let merged = original.merging(
            codexRefresh,
            replacingProviders: [.codex],
            accountOrder: ["claude", "codex"]
        )

        XCTAssertEqual(merged.accounts.map(\.id), ["claude", "codex"])
        XCTAssertEqual(merged.accounts[0].windows[0].remainingPercent, 80)
        XCTAssertEqual(merged.accounts[1].windows[0].remainingPercent, 45)
        XCTAssertEqual(merged.refreshedAt, Date(timeIntervalSince1970: 200))
    }

    func testLiveMergeReplacesKnownClaudeWindowsOnly() {
        let original = QuotaSnapshot(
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
                            remainingPercent: 80
                        ),
                        QuotaWindowSample(
                            accountID: "claude",
                            accountDisplayName: "Claude",
                            provider: .claude,
                            kind: .fable,
                            remainingPercent: 55
                        )
                    ]
                )
            ]
        )
        let live = AccountQuota(
            id: "claude",
            displayName: "Claude",
            provider: .claude,
            windows: [
                QuotaWindowSample(
                    accountID: "claude",
                    accountDisplayName: "Claude",
                    provider: .claude,
                    kind: .fiveHour,
                    remainingPercent: 63,
                    observedAt: Date(timeIntervalSince1970: 300)
                )
            ]
        )

        let merged = original.mergingKnownWindows(from: live)

        XCTAssertEqual(merged.window(id: "claude:5h")?.remainingPercent, 63)
        XCTAssertEqual(merged.window(id: "claude:fable")?.remainingPercent, 55)
        XCTAssertEqual(merged.refreshedAt, Date(timeIntervalSince1970: 300))
    }

    private func account(
        id: String,
        provider: QuotaProviderKind,
        remaining: Int
    ) -> AccountQuota {
        AccountQuota(
            id: id,
            displayName: id,
            provider: provider,
            windows: [
                QuotaWindowSample(
                    accountID: id,
                    accountDisplayName: id,
                    provider: provider,
                    kind: .fiveHour,
                    remainingPercent: remaining
                )
            ]
        )
    }
}
