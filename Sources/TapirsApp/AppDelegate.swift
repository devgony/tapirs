import AppKit
import TapirsCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let configManager: ConfigManager
        let config: TapirsConfig

        do {
            configManager = try ConfigManager()
            config = try configManager.loadOrCreate()
        } catch {
            NSLog("Tapirs could not load config: \(error.localizedDescription)")
            return
        }

        LaunchAtLoginController.apply(enabled: config.launchAtLogin)

        let store = QuotaStore(configManager: configManager, initialConfig: config)
        statusBarController = StatusBarController(store: store)
        statusBarController?.start()
    }
}
