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
            let redirectURI = try callbackServer.start(path: oauth.redirectPath, host: oauth.redirectHost)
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
                codeVerifier: preparation.codeVerifier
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

        let code = try promptForAuthorizationCode(account: account)
        let token = try await service.exchangeCode(
            account: account,
            code: code,
            redirectURI: preparation.redirectURI,
            codeVerifier: preparation.codeVerifier
        )
        try service.saveToken(token, for: account)
    }

    private func promptForAuthorizationCode(account: AccountConfig) throws -> String {
        let alert = NSAlert()
        alert.messageText = "Paste \(account.displayName) authorization code"
        alert.informativeText = "Complete the browser sign-in, copy the code from the Claude page, then paste it here."
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        input.placeholderString = "Authorization code"
        alert.accessoryView = input

        let response = alert.runModal()

        guard response == .alertFirstButtonReturn else {
            throw OAuthLoginError.missingAuthorizationCode
        }

        let code = normalizedAuthorizationCode(input.stringValue)

        guard code.isEmpty == false else {
            throw OAuthLoginError.missingAuthorizationCode
        }

        return code
    }

    private func normalizedAuthorizationCode(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)

        if let components = URLComponents(string: trimmed),
           let code = components.queryItems?.first(where: { $0.name == "code" })?.value,
           code.isEmpty == false {
            return code
        }

        return trimmed
    }
}
