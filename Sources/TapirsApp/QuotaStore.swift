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

    private let configManager: ConfigManager
    private let notifier: UserNotificationQuotaNotifier
    private let persistence: NotificationLevelPersistence
    private var tracker: QuotaNotificationTracker

    init(
        configManager: ConfigManager,
        initialConfig: TapirsConfig,
        notifier: UserNotificationQuotaNotifier = UserNotificationQuotaNotifier(),
        persistence: NotificationLevelPersistence = NotificationLevelPersistence()
    ) {
        self.configManager = configManager
        self.config = initialConfig
        self.snapshot = .empty()
        self.notifier = notifier
        self.persistence = persistence
        self.tracker = QuotaNotificationTracker(
            thresholds: initialConfig.thresholds,
            levels: persistence.load()
        )
    }

    func reloadConfigAndRefresh() {
        do {
            config = try configManager.loadOrCreate()
            tracker.updateThresholds(config.thresholds)
            LaunchAtLoginController.apply(enabled: config.launchAtLogin)
        } catch {
            NSLog("Tapirs could not reload config: \(error.localizedDescription)")
        }

        refresh()
    }

    func addAccount(provider: QuotaProviderKind) {
        guard provider == .claude || provider == .codex else {
            return
        }

        config.accounts.append(makeManagedAccount(provider: provider))
        saveConfig()
        refresh()
    }

    func removeAccount(id: String) {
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
            refresh()
        } else {
            applyConfigToSnapshot()
        }
    }

    func refresh() {
        guard isRefreshing == false else {
            return
        }

        isRefreshing = true
        let activeConfig = config

        Task {
            let service = QuotaRefreshService(config: activeConfig)
            let newSnapshot = await service.refresh()

            await MainActor.run {
                self.snapshot = newSnapshot
                self.isRefreshing = false

                var updatedTracker = self.tracker
                let events = updatedTracker.events(for: newSnapshot)
                self.tracker = updatedTracker
                self.persistence.save(updatedTracker.levels)
                self.notifier.send(events)
            }
        }
    }

    func shouldRefreshWhenPopoverOpens(now: Date = Date()) -> Bool {
        guard let refreshedAt = snapshot.refreshedAt else {
            return true
        }

        let refreshAge = max(config.staleAfterSeconds, config.refreshIntervalSeconds)
        return now.timeIntervalSince(refreshedAt) > refreshAge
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
                    self.reloadConfigAndRefresh()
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
