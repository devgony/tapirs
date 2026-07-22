import Foundation

public enum ClaudeStatusLineSettingsError: Error, LocalizedError {
    case invalidSettings
    case missingExecutable

    public var errorDescription: String? {
        switch self {
        case .invalidSettings:
            return "Claude settings are not a JSON object"
        case .missingExecutable:
            return "Tapirs executable could not be located"
        }
    }
}

public final class ClaudeStatusLineSettingsManager {
    public let settingsURL: URL
    public let registrationURL: URL

    private let fileManager: FileManager

    public init(
        settingsURL: URL? = nil,
        registrationURL: URL? = nil,
        fileManager: FileManager = .default
    ) throws {
        self.fileManager = fileManager
        self.settingsURL = settingsURL ?? PathExpander.expandTilde(in: "~/.claude/settings.json")

        if let registrationURL {
            self.registrationURL = registrationURL
        } else {
            self.registrationURL = try ConfigManager.defaultConfigURL(fileManager: fileManager)
                .deletingLastPathComponent()
                .appendingPathComponent("claude-statusline-registration.json")
        }
    }

    public func install(accountID: String, executableURL: URL) throws {
        guard executableURL.path.isEmpty == false else {
            throw ClaudeStatusLineSettingsError.missingExecutable
        }

        var settings = try loadSettings()
        let previousRegistration = loadRegistration()
        let currentStatusLine = settings["statusLine"]
        let upstreamStatusLine: Any

        if let previousRegistration,
           command(in: currentStatusLine) == previousRegistration.installedCommand {
            upstreamStatusLine = previousRegistration.upstreamStatusLine
        } else {
            upstreamStatusLine = currentStatusLine ?? NSNull()
        }

        let installedCommand = Self.command(executableURL: executableURL, accountID: accountID)
        settings["statusLine"] = [
            "type": "command",
            "command": installedCommand
        ]

        let registration: [String: Any] = [
            "accountID": accountID,
            "installedCommand": installedCommand,
            "upstreamStatusLine": upstreamStatusLine
        ]

        try writeJSONObject(registration, to: registrationURL)
        try writeJSONObject(settings, to: settingsURL)
    }

    public func uninstall() throws {
        guard let registration = loadRegistration() else {
            return
        }

        var settings = try loadSettings()

        if command(in: settings["statusLine"]) == registration.installedCommand {
            if registration.upstreamStatusLine is NSNull {
                settings.removeValue(forKey: "statusLine")
            } else {
                settings["statusLine"] = registration.upstreamStatusLine
            }

            try writeJSONObject(settings, to: settingsURL)
        }

        if fileManager.fileExists(atPath: registrationURL.path) {
            try fileManager.removeItem(at: registrationURL)
        }
    }

    public func installedAccountID() -> String? {
        loadRegistration()?.accountID
    }

    public func upstreamCommand() -> String? {
        guard let registration = loadRegistration() else {
            return nil
        }

        return command(in: registration.upstreamStatusLine)
    }

    public static func command(executableURL: URL, accountID: String) -> String {
        [
            shellQuote(executableURL.path),
            "claude-statusline",
            "--account",
            shellQuote(accountID)
        ].joined(separator: " ")
    }

    private func loadSettings() throws -> [String: Any] {
        guard fileManager.fileExists(atPath: settingsURL.path) else {
            return [:]
        }

        let data = try Data(contentsOf: settingsURL)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClaudeStatusLineSettingsError.invalidSettings
        }
        return object
    }

    private func loadRegistration() -> Registration? {
        guard let data = try? Data(contentsOf: registrationURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accountID = object["accountID"] as? String,
              let installedCommand = object["installedCommand"] as? String,
              let upstreamStatusLine = object["upstreamStatusLine"] else {
            return nil
        }

        return Registration(
            accountID: accountID,
            installedCommand: installedCommand,
            upstreamStatusLine: upstreamStatusLine
        )
    }

    private func command(in statusLine: Any?) -> String? {
        (statusLine as? [String: Any])?["command"] as? String
    }

    private func writeJSONObject(_ object: Any, to url: URL) throws {
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try data.write(to: url, options: .atomic)
    }

    private static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}

private struct Registration {
    var accountID: String
    var installedCommand: String
    var upstreamStatusLine: Any
}
