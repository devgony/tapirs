import XCTest
@testable import TapirsCore

final class ClaudeStatusLineSettingsManagerTests: XCTestCase {
    func testInstallPreservesAndUninstallRestoresExistingStatusLine() throws {
        let fixture = try makeFixture(
            settings: [
                "theme": "dark",
                "statusLine": [
                    "type": "command",
                    "command": "/usr/local/bin/existing-status"
                ]
            ]
        )
        let executableURL = URL(fileURLWithPath: "/Applications/Tapirs.app/Contents/MacOS/Tapirs")

        try fixture.manager.install(accountID: "claude-personal", executableURL: executableURL)

        let installed = try fixture.settings()
        let installedStatusLine = try XCTUnwrap(installed["statusLine"] as? [String: Any])
        XCTAssertEqual(
            installedStatusLine["command"] as? String,
            ClaudeStatusLineSettingsManager.command(
                executableURL: executableURL,
                accountID: "claude-personal"
            )
        )
        XCTAssertEqual(fixture.manager.installedAccountID(), "claude-personal")
        XCTAssertEqual(fixture.manager.upstreamCommand(), "/usr/local/bin/existing-status")

        try fixture.manager.uninstall()

        let restored = try fixture.settings()
        let restoredStatusLine = try XCTUnwrap(restored["statusLine"] as? [String: Any])
        XCTAssertEqual(restoredStatusLine["command"] as? String, "/usr/local/bin/existing-status")
        XCTAssertEqual(restored["theme"] as? String, "dark")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.manager.registrationURL.path))
    }

    func testRepeatedInstallKeepsOriginalUpstreamCommand() throws {
        let fixture = try makeFixture(
            settings: [
                "statusLine": [
                    "type": "command",
                    "command": "original"
                ]
            ]
        )
        let executableURL = URL(fileURLWithPath: "/Applications/Tapirs.app/Contents/MacOS/Tapirs")

        try fixture.manager.install(accountID: "claude-a", executableURL: executableURL)
        try fixture.manager.install(accountID: "claude-b", executableURL: executableURL)

        XCTAssertEqual(fixture.manager.installedAccountID(), "claude-b")
        XCTAssertEqual(fixture.manager.upstreamCommand(), "original")
    }

    func testUninstallDoesNotOverwriteStatusLineChangedAfterInstall() throws {
        let fixture = try makeFixture(settings: [:])
        let executableURL = URL(fileURLWithPath: "/Applications/Tapirs.app/Contents/MacOS/Tapirs")
        try fixture.manager.install(accountID: "claude", executableURL: executableURL)

        try fixture.writeSettings([
            "statusLine": [
                "type": "command",
                "command": "changed-by-user"
            ]
        ])

        try fixture.manager.uninstall()

        let settings = try fixture.settings()
        let statusLine = try XCTUnwrap(settings["statusLine"] as? [String: Any])
        XCTAssertEqual(statusLine["command"] as? String, "changed-by-user")
    }

    private func makeFixture(settings: [String: Any]) throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: directory)
        }

        let settingsURL = directory.appendingPathComponent("settings.json")
        let registrationURL = directory.appendingPathComponent("registration.json")
        let fixture = Fixture(
            manager: try ClaudeStatusLineSettingsManager(
                settingsURL: settingsURL,
                registrationURL: registrationURL
            ),
            settingsURL: settingsURL
        )
        try fixture.writeSettings(settings)
        return fixture
    }
}

private struct Fixture {
    var manager: ClaudeStatusLineSettingsManager
    var settingsURL: URL

    func settings() throws -> [String: Any] {
        let data = try Data(contentsOf: settingsURL)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func writeSettings(_ settings: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted])
        try data.write(to: settingsURL, options: .atomic)
    }
}
