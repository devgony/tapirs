import Foundation
import TapirsCore
import UserNotifications

final class UserNotificationQuotaNotifier {
    init() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func send(_ events: [QuotaNotificationEvent]) {
        for event in events {
            let content = UNMutableNotificationContent()
            content.title = title(for: event)
            content.body = body(for: event)
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: "tapirs.\(event.windowID).\(UUID().uuidString)",
                content: content,
                trigger: nil
            )

            UNUserNotificationCenter.current().add(request)
        }
    }

    private func title(for event: QuotaNotificationEvent) -> String {
        switch event {
        case .threshold(_, let level):
            switch level {
            case .warning:
                return "Tapirs warning"
            case .critical:
                return "Tapirs critical"
            case .exhausted:
                return "Tapirs quota exhausted"
            case .unknown, .normal:
                return "Tapirs quota update"
            }
        case .reset:
            return "Tapirs quota reset"
        }
    }

    private func body(for event: QuotaNotificationEvent) -> String {
        switch event {
        case .threshold(let window, let level):
            let remaining = window.remainingPercent.map { "\($0)%" } ?? "--"
            return "\(window.accountDisplayName) \(window.kind.displayName) is \(level.rawValue): \(remaining) left."
        case .reset(let window):
            let remaining = window.remainingPercent.map { "\($0)%" } ?? "--"
            return "\(window.accountDisplayName) \(window.kind.displayName) is available again: \(remaining) left."
        }
    }
}
