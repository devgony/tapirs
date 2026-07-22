import Foundation
import TapirsCore

enum ClaudeStatusLineCommand {
    static func runIfRequested(arguments: [String] = CommandLine.arguments) -> Bool {
        guard arguments.dropFirst().first == "claude-statusline" else {
            return false
        }

        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let accountID = value(after: "--account", in: arguments),
              accountID.isEmpty == false else {
            return true
        }

        if let store = try? ClaudeLiveUsageStore(),
           (try? store.ingest(data, accountID: accountID)) == true {
            DistributedNotificationCenter.default().post(
                name: ClaudeLiveUsageStore.notificationName,
                object: accountID,
                userInfo: nil
            )
        }

        if let manager = try? ClaudeStatusLineSettingsManager(),
           let upstreamCommand = manager.upstreamCommand() {
            runUpstream(command: upstreamCommand, input: data)
        } else {
            writeDefaultStatusLine(data: data, accountID: accountID)
        }

        return true
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag),
              arguments.indices.contains(index + 1) else {
            return nil
        }
        return arguments[index + 1]
    }

    private static func runUpstream(command: String, input: Data) {
        let process = Process()
        let stdin = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        process.standardInput = stdin
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError

        do {
            try process.run()
            stdin.fileHandleForWriting.write(input)
            try stdin.fileHandleForWriting.close()
            process.waitUntilExit()
        } catch {
            try? stdin.fileHandleForWriting.close()
        }
    }

    private static func writeDefaultStatusLine(data: Data, accountID: String) {
        let account = AccountConfig(
            id: accountID,
            provider: .claude,
            displayName: "Claude"
        )
        guard let quota = ClaudeLiveUsageStore.quota(from: data, account: account) else {
            return
        }

        let components = quota.windows.compactMap { window -> String? in
            guard let remaining = window.remainingPercent else {
                return nil
            }
            return "\(window.kind.displayName) \(100 - remaining)% used"
        }

        guard components.isEmpty == false else {
            return
        }

        FileHandle.standardOutput.write(Data("Tapirs · \(components.joined(separator: " · "))\n".utf8))
    }
}
