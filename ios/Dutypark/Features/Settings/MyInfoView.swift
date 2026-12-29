import PhotosUI
import SwiftUI
import UIKit

nonisolated struct MyInfoAccountActionVisibility {
    let isImpersonating: Bool
    let hasPassword: Bool
    let email: String?

    var showsAccountControls: Bool { !isImpersonating }
    var showsPasswordChange: Bool {
        showsAccountControls && hasPassword
            && email?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
}

nonisolated enum AppleLinkFailure: Equatable {
    case unavailable
    case retry(String)

    init?(_ error: Error) {
        switch error {
        case let apple as AppleSignInError:
            switch apple {
            case .configurationUnavailable: self = .unavailable
            case .providerUnavailable, .invalidCredential, .stateMismatch: self = .retry(error.localizedDescription)
            case .cancelled: return nil
            }
        case let api as APIError:
            switch api {
            case .transport:
                self = .retry(error.localizedDescription)
            case .server(_, let code), .serverWithDetails(_, let code, _):
                switch code {
                case "auth.apple.configurationUnavailable": self = .unavailable
                case "auth.apple.provider.unavailable", "auth.apple.credential.invalid":
                    self = .retry(error.localizedDescription)
                default: return nil
                }
            default: return nil
            }
        default: return nil
        }
    }
}

/// Account-owned settings. Preferences that are not tied to the account identity stay in
/// `SettingsView`.
struct MyInfoView: View {
    /// How far the name's edit button reaches above and below its row: a 44pt target over a
    /// row about 20pt tall.
    private static let nameEditTargetOverhang: CGFloat = 12

    @EnvironmentObject private var session: SessionStore
    @StateObject private var model = SettingsViewModel()
    // Account deletion unregisters the device, so the account screen keeps the push
    // manager even though the notification preferences live in `SettingsView`.
    @StateObject private var push = APNsRegistrationManager.shared
    @StateObject private var aiConsent = AIScheduleParsingConsentStore.shared
    @State private var oauthClient = MobileOAuthClient()
    @State private var appleSignInClient = AppleSignInClient()
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoToCrop: UIImage?
    @State private var cameraPhoto: UIImage?
    @State private var showPhotoLibrary = false
    @State private var showCamera = false
    @State private var showPattern = false
    @State private var showVisibility = false
    @State private var showAIConsentConfirmation = false
    @State private var showPassword = false
    @State private var showAuxiliary = false
    @State private var showNameChange = false
    @State private var showAccountDeletion = false
    @State private var accountDeletionIsWorking = false
    @State private var confirmation: SettingsConfirmation?
    @State private var confirmationAction = SettingsDestructiveActionGate()
    @State private var isLinking: OAuthProvider?
    @State private var isUnlinking: OAuthProvider?
    @State private var socialManagementPresentation: SettingsSocialManagementPresentation?
    @State private var socialAction = SettingsDestructiveActionGate()
    @State private var appleLinkFailure: AppleLinkFailure?
    @State private var oauthNoticeMessage: String?
    @State private var photoNoticeMessage: String?
    private let onProfilePhotoChanged: () -> Void
    private let onProfilePhotoStateChanged: (Bool, Int64) -> Void
    private let onProfileNameChanged: () -> Void
    private let settingsService = SettingsService()

    init(
        onProfilePhotoChanged: @escaping () -> Void = {},
        onProfilePhotoStateChanged: @escaping (Bool, Int64) -> Void = { _, _ in },
        onProfileNameChanged: @escaping () -> Void = {}
    ) {
        self.onProfilePhotoChanged = onProfilePhotoChanged
        self.onProfilePhotoStateChanged = onProfilePhotoStateChanged
        self.onProfileNameChanged = onProfileNameChanged
    }

    var body: some View {
        Group {
            if model.member == nil, model.isLoadingMember || !model.didAttemptMemberLoad {
                ProgressView(SettingsLocalization.string("settings.loading"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.member == nil {
                DPErrorState(
                    title: SettingsLocalization.string("settings.error.load"),
                    retryTitle: SettingsLocalization.string("settings.action.retry"),
                    retryAction: { Task { await model.load(.myInfo, snapshotScope: snapshotScope) } }
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: DPSpacing.medium) {
                        profileSection
                        patternSection
                        visibilitySection
                        aiConsentSection
                        if model.loadedSections.isSuperset(of: [.family, .managers]) {
                            managerSection
                        } else if isLoadingSection(.family) || isLoadingSection(.managers) {
                            sectionLoadingCard(title: "settings.manager.title", icon: "shield")
                        }
                        if model.loadedSections.contains(.managedAccounts) {
                            managedAccountSection
                        } else if isLoadingSection(.managedAccounts) {
                            sectionLoadingCard(title: "settings.managed.title", icon: "person.2")
                        }
                        if model.loadedSections.contains(.sessions) {
                            sessionSection
                        } else if isLoadingSection(.sessions) {
                            sectionLoadingCard(title: "settings.sessions.title", icon: "iphone")
                        }
                        if accountActionVisibility.showsAccountControls {
                            socialSection
                            accountSection
                        }
                    }
                    .padding(.horizontal, DPSpacing.medium)
                    .padding(.top, DPSpacing.large)
                    .padding(.bottom, DPSpacing.extraLarge)
                }
                .background(DPColor.backgroundSecondary)
                .refreshable { await model.load(.myInfo, snapshotScope: snapshotScope) }
            }
        }
        .accessibilityIdentifier("screen.myInfo")
        .task { await model.load(.myInfo, snapshotScope: snapshotScope) }
        .task(id: model.member?.id) {
            guard let memberID = model.member?.id else { return }
            await aiConsent.load(for: memberID)
        }
        .onChange(of: isImpersonating) { _, isImpersonating in
            guard isImpersonating else { return }
            socialManagementPresentation = nil
            showPassword = false
            showAccountDeletion = false
        }
        .onChange(of: accountActionVisibility.showsPasswordChange) { _, canShowPasswordChange in
            if !canShowPasswordChange { showPassword = false }
        }
        .onChange(of: model.member) { _, member in
            guard let member else { return }
            onProfilePhotoStateChanged(member.hasProfilePhoto, member.profilePhotoVersion)
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await upload(item) }
        }
        .photosPicker(
            isPresented: $showPhotoLibrary,
            selection: $selectedPhoto,
            matching: .images
        )
        .fullScreenCover(isPresented: $showCamera, onDismiss: cameraDidDismiss) {
            ProfileCameraPicker { image in
                cameraPhoto = image
                showCamera = false
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showPassword) {
            if accountActionVisibility.showsPasswordChange,
               let memberID = model.member?.id {
                DPModalOverlay(
                    onDismiss: { showPassword = false },
                    closeOnBackdrop: false,
                    canDismiss: !model.isWorking
                ) { availableSize, dismiss in
                    PasswordChangeView(
                        memberID: memberID,
                        model: model,
                        maximumHeight: availableSize.height,
                        dismiss: dismiss
                    ) {
                        showPassword = false
                        await session.logout()
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showPattern) {
            DPModalOverlay(onDismiss: { showPattern = false }) { availableSize, dismiss in
                DutyPatternSettingsModal(
                    model: model,
                    maximumHeight: availableSize.height
                ) {
                    dismiss()
                }
            }
        }
        .fullScreenCover(isPresented: $showVisibility) {
            DPModalOverlay(
                onDismiss: { showVisibility = false },
                closeOnBackdrop: !model.isWorking,
                canDismiss: !model.isWorking
            ) { availableSize, dismiss in
                VisibilitySettingsModal(
                    model: model,
                    maximumHeight: availableSize.height,
                    dismiss: dismiss
                )
            }
        }
        .fullScreenCover(isPresented: $showAIConsentConfirmation) {
            if let memberID = model.member?.id {
                DPModalOverlay(
                    onDismiss: { showAIConsentConfirmation = false },
                    canDismiss: !aiConsent.isUpdating
                ) { availableSize, dismiss in
                    AIScheduleConsentActivationModal(
                        store: aiConsent,
                        memberID: memberID,
                        maximumHeight: availableSize.height,
                        dismiss: dismiss
                    )
                }
            }
        }
        .fullScreenCover(isPresented: $showAuxiliary) {
            DPModalOverlay(
                onDismiss: { showAuxiliary = false },
                closeOnBackdrop: false,
                canDismiss: !model.isWorking
            ) { availableSize, dismiss in
                AuxiliaryAccountModal(
                    model: model,
                    maximumHeight: availableSize.height,
                    dismiss: dismiss
                )
            }
        }
        .fullScreenCover(isPresented: $showNameChange) { nameChangeModal }
        .fullScreenCover(isPresented: $showAccountDeletion) {
            if accountActionVisibility.showsAccountControls,
               let memberID = model.member?.id,
               let memberName = model.member?.name {
                DPModalOverlay(
                    onDismiss: { showAccountDeletion = false },
                    closeOnBackdrop: false,
                    canDismiss: !accountDeletionIsWorking
                ) { availableSize, dismiss in
                    AccountDeletionView(
                        memberID: memberID,
                        policyModel: model,
                        push: push,
                        memberName: memberName,
                        maximumHeight: availableSize.height,
                        dismiss: dismiss,
                        workingChanged: { accountDeletionIsWorking = $0 }
                    )
                }
            }
        }
        .fullScreenCover(item: $socialManagementPresentation) { presentation in
            if accountActionVisibility.showsAccountControls {
                DPModalOverlay(
                    onDismiss: { socialManagementPresentation = nil },
                    canDismiss: !socialAction.isWorking
                ) { availableSize, dismiss in
                    SocialConnectionManagementView(
                        state: socialManagementState(for: presentation.provider),
                        maximumHeight: availableSize.height,
                        dismiss: dismiss,
                        connect: { await link(presentation.provider) },
                        unlink: { await unlink(presentation.provider) }
                    )
                }
            }
        }
        .fullScreenCover(item: $confirmation) { requestedAction in
            DPModalOverlay(
                maximumContentWidth: DPConfirmationPanel.maximumWidth,
                onDismiss: { confirmation = nil },
                canDismiss: !confirmationIsWorking,
                dismissHaptic: nil
            ) { availableSize, confirmationDismiss in
                DPConfirmationPanel(
                    title: SettingsLocalization.string(requestedAction.titleKey),
                    message: requestedAction.message,
                    confirmTitle: SettingsLocalization.string(requestedAction.confirmTitleKey),
                    cancelTitle: SettingsLocalization.string("settings.action.cancel"),
                    isDestructive: requestedAction.isDestructive,
                    isWorking: confirmationIsWorking,
                    maximumHeight: availableSize.height,
                    cancel: confirmationDismiss,
                    confirm: {
                        performConfirmation(requestedAction, dismiss: confirmationDismiss)
                    }
                )
            }
        }
        .sheet(isPresented: cropSheetBinding) {
            if let photoToCrop {
                ProfilePhotoCropView(image: photoToCrop) { jpeg in
                    self.photoToCrop = nil
                    photoNoticeMessage = nil
                    Task {
                        if await model.uploadProfilePhoto(jpeg) {
                            notifyProfilePhotoState()
                            onProfilePhotoChanged()
                        }
                    }
                } onCancel: {
                    self.photoToCrop = nil
                } onError: { error in
                    self.photoToCrop = nil
                    showPhotoError(error)
                }
            }
        }
        .alert(SettingsLocalization.string("settings.notice.title"), isPresented: noticeBinding) {
            Button(SettingsLocalization.string("settings.action.confirm")) {
                model.noticeKey = nil
                oauthNoticeMessage = nil
                photoNoticeMessage = nil
            }
        } message: {
            if let oauthNoticeMessage {
                Text(verbatim: oauthNoticeMessage)
            } else if let photoNoticeMessage {
                Text(verbatim: photoNoticeMessage)
            } else if let key = model.noticeKey {
                SettingsLocalization.text(key)
            }
        }
        .alert(SettingsLocalization.string("settings.notice.title"), isPresented: aiConsentErrorBinding) {
            Button(SettingsLocalization.string("settings.action.confirm")) {
                aiConsent.dismissError()
            }
        } message: {
            if let key = aiConsent.errorKey {
                SettingsLocalization.text(key)
            }
        }
        .disabled(
            model.isWorking || confirmationAction.isWorking || session.isReturningToOriginalAccount
        )
    }

    @ViewBuilder
    private var nameChangeModal: some View {
        if let member = model.member {
            DPModalOverlay(
                onDismiss: { showNameChange = false },
                closeOnBackdrop: false,
                canDismiss: !model.isWorking
            ) { availableSize, dismiss in
                ProfileNameChangeModal(
                    model: model,
                    currentName: member.name,
                    maximumHeight: availableSize.height,
                    dismiss: dismiss,
                    save: { name in await saveName(name, dismiss: dismiss) }
                )
            }
        }
    }

    private func saveName(_ name: String, dismiss: () -> Void) async {
        guard await model.updateName(name) else { return }
        if let renamed = model.member, let memberID = renamed.id {
            await session.applyCurrentMemberName(renamed.name, memberID: memberID)
        }
        onProfileNameChanged()
        dismiss()
    }

    private var profileSection: some View {
        let cameraForeground = DPColor.textOnDark
        let cameraBackground = DPColor.accent
        let cameraBorder = DPColor.backgroundCard
        let touchTarget = DPSize.minimumTouchTarget
        return SettingsCard(title: "settings.profile.title", icon: "person") {
            HStack(spacing: DPSpacing.medium) {
                Menu {
                    Button {
                        DPHapticCenter.shared.emit(.selection)
                        showCamera = true
                    } label: {
                        Label(
                            SettingsLocalization.string("settings.photo.take"),
                            systemImage: "camera"
                        )
                    }
                    .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                    .accessibilityIdentifier("settings.photo.take")

                    Button {
                        DPHapticCenter.shared.emit(.selection)
                        showPhotoLibrary = true
                    } label: {
                        Label(
                            SettingsLocalization.string("settings.photo.library"),
                            systemImage: "photo.on.rectangle"
                        )
                    }
                    .accessibilityIdentifier("settings.photo.library")

                    if hasVisibleProfilePhoto {
                        Divider()
                        Button(role: .destructive) {
                            DPHapticCenter.shared.emit(.warning)
                            confirmation = .deleteProfilePhoto
                        } label: {
                            Label(
                                SettingsLocalization.string("settings.photo.delete"),
                                systemImage: "trash"
                            )
                        }
                        .accessibilityIdentifier("settings.photo.delete")
                    }
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        profilePhoto

                        Image(systemName: "camera.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(cameraForeground)
                            .frame(width: 30, height: 30)
                            .background(cameraBackground, in: Circle())
                            .overlay(Circle().stroke(cameraBorder, lineWidth: 2))
                            .frame(width: touchTarget, height: touchTarget)
                            .offset(x: DPSpacing.small, y: DPSpacing.small)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SettingsLocalization.text("settings.photo.actions"))
                .accessibilityIdentifier("settings.photo.actions")

                VStack(alignment: .leading, spacing: DPSpacing.small) {
                    HStack(alignment: .center, spacing: DPSpacing.small) {
                        memberInfoRow("person", "settings.profile.name", model.member?.name ?? "-")
                        if model.member != nil {
                            Button {
                                DPHapticCenter.shared.emit(.routine)
                                model.clearNotice()
                                withoutPresentationAnimation { showNameChange = true }
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(DPColor.accent)
                                    .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, -Self.nameEditTargetOverhang)
                            .accessibilityLabel(SettingsLocalization.text("settings.name.change"))
                            .accessibilityIdentifier("settings.name.change")
                        }
                    }
                    memberInfoRow("building.2", "settings.profile.team", model.member?.team ?? "-")
                    if let email = model.member?.email {
                        memberInfoRow("envelope", "settings.profile.email", email, isIdentifier: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var hasVisibleProfilePhoto: Bool {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-profile-photo") {
            return true
        }
#endif
        return model.member?.hasProfilePhoto == true
    }

    @ViewBuilder
    private var profilePhoto: some View {
        DPProfileAvatar(
            memberID: model.member?.id,
            hasProfilePhoto: model.member?.hasProfilePhoto,
            profilePhotoVersion: model.member?.profilePhotoVersion ?? 0,
            size: 80
        )
    }

    private var patternSection: some View {
        SettingsCard(title: "settings.pattern.title", icon: "calendar.badge.clock") {
            if model.dutyPatternLoadFailed {
                HStack {
                    SettingsLocalization.text("settings.pattern.loadFailed")
                        .font(DPTypography.supporting)
                        .foregroundStyle(DPColor.textSecondary)
                    Spacer()
                    Button(SettingsLocalization.string("settings.action.retry")) {
                        Task { await model.reloadDutyPattern() }
                    }
                    .buttonStyle(DPSecondaryButtonStyle())
                }
            } else if !model.loadedSections.contains(.dutyPattern) {
                sectionProgress
            } else if let pattern = model.dutyPattern {
                DutyPatternSummary(pattern: pattern) {
                    DPHapticCenter.shared.emit(.routine)
                    withoutPresentationAnimation { showPattern = true }
                }
            }
        }
    }

    private var visibilitySection: some View {
        SettingsCard(title: "settings.visibility.title", icon: "eye") {
            VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                SettingsLocalization.text("settings.visibility.current")
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textPrimary)
                SettingsLocalization.text("settings.visibility.description")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textSecondary)
            }
            Button {
                DPHapticCenter.shared.emit(.routine)
                withoutPresentationAnimation { showVisibility = true }
            } label: {
                HStack(spacing: DPSpacing.small) {
                    Circle()
                        .fill(visibilityColor(model.member?.calendarVisibility ?? .friends))
                        .frame(width: 8, height: 8)
                    SettingsLocalization.text(visibilityLabelKey(model.member?.calendarVisibility ?? .friends))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                }
                .font(DPTypography.bodyMedium)
                .foregroundStyle(DPColor.textPrimary)
                .padding(.horizontal, DPSpacing.medium)
                .frame(minHeight: DPSize.minimumTouchTarget)
                .background(DPColor.backgroundTertiary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
            }
            .buttonStyle(.plain)
        }
    }

    private var aiConsentSection: some View {
        SettingsCard(title: "settings.aiConsent.title", icon: "sparkles") {
            Button(action: toggleAIConsent) {
                HStack(spacing: DPSpacing.medium) {
                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        SettingsLocalization.text("settings.aiConsent.toggle")
                            .font(DPTypography.bodyMedium)
                            .foregroundStyle(DPColor.textPrimary)
                        SettingsLocalization.text("settings.aiConsent.description")
                            .font(DPTypography.supporting)
                            .foregroundStyle(DPColor.textSecondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: DPSpacing.small)
                    if aiConsent.isLoading || aiConsent.isUpdating {
                        ProgressView()
                            .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                            .accessibilityLabel(SettingsLocalization.string("settings.aiConsent.updating"))
                    } else {
                        SettingsSwitch(isOn: aiConsent.isEnabled)
                    }
                }
                .padding(.horizontal, DPSpacing.compact)
                .frame(minHeight: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(aiConsent.isLoading || aiConsent.isUpdating || aiConsent.response == nil)
            .accessibilityLabel(SettingsLocalization.string("settings.aiConsent.toggle"))
            .accessibilityValue(SettingsLocalization.string(
                aiConsent.isEnabled ? "settings.accessibility.on" : "settings.accessibility.off"
            ))
            .accessibilityAddTraits(.isButton)

            SettingsLocalization.text("settings.aiConsent.dataFlow")
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if aiConsent.response?.needsRenewal == true {
                Label(SettingsLocalization.string("settings.aiConsent.renewalRequired"), systemImage: "exclamationmark.circle")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.warning)
            }

            if aiConsent.response == nil, !aiConsent.isLoading {
                Button(SettingsLocalization.string("settings.action.retry")) {
                    guard let memberID = model.member?.id else { return }
                    Task { await aiConsent.load(for: memberID, force: true) }
                }
                .buttonStyle(DPOutlineButtonStyle())
            }

            NavigationLink {
                AIScheduleConsentPolicyView(
                    store: aiConsent,
                    memberID: model.member?.id
                )
            } label: {
                HStack(spacing: DPSpacing.small) {
                    Image(systemName: "doc.text")
                    SettingsLocalization.text("settings.aiConsent.policy")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DPColor.textMuted)
                }
                .font(DPTypography.body)
                .foregroundStyle(DPColor.textPrimary)
                .frame(minHeight: DPSize.minimumTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded {
                DPHapticCenter.shared.emit(.routine)
            })
        }
    }

    private var aiConsentErrorBinding: Binding<Bool> {
        Binding(
            get: { aiConsent.errorKey != nil && !showAIConsentConfirmation },
            set: { if !$0 { aiConsent.dismissError() } }
        )
    }

    private func toggleAIConsent() {
        guard let memberID = model.member?.id else { return }
        if aiConsent.isEnabled {
            DPHapticCenter.shared.emit(.selection)
            Task { _ = await aiConsent.revoke(for: memberID) }
            return
        }

        switch AIScheduleConsentSettingsActivationPolicy.decision(response: aiConsent.response) {
        case .showAgreement:
            aiConsent.dismissError()
            showAIConsentConfirmation = true
        case let .grant(policyVersion):
            aiConsent.dismissError()
            DPHapticCenter.shared.emit(.selection)
            Task {
                _ = await aiConsent.grant(for: memberID, policyVersion: policyVersion)
            }
        case .unavailable:
            aiConsent.reportLoadFailure()
            DPHapticCenter.shared.emit(.warning)
        }
    }

    private func visibilityLabelKey(_ visibility: Visibility) -> String {
        switch visibility {
        case .publicAccess: "settings.visibility.public"
        case .friends: "settings.visibility.friends"
        case .family: "settings.visibility.family"
        case .privateAccess: "settings.visibility.private"
        case .unknown: "settings.visibility.friends"
        }
    }

    private func visibilityColor(_ visibility: Visibility) -> Color {
        switch visibility {
        case .publicAccess: DPColor.success
        case .friends: DPColor.accent
        case .family: DPColor.warning
        case .privateAccess: DPColor.danger
        case .unknown: DPColor.accent
        }
    }

    private var managerSection: some View {
        SettingsCard(title: "settings.manager.title", icon: "shield") {
            Label(SettingsLocalization.string("settings.manager.description"), systemImage: "info.circle")
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textSecondary)
            if !model.availableManagers.isEmpty {
                Menu {
                    ForEach(model.availableManagers, id: \.id) { member in
                        if let id = member.id {
                            Button(member.name) { Task { await model.assignManager(id) } }
                        }
                    }
                } label: {
                    HStack {
                        SettingsLocalization.text("settings.manager.add")
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
            }
            if model.managers.isEmpty {
                SettingsLocalization.text("settings.manager.empty")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textMuted)
            } else {
                ForEach(model.managers, id: \.id) { manager in
                    HStack {
                        Text(manager.name).font(DPTypography.body)
                        Spacer()
                        DPIconActionButton(
                            systemImage: "trash",
                            label: SettingsLocalization.string("settings.manager.remove"),
                            tone: .danger
                        ) {
                            guard let id = manager.id else { return }
                            confirmation = .removeManager(id: id, name: manager.name)
                        }
                        .padding(.trailing, DPSpacing.extraSmall - DPIconActionMetrics.touchPadding)
                    }
                    .padding(.leading, DPSpacing.compact)
                    .background(DPColor.backgroundHover, in: RoundedRectangle(cornerRadius: DPRadius.standard))
                }
            }

        }
    }

    private var managedAccountSection: some View {
        SettingsCard(title: "settings.managed.title", icon: "person.2") {
            if case .authenticated(let loginMember) = session.state, loginMember.isImpersonating {
                Button {
                    Task { await session.restoreOriginalAccount() }
                } label: {
                    Label(SettingsLocalization.string("settings.managed.restore"), systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPSecondaryButtonStyle())
            }
            ForEach(model.managedMembers, id: \.id) { member in
                HStack(spacing: DPSpacing.compact) {
                    DPProfileAvatar(
                        memberID: member.id,
                        hasProfilePhoto: member.hasProfilePhoto,
                        profilePhotoVersion: member.profilePhotoVersion,
                        size: 40
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(member.name).font(DPTypography.bodyMedium).foregroundStyle(DPColor.textPrimary)
                        if let team = member.team {
                            Text(team).font(DPTypography.caption).foregroundStyle(DPColor.textMuted)
                        }
                    }
                    Spacer()
                    Button {
                        guard let id = member.id else { return }
                        confirmation = .switchManagedAccount(id: id, name: member.name)
                    } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                            .background(DPColor.accentSoft, in: RoundedRectangle(cornerRadius: DPRadius.standard))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(DPColor.accent)
                    .accessibilityLabel(SettingsLocalization.string("settings.managed.switch"))
                }
                .padding(DPSpacing.compact)
                .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
            }
            Button {
                DPHapticCenter.shared.emit(.routine)
                withoutPresentationAnimation { showAuxiliary = true }
            } label: {
                Label(SettingsLocalization.string("settings.auxiliary.create"), systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(DashedSettingsButtonStyle())
        }
    }

    private var sessionSection: some View {
        VStack(alignment: .leading, spacing: DPSpacing.medium) {
            HStack(alignment: .center, spacing: DPSpacing.small) {
                Label(SettingsLocalization.string("settings.sessions.title"), systemImage: "iphone")
                    .font(DPTypography.heading)
                    .foregroundStyle(DPColor.textPrimary)
                    .symbolRenderingMode(.monochrome)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if otherSessionCount > 0 {
                    Button {
                        withoutPresentationAnimation {
                            confirmation = .session(.otherSessions(count: otherSessionCount))
                        }
                    } label: {
                        Label(
                            SettingsLocalization.string("settings.sessions.revokeOthers"),
                            systemImage: "rectangle.portrait.and.arrow.right"
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                    .buttonStyle(DangerSoftButtonStyle())
                    .disabled(model.isWorking)
                    .accessibilityIdentifier("settings.sessions.revokeOthers")
                }
            }

            if model.sessions.isEmpty {
                SettingsLocalization.text("settings.sessions.empty")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 72)
            } else {
                VStack(alignment: .leading, spacing: DPSpacing.medium) {
                    ForEach(SettingsSessionListPolicy.preview(model.sessions)) { token in
                        SettingsSessionCard(token: token) {
                            withoutPresentationAnimation {
                                confirmation = .session(.session(token))
                            }
                        }
                    }
                }

                if SettingsSessionListPolicy.showsViewAll(model.sessions) {
                    NavigationLink {
                        SettingsSessionListView(model: model)
                    } label: {
                        HStack(spacing: DPSpacing.small) {
                            Text(verbatim: SettingsSessionListPolicy.viewAllTitle(totalCount: model.sessions.count))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DPColor.textMuted)
                        }
                        .font(DPTypography.bodyMedium)
                        .foregroundStyle(DPColor.accent)
                        .frame(minHeight: DPSize.minimumTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(TapGesture().onEnded {
                        DPHapticCenter.shared.emit(.routine)
                    })
                    .accessibilityIdentifier("settings.sessions.viewAll")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dpCard(padding: DPSpacing.large)
    }

    private var socialSection: some View {
        SettingsCard(title: "settings.social.title", icon: "link") {
            socialRow(
                .kakao,
                connected: model.member?.kakaoId != nil
            )
            socialRow(
                .naver,
                connected: model.member?.naverId != nil
            )
            if model.member?.appleId == nil, appleLinkFailure == .unavailable {
                HStack(spacing: DPSpacing.compact) {
                    Image(systemName: "apple.logo")
                        .accessibilityHidden(true)
                    SettingsLocalization.text("settings.social.appleUnavailable")
                        .font(DPTypography.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(DPColor.textSecondary)
                .padding(DPSpacing.compact)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
            } else {
                socialRow(.apple, connected: model.member?.appleId != nil)
            }
        }
    }

    private var isImpersonating: Bool {
        if case .authenticated(let member) = session.state { return member.isImpersonating }
        return false
    }

    private var accountActionVisibility: MyInfoAccountActionVisibility {
        MyInfoAccountActionVisibility(
            isImpersonating: isImpersonating,
            hasPassword: model.member?.hasPassword == true,
            email: model.member?.email
        )
    }

    private var accountSection: some View {
        SettingsCard(title: "settings.account.title", icon: "lock") {
            // Stacked when both labels do not fit whole, so neither is truncated at 375pt.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DPSpacing.compact) { accountButtons }
                VStack(spacing: DPSpacing.compact) { accountButtons }
            }
        }
    }

    @ViewBuilder
    private var accountButtons: some View {
        if accountActionVisibility.showsPasswordChange {
            Button {
                guard accountActionVisibility.showsPasswordChange else { return }
                DPHapticCenter.shared.emit(.routine)
                withoutPresentationAnimation { showPassword = true }
            } label: {
                Label(SettingsLocalization.string("settings.password.change"), systemImage: "lock.rotation")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentSoftButtonStyle())
        }
        Button {
            guard accountActionVisibility.showsAccountControls else { return }
            withoutPresentationAnimation { showAccountDeletion = true }
        } label: {
            Label(SettingsLocalization.string("settings.account.delete"), systemImage: "person.crop.circle.badge.xmark")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(DangerSoftButtonStyle())
        .accessibilityIdentifier("settings.account.delete")
    }

    private var snapshotScope: MyInfoSnapshotScope? {
        guard case .authenticated(let member) = session.state,
              let generation = session.authenticationSessionGenerationForCurrentAccount
        else { return nil }
        return MyInfoSnapshotScope(memberID: member.id, sessionGeneration: generation)
    }

    private func isLoadingSection(_ section: SettingsLoadedSection) -> Bool {
        model.loadingSections.contains(section) && !model.loadedSections.contains(section)
    }

    private func sectionLoadingCard(title: String, icon: String) -> some View {
        SettingsCard(title: title, icon: icon) { sectionProgress }
    }

    private var sectionProgress: some View {
        HStack {
            Spacer()
            ProgressView().tint(DPColor.accent)
            Spacer()
        }
        .frame(minHeight: 72)
    }

    private var otherSessionCount: Int {
        model.sessions.filter(SettingsSessionPolicy.canRevoke).count
    }

    private var connectedSocialProviderCount: Int {
        [model.member?.kakaoId, model.member?.naverId, model.member?.appleId]
            .compactMap { $0 }
            .count
    }

    private var noticeBinding: Binding<Bool> {
        Binding(
            get: {
                model.noticeKey != nil
                    || oauthNoticeMessage != nil
                    || photoNoticeMessage != nil
            },
            set: {
                if !$0 {
                    model.noticeKey = nil
                    oauthNoticeMessage = nil
                    photoNoticeMessage = nil
                }
            }
        )
    }

    private var cropSheetBinding: Binding<Bool> {
        Binding(get: { photoToCrop != nil }, set: { if !$0 { photoToCrop = nil } })
    }

    /// Identifiers such as the email stay on one line and truncate in the middle; others wrap.
    private func memberInfoRow(
        _ icon: String,
        _ labelKey: String,
        _ value: String,
        isIdentifier: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DPSpacing.small) {
            Image(systemName: icon)
                .frame(width: DPSize.iconSmall)
                .foregroundStyle(DPColor.textSecondary)
            SettingsLocalization.text(labelKey)
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textSecondary)
                .frame(width: 48, alignment: .leading)
            Text(verbatim: value)
                .font(DPTypography.bodyMedium)
                .foregroundStyle(DPColor.textPrimary)
                .lineLimit(isIdentifier ? 1 : nil)
                .minimumScaleFactor(isIdentifier ? 0.8 : 1)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: !isIdentifier)
        }
    }

    private func socialRow(
        _ provider: OAuthProvider,
        connected: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            socialActionRow(provider, connected: connected)
            if provider == .apple, !connected, case let .retry(message) = appleLinkFailure {
                Text(verbatim: message)
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DPSpacing.compact)
        .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
        .frame(minHeight: DPSize.minimumTouchTarget)
    }

    private func socialActionRow(
        _ provider: OAuthProvider,
        connected: Bool
    ) -> some View {
        HStack(spacing: DPSpacing.compact) {
            Group {
                if provider == .apple {
                    Image(systemName: "apple.logo")
                } else {
                    Text(provider == .kakao ? "K" : "N")
                }
            }
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(provider == .kakao ? DPColor.textOnLight : DPColor.textOnDark)
                .frame(width: 32, height: 32)
                .background(socialProviderColor(provider))
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.small))
                .accessibilityHidden(true)
            Text(SettingsSocialManagementPolicy.providerName(provider))
                .font(DPTypography.bodyMedium)
                .foregroundStyle(DPColor.textPrimary)
            Spacer(minLength: DPSpacing.small)
            switch SettingsSocialRowAction.resolve(isConnected: connected) {
            case .manage:
                Label(SettingsLocalization.string("settings.social.connected"), systemImage: "checkmark.circle.fill")
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.success)
                    .fixedSize()
                Button {
                    guard !isImpersonating, !socialAction.isWorking else { return }
                    withoutPresentationAnimation {
                        DPHapticCenter.shared.emit(.routine)
                        socialManagementPresentation = .init(provider: provider)
                    }
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                        .background(DPColor.backgroundTertiary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
                }
                .buttonStyle(.plain)
                .foregroundStyle(DPColor.textSecondary)
                .disabled(isImpersonating || socialAction.isWorking)
                .accessibilityLabel(SettingsSocialManagementPolicy.manageLabel(for: provider))
                .accessibilityHint(SettingsLocalization.string("settings.social.manageHint"))
                .accessibilityIdentifier("settings.social.manage.\(provider.rawValue.lowercased())")
            case .connect:
                Button {
                    guard !isImpersonating, !socialAction.isWorking else { return }
                    Task { await link(provider) }
                } label: {
                    HStack(spacing: DPSpacing.extraSmall) {
                        if isLinking == provider {
                            ProgressView()
                                .tint(DPColor.accent)
                            SettingsLocalization.text("settings.social.linking")
                        } else if provider == .apple, case .retry = appleLinkFailure {
                            Image(systemName: "arrow.clockwise")
                            SettingsLocalization.text("settings.action.retry")
                        } else {
                            Image(systemName: "link.badge.plus")
                            SettingsLocalization.text("settings.social.connect")
                        }
                    }
                    .fixedSize()
                }
                .buttonStyle(AccentSoftButtonStyle())
                .disabled(isImpersonating || socialAction.isWorking)
                .accessibilityIdentifier("settings.social.connect.\(provider.rawValue.lowercased())")
            }
        }
    }

    private func upload(_ item: PhotosPickerItem) async {
        defer { selectedPhoto = nil }
        do {
            guard let picked = try await item.loadTransferable(type: ProfilePhotoPickerImage.self) else {
                throw ProfilePhotoProcessingError.invalidImage
            }
            photoToCrop = picked.image
        } catch let error as ProfilePhotoProcessingError {
            showPhotoError(error)
        } catch {
            showPhotoError(.invalidImage)
        }
    }

    private func cameraDidDismiss() {
        guard let cameraPhoto else { return }
        self.cameraPhoto = nil
        guard let image = ProfilePhotoCropper.downsampledImage(cameraPhoto) else {
            showPhotoError(.invalidImage)
            return
        }
        photoToCrop = image
    }

    private func showPhotoError(_ error: ProfilePhotoProcessingError) {
        photoNoticeMessage = error.userMessage
        model.noticeKey = nil
        model.noticeIsError = true
        DPHapticCenter.shared.emit(.error)
    }

    private func link(_ provider: OAuthProvider) async {
        guard !isImpersonating else { return }
        guard isLinking == nil, isUnlinking == nil, socialAction.start() else { return }
        isLinking = provider
        defer {
            isLinking = nil
            socialAction.finish()
        }
        do {
            if provider == .apple {
                appleLinkFailure = nil
                try await appleSignInClient.link()
            } else {
                try await oauthClient.link(provider: provider)
            }
            await model.reloadMember()
            oauthNoticeMessage = nil
            model.showNotice("settings.social.linked")
            DPHapticCenter.shared.emit(.success)
        } catch MobileOAuthError.cancelled {
            return
        } catch AppleSignInError.cancelled {
            return
        } catch {
            if provider == .apple, let failure = AppleLinkFailure(error) {
                appleLinkFailure = failure
            } else {
                oauthNoticeMessage = error.localizedDescription
                model.noticeIsError = true
            }
            DPHapticCenter.shared.emit(.error)
        }
    }

    private func unlink(_ provider: OAuthProvider) async {
        guard !isImpersonating else { return }
        guard SettingsSocialUnlinkPolicy.canUnlink(
            connectedProviderCount: connectedSocialProviderCount
        ) else {
            model.noticeIsError = true
            model.noticeKey = "settings.social.unlinkLastAuthenticationMethod"
            DPHapticCenter.shared.emit(.warning)
            return
        }
        guard isLinking == nil, isUnlinking == nil, socialAction.start() else { return }
        isUnlinking = provider
        defer {
            isUnlinking = nil
            socialAction.finish()
        }

        do {
            try await settingsService.unlinkSocialAccount(provider)
            await model.reloadMember()
            model.showNotice("settings.social.unlinked")
            DPHapticCenter.shared.emit(.success)
        } catch {
            model.noticeIsError = true
            model.noticeKey = SettingsSocialUnlinkPolicy.noticeKey(for: error)
            DPHapticCenter.shared.emit(.error)
        }
    }

    private func socialManagementState(for provider: OAuthProvider) -> SettingsSocialManagementState {
        let connected: Bool
        switch provider {
        case .kakao: connected = model.member?.kakaoId != nil
        case .naver: connected = model.member?.naverId != nil
        case .apple: connected = model.member?.appleId != nil
        }
        return SettingsSocialManagementState(
            provider: provider,
            isConnected: connected,
            connectedProviderCount: connectedSocialProviderCount,
            linkingProvider: isLinking,
            unlinkingProvider: isUnlinking,
            isImpersonating: isImpersonating
        )
    }

    private func socialProviderColor(_ provider: OAuthProvider) -> Color {
        switch provider {
        case .kakao: Color(red: 1, green: 0.9, blue: 0)
        case .naver: Color(red: 0.01, green: 0.78, blue: 0.28)
        case .apple: DPColor.surfaceStrong
        }
    }

    private var confirmationIsWorking: Bool {
        confirmationAction.isWorking || model.isWorking
    }

    private func performConfirmation(
        _ requestedAction: SettingsConfirmation,
        dismiss: @escaping () -> Void
    ) {
        guard confirmationAction.start() else { return }
        if requestedAction.requiresWarning {
            DPHapticCenter.shared.emit(.warning)
        }
        Task {
            switch requestedAction {
            case .deleteProfilePhoto:
                if await model.deleteProfilePhoto() {
                    notifyProfilePhotoState()
                    onProfilePhotoChanged()
                }
            case .removeManager(let id, _):
                await model.unassignManager(id)
            case .switchManagedAccount(let id, _):
                do {
                    try await session.impersonate(memberId: id)
                } catch {
                    DPHapticCenter.shared.emit(.error)
                    confirmationAction.finish()
                    // Otherwise the sign-out alert or the retry screen reports it.
                    guard case .authenticated = session.state else { return }
                    model.noticeIsError = true
                    model.noticeKey = "settings.managed.switchFailed"
                    dismiss()
                    return
                }
            case .session(.session(let token)):
                if SettingsSessionPolicy.canRevoke(token) {
                    _ = await model.revokeSession(id: token.id)
                }
            case .session(.otherSessions):
                _ = await model.revokeOtherSessions()
            }
            confirmationAction.finish()
            dismiss()
        }
    }

    private func notifyProfilePhotoState() {
        guard let member = model.member else { return }
        onProfilePhotoStateChanged(member.hasProfilePhoto, member.profilePhotoVersion)
    }
}

private struct ProfileCameraPicker: UIViewControllerRepresentable {
    let completion: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(completion: completion)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let completion: (UIImage?) -> Void

        init(completion: @escaping (UIImage?) -> Void) {
            self.completion = completion
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            completion(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            completion(nil)
        }
    }
}

/// Owns its confirmation and notice because a presentation attached to the covered My info
/// screen cannot appear above this one.
private struct SettingsSessionListView: View {
    @ObservedObject var model: SettingsViewModel
    @State private var confirmation: SettingsSessionConfirmation?
    @State private var confirmationAction = SettingsDestructiveActionGate()
    @State private var noticeKey: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DPSpacing.medium) {
                if model.sessions.isEmpty {
                    SettingsLocalization.text("settings.sessions.empty")
                        .font(DPTypography.supporting)
                        .foregroundStyle(DPColor.textMuted)
                        .frame(maxWidth: .infinity, minHeight: 72)
                }
                ForEach(model.sessions) { token in
                    SettingsSessionCard(token: token) {
                        confirmation = .session(token)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dpCard(padding: DPSpacing.large)
            .padding(.horizontal, DPSpacing.medium)
            .padding(.top, DPSpacing.large)
            .padding(.bottom, DPSpacing.extraLarge)
        }
        .background(DPColor.backgroundSecondary)
        .navigationTitle(SettingsLocalization.string("settings.sessions.title"))
        .navigationBarTitleDisplayMode(.inline)
        .dpConfirmation(
            item: $confirmation,
            copy: { requested in
                DPConfirmationCopy(
                    title: SettingsLocalization.string(requested.titleKey),
                    message: requested.message,
                    confirmTitle: SettingsLocalization.string("settings.sessions.revokeConfirmAction"),
                    cancelTitle: SettingsLocalization.string("settings.action.cancel"),
                    isDestructive: true
                )
            },
            isWorking: isWorking,
            canDismiss: !isWorking
        ) { requested, dismiss in
            revoke(requested, dismiss: dismiss)
        }
        .alert(SettingsLocalization.string("settings.notice.title"), isPresented: noticeBinding) {
            Button(SettingsLocalization.string("settings.action.confirm")) { noticeKey = nil }
        } message: {
            if let noticeKey {
                SettingsLocalization.text(noticeKey)
            }
        }
        .disabled(isWorking)
    }

    private var isWorking: Bool {
        confirmationAction.isWorking || model.isWorking
    }

    private var noticeBinding: Binding<Bool> {
        Binding(
            get: { noticeKey != nil },
            set: { if !$0 { noticeKey = nil } }
        )
    }

    private func revoke(_ requested: SettingsSessionConfirmation, dismiss: @escaping DPConfirmationDismiss) {
        guard case .session(let token) = requested,
              SettingsSessionPolicy.canRevoke(token),
              confirmationAction.start()
        else { return }
        Task {
            _ = await model.revokeSession(id: token.id)
            // Take the notice in the same main-actor turn so My info's alert, bound to the
            // same model, never presents it a second time behind this screen.
            noticeKey = model.noticeKey
            model.clearNotice()
            confirmationAction.finish()
            dismiss()
        }
    }
}

private struct SettingsSessionCard: View {
    let token: SettingsRefreshToken
    let requestRevoke: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DPSpacing.compact) {
            HStack(alignment: .center, spacing: DPSpacing.small) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(SettingsSessionFormatter.relativeTime(token.lastUsed))
                        .font(DPTypography.bodyMedium)
                        .foregroundStyle(DPColor.textPrimary)
                    Text(
                        "\(SettingsLocalization.string("settings.sessions.created")): "
                            + SettingsSessionFormatter.dateText(token.createdDate)
                    )
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                Spacer(minLength: DPSpacing.small)
                if !SettingsSessionPolicy.canRevoke(token) {
                    SettingsLocalization.text("settings.sessions.current")
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.success)
                        .padding(.horizontal, DPSpacing.small)
                        .padding(.vertical, DPSpacing.extraSmall)
                        .background(DPColor.successSoft, in: Capsule())
                        .fixedSize()
                } else {
                    Button(action: requestRevoke) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 16, weight: .medium))
                            .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                            .background(DPColor.dangerSoft, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(DPColor.danger)
                    .accessibilityLabel(SettingsLocalization.string("settings.sessions.revoke"))
                    .accessibilityIdentifier("settings.sessions.revoke.\(token.id)")
                }
            }

            SettingsSessionMetadataRow(
                labelKey: "settings.sessions.ipLabel",
                icon: "globe",
                value: SettingsSessionAddressPresentation.display(token.remoteAddr)
            )
            SettingsSessionMetadataRow(
                labelKey: "settings.sessions.deviceLabel",
                icon: client.deviceIcon,
                value: SettingsSessionClientPresentation.nonempty(token.userAgent?.device)
            )
            SettingsSessionMetadataRow(
                labelKey: client.clientLabelKey,
                icon: client.clientIcon,
                value: client.clientValue
            )
        }
        .padding(DPSpacing.medium)
        .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
        }
    }

    private var client: SettingsSessionClientPresentation {
        SettingsSessionClientPresentation(token: token)
    }
}

private struct SettingsSessionMetadataRow: View {
    let labelKey: String
    let icon: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DPSpacing.small) {
            SettingsLocalization.text(labelKey)
                .foregroundStyle(DPColor.textMuted)
                .frame(width: 76, alignment: .leading)
            HStack(spacing: DPSpacing.extraSmall) {
                Image(systemName: icon)
                    .foregroundStyle(DPColor.textMuted)
                    .frame(width: DPSize.iconSmall)
                Text(value)
                    .foregroundStyle(DPColor.textSecondary)
                    .lineLimit(2)
            }
        }
        .font(DPTypography.supporting)
    }
}

private struct DashedSettingsButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DPTypography.supporting)
            .foregroundStyle(DPColor.textMuted)
            .padding(.horizontal, DPSpacing.medium)
            .frame(minHeight: 48)
            .background(configuration.isPressed ? DPColor.backgroundHover : .clear)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(DPColor.borderPrimary, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            }
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
    }
}

nonisolated enum DutyPatternDisplay {
    static func effectiveFrom(_ value: DateOnly, locale: Locale = AppLocalization.locale) -> String {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = .current
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: value.rawValue) else { return value.rawValue }
        return DPDisplayDateFormat.date(date, locale: locale)
    }
}

enum DutyPatternUnavailableCopy {
    static func key(reason: String?) -> String {
        switch reason?.uppercased() {
        case "TEAM_REQUIRED": "settings.pattern.unavailable.team"
        case "DUTY_TYPE_REQUIRED": "settings.pattern.unavailable.dutyType"
        default: "settings.pattern.unavailable.default"
        }
    }
}

private struct DutyPatternSummary: View {
    let pattern: DutyPatternDTO
    let open: () -> Void
    private let weekdays: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]

    var body: some View {
        Button(action: open) {
            if let details = pattern.pattern {
                VStack(alignment: .leading, spacing: DPSpacing.compact) {
                    HStack(spacing: 5) {
                        ForEach(weekdays, id: \.rawValue) { weekday in
                            let duty = details.days.first { $0.weekday == weekday }?.dutyType
                            VStack(spacing: DPSpacing.extraSmall) {
                                Text(weekdayShort(weekday))
                                    .font(DPTypography.caption)
                                    .foregroundStyle(duty == nil ? DPColor.textMuted : DPColor.textPrimary)
                                Circle()
                                    .fill(duty.map { Color(settingsHex: $0.color) } ?? .clear)
                                    .frame(width: 10, height: 10)
                                    .overlay(Circle().stroke(DPColor.borderSecondary, style: duty == nil ? StrokeStyle(lineWidth: DPChrome.borderWidth, dash: [2]) : StrokeStyle(lineWidth: DPChrome.borderWidth)))
                                Text(duty?.name ?? CalendarLocalization.text("calendar.off"))
                                    .font(DPFont.light(size: 10, relativeTo: .caption2))
                                    .foregroundStyle(duty == nil ? DPColor.textMuted : DPColor.textSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .background(duty == nil ? .clear : DPColor.backgroundCard)
                            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                            .overlay(RoundedRectangle(cornerRadius: DPRadius.standard).stroke(duty == nil ? .clear : DPColor.borderPrimary))
                        }
                    }
                    HStack(spacing: DPSpacing.small) {
                        if details.holidayOff {
                            Text(CalendarLocalization.text("calendar.pattern.holidayOff"))
                                .font(DPTypography.caption)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, DPSpacing.small)
                                .padding(.vertical, DPSpacing.extraSmall)
                                .background(DPColor.backgroundTertiary, in: Capsule())
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(CalendarLocalization.text("calendar.pattern.effectiveFrom"))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text(DutyPatternDisplay.effectiveFrom(details.effectiveFrom))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textMuted)
                        .layoutPriority(1)
                        Spacer(minLength: 0)
                        SettingsLocalization.text("settings.pattern.edit")
                            .font(DPTypography.supporting)
                            .foregroundStyle(DPColor.accent)
                            .lineLimit(1)
                            .fixedSize()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DPColor.accent)
                    }
                    if hasHiddenDutyType(details) {
                        Label {
                            SettingsLocalization.text("settings.pattern.paused.title")
                        } icon: {
                            Image(systemName: "info.circle.fill")
                        }
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.warning)
                        .accessibilityIdentifier("settings.pattern.paused.summary")
                    }
                }
                .padding(DPSpacing.compact)
                .background(DPColor.backgroundSecondary)
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.large))
                .overlay(RoundedRectangle(cornerRadius: DPRadius.large).stroke(DPColor.borderPrimary))
            } else if pattern.configurable {
                HStack(spacing: DPSpacing.compact) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 20))
                        .foregroundStyle(DPColor.accent)
                        .frame(width: 44, height: 44)
                        .background(DPColor.accentSoft, in: Circle())
                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        SettingsLocalization.text("settings.pattern.create")
                            .font(DPTypography.bodyMedium)
                            .foregroundStyle(DPColor.textPrimary)
                        SettingsLocalization.text("settings.pattern.createDescription")
                            .font(DPTypography.supporting)
                            .foregroundStyle(DPColor.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(DPColor.accent)
                }
                .padding(DPSpacing.medium)
                .overlay(RoundedRectangle(cornerRadius: DPRadius.large).stroke(DPColor.borderPrimary, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
            } else {
                SettingsLocalization.text(DutyPatternUnavailableCopy.key(reason: pattern.reason))
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .disabled(!pattern.configurable)
    }

    private func hasHiddenDutyType(_ details: DutyPatternDetailsDTO) -> Bool {
        let visibleDutyTypeIDs = Set(pattern.dutyTypes.map(\.id))
        return details.days.contains { !visibleDutyTypeIDs.contains($0.dutyType.id) }
    }
}

private struct DutyPatternWarning: View {
    let icon: String
    let title: Text
    let message: Text

    var body: some View {
        HStack(alignment: .top, spacing: DPSpacing.small) {
            Image(systemName: icon)
                .font(.system(size: DPSize.iconSmall, weight: .semibold))
                .foregroundStyle(DPColor.warning)
            VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                title
                    .font(DPTypography.bodyMedium)
                message
                    .font(DPTypography.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(DPColor.textPrimary)
        .padding(DPSpacing.compact)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DPColor.warningSoft, in: RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(DPColor.warningBorder)
        }
        .accessibilityElement(children: .contain)
    }
}

struct DutyPatternSelectionState {
    private static let weekdays: [Weekday] = [
        .monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday,
    ]
    private var assignments: [Weekday: DutyTypeID]
    private let savedAssignments: [Weekday: DutyTypeID]?
    private let savedHolidayOff: Bool?

    init(pattern: DutyPatternDetailsDTO?, dutyTypes: [DutyPatternDutyTypeDTO]) {
        savedHolidayOff = pattern?.holidayOff
        savedAssignments = pattern.map { details in
            Dictionary(uniqueKeysWithValues: details.days.map { ($0.weekday, $0.dutyType.id) })
        }
        if let savedAssignments {
            assignments = savedAssignments
        } else if let defaultDutyTypeID = dutyTypes.first?.id {
            assignments = Dictionary(
                uniqueKeysWithValues: Self.weekdays.prefix(5).map { ($0, defaultDutyTypeID) }
            )
        } else {
            assignments = [:]
        }
    }

    var selectedWeekdays: [Weekday] {
        Self.weekdays.filter { assignments[$0] != nil }
    }

    func hasChanges(holidayOff: Bool) -> Bool {
        savedAssignments != assignments || savedHolidayOff != holidayOff
    }

    func isSelected(_ weekday: Weekday) -> Bool {
        assignments[weekday] != nil
    }

    func dutyTypeID(for weekday: Weekday) -> DutyTypeID? {
        assignments[weekday]
    }

    mutating func toggle(_ weekday: Weekday, defaultDutyTypeID: DutyTypeID?) {
        if assignments.removeValue(forKey: weekday) != nil { return }
        assignments[weekday] = savedAssignments?[weekday] ?? defaultDutyTypeID
    }

    mutating func select(_ dutyTypeID: DutyTypeID, for weekday: Weekday) {
        guard assignments[weekday] != nil else { return }
        assignments[weekday] = dutyTypeID
    }

    func dutyType(
        for weekday: Weekday,
        visibleDutyTypes: [DutyPatternDutyTypeDTO],
        pattern: DutyPatternDetailsDTO?
    ) -> DutyPatternDutyTypeDTO? {
        guard let id = dutyTypeID(for: weekday) else { return nil }
        return visibleDutyTypes.first(where: { $0.id == id })
            ?? pattern?.days.first(where: { $0.weekday == weekday && $0.dutyType.id == id })?.dutyType
    }

    func hasHiddenSelection(visibleDutyTypes: [DutyPatternDutyTypeDTO]) -> Bool {
        selectedWeekdays.contains { isHiddenSelection($0, visibleDutyTypes: visibleDutyTypes) }
    }

    func isHiddenSelection(
        _ weekday: Weekday,
        visibleDutyTypes: [DutyPatternDutyTypeDTO]
    ) -> Bool {
        guard let selectedID = dutyTypeID(for: weekday) else { return false }
        return !visibleDutyTypes.contains { $0.id == selectedID }
    }
}

enum DutyPatternConfirmation: String, Identifiable {
    case save
    case delete

    var id: String { rawValue }
    var titleKey: String {
        switch self {
        case .save: "settings.pattern.saveConfirmTitle"
        case .delete: "settings.pattern.deleteConfirmTitle"
        }
    }
    var messageKey: String {
        switch self {
        case .save: "settings.pattern.saveConfirm"
        case .delete: "settings.pattern.deleteConfirm"
        }
    }
    var isDestructive: Bool { self == .delete }
}

private struct DutyPatternSettingsModal: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject var model: SettingsViewModel
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    @State private var selectionState: DutyPatternSelectionState
    @State private var holidayOff: Bool
    @State private var confirmation: DutyPatternConfirmation?
    @State private var expandedWeekday: Weekday?
    private let weekdays: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
    private let weekdayColumns = Array(repeating: GridItem(.flexible(), spacing: DPSpacing.small), count: 4)

    init(model: SettingsViewModel, maximumHeight: CGFloat, dismiss: @escaping () -> Void) {
        self.model = model
        self.maximumHeight = maximumHeight
        self.dismiss = dismiss
        _holidayOff = State(initialValue: model.dutyPattern?.pattern?.holidayOff ?? true)
        _selectionState = State(initialValue: DutyPatternSelectionState(
            pattern: model.dutyPattern?.pattern,
            dutyTypes: model.dutyPattern?.dutyTypes ?? []
        ))
    }

    private var canSave: Bool {
        !model.isWorking && !selectionState.selectedWeekdays.isEmpty && !hasHiddenSelection
            && selectionState.hasChanges(holidayOff: holidayOff)
    }

    var body: some View {
        DPModalPanel(maximumPanelHeight: maximumHeight) {
            SettingsModalHeader(titleKey: "settings.pattern.title") { dismiss() }
        } content: {
            bodyContent
        } footer: {
            VStack(spacing: 0) {
                DutyPatternWarning(
                    icon: "exclamationmark.triangle",
                    title: SettingsLocalization.text("settings.pattern.resetTitle"),
                    message: SettingsLocalization.text("settings.pattern.resetNotice")
                )
                .padding([.horizontal, .top], DPSpacing.compact)
                SettingsModalActions {
                    Button {
                        dismiss()
                    } label: {
                        SettingsLocalization.text("settings.action.cancel")
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                            .minimumScaleFactor(0.65)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DPOutlineButtonStyle())
                    Button {
                        confirmation = .save
                    } label: {
                        SettingsLocalization.text(
                            model.dutyPattern?.pattern == nil ? "settings.action.save" : "settings.pattern.update"
                        )
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.65)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DPPrimaryButtonStyle())
                    .disabled(!canSave)
                    .accessibilityIdentifier("settings.pattern.submit")
                }
            }
        }
        .fullScreenCover(item: $confirmation) { requestedAction in
            DPModalOverlay(
                maximumContentWidth: DPConfirmationPanel.maximumWidth,
                onDismiss: { confirmation = nil },
                canDismiss: !model.isWorking
            ) { availableSize, confirmationDismiss in
                DPConfirmationPanel(
                    title: SettingsLocalization.string(requestedAction.titleKey),
                    message: SettingsLocalization.string(requestedAction.messageKey),
                    confirmTitle: requestedAction == .save
                        ? SettingsLocalization.string("settings.action.save")
                        : SettingsLocalization.string("settings.pattern.deleteConfirmAction"),
                    cancelTitle: SettingsLocalization.string("settings.action.cancel"),
                    isDestructive: requestedAction.isDestructive,
                    isWorking: model.isWorking,
                    maximumHeight: availableSize.height,
                    cancel: confirmationDismiss,
                    confirm: {
                        perform(requestedAction, confirmationDismiss: confirmationDismiss)
                    }
                )
            }
        }
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: DPSpacing.medium) {
            if hasHiddenSelection {
                DutyPatternWarning(
                    icon: "info.circle.fill",
                    title: SettingsLocalization.text("settings.pattern.paused.title"),
                    message: SettingsLocalization.text("settings.pattern.paused.description")
                )
                .accessibilityIdentifier("settings.pattern.paused.warning")
            }

            LazyVGrid(columns: weekdayColumns, spacing: DPSpacing.small) {
                ForEach(weekdays, id: \.rawValue) { weekday in
                    weekdayButton(weekday)
                }
            }

            VStack(spacing: DPSpacing.small) {
                ForEach(selectionState.selectedWeekdays, id: \.rawValue) { weekday in
                    dutyTypeRow(weekday)
                }
            }

            Button { holidayOff.toggle() } label: {
                HStack {
                    Text(CalendarLocalization.text("calendar.pattern.holidayOff"))
                        .font(DPTypography.body)
                        .foregroundStyle(DPColor.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    SettingsSwitch(isOn: holidayOff)
                }
                .padding(.horizontal, DPSpacing.compact)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay(RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderPrimary))
            .accessibilityValue(SettingsLocalization.string(holidayOff ? "settings.accessibility.on" : "settings.accessibility.off"))
            .accessibilityAddTraits(.isButton)

            if let details = model.dutyPattern?.pattern {
                Text("\(CalendarLocalization.text("calendar.pattern.effectiveFrom")) \(DutyPatternDisplay.effectiveFrom(details.effectiveFrom))")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textMuted)
            }

            if model.dutyPattern?.pattern != nil {
                Button {
                    DPHapticCenter.shared.emit(.warning)
                    confirmation = .delete
                } label: {
                    Label(CalendarLocalization.text("calendar.pattern.delete"), systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DangerSoftButtonStyle())
                .disabled(model.isWorking)
            }
        }
        .padding(DPSpacing.large)
    }

    private func weekdayButton(_ weekday: Weekday) -> some View {
        let selected = selectionState.isSelected(weekday)
        return Button {
            selectionState.toggle(
                weekday,
                defaultDutyTypeID: model.dutyPattern?.dutyTypes.first?.id
            )
        } label: {
            Text(weekdayLong(weekday))
                .font(DPTypography.bodyMedium)
                .foregroundStyle(selected ? DPColor.textOnDark : DPColor.textSecondary)
                .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                .background(
                    selected ? DPColor.accent : DPColor.backgroundSecondary,
                    in: RoundedRectangle(cornerRadius: DPRadius.standard)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DPRadius.standard)
                        .stroke(selected ? DPColor.accent : DPColor.borderPrimary)
                )
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func dutyTypeRow(_ weekday: Weekday) -> some View {
        VStack(spacing: DPSpacing.extraSmall) {
            HStack(spacing: DPSpacing.compact) {
                Text(weekdayLong(weekday))
                    .font(DPTypography.bodyMedium)
                    .foregroundStyle(DPColor.textSecondary)
                    .frame(width: 44, alignment: .leading)

                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        expandedWeekday = expandedWeekday == weekday ? nil : weekday
                    }
                } label: {
                    HStack(spacing: DPSpacing.compact) {
                        if let selected = selectedDutyType(for: weekday) {
                            Circle()
                                .fill(Color(settingsHex: selected.color))
                                .frame(width: 14, height: 14)
                                .overlay(Circle().stroke(DPColor.borderSecondary))
                            Text(selected.name)
                                .font(DPTypography.bodyMedium)
                                .foregroundStyle(DPColor.textPrimary)
                                .lineLimit(1)
                            if isHiddenSelection(weekday) {
                                hiddenBadge
                            }
                        }
                        Spacer(minLength: DPSpacing.small)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DPColor.textMuted)
                            .rotationEffect(.degrees(expandedWeekday == weekday ? 180 : 0))
                    }
                    .padding(.horizontal, DPSpacing.compact)
                    .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                    .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
                    .overlay(RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderPrimary))
                }
                .buttonStyle(.plain)
                .disabled(model.isWorking)
                .accessibilityLabel(dutyTypeAccessibilityLabel(for: weekday))
            }

            if expandedWeekday == weekday {
                VStack(spacing: 0) {
                    ForEach(dutyTypeOptions(for: weekday), id: \.id) { type in
                        let selected = selectionState.dutyTypeID(for: weekday) == type.id
                        Button {
                            selectionState.select(type.id, for: weekday)
                            withAnimation(.easeOut(duration: 0.15)) {
                                expandedWeekday = nil
                            }
                        } label: {
                            HStack(spacing: DPSpacing.compact) {
                                Circle()
                                    .fill(Color(settingsHex: type.color))
                                    .frame(width: DPSize.iconSmall, height: DPSize.iconSmall)
                                    .overlay(Circle().stroke(DPColor.borderSecondary))
                                Text(type.name)
                                    .font(DPTypography.bodyMedium)
                                    .foregroundStyle(selected ? DPColor.accent : DPColor.textPrimary)
                                    .lineLimit(1)
                                if !isVisibleDutyType(type) {
                                    hiddenBadge
                                }
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: DPSize.iconSmall, weight: .semibold))
                                        .foregroundStyle(DPColor.accent)
                                }
                            }
                            .padding(.horizontal, DPSpacing.compact)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(selected ? DPColor.accentSoft : DPColor.backgroundCard)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.isWorking || !isVisibleDutyType(type))
                        .opacity(isVisibleDutyType(type) ? 1 : 0.55)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityLabel(
                            isVisibleDutyType(type)
                                ? type.name
                                : "\(type.name), \(SettingsLocalization.string("settings.pattern.hidden"))"
                        )
                    }
                }
                .padding(DPSpacing.small)
                .background(DPColor.backgroundCard, in: RoundedRectangle(cornerRadius: DPRadius.large))
                .overlay(RoundedRectangle(cornerRadius: DPRadius.large).stroke(DPColor.borderSecondary))
                .padding(.leading, 44 + DPSpacing.compact)
            }
        }
    }

    private var submittedDays: [DutyPatternDayUpdateDTO] {
        selectionState.selectedWeekdays.compactMap { weekday in
            guard let id = selectionState.dutyTypeID(for: weekday) else { return nil }
            return DutyPatternDayUpdateDTO(weekday: weekday, dutyTypeId: id)
        }
    }
    private var hasHiddenSelection: Bool {
        selectionState.hasHiddenSelection(
            visibleDutyTypes: model.dutyPattern?.dutyTypes ?? []
        )
    }

    private var hiddenBadge: some View {
        SettingsLocalization.text("settings.pattern.hidden")
            .font(DPTypography.caption)
            .foregroundStyle(DPColor.warning)
            .padding(.horizontal, DPSpacing.small)
            .padding(.vertical, 2)
            .background(DPColor.warningSoft, in: Capsule())
            .overlay(Capsule().stroke(DPColor.warningBorder))
    }

    private func isHiddenSelection(_ weekday: Weekday) -> Bool {
        selectionState.isHiddenSelection(
            weekday,
            visibleDutyTypes: model.dutyPattern?.dutyTypes ?? []
        )
    }

    private func dutyTypeAccessibilityLabel(for weekday: Weekday) -> String {
        let name = selectedDutyType(for: weekday)?.name ?? ""
        let hiddenSuffix = isHiddenSelection(weekday)
            ? ", \(SettingsLocalization.string("settings.pattern.hidden"))"
            : ""
        return "\(weekdayLong(weekday)): \(name)\(hiddenSuffix)"
    }

    private func selectedDutyType(for weekday: Weekday) -> DutyPatternDutyTypeDTO? {
        selectionState.dutyType(
            for: weekday,
            visibleDutyTypes: model.dutyPattern?.dutyTypes ?? [],
            pattern: model.dutyPattern?.pattern
        )
    }

    private func dutyTypeOptions(for weekday: Weekday) -> [DutyPatternDutyTypeDTO] {
        let visible = model.dutyPattern?.dutyTypes ?? []
        guard let selected = selectedDutyType(for: weekday),
              !visible.contains(where: { $0.id == selected.id })
        else { return visible }
        return [selected] + visible
    }

    private func isVisibleDutyType(_ dutyType: DutyPatternDutyTypeDTO) -> Bool {
        model.dutyPattern?.dutyTypes.contains(where: { $0.id == dutyType.id }) == true
    }

    private func perform(
        _ requestedAction: DutyPatternConfirmation,
        confirmationDismiss: @escaping () -> Void
    ) {
        Task {
            let succeeded = switch requestedAction {
            case .save:
                await model.saveDutyPattern(days: submittedDays, holidayOff: holidayOff)
            case .delete:
                await model.deleteDutyPattern()
            }
            guard succeeded else { return }
            confirmationDismiss()
            try? await Task.sleep(for: .milliseconds(180))
            dismiss()
        }
    }
}

private struct PasswordChangeView: View {
    let memberID: Int64
    @ObservedObject var model: SettingsViewModel
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    let completion: () async -> Void
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmation = ""
    @State private var editedFields: Set<Field> = []
    @State private var touchedFields: Set<Field> = []
    @State private var failureKey: String?
    @FocusState private var focusedField: Field?

    private typealias Field = PasswordChangeValidation.Field

    var body: some View {
        DPModalPanel(maximumPanelHeight: maximumHeight, scrollTarget: focusedField) {
            SettingsModalHeader(
                titleKey: "settings.password.change",
                closeDisabled: model.isWorking,
                close: dismiss
            )
        } content: {
            bodyContent
        } footer: {
            SettingsModalActions(errorMessage: failureKey.map { SettingsLocalization.string($0) }) {
                Button(action: dismiss) {
                    SettingsLocalization.text("settings.action.cancel")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(model.isWorking)
                Button(action: changePassword) {
                    SettingsLocalization.text("settings.action.save")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(validationKey != nil || model.isWorking)
            }
        }
        .onChange(of: focusedField) { previous, _ in
            if let previous, editedFields.contains(previous) { touchedFields.insert(previous) }
        }
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: DPSpacing.medium) {
            passwordField("settings.password.current", text: $currentPassword, field: .current, contentType: .password)
            passwordField("settings.password.new", text: $newPassword, field: .new, contentType: .newPassword)
            passwordField("settings.password.confirm", text: $confirmation, field: .confirmation, contentType: .newPassword)
            if let visibleIssue {
                SettingsLocalization.text(visibleIssue.key)
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.danger)
            }
        }
        .padding(DPSpacing.large)
    }

    private func changePassword() {
        guard validationKey == nil, !model.isWorking else { return }
        failureKey = nil
        Task {
            do {
                try await model.changePassword(
                    memberID: memberID,
                    currentPassword: currentPassword,
                    newPassword: newPassword
                )
                await completion()
            } catch {
                // Shown inside the modal; the screen-level alert must not repeat it afterwards.
                failureKey = model.noticeKey ?? "settings.password.failed"
                model.clearNotice()
            }
        }
    }

    private func passwordField(
        _ titleKey: String,
        text: Binding<String>,
        field: Field,
        contentType: UITextContentType
    ) -> some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            SettingsLocalization.text(titleKey)
                .font(DPTypography.label)
                .foregroundStyle(DPColor.textPrimary)
            SecureField(SettingsLocalization.string(titleKey), text: text)
                .textContentType(contentType)
                .focused($focusedField, equals: field)
                .dpInputChrome(isFocused: focusedField == field, isInvalid: visibleIssue?.field == field)
                .onChange(of: text.wrappedValue) { _, value in
                    editedFields.insert(field)
                    if value.isEmpty { touchedFields.insert(field) }
                    failureKey = nil
                }
        }
        .id(field)
    }

    private var issues: [PasswordChangeValidation.Issue] {
        PasswordChangeValidation.issues(
            currentPassword: currentPassword,
            newPassword: newPassword,
            confirmation: confirmation
        )
    }

    private var validationKey: String? { issues.first?.key }

    private var visibleIssue: PasswordChangeValidation.Issue? {
        PasswordChangeValidation.visibleIssue(in: issues, touched: touchedFields)
    }
}

/// Password rules, in the order they are reported. A rule's message stays hidden
/// until the field it belongs to has been touched: edited and then left, or cleared.
nonisolated enum PasswordChangeValidation {
    enum Field: Hashable { case current, new, confirmation }

    struct Issue: Equatable {
        let key: String
        let field: Field
    }

    static func issues(currentPassword: String, newPassword: String, confirmation: String) -> [Issue] {
        var issues: [Issue] = []
        if currentPassword.isEmpty {
            issues.append(Issue(key: "settings.password.currentRequired", field: .current))
        }
        if !(8...20).contains(newPassword.count) {
            issues.append(Issue(key: "settings.password.length", field: .new))
        } else if currentPassword == newPassword {
            issues.append(Issue(key: "settings.password.same", field: .new))
        }
        if newPassword != confirmation {
            issues.append(Issue(key: "settings.password.mismatch", field: .confirmation))
        }
        return issues
    }

    static func visibleIssue(in issues: [Issue], touched: Set<Field>) -> Issue? {
        issues.first { touched.contains($0.field) }
    }
}

private struct ProfileNameChangeModal: View {
    @ObservedObject var model: SettingsViewModel
    let currentName: String
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    let save: (String) async -> Void
    @State private var name: String
    @FocusState private var focused: Bool

    private enum Field { case name }

    init(
        model: SettingsViewModel,
        currentName: String,
        maximumHeight: CGFloat,
        dismiss: @escaping () -> Void,
        save: @escaping (String) async -> Void
    ) {
        self.model = model
        self.currentName = currentName
        self.maximumHeight = maximumHeight
        self.dismiss = dismiss
        self.save = save
        _name = State(initialValue: currentName)
    }

    var body: some View {
        DPModalPanel(maximumPanelHeight: maximumHeight, scrollTarget: focused ? Field.name : nil) {
            SettingsModalHeader(
                titleKey: "settings.name.change",
                closeDisabled: model.isWorking,
                close: dismiss
            )
        } content: {
            bodyContent
        } footer: {
            SettingsModalActions(errorMessage: errorMessage) {
                Button(action: dismiss) {
                    SettingsLocalization.text("settings.action.cancel")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(model.isWorking)
                Button(action: submit) {
                    SettingsLocalization.text("settings.action.save")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(!canSave)
                .accessibilityIdentifier("settings.name.save")
            }
        }
        .onDisappear(perform: clearError)
    }

    private var errorMessage: String? {
        guard model.noticeIsError, let key = model.noticeKey else { return nil }
        return SettingsLocalization.string(key)
    }

    // Otherwise the screen-level notice alert repeats the failure once the modal closes.
    private func clearError() {
        if model.noticeIsError { model.clearNotice() }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && SsoSignupNamePolicy.fits(trimmedName) && trimmedName != currentName && !model.isWorking
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: DPSpacing.medium) {
            SettingsLocalization.text("settings.name.description")
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textSecondary)
            SettingsLocalization.text("settings.profile.name")
                .font(DPTypography.label)
                .foregroundStyle(DPColor.textPrimary)
            TextField(SettingsLocalization.string("settings.profile.name"), text: $name)
                .onChange(of: name) { _, value in
                    clearError()
                    if !SsoSignupNamePolicy.fits(value) {
                        name = SsoSignupNamePolicy.truncated(value)
                    }
                }
                .focused($focused)
                .dpInputChrome(isFocused: focused)
                .onSubmit(submit)
                .id(Field.name)
                .accessibilityIdentifier("settings.name.field")
            Text("\(SsoSignupNamePolicy.length(of: name))/\(SsoSignupNamePolicy.maxLength)")
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textMuted)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(DPSpacing.large)
    }

    private func submit() {
        guard canSave else { return }
        focused = false
        clearError()
        let name = trimmedName
        Task {
            await save(name)
        }
    }
}

private struct AuxiliaryAccountModal: View {
    @ObservedObject var model: SettingsViewModel
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    @State private var name = ""
    @FocusState private var focused: Bool

    private enum Field { case name }

    var body: some View {
        DPModalPanel(maximumPanelHeight: maximumHeight, scrollTarget: focused ? Field.name : nil) {
            SettingsModalHeader(
                titleKey: "settings.auxiliary.create",
                closeDisabled: model.isWorking,
                close: dismiss
            )
        } content: {
            bodyContent
        } footer: {
            SettingsModalActions(errorMessage: errorMessage) {
                Button(action: dismiss) {
                    SettingsLocalization.text("settings.action.cancel")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(model.isWorking)
                Button(action: createAccount) {
                    SettingsLocalization.text("settings.action.create")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isWorking)
            }
        }
        .onDisappear(perform: clearError)
    }

    private var errorMessage: String? {
        guard model.noticeIsError, let key = model.noticeKey else { return nil }
        return SettingsLocalization.string(key)
    }

    private func clearError() {
        if model.noticeIsError { model.clearNotice() }
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: DPSpacing.medium) {
            SettingsLocalization.text("settings.auxiliary.description")
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textSecondary)
            SettingsLocalization.text("settings.auxiliary.name")
                .font(DPTypography.label)
                .foregroundStyle(DPColor.textPrimary)
            TextField(SettingsLocalization.string("settings.auxiliary.name"), text: $name)
                .onChange(of: name) { _, value in
                    clearError()
                    if !SsoSignupNamePolicy.fits(value) {
                        name = SsoSignupNamePolicy.truncated(value)
                    }
                }
                .focused($focused)
                .dpInputChrome(isFocused: focused)
                .onSubmit(createAccount)
                .id(Field.name)
            Text("\(SsoSignupNamePolicy.length(of: name))/\(SsoSignupNamePolicy.maxLength)")
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textMuted)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(DPSpacing.large)
    }

    private func createAccount() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !model.isWorking else { return }
        clearError()
        Task {
            await model.createAuxiliaryAccount(name: trimmedName)
            if !model.noticeIsError { dismiss() }
        }
    }
}

private func weekdayShort(_ weekday: Weekday) -> String {
    switch weekday {
    case .monday: CalendarLocalization.text("calendar.weekday.mon")
    case .tuesday: CalendarLocalization.text("calendar.weekday.tue")
    case .wednesday: CalendarLocalization.text("calendar.weekday.wed")
    case .thursday: CalendarLocalization.text("calendar.weekday.thu")
    case .friday: CalendarLocalization.text("calendar.weekday.fri")
    case .saturday: CalendarLocalization.text("calendar.weekday.sat")
    case .sunday: CalendarLocalization.text("calendar.weekday.sun")
    case .unknown(let value): value
    }
}

private func weekdayLong(_ weekday: Weekday) -> String { weekdayShort(weekday) }

private extension Color {
    init(settingsHex value: String) {
        let cleaned = value.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        if cleaned.count == 6 {
            self.init(
                red: Double((rgb >> 16) & 0xFF) / 255,
                green: Double((rgb >> 8) & 0xFF) / 255,
                blue: Double(rgb & 0xFF) / 255
            )
        } else {
            self = DPColor.backgroundTertiary
        }
    }
}
