import XCTest
@testable import TapirsCore

final class OpenCodePluginSettingsManagerTests: XCTestCase {
    func testInstallCreatesGlobalSessionIdlePlugin() throws {
        let fixture = try makeFixture()
        let executableURL = URL(fileURLWithPath: "/Applications/Tapirs.app/Contents/MacOS/Tapirs")

        try fixture.manager.install(executableURL: executableURL)

        let contents = try String(contentsOf: fixture.manager.pluginURL, encoding: .utf8)
        XCTAssertTrue(contents.hasPrefix(OpenCodePluginSettingsManager.managedMarker))
        XCTAssertTrue(contents.contains("session.idle"))
        XCTAssertTrue(contents.contains("opencode-session-idle"))
        XCTAssertTrue(contents.contains(executableURL.path))
        XCTAssertTrue(fixture.manager.isInstalled())
    }

    func testUninstallRemovesPluginCreatedByTapirs() throws {
        let fixture = try makeFixture()
        try fixture.manager.install(
            executableURL: URL(fileURLWithPath: "/Applications/Tapirs.app/Contents/MacOS/Tapirs")
        )

        try fixture.manager.uninstall()

        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.manager.pluginURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.manager.registrationURL.path))
    }

    func testInstallRefusesToOverwriteUnmanagedPlugin() throws {
        let fixture = try makeFixture()
        try FileManager.default.createDirectory(
            at: fixture.manager.pluginURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("export const UserPlugin = async () => ({})\n".utf8)
            .write(to: fixture.manager.pluginURL)

        XCTAssertThrowsError(
            try fixture.manager.install(
                executableURL: URL(fileURLWithPath: "/Applications/Tapirs.app/Contents/MacOS/Tapirs")
            )
        ) { error in
            XCTAssertEqual(
                error as? OpenCodePluginSettingsError,
                .existingUnmanagedPlugin
            )
        }
    }

    func testUninstallLeavesPluginModifiedAfterInstall() throws {
        let fixture = try makeFixture()
        try fixture.manager.install(
            executableURL: URL(fileURLWithPath: "/Applications/Tapirs.app/Contents/MacOS/Tapirs")
        )
        try Data("// user replaced this file\n".utf8).write(to: fixture.manager.pluginURL)

        try fixture.manager.uninstall()

        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.manager.pluginURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.manager.registrationURL.path))
    }

    private func makeFixture() throws -> OpenCodeFixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }

        return OpenCodeFixture(
            manager: try OpenCodePluginSettingsManager(
                pluginURL: directory.appendingPathComponent("plugins/tapirs-live.js"),
                registrationURL: directory.appendingPathComponent("registration.json")
            )
        )
    }
}

private struct OpenCodeFixture {
    var manager: OpenCodePluginSettingsManager
}
