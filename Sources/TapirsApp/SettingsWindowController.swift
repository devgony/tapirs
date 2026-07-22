import AppKit
import SwiftUI
import TapirsCore

@MainActor
final class SettingsWindowController: NSWindowController {
    init(store: QuotaStore) {
        let rootView = TapirsSettingsView(store: store)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 500),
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
            HStack {
                Text("Accounts")
                    .font(.headline)

                Spacer()

                Button {
                    store.setOpenCodeLiveUpdates(enabled: store.openCodeLiveEnabled == false)
                } label: {
                    Label(
                        store.openCodeLiveEnabled ? "OpenCode Live" : "OpenCode",
                        systemImage: store.openCodeLiveEnabled ? "bolt.fill" : "bolt"
                    )
                }
                .buttonStyle(.bordered)
                .help(
                    store.openCodeLiveEnabled
                        ? "Disable updates after OpenCode responses"
                        : "Update quotas after OpenCode responses"
                )

                Menu {
                    Button {
                        store.addAccount(provider: .claude)
                    } label: {
                        Label("Claude", systemImage: "sparkles")
                    }

                    Button {
                        store.addAccount(provider: .codex)
                    } label: {
                        Label("Codex", systemImage: "terminal")
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
            }

            List {
                ForEach(store.config.accounts) { account in
                    AccountSettingsRow(
                        account: account,
                        accountName: Binding(
                            get: {
                                store.config.accounts.first { $0.id == account.id }?.editableAccountName ?? ""
                            },
                            set: { store.renameAccount(id: account.id, accountName: $0) }
                        ),
                        isEnabled: Binding(
                            get: {
                                store.config.accounts.first { $0.id == account.id }?.enabled ?? false
                            },
                            set: { store.setAccountEnabled(id: account.id, enabled: $0) }
                        ),
                        isAuthenticating: store.authenticatingAccountID == account.id,
                        isBusy: store.authenticatingAccountID != nil,
                        isClaudeCodeLiveEnabled: store.claudeCodeLiveAccountID == account.id,
                        onToggleClaudeCodeLive: {
                            store.setClaudeCodeLiveUpdates(
                                accountID: account.id,
                                enabled: store.claudeCodeLiveAccountID != account.id
                            )
                        },
                        onConnect: {
                            store.connectOAuth(accountID: account.id)
                        },
                        onDelete: {
                            store.removeAccount(id: account.id)
                        }
                    )
                    .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
                }
                .onMove { source, destination in
                    store.moveAccounts(from: source, to: destination)
                }
            }
            .listStyle(.inset)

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
        .frame(width: 640, height: 500)
    }
}

private struct AccountSettingsRow: View {
    var account: AccountConfig
    @Binding var accountName: String
    @Binding var isEnabled: Bool
    var isAuthenticating: Bool
    var isBusy: Bool
    var isClaudeCodeLiveEnabled: Bool
    var onToggleClaudeCodeLive: () -> Void
    var onConnect: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 16)
                .help("Reorder")

            Image(systemName: iconName)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 24)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(account.providerDisplayName)
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    TextField("Account name", text: $accountName)
                        .textFieldStyle(.roundedBorder)
                        .frame(minWidth: 130)
                }

                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Toggle("", isOn: $isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(isEnabled ? "Enabled" : "Disabled")
                .accessibilityLabel("Enabled")
                .disabled(isBusy)

            if account.provider == .claude {
                Button(action: onToggleClaudeCodeLive) {
                    Label(
                        isClaudeCodeLiveEnabled ? "CC Live" : "Claude Code",
                        systemImage: isClaudeCodeLiveEnabled ? "bolt.fill" : "bolt"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isBusy || isEnabled == false)
                .help(
                    isClaudeCodeLiveEnabled
                        ? "Disable Claude Code live usage updates"
                        : "Update usage after each Claude Code response"
                )
            }

            Button(action: onConnect) {
                if isAuthenticating {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 18, height: 18)
                } else {
                    Label(buttonTitle, systemImage: "link")
                }
            }
            .disabled(isBusy || account.resolvedDirectConfig?.oauth == nil || isEnabled == false)
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
                    .labelStyle(.iconOnly)
            }
            .disabled(isBusy)
            .buttonStyle(.borderless)
            .help("Delete")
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

        let connectionStatus = isConnected ? "Stored" : "Not connected"

        if isClaudeCodeLiveEnabled {
            return "\(connectionStatus) · Claude Code live"
        }

        return connectionStatus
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
