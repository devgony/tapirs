import Foundation
import TapirsCore

final class NotificationLevelPersistence {
    private let key: String
    private let userDefaults: UserDefaults

    init(
        key: String = "tapirs.notification.levels.v1",
        userDefaults: UserDefaults = .standard
    ) {
        self.key = key
        self.userDefaults = userDefaults
    }

    func load() -> [String: QuotaLevel] {
        guard let rawLevels = userDefaults.dictionary(forKey: key) as? [String: String] else {
            return [:]
        }

        return rawLevels.reduce(into: [:]) { result, pair in
            result[pair.key] = QuotaLevel(rawValue: pair.value)
        }
    }

    func save(_ levels: [String: QuotaLevel]) {
        let rawLevels = levels.mapValues(\.rawValue)
        userDefaults.set(rawLevels, forKey: key)
    }
}
