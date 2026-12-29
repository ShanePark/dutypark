import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Dutypark

#if DEBUG
@MainActor
struct TodoDragInterruptionTests {
    @available(iOS 18.0, *)
    private final class CardPress: TodoCardGestureObserver {
        let coordinator = DPLongPressGestureRecognizer.Coordinator()
        let recognizer = DPPressReportingLongPressGestureRecognizer()
        var gesture: DPLongPressGestureRecognizer?

        func observe(_ gesture: DPLongPressGestureRecognizer) {
            self.gesture = gesture
            gesture.configure(recognizer, coordinator: coordinator)
        }
    }

    @Test
    @available(iOS 18.0, *)
    func leavingTheAppWithALiftedCardRestoresBoardScrollingWithoutDropping() async throws {
        let repository = FakeTodoRepository(board: makeBoard(inProgress: [makeTodo(status: .inProgress)]))
        let press = CardPress()
        defer { press.gesture = nil }
        let board = TodoView(repository: repository)
            .environmentObject(SessionStore(initialState: .guest))
            .environment(\.todoCardGestureObserver, press)
        let host = UIHostingController(rootView: board.environment(\.scenePhase, .active))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 700))
        host.view.frame = window.bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func views(in view: UIView) -> [UIView] {
            [view] + view.subviews.flatMap { views(in: $0) }
        }
        func render() async throws {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            host.view.layoutIfNeeded()
        }
        func scrollViews() -> [UIScrollView] {
            views(in: host.view).compactMap { $0 as? UIScrollView }
        }
        func boardScroll() -> UIScrollView? {
            scrollViews().first { $0.bounds.width > 0 && $0.contentSize.width > $0.bounds.width }
        }
        // A lazy card can appear before the board has measured its horizontal extent.
        for _ in 0..<20 where press.gesture == nil || boardScroll() == nil { try await render() }
        let gesture = try #require(press.gesture)
        let sizes = scrollViews().map { "bounds=\($0.bounds), content=\($0.contentSize), insets=\($0.adjustedContentInset)" }
        let scroll = try #require(boardScroll(), "Host \(host.view.bounds), scroll views \(sizes)")
        try #require(scroll.panGestureRecognizer.isEnabled)
        let source = CGPoint(x: scroll.bounds.width / 2, y: 160)
        let done = CGPoint(x: scroll.bounds.width * 5 / 6, y: 24)
        gesture.handle(.began, location: source, coordinator: press.coordinator)
        for _ in 0..<20 where scroll.panGestureRecognizer.isEnabled { try await render() }
        try #require(!scroll.panGestureRecognizer.isEnabled, "A lifted card locks the horizontal board")
        try #require(press.coordinator.hasBegun)

        for phase in [ScenePhase.inactive, .background, .active] {
            host.rootView = board.environment(\.scenePhase, phase)
            try await render()
        }
        #expect(scroll.panGestureRecognizer.isEnabled)
        #expect(!press.coordinator.hasBegun)
        gesture.handle(.ended, location: done, coordinator: press.coordinator)
        try await render()
        #expect(scroll.panGestureRecognizer.isEnabled)
        let positionRequest = await repository.positionRequest
        let statusChange = await repository.statusChange
        #expect(positionRequest == nil)
        #expect(statusChange == nil)

        // The same release on a fresh drag really does save a move to Done.
        let nextGesture = try #require(press.gesture)
        nextGesture.handle(.began, location: source, coordinator: press.coordinator)
        nextGesture.handle(.ended, location: done, coordinator: press.coordinator)
        for _ in 0..<20 {
            if await repository.statusChange != nil { break }
            try await render()
        }
        let committed = await repository.statusChange
        #expect(committed?.request.status == .done)
    }
}
#endif

@MainActor
struct TodoViewModelTests {
    @Test
    func todoDraftSortsTaggedFriendIDsForStablePayloads() {
        var draft = TodoDraft()
        draft.title = "Tagged task"
        draft.taggedFriendIDs = Set<MemberID>([30, 10, 20])

        #expect(draft.request().tagFriendIds == [10, 20, 30])
    }

    @Test
    func activeDetailEditShowsAndCanDeselectAStaleTag() {
        let staleTag = MemberPreviewDTO(
            id: 42,
            name: "Former friend",
            teamId: nil,
            team: "Previous team",
            hasProfilePhoto: false,
            profilePhotoVersion: 0
        )
        let preservedItems = [staleTag].compactMap(TodoFriendTagAdapter.item)
        var selection: Set<MemberID> = [42]

        #expect(DPFriendTagSelectionLogic.mergedItems(
            items: [],
            preservedItems: preservedItems,
            selection: selection
        ).map(\.id) == [42])

        selection.remove(42)

        #expect(DPFriendTagSelectionLogic.mergedItems(
            items: [],
            preservedItems: preservedItems,
            selection: selection
        ).isEmpty)
    }

    @Test
    func todoFormRejectsDuplicateSubmitWhileFirstSaveIsInFlight() {
        #expect(TodoFormSubmissionPolicy.canBegin(
            isSubmitting: false,
            canSave: true,
            isBusy: false
        ))
        #expect(!TodoFormSubmissionPolicy.canBegin(
            isSubmitting: true,
            canSave: true,
            isBusy: false
        ))
    }

    @Test
    func calendarQuickAddUsesInProgressWithoutDueDateAsItsCleanBaseline() {
        let draft = TodoDraft(status: .inProgress)

        #expect(draft.status == .inProgress)
        #expect(!draft.hasDueDate)
        #expect(draft.request().dueDate == nil)
        #expect(!TodoFormDismissalPolicy.isDirty(
            initialDraft: draft,
            draft: draft,
            initialAttachmentIDs: [],
            attachmentIDs: [],
            hasAttachmentSession: false
        ))
    }

    @Test
    func todoFormDismissalPolicyConfirmsDraftTagsAndAttachmentChanges() {
        let initial = TodoDraft(status: .inProgress)
        var tagged = initial
        tagged.taggedFriendIDs = [42]

        #expect(TodoFormDismissalPolicy.isDirty(
            initialDraft: initial,
            draft: tagged,
            initialAttachmentIDs: [],
            attachmentIDs: [],
            hasAttachmentSession: false
        ))
        #expect(TodoFormDismissalPolicy.isDirty(
            initialDraft: initial,
            draft: initial,
            initialAttachmentIDs: [],
            attachmentIDs: [UUID()],
            hasAttachmentSession: false
        ))
        #expect(TodoFormDismissalPolicy.isDirty(
            initialDraft: initial,
            draft: initial,
            initialAttachmentIDs: [],
            attachmentIDs: [],
            hasAttachmentSession: true
        ))
        #expect(TodoFormDismissalPolicy.action(isDirty: false, isBusy: false) == .dismiss)
        #expect(TodoFormDismissalPolicy.action(isDirty: true, isBusy: false) == .confirmDiscard)
        #expect(TodoFormDismissalPolicy.action(isDirty: true, isBusy: true) == .ignore)
    }

    @Test
    func calendarQuickAddDoesNotRefetchTodoBoardAfterSuccessfulPost() async {
        let created = makeTodo(status: .inProgress)
        let repository = FakeTodoRepository(board: makeBoard(inProgress: [created]))
        let model = TodoViewModel(repository: repository)
        var draft = TodoDraft(status: .inProgress)
        draft.title = "Quick task"

        let succeeded = await model.create(draft: draft, refreshBoard: false)
        let request = await repository.createRequest
        let fetchCount = await repository.fetchBoardCount

        #expect(succeeded)
        #expect(request?.status == .inProgress)
        #expect(request?.dueDate == nil)
        #expect(fetchCount == 0)
    }

    @Test
    func newTodoUsesThePlainRepositoryCreate() async {
        let created = makeTodo(status: .inProgress)
        let repository = FakeTodoRepository(board: makeBoard(inProgress: [created]))
        let model = TodoViewModel(repository: repository)
        var draft = TodoDraft(status: .inProgress)
        draft.title = "Quick task"

        #expect(await model.create(draft: draft, refreshBoard: false))
        #expect(await repository.createRequest != nil)
    }

    @Test
    func completedTodoMutationsEmitSuccessOnlyAfterTheRepositoryReturns() async throws {
        let todo = makeTodo()
        let repository = FakeTodoRepository(board: makeBoard(todo: [todo]))
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        var draft = TodoDraft(todo: todo)
        draft.title = "Updated title"

        #expect(await model.create(draft: draft))
        let createEvent = try #require(haptics.event)
        #expect(createEvent.kind == .success)

        #expect(await model.update(todo: todo, draft: draft))
        let updateEvent = try #require(haptics.event)
        #expect(updateEvent.kind == .success)
        #expect(updateEvent.id > createEvent.id)

        #expect(await model.delete(todo))
        let deleteEvent = try #require(haptics.event)
        #expect(deleteEvent.kind == .success)
        #expect(deleteEvent.id > updateEvent.id)

        #expect(await model.leaveTag(todo))
        let leaveTagEvent = try #require(haptics.event)
        #expect(leaveTagEvent.kind == .success)
        #expect(leaveTagEvent.id > deleteEvent.id)
    }

    @Test
    func completedCleanupCapturesAllDoneIDsAndPartitionsOwnedAndTaggedCounts() async throws {
        let owned = makeTodo(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "Owned completed",
            status: .done
        )
        let tagged = makeTodo(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            title: "Tagged completed",
            status: .done,
            isTagged: true
        )
        let serverBoardAfterCleanup = makeBoard()
        let repository = FakeTodoRepository(
            board: makeBoard(done: [owned, tagged]),
            cleanupResponse: TodoCompletedCleanupResponse(
                deletedCount: 1,
                untaggedCount: 1
            ),
            postCleanupBoard: serverBoardAfterCleanup
        )
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()

        let selection = try #require(
            TodoCompletedCleanupPolicy.selection(from: model.todos(for: .done))
        )
        #expect(selection.ownedCount == 1)
        #expect(selection.taggedCount == 1)
        #expect(selection.todoIDs == [owned.uuid, tagged.uuid])

        let result = await model.clearCompleted(todoIDs: selection.todoIDs)
        let requestedIDs = await repository.completedCleanupIDs

        #expect(result == TodoCompletedCleanupResponse(deletedCount: 1, untaggedCount: 1))
        #expect(requestedIDs == [owned.uuid, tagged.uuid])
        #expect(model.todos(for: .done).isEmpty)
        #expect(await repository.fetchBoardCount == 2)
        #expect(haptics.event?.kind == .success)
    }

    @Test
    func completedCleanupUsesTheAuthoritativeBoardWhenTheServerIgnoresAnID() async throws {
        let owned = makeTodo(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            title: "Reopened by server",
            status: .done
        )
        let tagged = makeTodo(
            id: UUID(uuidString: "44444444-4444-4444-4444-444444444444")!,
            title: "Still tagged",
            status: .done,
            isTagged: true
        )
        let reopened = makeTodo(
            id: owned.uuid,
            title: owned.title,
            status: .inProgress
        )
        let serverBoardAfterCleanup = makeBoard(inProgress: [reopened], done: [tagged])
        let repository = FakeTodoRepository(
            board: makeBoard(done: [owned, tagged]),
            cleanupResponse: TodoCompletedCleanupResponse(
                deletedCount: 1,
                untaggedCount: 0
            ),
            postCleanupBoard: serverBoardAfterCleanup
        )
        let model = TodoViewModel(repository: repository)
        await model.load()

        let result = await model.clearCompleted(todoIDs: [owned.uuid, tagged.uuid])

        #expect(result == TodoCompletedCleanupResponse(deletedCount: 1, untaggedCount: 0))
        #expect(model.todos(for: .inProgress).map(\.uuid) == [owned.uuid])
        #expect(model.todos(for: .done).map(\.uuid) == [tagged.uuid])
        #expect(await repository.fetchBoardCount == 2)
    }

    @Test
    func completedCleanupDoesNotOfferAnActionForAnEmptyDoneColumn() {
        #expect(TodoCompletedCleanupPolicy.selection(from: []) == nil)
    }

    @Test
    func failedCompletedCleanupKeepsTheBoardAndEmitsErrorFeedback() async {
        let todo = makeTodo(status: .done)
        let repository = FakeTodoRepository(board: makeBoard(done: [todo]))
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()

        let result = await model.clearCompleted(todoIDs: [todo.uuid])

        #expect(result == nil)
        #expect(model.todos(for: .done).map(\.uuid) == [todo.uuid])
        #expect(model.errorKey == "todo.error.clearCompleted")
        #expect(haptics.event?.kind == .error)
    }

    @Test
    func contentFilterAndAttachmentValidationUseActionableFailureFeedback() async {
        let defaults = UserDefaults(suiteName: "todo-haptic-content-filter-\(UUID().uuidString)")!
        defaults.set(["시발"], forKey: "dp-banned-words")
        let contentFilter = ContentFilterStore(defaults: defaults)
        let todo = makeTodo(hasAttachments: true)
        let repository = FakeTodoRepository(board: makeBoard(todo: [todo]))
        let haptics = DPHapticCenter()
        let model = TodoViewModel(
            repository: repository,
            contentFilter: contentFilter,
            hapticCenter: haptics
        )
        var blockedDraft = TodoDraft(todo: todo)
        blockedDraft.title = "시발 회의"

        #expect(!(await model.create(draft: blockedDraft)))
        #expect(haptics.event?.kind == .error)

        var validDraft = TodoDraft(todo: todo)
        validDraft.title = "Updated"
        #expect(!(await model.update(todo: todo, draft: validDraft)))
        #expect(haptics.event?.kind == .warning)
    }

    @Test
    func todoControlsWireSelectionAndModalFeedbackWithoutConfirmationDuplication() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let boardSource = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )
        let modalSource = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoModalViews.swift"),
            encoding: .utf8
        )

        #expect(boardSource.contains("model.emitHaptic(.selection)"))
        #expect(boardSource.contains("model.emitHaptic(.routine)"))
        #expect(boardSource.contains("TodoCompletedCleanupPolicy.selection"))
        #expect(boardSource.contains("todo.action.clearCompleted"))
        #expect(boardSource.contains("onChange(of: draft.hasDueDate)"))
        #expect(modalSource.contains("dismissHaptic: nil"))
    }

    @Test
    func todoCardsKeepStatusMovementNonVisualAndDetailsExposePicker() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let boardSource = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )
        let modalSource = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoModalViews.swift"),
            encoding: .utf8
        )

        #expect(!boardSource.contains(#"accessibilityIdentifier("todo.card.status.\(todo.id)")"#))
        #expect(!boardSource.contains("private var statusMenu: some View"))
        #expect(!boardSource.contains(#"Image(systemName: "arrow.left.arrow.right")"#))
        #expect(!boardSource.contains("canPerformOnlineMutations: model.canPerformOnlineMutations"))
        #expect(boardSource.contains("changeStatus: { todo, destination"))
        #expect(!boardSource.contains("focusStatusAfterDirectMove(destination)"))

        let cardStart = try #require(boardSource.range(of: "private struct TodoCard: View"))
        let cardEnd = try #require(
            boardSource.range(
                of: "private struct TodoCardGestureModifier",
                range: cardStart.upperBound..<boardSource.endIndex
            )
        )
        let cardSource = String(boardSource[cardStart.lowerBound..<cardEnd.lowerBound])
        #expect(!cardSource.contains("todoLocalized(status.shortTitleKey)"))
        #expect(!cardSource.contains(#"Image(systemName: "arrow.left.arrow.right")"#))
        #expect(!cardSource.contains("private var statusMenu: some View"))
        #expect(!cardSource.contains("padding(.trailing, 52)"))
        #expect(cardSource.contains(".accessibilityActions {"))
        #expect(cardSource.contains("changeStatus(destination)"))

        #expect(modalSource.contains(#"accessibilityIdentifier("todo.detail.status")"#))
        #expect(modalSource.contains("model.move(currentTodo, to: destination)"))
    }

    /// At 375pt each of the three chips is about 109pt wide, too narrow for the full-size icon
    /// plus "In progress". Dropping the icon left that one chip without the mark its neighbours
    /// carry, so every layout keeps the icon: the chip tightens the icon and spacing first and
    /// only then shrinks the label, so the whole label stays visible in Korean and English.
    @Test
    func statusChipsKeepTheWholeLabelAtCompactWidth() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let boardSource = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )
        let start = try #require(boardSource.range(of: "private func statusChipContent("))
        let end = try #require(
            boardSource.range(of: "@ViewBuilder\n    private var content: some View", range: start.upperBound..<boardSource.endIndex)
        )
        let chip = String(boardSource[start.lowerBound..<end.lowerBound])

        #expect(chip.contains("ViewThatFits(in: .horizontal)"))
        #expect(chip.components(separatedBy: "HStack(spacing:").count - 1 == 3)
        #expect(chip.components(separatedBy: "statusChipIcon(status, size:").count - 1 == 3,
                "every layout shows the icon")
        #expect(chip.contains("Image(systemName: status.systemImage)"))
        #expect(chip.contains(".minimumScaleFactor(0.8)"))
        #expect(boardSource.contains("statusChipContent(status)"))
    }

    @Test
    func createTitleGetsTwoLinesAboveTheStatusRowAndKeepsItsCounter() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )
        let formStart = try #require(source.range(of: "private var formContent: some View"))
        let titleStart = try #require(source.range(of: "private var titleField: some View"))
        let pickerStart = try #require(source.range(of: "private var statusPicker: some View"))
        let form = String(source[formStart.lowerBound..<titleStart.lowerBound])
        let title = String(source[titleStart.lowerBound..<pickerStart.lowerBound])

        #expect(!form.contains("HStack(alignment: .bottom"))
        #expect(!form.contains("statusPicker"))
        let counter = try #require(title.range(of: #""\(draft.title.count)/50""#))
        let field = try #require(title.range(of: "text: $draft.title"))
        let status = try #require(title.range(of: #"Text(todoLocalized("todo.field.status"))"#))
        let picker = try #require(title.range(of: "statusPicker"))
        #expect(counter.lowerBound < field.lowerBound, "The counter heads the row")
        try #require(field.lowerBound < status.lowerBound)
        let input = String(title[field.lowerBound..<status.lowerBound])
        #expect(input.contains("axis: showsStatusSelection ? .vertical : .horizontal"))
        #expect(input.contains(".lineLimit(showsStatusSelection ? 2 : 1)"))
        #expect(input.contains(".frame(maxWidth: .infinity)"))
        #expect(input.contains("if showsStatusSelection {\n                HStack("))
        #expect(status.lowerBound < picker.lowerBound)
        #expect(!title.contains(".frame(width: 132)"))
        #expect(input.contains(".isNewline"))
    }

    @Test
    func wrappedTodoTitlePreservesTheFiftyCharacterSaveLimit() {
        var draft = TodoDraft()
        draft.title = String(repeating: "a", count: 50)
        #expect(draft.canSave)
        #expect(draft.request().title == draft.title)
        draft.title += "b"
        #expect(!draft.canSave)
    }

    /// The attachment controls sit on the form itself: a tinted, clipped well around them drew a
    /// grey band under the add button and cut off the last file row's bottom border.
    @Test
    func editorAttachmentsSitOnTheFormWithoutAClippedWell() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )
        let picker = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Attachments/AttachmentPicker.swift"),
            encoding: .utf8
        )
        let use = try #require(source.range(of: "AttachmentPicker(model: attachmentModel)"))
        let after = String(source[use.upperBound...].prefix(160))

        #expect(!after.contains(".background(DPColor.backgroundTertiary)"))
        #expect(!after.contains(".clipShape("))
        #expect(!picker.contains(".stroke(DPColor.borderPrimary"), "Row borders are drawn inside their rows")
        #expect(picker.contains(".strokeBorder(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)"))
    }

    @Test
    func todoDetailFooterOwnActionsAreEditAndDeleteWithoutStatus() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoModalViews.swift"),
            encoding: .utf8
        )

        let headerStart = try #require(source.range(of: "private var header: some View"))
        let headerEnd = try #require(
            source.range(
                of: "private var currentTodo: TodoDTO",
                range: headerStart.upperBound..<source.endIndex
            )
        )
        let footerStart = try #require(
            source.range(of: "private var footer: some View", range: headerStart.upperBound..<source.endIndex)
        )
        let footerEnd = try #require(
            source.range(of: "private var reportMenu: some View", range: footerStart.upperBound..<source.endIndex)
        )
        let header = String(source[headerStart.lowerBound..<headerEnd.lowerBound])
        let footer = String(source[footerStart.lowerBound..<footerEnd.lowerBound])

        #expect(!header.contains("statusMenu"))
        // The status menu sits in the property table's 상태 row, not in the footer.
        #expect(!footer.contains("statusMenu"))
        #expect(!footer.contains("statusControl"))
        #expect(!footer.contains("statusAction"))
        #expect(footer.contains(#"title: todoLocalized("common.edit")"#))
        #expect(footer.contains(#"title: todoLocalized("todo.action.delete")"#))
        #expect(footer.contains(#"title: todoLocalized("todo.action.leaveTag")"#))
        #expect(!footer.contains("overflowMenu"))
    }

    @Test
    func todoCardStatusActionsUseOnlineMutationBoundaryAndStayHiddenWhenBlocked() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )

        let cardStart = try #require(source.range(of: "private struct TodoCard: View"))
        let cardEnd = try #require(
            source.range(
                of: "private struct TodoCardGestureModifier",
                range: cardStart.upperBound..<source.endIndex
            )
        )
        let cardSource = String(source[cardStart.lowerBound..<cardEnd.lowerBound])

        #expect(cardSource.contains("if canChangeStatus"))
        #expect(cardSource.contains("changeStatus(destination)"))
        #expect(!cardSource.contains("moveToStatus(destination)"))
        #expect(source.contains("canChangeStatus: model.canPerformOnlineMutations && !model.isSaving"))
        #expect(source.contains("await model.move(todo, to: destination)"))
        #expect(source.contains("if succeeded { await onTodoChanged() }"))
    }

    @Test
    func mobileBoardMatchesWebColumnGeometryAndAnchors() {
        #expect(TodoBoardLayout.mobileColumnWidthRatio == 0.62)
        #expect(TodoBoardLayout.boardPadding == 8)
        #expect(TodoBoardLayout.columnGap == 10)
        #expect(TodoBoardLayout.columnRadius == 12)
        #expect(TodoBoardLayout.cardRadius == 14)
        #expect(TodoBoardLayout.dragLongPressDuration == 0.35)
        #expect(TodoBoardLayout.dragLongPressMaximumDistance == 10)
        #expect(TodoBoardLayout.dragCollisionHysteresis == 2)
        #expect(TodoBoardLayout.dragPushAnimationDuration == 0.1)

        let miniColumnWidth = TodoBoardLayout.mobileColumnWidth(in: 375)
        let proColumnWidth = TodoBoardLayout.mobileColumnWidth(in: 402)
        #expect(miniColumnWidth == 232.5)
        #expect(proColumnWidth == 249.24)

        #expect(TodoBoardLayout.scrollAnchor(for: .todo) == .leading)
        #expect(TodoBoardLayout.scrollAnchor(for: .inProgress) == .center)
        #expect(TodoBoardLayout.scrollAnchor(for: .done) == .trailing)
        #expect(TodoBoardLayout.scrollAnchor(for: .unknown("future")) == .center)
    }

    @Test
    func completedCleanupLivesInTheMoreMenuAndStillRequiresConfirmation() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )
        let columnStart = try #require(source.range(of: "private struct TodoKanbanColumn: View"))
        let cardStart = try #require(source.range(of: "private struct TodoCard: View", range: columnStart.upperBound..<source.endIndex))
        let column = String(source[columnStart.lowerBound..<cardStart.lowerBound])
        let addButton = try #require(column.range(of: "Button(action: add)"))
        let cleanupButton = try #require(column.range(of: "if let clearCompleted"))

        #expect(addButton.lowerBound < cleanupButton.lowerBound)
        let cleanup = String(column[cleanupButton.lowerBound...])
        let menu = try #require(cleanup.range(of: "Menu {"))
        let action = try #require(cleanup.range(of: "Button(role: .destructive, action: clearCompleted)"))
        #expect(menu.lowerBound < action.lowerBound)
        #expect(cleanup.contains(#"Label(todoLocalized("todo.action.clearCompleted"), systemImage: "paintbrush.fill")"#))
        #expect(cleanup.contains(#"Image(systemName: "ellipsis")"#))
        #expect(cleanup.contains(#".accessibilityLabel(todoLocalized("todo.action.more"))"#))
        #expect(!column.contains(#"Image(systemName: "trash")"#))
        #expect(!cleanup.contains("DPColor.dangerSoft"))
        #expect(!cleanup.contains("DPColor.dangerBorder"))
        #expect(cleanup.contains(".frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)"))
        #expect(cleanup.contains(".contentShape(Rectangle())"))
        #expect(cleanup.contains(".accessibilityIdentifier(\"todo.clearCompleted\")"))
        #expect(source.contains("return { requestCompletedCleanup() }"))
        #expect(source.contains("item: $completedCleanupConfirmation"))
        #expect(source.contains("clearCompleted(selection, dismiss: dismiss)"))
    }

    @Test
    func boardStartsAtTheTopAndAddsTodosFromColumnHeaders() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )
        let rootTabSource = try String(
            contentsOf: root.appending(path: "Dutypark/App/RootTabView.swift"),
            encoding: .utf8
        )
        let columnStart = try #require(source.range(of: "private struct TodoKanbanColumn: View"))
        let cardStart = try #require(source.range(of: "private struct TodoCard: View", range: columnStart.upperBound..<source.endIndex))
        let column = String(source[columnStart.lowerBound..<cardStart.lowerBound])
        let headerAdd = try #require(column.range(of: "Button(action: add)"))
        let cleanup = try #require(column.range(of: "if let clearCompleted"))
        let headerAddButton = String(column[headerAdd.lowerBound..<cleanup.lowerBound])

        #expect(!source.contains(".toolbar {"))
        #expect(!source.contains("DPHelpButton"))
        #expect(!source.contains("\"todo.add\""))
        #expect(!source.contains("showingHelp"))
        #expect(rootTabSource.contains("primaryTab(.todo) {"))
        #expect(headerAddButton.contains(".frame(width: 34, height: 34)"))
        #expect(headerAddButton.contains(".frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)"))
        #expect(headerAddButton.contains(".contentShape(Rectangle())"))
        #expect(column.contains("ViewThatFits(in: .horizontal)"))
        #expect(headerAddButton.contains(".accessibilityIdentifier(\"todo.column.\\(status.rawValue).add\")"))
        // On the whole column the identifier would replace the ones of the header buttons.
        let columnID = try #require(column.range(of: #".accessibilityIdentifier("todo.column.\(status.rawValue)")"#))
        let columnFrame = try #require(column.range(of: ".frame(width: width)"))
        #expect(columnID.upperBound < columnFrame.lowerBound)
        // Opening the create sheet is one routine event, even when it also switches columns.
        let addClosureStart = try #require(source.range(of: "add: {"))
        let addClosureEnd = try #require(
            source.range(of: "clearCompleted:", range: addClosureStart.upperBound..<source.endIndex)
        )
        let addClosure = String(source[addClosureStart.upperBound..<addClosureEnd.lowerBound])
        #expect(addClosure.contains("presentCreate()"))
        #expect(!addClosure.contains("selectStatus("))
    }

    /// The web's add card is `border: 2px dashed var(--dp-accent-border)`: half-strength
    /// accent in light mode and the full accent in dark mode, drawn with the drop target's dash.
    @Test
    func addCardBorderMatchesTheWebDashedAccentBorder() {
        #expect(TodoBoardLayout.dashedBorder.lineWidth == 2)
        #expect(TodoBoardLayout.dashedBorder.dash == [7, 5])
        #expect(TodoBoardLayout.addCardBorderOpacity(for: .light) == 0.5)
        #expect(TodoBoardLayout.addCardBorderOpacity(for: .dark) == 1)
    }

    @Test
    func nonEmptyColumnsOfferACompactDashedAddCardAfterTheLastCard() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )
        let columnStart = try #require(source.range(of: "private struct TodoKanbanColumn: View"))
        let cardStart = try #require(source.range(of: "private struct TodoCard: View", range: columnStart.upperBound..<source.endIndex))
        let column = String(source[columnStart.lowerBound..<cardStart.lowerBound])
        let emptyCard = try #require(column.range(of: "TodoColumnAddCard(isCompact: false, tint: status.color, action: add)"))
        let cards = try #require(column.range(of: "ForEach(Array(todos.enumerated())"))
        let row = try #require(column.range(of: "TodoColumnAddCard(isCompact: true, tint: status.color, action: add)"))
        let rowID = try #require(column.range(of: #".accessibilityIdentifier("todo.addRow.\(status.rawValue)")"#))
        let dropZone = try #require(column.range(of: "TodoColumnDropZone("))

        // The empty column keeps the full card; the compact row follows the cards.
        #expect(emptyCard.lowerBound < cards.lowerBound)
        #expect(cards.lowerBound < row.lowerBound)
        #expect(row.upperBound < rowID.lowerBound)
        #expect(rowID.lowerBound < dropZone.lowerBound)
        // Hidden mid-drag so the end-of-column drop indicator keeps its place.
        #expect(String(column[cards.upperBound..<row.lowerBound]).contains("if draggedTodoID == nil"))

        let viewStart = try #require(source.range(of: "private struct TodoColumnAddCard: View"))
        let viewEnd = try #require(source.range(of: "private struct TodoColumnDropZone: View", range: viewStart.upperBound..<source.endIndex))
        let addCard = String(source[viewStart.lowerBound..<viewEnd.lowerBound])
        #expect(addCard.contains(".frame(maxWidth: .infinity, minHeight: isCompact ? DPSize.minimumTouchTarget : 112)"))
        #expect(addCard.contains("DPColor.backgroundCard.opacity(0.6)"))
        // The card takes its column's tint, so an empty Done column is not drawn in To do's blue.
        #expect(addCard.contains(".foregroundStyle(tint)"))
        // The web outlines the card with a 2px dash in `--dp-accent-border`; the card keeps
        // its column's tint at that strength and shares the drop target's dash.
        #expect(addCard.contains(".stroke(tint.opacity(TodoBoardLayout.addCardBorderOpacity(for: colorScheme)), style: TodoBoardLayout.dashedBorder)"))
        #expect(column.contains("style: TodoBoardLayout.dashedBorder"))
        #expect(!addCard.contains("DPColor.accent"))
        #expect(addCard.contains("RoundedRectangle(cornerRadius: DPRadius.large)"))
        #expect(addCard.contains("HStack(spacing: 6)"))
        #expect(addCard.components(separatedBy: #"todoLocalized("todo.action.add")"#).count == 3)
        // The shared `add` closure owns the routine haptic, so the card adds none.
        #expect(!addCard.contains("emitHaptic"))
    }

    @Test
    func completedCleanupSymbolIsAvailableOnSupportedIOS() {
        #expect(
            UIImage(systemName: "paintbrush.fill") != nil,
            "paintbrush.fill must resolve to an SF Symbol on the supported iOS runtime"
        )
    }

    @Test(arguments: [
        (false, false, false),
        (false, true, false),
        (true, false, false),
        (true, true, true)
    ])
    func cardDragStartsOnlyAfterLongPressAndDragValueExist(
        didLongPress: Bool,
        hasDragValue: Bool,
        expected: Bool
    ) {
        #expect(TodoCardDragActivation.shouldReorder(
            didLongPress: didLongPress,
            hasDragValue: hasDragValue
        ) == expected)
    }

    @Test
    func longPressedCardDoesNotMoveWhileStillInsideItsSourceFrame() {
        let sourceID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let otherID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let cards = [
            TodoCardDropTarget(
                todoID: sourceID,
                status: .todo,
                frame: CGRect(x: 10, y: 100, width: 200, height: 80)
            ),
            TodoCardDropTarget(
                todoID: otherID,
                status: .todo,
                frame: CGRect(x: 10, y: 190, width: 200, height: 80)
            )
        ]

        let target = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 190, y: 104),
            draggedTodoID: sourceID,
            cards: cards,
            columns: [TodoColumnDropTarget(
                status: .todo,
                frame: CGRect(x: 0, y: 80, width: 220, height: 400)
            )],
            statuses: []
        )

        #expect(target == nil)
    }

    @Test
    func floatingCardEdgesPushDifferentHeightCardsAtFirstOverlap() {
        let previousID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        let sourceID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let nextID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let cards = [
            TodoCardDropTarget(
                todoID: previousID,
                status: .todo,
                frame: CGRect(x: 10, y: 20, width: 200, height: 70)
            ),
            TodoCardDropTarget(
                todoID: sourceID,
                status: .todo,
                frame: CGRect(x: 10, y: 100, width: 200, height: 120)
            ),
            TodoCardDropTarget(
                todoID: nextID,
                status: .todo,
                frame: CGRect(x: 10, y: 230, width: 200, height: 54)
            )
        ]
        let columns = [TodoColumnDropTarget(
            status: .todo,
            frame: CGRect(x: 0, y: 0, width: 220, height: 500)
        )]

        let upwardTarget = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 195, y: 148),
            draggedTodoID: sourceID,
            cards: cards,
            columns: columns,
            statuses: [],
            movingFrame: CGRect(x: 10, y: 88, width: 200, height: 120)
        )
        let downwardTarget = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 195, y: 172),
            draggedTodoID: sourceID,
            cards: cards,
            columns: columns,
            statuses: [],
            movingFrame: CGRect(x: 10, y: 112, width: 200, height: 120)
        )

        #expect(upwardTarget == TodoResolvedDropTarget(
            status: .todo,
            todoID: previousID,
            insertAfter: false
        ))
        #expect(downwardTarget == TodoResolvedDropTarget(
            status: .todo,
            todoID: nextID,
            insertAfter: true
        ))
    }

    @Test
    func edgeCollisionCatchesUpAcrossCardsAndIgnoresOtherColumns() {
        let sourceID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let firstID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let secondID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let otherColumnID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        let cards = [
            TodoCardDropTarget(
                todoID: sourceID,
                status: .todo,
                frame: CGRect(x: 10, y: 20, width: 200, height: 80)
            ),
            TodoCardDropTarget(
                todoID: firstID,
                status: .todo,
                frame: CGRect(x: 10, y: 110, width: 200, height: 50)
            ),
            TodoCardDropTarget(
                todoID: secondID,
                status: .todo,
                frame: CGRect(x: 10, y: 170, width: 200, height: 100)
            ),
            TodoCardDropTarget(
                todoID: otherColumnID,
                status: .todo,
                frame: CGRect(x: 240, y: 190, width: 200, height: 70)
            )
        ]

        let target = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 195, y: 170),
            draggedTodoID: sourceID,
            cards: cards,
            columns: [TodoColumnDropTarget(
                status: .todo,
                frame: CGRect(x: 0, y: 0, width: 220, height: 500)
            )],
            statuses: [],
            movingFrame: CGRect(x: 10, y: 130, width: 200, height: 80)
        )

        #expect(target == TodoResolvedDropTarget(
            status: .todo,
            todoID: secondID,
            insertAfter: true
        ))
    }

    @Test
    func crossColumnTargetWinsWhenPreviewStillPartlyOverlapsSourceColumn() {
        let sourceID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let sameColumnID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let nextColumnID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let cards = [
            TodoCardDropTarget(
                todoID: sourceID,
                status: .todo,
                frame: CGRect(x: 10, y: 20, width: 200, height: 80)
            ),
            TodoCardDropTarget(
                todoID: sameColumnID,
                status: .todo,
                frame: CGRect(x: 10, y: 110, width: 200, height: 80)
            ),
            TodoCardDropTarget(
                todoID: nextColumnID,
                status: .inProgress,
                frame: CGRect(x: 230, y: 110, width: 200, height: 80)
            )
        ]

        let target = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 250, y: 130),
            draggedTodoID: sourceID,
            cards: cards,
            columns: [TodoColumnDropTarget(
                status: .inProgress,
                frame: CGRect(x: 220, y: 0, width: 220, height: 500)
            )],
            statuses: [],
            movingFrame: CGRect(x: 150, y: 90, width: 200, height: 80)
        )

        #expect(target == TodoResolvedDropTarget(
            status: .inProgress,
            todoID: nextColumnID,
            insertAfter: false
        ))
    }

    @Test
    func edgeCollisionKeepsPreviousTargetWithinTwoPointHysteresis() {
        let sourceID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let targetID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let cards = [
            TodoCardDropTarget(
                todoID: sourceID,
                status: .todo,
                frame: CGRect(x: 10, y: 20, width: 200, height: 80)
            ),
            TodoCardDropTarget(
                todoID: targetID,
                status: .todo,
                frame: CGRect(x: 10, y: 110, width: 200, height: 80)
            )
        ]
        let previousTarget = TodoResolvedDropTarget(
            status: .todo,
            todoID: targetID,
            insertAfter: true
        )

        let maintained = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 195, y: 68),
            draggedTodoID: sourceID,
            cards: cards,
            columns: [TodoColumnDropTarget(
                status: .todo,
                frame: CGRect(x: 0, y: 0, width: 220, height: 400)
            )],
            statuses: [],
            movingFrame: CGRect(x: 10, y: 29, width: 200, height: 80),
            previousTarget: previousTarget
        )
        let released = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 195, y: 66),
            draggedTodoID: sourceID,
            cards: cards,
            columns: [TodoColumnDropTarget(
                status: .todo,
                frame: CGRect(x: 0, y: 0, width: 220, height: 400)
            )],
            statuses: [],
            movingFrame: CGRect(x: 10, y: 27, width: 200, height: 80),
            previousTarget: previousTarget
        )

        #expect(maintained == previousTarget)
        #expect(released == nil)
    }

    @Test
    func cardDragMapsCardGapsAndColumnBottomToStableDropTargets() {
        let sourceID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let otherID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let cards = [
            TodoCardDropTarget(
                todoID: sourceID,
                status: .todo,
                frame: CGRect(x: 10, y: 100, width: 200, height: 80)
            ),
            TodoCardDropTarget(
                todoID: otherID,
                status: .todo,
                frame: CGRect(x: 10, y: 190, width: 200, height: 80)
            )
        ]
        let columns = [TodoColumnDropTarget(
            status: .todo,
            frame: CGRect(x: 0, y: 80, width: 220, height: 400)
        )]

        let gapTarget = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 100, y: 185),
            draggedTodoID: sourceID,
            cards: cards,
            columns: columns,
            statuses: []
        )
        let bottomTarget = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 100, y: 350),
            draggedTodoID: sourceID,
            cards: cards,
            columns: columns,
            statuses: []
        )

        #expect(gapTarget == TodoResolvedDropTarget(
            status: .todo,
            todoID: otherID,
            insertAfter: false
        ))
        #expect(bottomTarget == TodoResolvedDropTarget(
            status: .todo,
            todoID: nil,
            insertAfter: false
        ))
    }

    @Test
    func statusSelectorTakesPriorityAsCrossColumnDropTarget() {
        let sourceID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let target = TodoDragTargetResolver.resolve(
            location: CGPoint(x: 250, y: 24),
            draggedTodoID: sourceID,
            cards: [],
            columns: [],
            statuses: [TodoStatusDropTarget(
                status: .done,
                frame: CGRect(x: 220, y: 0, width: 100, height: 48)
            )]
        )

        #expect(target == TodoResolvedDropTarget(
            status: .done,
            todoID: nil,
            insertAfter: false
        ))
    }

    @Test
    func cardDragProjectsNeighbourShiftsInsideAndAcrossColumns() {
        let first = makeTodo(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "First"
        )
        let moving = makeTodo(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            title: "Moving"
        )
        let last = makeTodo(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            title: "Last"
        )
        let original: [TodoStatus: [TodoDTO]] = [
            .todo: [first, moving, last],
            .inProgress: [],
            .done: []
        ]

        let withinColumn = TodoDragPresentation.columns(
            from: original,
            pendingDropPlacement: TodoDragPlacement(
                todoID: moving.uuid,
                destinationStatus: .todo,
                targetTodoID: last.uuid,
                insertAfter: true
            )
        )
        #expect(withinColumn[.todo]?.map(\.uuid) == [first.uuid, last.uuid, moving.uuid])

        let acrossColumns = TodoDragPresentation.columns(
            from: original,
            pendingDropPlacement: TodoDragPlacement(
                todoID: moving.uuid,
                destinationStatus: .inProgress,
                targetTodoID: nil,
                insertAfter: false
            )
        )
        #expect(acrossColumns[.todo]?.map(\.uuid) == [first.uuid, last.uuid])
        #expect(acrossColumns[.inProgress]?.map(\.uuid) == [moving.uuid])

        #expect(original[.todo]?.map(\.uuid) == [first.uuid, moving.uuid, last.uuid])
        #expect(original[.inProgress]?.isEmpty == true)
    }

    @Test
    func liveDragPlacementMovesTheBoardAndHandsOffToTheCommittedPlacement() {
        let first = makeTodo(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "First"
        )
        let moving = makeTodo(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            title: "Moving"
        )
        let last = makeTodo(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            title: "Last"
        )
        let original: [TodoStatus: [TodoDTO]] = [
            .todo: [first, moving, last],
            .inProgress: [],
            .done: []
        ]
        let placement = TodoDragPlacement(
            todoID: moving.uuid,
            destinationStatus: .todo,
            targetTodoID: last.uuid,
            insertAfter: true
        )

        let idle = TodoDragPresentation.columns(
            from: original,
            interactivePlacement: nil,
            pendingDropPlacement: nil
        )
        #expect(idle == original)

        let duringDrag = TodoDragPresentation.columns(
            from: original,
            interactivePlacement: placement,
            pendingDropPlacement: nil
        )
        #expect(duringDrag[.todo]?.map(\.uuid) == [first.uuid, last.uuid, moving.uuid])

        let afterLift = TodoDragPresentation.columns(
            from: original,
            interactivePlacement: nil,
            pendingDropPlacement: placement
        )
        #expect(afterLift == duringDrag)

        let stillHeld = TodoDragPresentation.columns(
            from: original,
            interactivePlacement: placement,
            pendingDropPlacement: TodoDragPlacement(
                todoID: moving.uuid,
                destinationStatus: .done,
                targetTodoID: nil,
                insertAfter: false
            )
        )
        #expect(stillHeld == duringDrag)
    }

    @Test
    func todoBoardRendersTheLiveDragTargetAndCommitsTheSamePlacement() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Features/Todo/TodoView.swift"),
            encoding: .utf8
        )

        #expect(source.contains("private var inlineDropPlacement: TodoDragPlacement?"))
        #expect(source.contains("interactivePlacement: inlineDropPlacement"))
        #expect(!source.contains("destinationStatus == todo.status"))
    }

    @Test
    func todoStatusControlsOnlyAppearWhenCreatingATodo() throws {
        #expect(TodoFormStatusSelectionPolicy.isVisible(targetTodoID: nil))
        #expect(!TodoFormStatusSelectionPolicy.isVisible(targetTodoID: UUID().uuidString))

        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Features/Todo/TodoModalViews.swift"),
            encoding: .utf8
        )

        #expect(!source.contains("await model.complete(todo)"))
        #expect(!source.contains("await model.reopen(todo)"))
        #expect(!source.contains("todo.action.complete"))
        #expect(!source.contains("todo.action.reopen"))
    }

    @Test
    func onlyTheSharedTodoLeaveActionFillsTheFooter() throws {
        let source = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Features/Todo/TodoModalViews.swift"),
            encoding: .utf8
        )

        let names = ["TodoModalPrimaryAction", "TodoModalDestructiveAction", "TodoModalLeaveAction", "TodoModalActionContent"]
        let starts = try names.map { try #require(source.range(of: "private struct \($0): View")).lowerBound }
        for (index, fills) in [false, false, true].enumerated() {
            let action = source[starts[index]..<starts[index + 1]]
            #expect(action.contains(".frame(maxWidth: .infinity)") == fills, "\(names[index])")
        }
    }

    @Test
    func todoCatalogResolvesFeatureAndCommonKeysInEverySupportedLocale() {
        let keys = [
            "todo.action.add",
            "todo.action.complete",
            "todo.action.clearCompleted",
            "todo.action.delete",
            "todo.action.leaveTag",
            "todo.action.status",
            "todo.action.reopen",
            "todo.confirm.clearCompletedTitle",
            "todo.confirm.clearCompletedMessage",
            "todo.confirm.discardTitle",
            "todo.confirm.discardMessage",
            "todo.confirm.discardAction",
            "todo.drag.dropHere",
            "todo.error.load",
            "todo.error.clearCompleted",
            "todo.success.clearCompletedTitle",
            "todo.detail.createdBy",
            "todo.detail.authorSelf",
            "todo.detail.due",
            "todo.detail.participantsCount",
            "todo.detail.participantsSummary",
            "todo.detail.participantsSummaryOthers",
            "todo.detail.authorBadge",
            "todo.detail.assignedBadge",
            "todo.action.assign",
            "todo.action.change",
            "todo.assigneePicker.selectedCount",
            "todo.error.replaceAssignees",
            "common.cancel",
            "common.done",
            "common.close",
            "common.edit",
            "common.save"
        ]
        let locales = ["ko", "en"]

        for localeIdentifier in locales {
            for key in keys {
                #expect(
                    todoLocalized(key, locale: Locale(identifier: localeIdentifier)) != key,
                    "\(key) was not resolved for \(localeIdentifier)"
                )
            }
        }
    }

    @Test
    func detailModalFitsShortContentAndCapsLongContentForIPhone13Mini() {
        let availableOverlayHeight: CGFloat = 780
        let maximumPanelHeight = availableOverlayHeight * TodoModalLayout.maximumPanelHeightRatio
        let fixedChromeHeight: CGFloat = 176

        #expect(TodoModalLayout.maximumPanelHeightRatio == 0.9)
        #expect(TodoModalLayout.bodyHeight(
            contentHeight: 148,
            maximumPanelHeight: maximumPanelHeight,
            fixedChromeHeight: fixedChromeHeight
        ) == 148)
        #expect(TodoModalLayout.bodyHeight(
            contentHeight: 900,
            maximumPanelHeight: maximumPanelHeight,
            fixedChromeHeight: fixedChromeHeight
        ) == 526)
    }

    @Test
    func destructiveConfirmationMapsDeleteAndLeaveActions() {
        #expect(TodoDestructiveConfirmation.delete.titleKey == "todo.confirm.deleteTitle")
        #expect(TodoDestructiveConfirmation.delete.messageKey == "todo.confirm.deleteMessage")
        #expect(TodoDestructiveConfirmation.delete.actionKey == "todo.action.delete")
        #expect(TodoDestructiveConfirmation.leaveTag.titleKey == "todo.confirm.leaveTitle")
        #expect(TodoDestructiveConfirmation.leaveTag.messageKey == "todo.confirm.leaveMessage")
        #expect(TodoDestructiveConfirmation.leaveTag.actionKey == "todo.confirm.leaveAction")
    }

    @Test(arguments: [
        (false, false, true),
        (true, false, false),
        (false, true, false),
        (true, true, false)
    ])
    func confirmationBlocksDuplicateActionsAndDismissalWhileWorking(
        isConfirming: Bool,
        isSaving: Bool,
        expected: Bool
    ) {
        #expect(TodoConfirmationPolicy.canBegin(
            isConfirming: isConfirming,
            isSaving: isSaving
        ) == expected)
        #expect(TodoConfirmationPolicy.canDismiss(
            isConfirming: isConfirming,
            isSaving: isSaving
        ) == expected)
    }

    @Test
    func loadSelectsFirstNonemptyColumnAndCountsTaggedTodos() async {
        let own = makeTodo(title: "Own", status: .todo)
        let tagged = makeTodo(title: "Shared", status: .todo, isTagged: true)
        let repository = FakeTodoRepository(board: makeBoard(todo: [own, tagged]))
        let model = TodoViewModel(repository: repository)

        await model.load()

        #expect(model.selectedStatus == .todo)
        #expect(model.count(for: .todo) == 2)
        #expect(model.selectedTodos.map(\.title) == ["Own", "Shared"])
    }

    @Test
    func malformedTodoIDDoesNotCrashWhenOpeningAnotherTodo() async {
        let malformed = makeTodo(rawID: "not-a-uuid", title: "Malformed")
        let valid = makeTodo(title: "Valid")
        let repository = FakeTodoRepository(board: makeBoard(todo: [malformed, valid]))
        let model = TodoViewModel(repository: repository)

        let firstFallback = malformed.uuid
        let secondFallback = malformed.uuid
        #expect(firstFallback == secondFallback)

        await model.load()
        let opened = model.open(todoID: valid.uuid)

        #expect(model.todos(for: .todo).map(\.id) == [valid.id])
        #expect(opened?.id == valid.id)
    }

    @Test(arguments: [true, false])
    func malformedCreateResponseFailsWithoutSuccessForEitherRefreshSetting(
        refreshBoard: Bool
    ) async {
        let existing = makeTodo(title: "Existing")
        let malformed = makeTodo(rawID: "not-a-uuid", title: "Malformed")
        let original = makeBoard(todo: [existing])
        let repository = FakeTodoRepository(
            board: original,
            createResponse: malformed
        )
        let cache = TodoMutationCacheSpy()
        let haptics = DPHapticCenter()
        let model = TodoViewModel(
            repository: repository,
            hapticCenter: haptics,
            cache: cache
        )

        await model.load(accountID: 42)
        let savedBoardCount = await cache.savedBoardCount()
        let boardBefore = model.board
        var draft = TodoDraft()
        draft.title = "Created"

        let succeeded = await model.create(
            draft: draft,
            accountID: 42,
            refreshBoard: refreshBoard
        )

        #expect(!succeeded)
        #expect(model.errorKey == "todo.error.create")
        #expect(haptics.event?.kind == .error)
        #expect(model.board == boardBefore)
        #expect(await cache.savedBoardCount() == savedBoardCount)
    }

    @Test
    func malformedUpdateResponseFailsWithoutPatchingOrCaching() async {
        let todo = makeTodo(title: "Existing")
        let malformed = makeTodo(rawID: "not-a-uuid", title: "Malformed")
        let original = makeBoard(todo: [todo])
        let repository = FakeTodoRepository(
            board: original,
            updateResponse: malformed
        )
        let cache = TodoMutationCacheSpy()
        let haptics = DPHapticCenter()
        let model = TodoViewModel(
            repository: repository,
            hapticCenter: haptics,
            cache: cache
        )

        await model.load(accountID: 42)
        let savedBoardCount = await cache.savedBoardCount()
        let boardBefore = model.board
        var draft = TodoDraft(todo: todo)
        draft.title = "Updated"

        let succeeded = await model.update(todo: todo, draft: draft)

        #expect(!succeeded)
        #expect(model.errorKey == "todo.error.update")
        #expect(haptics.event?.kind == .error)
        #expect(model.board == boardBefore)
        #expect(await cache.savedBoardCount() == savedBoardCount)
    }

    @Test
    func wrongValidUpdateResponseFailsWithoutPatchingOrCaching() async {
        let todoID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let wrongID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let todo = makeTodo(id: todoID, title: "Existing")
        let wrong = makeTodo(id: wrongID, title: "Unexpected", status: .done)
        let original = makeBoard(todo: [todo], inProgress: [wrong])
        let repository = FakeTodoRepository(
            board: original,
            updateResponse: wrong
        )
        let cache = TodoMutationCacheSpy()
        let haptics = DPHapticCenter()
        let model = TodoViewModel(
            repository: repository,
            hapticCenter: haptics,
            cache: cache
        )

        await model.load(accountID: 42)
        let savedBoardCount = await cache.savedBoardCount()
        let boardBefore = model.board
        var draft = TodoDraft(todo: todo)
        draft.title = "Updated"

        let succeeded = await model.update(todo: todo, draft: draft)

        #expect(!succeeded)
        #expect(model.errorKey == "todo.error.update")
        #expect(haptics.event?.kind == .error)
        #expect(model.board == boardBefore)
        #expect(await cache.savedBoardCount() == savedBoardCount)
    }

    @Test
    func malformedStatusResponseFailsWithoutPatchingOrCaching() async {
        let todo = makeTodo(title: "Existing")
        let malformed = makeTodo(rawID: "not-a-uuid", title: "Malformed")
        let original = makeBoard(todo: [todo])
        let repository = FakeTodoRepository(
            board: original,
            statusResponse: malformed
        )
        let cache = TodoMutationCacheSpy()
        let haptics = DPHapticCenter()
        let model = TodoViewModel(
            repository: repository,
            hapticCenter: haptics,
            cache: cache
        )

        await model.load(accountID: 42)
        let savedBoardCount = await cache.savedBoardCount()
        let boardBefore = model.board
        let selectedStatusBefore = model.selectedStatus

        let succeeded = await model.move(todo, to: TodoStatus.inProgress)

        #expect(!succeeded)
        #expect(model.errorKey == "todo.error.status")
        #expect(haptics.event?.kind == .error)
        #expect(model.board == boardBefore)
        #expect(model.selectedStatus == selectedStatusBefore)
        #expect(await cache.savedBoardCount() == savedBoardCount)
    }

    @Test
    func wrongValidStatusResponseFailsWithoutPatchingOrCaching() async {
        let todoID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let wrongID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        let todo = makeTodo(id: todoID, title: "Existing")
        let wrong = makeTodo(id: wrongID, title: "Unexpected", status: .done)
        let original = makeBoard(todo: [todo], inProgress: [wrong])
        let repository = FakeTodoRepository(
            board: original,
            statusResponse: wrong
        )
        let cache = TodoMutationCacheSpy()
        let haptics = DPHapticCenter()
        let model = TodoViewModel(
            repository: repository,
            hapticCenter: haptics,
            cache: cache
        )

        await model.load(accountID: 42)
        let savedBoardCount = await cache.savedBoardCount()
        let boardBefore = model.board
        let selectedStatusBefore = model.selectedStatus

        let succeeded = await model.move(todo, to: TodoStatus.inProgress)

        #expect(!succeeded)
        #expect(model.errorKey == "todo.error.status")
        #expect(haptics.event?.kind == .error)
        #expect(model.board == boardBefore)
        #expect(model.selectedStatus == selectedStatusBefore)
        #expect(await cache.savedBoardCount() == savedBoardCount)
    }

    @Test
    func malformedCrossColumnDropResponseRollsBackOptimisticBoard() async {
        let todo = makeTodo(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "Existing"
        )
        let malformed = makeTodo(rawID: "not-a-uuid", title: "Malformed")
        let original = makeBoard(todo: [todo])
        let repository = FakeTodoRepository(
            board: original,
            statusResponse: malformed
        )
        let cache = TodoMutationCacheSpy()
        let haptics = DPHapticCenter()
        let model = TodoViewModel(
            repository: repository,
            hapticCenter: haptics,
            cache: cache
        )

        await model.load(accountID: 42)
        let savedBoardCount = await cache.savedBoardCount()
        let selectedStatusBefore = model.selectedStatus

        let succeeded = await model.drop(todoID: todo.uuid, into: TodoStatus.inProgress)

        #expect(!succeeded)
        #expect(model.board == original)
        #expect(model.selectedStatus == selectedStatusBefore)
        #expect(model.errorKey == "todo.error.status")
        #expect(haptics.event?.kind == .error)
        #expect(await cache.savedBoardCount() == savedBoardCount)
    }

    @Test
    func wrongValidCrossColumnDropResponseRollsBackOptimisticBoard() async {
        let todoID = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
        let wrongID = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!
        let todo = makeTodo(id: todoID, title: "Existing")
        let wrong = makeTodo(id: wrongID, title: "Unexpected", status: .inProgress)
        let original = makeBoard(todo: [todo], inProgress: [wrong])
        let repository = FakeTodoRepository(
            board: original,
            statusResponse: wrong
        )
        let cache = TodoMutationCacheSpy()
        let haptics = DPHapticCenter()
        let model = TodoViewModel(
            repository: repository,
            hapticCenter: haptics,
            cache: cache
        )

        await model.load(accountID: 42)
        let savedBoardCount = await cache.savedBoardCount()

        let succeeded = await model.drop(
            todoID: todo.uuid,
            into: TodoStatus.inProgress
        )

        #expect(!succeeded)
        #expect(model.board == original)
        #expect(model.selectedStatus == TodoStatus.todo)
        #expect(model.errorKey == "todo.error.status")
        #expect(haptics.event?.kind == .error)
        #expect(await cache.savedBoardCount() == savedBoardCount)
    }

    @Test
    func taggedTodoCanMoveStatusWithoutOwnerEdit() async {
        let todo = makeTodo(status: .todo, isTagged: true)
        let repository = FakeTodoRepository(board: makeBoard(todo: [todo]))
        let model = TodoViewModel(repository: repository)

        let succeeded = await model.move(todo, to: .inProgress)
        let change = await repository.statusChange

        #expect(succeeded)
        #expect(change?.id == UUID(uuidString: todo.id))
        #expect(change?.request.status == .inProgress)
        #expect(change?.request.orderedIds.isEmpty == true)
    }

    @Test(arguments: [
        (TodoStatus.todo, TodoStatus.inProgress),
        (TodoStatus.inProgress, TodoStatus.todo)
    ])
    func detailStatusControlMovesDirectlyBetweenActiveColumns(
        source: TodoStatus,
        destination: TodoStatus
    ) async {
        let todo = makeTodo(status: source)
        let repository = FakeTodoRepository(
            board: source == .todo
                ? makeBoard(todo: [todo])
                : makeBoard(inProgress: [todo])
        )
        let model = TodoViewModel(repository: repository)

        let succeeded = await model.move(todo, to: destination)
        let change = await repository.statusChange

        #expect(succeeded)
        #expect(change?.id == todo.uuid)
        #expect(change?.request.status == destination)
        #expect(change?.request.orderedIds.isEmpty == true)
    }

    @Test
    func notificationTodoSelectsItsColumnForPresentation() async {
        let todo = makeTodo(status: .inProgress)
        let repository = FakeTodoRepository(board: makeBoard(inProgress: [todo]))
        let model = TodoViewModel(repository: repository)

        await model.load()
        let opened = model.open(todoID: todo.uuid)

        #expect(opened?.id == todo.id)
        #expect(model.selectedStatus == .inProgress)
    }

    @Test
    func updatePreservesEveryExistingAttachmentID() async {
        let todo = makeTodo(hasAttachments: true)
        let first = makeAttachment(id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!)
        let second = makeAttachment(id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!)
        let repository = FakeTodoRepository(
            board: makeBoard(todo: [todo]),
            attachments: [first, second]
        )
        let model = TodoViewModel(repository: repository)

        await model.loadAttachments(for: todo)
        var draft = TodoDraft(todo: todo)
        draft.title = "Updated"
        draft.orderedAttachmentIDs = [first.id, second.id]
        let succeeded = await model.update(todo: todo, draft: draft)
        let update = await repository.updateRequest

        #expect(succeeded)
        #expect(update?.request.orderedAttachmentIds == [first.id, second.id])
    }

    @Test
    func detailAttachmentPreloadCachesFilesForEditing() async {
        let todo = makeTodo(hasAttachments: true)
        let attachment = makeAttachment(id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!)
        let repository = FakeTodoRepository(
            board: makeBoard(todo: [todo]),
            attachments: [attachment]
        )
        let model = TodoViewModel(repository: repository)

        await model.loadAttachments(for: todo)

        #expect(model.attachmentsByTodoID[todo.uuid] == [attachment])
        #expect(model.errorKey == nil)
    }

    @Test
    func failedDetailAttachmentPreloadKeepsEditingLockedAndReportsError() async {
        let todo = makeTodo(hasAttachments: true)
        let repository = FakeTodoRepository(
            board: makeBoard(todo: [todo]),
            shouldFailAttachmentFetch: true
        )
        let model = TodoViewModel(repository: repository)

        await model.loadAttachments(for: todo)

        #expect(model.attachmentsByTodoID[todo.uuid] == nil)
        #expect(model.errorKey == "todo.error.attachments")
    }

    @Test
    func sameColumnMoveSendsTheCompleteViewerOrder() async {
        let first = makeTodo(id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, title: "First")
        let tagged = makeTodo(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            title: "Shared",
            isTagged: true
        )
        let repository = FakeTodoRepository(board: makeBoard(todo: [first, tagged]))
        let model = TodoViewModel(repository: repository)

        await model.load()

        await model.moveWithinSelectedColumn(tagged, offset: -1)
        let reorder = await repository.positionRequest

        #expect(reorder?.status == .todo)
        #expect(reorder?.orderedIds == [tagged.uuid, first.uuid])
    }

    @Test
    func cardDropOptimisticallyReordersOwnedAndTaggedTodosInOneViewerOrder() async {
        let first = makeTodo(id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, title: "First")
        let tagged = makeTodo(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            title: "Shared",
            isTagged: true
        )
        let repository = FakeTodoRepository(board: makeBoard(todo: [first, tagged]))
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()

        let succeeded = await model.drop(
            todoID: tagged.uuid,
            into: .todo,
            relativeTo: first.uuid,
            insertAfter: false
        )
        let request = await repository.positionRequest

        #expect(succeeded)
        // Lift, slot changes, and drop already have dedicated drag feedback;
        // a successful reorder must not add another result tick.
        #expect(haptics.event == nil)
        #expect(model.todos(for: .todo).map(\.uuid) == [tagged.uuid, first.uuid])
        #expect(request == TodoPositionUpdateRequest(status: .todo, orderedIds: [tagged.uuid, first.uuid]))
    }

    @Test
    func crossColumnDropSendsTheCompleteDestinationOrderAndUpdatesStatus() async {
        let moving = makeTodo(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "Shared",
            status: .todo,
            isTagged: true
        )
        let existing = makeTodo(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            title: "Existing",
            status: .inProgress
        )
        let repository = FakeTodoRepository(board: makeBoard(todo: [moving], inProgress: [existing]))
        let model = TodoViewModel(repository: repository)
        await model.load()

        let succeeded = await model.drop(
            todoID: moving.uuid,
            into: .inProgress,
            relativeTo: existing.uuid,
            insertAfter: true
        )
        let change = await repository.statusChange

        #expect(succeeded)
        #expect(model.todos(for: .todo).isEmpty)
        #expect(model.todos(for: .inProgress).map(\.uuid) == [existing.uuid, moving.uuid])
        #expect(model.todos(for: .inProgress).last?.status == .inProgress)
        #expect(change?.id == moving.uuid)
        #expect(change?.request == TodoStatusChangeRequest(
            status: .inProgress,
            orderedIds: [existing.uuid, moving.uuid]
        ))
    }

    @Test
    func failedDropRestoresTheOriginalBoardAndExposesReorderError() async {
        let first = makeTodo(id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, title: "First")
        let second = makeTodo(id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!, title: "Second")
        let original = makeBoard(todo: [first, second])
        let repository = FakeTodoRepository(board: original, shouldFailPositionUpdate: true)
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()

        let succeeded = await model.drop(
            todoID: second.uuid,
            into: .todo,
            relativeTo: first.uuid,
            insertAfter: false
        )

        #expect(!succeeded)
        #expect(model.board == original)
        #expect(model.errorKey == "todo.error.reorder")
        #expect(haptics.event?.kind == .error)
    }

    @Test
    func statusMoveKeepsAssignees() async {
        let friend = MemberPreviewDTO(id: 7, name: "Friend", teamId: nil, team: nil, hasProfilePhoto: false, profilePhotoVersion: 0)
        let todo = makeTodo(tags: [friend], assignees: [friend])
        let repository = FakeTodoRepository(board: makeBoard(todo: [todo]))
        let model = TodoViewModel(repository: repository, hapticCenter: DPHapticCenter())
        await model.load()

        let moved = await model.drop(todoID: todo.uuid, into: .inProgress)

        #expect(moved)
        #expect(model.todos(for: .inProgress).first?.assignees == [friend])
    }

    @Test
    func bannedWordingStopsATodoBeforeItReachesTheRepository() async {
        let defaults = UserDefaults(suiteName: "todo-content-filter-\(UUID().uuidString)")!
        defaults.set(["시발"], forKey: "dp-banned-words")
        // Never loaded, so the cached list is the whole list and no request is made.
        let contentFilter = ContentFilterStore(defaults: defaults)
        let repository = FakeTodoRepository(board: makeBoard())
        let model = TodoViewModel(repository: repository, contentFilter: contentFilter)
        var draft = TodoDraft(status: .inProgress)
        draft.title = "시발 회의"

        let succeeded = await model.create(draft: draft)
        let request = await repository.createRequest

        #expect(!succeeded)
        #expect(request == nil)
        #expect(model.errorKey == "todo.error.contentFilter")
    }
}

private actor FakeTodoRepository: TodoRepository {
    var board: TodoBoardDTO
    let attachments: [AttachmentDTO]
    let createResponse: TodoDTO?
    let updateResponse: TodoDTO?
    let statusResponse: TodoDTO?
    let cleanupResponse: TodoCompletedCleanupResponse?
    let postCleanupBoard: TodoBoardDTO?
    var updateRequest: (id: TodoID, request: TodoRequest)?
    var statusChange: (id: TodoID, request: TodoStatusChangeRequest)?
    var positionRequest: TodoPositionUpdateRequest?
    var createRequest: TodoRequest?
    var completedCleanupIDs: [TodoID]?
    var fetchBoardCount = 0
    let shouldFailPositionUpdate: Bool
    let shouldFailAttachmentFetch: Bool

    init(
        board: TodoBoardDTO,
        attachments: [AttachmentDTO] = [],
        shouldFailPositionUpdate: Bool = false,
        shouldFailAttachmentFetch: Bool = false,
        createResponse: TodoDTO? = nil,
        updateResponse: TodoDTO? = nil,
        statusResponse: TodoDTO? = nil,
        cleanupResponse: TodoCompletedCleanupResponse? = nil,
        postCleanupBoard: TodoBoardDTO? = nil
    ) {
        self.board = board
        self.attachments = attachments
        self.createResponse = createResponse
        self.updateResponse = updateResponse
        self.statusResponse = statusResponse
        self.cleanupResponse = cleanupResponse
        self.postCleanupBoard = postCleanupBoard
        self.shouldFailPositionUpdate = shouldFailPositionUpdate
        self.shouldFailAttachmentFetch = shouldFailAttachmentFetch
    }

    func fetchBoard() async throws -> TodoBoardDTO {
        fetchBoardCount += 1
        return board
    }
    func fetchFriends() async throws -> [FriendDTO] { [] }
    func fetchAttachments(todoID: TodoID) async throws -> [AttachmentDTO] {
        if shouldFailAttachmentFetch {
            throw CocoaError(.fileReadUnknown)
        }
        return attachments
    }
    func create(_ request: TodoRequest) async throws -> TodoDTO {
        createRequest = request
        guard let todo = (board.todo + board.inProgress + board.done).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        return createResponse ?? todo
    }

    func update(id: TodoID, request: TodoRequest) async throws -> TodoDTO {
        updateRequest = (id, request)
        return updateResponse ?? board.todo[0]
    }

    func delete(id: TodoID) async throws {}
    func complete(id: TodoID) async throws -> TodoDTO {
        statusResponse ?? board.todo[0]
    }
    func reopen(id: TodoID) async throws -> TodoDTO {
        statusResponse ?? board.todo[0]
    }

    func changeStatus(id: TodoID, request: TodoStatusChangeRequest) async throws -> TodoDTO {
        statusChange = (id, request)
        if let statusResponse { return statusResponse }
        return try todo(id: id)
    }

    func updatePositions(_ request: TodoPositionUpdateRequest) async throws {
        if shouldFailPositionUpdate {
            throw CocoaError(.fileWriteUnknown)
        }
        positionRequest = request
    }

    func leaveTag(id: TodoID) async throws {}

    func replaceAssignees(id: TodoID, assigneeIDs: [MemberID]) async throws -> TodoDTO {
        try todo(id: id)
    }

    func clearCompleted(todoIDs: [TodoID]) async throws -> TodoCompletedCleanupResponse {
        completedCleanupIDs = todoIDs
        guard let cleanupResponse else { throw CocoaError(.fileNoSuchFile) }
        if let postCleanupBoard {
            board = postCleanupBoard
        }
        return cleanupResponse
    }

    private func todo(id: TodoID) throws -> TodoDTO {
        guard let todo = (board.todo + board.inProgress + board.done)
            .first(where: { $0.uuid == id })
        else {
            throw CocoaError(.fileNoSuchFile)
        }
        return todo
    }
}

private actor TodoMutationCacheSpy: OfflineCacheProviding {
    private var savedBoards: [TodoBoardDTO] = []

    func savedBoardCount() -> Int { savedBoards.count }

    func saveAccount(_ snapshot: OfflineAccountSnapshot) async throws {}
    func saveAccount(member: LoginMember, friends: [FriendDTO], dDays: [DDayDTO], now: Date) async throws {}
    func loadAccount(memberID: MemberID) async -> OfflineAccountSnapshot? { nil }
    func saveMonth(_ snapshot: OfflineMonthSnapshot) async throws {}
    func loadMonth(accountID: MemberID, key: OfflineMonthKey) async -> OfflineMonthSnapshot? { nil }
    func loadCachedMonths(accountID: MemberID, around current: OfflineMonthKey) async -> [OfflineMonthSnapshot] { [] }
    func saveTodoBoard(accountID: MemberID, board: TodoBoardDTO, now: Date) async throws {
        savedBoards.append(board)
    }
    func loadTodoBoard(accountID: MemberID) async -> TodoBoardDTO? { nil }
    func searchSchedules(accountID: MemberID, query: String, keys: [OfflineMonthKey]?) async -> [ScheduleSearchResultDTO] { [] }
    func purge(accountID: MemberID) async throws {}
}

private func makeTodo(
    id: UUID = UUID(),
    rawID: String? = nil,
    title: String = "Todo",
    status: TodoStatus = .todo,
    isTagged: Bool = false,
    hasAttachments: Bool = false,
    tags: [MemberPreviewDTO] = [],
    assignees: [MemberPreviewDTO] = []
) -> TodoDTO {
    TodoDTO(
        id: rawID ?? id.uuidString,
        title: title,
        content: "Details",
        position: 0,
        status: status,
        createdDate: LocalDateTimeValue(rawValue: "2026-08-12T10:00:00"),
        completedDate: nil,
        dueDate: DateOnly(rawValue: "2026-08-20"),
        isOverdue: false,
        isTagged: isTagged,
        owner: isTagged ? "Owner" : "Me",
        taggedByMember: nil,
        tags: tags,
        hasAttachments: hasAttachments,
        assignees: assignees,
        isAssignedToMe: false
    )
}

private func makeBoard(
    todo: [TodoDTO] = [],
    inProgress: [TodoDTO] = [],
    done: [TodoDTO] = []
) -> TodoBoardDTO {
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

private func makeAttachment(id: UUID) -> AttachmentDTO {
    AttachmentDTO(
        id: id,
        contextType: .todo,
        contextId: UUID().uuidString,
        originalFilename: "file.pdf",
        contentType: "application/pdf",
        size: 100,
        hasThumbnail: false,
        thumbnailUrl: nil,
        orderIndex: 0,
        createdAt: "2026-08-12T10:00:00+09:00",
        createdBy: 1
    )
}
