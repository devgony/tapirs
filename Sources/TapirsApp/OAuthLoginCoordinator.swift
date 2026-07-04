import AppKit
import Foundation
import TapirsCore

@MainActor
struct OAuthLoginCoordinator {
    private let service = OAuthLoginService()

    func login(account: AccountConfig) async throws {
        guard let oauth = account.resolvedDirectConfig?.oauth else {
            throw OAuthLoginError.missingOAuthConfig
        }

        if oauth.manualCodeEntry == true {
            try await loginWithManualCode(account: account, oauth: oauth)
            return
        }

        try await loginWithCallback(account: account, oauth: oauth)
    }

    private func loginWithCallback(account: AccountConfig, oauth: OAuthProviderConfig) async throws {
        let callbackServer = OAuthCallbackServer()

        do {
            let redirectURI = try callbackServer.start(
                path: oauth.redirectPath,
                host: oauth.redirectHost,
                port: oauth.redirectPort
            )
            let preparation = try service.prepareLogin(account: account, redirectURI: redirectURI)

            guard NSWorkspace.shared.open(preparation.authorizationURL) else {
                throw OAuthLoginError.couldNotOpenBrowser
            }

            let callback = try await callbackServer.waitForCallback()
            callbackServer.cancel()

            if let error = callback.error {
                throw OAuthLoginError.callbackError(error)
            }

            guard callback.state == preparation.state else {
                throw OAuthLoginError.stateMismatch
            }

            guard let code = callback.code, code.isEmpty == false else {
                throw OAuthLoginError.missingAuthorizationCode
            }

            let token = try await service.exchangeCode(
                account: account,
                code: code,
                redirectURI: preparation.redirectURI,
                codeVerifier: preparation.codeVerifier,
                state: preparation.state
            )
            try service.saveToken(token, for: account)
        } catch {
            callbackServer.cancel()
            throw error
        }
    }

    private func loginWithManualCode(account: AccountConfig, oauth: OAuthProviderConfig) async throws {
        guard let redirectURI = oauth.redirectURI else {
            throw OAuthLoginError.invalidAuthorizationURL
        }

        let preparation = try service.prepareLogin(account: account, redirectURI: redirectURI)

        guard NSWorkspace.shared.open(preparation.authorizationURL) else {
            throw OAuthLoginError.couldNotOpenBrowser
        }

        let manualCode = try promptForAuthorizationCode(
            account: account,
            expectedState: preparation.state
        )

        if let state = manualCode.state, state != preparation.state {
            throw OAuthLoginError.stateMismatch
        }

        let token = try await service.exchangeCode(
            account: account,
            code: manualCode.code,
            redirectURI: preparation.redirectURI,
            codeVerifier: preparation.codeVerifier,
            state: preparation.state
        )
        try service.saveToken(token, for: account)
    }

    private func promptForAuthorizationCode(
        account: AccountConfig,
        expectedState: String
    ) throws -> ManualOAuthCode {
        let alert = NSAlert()
        alert.messageText = "Paste \(account.displayName) authorization code"
        alert.informativeText = "Complete the browser sign-in, copy the code from the Claude page, then paste it here."
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")

        let input = PasteFriendlyTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 24))
        input.placeholderString = "Authorization code"
        alert.accessoryView = input
        alert.window.initialFirstResponder = input
        DispatchQueue.main.async {
            input.window?.makeFirstResponder(input)
        }

        let response = alert.runModal()

        guard response == .alertFirstButtonReturn else {
            throw OAuthLoginError.missingAuthorizationCode
        }

        let code = ManualOAuthCodeParser.parse(
            input.stringValue,
            expectedState: expectedState
        )

        guard code.code.isEmpty == false else {
            throw OAuthLoginError.missingAuthorizationCode
        }

        return code
    }
}

private final class PasteFriendlyTextField: NSTextField {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown,
              let key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command),
              flags.contains(.control) == false,
              flags.contains(.option) == false else {
            return super.performKeyEquivalent(with: event)
        }

        let selector: Selector?
        switch key {
        case "a":
            selector = #selector(NSText.selectAll(_:))
        case "c":
            selector = #selector(NSText.copy(_:))
        case "v":
            selector = #selector(NSText.paste(_:))
        case "x":
            selector = #selector(NSText.cut(_:))
        default:
            selector = nil
        }

        guard let selector else {
            return super.performKeyEquivalent(with: event)
        }

        if NSApp.sendAction(selector, to: nil, from: self) {
            return true
        }

        return super.performKeyEquivalent(with: event)
    }
}
