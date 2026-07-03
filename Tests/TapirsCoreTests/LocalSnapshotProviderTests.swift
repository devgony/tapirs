import XCTest
@testable import TapirsCore

final class LocalSnapshotProviderTests: XCTestCase {
    func testReadsTapirsSnapshotFormat() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let snapshotURL = directory.appendingPathComponent("codex-b.json")

        let json = """
        {
          "observedAt": "2026-07-04T11:00:00Z",
          "windows": {
            "5h": {
              "remainingPercent": 9,
              "resetAt": "2026-07-04T20:05:00Z"
            },
            "1w": {
              "remaining_percent": 31,
              "reset_at": "2026-07-10T00:00:00Z"
            }
          }
        }
        """
        try json.data(using: .utf8)?.write(to: snapshotURL)

        let provider = LocalSnapshotProvider()
        let account = AccountConfig(
            id: "codex-b",
            provider: .codex,
            displayName: "Codex B",
            snapshotPath: snapshotURL.path
        )

        let quota = await provider.quota(for: account)

        XCTAssertNil(quota.errorMessage)
        XCTAssertEqual(quota.windows.first { $0.kind == .fiveHour }?.remainingPercent, 9)
        XCTAssertEqual(quota.windows.first { $0.kind == .weekly }?.remainingPercent, 31)
        XCTAssertNotNil(quota.windows.first { $0.kind == .fiveHour }?.resetAt)
    }

    func testMissingSnapshotProducesUnknownWindows() async {
        let provider = LocalSnapshotProvider()
        let account = AccountConfig(
            id: "codex-a",
            provider: .codex,
            displayName: "Codex A",
            snapshotPath: "/tmp/tapirs-missing-\(UUID().uuidString).json"
        )

        let quota = await provider.quota(for: account)

        XCTAssertEqual(quota.errorMessage, "Snapshot not found")
        XCTAssertEqual(quota.windows.count, 2)
        XCTAssertTrue(quota.windows.allSatisfy { $0.remainingPercent == nil })
    }
}
