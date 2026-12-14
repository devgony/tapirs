import XCTest
@testable import TapirsCore

final class FlexibleQuotaParserTests: XCTestCase {
    func testParsesCodexRateLimits() throws {
        let data = """
        {
          "rateLimits": [
            {
              "limitId": "session",
              "limitName": "Current session",
              "usedPercent": 91,
              "windowDurationMins": 300,
              "resetsAt": "2026-07-04T20:05:00Z"
            },
            {
              "limitId": "weekly",
              "limitName": "Current week",
              "usedPercent": 69,
              "windowDurationMins": 10080,
              "resetsAt": "2026-07-10T00:00:00Z"
            }
          ]
        }
        """.data(using: .utf8)!
        let account = AccountConfig(id: "codex-a", provider: .codex, displayName: "Codex A")

        let parsed = try FlexibleQuotaParser.parse(
            data: data,
            account: account,
            observedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(parsed.parsedWindowCount, 2)
        XCTAssertEqual(parsed.windows.first { $0.kind == .fiveHour }?.remainingPercent, 9)
        XCTAssertEqual(parsed.windows.first { $0.kind == .weekly }?.remainingPercent, 31)
        XCTAssertNotNil(parsed.windows.first { $0.kind == .fiveHour }?.resetAt)
    }

    func testParsesClaudeRateLimits() throws {
        let data = """
        {
          "rate_limits": [
            {
              "rateLimitType": "five_hour",
              "remainingPercent": 82,
              "resetsAt": "2026-07-04T14:20:00Z"
            },
            {
              "rateLimitType": "seven_day_sonnet",
              "remainingPercent": 41,
              "resetsAt": "2026-07-08T00:00:00Z"
            }
          ]
        }
        """.data(using: .utf8)!
        let account = AccountConfig(id: "claude", provider: .claude, displayName: "Claude")

        let parsed = try FlexibleQuotaParser.parse(
            data: data,
            account: account,
            observedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(parsed.parsedWindowCount, 2)
        XCTAssertEqual(parsed.windows.first { $0.kind == .fiveHour }?.remainingPercent, 82)
        XCTAssertEqual(parsed.windows.first { $0.kind == .weekly }?.remainingPercent, 41)
    }

    func testParsesClaudeOAuthUsageUtilization() throws {
        let data = """
        {
          "five_hour": {
            "utilization": 36.0,
            "resets_at": "2026-07-04T17:09:59.662457+00:00",
            "limit_dollars": null,
            "used_dollars": null,
            "remaining_dollars": null
          },
          "seven_day": {
            "utilization": 31.0,
            "resets_at": "2026-07-07T09:59:59.662477+00:00",
            "limit_dollars": null,
            "used_dollars": null,
            "remaining_dollars": null
          }
        }
        """.data(using: .utf8)!
        let account = AccountConfig(id: "claude", provider: .claude, displayName: "Claude")

        let parsed = try FlexibleQuotaParser.parse(
            data: data,
            account: account,
            observedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(parsed.parsedWindowCount, 2)
        XCTAssertEqual(parsed.windows.first { $0.kind == .fiveHour }?.remainingPercent, 64)
        XCTAssertEqual(parsed.windows.first { $0.kind == .weekly }?.remainingPercent, 69)
        let weeklyReset = try XCTUnwrap(parsed.windows.first { $0.kind == .weekly }?.resetAt)
        XCTAssertEqual(
            weeklyReset.timeIntervalSince1970,
            1_783_418_399.662477,
            accuracy: 0.001
        )
    }

    func testClaudeWeeklyQuotaIgnoresClientUsageShares() throws {
        let data = Data("""
        {
          "seven_day": { "utilization": 38, "resets_at": 1785000000 },
          "seven_day_breakdown": {
            "rows": [
              { "display_name": "Claude Code", "percent": 100, "percent_of_limit": 38 }
            ]
          },
          "limits": [
            { "kind": "weekly_all", "percent": 38, "resets_at": 1785000000 },
            { "kind": "weekly_scoped", "percent": 61, "scope": { "model": { "display_name": "Fable" } } }
          ]
        }
        """.utf8)
        let account = AccountConfig(id: "claude", provider: .claude, displayName: "Claude")

        let parsed = try FlexibleQuotaParser.parse(data: data, account: account, observedAt: Date())
        let weekly = try XCTUnwrap(parsed.windows.first { $0.kind == .weekly })

        XCTAssertEqual(weekly.remainingPercent, 62)
        XCTAssertEqual(weekly.resetAt, Date(timeIntervalSince1970: 1_785_000_000))
        XCTAssertEqual(parsed.windows.first { $0.kind == .fable }?.remainingPercent, 39)
    }

    func testClaudeBreakdownAloneDoesNotSupplyWeeklyQuota() throws {
        let data = Data("""
        { "seven_day_breakdown": { "rows": [{ "percent": 80 }, { "percent": 20 }] } }
        """.utf8)
        let account = AccountConfig(id: "claude", provider: .claude, displayName: "Claude")

        let parsed = try FlexibleQuotaParser.parse(data: data, account: account, observedAt: Date())

        XCTAssertEqual(parsed.parsedWindowCount, 0)
        XCTAssertNil(parsed.windows.first { $0.kind == .weekly }?.remainingPercent)
    }

    func testParsesClaudeFableScopedLimit() throws {
        let data = """
        {
          "limits": [
            {
              "kind": "weekly_scoped",
              "group": "weekly",
              "percent": 3,
              "severity": "normal",
              "resets_at": "2026-07-07T10:00:00.365523+00:00",
              "scope": {
                "model": {
                  "display_name": "Fable"
                },
                "surface": null
              },
              "is_active": false
            }
          ]
        }
        """.data(using: .utf8)!
        let account = AccountConfig(id: "claude", provider: .claude, displayName: "Claude")

        let parsed = try FlexibleQuotaParser.parse(
            data: data,
            account: account,
            observedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(parsed.parsedWindowCount, 1)
        XCTAssertEqual(parsed.windows.map(\.kind), [.fiveHour, .weekly, .fable])
        XCTAssertEqual(parsed.windows.first { $0.kind == .fable }?.remainingPercent, 97)
        XCTAssertNil(parsed.windows.first { $0.kind == .fiveHour }?.remainingPercent)
        XCTAssertNil(parsed.windows.first { $0.kind == .weekly }?.remainingPercent)
    }

    func testParsesCodexRateLimitsByLimitID() throws {
        let data = """
        {
          "rateLimitsByLimitId": {
            "window_5h": {
              "used_percent": 10,
              "resets_at": "2026-07-04T15:00:00Z"
            },
            "window_1w": {
              "used_percent": 25,
              "resets_at": "2026-07-09T00:00:00Z"
            }
          }
        }
        """.data(using: .utf8)!
        let account = AccountConfig(id: "codex-b", provider: .codex, displayName: "Codex B")

        let parsed = try FlexibleQuotaParser.parse(
            data: data,
            account: account,
            observedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(parsed.windows.first { $0.kind == .fiveHour }?.remainingPercent, 90)
        XCTAssertEqual(parsed.windows.first { $0.kind == .weekly }?.remainingPercent, 75)
    }

    func testParsesCodexWhamUsageWindows() throws {
        let data = """
        {
          "rate_limit": {
            "allowed": true,
            "limit_reached": false,
            "primary_window": {
              "used_percent": 38,
              "limit_window_seconds": 18000,
              "reset_after_seconds": 11704,
              "reset_at": 1783186729
            },
            "secondary_window": {
              "used_percent": 28,
              "limit_window_seconds": 604800,
              "reset_after_seconds": 351589,
              "reset_at": 1783526614
            }
          }
        }
        """.data(using: .utf8)!
        let account = AccountConfig(id: "codex-a", provider: .codex, displayName: "Codex A")

        let parsed = try FlexibleQuotaParser.parse(
            data: data,
            account: account,
            observedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(parsed.parsedWindowCount, 2)
        XCTAssertEqual(parsed.windows.first { $0.kind == .fiveHour }?.remainingPercent, 62)
        XCTAssertEqual(parsed.windows.first { $0.kind == .weekly }?.remainingPercent, 72)
        XCTAssertEqual(
            parsed.windows.first { $0.kind == .fiveHour }?.resetAt,
            Date(timeIntervalSince1970: 1_783_186_729)
        )
    }

    func testCalculatesRemainingPercentFromUsageAndLimits() throws {
        let data = """
        {
          "rate_limits": {
            "five_hour": {
              "current_usage": 12,
              "max_usage": 48,
              "resets_at": "2026-07-04T14:20:00Z"
            },
            "seven_day": {
              "remaining": 125,
              "limit": 500,
              "resets_at": "2026-07-08T00:00:00Z"
            }
          }
        }
        """.data(using: .utf8)!
        let account = AccountConfig(id: "claude", provider: .claude, displayName: "Claude")

        let parsed = try FlexibleQuotaParser.parse(
            data: data,
            account: account,
            observedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(parsed.parsedWindowCount, 2)
        XCTAssertEqual(parsed.windows.first { $0.kind == .fiveHour }?.remainingPercent, 75)
        XCTAssertEqual(parsed.windows.first { $0.kind == .weekly }?.remainingPercent, 25)
    }

    func testParsesMillisecondResetTimestamp() throws {
        let data = """
        {
          "rateLimits": [
            {
              "limitId": "session",
              "remainingPercent": 50,
              "resetsAt": 1783180800000
            }
          ]
        }
        """.data(using: .utf8)!
        let account = AccountConfig(id: "codex-a", provider: .codex, displayName: "Codex A")

        let parsed = try FlexibleQuotaParser.parse(
            data: data,
            account: account,
            observedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(
            parsed.windows.first { $0.kind == .fiveHour }?.resetAt,
            Date(timeIntervalSince1970: 1_783_180_800)
        )
    }
}
