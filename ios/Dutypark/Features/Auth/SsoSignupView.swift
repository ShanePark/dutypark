import SwiftUI

nonisolated enum SsoSignupCancellationDecision: Equatable {
    case dismiss
    case confirmDiscard
    case blocked
}

nonisolated enum SsoSignupNamePolicy {
    static let maxLength = 20

    /// Counts UTF-16 code units, matching the server's `@Size` check and the web's `String.length`.
    static func length(of name: String) -> Int { name.utf16.count }

    static func fits(_ name: String) -> Bool { length(of: name) <= maxLength }

    /// Drops whole trailing characters so a surrogate pair or grapheme is never split.
    static func truncated(_ name: String) -> String {
        var result = ""
        var units = 0
        for character in name {
            units += character.utf16.count
            guard units <= maxLength else { break }
            result.append(character)
        }
        return result
    }

    private static let eastAsianScriptPattern =
        "[\\p{Script=Hangul}\\p{Script=Han}\\p{Script=Hiragana}\\p{Script=Katakana}]"

    /// A localized placeholder such as `User0042`, so signup never asks for a name Apple already withheld.
    static func defaultName(
        locale: Locale? = nil,
        randomNumber: () -> Int = { Int.random(in: 0...9999) }
    ) -> String {
        let digits = String(format: "%04d", min(max(randomNumber(), 0), 9999))
        return oauthString("auth.oauth.signup.name.defaultPrefix", locale: locale) + digits
    }

    /// Formats the Apple-supplied name to fit the member name rule, or nil when none was shared.
    static func appleName(from components: PersonNameComponents?) -> String? {
        let given = components?.givenName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let family = components?.familyName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let usesEastAsianOrder = (given + family)
            .range(of: eastAsianScriptPattern, options: .regularExpression) != nil
        let fullName = usesEastAsianOrder
            ? family + given
            : [given, family].filter { !$0.isEmpty }.joined(separator: " ")
        let name = fits(fullName)
            ? fullName
            : truncated(given.isEmpty ? fullName : given)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    static func initialName(
        suggestedName: String?,
        locale: Locale? = nil,
        randomNumber: () -> Int = { Int.random(in: 0...9999) }
    ) -> String {
        let suggested = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return suggested.isEmpty ? defaultName(locale: locale, randomNumber: randomNumber) : suggested
    }
}

nonisolated struct SsoSignupPresentationPolicy {
    /// A pre-filled name the user has not touched is not a draft worth confirming before discard.
    static func hasDraft(
        username: String,
        initialUsername: String = "",
        agreesToTerms: Bool,
        agreesToPrivacy: Bool
    ) -> Bool {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let initialName = initialUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        return (!name.isEmpty && name != initialName) || agreesToTerms || agreesToPrivacy
    }

    static func cancellationDecision(
        username: String,
        initialUsername: String = "",
        agreesToTerms: Bool,
        agreesToPrivacy: Bool,
        isWorking: Bool
    ) -> SsoSignupCancellationDecision {
        if isWorking {
            return .blocked
        }
        return hasDraft(
            username: username,
            initialUsername: initialUsername,
            agreesToTerms: agreesToTerms,
            agreesToPrivacy: agreesToPrivacy
        ) ? .confirmDiscard : .dismiss
    }
}

struct SsoSignupView: View {
    let uuid: String
    let oauthClient: MobileOAuthClient
    /// A provider-supplied name (currently only from Apple) that pre-fills the editable name field.
    let suggestedName: String?

    init(uuid: String, oauthClient: MobileOAuthClient, suggestedName: String? = nil) {
        self.uuid = uuid
        self.oauthClient = oauthClient
        self.suggestedName = suggestedName
    }

    @EnvironmentObject private var session: SessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var initialUsername: String?
    @State private var agreesToTerms = false
    @State private var agreesToPrivacy = false
    @State private var policies: CurrentPoliciesDTO?
    @State private var isWorking = false
    @State private var errorKey: String?
    @State private var displayedPolicy: PolicyDTO?
    @State private var showsDiscardConfirmation = false
    @State private var dismissesSignupAfterDiscardConfirmation = false
    @FocusState private var isNameFocused: Bool

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 0) {
                        VStack(spacing: 8) {
                            Text(oauthString("auth.oauth.signup.title"))
                                .font(DPFont.bold(size: 30, relativeTo: .largeTitle))
                                .foregroundStyle(DPColor.textPrimary)
                            Text(oauthString("auth.oauth.signup.subtitle"))
                                .font(DPTypography.body)
                                .foregroundStyle(DPColor.textSecondary)
                        }
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 24)

                        VStack(spacing: 20) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(oauthString("auth.oauth.signup.name"))
                                    Spacer()
                                    Text("\(SsoSignupNamePolicy.length(of: username))/\(SsoSignupNamePolicy.maxLength)")
                                        .foregroundStyle(DPColor.textMuted)
                                }
                                .font(DPTypography.label)
                                .foregroundStyle(DPColor.textSecondary)

                                TextField(
                                    oauthString("auth.oauth.signup.name.placeholder"),
                                    text: $username
                                )
                                .font(DPTypography.body)
                                .textContentType(.name)
                                .submitLabel(.done)
                                .focused($isNameFocused)
                                .onSubmit { isNameFocused = false }
                                .dpInputChrome(isFocused: isNameFocused, isDisabled: isWorking)
                                .disabled(isWorking)
                                .onChange(of: username) { _, value in
                                    if !SsoSignupNamePolicy.fits(value) {
                                        username = SsoSignupNamePolicy.truncated(value)
                                    }
                                }
                                .accessibilityIdentifier("oauth.signup.name")

                                Text(oauthString("auth.oauth.signup.name.help"))
                                    .font(DPTypography.supporting)
                                    .foregroundStyle(DPColor.textMuted)
                            }

                            if let terms = policies?.terms, let privacy = policies?.privacy {
                                policySection(
                                    title: oauthString("auth.oauth.signup.terms"),
                                    policy: terms,
                                    isAgreed: $agreesToTerms
                                )
                                policySection(
                                    title: oauthString("auth.oauth.signup.privacy"),
                                    policy: privacy,
                                    isAgreed: $agreesToPrivacy
                                )
                            } else if errorKey == nil {
                                ProgressView()
                                    .tint(DPColor.accent)
                                    .frame(maxWidth: .infinity, minHeight: 160)
                            }

                            if let errorKey {
                                Text(oauthString(errorKey))
                                    .font(DPTypography.supporting)
                                    .foregroundStyle(DPColor.danger)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12)
                                    .background(DPColor.dangerSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: DPRadius.large))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: DPRadius.large)
                                            .stroke(DPColor.dangerBorder)
                                    }
                                    .accessibilityIdentifier("oauth.signup.error")
                            }

                            Button(action: submit) {
                                Group {
                                    if isWorking {
                                        ProgressView().tint(DPColor.textOnDark)
                                    } else {
                                        Text(oauthString("auth.oauth.signup.submit"))
                                    }
                                }
                                .font(DPFont.bold(size: 16, relativeTo: .headline))
                                .foregroundStyle(DPColor.textOnDark)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(DPColor.accent)
                                .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                            }
                            .buttonStyle(.plain)
                            .disabled(!canSubmit)
                            .opacity(canSubmit ? 1 : 0.5)
                            .accessibilityIdentifier("oauth.signup.submit")
                        }
                        .padding(20)
                        .background(DPColor.backgroundCard)
                        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                        .shadow(color: .black.opacity(0.08), radius: 5, y: 2)

                        if let terms = policies?.terms, let privacy = policies?.privacy {
                            HStack(spacing: 8) {
                                Button(oauthString("auth.oauth.signup.terms")) {
                                    DPHapticCenter.shared.emit(.routine)
                                    displayedPolicy = terms
                                }
                                Text("|")
                                Button(oauthString("auth.oauth.signup.privacy")) {
                                    DPHapticCenter.shared.emit(.routine)
                                    displayedPolicy = privacy
                                }
                            }
                            .buttonStyle(.plain)
                            .font(DPTypography.caption)
                            .foregroundStyle(DPColor.textMuted)
                            .frame(minHeight: DPSize.minimumTouchTarget)
                        }
                    }
                    .frame(maxWidth: 576)
                    .frame(minHeight: geometry.size.height)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(DPColor.backgroundSecondary)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(oauthString("auth.oauth.cancel"), action: requestCancellation)
                        .font(DPTypography.label)
                        .frame(
                            minWidth: DPSize.minimumTouchTarget,
                            minHeight: DPSize.minimumTouchTarget
                        )
                        .disabled(isWorking)
                        .accessibilityIdentifier("oauth.signup.cancel")
                }
            }
            .onAppear(perform: prefillName)
            .task { await loadPolicies() }
        }
        .dpKeyboardDismissToolbar()
        .interactiveDismissDisabled(preventsInteractiveDismissal)
        .fullScreenCover(
            isPresented: Binding(
                get: { showsDiscardConfirmation },
                set: { isPresented in
                    guard !isPresented, !isWorking else { return }
                    showsDiscardConfirmation = false
                    dismissesSignupAfterDiscardConfirmation = false
                }
            )
        ) {
            DPModalOverlay(
                maximumContentWidth: DPConfirmationPanel.maximumWidth,
                onDismiss: finishDiscardConfirmationDismissal,
                canDismiss: !isWorking,
                dismissHaptic: nil
            ) { availableSize, confirmationDismiss in
                DPConfirmationPanel(
                    title: oauthString("auth.oauth.signup.discard.title"),
                    message: oauthString("auth.oauth.signup.discard.message"),
                    confirmTitle: oauthString("auth.oauth.signup.discard.action"),
                    cancelTitle: oauthString("auth.oauth.cancel"),
                    isDestructive: true,
                    isWorking: isWorking,
                    maximumHeight: availableSize.height,
                    cancel: confirmationDismiss,
                    confirm: {
                        guard !isWorking else { return }
                        dismissesSignupAfterDiscardConfirmation = true
                        confirmationDismiss()
                    }
                )
                .accessibilityIdentifier("oauth.signup.discard.confirmation")
            }
            .interactiveDismissDisabled(isWorking)
        }
        .sheet(
            isPresented: Binding(
                get: { displayedPolicy != nil },
                set: { if !$0 { displayedPolicy = nil } }
            )
        ) {
            if let displayedPolicy {
                NavigationStack {
                    DPPolicyScrollView { proxy in
                        DPLongFormDocument(policy: displayedPolicy, proxy: proxy)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, DPLongFormDocumentLayout.horizontalPadding)
                            .padding(.vertical, DPLongFormDocumentLayout.verticalPadding)
                    }
                    .background(DPColor.backgroundSecondary)
                    .navigationTitle(policyTitle(for: displayedPolicy))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(oauthString("auth.oauth.close")) {
                                DPHapticCenter.shared.emit(.routine)
                                self.displayedPolicy = nil
                            }
                            .frame(
                                minWidth: DPSize.minimumTouchTarget,
                                minHeight: DPSize.minimumTouchTarget
                            )
                            .accessibilityIdentifier("oauth.signup.policy.close")
                        }
                    }
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .accessibilityIdentifier("screen.oauth.signup.policy")
            }
        }
        .accessibilityIdentifier("screen.oauth.signup")
    }

    private var canSubmit: Bool {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        return !isWorking && !name.isEmpty && SsoSignupNamePolicy.fits(name) && agreesToTerms && agreesToPrivacy &&
            policies?.terms != nil && policies?.privacy != nil
    }

    private var cancellationDecision: SsoSignupCancellationDecision {
        SsoSignupPresentationPolicy.cancellationDecision(
            username: username,
            initialUsername: initialUsername ?? "",
            agreesToTerms: agreesToTerms,
            agreesToPrivacy: agreesToPrivacy,
            isWorking: isWorking
        )
    }

    private var preventsInteractiveDismissal: Bool {
        cancellationDecision != .dismiss
    }

    @ViewBuilder
    private func policySection(
        title: String,
        policy: PolicyDTO,
        isAgreed: Binding<Bool>
    ) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(title)
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textSecondary)
                Spacer()
                Button {
                    DPHapticCenter.shared.emit(.routine)
                    displayedPolicy = policy
                } label: {
                    HStack(spacing: 3) {
                        Text(oauthString("auth.oauth.signup.viewPolicy"))
                        Image(systemName: "arrow.right")
                    }
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.accent)
                    .frame(minHeight: DPSize.minimumTouchTarget)
                }
                .buttonStyle(.plain)
            }

            DPPolicyScrollView { proxy in
                DPLongFormDocument(policy: policy, style: .compact, proxy: proxy)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 128)
            .background(DPColor.backgroundTertiary)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(DPColor.borderInput)
            }

            Button {
                isAgreed.wrappedValue.toggle()
                DPHapticCenter.shared.emit(.selection)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isAgreed.wrappedValue ? "checkmark.square.fill" : "square")
                        .font(.system(size: 20))
                        .foregroundStyle(isAgreed.wrappedValue ? DPColor.accent : DPColor.textSecondary)
                    Text(oauthString("auth.oauth.signup.agree"))
                        .font(DPTypography.supporting)
                        .foregroundStyle(DPColor.textSecondary)
                    Text("*")
                        .foregroundStyle(DPColor.danger)
                    Spacer()
                }
                .frame(minHeight: DPSize.minimumTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
        }
    }

    private func loadPolicies() async {
        guard policies == nil else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-sso-signup") {
            policies = CurrentPoliciesDTO(
                terms: PolicyDTO(
                    policyType: .terms,
                    version: "ui-test",
                    content: "서비스 이용약관 테스트 내용",
                    effectiveDate: DateOnly(rawValue: "2026-01-01")
                ),
                privacy: PolicyDTO(
                    policyType: .privacy,
                    version: "ui-test",
                    content: "개인정보 처리방침 테스트 내용",
                    effectiveDate: DateOnly(rawValue: "2026-01-01")
                )
            )
            return
        }
        #endif
        do {
            let response = try await oauthClient.currentPolicies()
            guard response.terms != nil, response.privacy != nil else {
                errorKey = "auth.oauth.signup.policyError"
                DPHapticCenter.shared.emit(.error)
                return
            }
            policies = response
        } catch {
            errorKey = "auth.oauth.signup.policyError"
            DPHapticCenter.shared.emit(.error)
        }
    }

    private func policyTitle(for policy: PolicyDTO) -> String {
        switch policy.policyType {
        case .terms:
            oauthString("auth.oauth.signup.terms")
        case .privacy:
            oauthString("auth.oauth.signup.privacy")
        case .aiScheduleParsing, .unknown:
            oauthString("auth.oauth.signup.viewPolicy")
        }
    }

    private func prefillName() {
        guard initialUsername == nil else { return }
        let name = SsoSignupNamePolicy.initialName(suggestedName: suggestedName)
        initialUsername = name
        username = name
    }

    private func requestCancellation() {
        switch cancellationDecision {
        case .dismiss:
            DPHapticCenter.shared.emit(.routine)
            dismiss()
        case .confirmDiscard:
            isNameFocused = false
            showsDiscardConfirmation = true
        case .blocked:
            break
        }
    }

    private func finishDiscardConfirmationDismissal() {
        showsDiscardConfirmation = false
        guard dismissesSignupAfterDiscardConfirmation else { return }
        dismissesSignupAfterDiscardConfirmation = false
        dismiss()
    }

    private func submit() {
        guard canSubmit, let terms = policies?.terms, let privacy = policies?.privacy else { return }
        let trimmedName = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ContentFilterStore.shared.isBlocked(trimmedName) else {
            errorKey = "auth.oauth.signup.contentFilter"
            DPHapticCenter.shared.emit(.warning)
            return
        }
        isNameFocused = false
        isWorking = true
        errorKey = nil
        Task {
            defer { isWorking = false }
            do {
                try await oauthClient.signup(
                    SsoSignupRequest(
                        uuid: uuid,
                        username: trimmedName,
                        termAgree: true,
                        privacyAgree: true,
                        termsVersion: terms.version,
                        privacyVersion: privacy.version
                    )
                )
                try await session.finishExternalLogin()
            } catch {
                errorKey = "auth.oauth.signup.error"
                DPHapticCenter.shared.emit(.error)
            }
        }
    }
}

nonisolated func oauthString(_ key: String, locale: Locale? = nil) -> String {
    AppLocalization.string(key, table: "OAuth", locale: locale)
}
