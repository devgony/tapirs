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
}
