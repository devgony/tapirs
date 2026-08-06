import XCTest
@testable import TapirsCore

final class OAuthRefreshCoordinatorTests: XCTestCase {
    func testJoinedCallerReceivesTheFailure() async throws {
        let coordinator = OAuthRefreshCoordinator()
        let entered = AsyncSignal()
        let release = AsyncSignal()

        async let first = coordinator.refresh(accountID: "claude") {
            await entered.signal()
            await release.wait()
            throw OAuthLoginError.refreshTokenRejected("Refresh token expired")
        }

        await entered.wait()

        async let second = coordinator.refresh(accountID: "claude") {
            XCTFail("A joined caller must not run its own refresh")
            return OAuthRefreshOutcome(credentials: DirectCredentials())
        }

        let joined = await waitUntil { await coordinator.coalescedRefreshCount == 1 }
        await release.signal()

        var firstError: Error?
        var secondError: Error?

        do {
            _ = try await first
        } catch {
            firstError = error
        }

        do {
            _ = try await second
        } catch {
            secondError = error
        }

        XCTAssertTrue(joined)
        expectRefreshTokenRejected(firstError)
        expectRefreshTokenRejected(secondError)
    }

    func testFailedRefreshDoesNotBlockTheNextOne() async throws {
        let coordinator = OAuthRefreshCoordinator()
        var firstError: Error?

        do {
            _ = try await coordinator.refresh(accountID: "claude") {
                throw OAuthLoginError.refreshTokenRejected("Refresh token expired")
            }
        } catch {
            firstError = error
        }

        let outcome = try await coordinator.refresh(accountID: "claude") {
            OAuthRefreshOutcome(credentials: DirectCredentials(accessToken: "fresh-access-token"))
        }

        expectRefreshTokenRejected(firstError)
        XCTAssertEqual(outcome.credentials.accessToken, "fresh-access-token")
    }

    func testRefreshesForDifferentAccountsDoNotCoalesce() async throws {
        let coordinator = OAuthRefreshCoordinator()
        let entered = AsyncSignal()
        let release = AsyncSignal()

        async let first = coordinator.refresh(accountID: "claude") {
            await entered.signal()
            await release.wait()
            return OAuthRefreshOutcome(credentials: DirectCredentials(accessToken: "claude-token"))
        }

        await entered.wait()
        let second = try await coordinator.refresh(accountID: "codex-a") {
            OAuthRefreshOutcome(credentials: DirectCredentials(accessToken: "codex-token"))
        }
        await release.signal()
        let firstOutcome = try await first
        let coalesced = await coordinator.coalescedRefreshCount

        XCTAssertEqual(second.credentials.accessToken, "codex-token")
        XCTAssertEqual(firstOutcome.credentials.accessToken, "claude-token")
        XCTAssertEqual(coalesced, 0)
    }

    private func expectRefreshTokenRejected(
        _ error: Error?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let error else {
            return XCTFail(
                "Expected refreshTokenRejected but the refresh succeeded",
                file: file,
                line: line
            )
        }

        guard let loginError = error as? OAuthLoginError,
              case .refreshTokenRejected = loginError else {
            return XCTFail("Expected refreshTokenRejected but got \(error)", file: file, line: line)
        }
    }
}

func waitUntil(
    timeout: TimeInterval = 2,
    _ condition: @Sendable () async -> Bool
) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)

    while Date() < deadline {
        if await condition() {
            return true
        }

        await Task.yield()
    }

    return false
}

actor AsyncSignal {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isSignaled = false

    func wait() async {
        guard isSignaled == false else {
            return
        }

        await withCheckedContinuation { waiters.append($0) }
    }

    func signal() {
        isSignaled = true
        let resumed = waiters
        waiters.removeAll()
        resumed.forEach { $0.resume() }
    }
}
