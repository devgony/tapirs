import Foundation
import Security

struct DirectCredentials: Equatable, Sendable {
    var accessToken: String?
    var refreshToken: String?
    var idToken: String?
    var expiresAt: Date?
    var accountID: String?
    var organizationID: String?
    var resolutionError: String?

    func shouldRefresh(now: Date = Date()) -> Bool {
        guard refreshToken != nil, let expiresAt else {
            return false
        }

        return expiresAt.timeIntervalSince(now) < 60
    }

    func applying(_ token: OAuthTokenResponse) -> DirectCredentials {
        var applied = self
        applied.accessToken = token.accessToken
        applied.refreshToken = token.refreshToken ?? refreshToken
        applied.idToken = token.idToken ?? idToken
        applied.expiresAt = token.expiresAt ?? expiresAt
        applied.accountID = token.accountID ?? accountID
        return applied
    }
}

protocol KeychainCredentialReading: Sendable {
    func password(service: String, account: String?) -> String?
}

struct KeychainCredentialReader: KeychainCredentialReading {
    func password(service: String, account: String?) -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        if let account {
            query[kSecAttrAccount as String] = account
        }

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }

        return String(data: data, encoding: .utf8)
    }
}

struct DirectCredentialResolver: Sendable {
    var environment: [String: String]
    var keychainReader: any KeychainCredentialReading

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        keychainReader: any KeychainCredentialReading = KeychainCredentialReader()
    ) {
        self.environment = environment
        self.keychainReader = keychainReader
    }

    func credentials(for account: AccountConfig, config: DirectQuotaConfig) -> DirectCredentials {
        var credentials = DirectCredentials()

        for name in config.environmentTokenNames ?? [] {
            if let token = environment[name]?.trimmingCharacters(in: .whitespacesAndNewlines),
               token.isEmpty == false {
                credentials.accessToken = normalizeBearerToken(token)
                break
            }
        }

        for path in credentialPaths(from: config) {
            let url = PathExpander.expandTilde(in: path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                continue
            }

            do {
                let object = try JSONDocumentLoader.load(url: url)
                if credentials.accessToken == nil {
                    credentials.accessToken = (
                        JSONPath.string(in: object, path: config.accessTokenPath)
                        ?? JSONPath.firstString(
                            in: object,
                            paths: ["accessToken", "access_token", "token"]
                        )
                    ).map(normalizeBearerToken)
                }

                credentials.refreshToken = credentials.refreshToken
                    ?? JSONPath.string(in: object, path: config.refreshTokenPath)
                    ?? JSONPath.firstString(in: object, paths: ["refreshToken", "refresh_token"])
                credentials.idToken = credentials.idToken
                    ?? JSONPath.string(in: object, path: config.idTokenPath)
                    ?? JSONPath.firstString(in: object, paths: ["idToken", "id_token"])
                credentials.expiresAt = credentials.expiresAt
                    ?? date(in: object, path: config.expiresAtPath)
                    ?? date(in: object, path: "expiresAt")
                    ?? date(in: object, path: "expires_at")
                credentials.accountID = credentials.accountID
                    ?? JSONPath.string(in: object, path: config.accountIDPath)
                credentials.organizationID = credentials.organizationID
                    ?? JSONPath.string(in: object, path: config.organizationIDPath)
            } catch {
                credentials.resolutionError = "Could not read auth file"
            }
        }

        if let metadataPath = config.metadataPath {
            let url = PathExpander.expandTilde(in: metadataPath)
            if FileManager.default.fileExists(atPath: url.path) {
                do {
                    let object = try JSONDocumentLoader.load(url: url)
                    credentials.organizationID = credentials.organizationID
                        ?? JSONPath.string(in: object, path: config.organizationIDPath)
                } catch {
                    credentials.resolutionError = credentials.resolutionError ?? "Could not read account metadata"
                }
            }
        }

        if credentials.accessToken == nil {
            credentials.accessToken = keychainToken(for: config)
        }

        return credentials
    }

    private func date(in object: Any, path: String?) -> Date? {
        guard let path,
              let value = JSONPath.value(in: object, path: path) else {
            return nil
        }

        if let value = value as? String {
            return TapirsDateParser.parse(value)
        }

        if let value = value as? NSNumber {
            let timestamp = value.doubleValue
            return Date(timeIntervalSince1970: timestamp > 10_000_000_000 ? timestamp / 1_000 : timestamp)
        }

        return nil
    }

    private func normalizeBearerToken(_ token: String) -> String {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "bearer "

        if trimmed.lowercased().hasPrefix(prefix) {
            return String(trimmed.dropFirst(prefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return trimmed
    }

    private func credentialPaths(from config: DirectQuotaConfig) -> [String] {
        var paths: [String] = []

        if let authPath = config.authPath {
            paths.append(authPath)
        }

        paths.append(contentsOf: config.authPaths ?? [])

        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }

    private func keychainToken(for config: DirectQuotaConfig) -> String? {
        for item in config.keychainItems ?? [] {
            guard let secret = keychainReader.password(service: item.service, account: item.account)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                secret.isEmpty == false
            else {
                continue
            }

            if let token = tokenFromSecret(secret, config: config) {
                return normalizeBearerToken(token)
            }
        }

        return nil
    }

    private func tokenFromSecret(_ secret: String, config: DirectQuotaConfig) -> String? {
        guard secret.first == "{" || secret.first == "[" else {
            return secret
        }

        guard let data = secret.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        return JSONPath.string(in: object, path: config.accessTokenPath)
            ?? JSONPath.firstString(in: object, paths: ["accessToken", "access_token", "token"])
    }
}

enum JSONDocumentLoader {
    static func load(url: URL) throws -> Any {
        let data = try Data(contentsOf: url)
        return try JSONSerialization.jsonObject(with: data)
    }
}

enum JSONPath {
    static func firstString(in object: Any, paths: [String]) -> String? {
        for path in paths {
            if let value = string(in: object, path: path) {
                return value
            }
        }

        return nil
    }

    static func string(in object: Any, path: String?) -> String? {
        guard let path else {
            return nil
        }

        if let value = value(in: object, path: path) {
            return string(from: value)
        }

        return nil
    }

    static func value(in object: Any, path: String) -> Any? {
        guard path.isEmpty == false else {
            return object
        }

        var current: Any? = object

        for segment in path.split(separator: ".").map(String.init) {
            if let dictionary = current as? [String: Any] {
                current = dictionary[segment]
            } else if let array = current as? [Any], let index = Int(segment), array.indices.contains(index) {
                current = array[index]
            } else {
                return nil
            }
        }

        return current
    }

    static func string(from value: Any) -> String? {
        if let value = value as? String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        if let value = value as? NSNumber {
            return value.stringValue
        }

        return nil
    }
}
