import AppKit
import SwiftUI
import TapirsCore

@MainActor
final class SettingsWindowController: NSWindowController {
    init(store: QuotaStore) {
        let rootView = TapirsSettingsView(store: store)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 360),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )

        window.title = "Tapirs Settings"
        window.contentViewController = hostingController
        window.center()

        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func show() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct TapirsSettingsView: View {
    @ObservedObject var store: QuotaStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Accounts")
                .font(.headline)

            VStack(spacing: 10) {
                ForEach(store.config.accounts) { account in
                    AccountAuthRow(
                        account: account,
                        isAuthenticating: store.authenticatingAccountID == account.id,
                        isBusy: store.authenticatingAccountID != nil,
                        onConnect: {
                            store.connectOAuth(accountID: account.id)
                        }
                    )
                }
            }

            if let message = store.authMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(width: 420, height: 360)
    }
}

private struct AccountAuthRow: View {
    var account: AccountConfig
    var isAuthenticating: Bool
    var isBusy: Bool
    var onConnect: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 24)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 3) {
                Text(account.displayName)
                    .font(.subheadline)
                    .fontWeight(.semibold)

                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: onConnect) {
                if isAuthenticating {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Label(buttonTitle, systemImage: "link")
                }
            }
            .disabled(isBusy || account.resolvedDirectConfig?.oauth == nil)
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var buttonTitle: String {
        isConnected ? "Reconnect" : "Connect"
    }

    private var statusText: String {
        if account.resolvedDirectConfig?.oauth == nil {
            return "OAuth unavailable"
        }

        return isConnected ? "Stored" : "Not connected"
    }

    private var isConnected: Bool {
        guard let path = account.resolvedDirectConfig?.primaryAuthPath else {
            return false
        }

        return FileManager.default.fileExists(atPath: PathExpander.expandTilde(in: path).path)
    }

    private var iconName: String {
        switch account.provider {
        case .claude:
            return "sparkles"
        case .codex:
            return "terminal"
        case .localSnapshot:
            return "doc.text"
        case .mock:
            return "testtube.2"
        }
    }
}

private extension DirectQuotaConfig {
    var primaryAuthPath: String? {
        authPath ?? authPaths?.first
    }
}
