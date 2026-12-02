import SwiftUI

enum TodoModalLayout {
    static let maximumPanelHeightRatio: CGFloat = 0.9
    static let minimumBodyHeight: CGFloat = 1

    static func bodyHeight(
        contentHeight: CGFloat,
        maximumPanelHeight: CGFloat,
        fixedChromeHeight: CGFloat
    ) -> CGFloat {
        let availableHeight = max(minimumBodyHeight, maximumPanelHeight - fixedChromeHeight)
        return min(max(contentHeight, minimumBodyHeight), availableHeight)
    }
}

enum TodoDestructiveConfirmation: Equatable, Identifiable {
    case delete
    case leaveTag

    var id: String {
        switch self {
        case .delete: "delete"
        case .leaveTag: "leaveTag"
        }
    }

    var titleKey: String {
        switch self {
        case .delete: "todo.confirm.deleteTitle"
        case .leaveTag: "todo.confirm.leaveTitle"
        }
    }

    var messageKey: String {
        switch self {
        case .delete: "todo.confirm.deleteMessage"
        case .leaveTag: "todo.confirm.leaveMessage"
        }
    }

    var actionKey: String {
        switch self {
        case .delete: "todo.action.delete"
        case .leaveTag: "todo.confirm.leaveAction"
        }
    }
}

/// The detail header's muted line (R2): `{author} · {date time} 작성`, naming the viewer's
/// own to-do as theirs.
nonisolated enum TodoDetailHeader {
    static func createdBy(_ todo: TodoDTO, timestamp: String, locale: Locale? = nil) -> String {
        let author = todo.isTagged ? todo.owner : todoLocalized("todo.detail.authorSelf", locale: locale)
        return AppLocalization.format(
            "todo.detail.createdBy",
            table: "Todo",
            arguments: [author, timestamp],
            locale: locale
        )
    }
}

/// The phone property table's horizontal budget (R3, R5). The view lays out with these
/// values, so a test can check that the participants summary fits on the narrowest phone.
nonisolated enum TodoDetailPropertyLayout {
    // Literal values: the spacing tokens are main-actor isolated.
    static let bodyInset: CGFloat = 16
    static let tableInset: CGFloat = 10
    static let columnSpacing: CGFloat = 10
    static let summaryLeadingSpacing: CGFloat = 6
    static let summaryTrailingSpacing: CGFloat = 6

    /// The width left for the participants summary beside its label, the avatar stack and the chevron.
    static func participantsSummaryWidth(
        panelWidth: CGFloat,
        labelWidth: CGFloat,
        chevronWidth: CGFloat,
        avatarCount: Int
    ) -> CGFloat {
        let valueWidth = panelWidth - 2 * (bodyInset + tableInset) - labelWidth - columnSpacing
        return valueWidth
            - TodoParticipantAvatarStack.width(count: avatarCount)
            - summaryLeadingSpacing
            - summaryTrailingSpacing
            - chevronWidth
    }
}

nonisolated enum TodoConfirmationPolicy {
    static func canBegin(isConfirming: Bool, isSaving: Bool) -> Bool {
        !isConfirming && !isSaving
    }

    static func canDismiss(isConfirming: Bool, isSaving: Bool) -> Bool {
        !isConfirming && !isSaving
    }
}

/// Web-style, content-fitting Todo detail panel presented inside `DPModalOverlay`.
struct TodoDetailModal: View {
    @ObservedObject var model: TodoViewModel
    let todo: TodoDTO
    let maximumHeight: CGFloat
    let accountID: MemberID?
    let sessionGeneration: UInt64?
    let onTodoChanged: () async -> Void
    let onDismissabilityChange: (Bool) -> Void
    let dismissRequest: Int
    let dismiss: () -> Void

    @State private var showingEdit = false
    @State private var confirmation: TodoDestructiveConfirmation?
    @State private var isConfirming = false
    @State private var dismissDetailAfterConfirmation = false
    @State private var deferredConfirmationErrorKey: String?
    @State private var isLoadingEditAttachments = false
    @State private var reportTarget: ReportTarget?
    @State private var reportCanDismiss = true
    @State private var dismissesAfterReportedBlock = false
    @State private var isChangingStatus = false
    @State private var showingParticipants = false
    @StateObject private var assigneeEditor = TodoAssigneeEditor()
    @StateObject private var gallery: AttachmentGalleryModel
    @Environment(\.dpAccountProfilePhoto) private var accountPhoto

    init(
        model: TodoViewModel,
        todo: TodoDTO,
        maximumHeight: CGFloat,
        accountID: MemberID? = nil,
        sessionGeneration: UInt64? = nil,
        onTodoChanged: @escaping () async -> Void,
        onDismissabilityChange: @escaping (Bool) -> Void = { _ in },
        dismissRequest: Int = 0,
        dismiss: @escaping () -> Void
    ) {
        self.model = model
        self.todo = todo
        self.maximumHeight = maximumHeight
        self.accountID = accountID
        self.sessionGeneration = sessionGeneration
        self.onTodoChanged = onTodoChanged
        self.onDismissabilityChange = onDismissabilityChange
        self.dismissRequest = dismissRequest
        self.dismiss = dismiss
        _gallery = StateObject(
            wrappedValue: AttachmentGalleryModel(contextType: .todo, contextId: todo.id)
        )
    }

    private var maximumPanelHeight: CGFloat {
        min(maximumHeight, 874) * TodoModalLayout.maximumPanelHeightRatio
    }

    var body: some View {
        Group {
            if showingEdit {
                TodoFormSheet(
                    titleKey: "todo.form.editTitle",
                    initialDraft: TodoDraft(todo: currentTodo),
                    friends: model.friends,
                    model: model,
                    targetTodoID: todo.id,
                    existingAttachments: model.attachmentsByTodoID[currentTodo.uuid, default: []],
                    preservedTags: currentTodo.tags,
                    preservedAssignees: currentTodo.assignees,
                    accountID: accountID,
                    sessionGeneration: sessionGeneration,
                    isSaving: model.isSaving,
                    maximumHeight: maximumHeight,
                    dismissAction: dismiss,
                    // The form gives the one routine impact for back and cancel.
                    backAction: { showingEdit = false },
                    savedDismissAction: dismiss,
                    dismissRequest: dismissRequest,
                    onBusyChange: { onDismissabilityChange(!$0) }
                ) { draft in
                    let updated = await model.update(todo: currentTodo, draft: draft)
                    if updated { await onTodoChanged() }
                    return updated
                }
            } else {
                detailContent
            }
        }
        .task(id: todo.uuid) {
            guard todo.hasAttachments, model.attachmentsByTodoID[todo.uuid] == nil else { return }
            isLoadingEditAttachments = true
            await model.loadAttachments(for: todo)
            isLoadingEditAttachments = false
        }
        .onChange(of: model.isSaving) { _, isSaving in
            onDismissabilityChange(!isSaving && !isConfirming)
        }
        .onChange(of: dismissRequest) { _, _ in
            if !showingEdit, confirmation == nil, !isConfirming, !model.isSaving {
                dismiss()
            }
        }
        .onDisappear {
            guard confirmation == nil else { return }
            onDismissabilityChange(true)
        }
        .fullScreenCover(item: $reportTarget) { target in
            DPModalOverlay(
                onDismiss: { finishReportDismissal() },
                canDismiss: reportCanDismiss
            ) { availableSize, dismissReport in
                ReportSheet(
                    target: target,
                    maximumHeight: availableSize.height,
                    onDismissabilityChange: { reportCanDismiss = $0 },
                    onBlocked: { dismissesAfterReportedBlock = true },
                    dismiss: dismissReport
                )
            }
        }
        .fullScreenCover(item: $confirmation) { requestedConfirmation in
            DPModalOverlay(
                maximumContentWidth: DPConfirmationPanel.maximumWidth,
                onDismiss: { finishConfirmationDismissal() },
                canDismiss: TodoConfirmationPolicy.canDismiss(
                    isConfirming: isConfirming,
                    isSaving: model.isSaving
                ),
                // The confirmation buttons already provide their press feedback;
                // do not add a second tick when the panel itself closes.
                dismissHaptic: nil
            ) { availableSize, confirmationDismiss in
                DPConfirmationPanel(
                    title: todoLocalized(requestedConfirmation.titleKey),
                    message: todoLocalized(requestedConfirmation.messageKey),
                    confirmTitle: todoLocalized(requestedConfirmation.actionKey),
                    cancelTitle: todoLocalized("common.cancel"),
                    isDestructive: true,
                    isWorking: isConfirming || model.isSaving,
                    maximumHeight: availableSize.height,
                    cancel: confirmationDismiss,
                    confirm: {
                        performConfirmation(
                            requestedConfirmation,
                            dismissConfirmation: confirmationDismiss
                        )
                    }
                )
            }
        }
    }

    private var detailContent: some View {
        DPModalPanel(maximumPanelHeight: maximumPanelHeight) {
            header
        } content: {
            detailBody
        } footer: {
            footer
        }
        .accessibilityIdentifier("todo.detail")
        .todoModalErrorAlert(model)
        .sheet(isPresented: $showingParticipants) {
            TodoParticipantsSheet(
                participants: participants,
                maximumHeight: maximumPanelHeight,
                dismiss: { showingParticipants = false }
            )
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(DPRadius.extraLarge)
            .presentationBackground(DPColor.backgroundCard)
        }
    }

    private func performConfirmation(
        _ requestedConfirmation: TodoDestructiveConfirmation,
        dismissConfirmation: @escaping () -> Void
    ) {
        guard confirmation == requestedConfirmation,
              TodoConfirmationPolicy.canBegin(
                  isConfirming: isConfirming,
                  isSaving: model.isSaving
              ) else { return }
        isConfirming = true
        onDismissabilityChange(false)
        Task {
            let succeeded: Bool
            switch requestedConfirmation {
            case .delete:
                succeeded = await model.delete(todo)
            case .leaveTag:
                succeeded = await model.leaveTag(todo)
            }
            isConfirming = false
            if succeeded {
                await onTodoChanged()
                dismissDetailAfterConfirmation = true
            } else {
                deferredConfirmationErrorKey = model.errorKey
                model.errorKey = nil
                onDismissabilityChange(true)
            }
            await Task.yield()
            dismissConfirmation()
        }
    }

    private func finishConfirmationDismissal() {
        confirmation = nil
        if dismissDetailAfterConfirmation {
            dismissDetailAfterConfirmation = false
            onDismissabilityChange(true)
            Task {
                await Task.yield()
                dismiss()
            }
        } else if let deferredConfirmationErrorKey {
            self.deferredConfirmationErrorKey = nil
            Task {
                await Task.yield()
                model.errorKey = deferredConfirmationErrorKey
            }
        }
    }

    private func finishReportDismissal() {
        reportTarget = nil
        reportCanDismiss = true
        guard dismissesAfterReportedBlock else { return }
        dismissesAfterReportedBlock = false
        Task {
            await Task.yield()
            dismiss()
            await model.refresh()
            await onTodoChanged()
        }
    }

    private var header: some View {
        DPModalHeader(Text(todo.title), onClose: dismiss) {
            Text(verbatim: TodoDetailHeader.createdBy(
                currentTodo,
                timestamp: TodoDisplayDate.timestamp(currentTodo.createdDate)
            ))
            .lineLimit(2)
            .font(DPTypography.caption)
            .foregroundStyle(DPColor.textMuted)
        }
    }

    private var currentTodo: TodoDTO {
        for status in TodoStatus.boardStatuses {
            if let currentTodo = model.todos(for: status).first(where: { $0.uuid == todo.uuid }) {
                return currentTodo
            }
        }
        return todo
    }

    private var currentStatus: TodoStatus {
        currentTodo.status
    }

    /// The 상태 row's value (R3): the status menu while the viewer can change it online,
    /// otherwise a read-only badge.
    @ViewBuilder
    private var statusControl: some View {
        if model.canPerformOnlineMutations {
            statusMenu
        } else {
            statusBadge
        }
    }

    private var statusMenu: some View {
        Menu {
            ForEach(TodoStatus.boardStatuses, id: \.rawValue) { destination in
                Button {
                    changeStatus(to: destination)
                } label: {
                    Label(
                        todoLocalized(destination.titleKey),
                        systemImage: destination.systemImage
                    )
                }
                .disabled(destination == currentStatus || statusChangeIsBlocked)
            }
        } label: {
            TodoDetailStatusMenuLabel(
                title: todoLocalized(currentStatus.titleKey),
                color: currentStatus.color,
                isLoading: isChangingStatus
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(todoLocalized("todo.action.status"))
        .accessibilityValue(todoLocalized(currentStatus.titleKey))
        .accessibilityIdentifier("todo.detail.status")
        .disabled(statusChangeIsBlocked)
    }

    private var statusChangeIsBlocked: Bool {
        isChangingStatus || model.isSaving || !model.canPerformOnlineMutations
    }

    private func changeStatus(to destination: TodoStatus) {
        guard !isChangingStatus,
              !model.isSaving,
              currentStatus != destination
        else { return }
        isChangingStatus = true
        Task {
            let succeeded = await model.move(currentTodo, to: destination)
            if succeeded {
                await onTodoChanged()
            }
            isChangingStatus = false
        }
    }

    private var detailBody: some View {
        VStack(alignment: .leading, spacing: DPSpacing.medium) {
            propertyTable

            if !todo.content.isEmpty {
                Text(todo.content)
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }

            // `AttachmentGallery` performs its own remote list request in its
            // task. Cached Calendar details are read-only offline, so do not
            // mount the gallery until the model is bound to an online session.
            // The gallery labels itself with the attachment count; no second heading.
            if todo.hasAttachments, model.canPerformOnlineMutations {
                AttachmentGallery(model: gallery)
            }
        }
        .padding(TodoDetailPropertyLayout.bodyInset)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Everyone involved, author first (R4). Read from the board's copy so a save shows at once.
    private var participants: [TodoParticipant] {
        TodoMemberTagAdapter.detailParticipants(of: currentTodo, accountID: accountID, accountPhoto: accountPhoto)
    }

    /// The phone's label-left property table (R3). The 상태 row holds the one status control;
    /// the footer keeps only the actions (R8).
    private var propertyTable: some View {
        Grid(alignment: .leading, horizontalSpacing: TodoDetailPropertyLayout.columnSpacing, verticalSpacing: 0) {
            propertyRow(todoLocalized("todo.field.status")) {
                statusControl
            }
            if let dueDate = currentTodo.dueDate {
                propertyDivider
                propertyRow(todoLocalized("todo.detail.due")) {
                    Text(verbatim: TodoDisplayDate.dueDate(dueDate))
                        .font(DPTypography.label)
                        .foregroundStyle(currentTodo.isOverdue ? DPColor.danger : DPColor.textPrimary)
                }
            }
            propertyDivider
            // R7: the 담당자 row expands in place into the checklist, which lists every
            // participant, so the collapsed 참여자 row steps aside while editing.
            if assigneeEditor.isEditing {
                GridRow {
                    propertyLabel(todoLocalized("todo.field.assignees"))
                        .padding(.top, DPSpacing.compact)
                        .padding(.bottom, DPSpacing.small)
                    Color.clear.frame(height: 0)
                }
                // Keeps the label column as wide as it is with the 참여자 row, so the
                // values above do not shift while editing.
                GridRow {
                    propertyLabel(todoLocalized("todo.field.tags"))
                        .frame(height: 0)
                        .hidden()
                    Color.clear.frame(height: 0)
                }
                TodoAssigneeEditorView(
                    editor: assigneeEditor,
                    participants: participants,
                    isDisabled: model.isSaving,
                    onToggle: { assigneeEditor.toggle($0, model: model) },
                    onCancel: { assigneeEditor.cancel() },
                    onDone: saveAssignees
                )
                .gridCellColumns(2)
            } else {
                propertyRow(todoLocalized("todo.field.assignees")) {
                    assigneesValue
                }
                propertyDivider
                propertyRow(todoLocalized("todo.field.tags")) {
                    participantsValue
                }
            }
        }
        .padding(.horizontal, TodoDetailPropertyLayout.tableInset)
        .padding(.vertical, DPSpacing.extraSmall)
        .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: DPRadius.large))
        .overlay(
            RoundedRectangle(cornerRadius: DPRadius.large)
                .strokeBorder(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
        )
    }

    private func propertyRow<Value: View>(
        _ title: String,
        @ViewBuilder value: () -> Value
    ) -> some View {
        GridRow(alignment: .top) {
            propertyLabel(title)
                .frame(minHeight: DPSize.minimumTouchTarget)
            value()
                .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget, alignment: .leading)
        }
    }

    private func propertyLabel(_ title: String) -> some View {
        Text(verbatim: title)
            .font(DPFont.bold(size: 12, relativeTo: .caption))
            .foregroundStyle(DPColor.textMuted)
            .lineLimit(1)
            .fixedSize()
    }

    private var propertyDivider: some View {
        Rectangle()
            .fill(DPColor.borderPrimary)
            .frame(height: DPChrome.borderWidth)
            .gridCellColumns(2)
    }

    private var statusBadge: some View {
        HStack(spacing: DPSpacing.small) {
            Circle()
                .fill(currentStatus.color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(verbatim: todoLocalized(currentStatus.titleKey))
                .font(DPTypography.label)
                .foregroundStyle(DPColor.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }

    /// The assignees with 변경, or only + 담당자 지정 when nobody is assigned (R9). Either one
    /// edits them in place (R7). Every participant can change them (R6); offline the editor
    /// opens and Done reports why it cannot save (Q6).
    @ViewBuilder
    private var assigneesValue: some View {
        let assigneeItems = TodoMemberTagAdapter.detailAssigneeItems(of: currentTodo, accountID: accountID)
        if assigneeItems.isEmpty {
            Button(action: beginAssigneeEditing) {
                Label(todoLocalized("todo.action.assign"), systemImage: "plus")
                    .font(DPFont.bold(size: 13, relativeTo: .footnote))
                    .foregroundStyle(DPColor.accent)
                    .padding(.horizontal, DPSpacing.compact)
                    .frame(minHeight: 36)
                    .background(DPColor.accentSoft, in: RoundedRectangle(cornerRadius: DPRadius.standard))
                    .overlay(
                        RoundedRectangle(cornerRadius: DPRadius.standard)
                            .strokeBorder(
                                DPColor.accentBorder,
                                style: StrokeStyle(lineWidth: DPChrome.borderWidth, dash: [4, 3])
                            )
                    )
                    .frame(minHeight: DPSize.minimumTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isSaving)
            .accessibilityIdentifier("todo.detail.assign")
        } else {
            HStack(alignment: .top, spacing: DPSpacing.small) {
                TodoModalFlowLayout(spacing: DPSpacing.small) {
                    ForEach(assigneeItems) { item in
                        HStack(spacing: 6) {
                            DPProfileAvatar(
                                memberID: item.memberID,
                                hasProfilePhoto: item.hasProfilePhoto,
                                profilePhotoVersion: item.profilePhotoVersion,
                                size: 24
                            )
                            .accessibilityHidden(true)
                            Text(verbatim: item.name)
                                .font(DPTypography.label)
                                .foregroundStyle(DPColor.textPrimary)
                                .lineLimit(1)
                        }
                        .frame(minHeight: 28)
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: beginAssigneeEditing) {
                    Text(verbatim: todoLocalized("todo.action.change"))
                        .font(DPFont.bold(size: 13, relativeTo: .footnote))
                        .foregroundStyle(DPColor.accent)
                        .padding(.horizontal, DPSpacing.small)
                        .frame(minWidth: DPSize.minimumTouchTarget, minHeight: DPSize.minimumTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.isSaving)
                .accessibilityIdentifier("todo.detail.changeAssignees")
            }
        }
    }

    /// One button: the avatar stack, the summary and a chevron open the participants sheet (R5).
    /// The gaps follow `TodoDetailPropertyLayout`, so "Me and 4 others" fits on a 375pt phone.
    private var participantsValue: some View {
        let summary = TodoParticipantSummary.text(for: participants)
        return Button(action: openParticipants) {
            HStack(spacing: 0) {
                TodoParticipantAvatarStack(participants: participants)
                Text(verbatim: summary)
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, TodoDetailPropertyLayout.summaryLeadingSpacing)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DPColor.textMuted)
                    .padding(.leading, TodoDetailPropertyLayout.summaryTrailingSpacing)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: DPSize.minimumTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: todoLocalized("todo.field.tags")))
        .accessibilityValue(Text(verbatim: summary))
        .accessibilityIdentifier("todo.detail.participants")
    }

    /// Entering edit mode changes no value and opens nothing, so it is silent.
    private func beginAssigneeEditing() {
        guard !model.isSaving else { return }
        assigneeEditor.begin(todo: currentTodo)
    }

    private func saveAssignees() {
        Task {
            let outcome = await assigneeEditor.save(todo: currentTodo, participants: participants, model: model)
            if outcome == .saved {
                await onTodoChanged()
            }
        }
    }

    private func openParticipants() {
        model.emitHaptic(.routine)
        showingParticipants = true
    }

    private var footer: some View {
        secondaryActions
            .padding(DPSpacing.compact)
    }

    private var secondaryActions: some View {
        HStack(spacing: DPSpacing.small) {
            if currentTodo.isTagged {
                TodoModalLeaveAction(
                    title: todoLocalized("todo.action.leaveTag"),
                    systemImage: "xmark",
                    action: { confirmation = .leaveTag }
                )
                .accessibilityIdentifier("todo.detail.leaveTag")
                .disabled(statusChangeIsBlocked)

                reportMenu
            } else {
                TodoModalBorderedAction(
                    title: todoLocalized("common.edit"),
                    systemImage: "pencil",
                    isLoading: isLoadingEditAttachments,
                    action: {
                        // The form owns the assignees from here; an unsaved edit is discarded.
                        assigneeEditor.cancel()
                        showingEdit = true
                    }
                )
                .disabled(
                    statusChangeIsBlocked
                        || (currentTodo.hasAttachments && model.attachmentsByTodoID[currentTodo.uuid] == nil)
                )

                TodoModalDestructiveAction(
                    title: todoLocalized("todo.action.delete"),
                    systemImage: "trash",
                    action: { confirmation = .delete }
                )
                .disabled(statusChangeIsBlocked)
            }
        }
    }

    /// Reporting remains available for tagged Todos, while tag removal stays a
    /// primary footer action instead of being hidden behind this menu.
    private var reportMenu: some View {
        Menu {
            Button(role: .destructive) {
                withoutPresentationAnimation {
                    reportTarget = ReportTarget(
                        type: .todo,
                        targetID: currentTodo.id,
                        name: currentTodo.title
                    )
                }
            } label: {
                Label {
                    Text(todoLocalized("todo.action.report"))
                } icon: {
                    DPReportBeaconIcon()
                }
            }
            .accessibilityIdentifier("todo.detail.report")
        } label: {
            // Outlined like the "Remove my tag" action beside it, so the pair reads as one row.
            Image(systemName: "ellipsis")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DPColor.textSecondary)
                .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                .background(
                    RoundedRectangle(cornerRadius: DPRadius.standard)
                        .fill(DPColor.backgroundPrimary)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DPRadius.standard)
                        .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
                )
                .contentShape(Rectangle())
        }
        .accessibilityLabel(todoLocalized("todo.action.more"))
        .accessibilityIdentifier("todo.detail.menu")
        .disabled(statusChangeIsBlocked)
    }

}

/// The 상태 row's menu button: the status dot, its label and a chevron in a bordered field.
/// While a change is pending the dot gives way to a spinner.
private struct TodoDetailStatusMenuLabel: View {
    @Environment(\.isEnabled) private var isEnabled

    let title: String
    let color: Color
    let isLoading: Bool

    var body: some View {
        HStack(spacing: DPSpacing.small) {
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
            Text(verbatim: title)
                .font(DPTypography.label)
                .foregroundStyle(DPColor.textPrimary)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DPColor.textMuted)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, DPSpacing.compact)
        .frame(minHeight: 36)
        .background(DPColor.backgroundCard, in: RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay(
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .strokeBorder(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
        )
        .frame(minHeight: DPSize.minimumTouchTarget)
        .contentShape(Rectangle())
        .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
    }
}

/// Edit is the neutral half of the Edit/Delete pair, outlined exactly like the D-Day detail's
/// Edit. The style emits the routine press feedback, so the action adds none.
private struct TodoModalBorderedAction: View {
    let title: String
    let systemImage: String
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isLoading {
                    HStack(spacing: DPSpacing.extraSmall) {
                        ProgressView()
                            .controlSize(.small)
                        Text(title)
                    }
                } else {
                    TodoModalActionContent(title: title, systemImage: systemImage)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(DPOutlineButtonStyle())
    }
}

/// Delete and untag only open a confirmation, so they are outlined like the D-Day detail's
/// Delete; the red fill belongs to that confirmation's final action. The style emits the
/// `.warning` press feedback, so the action adds none.
private struct TodoModalDestructiveAction: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            TodoModalActionContent(title: title, systemImage: systemImage)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(DPDestructiveOutlineButtonStyle())
    }
}

/// Leaving a shared to-do reads as a warning at rest (R8): danger text on the danger tint.
/// It only opens a confirmation, and the style emits the `.warning` press feedback.
private struct TodoModalLeaveAction: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(DPFont.bold(size: 16, relativeTo: .body))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(DPDestructiveOutlineButtonStyle(isTinted: true))
    }
}

/// The icon and title shared by Edit and Delete. Each symbol gets the same fixed box, so a
/// taller glyph such as the trash can cannot push its title off the neighbouring baseline.
private struct TodoModalActionContent: View {
    static let iconSize: CGFloat = 20

    let title: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .regular))
                .frame(width: TodoModalActionContent.iconSize, height: TodoModalActionContent.iconSize)
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

private struct TodoModalFlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        layout(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let result = layout(proposal: proposal, subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                proposal: .unspecified
            )
        }
    }

    private func layout(
        proposal: ProposedViewSize,
        subviews: Subviews
    ) -> (size: CGSize, points: [CGPoint]) {
        let availableWidth = proposal.width ?? .infinity
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > availableWidth {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }

        return (
            CGSize(width: min(usedWidth, availableWidth), height: y + lineHeight),
            points
        )
    }
}

private struct TodoModalErrorAlertModifier: ViewModifier {
    @ObservedObject var model: TodoViewModel

    func body(content: Content) -> some View {
        content.alert(
            todoLocalized("todo.error.title"),
            isPresented: Binding(
                get: { model.errorKey != nil },
                set: { if !$0 { model.errorKey = nil } }
            )
        ) {
            Button(todoLocalized("common.ok"), role: .cancel) {
                model.errorKey = nil
            }
        } message: {
            if let errorKey = model.errorKey {
                Text(todoLocalized(errorKey))
            }
        }
    }
}

private extension View {
    func todoModalErrorAlert(_ model: TodoViewModel) -> some View {
        modifier(TodoModalErrorAlertModifier(model: model))
    }
}
