import Combine
import Foundation
import TapirsCore

@MainActor
final class QuotaStore: ObservableObject {
    @Published private(set) var config: TapirsConfig
    @Published private(set) var snapshot: QuotaSnapshot
    @Published private(set) var isRefreshing = false
    @Published private(set) var authenticatingAccountID: String?
    @Published private(set) var authMessage: String?
    @Published private(set) var claudeCodeLiveAccountID: String?
    @Published private(set) var openCodeLiveEnabled = false

    private let configManager: ConfigManager
    private let notifier: UserNotificationQuotaNotifier
    private let persistence: NotificationLevelPersistence
    private let claudeLiveUsageStore: ClaudeLiveUsageStore?
    private let claudeStatusLineManager: ClaudeStatusLineSettingsManager?
    private let openCodePluginManager: OpenCodePluginSettingsManager?
    private var tracker: QuotaNotificationTracker
    private var refreshingProviders: Set<QuotaProviderKind> = []
    private var lastRefreshStartedAt: [QuotaProviderKind: Date] = [:]
    private var nextAllowedRefreshAt: [QuotaProviderKind: Date] = [:]
    private var claudeThrottleFailureCount = 0
    private var claudeLiveUsageObserver: NSObjectProtocol?
    private var openCodeActivityObserver: NSObjectProtocol?

    init(
        configManager: ConfigManager,
        initialConfig: TapirsConfig,
        notifier: UserNotificationQuotaNotifier = UserNotificationQuotaNotifier(),
        persistence: NotificationLevelPersistence = NotificationLevelPersistence(),
        claudeLiveUsageStore: ClaudeLiveUsageStore? = try? ClaudeLiveUsageStore(),
        claudeStatusLineManager: ClaudeStatusLineSettingsManager? = try? ClaudeStatusLineSettingsManager(),
        openCodePluginManager: OpenCodePluginSettingsManager? = try? OpenCodePluginSettingsManager()
    ) {
        self.configManager = configManager
        self.config = initialConfig
        self.snapshot = .empty()
        self.notifier = notifier
        self.persistence = persistence
        self.claudeLiveUsageStore = claudeLiveUsageStore
        self.claudeStatusLineManager = claudeStatusLineManager
        self.openCodePluginManager = openCodePluginManager
        self.claudeCodeLiveAccountID = claudeStatusLineManager?.installedAccountID()
        self.openCodeLiveEnabled = openCodePluginManager?.isInstalled() ?? false
        self.tracker = QuotaNotificationTracker(
            thresholds: initialConfig.thresholds,
            levels: persistence.load()
        )
        observeClaudeLiveUsage()
        observeOpenCodeActivity()
        loadRecentClaudeLiveUsage()
    }

    func reloadConfigAndRefresh(
        providers: Set<QuotaProviderKind>? = nil,
        minimumInterval: TimeInterval = 0,
        force: Bool = false
    ) {
        reloadConfig()
        refresh(providers: providers, minimumInterval: minimumInterval, force: force)
    }

    func addAccount(provider: QuotaProviderKind) {
        guard provider == .claude || provider == .codex else {
            return
        }

        config.accounts.append(makeManagedAccount(provider: provider))
        saveConfig()
        refresh(providers: [provider], force: true)
    }

    func removeAccount(id: String) {
        if claudeCodeLiveAccountID == id {
            setClaudeCodeLiveUpdates(accountID: id, enabled: false)
        }

        config.accounts.removeAll { $0.id == id }

        if let trayWindowID = config.trayWindowID, trayWindowID.hasPrefix("\(id):") {
            config.trayWindowID = nil
        }

        saveConfig()
        applyConfigToSnapshot()
    }

    func moveAccounts(from source: IndexSet, to destination: Int) {
        config.accounts.moveElements(fromOffsets: source, toOffset: destination)
        saveConfig()
        applyConfigToSnapshot()
    }

    func renameAccount(id: String, accountName: String) {
        guard let index = config.accounts.firstIndex(where: { $0.id == id }) else {
            return
        }

        config.accounts[index].setAccountName(accountName)
        saveConfig()
        applyConfigToSnapshot()
    }

    func setAccountEnabled(id: String, enabled: Bool) {
        guard let index = config.accounts.firstIndex(where: { $0.id == id }) else {
            return
        }

        config.accounts[index].enabled = enabled
        saveConfig()

        if enabled {
            refresh(providers: [config.accounts[index].provider], force: true)
        } else {
            applyConfigToSnapshot()
        }
    }

    func refresh(
        providers: Set<QuotaProviderKind>? = nil,
        minimumInterval: TimeInterval = 0,
        force: Bool = false,
        now: Date = Date()
    ) {
        let enabledProviders = Set(config.accounts.filter(\.enabled).map(\.provider))
        var requestedProviders = providers.map { $0.intersection(enabledProviders) } ?? enabledProviders
        requestedProviders.subtract(refreshingProviders)

        if force == false {
            requestedProviders = requestedProviders.filter { provider in
                if let nextAllowed = nextAllowedRefreshAt[provider], now < nextAllowed {
                    return false
                }

                guard minimumInterval > 0,
                      let lastStartedAt = lastRefreshStartedAt[provider] else {
                    return true
                }

                return now.timeIntervalSince(lastStartedAt) >= minimumInterval
            }
        }

        guard requestedProviders.isEmpty == false else {
            return
        }

        for provider in requestedProviders {
            lastRefreshStartedAt[provider] = now
        }
        refreshingProviders.formUnion(requestedProviders)
        isRefreshing = true
        let activeConfig = config

        Task { [weak self] in
            let service = QuotaRefreshService(config: activeConfig)
            let newSnapshot = await service.refresh(providers: requestedProviders, now: now)

            guard let self else {
                return
            }

            self.snapshot = self.snapshot.merging(
                newSnapshot,
                replacingProviders: requestedProviders,
                accountOrder: self.config.accounts.map(\.id)
            )
            self.applyConfigToSnapshot()
            self.updateClaudeCooldown(from: newSnapshot, now: Date())
            self.refreshingProviders.subtract(requestedProviders)
            self.isRefreshing = self.refreshingProviders.isEmpty == false
            self.deliverNotifications(for: self.snapshot)
        }
    }

    func refreshAtLaunch() {
        refresh(force: true)
    }

    func manualRefresh() {
        reloadConfig()
        refresh(providers: [.codex, .localSnapshot, .mock], force: true)
        refresh(
            providers: [.claude],
            minimumInterval: claudeAPIMinimumInterval
        )
    }

    func refreshWhenPopoverOpens() {
        refresh(providers: [.codex], force: true)
        refresh(
            providers: [.claude],
            minimumInterval: claudeAPIMinimumInterval
        )
    }

    func refreshAfterCodexActivity() {
        refresh(providers: [.codex], minimumInterval: 10)
    }

    func refreshAfterOpenCodeActivity() {
        refresh(providers: [.codex], minimumInterval: 10)
        refresh(
            providers: [.claude],
            minimumInterval: claudeAPIMinimumInterval
        )
    }

    func scheduledCodexRefresh() {
        refresh(providers: [.codex], minimumInterval: 30)
    }

    func scheduledFallbackRefresh() {
        reloadConfigAndRefresh(
            providers: [.claude, .localSnapshot, .mock],
            minimumInterval: claudeAPIMinimumInterval
        )
    }

    func hasEnabledAccount(provider: QuotaProviderKind) -> Bool {
        config.accounts.contains { $0.provider == provider && $0.enabled }
    }

    func setClaudeCodeLiveUpdates(accountID: String, enabled: Bool) {
        guard let manager = claudeStatusLineManager else {
            authMessage = "Claude Code live updates are unavailable"
            return
        }

        do {
            if enabled {
                guard let account = config.accounts.first(where: {
                    $0.id == accountID && $0.provider == .claude
                }), let executableURL = Bundle.main.executableURL else {
                    return
                }

                try manager.install(accountID: accountID, executableURL: executableURL)
                claudeCodeLiveAccountID = accountID
                authMessage = "\(account.displayTitle) Claude Code live updates enabled"
            } else if claudeCodeLiveAccountID == accountID {
                try manager.uninstall()
                claudeCodeLiveAccountID = nil
                authMessage = "Claude Code live updates disabled"
            }
        } catch {
            authMessage = "Claude Code live updates: \(error.localizedDescription)"
        }
    }

    func setOpenCodeLiveUpdates(enabled: Bool) {
        guard let manager = openCodePluginManager else {
            authMessage = "OpenCode live updates are unavailable"
            return
        }

        do {
            if enabled {
                guard let executableURL = Bundle.main.executableURL else {
                    throw OpenCodePluginSettingsError.missingExecutable
                }

                try manager.install(executableURL: executableURL)
                openCodeLiveEnabled = true
                authMessage = "OpenCode live updates enabled; restart OpenCode if it is running"
            } else {
                try manager.uninstall()
                openCodeLiveEnabled = false
                authMessage = "OpenCode live updates disabled"
            }
        } catch {
            openCodeLiveEnabled = manager.isInstalled()
            authMessage = "OpenCode live updates: \(error.localizedDescription)"
        }
    }

    func selectTrayWindow(id: String?) {
        config.trayWindowID = id

        saveConfig()
    }

    private func saveConfig() {
        do {
            try configManager.save(config)
        } catch {
            NSLog("Tapirs could not save config: \(error.localizedDescription)")
        }
    }

    func toggleTrayWindow(id: String) {
        selectTrayWindow(id: config.trayWindowID == id ? nil : id)
    }

    func connectOAuth(accountID: String) {
        guard authenticatingAccountID == nil,
              let account = config.accounts.first(where: { $0.id == accountID }) else {
            return
        }

        authenticatingAccountID = accountID
        authMessage = "Opening \(account.displayTitle) sign in"

        Task {
            do {
                let token = try await OAuthLoginCoordinator().login(account: account)

                await MainActor.run {
                    let displayTitle = self.applyOAuthAccountName(
                        token.accountName,
                        toAccountID: accountID
                    ) ?? account.displayTitle

                    self.authenticatingAccountID = nil
                    self.authMessage = "\(displayTitle) connected"
                    self.reloadConfigAndRefresh(
                        providers: [account.provider],
                        force: true
                    )
                }
            } catch {
                await MainActor.run {
                    self.authenticatingAccountID = nil
                    self.authMessage = "\(account.displayTitle): \(error.localizedDescription)"
                }
            }
        }
    }

    private func applyOAuthAccountName(_ accountName: String?, toAccountID accountID: String) -> String? {
        guard let accountName,
              let index = config.accounts.firstIndex(where: { $0.id == accountID }) else {
            return nil
        }

        config.accounts[index].setAccountName(accountName)
        saveConfig()
        applyConfigToSnapshot()
        return config.accounts[index].displayTitle
    }

    private func reloadConfig() {
        do {
            config = try configManager.loadOrCreate()
            tracker.updateThresholds(config.thresholds)
            LaunchAtLoginController.apply(enabled: config.launchAtLogin)
        } catch {
            NSLog("Tapirs could not reload config: \(error.localizedDescription)")
        }
    }

    private func observeClaudeLiveUsage() {
        guard claudeLiveUsageStore != nil else {
            return
        }

        claudeLiveUsageObserver = DistributedNotificationCenter.default().addObserver(
            forName: ClaudeLiveUsageStore.notificationName,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let accountID = notification.object as? String else {
                return
            }

            Task { @MainActor [weak self] in
                self?.applyClaudeLiveUsage(accountID: accountID)
            }
        }
    }

    private func observeOpenCodeActivity() {
        guard openCodePluginManager != nil else {
            return
        }

        openCodeActivityObserver = DistributedNotificationCenter.default().addObserver(
            forName: OpenCodePluginSettingsManager.notificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAfterOpenCodeActivity()
            }
        }
    }

    private func loadRecentClaudeLiveUsage(now: Date = Date()) {
        for account in config.accounts where account.enabled && account.provider == .claude {
            applyClaudeLiveUsage(accountID: account.id, now: now, maximumAge: 900)
        }
    }

    private func applyClaudeLiveUsage(
        accountID: String,
        now: Date = Date(),
        maximumAge: TimeInterval? = nil
    ) {
        guard let store = claudeLiveUsageStore,
              let account = config.accounts.first(where: {
                  $0.id == accountID && $0.provider == .claude && $0.enabled
              }),
              let quota = try? store.quota(for: account, now: now, maximumAge: maximumAge),
              isNewerLiveQuota(quota) else {
            return
        }

        snapshot = snapshot.mergingKnownWindows(from: quota)
        applyConfigToSnapshot()
        deliverNotifications(for: snapshot)
    }

    private func isNewerLiveQuota(_ quota: AccountQuota) -> Bool {
        let incomingObservation = quota.windows.compactMap(\.observedAt).max()
        let existingObservation = snapshot.accounts
            .first { $0.id == quota.id }?
            .windows
            .filter { incomingWindowKinds(quota).contains($0.kind) }
            .compactMap(\.observedAt)
            .max()

        guard let incomingObservation, let existingObservation else {
            return true
        }
        return incomingObservation >= existingObservation
    }

    private func incomingWindowKinds(_ quota: AccountQuota) -> Set<QuotaWindowKind> {
        Set(quota.windows.map(\.kind))
    }

    private func updateClaudeCooldown(from refreshedSnapshot: QuotaSnapshot, now: Date) {
        let receivedThrottleResponse = refreshedSnapshot.accounts.contains { account in
            guard account.provider == .claude, let errorMessage = account.errorMessage else {
                return false
            }
            return errorMessage.contains("HTTP 422") || errorMessage.contains("HTTP 429")
        }

        if receivedThrottleResponse {
            claudeThrottleFailureCount = min(claudeThrottleFailureCount + 1, 3)
            let multiplier = TimeInterval(1 << (claudeThrottleFailureCount - 1))
            let cooldown = min(
                3_600,
                max(900, config.refreshIntervalSeconds) * multiplier
            )
            nextAllowedRefreshAt[.claude] = now.addingTimeInterval(
                cooldown
            )
        } else if refreshedSnapshot.accounts.contains(where: { $0.provider == .claude }) {
            claudeThrottleFailureCount = 0
            nextAllowedRefreshAt[.claude] = nil
        }
    }

    private var claudeAPIMinimumInterval: TimeInterval {
        max(TapirsConfig.defaultRefreshIntervalSeconds, config.refreshIntervalSeconds)
    }

    private func deliverNotifications(for snapshot: QuotaSnapshot) {
        var updatedTracker = tracker
        let events = updatedTracker.events(for: snapshot)
        tracker = updatedTracker
        persistence.save(updatedTracker.levels)
        notifier.send(events)
    }

    private func makeManagedAccount(provider: QuotaProviderKind) -> AccountConfig {
        let id = uniqueAccountID(prefix: provider.rawValue)
        let accountName = suggestedAccountName(provider: provider)
        let authPath = "~/Library/Application Support/Tapirs/\(id)-auth.json"

        let directConfig: DirectQuotaConfig
        switch provider {
        case .claude:
            directConfig = DirectQuotaConfig(authPath: authPath)
        case .codex:
            directConfig = DirectQuotaConfig(authPaths: [authPath])
        case .localSnapshot, .mock:
            directConfig = DirectQuotaConfig()
        }

        return AccountConfig(
            id: id,
            provider: provider,
            displayName: accountName,
            snapshotPath: "~/Library/Application Support/Tapirs/\(id)-quota.json",
            direct: directConfig
        )
    }

    private func uniqueAccountID(prefix: String) -> String {
        var id: String

        repeat {
            let suffix = UUID().uuidString
                .lowercased()
                .prefix(8)
            id = "\(prefix)-\(suffix)"
        } while config.accounts.contains { $0.id == id }

        return id
    }

    private func suggestedAccountName(provider: QuotaProviderKind) -> String {
        let count = config.accounts.filter { $0.provider == provider }.count + 1
        return count == 1 ? "Personal" : "Account \(count)"
    }

    private func applyConfigToSnapshot() {
        let activeAccounts = config.accounts.filter(\.enabled)
        let accountByID = Dictionary(activeAccounts.map { ($0.id, $0) }) { first, _ in first }
        let orderByID = Dictionary(activeAccounts.enumerated().map { ($0.element.id, $0.offset) }) { first, _ in first }

        snapshot.accounts = snapshot.accounts
            .compactMap { quota in
                guard let account = accountByID[quota.id] else {
                    return nil
                }

                var updatedQuota = quota
                updatedQuota.displayName = account.displayTitle
                updatedQuota.windows = updatedQuota.windows.map { window in
                    var updatedWindow = window
                    updatedWindow.accountDisplayName = account.displayTitle
                    return updatedWindow
                }
                return updatedQuota
            }
            .sorted { lhs, rhs in
                (orderByID[lhs.id] ?? Int.max) < (orderByID[rhs.id] ?? Int.max)
            }
    }
}

private extension Array {
    mutating func moveElements(fromOffsets source: IndexSet, toOffset destination: Int) {
        let movingElements = source.map { self[$0] }
        let sourceSet = Set(source)
        var remainingElements = enumerated()
            .filter { sourceSet.contains($0.offset) == false }
            .map(\.element)
        let removedBeforeDestination = source.filter { $0 < destination }.count
        let insertionIndex = Swift.max(
            0,
            Swift.min(destination - removedBeforeDestination, remainingElements.count)
        )

        remainingElements.insert(contentsOf: movingElements, at: insertionIndex)
        self = remainingElements
    }
}
