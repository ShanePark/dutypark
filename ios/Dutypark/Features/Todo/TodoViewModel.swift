import Combine
import CryptoKit
import Foundation

@MainActor
final class TodoViewModel: ObservableObject {
    @Published private(set) var board: TodoBoardDTO?
    @Published private(set) var friends: [FriendDTO] = []
    @Published private(set) var attachmentsByTodoID: [TodoID: [AttachmentDTO]] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var isSaving = false
    @Published var selectedStatus: TodoStatus = .inProgress
    @Published var errorKey: String?
    /// While true, every mutation is disabled except creating a plain Todo.
    @Published private(set) var isOffline = false
    @Published private(set) var isShowingCachedData = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var pendingOperationCount = 0

    var isStale: Bool { isShowingCachedData }
    var hasPendingWrites: Bool { pendingOperationCount > 0 }
    var isOfflineMode: Bool { isOffline }
    var cacheStoredAt: Date? { lastSyncedAt }
    var pendingTodoCount: Int { pendingOperationCount }

    /// A model that never bound a session counts as online, so screens that can show a cached item
    /// without loading the board must bind one explicitly.
    var canPerformOnlineMutations: Bool {
        guard !isOffline else { return false }
        guard hasBoundSessionContext else { return true }
        return accountID != nil && sessionAvailability == .online
    }

    private let repository: any TodoRepository
    private let contentFilter: ContentFilterStore
    private let hapticCenter: DPHapticCenter
    private let cache: any OfflineCacheProviding
    private let outbox: any OfflineOutboxProviding
    private let recoveryDelays: [Duration]
    private let recoverySleep: @Sendable (Duration) async throws -> Void
    private let syncQueuedOutbox: @MainActor @Sendable (MemberID) async -> Void
    private let attachmentDiscardCoordinator: TodoAttachmentDiscardCoordinator
    private var accountID: MemberID?
    private var sessionGeneration: UInt64?
    private var sessionAvailability: SessionAvailability?
    private var hasBoundSessionContext = false
    /// False while the board may hold only Todos patched in by a detail-only model. Such a partial
    /// board must not be saved as the account's full-board cache.
    private var hasLoadedCompleteBoard = false
    private var recoveryTask: Task<Void, Never>?
    private var recoveryGeneration = 0
    private var boardRequestGeneration = 0
    private var loadingRequestGeneration: Int?

    init(
        repository: any TodoRepository = TodoAPIRepository(),
        contentFilter: ContentFilterStore = .shared,
        hapticCenter: DPHapticCenter = .shared,
        cache: any OfflineCacheProviding = OfflineCacheStore.shared,
        outbox: any OfflineOutboxProviding = OfflineOutboxStore.shared,
        recoveryDelays: [Duration] = [.seconds(2), .seconds(5), .seconds(15), .seconds(30)],
        recoverySleep: @escaping @Sendable (Duration) async throws -> Void = { duration in
            try await Task.sleep(for: duration)
        },
        syncQueuedOutbox: @escaping @MainActor @Sendable (MemberID) async -> Void = { accountID in
            await OfflineSyncCoordinator.shared.synchronize(accountID: accountID)
        },
        attachmentDiscardCoordinator: TodoAttachmentDiscardCoordinator? = nil
    ) {
        self.repository = repository
        self.contentFilter = contentFilter
        self.hapticCenter = hapticCenter
        self.cache = cache
        self.outbox = outbox
        self.recoveryDelays = recoveryDelays
        self.recoverySleep = recoverySleep
        self.syncQueuedOutbox = syncQueuedOutbox
        self.attachmentDiscardCoordinator = attachmentDiscardCoordinator ?? .shared
    }

    deinit {
        recoveryTask?.cancel()
    }

    @discardableResult
    func emitHaptic(_ kind: DPHapticKind) -> DPHapticEvent {
        hapticCenter.emit(kind)
    }

    func scheduleAttachmentDiscard(
        for attachmentModel: AttachmentPickerModel,
        accountID: MemberID?,
        sessionGeneration: UInt64?
    ) {
        guard let accountID,
              accountID > 0,
              let sessionGeneration
        else { return }
        attachmentDiscardCoordinator.schedule(
            model: attachmentModel,
            accountID: accountID,
            sessionGeneration: sessionGeneration
        )
    }

    func retryPendingAttachmentDiscards() {
        guard sessionAvailability?.isOffline != true,
              let accountID,
              accountID > 0,
              let sessionGeneration
        else { return }
        attachmentDiscardCoordinator.retryPending(
            accountID: accountID,
            sessionGeneration: sessionGeneration
        )
    }

    var selectedTodos: [TodoDTO] {
        todos(for: selectedStatus)
    }

    func todos(for status: TodoStatus) -> [TodoDTO] {
        guard let board else { return [] }
        return switch status {
        case .todo: board.todo
        case .inProgress: board.inProgress
        case .done: board.done
        case .unknown: []
        }
    }

    func count(for status: TodoStatus) -> Int {
        guard let counts = board?.counts else { return 0 }
        return switch status {
        case .todo: counts.todo
        case .inProgress: counts.inProgress
        case .done: counts.done
        case .unknown: 0
        }
    }

    /// Also selects the Todo's column. The board must already be loaded.
    func open(todoID: TodoID) -> TodoDTO? {
        for status in [TodoStatus.todo, .inProgress, .done] {
            if let todo = todos(for: status).first(where: { $0.uuid == todoID }) {
                selectedStatus = status
                return todo
            }
        }
        return nil
    }

    func load(
        accountID: MemberID? = nil,
        availability: SessionAvailability? = nil,
        sessionGeneration: UInt64? = nil
    ) async {
        guard !isLoading else { return }
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-authenticated") {
            loadUITestingFixture()
            return
        }
#endif
        if let accountID {
            setAccountID(accountID, sessionGeneration: sessionGeneration)
        }
        if let availability {
            sessionAvailability = availability
            if availability.isOffline {
                isOffline = true
            }
        }
        retryPendingAttachmentDiscards()
        let requestGeneration = beginBoardRequest()
        isLoading = true
        loadingRequestGeneration = requestGeneration
        defer {
            finishLoading(requestGeneration)
        }
        await fetchBoardAndFriends(requestGeneration: requestGeneration)
    }

    func refresh(
        accountID: MemberID? = nil,
        availability: SessionAvailability? = nil,
        sessionGeneration: UInt64? = nil
    ) async {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-authenticated") {
            loadUITestingFixture()
            return
        }
#endif
        if let accountID {
            setAccountID(accountID, sessionGeneration: sessionGeneration)
        }
        if let availability {
            sessionAvailability = availability
            if availability.isOffline {
                isOffline = true
            }
        }
        retryPendingAttachmentDiscards()
        let requestGeneration = beginBoardRequest()
        isLoading = true
        loadingRequestGeneration = requestGeneration
        defer {
            finishLoading(requestGeneration)
        }
        await fetchBoardAndFriends(requestGeneration: requestGeneration)
    }

    /// Reloads the board so provisional cards are replaced by their server versions.
    func refreshAfterSync(
        accountID: MemberID? = nil,
        availability: SessionAvailability? = nil
    ) async {
        await refresh(
            accountID: accountID ?? self.accountID,
            // A completed sync proves the transport works, so leave the cached-only branch.
            availability: availability ?? .online,
            sessionGeneration: sessionGeneration
        )
    }

    /// Emits no haptic: the background sync is not a direct user action.
    func handleOfflineSyncCompleted(accountID: MemberID? = nil) async {
        guard let accountID = accountID ?? self.accountID else { return }
        await refreshAfterSync(accountID: accountID, availability: .online)
    }

    /// Stops the server-recovery loop. A later load can schedule a new one.
    func cancelRecovery() {
        recoveryGeneration &+= 1
        recoveryTask?.cancel()
        recoveryTask = nil
    }

    /// Binds a model that shows a cached Todo without loading the board, as Calendar does.
    func configureSession(
        accountID: MemberID?,
        availability: SessionAvailability,
        sessionGeneration: UInt64? = nil
    ) {
        let accountChanged = self.accountID != accountID
        let sessionChanged = self.sessionGeneration != sessionGeneration
        if accountChanged || sessionChanged {
            cancelRecovery()
            boardRequestGeneration &+= 1
            isLoading = false
            loadingRequestGeneration = nil
            self.accountID = accountID
            self.sessionGeneration = sessionGeneration
            attachmentsByTodoID.removeAll()
            board = nil
            hasLoadedCompleteBoard = false
            friends = []
            pendingOperationCount = 0
            lastSyncedAt = nil
            errorKey = nil
        }

        hasBoundSessionContext = true
        sessionAvailability = availability
        isOffline = availability.isOffline
        if availability == .online {
            isShowingCachedData = false
        }
    }

    private func setAccountID(_ accountID: MemberID, sessionGeneration: UInt64?) {
        let accountChanged = self.accountID != accountID
        let sessionChanged = self.sessionGeneration != sessionGeneration
        guard accountChanged || sessionChanged else { return }
        cancelRecovery()
        boardRequestGeneration &+= 1
        isLoading = false
        loadingRequestGeneration = nil
        self.accountID = accountID
        self.sessionGeneration = sessionGeneration
        hasLoadedCompleteBoard = false
    }

    private func beginBoardRequest() -> Int {
        boardRequestGeneration &+= 1
        cancelRecovery()
        return boardRequestGeneration
    }

    private func finishLoading(_ requestGeneration: Int) {
        guard loadingRequestGeneration == requestGeneration else { return }
        loadingRequestGeneration = nil
        isLoading = false
    }

    private func isCurrentBoardRequest(
        _ generation: Int,
        accountID: MemberID?,
        sessionGeneration: UInt64?
    ) -> Bool {
        !Task.isCancelled
            && generation == boardRequestGeneration
            && accountID == self.accountID
            && sessionGeneration == self.sessionGeneration
    }

    private func isCurrentMutation(
        requestGeneration: Int?,
        accountID: MemberID?,
        sessionGeneration: UInt64?
    ) -> Bool {
        guard let requestGeneration else { return true }
        return isCurrentBoardRequest(
            requestGeneration,
            accountID: accountID,
            sessionGeneration: sessionGeneration
        )
    }

    private func fetchBoardAndFriends(
        allowsRecoveryScheduling: Bool = true,
        requestGeneration: Int
    ) async {
        let currentAccountID = accountID
        let currentSessionGeneration = sessionGeneration
        guard isCurrentBoardRequest(
            requestGeneration,
            accountID: currentAccountID,
            sessionGeneration: currentSessionGeneration
        ) else { return }
        let cachedAccount: OfflineAccountSnapshot?
        if let currentAccountID {
            cachedAccount = await cache.loadAccount(memberID: currentAccountID)
        } else {
            cachedAccount = nil
        }
        guard isCurrentBoardRequest(
            requestGeneration,
            accountID: currentAccountID,
            sessionGeneration: currentSessionGeneration
        ) else { return }

        if sessionAvailability?.isOffline == true {
            guard let currentAccountID else {
                board = nil
                hasLoadedCompleteBoard = false
                isShowingCachedData = false
                lastSyncedAt = nil
                errorKey = "todo.error.load"
                await refreshPendingOperationState(
                    requestGeneration: requestGeneration,
                    sessionGeneration: currentSessionGeneration
                )
                return
            }
            guard let cachedBoard = await cache.loadTodoBoard(accountID: currentAccountID) else {
                guard isCurrentBoardRequest(
                    requestGeneration,
                    accountID: currentAccountID,
                    sessionGeneration: currentSessionGeneration
                ) else { return }
                board = nil
                hasLoadedCompleteBoard = false
                isShowingCachedData = false
                lastSyncedAt = nil
                errorKey = "todo.error.load"
                await refreshPendingOperationState(
                    requestGeneration: requestGeneration,
                    sessionGeneration: currentSessionGeneration
                )
                return
            }
            guard isCurrentBoardRequest(
                requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: currentSessionGeneration
            ) else { return }
            board = boardWithValidIDs(cachedBoard)
            hasLoadedCompleteBoard = true
            friends = cachedAccount?.friends.sorted(by: friendOrder) ?? []
            isOffline = true
            isShowingCachedData = true
            lastSyncedAt = cachedAccount?.storedAt
            errorKey = nil
            await overlayQueuedTodos(
                accountID: currentAccountID,
                requestGeneration: requestGeneration,
                sessionGeneration: currentSessionGeneration
            )
            guard isCurrentBoardRequest(
                requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: currentSessionGeneration
            ) else { return }
            await saveCurrentBoardToCache(
                accountID: currentAccountID,
                requestGeneration: requestGeneration,
                sessionGeneration: currentSessionGeneration
            )
            selectNonemptyStatusIfNeeded()
            await refreshPendingOperationState(
                requestGeneration: requestGeneration,
                sessionGeneration: currentSessionGeneration
            )
            return
        }

        var usedFallback = false
        var boardLoaded = false
        do {
            let serverBoard = try await repository.fetchBoard()
            guard isCurrentBoardRequest(
                requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: currentSessionGeneration
            ) else { return }
            let validBoard = boardWithValidIDs(serverBoard)
            board = validBoard
            hasLoadedCompleteBoard = true
            boardLoaded = true
            isOffline = false
            isShowingCachedData = false
            lastSyncedAt = .now
            if let currentAccountID {
                try? await cache.saveTodoBoard(
                    accountID: currentAccountID,
                    board: validBoard,
                    now: .now
                )
                guard isCurrentBoardRequest(
                    requestGeneration,
                    accountID: currentAccountID,
                    sessionGeneration: currentSessionGeneration
                ) else { return }
            }
        } catch {
            guard isCurrentBoardRequest(
                requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: currentSessionGeneration
            ) else { return }
            guard isOfflineEligible(error), let currentAccountID else {
                errorKey = "todo.error.load"
                await refreshPendingOperationState(
                    requestGeneration: requestGeneration,
                    sessionGeneration: currentSessionGeneration
                )
                return
            }
            guard let cachedBoard = await cache.loadTodoBoard(accountID: currentAccountID) else {
                guard isCurrentBoardRequest(
                    requestGeneration,
                    accountID: currentAccountID,
                    sessionGeneration: currentSessionGeneration
                ) else { return }
                errorKey = "todo.error.load"
                await refreshPendingOperationState(
                    requestGeneration: requestGeneration,
                    sessionGeneration: currentSessionGeneration
                )
                return
            }
            guard isCurrentBoardRequest(
                requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: currentSessionGeneration
            ) else { return }
            board = boardWithValidIDs(cachedBoard)
            hasLoadedCompleteBoard = true
            boardLoaded = true
            usedFallback = true
            isOffline = true
            isShowingCachedData = true
            lastSyncedAt = cachedAccount?.storedAt
            errorKey = nil
            selectNonemptyStatusIfNeeded()
        }

        guard boardLoaded else {
            errorKey = "todo.error.load"
            await refreshPendingOperationState()
            return
        }
        if let currentAccountID {
            await overlayQueuedTodos(
                accountID: currentAccountID,
                requestGeneration: requestGeneration,
                sessionGeneration: currentSessionGeneration
            )
            guard isCurrentBoardRequest(
                requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: currentSessionGeneration
            ) else { return }
            await saveCurrentBoardToCache(
                accountID: currentAccountID,
                requestGeneration: requestGeneration,
                sessionGeneration: currentSessionGeneration
            )
        }
        guard isCurrentBoardRequest(
            requestGeneration,
            accountID: currentAccountID,
            sessionGeneration: currentSessionGeneration
        ) else { return }
        selectNonemptyStatusIfNeeded()

        do {
            let serverFriends = try await repository.fetchFriends()
            guard isCurrentBoardRequest(
                requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: currentSessionGeneration
            ) else { return }
            friends = serverFriends.sorted(by: friendOrder)
            if let cachedAccount {
                let updated = OfflineAccountSnapshot(
                    memberID: cachedAccount.memberID,
                    profile: cachedAccount.profile,
                    friends: friends,
                    dDays: cachedAccount.dDays,
                    team: cachedAccount.team,
                    storedAt: .now
                )
                try? await cache.saveAccount(updated)
                guard isCurrentBoardRequest(
                    requestGeneration,
                    accountID: currentAccountID,
                    sessionGeneration: currentSessionGeneration
                ) else { return }
            }
        } catch {
            guard isCurrentBoardRequest(
                requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: currentSessionGeneration
            ) else { return }
            if isOfflineEligible(error), let cachedAccount {
                friends = cachedAccount.friends.sorted(by: friendOrder)
                usedFallback = true
                isOffline = true
                isShowingCachedData = true
                lastSyncedAt = cachedAccount.storedAt
            } else {
                // The board stays usable; an empty friends list only disables tagging.
                friends = []
                // Do not return here: a fresh board must still clear a prior fallback
                // state and wake the outbox.
                if !usedFallback {
                    isOffline = false
                    isShowingCachedData = false
                }
                if !usedFallback {
                    errorKey = nil
                }
            }
        }

        guard isCurrentBoardRequest(
            requestGeneration,
            accountID: currentAccountID,
            sessionGeneration: currentSessionGeneration
        ) else { return }

        if !usedFallback {
            isOffline = false
            isShowingCachedData = false
            errorKey = nil
            if allowsRecoveryScheduling {
                cancelRecovery()
            }
            await syncQueuedOutboxIfNeeded(accountID: currentAccountID)
            guard isCurrentBoardRequest(
                requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: currentSessionGeneration
            ) else { return }
        } else if allowsRecoveryScheduling, let currentAccountID {
            scheduleRecovery(for: currentAccountID, requestGeneration: requestGeneration)
        }
        await refreshPendingOperationState(
            requestGeneration: requestGeneration,
            sessionGeneration: currentSessionGeneration
        )
    }

    func loadAttachments(for todo: TodoDTO) async {
        // Opening a cached detail offline must not turn this automatic preload into an error.
        guard canPerformOnlineMutations else { return }
        guard todo.hasAttachments, attachmentsByTodoID[todo.uuid] == nil else {
            if !todo.hasAttachments { attachmentsByTodoID[todo.uuid] = [] }
            return
        }
        do {
            attachmentsByTodoID[todo.uuid] = try await repository.fetchAttachments(todoID: todo.uuid)
        } catch {
            errorKey = "todo.error.attachments"
        }
    }

    func create(
        draft: TodoDraft,
        accountID: MemberID? = nil,
        availability: SessionAvailability? = nil,
        sessionGeneration: UInt64? = nil,
        refreshBoard: Bool = true
    ) async -> Bool {
        guard !isSaving else { return false }
        if let accountID {
            setAccountID(
                accountID,
                sessionGeneration: sessionGeneration ?? self.sessionGeneration
            )
        }
        if let availability {
            sessionAvailability = availability
            if availability.isOffline {
                isOffline = true
            }
        }
        guard !contentFilter.isBlocked(draft.title, draft.content) else {
            errorKey = "todo.error.contentFilter"
            emitHaptic(.error)
            return false
        }

        let currentAccountID = accountID ?? self.accountID
        let requestGeneration = boardRequestGeneration
        let requestSessionGeneration = self.sessionGeneration
        if isOffline && !draft.request().supportsOfflineCreate {
            errorKey = "todo.error.offlineUnsupported"
            emitHaptic(.warning)
            return false
        }

        isSaving = true
        defer { isSaving = false }
        // One ID for the whole attempt: if the transport fails, the outbox entry reuses it. The
        // server applies its content-based duplicate policy.
        let operationID = UUID()
        let request = draft.request()
        if isOffline {
            return await enqueueOfflineCreate(
                request,
                operationID: operationID,
                accountID: currentAccountID,
                triggerSync: sessionAvailability?.isOffline != true,
                requestGeneration: requestGeneration,
                sessionGeneration: requestSessionGeneration
            )
        }
        do {
            let created = try await repository.create(request)
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            guard created.hasValidUUID else {
                errorKey = "todo.error.create"
                emitHaptic(.error)
                return false
            }
            if refreshBoard {
                patchBoard(with: created)
                await saveCurrentBoardToCache(
                    accountID: currentAccountID,
                    requestGeneration: requestGeneration,
                    sessionGeneration: requestSessionGeneration
                )
            }
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            isOffline = false
            isShowingCachedData = false
            await refreshPendingOperationState(accountID: currentAccountID)
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            emitHaptic(.success)
            return true
        } catch let error {
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: currentAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            guard isCreateOfflineEligible(error) else {
                errorKey = "todo.error.create"
                emitHaptic(.error)
                return false
            }

            return await enqueueOfflineCreate(
                request,
                operationID: operationID,
                accountID: currentAccountID,
                triggerSync: true,
                requestGeneration: requestGeneration,
                sessionGeneration: requestSessionGeneration
            )
        }
    }

    func update(todo: TodoDTO, draft: TodoDraft) async -> Bool {
        guard ensureOnlineMutationAllowed() else { return false }
        guard !isSaving else { return false }
        guard !todo.hasAttachments || attachmentsByTodoID[todo.uuid] != nil else {
            errorKey = "todo.error.attachmentsRequired"
            emitHaptic(.warning)
            return false
        }
        guard !contentFilter.isBlocked(draft.title, draft.content) else {
            errorKey = "todo.error.contentFilter"
            emitHaptic(.error)
            return false
        }
        return await performMutation(errorKey: "todo.error.update", expectedTodoID: todo.uuid) {
            try await repository.update(
                id: todo.uuid,
                request: draft.request()
            )
        }
    }

    func delete(_ todo: TodoDTO) async -> Bool {
        guard ensureOnlineMutationAllowed() else { return false }
        return await performRemoval(todoID: todo.uuid, errorKey: "todo.error.delete") {
            try await repository.delete(id: todo.uuid)
        }
    }

    func complete(_ todo: TodoDTO) async -> Bool {
        guard ensureOnlineMutationAllowed() else { return false }
        return await performMutation(errorKey: "todo.error.status", expectedTodoID: todo.uuid) {
            try await repository.complete(id: todo.uuid)
        }
    }

    func reopen(_ todo: TodoDTO) async -> Bool {
        guard ensureOnlineMutationAllowed() else { return false }
        return await performMutation(errorKey: "todo.error.status", expectedTodoID: todo.uuid) {
            try await repository.reopen(id: todo.uuid)
        }
    }

    func move(_ todo: TodoDTO, to status: TodoStatus) async -> Bool {
        guard ensureOnlineMutationAllowed() else { return false }
        guard todo.status != status else { return true }
        return await performMutation(errorKey: "todo.error.status", expectedTodoID: todo.uuid) {
            try await repository.changeStatus(
                id: todo.uuid,
                request: TodoStatusChangeRequest(status: status, orderedIds: [])
            )
        }
    }

    @discardableResult
    func moveWithinSelectedColumn(_ todo: TodoDTO, offset: Int) async -> Bool {
        let items = selectedTodos
        guard let source = items.firstIndex(where: { $0.id == todo.id }) else { return false }
        let destination = source + offset
        guard items.indices.contains(destination) else { return false }
        let target = items[destination]
        return await drop(
            todoID: todo.uuid,
            into: selectedStatus,
            relativeTo: target.uuid,
            insertAfter: offset > 0
        )
    }

    /// Applies the order optimistically, then persists it. Owned and tagged cards deliberately
    /// share one ordering on each viewer's board.
    @discardableResult
    func drop(
        todoID: TodoID,
        into destinationStatus: TodoStatus,
        relativeTo targetTodoID: TodoID? = nil,
        insertAfter: Bool = false
    ) async -> Bool {
        guard ensureOnlineMutationAllowed() else { return false }
        guard !isSaving, let originalBoard = board else { return false }
        guard let sourceStatus = boardStatus(of: todoID, in: originalBoard) else { return false }
        let requestGeneration = boardRequestGeneration
        let requestAccountID = accountID
        let requestSessionGeneration = sessionGeneration

        if targetTodoID == todoID {
            return true
        }

        var columns = TodoBoardColumns(board: originalBoard)
        let movingTodo = columns.remove(todoID: todoID, from: sourceStatus)
        guard let movingTodo else { return false }

        let insertionIndex = columns.insertionIndex(
            in: destinationStatus,
            relativeTo: targetTodoID,
            insertAfter: insertAfter
        )
        columns.insert(
            movingTodo.updatingStatus(destinationStatus),
            in: destinationStatus,
            at: insertionIndex
        )

        let optimisticBoard = columns.board
        guard optimisticBoard != originalBoard else { return true }

        board = optimisticBoard
        selectedStatus = destinationStatus
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-todo-confirmations") {
            return true
        }
#endif
        isSaving = true
        defer { isSaving = false }

        do {
            let orderedIds = columns.todos(for: destinationStatus).map(\.uuid)
            if sourceStatus == destinationStatus {
                try await repository.updatePositions(
                    TodoPositionUpdateRequest(status: destinationStatus, orderedIds: orderedIds)
                )
            } else {
                let changed = try await repository.changeStatus(
                    id: todoID,
                    request: TodoStatusChangeRequest(
                        status: destinationStatus,
                        orderedIds: orderedIds
                    )
                )
                guard changed.hasValidUUID, changed.uuid == todoID else {
                    throw TodoMutationResponseError.malformedID
                }
            }
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            await saveCurrentBoardToCache(
                accountID: requestAccountID,
                requestGeneration: requestGeneration,
                sessionGeneration: requestSessionGeneration
            )
            return isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            )
        } catch {
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            board = originalBoard
            selectedStatus = sourceStatus
            errorKey = sourceStatus == destinationStatus
                ? "todo.error.reorder"
                : "todo.error.status"
            emitHaptic(.error)
            return false
        }
    }

    func leaveTag(_ todo: TodoDTO) async -> Bool {
        guard ensureOnlineMutationAllowed() else { return false }
        return await performRemoval(todoID: todo.uuid, errorKey: "todo.error.leaveTag") {
            try await repository.leaveTag(id: todo.uuid)
        }
    }

    /// An unchanged selection makes no request and stays silent.
    func replaceAssignees(todo: TodoDTO, ids: [MemberID]) async -> Bool {
        guard Set(ids) != Set(todo.assignees.compactMap(\.id)) else { return true }
        guard ensureOnlineMutationAllowed() else { return false }
        return await performMutation(errorKey: "todo.error.replaceAssignees", expectedTodoID: todo.uuid) {
            try await repository.replaceAssignees(id: todo.uuid, assigneeIDs: ids)
        }
    }

    @discardableResult
    func clearCompleted(todoIDs: [TodoID]) async -> TodoCompletedCleanupResponse? {
        guard !todoIDs.isEmpty, !isSaving else { return nil }
        guard ensureOnlineMutationAllowed() else { return nil }
        let requestGeneration = boardRequestGeneration
        let requestAccountID = accountID
        let requestSessionGeneration = sessionGeneration
        isSaving = true
        defer { isSaving = false }

        do {
            let response = try await repository.clearCompleted(todoIDs: todoIDs)
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return nil }

            let serverBoard = boardWithValidIDs(try await repository.fetchBoard())
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return nil }
            board = serverBoard
            hasLoadedCompleteBoard = true
            isOffline = false
            isShowingCachedData = false
            lastSyncedAt = .now
            let serverTodoIDs = Set(
                (serverBoard.todo + serverBoard.inProgress + serverBoard.done).map(\.uuid)
            )
            for todoID in todoIDs where !serverTodoIDs.contains(todoID) {
                attachmentsByTodoID[todoID] = nil
            }
            selectNonemptyStatusIfNeeded()
            await saveCurrentBoardToCache(
                accountID: requestAccountID,
                requestGeneration: requestGeneration,
                sessionGeneration: requestSessionGeneration
            )
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return nil }
            errorKey = nil
            emitHaptic(.success)
            return response
        } catch {
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return nil }
            errorKey = "todo.error.clearCompleted"
            emitHaptic(.error)
            return nil
        }
    }

    private func performMutation(
        errorKey: String,
        expectedTodoID: TodoID,
        operation: () async throws -> TodoDTO
    ) async -> Bool {
        guard !isSaving else { return false }
        let requestGeneration = boardRequestGeneration
        let requestAccountID = accountID
        let requestSessionGeneration = sessionGeneration
        isSaving = true
        defer { isSaving = false }
        do {
            let response = try await operation()
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            guard patchBoard(with: response, expectedID: expectedTodoID) else {
                self.errorKey = errorKey
                emitHaptic(.error)
                return false
            }
            await saveCurrentBoardToCache(
                accountID: requestAccountID,
                requestGeneration: requestGeneration,
                sessionGeneration: requestSessionGeneration
            )
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            emitHaptic(.success)
            return true
        } catch {
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            self.errorKey = errorKey
            emitHaptic(.error)
            return false
        }
    }

    private func performRemoval(
        todoID: TodoID,
        errorKey: String,
        operation: () async throws -> Void
    ) async -> Bool {
        guard !isSaving else { return false }
        let requestGeneration = boardRequestGeneration
        let requestAccountID = accountID
        let requestSessionGeneration = sessionGeneration
        isSaving = true
        defer { isSaving = false }
        do {
            try await operation()
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            removeFromBoard(todoID: todoID)
            attachmentsByTodoID[todoID] = nil
            await saveCurrentBoardToCache(
                accountID: requestAccountID,
                requestGeneration: requestGeneration,
                sessionGeneration: requestSessionGeneration
            )
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            emitHaptic(.success)
            return true
        } catch {
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: requestAccountID,
                sessionGeneration: requestSessionGeneration
            ) else { return false }
            self.errorKey = errorKey
            emitHaptic(.error)
            return false
        }
    }

    private func ensureOnlineMutationAllowed() -> Bool {
        guard canPerformOnlineMutations else {
            errorKey = "todo.error.offlineReadOnly"
            emitHaptic(.warning)
            return false
        }
        return true
    }

    private func scheduleRecovery(for accountID: MemberID, requestGeneration: Int) {
        guard accountID > 0, !recoveryDelays.isEmpty else { return }
        cancelRecovery()
        let generation = recoveryGeneration
        let delays = recoveryDelays
        let sleep = recoverySleep
        recoveryTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.recoveryGeneration == generation {
                    self.recoveryTask = nil
                }
            }

            for delay in delays {
                do {
                    try await sleep(delay)
                } catch {
                    return
                }
                guard let self,
                      self.recoveryGeneration == generation,
                      self.accountID == accountID,
                      self.boardRequestGeneration == requestGeneration
                else { return }

                // No haptic: the user did not start this request.
                await self.fetchBoardAndFriends(
                    allowsRecoveryScheduling: false,
                    requestGeneration: requestGeneration
                )
                guard self.recoveryGeneration == generation,
                      self.accountID == accountID,
                      self.boardRequestGeneration == requestGeneration
                else { return }
                if !self.isOffline && !self.isShowingCachedData { return }
            }
        }
    }

    private func syncQueuedOutboxIfNeeded(accountID: MemberID?) async {
        guard let accountID else { return }
        let hasPending = await outbox.entries(accountID: accountID).contains {
            $0.state == .pending
        }
        guard hasPending else { return }
        // Sync without waiting for a network path change: after a server outage the NWPath is
        // unchanged, and waiting for another transition would leave the queue stuck.
        await syncQueuedOutbox(accountID)
    }

    private func isOfflineEligible(_ error: Error) -> Bool {
        guard let error = error as? APIError else { return false }
        switch error {
        case .transport:
            return true
        case .server(let status, _), .serverWithDetails(let status, _, _):
            return status >= 500
        default:
            return false
        }
    }

    /// A 2xx with an empty or malformed body may have committed the Todo before decoding failed, so
    /// the same create request is kept for later reconciliation. The GET fallback stays strict.
    private func isCreateOfflineEligible(_ error: Error) -> Bool {
        guard let error = error as? APIError else { return false }
        switch error {
        case .transport, .invalidResponse, .decoding:
            return true
        case .server(let status, _), .serverWithDetails(let status, _, _):
            return status >= 500
        default:
            return false
        }
    }

    private func refreshPendingOperationState(
        accountID: MemberID? = nil,
        requestGeneration: Int? = nil,
        sessionGeneration: UInt64? = nil
    ) async {
        let expectedAccountID = accountID ?? self.accountID
        let expectedSessionGeneration = sessionGeneration ?? self.sessionGeneration
        guard let expectedAccountID else {
            pendingOperationCount = 0
            return
        }
        let pendingCount = await outbox.entries(accountID: expectedAccountID).filter {
            $0.state == .pending
        }.count
        guard self.accountID == expectedAccountID,
              self.sessionGeneration == expectedSessionGeneration,
              requestGeneration == nil || requestGeneration == boardRequestGeneration
        else { return }
        pendingOperationCount = pendingCount
    }

    private func saveCurrentBoardToCache(
        accountID: MemberID? = nil,
        requestGeneration: Int? = nil,
        sessionGeneration: UInt64? = nil
    ) async {
        let expectedAccountID = accountID ?? self.accountID
        let expectedSessionGeneration = sessionGeneration ?? self.sessionGeneration
        guard hasLoadedCompleteBoard,
              let expectedAccountID,
              self.accountID == expectedAccountID,
              self.sessionGeneration == expectedSessionGeneration,
              requestGeneration == nil || requestGeneration == boardRequestGeneration,
              let board
        else { return }
        try? await cache.saveTodoBoard(accountID: expectedAccountID, board: board, now: .now)
        guard self.accountID == expectedAccountID,
              self.sessionGeneration == expectedSessionGeneration,
              hasLoadedCompleteBoard,
              requestGeneration == nil || requestGeneration == boardRequestGeneration
        else { return }
        publishTodoWidgetSnapshot(
            accountID: expectedAccountID,
            board: board,
            sessionGeneration: expectedSessionGeneration,
            requestGeneration: requestGeneration
        )
    }

    private func publishTodoWidgetSnapshot(
        accountID: MemberID? = nil,
        board: TodoBoardDTO? = nil,
        updatedAt: Date = .now,
        sessionGeneration: UInt64? = nil,
        requestGeneration: Int? = nil
    ) {
        let expectedAccountID = accountID ?? self.accountID
        let expectedSessionGeneration = sessionGeneration ?? self.sessionGeneration
        guard hasLoadedCompleteBoard,
              let accountID = expectedAccountID,
              self.accountID == accountID,
              self.sessionGeneration == expectedSessionGeneration,
              let board = board ?? self.board,
              let sessionGeneration = expectedSessionGeneration,
              requestGeneration == nil || requestGeneration == boardRequestGeneration
        else { return }
        _ = DutyparkWidgetRefreshService.publishTodoBoard(
            accountID: accountID,
            board: board,
            updatedAt: updatedAt,
            sessionGeneration: sessionGeneration
        )
    }

    /// Adds queued creates from the outbox to the board, so their cards stay visible after a
    /// relaunch even if the cache write was interrupted.
    private func overlayQueuedTodos(
        accountID: MemberID,
        requestGeneration: Int,
        sessionGeneration: UInt64?
    ) async {
        guard isCurrentMutation(
            requestGeneration: requestGeneration,
            accountID: accountID,
            sessionGeneration: sessionGeneration
        ) else { return }
        let entries = await outbox.entries(accountID: accountID)
        guard isCurrentMutation(
            requestGeneration: requestGeneration,
            accountID: accountID,
            sessionGeneration: sessionGeneration
        ) else { return }
        for entry in entries {
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: accountID,
                sessionGeneration: sessionGeneration
            ) else { return }
            guard case .todoCreate(let request) = entry.payload else { continue }
            patchBoard(with: provisionalTodo(
                from: request,
                id: entry.operationID,
                createdAt: entry.createdAt
            ))
        }
    }

    private func enqueueOfflineCreate(
        _ request: TodoRequest,
        operationID: UUID,
        accountID: MemberID?,
        triggerSync: Bool,
        requestGeneration: Int? = nil,
        sessionGeneration: UInt64? = nil
    ) async -> Bool {
        guard let accountID,
              request.supportsOfflineCreate
        else {
            errorKey = "todo.error.offlineUnsupported"
            emitHaptic(.warning)
            return false
        }
        guard isCurrentMutation(
            requestGeneration: requestGeneration,
            accountID: accountID,
            sessionGeneration: sessionGeneration
        ) else { return false }

        do {
            _ = try await outbox.enqueueTodoCreate(
                accountID: accountID,
                request: request,
                operationID: operationID,
                now: .now
            )
        } catch {
            // A failed durable write must not look like a queued success, so keep the board as is.
            guard isCurrentMutation(
                requestGeneration: requestGeneration,
                accountID: accountID,
                sessionGeneration: sessionGeneration
            ) else { return false }
            errorKey = "todo.error.offlineQueue"
            emitHaptic(.error)
            return false
        }

        guard isCurrentMutation(
            requestGeneration: requestGeneration,
            accountID: accountID,
            sessionGeneration: sessionGeneration
        ) else { return false }

        let provisional = provisionalTodo(
            from: request,
            id: operationID,
            createdAt: .now
        )
        patchBoard(with: provisional)
        isOffline = true
        isShowingCachedData = true
        await saveCurrentBoardToCache(
            accountID: accountID,
            requestGeneration: requestGeneration,
            sessionGeneration: sessionGeneration
        )
        guard isCurrentMutation(
            requestGeneration: requestGeneration,
            accountID: accountID,
            sessionGeneration: sessionGeneration
        ) else { return false }
        await refreshPendingOperationState(accountID: accountID)
        guard isCurrentMutation(
            requestGeneration: requestGeneration,
            accountID: accountID,
            sessionGeneration: sessionGeneration
        ) else { return false }
        errorKey = nil
        // The local save is durable now; the later network drain must not emit a second success.
        emitHaptic(.success)
        if triggerSync {
            let sync = syncQueuedOutbox
            Task { @MainActor in
                await sync(accountID)
            }
        }
        return true
    }

    private func provisionalTodo(
        from request: TodoRequest,
        id: TodoID,
        createdAt: Date
    ) -> TodoDTO {
        let status = request.status ?? .todo
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        return TodoDTO(
            id: id.uuidString,
            title: request.title,
            content: request.content,
            position: todos(for: status).count,
            status: status,
            createdDate: LocalDateTimeValue(rawValue: formatter.string(from: createdAt)),
            completedDate: nil,
            dueDate: request.dueDate,
            isOverdue: false,
            isTagged: false,
            owner: "Me",
            taggedByMember: nil,
            tags: [],
            hasAttachments: false
        )
    }

    @discardableResult
    private func patchBoard(with todo: TodoDTO, expectedID: TodoID? = nil) -> Bool {
        guard todo.hasValidUUID,
              expectedID == nil || todo.uuid == expectedID
        else { return false }
        var columns = board.map(TodoBoardColumns.init(board:)) ?? TodoBoardColumns()
        columns.replace(todo)
        board = columns.board
        return true
    }

    /// Todo IDs arrive as strings. Cards with a malformed one are dropped here because Todo
    /// operations are keyed by UUID.
    private func boardWithValidIDs(_ board: TodoBoardDTO) -> TodoBoardDTO {
        let todo = board.todo.filter(\.hasValidUUID)
        let inProgress = board.inProgress.filter(\.hasValidUUID)
        let done = board.done.filter(\.hasValidUUID)
        return TodoBoardDTO(
            todo: todo,
            inProgress: inProgress,
            done: done,
            counts: TodoCountsDTO(
                todo: todo.count,
                inProgress: inProgress.count,
                done: done.count,
                total: todo.count + inProgress.count + done.count
            )
        )
    }

    private func removeFromBoard(todoID: TodoID) {
        guard let board else { return }
        var columns = TodoBoardColumns(board: board)
        columns.remove(todoID: todoID)
        self.board = columns.board
    }

    private func selectNonemptyStatusIfNeeded() {
        guard let board, board.counts.total > 0, count(for: selectedStatus) == 0 else { return }
        if !board.inProgress.isEmpty {
            selectedStatus = .inProgress
        } else if !board.todo.isEmpty {
            selectedStatus = .todo
        } else {
            selectedStatus = .done
        }
    }

    private func friendOrder(_ lhs: FriendDTO, _ rhs: FriendDTO) -> Bool {
        switch (lhs.displayOrder, rhs.displayOrder) {
        case let (left?, right?) where left != right:
            return left < right
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        default:
            if lhs.isFamily != rhs.isFamily {
                return lhs.isFamily
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private func boardStatus(of todoID: TodoID, in board: TodoBoardDTO) -> TodoStatus? {
        for status in TodoStatus.boardStatuses {
            if TodoBoardColumns(board: board).todos(for: status).contains(where: { $0.uuid == todoID }) {
                return status
            }
        }
        return nil
    }

#if DEBUG
    private func loadUITestingFixture() {
        let overflowTodos = (3...10).map { index in
            TodoDTO(
                id: String(format: "A11CE000-0000-4000-8000-%012d", index),
                title: "스크롤 확인 \(index)",
                content: "세로 목록 이동과 카드 탭 동작을 확인합니다.",
                position: index - 1,
                status: .inProgress,
                createdDate: LocalDateTimeValue(rawValue: "2026-08-15T09:00:00"),
                completedDate: nil,
                dueDate: nil,
                isOverdue: false,
                isTagged: false,
                owner: "UI Test",
                taggedByMember: nil,
                tags: [],
                hasAttachments: false
            )
        }
        let fixtureTodos: [TodoDTO] = ProcessInfo.processInfo.arguments.contains("-ui-testing-todo-confirmations")
            ? [
                TodoDTO(
                    id: "A11CE000-0000-4000-8000-000000000001",
                    title: "병동 인수인계 확인",
                    content: "오후 근무 전 확인할 항목을 정리합니다.",
                    position: 0,
                    status: .inProgress,
                    createdDate: LocalDateTimeValue(rawValue: "2026-08-15T08:00:00"),
                    completedDate: nil,
                    dueDate: DateOnly(rawValue: "2026-08-15"),
                    isOverdue: false,
                    isTagged: false,
                    owner: "UI Test",
                    taggedByMember: nil,
                    tags: [],
                    hasAttachments: false
                ),
                TodoDTO(
                    id: "A11CE000-0000-4000-8000-000000000002",
                    title: "저녁 근무 준비",
                    content: "투약 목록과 병실 순서를 확인합니다.",
                    position: 1,
                    status: .inProgress,
                    createdDate: LocalDateTimeValue(rawValue: "2026-08-15T08:30:00"),
                    completedDate: nil,
                    dueDate: nil,
                    isOverdue: false,
                    isTagged: false,
                    owner: "UI Test",
                    taggedByMember: nil,
                    tags: [],
                    hasAttachments: false
                )
            ] + overflowTodos
            : []
        board = TodoBoardDTO(
            todo: [],
            inProgress: fixtureTodos,
            done: [],
            counts: TodoCountsDTO(
                todo: 0,
                inProgress: fixtureTodos.count,
                done: 0,
                total: fixtureTodos.count
            )
        )
        hasLoadedCompleteBoard = true
        friends = []
        attachmentsByTodoID = [:]
        errorKey = nil
        selectedStatus = .inProgress
        isOffline = false
        isShowingCachedData = false
        lastSyncedAt = nil
        pendingOperationCount = 0
    }
#endif
}

private enum TodoMutationResponseError: Error, Sendable {
    case malformedID
}

private struct TodoBoardColumns {
    var todo: [TodoDTO]
    var inProgress: [TodoDTO]
    var done: [TodoDTO]

    init() {
        todo = []
        inProgress = []
        done = []
    }

    init(board: TodoBoardDTO) {
        todo = board.todo
        inProgress = board.inProgress
        done = board.done
    }

    var board: TodoBoardDTO {
        TodoBoardDTO(
            todo: todo,
            inProgress: inProgress,
            done: done,
            counts: TodoCountsDTO(
                todo: todo.count,
                inProgress: inProgress.count,
                done: done.count,
                total: todo.count + inProgress.count + done.count
            )
        )
    }

    func todos(for status: TodoStatus) -> [TodoDTO] {
        switch status {
        case .todo: todo
        case .inProgress: inProgress
        case .done: done
        case .unknown: []
        }
    }

    mutating func remove(todoID: TodoID, from status: TodoStatus) -> TodoDTO? {
        switch status {
        case .todo: remove(todoID: todoID, from: &todo)
        case .inProgress: remove(todoID: todoID, from: &inProgress)
        case .done: remove(todoID: todoID, from: &done)
        case .unknown: nil
        }
    }

    mutating func remove(todoID: TodoID) {
        for status in TodoStatus.boardStatuses {
            _ = remove(todoID: todoID, from: status)
        }
    }

    mutating func replace(_ item: TodoDTO) {
        remove(todoID: item.uuid)
        let index = item.position ?? todos(for: item.status).endIndex
        insert(item, in: item.status, at: index)
    }

    mutating func insert(_ item: TodoDTO, in status: TodoStatus, at index: Int) {
        switch status {
        case .todo: todo.insert(item, at: min(max(0, index), todo.endIndex))
        case .inProgress: inProgress.insert(item, at: min(max(0, index), inProgress.endIndex))
        case .done: done.insert(item, at: min(max(0, index), done.endIndex))
        case .unknown: break
        }
    }

    func insertionIndex(
        in status: TodoStatus,
        relativeTo targetTodoID: TodoID?,
        insertAfter: Bool
    ) -> Int {
        let items = todos(for: status)
        guard
            let targetTodoID,
            let targetIndex = items.firstIndex(where: { $0.uuid == targetTodoID })
        else {
            return items.endIndex
        }
        return targetIndex + (insertAfter ? 1 : 0)
    }

    private func remove(todoID: TodoID, from items: inout [TodoDTO]) -> TodoDTO? {
        guard let index = items.firstIndex(where: { $0.uuid == todoID }) else { return nil }
        return items.remove(at: index)
    }
}

private extension TodoDTO {
    func updatingStatus(_ status: TodoStatus) -> TodoDTO {
        TodoDTO(
            id: id,
            title: title,
            content: content,
            position: position,
            status: status,
            createdDate: createdDate,
            completedDate: completedDate,
            dueDate: dueDate,
            isOverdue: isOverdue,
            isTagged: isTagged,
            owner: owner,
            taggedByMember: taggedByMember,
            tags: tags,
            hasAttachments: hasAttachments,
            assignees: assignees,
            isAssignedToMe: isAssignedToMe
        )
    }
}

struct TodoDraft: Equatable {
    var title = ""
    var content = ""
    var status: TodoStatus = .todo
    var hasDueDate = false
    var dueDate = Date()
    /// Every tagged friend, assignees included: friends are tagged first and assigned from
    /// the tags, so untagging a friend also unassigns them.
    var taggedFriendIDs: Set<MemberID> = [] {
        didSet { assigneeIDs.subtract(oldValue.subtracting(taggedFriendIDs)) }
    }
    var assigneeIDs: Set<MemberID> = []
    var attachmentSessionId: UUID?
    var orderedAttachmentIDs: [AttachmentID] = []

    init(status: TodoStatus = .todo) {
        self.status = status
    }

    init(todo: TodoDTO) {
        title = todo.title
        content = todo.content
        status = todo.status
        taggedFriendIDs = Set(todo.tags.compactMap(\.id))
        assigneeIDs = Set(todo.assignees.compactMap(\.id))
        if let dueDate = todo.dueDate, let date = TodoDateFormatter.date(from: dueDate.rawValue) {
            hasDueDate = true
            self.dueDate = date
        }
    }

    /// Picking the day already held leaves `dueDate` alone, so closing the calendar on it cannot
    /// make the form dirty.
    var dueDay: DateOnly {
        get { DateOnly(rawValue: TodoDateFormatter.string(from: dueDate)) }
        set {
            guard newValue != dueDay, let date = TodoDateFormatter.date(from: newValue.rawValue) else { return }
            dueDate = date
        }
    }

    var canSave: Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 50
    }

    func request() -> TodoRequest {
        TodoRequest(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            content: content.trimmingCharacters(in: .whitespacesAndNewlines),
            status: status,
            dueDate: hasDueDate ? DateOnly(rawValue: TodoDateFormatter.string(from: dueDate)) : nil,
            tagFriendIds: taggedFriendIDs.sorted(),
            assigneeIds: assigneeIDs.sorted(),
            attachmentSessionId: attachmentSessionId,
            orderedAttachmentIds: orderedAttachmentIDs
        )
    }
}

enum TodoDateFormatter {
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func date(from value: String) -> Date? {
        dateFormatter.date(from: value)
    }

    static func string(from date: Date) -> String {
        dateFormatter.string(from: date)
    }
}

/// Values the server sent in an unexpected shape are shown as they arrived rather than hidden.
enum TodoDisplayDate {
    static func dueDate(_ value: DateOnly, locale: Locale = AppLocalization.locale) -> String {
        guard let date = TodoDateFormatter.date(from: value.rawValue) else { return value.rawValue }
        return DPDisplayDateFormat.date(date, locale: locale)
    }

    /// The server sends a `LocalDateTime`, so it is read in the device time zone.
    static func timestamp(_ value: LocalDateTimeValue, locale: Locale = AppLocalization.locale) -> String {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = .current
        parser.dateFormat = value.rawValue.contains(".")
            ? "yyyy-MM-dd'T'HH:mm:ss.SSSSSS"
            : "yyyy-MM-dd'T'HH:mm:ss"
        guard let date = parser.date(from: value.rawValue) else {
            return value.rawValue.replacingOccurrences(of: "T", with: " ")
        }
        return DPDisplayDateFormat.dateTime(date, locale: locale)
    }
}

extension TodoDTO {
    nonisolated var uuid: TodoID {
        guard let uuid = UUID(uuidString: id) else {
            return Self.fallbackUUID(for: id)
        }
        return uuid
    }

    fileprivate var hasValidUUID: Bool { UUID(uuidString: id) != nil }

    /// The board drops malformed IDs; any other access gets a stable UUID instead of a crash.
    nonisolated private static func fallbackUUID(for id: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(id.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x50
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}

private extension TodoRequest {
    var supportsOfflineCreate: Bool {
        tagFriendIds?.isEmpty != false
            && assigneeIds?.isEmpty != false
            && attachmentSessionId == nil
            && orderedAttachmentIds.isEmpty
    }
}
