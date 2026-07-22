import Foundation
import TapirsCore

enum OpenCodeSessionIdleCommand {
    static func runIfRequested(arguments: [String] = CommandLine.arguments) -> Bool {
        guard arguments.dropFirst().first == "opencode-session-idle" else {
            return false
        }

        DistributedNotificationCenter.default().post(
            name: OpenCodePluginSettingsManager.notificationName,
            object: nil,
            userInfo: nil
        )
        return true
    }
}
