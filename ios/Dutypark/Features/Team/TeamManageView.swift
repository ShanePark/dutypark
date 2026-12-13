import SwiftUI
import UniformTypeIdentifiers

struct TeamManageView: View {
    @EnvironmentObject private var session: SessionStore
    @StateObject private var viewModel: TeamManageViewModel
    @State private var pendingAction: PendingAction?
    @State private var pendingActionIsWorking = false
    @State private var memberSearchIsWorking = false
    @State private var dutyEditorInteraction = TeamModalInteractionState()
    @State private var batchUploadInteraction = TeamModalInteractionState()
    private let onTeamChanged: (TeamDTO) -> Void
    private let onDutyBatchChanged: (Int, Int) -> Void

    init(
        teamID: TeamID,
        onTeamChanged: @escaping (TeamDTO) -> Void = { _ in },
        onDutyBatchChanged: @escaping (Int, Int) -> Void = { _, _ in }
    ) {
        _viewModel = StateObject(
            wrappedValue: TeamManageViewModel(
                teamID: teamID
            )
        )
        self.onTeamChanged = onTeamChanged
        self.onDutyBatchChanged = onDutyBatchChanged
    }

    private var loginID: MemberID? {
        if case .authenticated(let member) = session.state { member.id } else { nil }
    }

    private var isAppAdmin: Bool {
        if case .authenticated(let member) = session.state { member.isAdmin } else { false }
    }

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.team == nil {
                DPLoadingState(label: teamLocalized("team.common.loading"))
            } else if let team = viewModel.team {
                ScrollView {
                    VStack(spacing: DPSpacing.medium) {
                        informationSection(team)
                        membersSection(team)
                        dutyTypesSection(team)
                    }
                    .padding(.horizontal, DPSpacing.small)
                    .padding(.vertical, DPSpacing.medium)
                }
                .background(DPColor.backgroundPrimary)
            } else {
                DPErrorState(
                    title: teamLocalized("team.common.error"),
                    message: nil,
                    retryTitle: teamLocalized("team.common.retry")
                ) {
                    Task { await viewModel.load() }
                }
            }
        }
        .navigationTitle(TeamManageCopy.title(teamName: viewModel.team?.name))
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .onChange(of: viewModel.team) { _, team in
            if let team { onTeamChanged(team) }
        }
        .fullScreenCover(
            isPresented: $viewModel.memberSearchPresented,
            onDismiss: { viewModel.memberSearchDidDismiss() }
        ) {
            DPModalOverlay(
                onDismiss: { viewModel.memberSearchPresented = false },
                closeOnBackdrop: true,
                canDismiss: !memberSearchIsWorking
            ) { availableSize, dismiss in
                TeamMemberSearchView(
                    teamID: viewModel.teamID,
                    maximumHeight: availableSize.height,
                    isWorking: $memberSearchIsWorking,
                    dismissAfterSuccess: { viewModel.memberSearchPresented = false },
                    didInvite: { viewModel.invitationSent(to: $0) },
                    dismiss: dismiss
                )
            }
        }
        .fullScreenCover(isPresented: $viewModel.dutyEditorPresented) {
            DPModalOverlay(
                onDismiss: { viewModel.dutyEditorPresented = false },
                closeOnBackdrop: true,
                canDismiss: !dutyEditorInteraction.isWorking,
                onDismissRequest: { _ in dutyEditorInteraction.dismissRequestSerial += 1 }
            ) { availableSize, dismiss in
                TeamDutyTypeEditor(
                    viewModel: viewModel,
                    maximumHeight: availableSize.height,
                    interaction: $dutyEditorInteraction,
                    dismissAfterSuccess: { viewModel.dutyEditorPresented = false },
                    dismiss: dismiss
                )
            }
        }
        .fullScreenCover(isPresented: $viewModel.batchUploadPresented) {
            DPModalOverlay(
                onDismiss: { viewModel.batchUploadPresented = false },
                closeOnBackdrop: true,
                canDismiss: !batchUploadInteraction.isWorking,
                onDismissRequest: { _ in batchUploadInteraction.dismissRequestSerial += 1 }
            ) { availableSize, dismiss in
                TeamBatchUploadView(
                    viewModel: viewModel,
                    maximumHeight: availableSize.height,
                    interaction: $batchUploadInteraction,
                    didUpload: onDutyBatchChanged,
                    dismiss: dismiss
                )
            }
        }
        .alert(
            Text("team.common.error", tableName: "Team"),
            isPresented: Binding(
                get: { viewModel.showsError && pendingAction == nil },
                set: { if !$0 { viewModel.showsError = false } }
            )
        ) {
            Button(teamLocalized("team.common.confirm"), role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? teamLocalized("team.common.error"))
        }
        .alert(
            Text(verbatim: viewModel.invitationSentNotice ?? teamLocalized("team.manage.messages.updateSuccess")),
            isPresented: Binding(
                get: {
                    pendingAction == nil && !viewModel.memberSearchPresented &&
                        (viewModel.showsSuccess || viewModel.invitationSentNotice != nil)
                },
                set: { presented in
                    if !presented {
                        viewModel.showsSuccess = false
                        viewModel.invitationSentNotice = nil
                    }
                }
            )
        ) {
            Button(teamLocalized("team.common.confirm"), role: .cancel) {}
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { pendingAction != nil },
                set: {
                    if !$0, !viewModel.isWorking, !pendingActionIsWorking {
                        pendingAction = nil
                    }
                }
            )
        ) {
            if let action = pendingAction {
                DPModalOverlay(
                    maximumContentWidth: DPConfirmationPanel.maximumWidth,
                    onDismiss: {
                        guard !viewModel.isWorking, !pendingActionIsWorking else { return }
                        pendingAction = nil
                    },
                    closeOnBackdrop: true,
                    canDismiss: !viewModel.isWorking && !pendingActionIsWorking,
                    dismissHaptic: nil
                ) { availableSize, dismiss in
                    TeamAsyncConfirmationPanel(
                        title: action.copyKind.title(),
                        message: confirmationMessage(for: action),
                        confirmTitle: action.copyKind.confirmTitle(),
                        isDestructive: action.isDestructive,
                        isWorking: viewModel.isWorking,
                        maximumHeight: availableSize.height,
                        dismiss: dismiss,
                        dismissAfterSuccess: {
                            pendingAction = nil
                        },
                        workingChanged: { pendingActionIsWorking = $0 }
                    ) {
                        await run(action)
                    }
                    .alert(
                        Text("team.common.error", tableName: "Team"),
                        isPresented: $viewModel.showsError
                    ) {
                        Button(teamLocalized("team.common.confirm"), role: .cancel) {}
                    } message: {
                        Text(viewModel.errorMessage ?? teamLocalized("team.common.error"))
                    }
                }
                .interactiveDismissDisabled(viewModel.isWorking || pendingActionIsWorking)
            }
        }
    }

    private func informationSection(_ team: TeamDTO) -> some View {
        VStack(spacing: 0) {
            manageInfoRow(
                label: teamLocalized("team.manage.fields.description"),
                value: team.description ?? teamLocalized("team.manage.labels.notAvailable")
            )
            VStack(alignment: .leading, spacing: 6) {
                Text("team.manage.fields.admin", tableName: "Team")
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textMuted)
                HStack {
                    Text(verbatim: team.adminName ?? teamLocalized("team.manage.labels.notAvailable"))
                        .font(DPTypography.label)
                    if viewModel.canUseAdminTools(loginID: loginID, isAppAdmin: isAppAdmin),
                       team.adminId != nil, team.adminId != loginID {
                        Button(role: .destructive) {
                            present(.changeAdmin(nil))
                        } label: {
                            Label(teamLocalized("team.manage.actions.resetAdmin"), systemImage: "arrow.counterclockwise")
                                .font(DPTypography.caption)
                                .frame(minHeight: DPSize.minimumTouchTarget)
                        }
                    }
                }
            }
            .padding(.horizontal, DPSpacing.medium)
            .padding(.vertical, DPSpacing.compact)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(DPColor.borderPrimary).frame(height: 1) }
            VStack(alignment: .leading, spacing: 6) {
                Text("team.manage.fields.batchTemplate", tableName: "Team")
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textMuted)
                Menu {
                    Picker(
                        selection: Binding(
                            get: { team.dutyBatchTemplate?.name ?? "" },
                            set: { name in
                                let currentName = team.dutyBatchTemplate?.name ?? ""
                                guard name != currentName else { return }
                                DPHapticCenter.shared.emit(.selection)
                                Task { await viewModel.updateTemplate(name.isEmpty ? nil : name) }
                            }
                        )
                    ) {
                        Text("team.manage.labels.none", tableName: "Team").tag("")
                        ForEach(viewModel.templates, id: \.name) { template in
                            Text(verbatim: template.label).tag(template.name)
                        }
                    } label: {
                        Text("team.manage.fields.batchTemplate", tableName: "Team")
                    }
                } label: {
                    teamMenuLabel(team.dutyBatchTemplate?.label ?? teamLocalized("team.manage.labels.none"))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("team.manage.fields.batchTemplate", tableName: "Team"))
                .accessibilityValue(
                    Text(verbatim: team.dutyBatchTemplate?.label ?? teamLocalized("team.manage.labels.none"))
                )
            }
            .padding(.horizontal, DPSpacing.medium)
            .padding(.vertical, DPSpacing.compact)
            .overlay(alignment: .top) { Rectangle().fill(DPColor.borderPrimary).frame(height: 1) }
            if team.dutyBatchTemplate != nil {
                Button {
                    batchUploadInteraction = TeamModalInteractionState()
                    withoutPresentationAnimation { viewModel.batchUploadPresented = true }
                } label: {
                    Label {
                        Text("team.manage.actions.upload", tableName: "Team")
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .frame(maxWidth: .infinity)
                .padding(DPSpacing.medium)
                .overlay(alignment: .top) { Rectangle().fill(DPColor.borderPrimary).frame(height: 1) }
            }
        }
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay { RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderPrimary) }
    }

    private func membersSection(_ team: TeamDTO) -> some View {
        VStack(spacing: 0) {
            teamSectionHeader(
                title: teamLocalized("team.manage.fields.members"),
                buttonTitle: teamLocalized("team.manage.actions.addMember"),
                systemImage: "person.badge.plus"
            ) {
                memberSearchIsWorking = false
                DPHapticCenter.shared.emit(.routine)
                withoutPresentationAnimation { viewModel.memberSearchPresented = true }
            }
            if team.members.isEmpty {
                Text("team.manage.labels.noMembers", tableName: "Team")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 72)
            }
            ForEach(Array(team.members.enumerated()), id: \.offset) { index, member in
                VStack(alignment: .leading, spacing: DPSpacing.small) {
                    HStack {
                        Text(verbatim: String(index + 1)).font(DPTypography.label).foregroundStyle(DPColor.textMuted)
                        Text(verbatim: member.name).font(DPTypography.bodyMedium)
                        if member.isManager { managerBadge }
                        Spacer()
                        if let id = member.id, !member.isAdmin {
                            Button {
                                DPHapticCenter.shared.emit(.warning)
                                present(.removeMember(id))
                            } label: {
                                Label(teamLocalized("team.manage.actions.removeMember"), systemImage: "person.badge.minus")
                                    .font(DPTypography.caption)
                                    .foregroundStyle(DPColor.danger)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .padding(.horizontal, DPSpacing.small)
                                    .frame(minHeight: DPSize.minimumTouchTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if let id = member.id, viewModel.canUseAdminTools(loginID: loginID, isAppAdmin: isAppAdmin), !member.isAdmin {
                        HStack(spacing: DPSpacing.extraSmall) {
                            if member.isManager {
                                teamSmallAction(teamLocalized("team.manage.actions.revokeManager"), "shield.slash", DPColor.warning, DPColor.warningBorder) { present(.removeManager(id)) }
                                teamSmallAction(teamLocalized("team.manage.actions.transferAdmin"), "crown", DPColor.accent, DPColor.accentBorder) { present(.changeAdmin(id)) }
                            } else {
                                teamSmallAction(
                                    teamLocalized("team.manage.actions.assignManager"),
                                    "person.crop.circle.badge.checkmark",
                                    DPColor.textSecondary,
                                    DPColor.borderSecondary
                                ) { present(.addManager(id)) }
                            }
                        }
                    }
                }
                .padding(DPSpacing.compact)
                .overlay(alignment: .bottom) { Rectangle().fill(DPColor.borderPrimary).frame(height: 1) }
            }
        }
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay { RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderPrimary) }
    }

    private func dutyTypesSection(_ team: TeamDTO) -> some View {
        VStack(spacing: 0) {
            teamSectionHeader(
                title: teamLocalized("team.manage.fields.dutyTypes"),
                buttonTitle: teamLocalized("team.manage.actions.addDutyType"),
                systemImage: "plus"
            ) {
                viewModel.editingDutyType = nil
                dutyEditorInteraction = TeamModalInteractionState()
                DPHapticCenter.shared.emit(.routine)
                withoutPresentationAnimation { viewModel.dutyEditorPresented = true }
            }
            if team.dutyTypes.isEmpty {
                Text("team.manage.labels.noDutyTypes", tableName: "Team")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 72)
            } else {
                VStack(spacing: 0) {
                    ForEach(
                        TeamFeatureLogic.dutyTypeManagementDisplayOrder(in: team.dutyTypes),
                        id: \.self
                    ) { index in
                        let dutyType = team.dutyTypes[index]
                        dutyTypeManagementRow(dutyType, index: index, dutyTypes: team.dutyTypes)
                    }
                }
            }
        }
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay { RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderPrimary) }
    }

    private func dutyTypeManagementRow(
        _ dutyType: DutyTypeDTO,
        index: Int,
        dutyTypes: [DutyTypeDTO]
    ) -> some View {
        HStack(spacing: DPSpacing.extraSmall) {
            Button {
                editDutyType(dutyType)
            } label: {
                TeamDutyTypeBadge(name: dutyType.name, color: dutyType.color, memberCount: nil)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                    .contentShape(RoundedRectangle(cornerRadius: DPRadius.small))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: dutyType.name))
            .accessibilityHint(Text("team.dutyType.actions.edit", tableName: "Team"))

            if dutyType.id != nil {
                Menu {
                    Button {
                        DPHapticCenter.shared.emit(.selection)
                        editDutyType(dutyType, emitRoutineHaptic: false)
                    } label: {
                        Label(teamLocalized("team.dutyType.actions.edit"), systemImage: "pencil")
                    }

                    if !dutyType.hidden {
                        Button {
                            Task { await viewModel.moveDutyType(from: index, direction: -1) }
                        } label: {
                            Label(teamLocalized("team.manage.actions.moveDutyTypeUp"), systemImage: "arrow.up")
                        }
                        .disabled(
                            TeamFeatureLogic.visibleDutyTypeNeighbor(
                                in: dutyTypes,
                                from: index,
                                direction: -1
                            ) == nil
                        )

                        Button {
                            Task { await viewModel.moveDutyType(from: index, direction: 1) }
                        } label: {
                            Label(teamLocalized("team.manage.actions.moveDutyTypeDown"), systemImage: "arrow.down")
                        }
                        .disabled(
                            TeamFeatureLogic.visibleDutyTypeNeighbor(
                                in: dutyTypes,
                                from: index,
                                direction: 1
                            ) == nil
                        )
                    }

                    Button {
                        DPHapticCenter.shared.emit(dutyType.hidden ? .selection : .warning)
                        present(.setDutyTypeVisibility(dutyType), emitRoutineHaptic: false)
                    } label: {
                        Label(
                            teamLocalized(
                                dutyType.hidden
                                    ? "team.manage.actions.restoreDutyType"
                                    : "team.manage.actions.hideDutyType"
                            ),
                            systemImage: dutyType.hidden ? "eye" : "eye.slash"
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(DPColor.textSecondary)
                        .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                        .overlay {
                            RoundedRectangle(cornerRadius: DPRadius.small)
                                .stroke(DPColor.borderSecondary)
                        }
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isWorking)
                .accessibilityLabel(Text("team.manage.actions.dutyTypeTools", tableName: "Team"))
            }
        }
        .padding(.horizontal, DPSpacing.compact)
        .padding(.vertical, DPSpacing.compact)
        .opacity(dutyType.hidden ? 0.5 : 1)
        .overlay(alignment: .bottom) { Rectangle().fill(DPColor.borderPrimary).frame(height: 1) }
    }

    private func editDutyType(_ dutyType: DutyTypeDTO, emitRoutineHaptic: Bool = true) {
        viewModel.editingDutyType = dutyType
        dutyEditorInteraction = TeamModalInteractionState()
        if emitRoutineHaptic {
            DPHapticCenter.shared.emit(.routine)
        }
        withoutPresentationAnimation { viewModel.dutyEditorPresented = true }
    }

    private func manageInfoRow(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: label).font(DPTypography.caption).foregroundStyle(DPColor.textMuted)
            Text(verbatim: value).font(DPTypography.label).foregroundStyle(DPColor.textPrimary)
        }
        .padding(.horizontal, DPSpacing.medium)
        .padding(.vertical, DPSpacing.compact)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func teamSectionHeader(
        title: String,
        buttonTitle: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(verbatim: title)
                .font(DPTypography.heading)
                .foregroundStyle(DPColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: action) {
                Label(buttonTitle, systemImage: systemImage)
                    .font(DPTypography.label)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(DPPrimaryButtonStyle())
        }
        .padding(.horizontal, DPSpacing.medium)
        .padding(.vertical, DPSpacing.small)
        .overlay(alignment: .bottom) { Rectangle().fill(DPColor.borderPrimary).frame(height: 1) }
    }

    private var managerBadge: some View {
        Text(verbatim: teamLocalized("team.manage.fields.manager"))
            .font(DPTypography.caption)
            .foregroundStyle(DPColor.accent)
            .lineLimit(1)
            .padding(.horizontal, DPSpacing.small)
            .padding(.vertical, 2)
            .background(DPColor.accentSoft)
            .clipShape(Capsule())
            .overlay { Capsule().stroke(DPColor.accentBorder) }
    }

    private func teamSmallAction(
        _ title: String,
        _ systemImage: String,
        _ tint: Color,
        _ border: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(DPTypography.caption)
                .foregroundStyle(tint)
                .padding(.horizontal, DPSpacing.small)
                .frame(minHeight: DPSize.minimumTouchTarget)
                .overlay { RoundedRectangle(cornerRadius: DPRadius.small).stroke(border) }
        }
        .buttonStyle(.plain)
    }

    private func present(_ action: PendingAction, emitRoutineHaptic: Bool = true) {
        pendingActionIsWorking = false
        if !action.isDestructive, emitRoutineHaptic {
            DPHapticCenter.shared.emit(.routine)
        }
        withoutPresentationAnimation { pendingAction = action }
    }

    private func confirmationMessage(for action: PendingAction) -> String {
        let key: String
        let memberID: MemberID?
        switch action {
        case .removeMember(let id):
            key = "team.manage.messages.removeMemberConfirm"
            memberID = id
        case .addManager(let id):
            key = "team.manage.messages.assignManagerConfirm"
            memberID = id
        case .removeManager(let id):
            key = "team.manage.messages.unassignManagerConfirm"
            memberID = id
        case .changeAdmin(let id):
            guard let id else {
                let team = viewModel.team
                let name = TeamManageConfirmationCopy.currentAdminName(
                    adminName: team?.adminName,
                    adminID: team?.adminId,
                    members: team?.members ?? [],
                    fallback: teamLocalized("team.manage.labels.notAvailable")
                )
                return TeamManageConfirmationCopy.resetAdminMessage(name: name)
            }
            key = "team.manage.messages.changeAdminConfirm"
            memberID = id
        case .setDutyTypeVisibility(let dutyType):
            key = dutyType.hidden
                ? "team.dutyType.messages.restoreConfirm"
                : "team.dutyType.messages.hideConfirm"
            return String(
                format: teamLocalized(key),
                locale: AppLocalization.locale,
                dutyType.name
            )
        }
        let name = viewModel.team?.members.first(where: { $0.id == memberID })?.name
            ?? teamLocalized("team.manage.labels.notAvailable")
        return String(format: teamLocalized(key), locale: AppLocalization.locale, name, name)
    }

    private func run(_ action: PendingAction?) async -> Bool {
        switch action {
        case .removeMember(let id): return await viewModel.removeMember(id)
        case .addManager(let id): return await viewModel.addManager(id)
        case .removeManager(let id): return await viewModel.removeManager(id)
        case .changeAdmin(let id): return await viewModel.changeAdmin(memberID: id)
        case .setDutyTypeVisibility(let dutyType): return await viewModel.toggleVisibility(dutyType)
        case nil: return false
        }
    }

    private enum PendingAction: Equatable {
        case removeMember(MemberID)
        case addManager(MemberID)
        case removeManager(MemberID)
        case changeAdmin(MemberID?)
        case setDutyTypeVisibility(DutyTypeDTO)

        var isDestructive: Bool {
            switch self {
            case .removeMember, .removeManager, .changeAdmin(nil): true
            case .setDutyTypeVisibility(let dutyType): !dutyType.hidden
            case .addManager, .changeAdmin: false
            }
        }

        var copyKind: TeamConfirmationCopyKind {
            switch self {
            case .removeMember: .removeMember
            case .addManager: .assignManager
            case .removeManager: .revokeManager
            case .changeAdmin(let id): id == nil ? .resetAdmin : .transferAdmin
            case .setDutyTypeVisibility(let dutyType): dutyType.hidden ? .restoreDutyType : .hideDutyType
            }
        }
    }
}

/// Title and button copy for every Team confirmation panel: the title asks about
/// the target, the confirm button is a short verb, and cancel is always 취소.
nonisolated enum TeamManageCopy {
    static func title(teamName: String?, locale: Locale? = nil) -> String {
        String(
            format: AppLocalization.string("team.manage.title", table: "Team", locale: locale),
            locale: locale ?? AppLocalization.locale,
            teamName ?? ""
        )
    }
}

nonisolated enum TeamConfirmationCopyKind: CaseIterable, Hashable, Sendable {
    case removeMember
    case assignManager
    case revokeManager
    case resetAdmin
    case transferAdmin
    case hideDutyType
    case restoreDutyType
    case addMember
    case deleteSchedule
    case leaveTeam
    case discardChanges

    private var titleKey: String {
        switch self {
        case .removeMember: "team.manage.confirm.removeMember.title"
        case .assignManager: "team.manage.confirm.assignManager.title"
        case .revokeManager: "team.manage.confirm.revokeManager.title"
        case .resetAdmin: "team.manage.confirm.resetAdmin.title"
        case .transferAdmin: "team.manage.confirm.transferAdmin.title"
        case .hideDutyType: "team.manage.confirm.hideDutyType.title"
        case .restoreDutyType: "team.manage.confirm.restoreDutyType.title"
        case .addMember: "team.memberSearch.confirmAddTitle"
        case .deleteSchedule: "team.view.schedule.deleteConfirmTitle"
        case .leaveTeam: "team.view.leave.title"
        case .discardChanges: "team.modal.discard.title"
        }
    }

    private var confirmKey: String {
        switch self {
        case .removeMember: "team.manage.actions.removeMember"
        case .assignManager: "team.manage.confirm.assignManager.action"
        case .revokeManager: "team.manage.confirm.revokeManager.action"
        case .resetAdmin: "team.manage.confirm.resetAdmin.action"
        case .transferAdmin: "team.manage.confirm.transferAdmin.action"
        case .hideDutyType: "team.manage.actions.hideDutyType"
        case .restoreDutyType: "team.manage.actions.restoreDutyType"
        case .addMember: "team.memberSearch.columns.add"
        case .deleteSchedule: "team.common.delete"
        case .leaveTeam: "team.view.leave.confirmAction"
        case .discardChanges: "team.modal.discard.action"
        }
    }

    func title(locale: Locale? = nil) -> String {
        AppLocalization.string(titleKey, table: "Team", locale: locale)
    }

    func confirmTitle(locale: Locale? = nil) -> String {
        AppLocalization.string(confirmKey, table: "Team", locale: locale)
    }

    func cancelTitle(locale: Locale? = nil) -> String {
        AppLocalization.string("team.common.cancel", table: "Team", locale: locale)
    }
}

nonisolated enum TeamManageConfirmationCopy {
    static func currentAdminName(
        adminName: String?,
        adminID: MemberID?,
        members: [TeamMemberDTO],
        fallback: String
    ) -> String {
        if let adminName = nonempty(adminName) {
            return adminName
        }
        if let adminID,
           let memberName = nonempty(members.first(where: { $0.id == adminID })?.name) {
            return memberName
        }
        return fallback
    }

    static func resetAdminMessage(name: String, locale: Locale? = nil) -> String {
        AppLocalization.format(
            "team.manage.messages.resetAdminConfirm",
            table: "Team",
            arguments: [name],
            locale: locale
        )
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else { return nil }
        return trimmed
    }
}

extension View {
    /// Every team modal with a form asks the same question before throwing away
    /// unsaved edits, so the copy and the wiring live in one place.
    func teamDiscardConfirmation(
        isPresented: Binding<Bool>,
        discard: @escaping () -> Void
    ) -> some View {
        dpConfirmation(
            isPresented: isPresented,
            copy: DPConfirmationCopy(
                title: TeamConfirmationCopyKind.discardChanges.title(),
                message: teamLocalized("team.modal.discard.message"),
                confirmTitle: TeamConfirmationCopyKind.discardChanges.confirmTitle(),
                cancelTitle: TeamConfirmationCopyKind.discardChanges.cancelTitle(),
                isDestructive: true
            ),
            confirm: { _ in discard() }
        )
    }
}

struct TeamDutyTypeEditor: View {
    @ObservedObject var viewModel: TeamManageViewModel
    let maximumHeight: CGFloat
    @Binding var interaction: TeamModalInteractionState
    let dismissAfterSuccess: () -> Void
    let dismiss: () -> Void
    @State private var name = ""
    @State private var abbreviation = ""
    @State private var initialAbbreviation = ""
    @State private var color = TeamManageModalLogic.defaultDutyTypeColor
    @State private var isSubmitting = false
    @State private var initialName = ""
    @State private var initialColorHex = TeamManageModalLogic.defaultDutyTypeColor
    @State private var showsDiscardConfirmation = false
    @State private var touchedFields = TeamTouchedFields<Field>()
    @State private var saveError: String?
    @FocusState private var focusedField: Field?

    nonisolated private enum Field: Hashable, Sendable { case name, abbreviation }

    private var trimmedName: String {
        TeamManageModalLogic.normalizedDutyName(name)
    }

    private var hasDuplicateName: Bool {
        TeamManageModalLogic.hasDuplicateDutyName(
            trimmedName,
            editingID: viewModel.editingDutyType?.id,
            editingDefaultDuty: viewModel.editingDutyType != nil && viewModel.editingDutyType?.id == nil,
            dutyTypes: viewModel.team?.dutyTypes ?? []
        )
    }

    private var canSave: Bool {
        !trimmedName.isEmpty && !hasDuplicateName && DutyAbbreviation.isValid(abbreviation)
            && !isSubmitting && !viewModel.isWorking
    }

    var body: some View {
        DPModalPanel(
            maximumPanelHeight: min(maximumHeight * 0.88, 640),
            scrollTarget: focusedField
        ) {
            DPModalHeader(
                Text(
                    verbatim: teamLocalized(
                        viewModel.editingDutyType == nil
                            ? "team.dutyType.titleAdd"
                            : "team.dutyType.titleEdit"
                    )
                ),
                isWorking: isSubmitting || viewModel.isWorking,
                onClose: requestDismiss
            )
        } content: {
            VStack(alignment: .leading, spacing: DPSpacing.small) {
                HStack(alignment: .top, spacing: DPSpacing.small) {
                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        HStack(spacing: DPSpacing.extraSmall) {
                            Text("team.dutyType.fields.name", tableName: "Team")
                                .font(DPTypography.label)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Circle()
                                .fill(DPColor.danger)
                                .frame(width: 5, height: 5)
                                .accessibilityHidden(true)
                        }
                        TextField(teamLocalized("team.dutyType.placeholders.name"), text: $name)
                            .focused($focusedField, equals: .name)
                            .dpInputChrome(
                                isInvalid: touchedFields.showsInvalid(
                                    .name,
                                    isInvalid: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        || hasDuplicateName
                                )
                            )
                            .accessibilityLabel(Text("team.dutyType.fields.name", tableName: "Team"))
                            .accessibilityHint(Text("team.dutyType.fields.name.requiredHint", tableName: "Team"))
                            .onChange(of: name) { _, newValue in
                                name = String(newValue.prefix(TeamManageModalLogic.maximumDutyNameLength))
                                if newValue != initialName { touchedFields.edited(.name, value: newValue) }
                            }
                        if touchedFields.showsInvalid(.name, isInvalid: hasDuplicateName) {
                            Text(
                                String(
                                    format: teamLocalized("team.dutyType.warnings.duplicate"),
                                    locale: AppLocalization.locale,
                                    trimmedName
                                )
                            )
                            .font(DPTypography.caption)
                            .foregroundStyle(DPColor.danger)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(Field.name)

                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        Text("team.dutyType.abbreviation.label", tableName: "Team")
                            .font(DPTypography.label)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        TextField(DutyAbbreviation.resolve(trimmedName), text: $abbreviation)
                            .focused($focusedField, equals: .abbreviation)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .dpInputChrome(
                                isInvalid: touchedFields.showsInvalid(
                                    .abbreviation,
                                    isInvalid: !DutyAbbreviation.isValid(abbreviation)
                                )
                            )
                            .accessibilityLabel(Text("team.dutyType.abbreviation.label", tableName: "Team"))
                            .accessibilityIdentifier("team.dutyType.abbreviation")
                            .onChange(of: abbreviation) { _, newValue in
                                if newValue != initialAbbreviation {
                                    touchedFields.edited(.abbreviation, value: newValue)
                                }
                            }
                        if touchedFields.showsInvalid(.abbreviation, isInvalid: !DutyAbbreviation.isValid(abbreviation)) {
                            Text("team.dutyType.abbreviation.invalid", tableName: "Team")
                                .font(DPTypography.caption)
                                .foregroundStyle(DPColor.danger)
                        }
                    }
                    .frame(width: 112, alignment: .leading)
                    .id(Field.abbreviation)
                }

                DPDutyTypeColorPicker(selection: $color)
                    .disabled(isSubmitting || viewModel.isWorking)

                VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                    Text("team.dutyType.fields.preview", tableName: "Team")
                        .font(DPTypography.label)
                        .foregroundStyle(DPColor.textMuted)
                    TeamDutyColorPreview(name: trimmedName, color: color)
                }
            }
            .padding(DPSpacing.medium)
        } footer: {
            VStack(spacing: DPSpacing.small) {
                if let saveError {
                    DPInlineErrorMessage(saveError)
                }
                HStack(spacing: DPSpacing.small) {
                    Button {
                        requestDismiss()
                    } label: {
                        Text(verbatim: teamLocalized("team.common.cancel"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DPOutlineButtonStyle())
                    .disabled(isSubmitting || viewModel.isWorking)
                    Button {
                        guard canSave else { return }
                        saveError = nil
                        isSubmitting = true
                        Task {
                            await viewModel.saveDutyType(name: trimmedName, color: color, abbreviation: abbreviation)
                            isSubmitting = false
                            updateInteractionState()
                            if viewModel.showsError {
                                saveError = viewModel.takeInlineError()
                            } else {
                                dismissAfterSuccess()
                            }
                        }
                    } label: {
                        Text(verbatim: teamLocalized("team.common.save"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DPPrimaryButtonStyle())
                    .disabled(!canSave)
                }
            }
            .padding(DPSpacing.compact)
        }
        .onAppear {
            if let dutyType = viewModel.editingDutyType {
                name = dutyType.name
                abbreviation = dutyType.abbreviation ?? ""
                color = DutyTypeColorPalette.initialColor(existing: dutyType.color)
            } else {
                name = ""
                abbreviation = ""
                color = TeamManageModalLogic.defaultDutyTypeColor
            }
            initialName = name
            initialAbbreviation = abbreviation
            initialColorHex = color
            updateInteractionState()
        }
        .onChange(of: name) { _, _ in fieldChanged() }
        .onChange(of: abbreviation) { _, _ in fieldChanged() }
        .onChange(of: color) { _, _ in fieldChanged() }
        .onChange(of: focusedField) { oldField, newField in
            touchedFields.focusChanged(from: oldField, to: newField)
        }
        .onChange(of: isSubmitting) { _, _ in updateInteractionState() }
        .onChange(of: viewModel.isWorking) { _, _ in updateInteractionState() }
        .onChange(of: interaction.dismissRequestSerial) { _, _ in requestDismiss() }
        .teamDiscardConfirmation(isPresented: $showsDiscardConfirmation) {
            showsDiscardConfirmation = false
            dismiss()
        }
    }

    private func fieldChanged() {
        saveError = nil
        updateInteractionState()
    }

    private func updateInteractionState() {
        interaction.isDirty = name != initialName || abbreviation != initialAbbreviation
            || color != initialColorHex
        interaction.isWorking = isSubmitting || viewModel.isWorking
    }

    private func requestDismiss() {
        switch interaction.dismissDecision {
        case .blocked:
            return
        case .confirmDiscard:
            showsDiscardConfirmation = true
        case .dismiss:
            dismiss()
        }
    }
}

struct TeamDutyColorPreview: View {
    let name: String
    let color: String

    struct Indicator: Identifiable {
        let id: String
        let text: String
        let foreground: Color
    }

    func indicators(locale: Locale? = nil) -> [Indicator] {
        let weekdays = TeamLocalization.shortStandaloneWeekdaySymbols(locale: locale)
        return [Indicator(
            id: "work",
            text: name.isEmpty ? AppLocalization.string("team.dutyType.placeholders.preview", table: "Team", locale: locale) : name,
            foreground: DPCalendarCellStyle.primaryForeground(dutyColor: color)
        ), Indicator(
            id: "saturday",
            text: weekdays[6],
            foreground: DPCalendarCellStyle.dayNumberColor(dutyColor: color, weekdayIndex: 6, hasHoliday: false)
        ), Indicator(
            id: "sunday",
            text: weekdays[0],
            foreground: DPCalendarCellStyle.dayNumberColor(dutyColor: color, weekdayIndex: 0, hasHoliday: false)
        )]
    }

    var body: some View {
        HStack(spacing: DPSpacing.medium) {
            ForEach(indicators()) { indicator in
                Text(verbatim: indicator.text)
                    .font(DPTypography.bodyMedium)
                    .foregroundStyle(indicator.foreground)
                    .lineLimit(1)
                    .frame(maxWidth: indicator.id == "work" ? .infinity : nil, alignment: .leading)
                    .fixedSize(horizontal: indicator.id != "work", vertical: false)
                    .accessibilityIdentifier("team.dutyType.preview.\(indicator.id)")
            }
        }
        .padding(DPSpacing.compact)
        .background(DPCalendarCellStyle.cellBackground(dutyColor: color, isCurrentMonth: true))
    }
}

private struct TeamMemberSearchView: View {
    @StateObject private var viewModel: TeamMemberSearchViewModel
    let maximumHeight: CGFloat
    @Binding var isWorking: Bool
    let dismissAfterSuccess: () -> Void
    let didInvite: (MemberInviteCandidateDTO) -> Void
    let dismiss: () -> Void
    @State private var candidateToAdd: MemberInviteCandidateDTO?
    @State private var candidateSubmissionIsWorking = false
    @FocusState private var focusedField: Field?

    private enum Field { case keyword }

    init(
        teamID: TeamID,
        maximumHeight: CGFloat,
        isWorking: Binding<Bool>,
        dismissAfterSuccess: @escaping () -> Void,
        didInvite: @escaping (MemberInviteCandidateDTO) -> Void,
        dismiss: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: TeamMemberSearchViewModel(teamID: teamID))
        self.maximumHeight = maximumHeight
        _isWorking = isWorking
        self.dismissAfterSuccess = dismissAfterSuccess
        self.didInvite = didInvite
        self.dismiss = dismiss
    }

    var body: some View {
        searchPanel
        .fullScreenCover(
            isPresented: Binding(
                get: { candidateToAdd != nil },
                set: {
                    if !$0, !viewModel.isWorking, !candidateSubmissionIsWorking {
                        candidateToAdd = nil
                    }
                }
            )
        ) {
            if let candidate = candidateToAdd {
                DPModalOverlay(
                    maximumContentWidth: DPConfirmationPanel.maximumWidth,
                    onDismiss: {
                        guard !viewModel.isWorking, !candidateSubmissionIsWorking else { return }
                        candidateToAdd = nil
                    },
                    canDismiss: !viewModel.isWorking && !candidateSubmissionIsWorking,
                    dismissHaptic: nil
                ) { availableSize, confirmationDismiss in
                    TeamAsyncConfirmationPanel(
                        title: TeamConfirmationCopyKind.addMember.title(),
                        message: String(
                            format: teamLocalized("team.memberSearch.confirmAdd"),
                            locale: AppLocalization.locale,
                            candidate.name
                        ),
                        confirmTitle: TeamConfirmationCopyKind.addMember.confirmTitle(),
                        isDestructive: false,
                        isWorking: viewModel.isWorking,
                        maximumHeight: availableSize.height,
                        dismiss: confirmationDismiss,
                        dismissAfterSuccess: {
                            didInvite(candidate)
                            candidateToAdd = nil
                            dismissAfterSuccess()
                        },
                        workingChanged: {
                            candidateSubmissionIsWorking = $0
                            isWorking = $0
                        }
                    ) {
                        await viewModel.invite(candidate)
                    }
                }
                .interactiveDismissDisabled(viewModel.isWorking || candidateSubmissionIsWorking)
            }
        }
        .onAppear { isWorking = viewModel.isWorking }
        .onChange(of: viewModel.isWorking) { _, value in isWorking = value }
        .alert(
            Text("team.common.error", tableName: "Team"),
            isPresented: $viewModel.showsError
        ) {
            Button(teamLocalized("team.common.confirm"), role: .cancel) {}
        } message: {
            if let errorMessage = viewModel.errorMessage {
                Text(verbatim: errorMessage)
            }
        }
    }

    private var searchPanel: some View {
        DPModalPanel(maximumPanelHeight: maximumHeight, scrollTarget: focusedField) {
            DPModalHeader(
                Text(verbatim: teamLocalized("team.memberSearch.title")),
                isWorking: viewModel.isWorking,
                onClose: dismiss
            )
        } content: {
            VStack(spacing: DPSpacing.compact) {
                HStack(spacing: DPSpacing.small) {
                    TextField(
                        teamLocalized("team.memberSearch.searchPlaceholder"),
                        text: $viewModel.keyword
                    )
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .focused($focusedField, equals: .keyword)
                    .dpInputChrome()
                    .onSubmit { submitSearch() }

                    Button {
                        submitSearch()
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                    }
                    .buttonStyle(DPPrimaryButtonStyle())
                    .accessibilityLabel(Text("team.memberSearch.searchPlaceholder", tableName: "Team"))
                }
                .id(Field.keyword)

                VStack(spacing: DPSpacing.small) {
                    if !viewModel.searchFailed {
                        ForEach(Array(viewModel.results.enumerated()), id: \.offset) { index, member in
                            memberRow(member, index: index)
                        }
                    }
                }
                .padding(.vertical, DPSpacing.extraSmall)
                .frame(maxWidth: .infinity, minHeight: 150)
                .overlay {
                    if viewModel.isWorking {
                        ProgressView()
                    } else if viewModel.needsLongerKeyword {
                        Text(verbatim: teamLocalized("team.invite.searchHint"))
                            .font(DPTypography.supporting)
                            .foregroundStyle(DPColor.textMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, DPSpacing.medium)
                    } else if viewModel.searchFailed {
                        DPErrorState(
                            title: teamLocalized("team.common.error"),
                            retryTitle: teamLocalized("team.common.retry")
                        ) {
                            Task { await viewModel.search() }
                        }
                    } else if viewModel.results.isEmpty {
                        ContentUnavailableView {
                            Label {
                                Text("team.memberSearch.empty", tableName: "Team")
                                    .font(DPTypography.heading)
                            } icon: {
                                Image(systemName: "person.crop.circle.badge.questionmark")
                            }
                        }
                    }
                }

                if !viewModel.results.isEmpty, !viewModel.searchFailed {
                    Text(
                        String(
                            format: teamLocalized("team.memberSearch.pagination"),
                            locale: AppLocalization.locale,
                            Int64(viewModel.currentPage + 1),
                            Int64(viewModel.totalPages),
                            viewModel.totalElements
                        )
                    )
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack {
                        Button {
                            Task { await viewModel.previousPage() }
                        } label: {
                            Image(systemName: "chevron.left")
                                .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                        }
                        .disabled(!viewModel.canLoadPreviousPage)
                        Spacer()
                        Text(verbatim: "\(viewModel.currentPage + 1) / \(viewModel.totalPages)")
                            .font(DPTypography.label)
                        Spacer()
                        Button {
                            Task { await viewModel.nextPage() }
                        } label: {
                            Image(systemName: "chevron.right")
                                .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                        }
                        .disabled(!viewModel.canLoadNextPage)
                    }
                }
            }
            .padding(DPSpacing.medium)
        }
    }

    /// The keyboard goes away with the search so it does not cover the results.
    private func submitSearch() {
        focusedField = nil
        Task { await viewModel.search(resetPage: true) }
    }

    private func memberRow(_ member: MemberInviteCandidateDTO, index: Int) -> some View {
        HStack(spacing: DPSpacing.small) {
            Text(verbatim: String(viewModel.currentPage * 5 + index + 1))
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textMuted)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: member.name)
                    .font(DPTypography.bodyMedium)
                    .foregroundStyle(DPColor.textPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: DPSpacing.extraSmall)
            // Sized like the friend search row action: the touch target is the visible button.
            Button {
                DPHapticCenter.shared.emit(.routine)
                withoutPresentationAnimation { candidateToAdd = member }
            } label: {
                Text(verbatim: member.teamId == nil
                    ? teamLocalized("team.memberSearch.columns.add")
                    : teamLocalized("team.memberSearch.alreadyAssigned"))
                    .font(DPFont.light(size: 14, relativeTo: .subheadline))
                    .foregroundStyle(member.teamId == nil ? DPColor.textOnDark : DPColor.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, DPSpacing.compact)
                    .frame(minHeight: DPSize.minimumTouchTarget)
                    .background(member.teamId == nil ? DPColor.accent : DPColor.backgroundTertiary)
                    .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(member.teamId != nil || viewModel.isWorking)
        }
        .padding(DPSpacing.compact)
        .background(DPColor.backgroundSecondary)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(DPColor.borderPrimary)
        }
    }

}

private struct TeamBatchUploadView: View {
    @ObservedObject var viewModel: TeamManageViewModel
    let maximumHeight: CGFloat
    @Binding var interaction: TeamModalInteractionState
    let didUpload: (Int, Int) -> Void
    let dismiss: () -> Void
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var month = Calendar.current.component(.month, from: Date())
    @State private var fileURL: URL?
    @State private var fileImporterPresented = false
    @State private var result: TeamBatchResultDTO?
    @State private var initialYear = Calendar.current.component(.year, from: Date())
    @State private var initialMonth = Calendar.current.component(.month, from: Date())
    @State private var initialFileURL: URL?
    @State private var showsDiscardConfirmation = false
    @State private var saveError: String?

    private let currentYear = Calendar.current.component(.year, from: Date())

    var body: some View {
        DPModalPanel(maximumPanelHeight: min(maximumHeight * 0.66, 560)) {
            DPModalHeader(
                Text(verbatim: teamLocalized("team.batchUpload.title")),
                isWorking: viewModel.isWorking,
                onClose: requestDismiss
            )
        } content: {
            VStack(alignment: .leading, spacing: DPSpacing.medium) {
                VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                    Text("team.batchUpload.fileLabel", tableName: "Team")
                        .font(DPTypography.label)
                    Button {
                        DPHapticCenter.shared.emit(.routine)
                        fileImporterPresented = true
                    } label: {
                        HStack {
                            Image(systemName: "doc.badge.plus")
                            Text(
                                verbatim: fileURL?.lastPathComponent
                                    ?? teamLocalized("team.batchUpload.selectFile")
                            )
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(DPTypography.caption)
                        }
                        .font(DPTypography.label)
                        .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                        .padding(.horizontal, DPSpacing.compact)
                        .background(DPColor.backgroundInput)
                        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                        .overlay {
                            RoundedRectangle(cornerRadius: DPRadius.standard)
                                .stroke(DPColor.borderInput)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isWorking)
                }

                HStack(spacing: DPSpacing.small) {
                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        Text("team.batchUpload.year", tableName: "Team")
                            .font(DPTypography.label)
                        Menu {
                            Picker(teamLocalized("team.batchUpload.year"), selection: $year) {
                                ForEach(currentYear...(currentYear + 1), id: \.self) { value in
                                    Text(verbatim: String(value)).tag(value)
                                }
                            }
                        } label: {
                            teamMenuLabel(String(year))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("team.batchUpload.year", tableName: "Team"))
                        .accessibilityValue(Text(verbatim: String(year)))
                        .onChange(of: year) { oldValue, newValue in
                            if oldValue != newValue {
                                DPHapticCenter.shared.emit(.selection)
                            }
                            fieldChanged()
                        }
                    }
                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        Text("team.batchUpload.month", tableName: "Team")
                            .font(DPTypography.label)
                        Menu {
                            Picker(teamLocalized("team.batchUpload.month"), selection: $month) {
                                ForEach(1...12, id: \.self) { Text(verbatim: String($0)).tag($0) }
                            }
                        } label: {
                            teamMenuLabel(String(month))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("team.batchUpload.month", tableName: "Team"))
                        .accessibilityValue(Text(verbatim: String(month)))
                        .onChange(of: month) { oldValue, newValue in
                            if oldValue != newValue {
                                DPHapticCenter.shared.emit(.selection)
                            }
                            fieldChanged()
                        }
                    }
                }

                if let result {
                    Text("team.batchUpload.result", tableName: "Team")
                        .font(DPTypography.bodyMedium)
                    if let period = batchPeriod(result.startDate, result.endDate) {
                        LabeledContent(teamLocalized("team.batchUpload.period"), value: period)
                            .font(DPTypography.caption)
                    }
                    if !result.result {
                        Text(verbatim: batchMessage(result.errorCode, result.errorDetails))
                            .foregroundStyle(DPColor.danger)
                    }
                    ForEach(Array(result.dutyBatchResult.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                            HStack(alignment: .top) {
                                Text(verbatim: item.memberName).font(DPTypography.label)
                                Spacer()
                                Text(
                                    verbatim: item.result.result
                                        ? teamLocalized("team.batchUpload.success")
                                        : batchMessage(item.result.errorCode, item.result.errorDetails)
                                )
                                .font(DPTypography.caption)
                                .foregroundStyle(item.result.result ? DPColor.success : DPColor.danger)
                                .multilineTextAlignment(.trailing)
                            }
                            if let period = batchPeriod(item.result.startDate, item.result.endDate) {
                                Text(verbatim: period)
                                    .font(DPTypography.caption)
                                    .foregroundStyle(DPColor.textSecondary)
                            }
                        }
                        .padding(DPSpacing.compact)
                        .background(DPColor.backgroundSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                    }
                }
            }
            .padding(DPSpacing.medium)
        } footer: {
            VStack(spacing: DPSpacing.small) {
                if let saveError {
                    DPInlineErrorMessage(saveError)
                }
                HStack(spacing: DPSpacing.small) {
                    Button {
                        requestDismiss()
                    } label: {
                        Text(verbatim: teamLocalized("team.common.cancel"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DPOutlineButtonStyle())
                    .disabled(viewModel.isWorking)
                    Button {
                        guard let fileURL,
                              TeamFeatureLogic.isValidDutyBatchYear(year, currentYear: currentYear)
                        else { return }
                        saveError = nil
                        Task {
                            result = await viewModel.upload(fileURL: fileURL, year: year, month: month)
                            if viewModel.showsError {
                                saveError = viewModel.takeInlineError()
                            }
                            if result?.result == true {
                                didUpload(year, month)
                            }
                            initialYear = year
                            initialMonth = month
                            initialFileURL = fileURL
                            updateInteractionState()
                        }
                    } label: {
                        Text(verbatim: teamLocalized("team.manage.actions.upload"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(DPPrimaryButtonStyle())
                    .disabled(
                        fileURL == nil
                            || !TeamFeatureLogic.isValidDutyBatchYear(year, currentYear: currentYear)
                            || viewModel.isWorking
                    )
                }
            }
            .padding(DPSpacing.compact)
        }
        .fileImporter(
            isPresented: $fileImporterPresented,
            allowedContentTypes: [UTType(filenameExtension: "xlsx") ?? .spreadsheet],
            allowsMultipleSelection: false
        ) { selection in
            guard let selectedURL = try? selection.get().first,
                  TeamFeatureLogic.isValidDutyBatchFileName(selectedURL.lastPathComponent)
            else {
                fileURL = nil
                return
            }
            fileURL = selectedURL
        }
        .onAppear { updateInteractionState() }
        .onChange(of: fileURL) { _, _ in fieldChanged() }
        .onChange(of: viewModel.isWorking) { _, _ in updateInteractionState() }
        .onChange(of: interaction.dismissRequestSerial) { _, _ in requestDismiss() }
        .teamDiscardConfirmation(isPresented: $showsDiscardConfirmation) {
            showsDiscardConfirmation = false
            dismiss()
        }
    }

    private func fieldChanged() {
        saveError = nil
        updateInteractionState()
    }

    private func updateInteractionState() {
        interaction.isDirty = year != initialYear || month != initialMonth || fileURL != initialFileURL
        interaction.isWorking = viewModel.isWorking
    }

    private func requestDismiss() {
        switch interaction.dismissDecision {
        case .blocked:
            return
        case .confirmDiscard:
            showsDiscardConfirmation = true
        case .dismiss:
            dismiss()
        }
    }

    private func batchMessage(_ code: String?, _ details: [String: JSONValue]?) -> String {
        APIErrorLocalization.message(code: code, details: details)
    }

    private func batchPeriod(_ startDate: DateOnly?, _ endDate: DateOnly?) -> String? {
        guard let startDate, let endDate else { return nil }
        return String(
            format: teamLocalized("team.batchUpload.periodValue"),
            locale: AppLocalization.locale,
            startDate.rawValue,
            endDate.rawValue
        )
    }
}

private struct TeamAsyncConfirmationPanel: View {
    let title: String
    let message: String
    let confirmTitle: String
    let isDestructive: Bool
    let isWorking: Bool
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    let dismissAfterSuccess: () -> Void
    var workingChanged: ((Bool) -> Void)? = nil
    let confirm: () async -> Bool
    @State private var isSubmitting = false

    var body: some View {
        DPConfirmationPanel(
            title: title,
            message: message,
            confirmTitle: confirmTitle,
            cancelTitle: teamLocalized("team.common.cancel"),
            isDestructive: isDestructive,
            isWorking: isBusy,
            maximumHeight: maximumHeight,
            cancel: dismiss,
            confirm: submit
        )
        .onAppear { workingChanged?(isBusy) }
        .onChange(of: isWorking) { _, _ in workingChanged?(isBusy) }
        .onChange(of: isSubmitting) { _, _ in workingChanged?(isBusy) }
    }

    private var isBusy: Bool {
        isSubmitting || isWorking
    }

    private func submit() {
        guard TeamConfirmationSubmissionPolicy.canSubmit(
            isSubmitting: isSubmitting,
            isWorking: isWorking
        ) else { return }
        isSubmitting = true
        Task {
            let didSucceed = await confirm()
            isSubmitting = false
            if TeamManageModalLogic.shouldDismissConfirmation(didSucceed: didSucceed) {
                dismissAfterSuccess()
            }
        }
    }
}

nonisolated enum TeamModalDismissDecision: Equatable, Sendable {
    case dismiss
    case confirmDiscard
    case blocked
}

nonisolated struct TeamModalInteractionState: Equatable, Sendable {
    var isDirty = false
    var isWorking = false
    var dismissRequestSerial = 0

    var dismissDecision: TeamModalDismissDecision {
        if isWorking { return .blocked }
        return isDirty ? .confirmDiscard : .dismiss
    }
}

nonisolated enum TeamConfirmationSubmissionPolicy {
    static func canSubmit(isSubmitting: Bool, isWorking: Bool) -> Bool {
        !isSubmitting && !isWorking
    }
}

nonisolated enum TeamManageModalLogic {
    static let maximumDutyNameLength = 10
    static let defaultDutyTypeColor = DutyTypeColorPalette.defaultColor

    static func limitedDutyName(_ value: String) -> String {
        String(value.prefix(maximumDutyNameLength))
    }

    static func normalizedDutyName(_ value: String) -> String {
        limitedDutyName(value).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func shouldDismissConfirmation(didSucceed: Bool) -> Bool {
        didSucceed
    }

    static func hasDuplicateDutyName(
        _ name: String,
        editingID: DutyTypeID?,
        editingDefaultDuty: Bool,
        dutyTypes: [DutyTypeDTO]
    ) -> Bool {
        guard !name.isEmpty else { return false }
        return dutyTypes.contains { dutyType in
            if editingDefaultDuty, dutyType.id == nil { return false }
            if let editingID, dutyType.id == editingID { return false }
            return dutyType.name.trimmingCharacters(in: .whitespacesAndNewlines) == name
        }
    }
}

/// The form picker label used across the app: the value in the text colour with an up-down
/// chevron, rather than the system's tinted menu label.
private func teamMenuLabel(_ value: String) -> some View {
    HStack(spacing: DPSpacing.small) {
        Text(verbatim: value)
            .font(DPTypography.body)
            .foregroundStyle(DPColor.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        Spacer(minLength: 0)
        Image(systemName: "chevron.up.chevron.down")
            .font(.system(size: DPSize.iconSmall, weight: .semibold))
            .foregroundStyle(DPColor.textMuted)
            .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget, alignment: .leading)
    .dpInputChrome()
    .contentShape(Rectangle())
}
