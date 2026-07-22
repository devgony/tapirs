import XCTest
@testable import TapirsCore

final class ConfigManagerTests: XCTestCase {
    func testDefaultRefreshIntervalIsFiveMinutes() {
        XCTAssertEqual(TapirsConfig().refreshIntervalSeconds, 300)
    }

    func testLoadMigratesLegacyDefaultRefreshInterval() throws {
        let fixture = try makeFixture()
        let legacyConfig = TapirsConfig(refreshIntervalSeconds: 600)
        try fixture.manager.save(legacyConfig)

        let loaded = try fixture.manager.loadOrCreate()

        XCTAssertEqual(loaded.refreshIntervalSeconds, 300)
        let persisted = try ConfigManager.decoder.decode(
            TapirsConfig.self,
            from: Data(contentsOf: fixture.manager.configURL)
        )
        XCTAssertEqual(persisted.refreshIntervalSeconds, 300)
    }

    func testLoadPreservesCustomRefreshInterval() throws {
        let fixture = try makeFixture()
        try fixture.manager.save(TapirsConfig(refreshIntervalSeconds: 900))

        let loaded = try fixture.manager.loadOrCreate()

        XCTAssertEqual(loaded.refreshIntervalSeconds, 900)
    }

    private func makeFixture() throws -> ConfigManagerFixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }

        return ConfigManagerFixture(
            manager: try ConfigManager(
                configURL: directory.appendingPathComponent("config.json")
            )
        )
    }
}

private struct ConfigManagerFixture {
    var manager: ConfigManager
}
