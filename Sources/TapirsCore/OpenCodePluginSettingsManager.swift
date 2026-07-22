import Foundation

public enum OpenCodePluginSettingsError: Error, LocalizedError, Equatable {
    case existingUnmanagedPlugin
    case missingExecutable

    public var errorDescription: String? {
        switch self {
        case .existingUnmanagedPlugin:
            return "An unmanaged OpenCode plugin already exists at the Tapirs plugin path"
        case .missingExecutable:
            return "Tapirs executable could not be located"
        }
    }
}

public final class OpenCodePluginSettingsManager {
    public static let managedMarker = "// Managed by Tapirs - OpenCode live quota updates"
    public static let notificationName = Notification.Name(
        "dev.hyx.tapirs.opencode-session-idle"
    )

    public let pluginURL: URL
    public let registrationURL: URL

    private let fileManager: FileManager

    public init(
        pluginURL: URL? = nil,
        registrationURL: URL? = nil,
        fileManager: FileManager = .default
    ) throws {
        self.fileManager = fileManager
        self.pluginURL = pluginURL ?? PathExpander.expandTilde(
            in: "~/.config/opencode/plugins/tapirs-live.js"
        )

        if let registrationURL {
            self.registrationURL = registrationURL
        } else {
            self.registrationURL = try ConfigManager.defaultConfigURL(fileManager: fileManager)
                .deletingLastPathComponent()
                .appendingPathComponent("opencode-plugin-registration.json")
        }
    }

    public func install(executableURL: URL) throws {
        guard executableURL.path.isEmpty == false else {
            throw OpenCodePluginSettingsError.missingExecutable
        }

        if fileManager.fileExists(atPath: pluginURL.path) {
            let existingContents = try String(contentsOf: pluginURL, encoding: .utf8)
            guard existingContents.hasPrefix(Self.managedMarker) else {
                throw OpenCodePluginSettingsError.existingUnmanagedPlugin
            }
        }

        let contents = Self.pluginContents(executableURL: executableURL)
        let registration = Registration(
            executablePath: executableURL.path,
            pluginContents: contents
        )

        try fileManager.createDirectory(
            at: pluginURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(
            at: registrationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(contents.utf8).write(to: pluginURL, options: .atomic)
        try JSONEncoder().encode(registration).write(to: registrationURL, options: .atomic)
    }

    public func uninstall() throws {
        guard let registration = loadRegistration() else {
            return
        }

        if let currentContents = try? String(contentsOf: pluginURL, encoding: .utf8),
           currentContents == registration.pluginContents {
            try fileManager.removeItem(at: pluginURL)
        }

        if fileManager.fileExists(atPath: registrationURL.path) {
            try fileManager.removeItem(at: registrationURL)
        }
    }

    public func isInstalled() -> Bool {
        guard let registration = loadRegistration(),
              let currentContents = try? String(contentsOf: pluginURL, encoding: .utf8) else {
            return false
        }

        return currentContents == registration.pluginContents
    }

    public static func pluginContents(executableURL: URL) -> String {
        let executablePath = javascriptString(executableURL.path)

        return """
        \(managedMarker)
        import { spawn } from "node:child_process"

        const tapirsExecutable = \(executablePath)

        export const TapirsLivePlugin = async () => ({
          event: async ({ event }) => {
            if (event.type !== "session.idle") return

            try {
              const child = spawn(
                tapirsExecutable,
                ["opencode-session-idle"],
                { detached: true, stdio: "ignore" },
              )
              child.unref()
            } catch {
              // Tapirs may be unavailable while the app is being updated.
            }
          },
        })

        """
    }

    private func loadRegistration() -> Registration? {
        guard let data = try? Data(contentsOf: registrationURL) else {
            return nil
        }
        return try? JSONDecoder().decode(Registration.self, from: data)
    }

    private static func javascriptString(_ value: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        guard let data = try? encoder.encode(value),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }
}

private struct Registration: Codable {
    var executablePath: String
    var pluginContents: String
}
