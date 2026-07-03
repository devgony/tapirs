import Foundation
import ServiceManagement

enum LaunchAtLoginController {
    static func apply(enabled: Bool) {
        guard #available(macOS 13.0, *) else {
            return
        }

        let service = SMAppService.mainApp

        do {
            if enabled, service.status != .enabled {
                try service.register()
            } else if enabled == false, service.status == .enabled {
                try service.unregister()
            }
        } catch {
            NSLog("Tapirs launch-at-login update failed: \(error.localizedDescription)")
        }
    }
}
