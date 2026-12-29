import Foundation
import Testing
@testable import Dutypark

struct SocialConnectionManagementTests {
    @Test
    func impersonationHidesAccountControlsRegardlessOfPasswordAndEmail() {
        for hasPassword in [false, true] {
            for email in [nil, "", "owner@example.com"] as [String?] {
                let visibility = MyInfoAccountActionVisibility(
                    isImpersonating: true, hasPassword: hasPassword, email: email
                )
                #expect(!visibility.showsAccountControls)
                #expect(!visibility.showsPasswordChange)
            }
        }
    }

    @Test
    func passwordChangeRequiresAnEmailAndPasswordOnTheMembersOwnAccount() {
        for email in [nil, "", "   ", "\n\t"] as [String?] {
            let visibility = MyInfoAccountActionVisibility(
                isImpersonating: false, hasPassword: true, email: email
            )
            #expect(visibility.showsAccountControls)
            #expect(!visibility.showsPasswordChange)
        }
        let passwordless = MyInfoAccountActionVisibility(
            isImpersonating: false, hasPassword: false, email: "owner@example.com"
        )
        #expect(passwordless.showsAccountControls)
        #expect(!passwordless.showsPasswordChange)

        let eligible = MyInfoAccountActionVisibility(
            isImpersonating: false, hasPassword: true, email: " owner@example.com "
        )
        #expect(eligible.showsAccountControls)
        #expect(eligible.showsPasswordChange)
    }

    @Test(arguments: OAuthProvider.allCases)
    func impersonationMakesConnectedAndDisconnectedSocialAccountsReadOnly(provider: OAuthProvider) {
        for connected in [false, true] {
            var state = SettingsSocialManagementState(
                provider: provider,
                isConnected: connected,
                connectedProviderCount: connected ? 1 : 2,
                linkingProvider: nil,
                unlinkingProvider: nil
            )
            state.isImpersonating = true

            #expect(!state.canConnect)
            #expect(!state.canRequestUnlink)
            #expect(!state.showsLastProviderReason)
        }
    }

    @Test(arguments: [false, true])
    func unlinkConfirmationDisablesSubmissionAndDismissalTogether(isWorking: Bool) {
        #expect(
            SettingsSocialUnlinkConfirmationPolicy.canSubmit(isWorking: isWorking)
                == !isWorking
        )
        #expect(
            SettingsSocialUnlinkConfirmationPolicy.canDismiss(isWorking: isWorking)
                == !isWorking
        )
    }

    @Test
    func appleLinkConfigurationFailuresReplaceTheConnectAction() {
        #expect(AppleLinkFailure(AppleSignInError.configurationUnavailable) == .unavailable)
        let error = APIError.server(status: 503, code: "auth.apple.configurationUnavailable")
        #expect(AppleLinkFailure(error) == .unavailable)
    }

    @Test
    func appleLinkRetryIsLimitedToRecoverableErrors() {
        let recoverable: [Error] = [
            AppleSignInError.providerUnavailable,
            AppleSignInError.invalidCredential,
            APIError.transport,
            APIError.serverWithDetails(
                status: 503, code: "auth.apple.provider.unavailable", details: .init(remainingAttempts: nil)
            )
        ]
        for error in recoverable {
            #expect(AppleLinkFailure(error) == .retry(error.localizedDescription))
        }
        #expect(AppleLinkFailure(AppleSignInError.cancelled) == nil)
        #expect(AppleLinkFailure(APIError.server(status: 409, code: "auth.apple.accountMismatch")) == nil)
    }

    @Test
    func settingsRowOffersManagementOnlyForConnectedProviders() {
        #expect(SettingsSocialRowAction.resolve(isConnected: true) == .manage)
        #expect(SettingsSocialRowAction.resolve(isConnected: false) == .connect)
    }

    @Test
    func settingsRowRendersTheResolvedActionOnly() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Settings/MyInfoView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(source.contains("switch SettingsSocialRowAction.resolve(isConnected: connected)"))
        #expect(source.contains("settings.social.connect.\\(provider.rawValue.lowercased())"))
    }

    /// Beside the retry button the Apple message only gets a narrow column and wraps to six
    /// lines, so it sits below the button row and uses the full card width.
    @Test
    func appleRetryMessageSitsBelowTheActionRow() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Settings/MyInfoView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let row = try #require(source.range(of: "private func socialRow("))
        let actionRow = try #require(source.range(of: "private func socialActionRow(", range: row.upperBound..<source.endIndex))
        let nextMethod = try #require(source.range(of: "private func upload(", range: actionRow.upperBound..<source.endIndex))
        let card = source[row.upperBound..<actionRow.lowerBound]
        let action = try #require(card.range(of: "socialActionRow(provider, connected: connected)"))
        let message = try #require(card.range(of: "Text(verbatim: message)"))

        #expect(action.upperBound < message.lowerBound)
        #expect(!source[actionRow.upperBound..<nextMethod.lowerBound].contains("Text(verbatim: message)"))
    }

    @Test
    func unlinkConfirmationUsesCenteredPanelInsteadOfNativeAlert() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Settings/SocialConnectionManagementView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(!source.contains(".alert(SettingsLocalization.string(\"settings.social.unlinkConfirmTitle\")"))
        #expect(source.contains("DPConfirmationPanel("))
        #expect(source.contains("isWorking: isUnlinkWorking"))
    }
}
