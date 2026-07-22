import Foundation

public enum TapirsConfigError: Error, LocalizedError {
    case cannotLocateApplicationSupport

    public var errorDescription: String? {
        switch self {
        case .cannotLocateApplicationSupport:
            return "Could not locate the user Application Support directory."
        }
    }
}

public final class ConfigManager {
    public let configURL: URL
    private let fileManager: FileManager

    public init(configURL: URL? = nil, fileManager: FileManager = .default) throws {
        self.fileManager = fileManager
        self.configURL = try configURL ?? ConfigManager.defaultConfigURL(fileManager: fileManager)
    }

    public static func defaultConfigURL(fileManager: FileManager = .default) throws -> URL {
        guard let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw TapirsConfigError.cannotLocateApplicationSupport
        }

        return applicationSupport
            .appendingPathComponent("Tapirs", isDirectory: true)
            .appendingPathComponent("config.json", isDirectory: false)
    }

    public func loadOrCreate() throws -> TapirsConfig {
        if fileManager.fileExists(atPath: configURL.path) {
            let data = try Data(contentsOf: configURL)
            var config = try ConfigManager.decoder.decode(TapirsConfig.self, from: data)

            if config.refreshIntervalSeconds == TapirsConfig.legacyDefaultRefreshIntervalSeconds {
                config.refreshIntervalSeconds = TapirsConfig.defaultRefreshIntervalSeconds
                try save(config)
            }

            return config
        }

        let config = TapirsConfig()
        try save(config)
        return config
    }

    public func save(_ config: TapirsConfig) throws {
        let directory = configURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let data = try ConfigManager.encoder.encode(config)
        try data.write(to: configURL, options: .atomic)
    }

    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()

            if let timestamp = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: timestamp)
            }

            let rawValue = try container.decode(String.self)

            if let date = TapirsDateParser.parse(rawValue) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported date value: \(rawValue)"
            )
        }
        return decoder
    }()
}

public enum PathExpander {
    public static func expandTilde(in path: String, homeDirectory: String = NSHomeDirectory()) -> URL {
        if path == "~" {
            return URL(fileURLWithPath: homeDirectory, isDirectory: true)
        }

        if path.hasPrefix("~/") {
            let suffix = String(path.dropFirst(2))
            return URL(fileURLWithPath: homeDirectory, isDirectory: true)
                .appendingPathComponent(suffix)
        }

        return URL(fileURLWithPath: path)
    }
}

public enum TapirsDateParser {
    public static func parse(_ rawValue: String) -> Date? {
        let fractionalFormatter = ISO8601DateFormatter()
        fractionalFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        if let date = fractionalFormatter.date(from: rawValue) {
            return date
        }

        let internetFormatter = ISO8601DateFormatter()
        internetFormatter.formatOptions = [.withInternetDateTime]

        if let date = internetFormatter.date(from: rawValue) {
            return date
        }

        let dateOnlyFormatter = ISO8601DateFormatter()
        dateOnlyFormatter.formatOptions = [.withFullDate]

        return dateOnlyFormatter.date(from: rawValue)
    }
}
