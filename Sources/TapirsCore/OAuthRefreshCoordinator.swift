import Foundation

struct OAuthRefreshOutcome: Sendable {
    var credentials: DirectCredentials
    var warning: String?

    init(credentials: DirectCredentials, warning: String? = nil) {
        self.credentials = credentials
        self.warning = warning
    }
}

/// Claude and Codex rotate the refresh token on every successful refresh, so two
/// triggers that start from the same stored token make the second request fail
/// with `invalid_grant`. Tapirs refreshes from several independent triggers, so
/// concurrent callers join one in-flight refresh per account instead of each
/// spending the same token.
actor OAuthRefreshCoordinator {
    static let shared = OAuthRefreshCoordinator()

    private var inFlight: [String: Task<OAuthRefreshOutcome, Error>] = [:]
    private(set) var coalescedRefreshCount = 0

    init() {}

    func refresh(
        accountID: String,
        operation: @escaping @Sendable () async throws -> OAuthRefreshOutcome
    ) async throws -> OAuthRefreshOutcome {
        if let existing = inFlight[accountID] {
            coalescedRefreshCount += 1
            return try await existing.value
        }

        let task = Task { try await operation() }
        inFlight[accountID] = task

        // Must stay below the early return so only the starting caller clears the
        // entry; a joining caller would otherwise drop a later refresh.
        defer { inFlight[accountID] = nil }

        return try await task.value
    }
}
