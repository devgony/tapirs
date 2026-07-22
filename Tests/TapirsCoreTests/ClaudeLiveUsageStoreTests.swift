import XCTest
@testable import TapirsCore

final class ClaudeLiveUsageStoreTests: XCTestCase {
    func testParsesClaudeStatusLineRateLimits() throws {
        let observedAt = Date(timeIntervalSince1970: 1_784_720_000)
        let data = Data(
            """
            {
              "rate_limits": {
                "five_hour": {
                  "used_percentage": 37,
                  "resets_at": 1784730000
                },
                "seven_day": {
                  "used_percentage": 26,
                  "resets_at": 1785000000
                }
              }
            }
            """.utf8
        )
        let account = AccountConfig(
            id: "claude-personal",
            provider: .claude,
            displayName: "Personal"
        )

        let quota = try XCTUnwrap(
            ClaudeLiveUsageStore.quota(
                from: data,
                account: account,
                observedAt: observedAt
            )
        )

        XCTAssertEqual(quota.windows.first { $0.kind == .fiveHour }?.remainingPercent, 63)
        XCTAssertEqual(quota.windows.first { $0.kind == .weekly }?.remainingPercent, 74)
        XCTAssertEqual(
            quota.windows.first { $0.kind == .fiveHour }?.resetAt,
            Date(timeIntervalSince1970: 1_784_730_000)
        )
        XCTAssertTrue(quota.windows.allSatisfy { $0.observedAt == observedAt })
    }

    func testIngestPersistsOnlyPayloadsWithRateLimits() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        let store = try ClaudeLiveUsageStore(directoryURL: directory)

        let ignored = try store.ingest(Data("{\"model\":{}}".utf8), accountID: "claude")
        XCTAssertFalse(ignored)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.snapshotURL(for: "claude").path))

        let accepted = try store.ingest(
            Data(
                """
                {"rate_limits":{"five_hour":{"used_percentage":12}}}
                """.utf8
            ),
            accountID: "claude"
        )
        XCTAssertTrue(accepted)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.snapshotURL(for: "claude").path))
    }

    func testIgnoresSnapshotOlderThanMaximumAge() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }
        let store = try ClaudeLiveUsageStore(directoryURL: directory)
        let now = Date(timeIntervalSince1970: 1_784_720_000)
        let account = AccountConfig(id: "claude", provider: .claude, displayName: "Claude")

        try store.ingest(
            Data("{\"rate_limits\":{\"five_hour\":{\"used_percentage\":12}}}".utf8),
            accountID: account.id,
            observedAt: now.addingTimeInterval(-1_000)
        )
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-1_000)],
            ofItemAtPath: store.snapshotURL(for: account.id).path
        )

        XCTAssertNil(try store.quota(for: account, now: now, maximumAge: 900))
    }
}
