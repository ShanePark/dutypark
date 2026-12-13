import SwiftUI

nonisolated func todoLocalized(_ key: String, locale: Locale? = nil) -> String {
    AppLocalization.string(key, table: "Todo", locale: locale)
}

enum TodoBoardLayout {
    static let mobileColumnWidthRatio: CGFloat = 0.62
    static let boardPadding: CGFloat = 8
    static let columnGap: CGFloat = 10
    static let columnRadius: CGFloat = 12
    static let cardRadius: CGFloat = 14
    /// Shared with the press progress ring so the gauge empties exactly when the
    /// card lifts instead of counting down its own copy of the threshold.
    static let dragLongPressDuration: TimeInterval = DPDragActivation.pressDuration
    static let dragLongPressMaximumDistance: CGFloat = DPDragActivation.maximumPressMovement
    static let dragCollisionHysteresis: CGFloat = 2
    static let dragPushAnimationDuration = 0.1
    static let dragAutoScrollDuration: TimeInterval = 0.3
    static let dragAutoScrollInterval = Duration.milliseconds(300)
    /// One dash for the drop target and the add card, matching the web's 2px dashed outline.
    static let dashedBorder = StrokeStyle(lineWidth: 2, dash: [7, 5])

    /// The web draws the add card in `--dp-accent-border`, which is the accent at about half
    /// strength in light mode and the full accent in dark mode.
    static func addCardBorderOpacity(for colorScheme: ColorScheme) -> Double {
        colorScheme == .dark ? 1 : 0.5
    }

    static func mobileColumnWidth(in containerWidth: CGFloat) -> CGFloat {
        containerWidth * mobileColumnWidthRatio
    }

    /// Mirrors the responsive web board: the edge columns snap to the viewport
    /// edges while the middle column remains centered.
    static func scrollAnchor(for status: TodoStatus) -> UnitPoint {
        switch status {
        case .todo:
            .leading
        case .inProgress:
            .center
        case .done:
            .trailing
        case .unknown:
            .center
        }
    }
}

nonisolated struct TodoCompletedCleanupSelection: Equatable, Identifiable, Sendable {
    let todoIDs: [TodoID]
    let ownedCount: Int
    let taggedCount: Int

    var id: String {
        todoIDs.map(\.uuidString).joined(separator: ",")
    }
}

nonisolated enum TodoCompletedCleanupPolicy {
    static func selection(from todos: [TodoDTO]) -> TodoCompletedCleanupSelection? {
        guard !todos.isEmpty else { return nil }
        return TodoCompletedCleanupSelection(
            todoIDs: todos.map(\.uuid),
            ownedCount: todos.count(where: { !$0.isTagged }),
            taggedCount: todos.count(where: \.isTagged)
        )
    }
}

nonisolated enum TodoFormDismissalAction: Equatable, Sendable {
    case dismiss
    case confirmDiscard
    case ignore
}

nonisolated enum TodoFormSubmissionPolicy {
    static func canBegin(isSubmitting: Bool, canSave: Bool, isBusy: Bool) -> Bool {
        !isSubmitting && canSave && !isBusy
    }
}

enum TodoFormDismissalPolicy {
    static func isDirty(
        initialDraft: TodoDraft,
        draft: TodoDraft,
        initialAttachmentIDs: [AttachmentID],
        attachmentIDs: [AttachmentID],
        hasAttachmentSession: Bool
    ) -> Bool {
        var comparableInitialDraft = initialDraft
        var comparableDraft = draft
        if !comparableInitialDraft.hasDueDate {
            comparableInitialDraft.dueDate = .distantPast
        }
        if !comparableDraft.hasDueDate {
            comparableDraft.dueDate = .distantPast
        }

        return comparableDraft != comparableInitialDraft
            || initialAttachmentIDs != attachmentIDs
            || hasAttachmentSession
    }

    static func action(isDirty: Bool, isBusy: Bool) -> TodoFormDismissalAction {
        guard !isBusy else { return .ignore }
        return isDirty ? .confirmDiscard : .dismiss
    }
}

nonisolated enum TodoFormStatusSelectionPolicy {
    static func isVisible(targetTodoID: String?) -> Bool {
        targetTodoID == nil
    }
}

/// Persists attachment sessions whose discard request may outlive the Todo
/// form. Session IDs are account-scoped so a later login can retry only its
/// own cleanup work. These IDs do not contain attachment contents or tokens.
@MainActor
final class TodoAttachmentDiscardStore {
    static let shared = TodoAttachmentDiscardStore()

    private let defaults: UserDefaults
    private let keyPrefix = "dp-todo-attachment-discard."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func enqueue(accountID: MemberID, sessionID: UUID) {
        guard accountID > 0 else { return }
        var values = values(for: accountID)
        let rawValue = sessionID.uuidString
        guard !values.contains(rawValue) else { return }
        values.append(rawValue)
        defaults.set(values, forKey: key(for: accountID))
    }

    func pendingSessionIDs(accountID: MemberID) -> [UUID] {
        guard accountID > 0 else { return [] }
        return values(for: accountID).compactMap(UUID.init(uuidString:))
    }

    func remove(accountID: MemberID, sessionID: UUID) {
        guard accountID > 0 else { return }
        let remaining = values(for: accountID).filter { $0 != sessionID.uuidString }
        if remaining.isEmpty {
            defaults.removeObject(forKey: key(for: accountID))
        } else {
            defaults.set(remaining, forKey: key(for: accountID))
        }
    }

    func purge(accountID: MemberID) {
        guard accountID > 0 else { return }
        defaults.removeObject(forKey: key(for: accountID))
    }

    func purgeAll() {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(keyPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    private func values(for accountID: MemberID) -> [String] {
        defaults.array(forKey: key(for: accountID)) as? [String] ?? []
    }

    private func key(for accountID: MemberID) -> String {
        keyPrefix + String(accountID)
    }
}

/// Finishes cleanup for an attachment session after a Todo form has left the
/// hierarchy. A form is allowed to disappear immediately, but its temporary
/// server session is persisted until a discard succeeds. The coordinator is
/// shared by the authenticated session rather than owned by the form or a
/// particular view model, so retry state survives SwiftUI teardown.
@MainActor
final class TodoAttachmentDiscardCoordinator {
    /// The cleanup coordinator is session-scoped rather than view-scoped. A
    /// Todo board and Calendar detail can both present attachment forms, and
    /// authentication transitions must be able to cancel their in-flight
    /// requests before replacing credentials.
    static let shared = TodoAttachmentDiscardCoordinator()

    /// Mirrors the app outbox's five-second exponential retry cadence while
    /// keeping this cleanup bounded to a short retry window.
    static let defaultRetryDelays: [Duration] = [
        .seconds(5),
        .seconds(10),
        .seconds(20)
    ]

    typealias Sleep = @Sendable (Duration) async throws -> Void
    typealias PersistedDiscard = @Sendable (MemberID, UUID) async -> Bool

    private struct PendingKey: Hashable {
        let accountID: MemberID
        let sessionGeneration: UInt64
        let sessionID: UUID
    }

    private struct PendingOperation {
        let accountID: MemberID
        let sessionID: UUID
        let discard: @MainActor @Sendable () async -> Bool
    }

    private let store: TodoAttachmentDiscardStore
    private let retryDelays: [Duration]
    private let sleep: Sleep
    private let persistedDiscard: PersistedDiscard
    private var pendingOperations: [PendingKey: PendingOperation] = [:]
    private var tasks: [PendingKey: Task<Void, Never>] = [:]
    private var activeSession: AuthenticationSessionContext?

    init(
        store: TodoAttachmentDiscardStore = .shared,
        retryDelays: [Duration] = TodoAttachmentDiscardCoordinator.defaultRetryDelays,
        sleep: @escaping Sleep = { duration in
            try await Task.sleep(for: duration)
        },
        persistedDiscard: @escaping PersistedDiscard = { _, sessionID in
            do {
                try await AttachmentClient().discardSession(sessionID)
                return true
            } catch {
                return false
            }
        }
    ) {
        self.store = store
        self.retryDelays = retryDelays
        self.sleep = sleep
        self.persistedDiscard = persistedDiscard
    }

    /// Sessions that still need a successful discard for the authenticated
    /// account. The account argument is mandatory to avoid cross-account work.
    func pendingSessionIDs(accountID: MemberID) -> Set<UUID> {
        guard accountID > 0 else { return [] }
        let stored = store.pendingSessionIDs(accountID: accountID)
        let inMemory = pendingOperations.keys
            .filter { $0.accountID == accountID }
            .map(\.sessionID)
        return Set(stored + inMemory)
    }

    /// Changes the account boundary and stops old-account retry tasks without
    /// deleting their persisted records. They can be retried after that exact
    /// account authenticates again.
    func activate(accountID: MemberID, sessionGeneration: UInt64) {
        guard accountID > 0 else { return }
        let session = AuthenticationSessionContext(
            memberID: accountID,
            generation: sessionGeneration
        )
        // SessionStore is the authority that crosses authentication
        // boundaries. It calls `cancelAll()` before activating a new context.
        // Refuse a different context here so a stale Todo view cannot move the
        // coordinator back to an old account (or revive an old generation)
        // after logout or account switch.
        guard activeSession == nil || activeSession == session else { return }
        activeSession = session
    }

    /// Cancels only in-memory work for an account. Its durable pending IDs are
    /// intentionally retained for same-account recovery after re-login.
    func cancel(accountID: MemberID) {
        guard accountID > 0 else { return }
        for key in Array(tasks.keys) where key.accountID == accountID {
            tasks[key]?.cancel()
            tasks[key] = nil
        }
        // Do not retain a model-backed closure after the credentials it would
        // use have been invalidated. The durable session ID is rehydrated with
        // a fresh API client when this exact account authenticates again.
        for key in Array(pendingOperations.keys) where key.accountID == accountID {
            pendingOperations[key] = nil
        }
        if activeSession?.memberID == accountID {
            activeSession = nil
        }
    }

    /// Cancels in-flight model-backed requests at an authentication boundary
    /// while retaining the durable IDs for a same-account retry. The task
    /// cancellation is deliberately separate from store purging: logout and
    /// account switching must preserve cleanup work, while account deletion
    /// decides when to purge it explicitly.
    func cancelAll() {
        for task in tasks.values {
            task.cancel()
        }
        tasks.removeAll()
        pendingOperations.removeAll()
        activeSession = nil
    }

    /// Schedules at most one discard task for a session. Calling this from
    /// multiple disappearance callbacks is therefore harmless.
    func schedule(
        model: AttachmentPickerModel,
        accountID: MemberID,
        sessionGeneration: UInt64
    ) {
        guard accountID > 0,
              let activeSession,
              activeSession == AuthenticationSessionContext(
                memberID: accountID,
                generation: sessionGeneration
              ),
              let sessionID = model.attachmentSessionId
        else { return }
        let key = PendingKey(
            accountID: accountID,
            sessionGeneration: sessionGeneration,
            sessionID: sessionID
        )
        store.enqueue(accountID: accountID, sessionID: sessionID)
        let discard: @MainActor @Sendable () async -> Bool = { @MainActor [model] in
            await model.discard()
        }
        pendingOperations[key] = PendingOperation(
            accountID: accountID,
            sessionID: sessionID,
            discard: discard
        )
        guard tasks[key] == nil else { return }
        start(key: key)
    }

    /// Rehydrates pending IDs for this authenticated account and starts their
    /// cleanup through a fresh API client. IDs for every other account remain
    /// untouched and cannot be sent with the current account's credentials.
    func retryPending(accountID: MemberID, sessionGeneration: UInt64) {
        guard accountID > 0,
              activeSession == AuthenticationSessionContext(
                memberID: accountID,
                generation: sessionGeneration
              )
        else { return }
        for sessionID in store.pendingSessionIDs(accountID: accountID) {
            let key = PendingKey(
                accountID: accountID,
                sessionGeneration: sessionGeneration,
                sessionID: sessionID
            )
            guard pendingOperations[key] == nil else { continue }
            let persistedDiscard = self.persistedDiscard
            let discard: @MainActor @Sendable () async -> Bool = {
                await persistedDiscard(accountID, sessionID)
            }
            pendingOperations[key] = PendingOperation(
                accountID: accountID,
                sessionID: sessionID,
                discard: discard
            )
        }
        for key in Array(pendingOperations.keys)
            where key.accountID == accountID && tasks[key] == nil {
            start(key: key)
        }
    }

    private func start(key: PendingKey) {
        guard let operation = pendingOperations[key] else { return }
        let discard = operation.discard
        let store = self.store
        let retryDelays = self.retryDelays
        let sleep = self.sleep
        let isActive: @MainActor @Sendable () -> Bool = { [weak self] in
            guard let self else { return false }
            return self.activeSession == AuthenticationSessionContext(
                memberID: key.accountID,
                generation: key.sessionGeneration
            ) && self.tasks[key] != nil
        }

        tasks[key] = Task { @MainActor [weak self] in
            var discarded = false
            for attempt in 0...retryDelays.count {
                guard !Task.isCancelled, isActive() else { break }
                let succeeded = await discard()
                guard !Task.isCancelled, isActive() else { break }
                if succeeded {
                    discarded = true
                    break
                }

                guard attempt < retryDelays.count else { break }
                do {
                    try await sleep(retryDelays[attempt])
                } catch {
                    break
                }
            }

            if discarded {
                store.remove(accountID: key.accountID, sessionID: key.sessionID)
            }
            guard let self else { return }
            self.tasks[key] = nil
            if discarded {
                self.pendingOperations.removeValue(forKey: key)
            }
        }
    }
}

/// The single Todo creation presentation shared by the Todo board and Calendar quick-add.
struct TodoCreateModal: View {
    @ObservedObject var model: TodoViewModel
    let initialStatus: TodoStatus
    let friends: [FriendDTO]
    let accountID: MemberID?
    let sessionGeneration: UInt64?
    let availability: SessionAvailability?
    let refreshBoardAfterCreate: Bool
    let onCreated: () async -> Void
    let onDismiss: () -> Void

    @State private var dismissRequest = 0
    @State private var isFormBusy = false

    var body: some View {
        DPModalOverlay(
            onDismiss: onDismiss,
            canDismiss: !isFormBusy && !model.isSaving,
            onDismissRequest: { _ in dismissRequest += 1 }
        ) { availableSize, dismiss in
            TodoFormSheet(
                titleKey: "todo.form.createTitle",
                initialDraft: TodoDraft(status: initialStatus),
                friends: friends,
                model: model,
                targetTodoID: nil,
                existingAttachments: [],
                accountID: accountID,
                sessionGeneration: sessionGeneration,
                isSaving: model.isSaving,
                maximumHeight: availableSize.height,
                dismissAction: dismiss,
                savedDismissAction: dismiss,
                dismissRequest: dismissRequest,
                onBusyChange: { isFormBusy = $0 }
            ) { draft in
                let created = await model.create(
                    draft: draft,
                    accountID: accountID,
                    availability: availability,
                    sessionGeneration: sessionGeneration,
                    refreshBoard: refreshBoardAfterCreate
                )
                if created { await onCreated() }
                return created
            }
        }
    }
}

struct TodoView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    let initialTodoID: TodoID?
    let onTodoChanged: () async -> Void
    let onInitialTodoOpened: () -> Void

    @StateObject private var model: TodoViewModel
    @State private var selectedTodo: TodoDTO?
    @State private var showingDetail = false
    @State private var showingCreate = false
    @State private var completedCleanupConfirmation: TodoCompletedCleanupSelection?
    @State private var isCleaningUpCompleted = false
    @State private var completedCleanupResult: TodoCompletedCleanupResponse?
    @State private var detailCanDismiss = true
    @State private var detailDismissRequest = 0
    @State private var visibleStatus: TodoStatus?
    @State private var draggedTodoID: TodoID?
    @State private var pressedTodoID: TodoID?
    @State private var dragTargetStatus: TodoStatus?
    @State private var dragTargetTodoID: TodoID?
    @State private var dragInsertAfter = false
    @State private var dragLocation: CGPoint?
    @State private var dragPreviewSize: CGSize?
    @State private var dragGrabOffset: CGSize?
    @State private var pendingDropPlacement: TodoDragPlacement?
    @State private var lastAutoScrolledStatus: TodoStatus?
    @State private var dragAutoScrollTask: Task<Void, Never>?
    @State private var dragAutoScrollGeneration = 0
    @State private var cardDropTargets: [TodoCardDropTarget] = []
    @State private var columnDropTargets: [TodoColumnDropTarget] = []
    @State private var statusDropTargets: [TodoStatusDropTarget] = []

    init(
        initialTodoID: TodoID? = nil,
        repository: any TodoRepository = TodoAPIRepository(),
        onTodoChanged: @escaping () async -> Void = {},
        onInitialTodoOpened: @escaping () -> Void = {}
    ) {
        self.initialTodoID = initialTodoID
        self.onTodoChanged = onTodoChanged
        self.onInitialTodoOpened = onInitialTodoOpened
        _model = StateObject(wrappedValue: TodoViewModel(repository: repository))
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.isShowingCachedData || model.pendingOperationCount > 0 {
                todoAvailabilityBanner
            }
            statusSelector
                .padding(.horizontal, TodoBoardLayout.boardPadding)
                .padding(.bottom, DPSpacing.compact)

            content
        }
        .background(DPColor.backgroundSecondary)
        .coordinateSpace(name: TodoDragCoordinateSpace.name)
        .onPreferenceChange(TodoCardDropTargetPreferenceKey.self) { cardDropTargets = $0 }
        .onPreferenceChange(TodoColumnDropTargetPreferenceKey.self) { columnDropTargets = $0 }
        .onPreferenceChange(TodoStatusDropTargetPreferenceKey.self) { statusDropTargets = $0 }
        .dpDragFeedback(dragID: draggedTodoID)
        .dpDragRetargetFeedback(target: retargetDropSlot)
        .overlay {
            if let draggedTodoID,
               let dragLocation,
               let dragPreviewSize,
               let dragGrabOffset,
               let todo = draggedTodo(withID: draggedTodoID) {
                TodoDragPreview(
                    todo: todo,
                    status: todo.status,
                    accountID: authenticatedAccountID,
                    size: dragPreviewSize
                )
                    .position(
                        x: dragLocation.x - dragGrabOffset.width,
                        y: dragLocation.y - dragGrabOffset.height
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
#if DEBUG
                    .environment(\.todoCardGestureObserver, nil)
#endif
            }
        }
        .task(id: initialTodoID) {
            if model.board == nil {
                await model.load(
                    accountID: authenticatedAccountID,
                    availability: session.availability,
                    sessionGeneration: authenticatedSessionGeneration
                )
            } else {
                await model.refresh(
                    accountID: authenticatedAccountID,
                    availability: session.availability,
                    sessionGeneration: authenticatedSessionGeneration
                )
            }
            visibleStatus = model.selectedStatus
            openInitialTodoIfPresent()
        }
        .onChange(of: visibleStatus) { _, status in
            if let status, status != model.selectedStatus {
                model.selectedStatus = status
            }
        }
        .onChange(of: session.availability) { _, availability in
            Task {
                if availability == .online || model.board == nil {
                    await model.refresh(
                        accountID: authenticatedAccountID,
                        availability: availability,
                        sessionGeneration: authenticatedSessionGeneration
                    )
                } else {
                    await model.load(
                        accountID: authenticatedAccountID,
                        availability: availability,
                        sessionGeneration: authenticatedSessionGeneration
                    )
                }
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: Notification.Name("offlineSyncDidComplete")
            )
        ) { notification in
            guard offlineSyncAccountID(from: notification) == authenticatedAccountID else { return }
            Task {
                await model.handleOfflineSyncCompleted(accountID: authenticatedAccountID)
            }
        }
        .onChange(of: scenePhase) { previous, _ in
            guard previous == .active else { return }
            pressedTodoID = nil
            clearInteractiveDrag()
        }
        .onDisappear {
            model.cancelRecovery()
        }
        .fullScreenCover(isPresented: $showingCreate) {
            TodoCreateModal(
                model: model,
                initialStatus: model.selectedStatus,
                friends: model.friends,
                accountID: authenticatedAccountID,
                sessionGeneration: authenticatedSessionGeneration,
                availability: session.availability,
                refreshBoardAfterCreate: true,
                onCreated: onTodoChanged,
                onDismiss: { showingCreate = false }
            )
        }
        .fullScreenCover(isPresented: $showingDetail) {
            if let selectedTodo {
                DPModalOverlay(
                    onDismiss: { showingDetail = false },
                    canDismiss: detailCanDismiss && !model.isSaving,
                    onDismissRequest: { _ in detailDismissRequest += 1 }
                ) { availableSize, dismiss in
                    TodoDetailModal(
                        model: model,
                        todo: selectedTodo,
                        maximumHeight: availableSize.height,
                        accountID: authenticatedAccountID,
                        sessionGeneration: authenticatedSessionGeneration,
                        onTodoChanged: onTodoChanged,
                        onDismissabilityChange: { detailCanDismiss = $0 },
                        dismissRequest: detailDismissRequest,
                        dismiss: dismiss
                    )
                }
            }
        }
        .todoErrorAlert(model)
        .dpConfirmation(
            item: $completedCleanupConfirmation,
            copy: { _ in
                DPConfirmationCopy(
                    title: todoLocalized("todo.confirm.clearCompletedTitle"),
                    message: todoLocalized("todo.confirm.clearCompletedMessage"),
                    confirmTitle: todoLocalized("todo.confirm.clearCompletedAction"),
                    cancelTitle: todoLocalized("common.cancel"),
                    isDestructive: true
                )
            },
            isWorking: isCleaningUpCompleted,
            canDismiss: !isCleaningUpCompleted,
            confirm: { selection, dismiss in
                clearCompleted(selection, dismiss: dismiss)
            }
        )
        .alert(
            todoLocalized("todo.success.clearCompletedTitle"),
            isPresented: Binding(
                get: { completedCleanupResult != nil },
                set: { if !$0 { completedCleanupResult = nil } }
            )
        ) {
            Button(todoLocalized("common.ok"), role: .cancel) {
                completedCleanupResult = nil
            }
        }
    }

    private var authenticatedAccountID: MemberID? {
        guard case .authenticated(let member) = session.state else { return nil }
        return member.id
    }

    private var authenticatedSessionGeneration: UInt64? {
        session.authenticationSessionGenerationForCurrentAccount
    }

    private var todoAvailabilityBanner: some View {
        HStack(spacing: DPSpacing.small) {
            Image(systemName: model.isShowingCachedData ? "wifi.slash" : "arrow.triangle.2.circlepath")
            VStack(alignment: .leading, spacing: 1) {
                if model.isShowingCachedData {
                    Text(todoLocalized("todo.offline.cached"))
                }
                if model.pendingOperationCount > 0 {
                    Text(
                        todoLocalized("todo.offline.pending")
                            .replacingOccurrences(
                                of: "%d",
                                with: String(model.pendingOperationCount)
                            )
                    )
                }
            }
            .font(DPFont.bold(size: 12, relativeTo: .caption))
            Spacer(minLength: 0)
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, TodoBoardLayout.boardPadding)
        .padding(.vertical, 6)
        .background(.orange.opacity(0.12))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("todo.offline.status")
    }

    private func offlineSyncAccountID(from notification: Notification) -> MemberID? {
        if let accountID = notification.object as? MemberID { return accountID }
        if let accountID = notification.object as? NSNumber { return accountID.int64Value }
        if let accountID = notification.userInfo?["accountID"] as? MemberID { return accountID }
        if let accountID = notification.userInfo?["accountID"] as? NSNumber { return accountID.int64Value }
        return nil
    }

    private func openInitialTodoIfPresent() {
        guard let initialTodoID else { return }
        if let todo = model.open(todoID: initialTodoID) {
            selectedTodo = todo
            withoutPresentationAnimation { showingDetail = true }
        }
        onInitialTodoOpened()
    }

    private func draggedTodo(withID id: TodoID) -> TodoDTO? {
        TodoStatus.boardStatuses
            .lazy
            .flatMap { model.todos(for: $0) }
            .first { $0.uuid == id }
    }

    private func handleDrop(
        todoID: TodoID,
        destinationStatus: TodoStatus,
        targetTodoID: TodoID? = nil,
        insertAfter: Bool = false,
        visualPlacement: TodoDragPlacement? = nil
    ) {
        clearInteractiveDrag()
        pendingDropPlacement = visualPlacement
        Task {
            let succeeded = await model.drop(
                todoID: todoID,
                into: destinationStatus,
                relativeTo: targetTodoID,
                insertAfter: insertAfter
            )
            pendingDropPlacement = nil
            if succeeded {
                await onTodoChanged()
            }
        }
    }

    /// VoiceOver status actions use the regular status-mutation result boundary
    /// so a completed move gets the same success feedback as the detail footer.
    /// Reordering by drag/drop remains on `model.drop`, whose drag feedback is
    /// intentionally emitted at lift/retarget time instead.
    private func changeStatus(_ todo: TodoDTO, to destination: TodoStatus) {
        guard model.canPerformOnlineMutations, !model.isSaving else { return }
        Task { @MainActor in
            guard model.canPerformOnlineMutations, !model.isSaving else { return }
            let succeeded = await model.move(todo, to: destination)
            if succeeded { await onTodoChanged() }
        }
    }

    private func updateInteractiveDrag(
        todo: TodoDTO,
        location: CGPoint,
        viewport: CGRect,
        scrollTo: @escaping (TodoStatus) -> Void
    ) {
        guard scenePhase == .active, !model.isSaving else { return }

        let nextAutoScrollStatus = TodoDragAutoScrollPolicy.nextStatus(
            location: location,
            viewport: viewport,
            visibleStatus: visibleStatus ?? model.selectedStatus,
            lastAutoScrolledStatus: lastAutoScrolledStatus
        )
        if let status = nextAutoScrollStatus {
            lastAutoScrolledStatus = status
            // Keep the selector and scroll-position binding in lockstep before
            // the animated scroll has delivered its next preference frame.
            model.selectedStatus = status
            visibleStatus = status
            scrollTo(status)
        } else if !TodoDragAutoScrollPolicy.isInsideActivationEdge(
            location: location,
            viewport: viewport
        ) {
            cancelDragAutoScroll()
            lastAutoScrolledStatus = nil
        }

        var previewSize = dragPreviewSize
        var grabOffset = dragGrabOffset
        if draggedTodoID != todo.uuid {
            draggedTodoID = todo.uuid
            if let frame = cardDropTargets.last(where: { $0.todoID == todo.uuid })?.frame {
                previewSize = frame.size
                grabOffset = CGSize(
                    width: location.x - frame.midX,
                    height: location.y - frame.midY
                )
                dragPreviewSize = previewSize
                dragGrabOffset = grabOffset
            }
        }
        dragLocation = location
        if nextAutoScrollStatus != nil {
            startDragAutoScroll(
                todo: todo,
                viewport: viewport,
                scrollTo: scrollTo
            )
        }
        let movingFrame = previewSize.flatMap { size in
            grabOffset.map { offset in
                CGRect(
                    x: location.x - offset.width - (size.width / 2),
                    y: location.y - offset.height - (size.height / 2),
                    width: size.width,
                    height: size.height
                )
            }
        }
        let previousTarget = dragTargetStatus.map {
            TodoResolvedDropTarget(
                status: $0,
                todoID: dragTargetTodoID,
                insertAfter: dragInsertAfter
            )
        }
        let target = TodoDragTargetResolver.resolve(
            location: location,
            draggedTodoID: todo.uuid,
            // These preferences move with the ScrollView. Keeping a snapshot
            // from lift time would resolve against stale coordinates after an
            // automatic column scroll and prevent Y-axis reordering there.
            cards: cardDropTargets,
            columns: columnDropTargets,
            statuses: statusDropTargets,
            movingFrame: movingFrame,
            previousTarget: previousTarget
        )
        withAnimation(.snappy(duration: TodoBoardLayout.dragPushAnimationDuration, extraBounce: 0)) {
            dragTargetStatus = target?.status
            dragTargetTodoID = target?.todoID
            dragInsertAfter = target?.insertAfter ?? false
        }
    }

    private func startDragAutoScroll(
        todo: TodoDTO,
        viewport: CGRect,
        scrollTo: @escaping (TodoStatus) -> Void
    ) {
        guard dragAutoScrollTask == nil else { return }
        dragAutoScrollGeneration += 1
        let generation = dragAutoScrollGeneration

        // A long-press drag may not emit another gesture sample while the finger
        // stays at the edge. Keep advancing at the same cadence as the scroll
        // animation so a single hold can cross more than one column.
        dragAutoScrollTask = Task { @MainActor in
            while !Task.isCancelled,
                  draggedTodoID == todo.uuid,
                  dragAutoScrollGeneration == generation {
                try? await Task.sleep(for: TodoBoardLayout.dragAutoScrollInterval)
                guard !Task.isCancelled,
                      draggedTodoID == todo.uuid,
                      dragAutoScrollGeneration == generation,
                      let location = dragLocation else {
                    break
                }
                let canAdvance = TodoDragAutoScrollPolicy.nextStatus(
                    location: location,
                    viewport: viewport,
                    visibleStatus: visibleStatus ?? model.selectedStatus,
                    lastAutoScrolledStatus: nil
                ) != nil

                lastAutoScrolledStatus = nil
                // Re-run target resolution after every animation, including the
                // final boundary tick, so lifting immediately after a scroll
                // still commits the column now under the finger.
                updateInteractiveDrag(
                    todo: todo,
                    location: location,
                    viewport: viewport,
                    scrollTo: scrollTo
                )
                guard canAdvance else {
                    break
                }
            }

            if draggedTodoID == todo.uuid,
               dragAutoScrollGeneration == generation {
                dragAutoScrollTask = nil
            }
        }
    }

    private func finishInteractiveDrag(todo: TodoDTO) {
        guard scenePhase == .active, draggedTodoID == todo.uuid else { return }
        let destinationStatus = dragTargetStatus
        let targetTodoID = dragTargetTodoID
        let insertAfter = dragInsertAfter

        guard let destinationStatus else {
            clearInteractiveDrag()
            return
        }
        // The same placement the drag was already rendering, so swapping the live
        // projection for the committed one on lift changes nothing on screen.
        let placement = TodoDragPlacement(
            todoID: todo.uuid,
            destinationStatus: destinationStatus,
            targetTodoID: targetTodoID,
            insertAfter: insertAfter
        )
        handleDrop(
            todoID: todo.uuid,
            destinationStatus: destinationStatus,
            targetTodoID: targetTodoID,
            insertAfter: insertAfter,
            visualPlacement: placement
        )
    }

    private func beginPress(on todo: TodoDTO) {
        pressedTodoID = todo.uuid
    }

    private func endPress(on todo: TodoDTO) {
        // A card's ending can arrive after the next card's press has begun — a
        // finger that slides straight from one card to another reports that way.
        // Only the card the ring is currently counting down for may clear it.
        guard pressedTodoID == todo.uuid else { return }
        pressedTodoID = nil
    }

    private func cancelDragAutoScroll() {
        dragAutoScrollGeneration += 1
        dragAutoScrollTask?.cancel()
        dragAutoScrollTask = nil
    }

    private func clearInteractiveDrag() {
        cancelDragAutoScroll()
        draggedTodoID = nil
        dragTargetStatus = nil
        dragTargetTodoID = nil
        dragInsertAfter = false
        dragLocation = nil
        dragPreviewSize = nil
        dragGrabOffset = nil
        lastAutoScrolledStatus = nil
    }

    private var statusSelector: some View {
        HStack(spacing: DPSpacing.small) {
            ForEach(TodoStatus.boardStatuses, id: \.rawValue) { status in
                Button {
                    selectStatus(status)
                } label: {
                    statusChipContent(status)
                        .padding(.horizontal, 7)
                        .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                        .foregroundStyle(status.color)
                        .background(
                            RoundedRectangle(cornerRadius: DPRadius.large)
                                .fill(DPColor.backgroundCard)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DPRadius.large)
                                .stroke(
                                    dragTargetStatus == status
                                        ? DPColor.accent
                                        : (model.selectedStatus == status ? status.color : DPColor.borderPrimary),
                                    lineWidth: dragTargetStatus == status || model.selectedStatus == status ? 2 : 1
                                )
                        )
                }
                .buttonStyle(.plain)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: TodoStatusDropTargetPreferenceKey.self,
                            value: [TodoStatusDropTarget(
                                status: status,
                                frame: proxy.frame(in: .named(TodoDragCoordinateSpace.name))
                            )]
                        )
                    }
                }
                .accessibilityLabel(Text(todoLocalized(status.titleKey)))
                .accessibilityValue(Text("\(model.count(for: status))"))
                .accessibilityIdentifier("todo.status.\(status.rawValue)")
            }
        }
        .padding(.top, DPSpacing.small)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("todo.statusSelector")
    }

    /// The widest layout that keeps the whole label: icon, label and count; then label and
    /// count; then a slightly smaller label. The chip colour still names the status.
    private func statusChipContent(_ status: TodoStatus) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                statusChipIcon(status, size: 15)
                statusChipLabel(status)
                Spacer(minLength: 0)
                statusChipCount(status)
            }
            HStack(spacing: 3) {
                statusChipIcon(status, size: 12)
                statusChipLabel(status)
                Spacer(minLength: 0)
                statusChipCount(status)
            }
            HStack(spacing: 3) {
                statusChipIcon(status, size: 12)
                statusChipLabel(status)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                statusChipCount(status)
            }
        }
    }

    private func statusChipIcon(_ status: TodoStatus, size: CGFloat) -> some View {
        Image(systemName: status.systemImage)
            .font(.system(size: size, weight: .semibold))
    }

    private func statusChipLabel(_ status: TodoStatus) -> some View {
        Text(todoLocalized(status.shortTitleKey))
            .font(DPFont.bold(size: 12, relativeTo: .caption))
            .lineLimit(1)
    }

    private func statusChipCount(_ status: TodoStatus) -> some View {
        Text(verbatim: "\(model.count(for: status))")
            .font(DPFont.bold(size: 11, relativeTo: .caption2))
            .foregroundStyle(model.selectedStatus == status ? DPColor.textOnDark : DPColor.textMuted)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule().fill(model.selectedStatus == status ? status.color : DPColor.backgroundTertiary)
            )
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.board == nil {
            DPLoadingState(label: todoLocalized("todo.loading"))
        } else if model.board == nil {
            DPErrorState(
                title: todoLocalized("todo.error.load"),
                retryTitle: todoLocalized("common.retry"),
                retryAction: {
                    Task {
                        await model.load(
                            accountID: authenticatedAccountID,
                            availability: session.availability,
                            sessionGeneration: authenticatedSessionGeneration
                        )
                    }
                }
            )
        } else {
            GeometryReader { proxy in
                let columnWidth = TodoBoardLayout.mobileColumnWidth(in: proxy.size.width)
                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: TodoBoardLayout.columnGap) {
                            ForEach(TodoStatus.boardStatuses, id: \.rawValue) { status in
                                TodoKanbanColumn(
                                    status: status,
                                    accountID: authenticatedAccountID,
                                    count: model.count(for: status),
                                    todos: displayedTodos(for: status),
                                    width: columnWidth,
                                    draggedTodoID: draggedTodoID,
                                    pressedTodoID: pressedTodoID,
                                    dragTargetStatus: dragTargetStatus,
                                    dragTargetTodoID: dragTargetTodoID,
                                    dragInsertAfter: dragInsertAfter,
                                    add: {
                                        model.selectedStatus = status
                                        presentCreate()
                                    },
                                    clearCompleted: completedCleanupAction(for: status),
                                    select: { selectStatus(status) },
                                    open: { todo in
                                        model.emitHaptic(.routine)
                                        selectedTodo = todo
                                        withoutPresentationAnimation { showingDetail = true }
                                    },
                                    move: { todo, offset in
                                        model.selectedStatus = status
                                        Task {
                                            if await model.moveWithinSelectedColumn(todo, offset: offset) {
                                                await onTodoChanged()
                                            }
                                        }
                                    },
                                    canChangeStatus: model.canPerformOnlineMutations && !model.isSaving,
                                    changeStatus: { todo, destination in
                                        changeStatus(todo, to: destination)
                                    },
                                    updateDrag: { todo, location in
                                        updateInteractiveDrag(
                                            todo: todo,
                                            location: location,
                                            viewport: proxy.frame(in: .named(TodoDragCoordinateSpace.name)),
                                            scrollTo: { status in
                                                withAnimation(.smooth(
                                                    duration: TodoBoardLayout.dragAutoScrollDuration,
                                                    extraBounce: 0
                                                )) {
                                                    scrollProxy.scrollTo(status, anchor: .center)
                                                }
                                            }
                                        )
                                    },
                                    finishDrag: finishInteractiveDrag,
                                    cancelDrag: clearInteractiveDrag,
                                    pressBegan: beginPress,
                                    pressEnded: endPress,
                                    drop: { todoID, destinationStatus, targetTodoID, insertAfter in
                                        handleDrop(
                                            todoID: todoID,
                                            destinationStatus: destinationStatus,
                                            targetTodoID: targetTodoID,
                                            insertAfter: insertAfter
                                        )
                                    }
                                )
                                .id(status)
                                // containerRelativeFrame resolved against the scroll view's
                                // shifting safe area during the first layout passes and could
                                // settle 83pt short, leaving stale card pixels below the column.
                                .frame(height: proxy.size.height)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.bottom, DPSpacing.small)
                    }
                    .contentMargins(.horizontal, TodoBoardLayout.boardPadding, for: .scrollContent)
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                    .scrollPosition(id: $visibleStatus, anchor: .center)
                    .scrollDisabled(draggedTodoID != nil)
                    .refreshable {
                        await model.refresh(
                            accountID: authenticatedAccountID,
                            availability: session.availability,
                            sessionGeneration: authenticatedSessionGeneration
                        )
                    }
                    .task(id: model.selectedStatus.rawValue) {
                        let status = model.selectedStatus
                        await Task.yield()
                        guard draggedTodoID == nil else { return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            visibleStatus = status
                            scrollProxy.scrollTo(
                                status,
                                anchor: TodoBoardLayout.scrollAnchor(for: status)
                            )
                        }
                    }
                }
            }
        }
    }

    private func selectStatus(_ status: TodoStatus) {
        guard model.selectedStatus != status else { return }
        model.selectedStatus = status
        model.emitHaptic(.selection)
    }

    private func presentCreate() {
        model.emitHaptic(.routine)
        withoutPresentationAnimation { showingCreate = true }
    }

    private func requestCompletedCleanup() {
        guard model.canPerformOnlineMutations,
              !model.isSaving,
              let selection = TodoCompletedCleanupPolicy.selection(
                  from: model.todos(for: .done)
              )
        else { return }
        // The destructive confirmation button owns the warning haptic. Keeping
        // this request silent avoids warning feedback for a cancelled cleanup.
        completedCleanupConfirmation = selection
    }

    private func completedCleanupAction(for status: TodoStatus) -> (() -> Void)? {
        guard status == .done,
              !model.todos(for: .done).isEmpty,
              model.canPerformOnlineMutations else {
            return nil
        }
        return { requestCompletedCleanup() }
    }

    private func clearCompleted(
        _ selection: TodoCompletedCleanupSelection,
        dismiss: @escaping DPConfirmationDismiss
    ) {
        guard completedCleanupConfirmation == selection,
              !isCleaningUpCompleted,
              !model.isSaving
        else { return }
        isCleaningUpCompleted = true
        Task { @MainActor in
            let result = await model.clearCompleted(todoIDs: selection.todoIDs)
            isCleaningUpCompleted = false
            if let result {
                completedCleanupResult = result
                await onTodoChanged()
            }
            dismiss()
        }
    }

    /// The drop target resolved from the current gesture sample, expressed as the
    /// placement the drop would commit. Rendering it makes the neighbouring cards
    /// step aside live and turns the hidden dragged row into a moving placeholder.
    private var inlineDropPlacement: TodoDragPlacement? {
        guard let draggedTodoID, let dragTargetStatus else { return nil }
        return TodoDragPlacement(
            todoID: draggedTodoID,
            destinationStatus: dragTargetStatus,
            targetTodoID: dragTargetTodoID,
            insertAfter: dragInsertAfter
        )
    }

    /// The slot the drop would land in right now, which is what the retarget tick
    /// counts. It shares the drag state with `inlineDropPlacement` but drops the
    /// moving card from it: the finger feels where it is pointing, and the card it
    /// is carrying never changes mid-drag.
    private var retargetDropSlot: TodoDropSlot? {
        TodoDropSlot.resolved(
            draggedTodoID: draggedTodoID,
            targetStatus: dragTargetStatus,
            targetTodoID: dragTargetTodoID,
            insertAfter: dragInsertAfter
        )
    }

    private func displayedTodos(for status: TodoStatus) -> [TodoDTO] {
        let columns = Dictionary(
            uniqueKeysWithValues: TodoStatus.boardStatuses.map { ($0, model.todos(for: $0)) }
        )
        return TodoDragPresentation.columns(
            from: columns,
            interactivePlacement: inlineDropPlacement,
            pendingDropPlacement: pendingDropPlacement
        )[status] ?? []
    }
}

private struct TodoKanbanColumn: View {
    let status: TodoStatus
    let accountID: MemberID?
    let count: Int
    let todos: [TodoDTO]
    let width: CGFloat
    let draggedTodoID: TodoID?
    let pressedTodoID: TodoID?
    let dragTargetStatus: TodoStatus?
    let dragTargetTodoID: TodoID?
    let dragInsertAfter: Bool
    let add: () -> Void
    let clearCompleted: (() -> Void)?
    let select: () -> Void
    let open: (TodoDTO) -> Void
    let move: (TodoDTO, Int) -> Void
    let canChangeStatus: Bool
    let changeStatus: (TodoDTO, TodoStatus) -> Void
    let updateDrag: (TodoDTO, CGPoint) -> Void
    let finishDrag: (TodoDTO) -> Void
    let cancelDrag: () -> Void
    let pressBegan: (TodoDTO) -> Void
    let pressEnded: (TodoDTO) -> Void
    let drop: (TodoID, TodoStatus, TodoID?, Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DPSpacing.extraSmall) {
                Button(action: select) {
                    HStack(spacing: 6) {
                        Image(systemName: status.systemImage)
                            .font(.system(size: 16, weight: .semibold))
                        Text(todoLocalized(status.titleKey))
                            .font(DPFont.bold(size: 14, relativeTo: .subheadline))
                        Spacer(minLength: 4)
                        Text(verbatim: "\(count)")
                            .font(DPFont.bold(size: 12, relativeTo: .caption))
                            .frame(minWidth: 24)
                    }
                    .foregroundStyle(status.color)
                    .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(DPColor.textOnDark)
                        .frame(width: 24, height: 24)
                        .background(DPColor.accent, in: RoundedRectangle(cornerRadius: DPRadius.compact))
                        .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(todoLocalized("todo.action.add"))
                .accessibilityIdentifier("todo.column.\(status.rawValue).add")

                if let clearCompleted {
                    Button(action: clearCompleted) {
                        Image(systemName: "paintbrush.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DPColor.danger)
                            .frame(width: 36, height: 36)
                            .background(
                                DPColor.dangerSoft,
                                in: RoundedRectangle(cornerRadius: DPRadius.standard)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: DPRadius.standard)
                                    .stroke(DPColor.dangerBorder, lineWidth: DPChrome.borderWidth)
                            )
                            .frame(
                                width: DPSize.minimumTouchTarget,
                                height: DPSize.minimumTouchTarget
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(todoLocalized("todo.action.clearCompleted"))
                    .accessibilityIdentifier("todo.clearCompleted")
                }
            }
            .padding(.leading, DPSpacing.small)
            .background(DPColor.backgroundCard)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .padding(.horizontal, DPSpacing.compact)
            .padding(.top, DPSpacing.compact)
            .padding(.bottom, DPSpacing.compact)

            ScrollView(.vertical) {
                LazyVStack(spacing: DPSpacing.small) {
                    if todos.isEmpty {
                        TodoColumnAddCard(isCompact: false, tint: status.color, action: add)
                    } else {
                        ForEach(Array(todos.enumerated()), id: \.element.id) { index, todo in
                            TodoCard(
                                todo: todo,
                                status: status,
                                accountID: accountID,
                                isDragging: draggedTodoID == todo.uuid,
                                isPressing: pressedTodoID == todo.uuid,
                                canMoveUp: index > 0,
                                canMoveDown: index < todos.count - 1,
                                canChangeStatus: canChangeStatus,
                                open: { open(todo) },
                                moveUp: { move(todo, -1) },
                                moveDown: { move(todo, 1) },
                                changeStatus: { destination in
                                    changeStatus(todo, destination)
                                },
                                dropEdge: dragTargetStatus == status && dragTargetTodoID == todo.uuid
                                    ? (dragInsertAfter ? .after : .before)
                                    : nil,
                                updateDrag: { location in updateDrag(todo, location) },
                                finishDrag: { finishDrag(todo) },
                                cancelDrag: cancelDrag,
                                pressBegan: { pressBegan(todo) },
                                pressEnded: { pressEnded(todo) }
                            )
                            .dpDragSourceSlot(
                                isLifted: draggedTodoID == todo.uuid,
                                tint: status.color,
                                cornerRadius: TodoBoardLayout.cardRadius
                            )
                        }

                        // Hidden mid-drag so the end-of-column drop indicator stays
                        // right below the last card.
                        if draggedTodoID == nil {
                            TodoColumnAddCard(isCompact: true, tint: status.color, action: add)
                                .accessibilityIdentifier("todo.addRow.\(status.rawValue)")
                        }
                    }

                    TodoColumnDropZone(
                        isTargeted: draggedTodoID != nil
                            && dragTargetStatus == status
                            && dragTargetTodoID == nil
                    )
                }
                .animation(
                    .snappy(duration: TodoBoardLayout.dragPushAnimationDuration, extraBounce: 0),
                    value: todos.map(\.uuid)
                )
                .padding(.horizontal, DPSpacing.compact)
                .padding(.bottom, DPSpacing.compact)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(draggedTodoID != nil)
        }
        .frame(width: width)
        .background {
            ZStack {
                DPColor.backgroundTertiary
                status.color.opacity(status == .todo ? 0.12 : 0.15)
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: TodoColumnDropTargetPreferenceKey.self,
                    value: [TodoColumnDropTarget(
                        status: status,
                        frame: proxy.frame(in: .named(TodoDragCoordinateSpace.name))
                    )]
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: TodoBoardLayout.columnRadius))
        .overlay(
            RoundedRectangle(cornerRadius: TodoBoardLayout.columnRadius)
                .stroke(
                    dragTargetStatus == status ? status.color : .clear,
                    style: TodoBoardLayout.dashedBorder
                )
                .allowsHitTesting(false)
        )
        .accessibilityIdentifier("todo.column.\(status.rawValue)")
    }
}

private struct TodoCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var suppressTapAfterLongPress = false

    let todo: TodoDTO
    let status: TodoStatus
    let accountID: MemberID?
    let isDragging: Bool
    let isPressing: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let canChangeStatus: Bool
    let open: () -> Void
    let moveUp: () -> Void
    let moveDown: () -> Void
    let changeStatus: (TodoStatus) -> Void
    let dropEdge: TodoDropEdge?
    let updateDrag: (CGPoint) -> Void
    let finishDrag: () -> Void
    let cancelDrag: () -> Void
    let pressBegan: () -> Void
    let pressEnded: () -> Void
    var measuresDropTarget = true

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: handleTap) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: DPSpacing.small) {
                        Text(todo.title)
                            .font(DPFont.bold(size: 14, relativeTo: .subheadline))
                            .foregroundStyle(DPColor.textPrimary)
                            .multilineTextAlignment(.leading)
                            .lineSpacing(1)
                        Spacer(minLength: 0)
                        if todo.hasAttachments {
                            Image(systemName: "paperclip")
                                .font(.system(size: 15))
                                .foregroundStyle(DPColor.textMuted)
                                .accessibilityLabel(Text(todoLocalized("todo.label.attachments")))
                        }
                    }

                    if !todo.content.isEmpty {
                        Text(todo.content)
                            .font(DPFont.light(size: 12, relativeTo: .caption))
                            .foregroundStyle(DPColor.textSecondary)
                            .lineLimit(2)
                            .lineSpacing(1)
                            .multilineTextAlignment(.leading)
                            .padding(.top, 6)
                    }

                    let tags = TodoMemberTagAdapter.cardItems(of: todo, accountID: accountID)
                    if !tags.isEmpty {
                        DPMemberTagChips(items: tags, size: .compact, limit: 2)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.top, DPSpacing.small)
                    }

                    if let dueDate = todo.dueDate {
                        Label {
                            Text(verbatim: TodoDisplayDate.dueDate(dueDate))
                                .foregroundStyle(
                                    TodoDueDatePillStyle.foreground(isOverdue: todo.isOverdue, colorScheme: colorScheme)
                                )
                        } icon: {
                            Image(systemName: "calendar.badge.checkmark")
                                .foregroundStyle(todo.isOverdue ? DPColor.danger : DPColor.textSecondary)
                        }
                        .lineLimit(1)
                        .font(DPFont.light(size: 12, relativeTo: .caption))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(TodoDueDatePillStyle.background(isOverdue: todo.isOverdue), in: Capsule())
                        .padding(.top, DPSpacing.small)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: TodoBoardLayout.cardRadius))
        .contentShape(RoundedRectangle(cornerRadius: TodoBoardLayout.cardRadius))
        .modifier(TodoCardGestureModifier(
            suppressTapAfterLongPress: $suppressTapAfterLongPress,
            handleTap: handleTap,
            updateDrag: updateDrag,
            finishDrag: finishDrag,
            cancelDrag: cancelDrag,
            onPressBegan: pressBegan,
            onPressEnded: pressEnded
        ))
        .dpPressProgress(isPressing: isPressing, isDragging: isDragging, tint: status.color)
        .overlay(
            ZStack {
                RoundedRectangle(cornerRadius: TodoBoardLayout.cardRadius)
                    .stroke(dropEdge == nil ? DPColor.borderPrimary : status.color, lineWidth: dropEdge == nil ? 1 : 2)

                if let dropEdge {
                    VStack(spacing: 0) {
                        if dropEdge == .after { Spacer(minLength: 0) }
                        Capsule()
                            .fill(status.color)
                            .frame(height: 4)
                            .padding(.horizontal, 10)
                            .offset(y: dropEdge == .before ? -8 : 8)
                        if dropEdge == .before { Spacer(minLength: 0) }
                    }
                }
            }
            .allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .background {
            if measuresDropTarget {
                GeometryReader { proxy in
                    Color.clear
                        .preference(
                            key: TodoCardDropTargetPreferenceKey.self,
                            value: [TodoCardDropTarget(
                                todoID: todo.uuid,
                                status: status,
                                frame: proxy.frame(in: .named(TodoDragCoordinateSpace.name))
                            )]
                        )
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text(todoLocalized("todo.action.moveUp"))) {
            if canMoveUp { moveUp() }
        }
        .accessibilityAction(named: Text(todoLocalized("todo.action.moveDown"))) {
            if canMoveDown { moveDown() }
        }
        .accessibilityActions {
            if canChangeStatus {
                ForEach(TodoStatus.boardStatuses.filter { $0 != status }, id: \.rawValue) { destination in
                    Button(todoLocalized(destination.titleKey)) {
                        changeStatus(destination)
                    }
                }
            }
        }
        .accessibilityIdentifier("todo.card.\(todo.id)")
    }

    private func handleTap() {
        if suppressTapAfterLongPress {
            suppressTapAfterLongPress = false
            return
        }
        open()
    }
}

/// The card's due-date pill. Dark mode's danger red on the dark red surface is about 4.3:1,
/// so the overdue date reads in the primary text colour there while the red icon and surface
/// keep the overdue signal.
nonisolated enum TodoDueDatePillStyle {
    static func foreground(isOverdue: Bool, colorScheme: ColorScheme) -> Color {
        guard isOverdue else { return DPColor.textSecondary }
        return colorScheme == .dark ? DPColor.textPrimary : DPColor.danger
    }

    static func background(isOverdue: Bool) -> Color {
        isOverdue ? DPColor.dangerSoft : DPColor.backgroundTertiary
    }
}

#if DEBUG
// SwiftUI creates its UIKit recognizer on demand, so a hosted board without a
// physical touch observes the same gesture callbacks at the modifier boundary.
@MainActor
protocol TodoCardGestureObserver: AnyObject {
    @available(iOS 18.0, *)
    func observe(_ gesture: DPLongPressGestureRecognizer)
}

extension EnvironmentValues {
    @Entry var todoCardGestureObserver: (any TodoCardGestureObserver)?
}
#endif

private struct TodoCardGestureModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
#if DEBUG
    @Environment(\.todoCardGestureObserver) private var gestureObserver
#endif
    @Binding var suppressTapAfterLongPress: Bool
    let handleTap: () -> Void
    let updateDrag: (CGPoint) -> Void
    let finishDrag: () -> Void
    let cancelDrag: () -> Void
    /// Touch down and its ending, which is what the press progress ring counts
    /// down. Reported by the reorder gesture itself so no second gesture has to be
    /// layered on the card to notice the finger.
    let onPressBegan: () -> Void
    let onPressEnded: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .gesture(modernLongPressGesture)
                .simultaneousGesture(
                    TapGesture().onEnded(handleTap)
                )
                .onChange(of: scenePhase) { previous, _ in
                    if previous == .active { suppressTapAfterLongPress = false }
                }
#if DEBUG
                .onChange(of: scenePhase, initial: true) { _, _ in
                    gestureObserver?.observe(modernLongPressGesture)
                }
#endif
        } else {
            content.highPriorityGesture(legacyLongPressGesture, including: scenePhase == .active ? .all : .subviews)
        }
    }

    @available(iOS 18.0, *)
    private var modernLongPressGesture: DPLongPressGestureRecognizer {
        DPLongPressGestureRecognizer(
            isSceneActive: scenePhase == .active,
            minimumDuration: TodoBoardLayout.dragLongPressDuration,
            maximumMovement: TodoBoardLayout.dragLongPressMaximumDistance,
            coordinateSpaceName: TodoDragCoordinateSpace.name,
            onPressBegan: onPressBegan,
            onPressEnded: onPressEnded,
            onBegan: { location in
                suppressTapAfterLongPress = true
                updateDrag(location)
            },
            onChanged: updateDrag,
            onEnded: {
                finishDrag()
                releaseTapSuppression()
            },
            onCancelled: {
                cancelDrag()
                releaseTapSuppression()
            }
        )
    }

    private var legacyLongPressGesture: some Gesture {
        LongPressGesture(
            minimumDuration: TodoBoardLayout.dragLongPressDuration,
            maximumDistance: TodoBoardLayout.dragLongPressMaximumDistance
        )
        .sequenced(before: DragGesture(
            minimumDistance: 0,
            coordinateSpace: .named(TodoDragCoordinateSpace.name)
        ))
        .onChanged { phase in
            if case .first(true) = phase {
                onPressBegan()
                return
            }
            guard case let .second(didLongPress, dragValue) = phase,
                  TodoCardDragActivation.shouldReorder(
                      didLongPress: didLongPress,
                      hasDragValue: dragValue != nil
                  ),
                  let dragValue else { return }
            updateDrag(dragValue.location)
        }
        .onEnded { phase in
            onPressEnded()
            guard case let .second(didLongPress, dragValue) = phase,
                  TodoCardDragActivation.shouldReorder(
                      didLongPress: didLongPress,
                      hasDragValue: dragValue != nil
                  ) else { return }
            finishDrag()
        }
    }

    private func releaseTapSuppression() {
        DispatchQueue.main.async {
            suppressTapAfterLongPress = false
        }
    }
}

enum TodoCardDragActivation {
    static func shouldReorder(didLongPress: Bool, hasDragValue: Bool) -> Bool {
        didLongPress && hasDragValue
    }
}

private enum TodoDropEdge: Equatable {
    case before
    case after
}

/// The dashed add card: full height in an empty column, and a compact inline
/// row after the last card of a non-empty one.
/// Drawn in its column's tint, like the column header above it.
private struct TodoColumnAddCard: View {
    let isCompact: Bool
    let tint: Color
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            label
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: isCompact ? DPSize.minimumTouchTarget : 112)
                .background(DPColor.backgroundCard.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.large))
                .overlay(
                    RoundedRectangle(cornerRadius: DPRadius.large)
                        .stroke(tint.opacity(TodoBoardLayout.addCardBorderOpacity(for: colorScheme)), style: TodoBoardLayout.dashedBorder)
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var label: some View {
        if isCompact {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .bold))
                Text(todoLocalized("todo.action.add"))
                    .font(DPTypography.caption)
            }
        } else {
            VStack(spacing: DPSpacing.small) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                Text(todoLocalized("todo.action.add"))
                    .font(DPTypography.caption)
            }
        }
    }
}

private struct TodoColumnDropZone: View {
    let isTargeted: Bool

    var body: some View {
        Label(todoLocalized("todo.drag.dropHere"), systemImage: "arrow.down.to.line")
            .font(DPTypography.caption)
            .foregroundStyle(isTargeted ? DPColor.accent : DPColor.textMuted)
            .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
            .opacity(isTargeted ? 1 : 0)
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }
}

private struct TodoDragPreview: View {
    let todo: TodoDTO
    let status: TodoStatus
    let accountID: MemberID?
    let size: CGSize

    var body: some View {
        TodoCard(
            todo: todo,
            status: status,
            accountID: accountID,
            // This copy is the held card itself, so it is past the countdown the
            // ring shows: it is already dragging, and never pressing.
            isDragging: true,
            isPressing: false,
            canMoveUp: false,
            canMoveDown: false,
            canChangeStatus: false,
            open: {},
            moveUp: {},
            moveDown: {},
            changeStatus: { _ in },
            dropEdge: nil,
            updateDrag: { _ in },
            finishDrag: {},
            cancelDrag: {},
            pressBegan: {},
            pressEnded: {},
            measuresDropTarget: false
        )
        .frame(width: size.width, height: size.height)
        .dpDragLift(tint: status.color, cornerRadius: TodoBoardLayout.cardRadius)
    }
}

struct TodoDragPlacement: Equatable {
    let todoID: TodoID
    let destinationStatus: TodoStatus
    let targetTodoID: TodoID?
    let insertAfter: Bool
}

enum TodoDragAutoScrollPolicy {
    static let activationEdgeWidth: CGFloat = 56

    static func isInsideActivationEdge(location: CGPoint, viewport: CGRect) -> Bool {
        guard viewport.minX...viewport.maxX ~= location.x else { return false }
        return location.x <= viewport.minX + activationEdgeWidth
            || location.x >= viewport.maxX - activationEdgeWidth
    }

    static func nextStatus(
        location: CGPoint,
        viewport: CGRect,
        visibleStatus: TodoStatus?,
        lastAutoScrolledStatus: TodoStatus?,
        statuses: [TodoStatus] = TodoStatus.boardStatuses
    ) -> TodoStatus? {
        guard lastAutoScrolledStatus == nil,
              isInsideActivationEdge(location: location, viewport: viewport),
              let visibleStatus,
              let visibleIndex = statuses.firstIndex(of: visibleStatus) else {
            return nil
        }

        let direction = location.x <= viewport.minX + activationEdgeWidth ? -1 : 1
        let destinationIndex = visibleIndex + direction
        guard statuses.indices.contains(destinationIndex) else { return nil }
        return statuses[destinationIndex]
    }
}

/// Where the card under the finger would land, as the drag haptic sees it.
nonisolated struct TodoDropSlot: Equatable, Sendable {
    let status: TodoStatus
    let targetTodoID: TodoID?
    let insertAfter: Bool

    /// `nil` whenever no drop is on offer — nothing held, or the finger outside
    /// every column — which is what leaves the edges of a drag to the lift and
    /// drop haptics and keeps the tick for genuine crossings between slots.
    static func resolved(
        draggedTodoID: TodoID?,
        targetStatus: TodoStatus?,
        targetTodoID: TodoID?,
        insertAfter: Bool
    ) -> TodoDropSlot? {
        guard draggedTodoID != nil, let targetStatus else { return nil }
        return TodoDropSlot(
            status: targetStatus,
            targetTodoID: targetTodoID,
            insertAfter: insertAfter
        )
    }
}

enum TodoDragPresentation {
    /// The board follows the finger: while a card is held the live interactive
    /// placement drives the layout, and the committed placement takes over for
    /// the frames between the lift and the model update. Both project the same
    /// board at the hand-off, so the card never jumps on drop.
    static func columns(
        from columns: [TodoStatus: [TodoDTO]],
        interactivePlacement: TodoDragPlacement? = nil,
        pendingDropPlacement: TodoDragPlacement?
    ) -> [TodoStatus: [TodoDTO]] {
        TodoDragProjection.columns(
            projecting: interactivePlacement ?? pendingDropPlacement,
            from: columns
        )
    }
}

enum TodoDragProjection {
    /// Mirrors `TodoViewModel.drop` so the projected board is exactly the board
    /// the drop will commit. The moving card is looked up in whichever column
    /// currently holds it, which is what lets the same projection drive both a
    /// same-column reorder and a cross-column preview.
    static func columns(
        projecting placement: TodoDragPlacement?,
        from columns: [TodoStatus: [TodoDTO]]
    ) -> [TodoStatus: [TodoDTO]] {
        guard let placement, placement.targetTodoID != placement.todoID else { return columns }
        guard let sourceStatus = TodoStatus.boardStatuses.first(where: { status in
            columns[status]?.contains { $0.uuid == placement.todoID } == true
        }),
            let movingTodo = columns[sourceStatus]?.first(where: { $0.uuid == placement.todoID }),
            columns[placement.destinationStatus] != nil else {
            return columns
        }

        var result = columns
        result[sourceStatus]?.removeAll { $0.uuid == placement.todoID }
        var destination = result[placement.destinationStatus] ?? []
        let insertionIndex: Int
        if let targetTodoID = placement.targetTodoID,
           let targetIndex = destination.firstIndex(where: { $0.uuid == targetTodoID }) {
            insertionIndex = targetIndex + (placement.insertAfter ? 1 : 0)
        } else {
            insertionIndex = destination.endIndex
        }
        destination.insert(movingTodo, at: min(max(0, insertionIndex), destination.endIndex))
        result[placement.destinationStatus] = destination
        return result
    }
}

private enum TodoDragCoordinateSpace {
    static let name = "todo-board-drag"
}

struct TodoCardDropTarget: Equatable {
    let todoID: TodoID
    let status: TodoStatus
    let frame: CGRect
}

struct TodoColumnDropTarget: Equatable {
    let status: TodoStatus
    let frame: CGRect
}

struct TodoStatusDropTarget: Equatable {
    let status: TodoStatus
    let frame: CGRect
}

private struct TodoCardDropTargetPreferenceKey: PreferenceKey {
    static let defaultValue: [TodoCardDropTarget] = []
    static func reduce(value: inout [TodoCardDropTarget], nextValue: () -> [TodoCardDropTarget]) {
        value.append(contentsOf: nextValue())
    }
}

private struct TodoColumnDropTargetPreferenceKey: PreferenceKey {
    static let defaultValue: [TodoColumnDropTarget] = []
    static func reduce(value: inout [TodoColumnDropTarget], nextValue: () -> [TodoColumnDropTarget]) {
        value.append(contentsOf: nextValue())
    }
}

private struct TodoStatusDropTargetPreferenceKey: PreferenceKey {
    static let defaultValue: [TodoStatusDropTarget] = []
    static func reduce(value: inout [TodoStatusDropTarget], nextValue: () -> [TodoStatusDropTarget]) {
        value.append(contentsOf: nextValue())
    }
}

struct TodoResolvedDropTarget: Equatable {
    let status: TodoStatus
    let todoID: TodoID?
    let insertAfter: Bool
}

enum TodoDragTargetResolver {
    static func resolve(
        location: CGPoint,
        draggedTodoID: TodoID,
        cards: [TodoCardDropTarget],
        columns: [TodoColumnDropTarget],
        statuses: [TodoStatusDropTarget],
        movingFrame: CGRect? = nil,
        previousTarget: TodoResolvedDropTarget? = nil
    ) -> TodoResolvedDropTarget? {
        if let status = statuses.last(where: { $0.frame.contains(location) })?.status {
            return TodoResolvedDropTarget(status: status, todoID: nil, insertAfter: false)
        }

        if let source = cards.last(where: { $0.todoID == draggedTodoID }),
           let movingFrame,
           source.frame.minX...source.frame.maxX ~= movingFrame.midX,
           let edgeTarget = resolveVerticalEdgeCollision(
               source: source,
               movingFrame: movingFrame,
               cards: cards,
               previousTarget: previousTarget
           ) {
            return edgeTarget
        }

        if let card = cards.last(where: {
            $0.todoID != draggedTodoID && $0.frame.contains(location)
        }) {
            return TodoResolvedDropTarget(
                status: card.status,
                todoID: card.todoID,
                insertAfter: location.y >= card.frame.midY
            )
        }

        // The first zero-distance sample after the long press should not
        // accidentally send the card to the end of its own column.
        if cards.contains(where: { $0.todoID == draggedTodoID && $0.frame.contains(location) }) {
            return nil
        }

        guard let column = columns.last(where: { $0.frame.contains(location) }) else {
            return nil
        }

        let candidates = cards
            .filter { $0.status == column.status && $0.todoID != draggedTodoID }
            .sorted { $0.frame.minY < $1.frame.minY }

        guard let last = candidates.last else {
            return TodoResolvedDropTarget(status: column.status, todoID: nil, insertAfter: false)
        }
        guard location.y <= last.frame.maxY else {
            return TodoResolvedDropTarget(status: column.status, todoID: nil, insertAfter: false)
        }

        let nearest = candidates.min {
            abs($0.frame.midY - location.y) < abs($1.frame.midY - location.y)
        } ?? last
        return TodoResolvedDropTarget(
            status: column.status,
            todoID: nearest.todoID,
            insertAfter: location.y >= nearest.frame.midY
        )
    }

    private static func resolveVerticalEdgeCollision(
        source: TodoCardDropTarget,
        movingFrame: CGRect,
        cards: [TodoCardDropTarget],
        previousTarget: TodoResolvedDropTarget?
    ) -> TodoResolvedDropTarget? {
        let candidates = cards
            .filter {
                $0.status == source.status
                    && $0.todoID != source.todoID
                    && movingFrame.maxX > $0.frame.minX
                    && movingFrame.minX < $0.frame.maxX
            }
            .sorted { $0.frame.minY < $1.frame.minY }
        let displacement = movingFrame.midY - source.frame.midY

        if displacement > 0 {
            let crossed = candidates.filter { candidate in
                guard candidate.frame.midY > source.frame.midY else { return false }
                let threshold = collisionThreshold(
                    candidate: candidate,
                    insertAfter: true,
                    previousTarget: previousTarget
                )
                return movingFrame.maxY >= candidate.frame.minY + threshold
            }
            guard let target = crossed.last else { return nil }
            return TodoResolvedDropTarget(status: source.status, todoID: target.todoID, insertAfter: true)
        }

        if displacement < 0 {
            let crossed = candidates.filter { candidate in
                guard candidate.frame.midY < source.frame.midY else { return false }
                let threshold = collisionThreshold(
                    candidate: candidate,
                    insertAfter: false,
                    previousTarget: previousTarget
                )
                return movingFrame.minY <= candidate.frame.maxY - threshold
            }
            guard let target = crossed.first else { return nil }
            return TodoResolvedDropTarget(status: source.status, todoID: target.todoID, insertAfter: false)
        }

        return nil
    }

    private static func collisionThreshold(
        candidate: TodoCardDropTarget,
        insertAfter: Bool,
        previousTarget: TodoResolvedDropTarget?
    ) -> CGFloat {
        let isMaintainingCurrentTarget = previousTarget?.status == candidate.status
            && previousTarget?.todoID == candidate.todoID
            && previousTarget?.insertAfter == insertAfter
        return isMaintainingCurrentTarget
            ? -TodoBoardLayout.dragCollisionHysteresis
            : TodoBoardLayout.dragCollisionHysteresis
    }
}


/// The people a to-do names.
///
/// Someone else's to-do names whoever tagged you into it; your own names the friends
/// you tagged. Either way the tag carries the member behind it so it can show a face.
nonisolated enum TodoMemberTagAdapter {
    static func items(of todo: TodoDTO) -> [DPMemberTagItem] {
        guard todo.isTagged else {
            return todo.tags.map { DPMemberTagItem($0) }
        }
        // A to-do can remember its owner by name alone, so that tag keeps the name and
        // goes without a face rather than disappearing.
        guard let taggedByMember = todo.taggedByMember else {
            return [DPMemberTagItem(memberID: nil, name: todo.owner)]
        }
        return [DPMemberTagItem(taggedByMember)]
    }

    /// The card's chips. On a to-do shared with you the author leads, marked as the author.
    /// Then come the assigned members and the tags not already shown, so an assignee
    /// appears once, badged. The account's own chip is left to the detail.
    static func cardItems(of todo: TodoDTO, accountID: MemberID?) -> [DPMemberTagItem] {
        let author = todo.isTagged ? items(of: todo).map { authored($0) }.map { highlighted($0, in: todo) } : []
        let authorID = author.first?.memberID
        func isShown(_ id: MemberID) -> Bool { id == accountID || id == authorID }

        let assigned = todo.assignees
            .filter { $0.id.map { !isShown($0) } ?? false }
            .map { highlighted(DPMemberTagItem($0), in: todo) }
        let assignedIDs = Set(assigned.compactMap(\.memberID))
        let tagged = todo.tags
            .filter { $0.id.map { !assignedIDs.contains($0) && !isShown($0) } ?? true }
            .map { DPMemberTagItem($0) }
        return author + assigned + tagged
    }

    /// The detail's assignee row: only the assigned members, the account named "me", unbadged.
    static func detailAssigneeItems(of todo: TodoDTO, accountID: MemberID?) -> [DPMemberTagItem] {
        todo.assignees.map { assignee in
            guard let accountID, assignee.id == accountID else { return DPMemberTagItem(assignee) }
            return DPMemberTagItem(
                memberID: accountID,
                name: todoLocalized("todo.field.me"),
                hasProfilePhoto: assignee.hasProfilePhoto,
                profilePhotoVersion: assignee.profilePhotoVersion
            )
        }
    }

    /// Everyone involved (R4): the author first, then every tagged member in tag order,
    /// the account included and named "me". Each person appears once. The account's photo
    /// comes from its profile, else the to-do's own record of it; when neither is known it
    /// stays unknown, so the avatar still asks for one.
    static func detailParticipants(
        of todo: TodoDTO,
        accountID: MemberID?,
        accountPhoto: DPAccountProfilePhoto? = nil
    ) -> [TodoParticipant] {
        let assignedIDs = Set(todo.assignees.compactMap(\.id))
        let records = todo.assignees + todo.tags
        func participant(_ member: MemberPreviewDTO, isAuthor: Bool) -> TodoParticipant {
            guard let accountID, member.id == accountID else {
                return TodoParticipant(
                    memberID: member.id,
                    name: member.name,
                    hasProfilePhoto: member.hasProfilePhoto,
                    profilePhotoVersion: member.profilePhotoVersion,
                    isAuthor: isAuthor,
                    isAssigned: member.id.map(assignedIDs.contains) ?? false
                )
            }
            return account(accountID, isAuthor: isAuthor)
        }
        func account(_ accountID: MemberID, isAuthor: Bool) -> TodoParticipant {
            let record = records.first { $0.id == accountID }
            return TodoParticipant(
                memberID: accountID,
                name: todoLocalized("todo.field.me"),
                hasProfilePhoto: accountPhoto?.hasProfilePhoto ?? record?.hasProfilePhoto,
                profilePhotoVersion: accountPhoto?.profilePhotoVersion ?? record?.profilePhotoVersion ?? 0,
                isAuthor: isAuthor,
                isAssigned: assignedIDs.contains(accountID)
            )
        }

        let author: TodoParticipant
        if todo.isTagged {
            // An older shared to-do remembers its author by name alone.
            author = todo.taggedByMember.map { participant($0, isAuthor: true) }
                ?? TodoParticipant(memberID: nil, name: todo.owner, isAuthor: true)
        } else if let accountID {
            author = account(accountID, isAuthor: true)
        } else {
            author = TodoParticipant(memberID: nil, name: todo.owner, isAuthor: true)
        }

        var participants = [author]
        var seenIDs = Set([author.memberID].compactMap { $0 })
        for tag in todo.tags {
            if let id = tag.id {
                guard seenIDs.insert(id).inserted else { continue }
            }
            participants.append(participant(tag, isAuthor: false))
        }
        return participants
    }

    private static func authored(_ item: DPMemberTagItem) -> DPMemberTagItem {
        DPMemberTagItem(
            memberID: item.memberID,
            name: item.name,
            hasProfilePhoto: item.hasProfilePhoto,
            profilePhotoVersion: item.profilePhotoVersion,
            isAuthor: true
        )
    }

    private static func highlighted(_ item: DPMemberTagItem, in todo: TodoDTO) -> DPMemberTagItem {
        guard let id = item.memberID, todo.assignees.contains(where: { $0.id == id }) else { return item }
        return DPMemberTagItem(
            memberID: id,
            name: item.name,
            hasProfilePhoto: item.hasProfilePhoto,
            profilePhotoVersion: item.profilePhotoVersion,
            isAuthor: item.isAuthor,
            highlightRole: todoLocalized("todo.field.assignee")
        )
    }
}


nonisolated enum TodoFriendTagAdapter {
    static func item(_ friend: FriendDTO) -> DPFriendTagItem {
        DPFriendTagItem(
            id: friend.id,
            name: friend.name,
            team: friend.team,
            hasProfilePhoto: friend.hasProfilePhoto,
            profilePhotoVersion: friend.profilePhotoVersion,
            isFamily: friend.isFamily,
            displayOrder: friend.displayOrder
        )
    }

    static func item(_ member: MemberPreviewDTO) -> DPFriendTagItem? {
        guard let id = member.id else { return nil }
        return DPFriendTagItem(
            id: id,
            name: member.name,
            team: member.team,
            hasProfilePhoto: member.hasProfilePhoto,
            profilePhotoVersion: member.profilePhotoVersion
        )
    }
}


struct TodoFormSheet: View {
    let titleKey: String
    let friends: [FriendDTO]
    let preservedTags: [MemberPreviewDTO]
    let preservedAssignees: [MemberPreviewDTO]
    let accountID: MemberID?
    let sessionGeneration: UInt64?
    let isSaving: Bool
    let maximumHeight: CGFloat?
    let dismissAction: (() -> Void)?
    /// Set when the form is nested in another modal (edit from the detail): `<`, the
    /// footer cancel and outside requests return there, while X runs `dismissAction`.
    let backAction: (() -> Void)?
    let savedDismissAction: (() -> Void)?
    let dismissRequest: Int
    let onBusyChange: (Bool) -> Void
    let save: (TodoDraft) async -> Bool
    let showsStatusSelection: Bool

    @ObservedObject var model: TodoViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dpAccountProfilePhoto) private var accountPhoto
    @State private var draft: TodoDraft
    /// The dismissal baseline is pinned to the same snapshot that seeded `draft` and
    /// `attachmentModel`. Presenters rebuild `initialDraft` on every render, so reading it
    /// directly would let an unrelated re-render redefine "unchanged" and mark an untouched
    /// form dirty.
    @State private var baselineDraft: TodoDraft
    @State private var baselineAttachmentIDs: [AttachmentID]
    @State private var didSave = false
    @State private var showsDiscardConfirmation = false
    @State private var isDiscarding = false
    @State private var dismissFormAfterDiscard = false
    @State private var pendingExit: TodoFormExit = .back
    @State private var isSubmitting = false
    @State private var saveFailureKey: String?
    @State private var isTitleEdited = false
    @State private var isTitleTouched = false
    @StateObject private var attachmentModel: AttachmentPickerModel
    /// Keep the authentication context from the presentation that created the
    /// attachment session. SwiftUI may render this form again after the
    /// session changes, but a late disappearance must never reschedule the old
    /// session with the new credentials.
    @State private var boundAccountID: MemberID?
    @State private var boundSessionGeneration: UInt64?
    @FocusState private var focusedField: TodoFormField?
    @State private var isTagSearchFocused = false
    @State private var isStatusMenuPresented = false
    @State private var isDueDateCalendarOpen = false

    init(
        titleKey: String,
        initialDraft: TodoDraft,
        friends: [FriendDTO],
        model: TodoViewModel,
        targetTodoID: String?,
        existingAttachments: [AttachmentDTO],
        preservedTags: [MemberPreviewDTO] = [],
        preservedAssignees: [MemberPreviewDTO] = [],
        accountID: MemberID? = nil,
        sessionGeneration: UInt64? = nil,
        isSaving: Bool,
        maximumHeight: CGFloat? = nil,
        dismissAction: (() -> Void)? = nil,
        backAction: (() -> Void)? = nil,
        savedDismissAction: (() -> Void)? = nil,
        dismissRequest: Int = 0,
        onBusyChange: @escaping (Bool) -> Void = { _ in },
        save: @escaping (TodoDraft) async -> Bool
    ) {
        self.titleKey = titleKey
        self.friends = friends
        self.preservedTags = preservedTags
        self.preservedAssignees = preservedAssignees
        self.accountID = accountID
        self.sessionGeneration = sessionGeneration
        self.model = model
        self.isSaving = isSaving
        self.maximumHeight = maximumHeight
        self.dismissAction = dismissAction
        self.backAction = backAction
        self.savedDismissAction = savedDismissAction
        self.dismissRequest = dismissRequest
        self.onBusyChange = onBusyChange
        self.save = save
        self.showsStatusSelection = TodoFormStatusSelectionPolicy.isVisible(
            targetTodoID: targetTodoID
        )
        _draft = State(initialValue: initialDraft)
        _baselineDraft = State(initialValue: initialDraft)
        _baselineAttachmentIDs = State(initialValue: existingAttachments.map(\.id))
        _boundAccountID = State(initialValue: accountID)
        _boundSessionGeneration = State(initialValue: sessionGeneration)
        _attachmentModel = StateObject(
            wrappedValue: AttachmentPickerModel(
                contextType: .todo,
                targetContextId: targetTodoID,
                existingAttachments: existingAttachments
            )
        )
    }

    /// `DPModalOverlay` always measures the height available to the panel; the fallback
    /// keeps the panel bounded when a presenter provides no measurement.
    private var maximumPanelHeight: CGFloat {
        min(maximumHeight.map { $0 * TodoModalLayout.maximumPanelHeightRatio } ?? .infinity, 786)
    }

    /// An open due-date calendar outranks everything: it grows below the fold the moment it
    /// opens. The tag search field belongs to `DPFriendTagSelector`, so it never appears in
    /// `focusedField`; fall back to it only when no field of this sheet holds focus.
    private var scrollTarget: TodoFormField? {
        if isDueDateCalendarOpen { return .dueDate }
        return focusedField ?? (isTagSearchFocused ? .tags : nil)
    }

    var body: some View {
        DPModalPanel(
            maximumPanelHeight: maximumPanelHeight,
            scrollTarget: scrollTarget
        ) {
            formHeader
        } content: {
            formContent
        } footer: {
            formFooter
        }
        .interactiveDismissDisabled(isOperationallyBusy || isDirty)
        .onChange(of: isBusy) { _, value in onBusyChange(value) }
        .onChange(of: dismissRequest) { _, _ in requestDismissal(.back) }
        .onChange(of: draft) { _, _ in saveFailureKey = nil }
        .onAppear { onBusyChange(isBusy) }
        .onDisappear {
            guard !showsDiscardConfirmation else { return }
            onBusyChange(false)
            guard !didSave else { return }
            model.scheduleAttachmentDiscard(
                for: attachmentModel,
                accountID: boundAccountID,
                sessionGeneration: boundSessionGeneration
            )
        }
        .fullScreenCover(isPresented: $showsDiscardConfirmation) {
            DPModalOverlay(
                maximumContentWidth: DPConfirmationPanel.maximumWidth,
                onDismiss: { finishDiscardConfirmationDismissal() },
                canDismiss: TodoConfirmationPolicy.canDismiss(
                    isConfirming: isDiscarding,
                    isSaving: isDiscardConfirmationSaving
                ),
                // The destructive confirmation button already acknowledges its
                // press; avoid a second haptic as the panel closes.
                dismissHaptic: nil
            ) { availableSize, confirmationDismiss in
                DPConfirmationPanel(
                    title: todoLocalized("todo.confirm.discardTitle"),
                    message: todoLocalized("todo.confirm.discardMessage"),
                    confirmTitle: todoLocalized("todo.confirm.discardAction"),
                    cancelTitle: todoLocalized("common.cancel"),
                    isDestructive: true,
                    isWorking: isDiscarding || isDiscardConfirmationSaving,
                    maximumHeight: availableSize.height,
                    cancel: confirmationDismiss,
                    confirm: { confirmDiscard(dismissConfirmation: confirmationDismiss) }
                )
            }
        }
        .todoErrorAlert(model)
    }

    private var formHeader: some View {
        DPModalHeader(
            Text(todoLocalized(titleKey)),
            onBack: headerBackAction,
            isBackDisabled: isOperationallyBusy,
            isCloseDisabled: isOperationallyBusy,
            onClose: { requestDismissal(.close) }
        )
    }

    /// The footer cancel already ticks through `DPOutlineButtonStyle`; the header's plain
    /// chevron gives the same single routine impact here, so `backAction` stays silent.
    /// The X stays silent like every other `DPModalHeader` close.
    private var headerBackAction: (() -> Void)? {
        guard backAction != nil else { return nil }
        return backFromHeader
    }

    private func backFromHeader() {
        model.emitHaptic(.routine)
        requestDismissal(.back)
    }

    private var formContent: some View {
        VStack(alignment: .leading, spacing: DPSpacing.compact) {
            titleField
                .id(TodoFormField.title)

            TodoFormSection(title: todoLocalized("todo.field.content")) {
                TextEditor(text: $draft.content)
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textPrimary)
                    .scrollContentBackground(.hidden)
                    .focused($focusedField, equals: .content)
                    .frame(height: 104)
                    .dpInputChrome(isFocused: focusedField == .content)
                    .overlay(alignment: .topLeading) {
                        if draft.content.isEmpty {
                            Text(todoLocalized("todo.field.content"))
                                .font(DPTypography.body)
                                .foregroundStyle(DPColor.textPlaceholder)
                                .padding(.leading, DPChrome.inputHorizontalPadding + 4)
                                .padding(.top, DPChrome.inputVerticalPadding + 7)
                                .allowsHitTesting(false)
                        }
                    }
            }
            .id(TodoFormField.content)

            TodoFormSection(title: todoLocalized("todo.field.dueDate")) {
                VStack(alignment: .leading, spacing: DPSpacing.small) {
                    HStack(spacing: DPSpacing.small) {
                        Label(todoLocalized("todo.field.setDueDate"), systemImage: "calendar")
                            .font(DPTypography.supporting)
                            .foregroundStyle(DPColor.textSecondary)
                        Spacer(minLength: DPSpacing.small)

                        Toggle("", isOn: $draft.hasDueDate)
                            .labelsHidden()
                            .tint(DPColor.accent)
                            .accessibilityLabel(todoLocalized("todo.field.setDueDate"))
                    }
                    .frame(minHeight: DPSize.minimumTouchTarget)
                    .onChange(of: draft.hasDueDate) { _, hasDueDate in
                        if !hasDueDate { isDueDateCalendarOpen = false }
                        model.emitHaptic(.selection)
                    }

                    // The field gets the whole row so every part of the box opens the calendar,
                    // and the calendar it expands has the width its seven columns need.
                    if draft.hasDueDate {
                        DPDateField(
                            value: $draft.dueDay,
                            fieldName: todoLocalized("todo.field.dueDate"),
                            rowHeight: DPSize.minimumTouchTarget,
                            expansion: $isDueDateCalendarOpen,
                            accessibilityIdentifier: "todo.form.dueDate"
                        )
                        .disabled(isBusy)
                    }
                }
                // The calendar needs the height the keyboard is holding.
                .onChange(of: isDueDateCalendarOpen) { _, isOpen in
                    if isOpen { focusedField = nil }
                }
            }
            .id(TodoFormField.dueDate)

            if showsTagSelector {
                TodoFormSection(title: todoLocalized("todo.field.tags")) {
                    DPFriendTagSelector(
                        items: tagSelectorItems,
                        preservedItems: tagSelectorPreservedItems,
                        selection: $draft.taggedFriendIDs,
                        disabled: isBusy,
                        isSearchFocused: $isTagSearchFocused,
                        appearance: .flat
                    )
                }
                .id(TodoFormField.tags)
            }

            if !assigneeCandidates.isEmpty {
                TodoFormSection(title: todoLocalized("todo.field.assignees")) {
                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        TodoAssigneePicker(
                            candidates: assigneeCandidates,
                            selectedIDs: draft.assigneeIDs,
                            accountID: accountID,
                            disabled: isBusy
                        ) { id, assigned in
                            if assigned {
                                draft.assigneeIDs.insert(id)
                            } else {
                                draft.assigneeIDs.remove(id)
                            }
                        }
                        if showsTagSelector && draft.taggedFriendIDs.isEmpty {
                            Text(todoLocalized("todo.field.assigneeTagHint"))
                                .font(DPTypography.caption)
                                .foregroundStyle(DPColor.textMuted)
                        }
                    }
                }
                .sensoryFeedback(trigger: assigneeFeedbackState) { previous, current in
                    TodoAssigneeFeedback.feedback(isEnabled: !isBusy, previous: previous, current: current)
                }
            }

            TodoFormSection(title: todoLocalized("todo.label.attachments")) {
                AttachmentPicker(model: attachmentModel)
            }
        }
        .padding(.horizontal, DPSpacing.medium)
        .padding(.vertical, DPSpacing.compact)
    }

    private var assigneeCandidates: [TodoAssigneeCandidate] {
        TodoAssigneeCandidates.form(
            accountID: accountID,
            accountPhoto: accountPhoto,
            taggedIDs: draft.taggedFriendIDs,
            friends: friends,
            preservedTags: preservedTags,
            preservedAssignees: preservedAssignees
        )
    }

    private var tagSelectorItems: [DPFriendTagItem] {
        friends.map(TodoFriendTagAdapter.item)
    }

    private var tagSelectorPreservedItems: [DPFriendTagItem] {
        preservedTags.compactMap(TodoFriendTagAdapter.item)
    }

    private var showsTagSelector: Bool {
        !tagSelectorItems.isEmpty || !tagSelectorPreservedItems.isEmpty
    }

    private var assigneeFeedbackState: TodoAssigneeFeedbackState {
        TodoAssigneeFeedbackState(
            assigneeIDs: draft.assigneeIDs,
            taggedFriendIDs: draft.taggedFriendIDs,
            showsTagSelector: showsTagSelector
        )
    }

    private var titleField: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            HStack(spacing: DPSpacing.extraSmall) {
                Text(todoLocalized("todo.field.title"))
                    .font(DPFont.bold(size: 14, relativeTo: .subheadline))
                    .foregroundStyle(DPColor.textSecondary)
                if showsStatusSelection {
                    Text(verbatim: "*")
                        .foregroundStyle(DPColor.danger)
                }
                Spacer(minLength: DPSpacing.small)
                Text(verbatim: "\(draft.title.count)/50")
                    .font(DPTypography.caption)
                    .foregroundStyle(draft.title.count > 50 ? DPColor.danger : DPColor.textMuted)
            }

            // The header above spans the whole row, so its counter ends where the row does;
            // the status picker shares the field's line under it.
            HStack(spacing: DPSpacing.small) {
                TextField("", text: $draft.title, prompt: Text(todoLocalized("todo.field.title")))
                    .textInputAutocapitalization(.sentences)
                    .focused($focusedField, equals: .title)
                    .accessibilityIdentifier("todo.form.title")
                    .dpInputChrome(
                        isFocused: focusedField == .title,
                        isInvalid: isTitleTouched && draft.title.count > 50
                    )
                    .onChange(of: draft.title) { _, title in
                        isTitleEdited = true
                        if title.isEmpty { isTitleTouched = true }
                    }
                    .onChange(of: focusedField) { previous, _ in
                        if previous == .title, isTitleEdited { isTitleTouched = true }
                    }

                if showsStatusSelection {
                    statusPicker
                        .frame(width: 132)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusPicker: some View {
        let selectedStatus = TodoStatus.boardStatuses.contains(draft.status)
            ? draft.status
            : .todo

        return Button {
            guard !isBusy else { return }
            isStatusMenuPresented.toggle()
        } label: {
            HStack(spacing: DPSpacing.extraSmall) {
                Image(systemName: selectedStatus.systemImage)
                    .font(.system(size: DPSize.iconSmall, weight: .semibold))
                Text(todoLocalized(selectedStatus.titleKey))
                    .font(DPFont.bold(size: 13, relativeTo: .subheadline))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(selectedStatus.color)
            .padding(.horizontal, DPSpacing.small)
            .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget, alignment: .leading)
            .background(selectedStatus.softColor)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(selectedStatus.color, lineWidth: DPChrome.borderWidth)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(
            isPresented: $isStatusMenuPresented,
            attachmentAnchor: .rect(.bounds),
            arrowEdge: .top
        ) {
            VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                ForEach(TodoStatus.boardStatuses, id: \.rawValue) { status in
                    Button {
                        selectStatus(status)
                    } label: {
                        HStack(spacing: DPSpacing.small) {
                            Image(systemName: status.systemImage)
                                .font(.system(size: DPSize.iconSmall, weight: .semibold))
                                .foregroundStyle(status.color)
                            Text(todoLocalized(status.titleKey))
                                .font(DPTypography.label)
                                .foregroundStyle(status.color)
                            Spacer(minLength: 0)
                            if selectedStatus == status {
                                Image(systemName: "checkmark")
                                    .font(.system(size: DPSize.iconSmall, weight: .bold))
                                    .foregroundStyle(status.color)
                            }
                        }
                        .padding(.horizontal, DPSpacing.small)
                        .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget, alignment: .leading)
                        .background(
                            selectedStatus == status
                                ? status.softColor
                                : DPColor.backgroundCard
                        )
                        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("todo.form.status.\(status.rawValue.lowercased())")
                }
            }
            .padding(DPSpacing.small)
            .frame(width: 192)
            .background(DPColor.backgroundCard)
            .presentationCompactAdaptation(.popover)
        }
        .accessibilityLabel(todoLocalized("todo.field.status"))
        .accessibilityValue(todoLocalized(selectedStatus.titleKey))
        .accessibilityIdentifier("todo.form.status")
    }

    private func selectStatus(_ status: TodoStatus) {
        isStatusMenuPresented = false
        guard showsStatusSelection, draft.status != status else { return }
        draft.status = status
        model.emitHaptic(.selection)
    }

    private var formFooter: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            if let saveFailureKey {
                DPInlineErrorMessage(todoLocalized(saveFailureKey))
            }
            formFooterButtons
        }
        .padding(DPSpacing.compact)
        .safeAreaPadding(.bottom, DPSpacing.extraSmall)
    }

    private var formFooterButtons: some View {
        HStack(spacing: DPSpacing.small) {
            Button {
                requestDismissal(.back)
            } label: {
                Text(todoLocalized("common.cancel"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(DPOutlineButtonStyle())
            .disabled(isOperationallyBusy)
            .accessibilityIdentifier("todo.form.cancel")

            Button {
                submit()
            } label: {
                Text(todoLocalized("common.save"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(DPPrimaryButtonStyle())
            .disabled(!draft.canSave || isOperationallyBusy)
        }
    }

    private func requestDismissal(_ exit: TodoFormExit) {
        switch TodoFormDismissalPolicy.action(isDirty: isDirty, isBusy: isOperationallyBusy) {
        case .dismiss:
            dismissForm(saved: false, exit: exit)
        case .confirmDiscard:
            pendingExit = exit
            showsDiscardConfirmation = true
        case .ignore:
            break
        }
    }

    private func confirmDiscard(dismissConfirmation: @escaping () -> Void) {
        guard TodoConfirmationPolicy.canBegin(
            isConfirming: isDiscarding,
            isSaving: isDiscardConfirmationSaving
        ) else { return }
        isDiscarding = true
        onBusyChange(true)
        Task {
            let discarded = await attachmentModel.discard()
            isDiscarding = false
            if discarded {
                dismissFormAfterDiscard = true
                await Task.yield()
                dismissConfirmation()
            } else {
                onBusyChange(isBusy)
            }
        }
    }

    private func finishDiscardConfirmationDismissal() {
        showsDiscardConfirmation = false
        guard dismissFormAfterDiscard else { return }
        dismissFormAfterDiscard = false
        onBusyChange(isBusy)
        Task {
            await Task.yield()
            dismissForm(saved: false, exit: pendingExit)
        }
    }

    private func submit() {
        guard TodoFormSubmissionPolicy.canBegin(
            isSubmitting: isSubmitting,
            canSave: draft.canSave,
            isBusy: isOperationallyBusy
        ) else { return }
        isSubmitting = true
        saveFailureKey = nil
        onBusyChange(true)
        Task {
            guard let attachments = await attachmentModel.resultForSave() else {
                isSubmitting = false
                onBusyChange(isBusy)
                return
            }
            var submission = draft
            submission.attachmentSessionId = attachments.attachmentSessionId
            submission.orderedAttachmentIDs = attachments.orderedAttachmentIds
            if await save(submission) {
                didSave = true
                onBusyChange(false)
                await Task.yield()
                dismissForm(saved: true)
            } else {
                // A save failure stays inline in this form's footer with the input
                // intact. Taking the key in the same main-actor turn that set it keeps
                // the alert presenters bound to `errorKey` from showing it too.
                saveFailureKey = model.errorKey
                model.errorKey = nil
                isSubmitting = false
                onBusyChange(isBusy)
            }
        }
    }

    private var isDirty: Bool {
        !didSave && TodoFormDismissalPolicy.isDirty(
            initialDraft: baselineDraft,
            draft: draft,
            initialAttachmentIDs: baselineAttachmentIDs,
            attachmentIDs: attachmentModel.attachments.map(\.id),
            hasAttachmentSession: attachmentModel.attachmentSessionId != nil
        )
    }

    private var isOperationallyBusy: Bool {
        isSubmitting
            || dismissFormAfterDiscard
            || (!didSave && (isSaving || attachmentModel.isBusy || isDiscarding))
    }

    private var isBusy: Bool {
        isOperationallyBusy
    }

    private var isDiscardConfirmationSaving: Bool {
        isSubmitting || isSaving || attachmentModel.isBusy
    }

    private func dismissForm(saved: Bool, exit: TodoFormExit = .close) {
        if saved, let savedDismissAction {
            savedDismissAction()
        } else if !saved, exit == .back, let backAction {
            backAction()
        } else if !saved, let dismissAction {
            dismissAction()
        } else {
            dismiss()
        }
    }
}

/// `.back` is `<`, the footer cancel and outside requests; `.close` is the header X.
private enum TodoFormExit { case back, close }

private enum TodoFormField: Hashable {
    case title
    case content
    case dueDate
    case tags
}

private struct TodoFormSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            Text(title)
                .font(DPFont.bold(size: 14, relativeTo: .subheadline))
                .foregroundStyle(DPColor.textSecondary)
            content
        }
    }
}

private struct TodoErrorAlertModifier: ViewModifier {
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
    func todoErrorAlert(_ model: TodoViewModel) -> some View {
        modifier(TodoErrorAlertModifier(model: model))
    }
}

extension TodoStatus {
    nonisolated static let boardStatuses: [TodoStatus] = [.todo, .inProgress, .done]

    var titleKey: String {
        switch self {
        case .todo: "todo.status.todo"
        case .inProgress: "todo.status.inProgress"
        case .done: "todo.status.done"
        case .unknown: "todo.status.unknown"
        }
    }

    nonisolated var shortTitleKey: String {
        switch self {
        case .todo: "todo.statusShort.todo"
        case .inProgress: "todo.statusShort.inProgress"
        case .done: "todo.statusShort.done"
        case .unknown: "todo.status.unknown"
        }
    }

    var systemImage: String {
        switch self {
        case .todo: "list.bullet"
        case .inProgress: "clock"
        case .done: "checkmark.circle"
        case .unknown: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .todo: DPColor.accent
        case .inProgress: DPColor.warning
        case .done: DPColor.success
        case .unknown: DPColor.textMuted
        }
    }

    var softColor: Color {
        switch self {
        case .todo: DPColor.backgroundTertiary
        case .inProgress: DPColor.warningSoft
        case .done: DPColor.successSoft
        case .unknown: DPColor.backgroundTertiary
        }
    }
}
