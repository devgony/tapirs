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

        do {
            try configManager.save(config)
        } catch {
            NSLog("Tapirs could not save tray selection: \(error.localizedDescription)")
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
        authMessage = "Opening \(account.displayName) sign in"

        Task {
            do {
                try await OAuthLoginCoordinator().login(account: account)

                await MainActor.run {
                    self.authenticatingAccountID = nil
                    self.authMessage = "\(account.displayName) connected"
                    self.reloadConfigAndRefresh()
                }
            } catch {
                await MainActor.run {
                    self.authenticatingAccountID = nil
                    self.authMessage = "\(account.displayName): \(error.localizedDescription)"
                }
            }
        }
    }
}
