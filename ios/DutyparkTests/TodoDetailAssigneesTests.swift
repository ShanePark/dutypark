import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Dutypark

/// The redesigned detail (R3–R9): participants, the phone summary, the assignee picker and
/// the `PUT /todos/{id}/assignees` contract.
@MainActor
struct TodoDetailAssigneesTests {
    // MARK: Participants (R4)

    /// On a to-do shared with you the author leads, then every tagged member in tag order,
    /// you included and named "me". Each person appears once.
    @Test
    func participantsOnASharedTodoLeadWithTheAuthorThenTheTagsInOrder() {
        let me = todoLocalized("todo.field.me")
        let author = member(7, "박태호", hasProfilePhoto: true)
        let todo = makeTodo(
            isTagged: true,
            owner: "박태호",
            taggedByMember: author,
            tags: [member(3, "이동현"), member(42, "나"), member(7, "박태호"), member(3, "이동현")],
            assignees: [member(42, "나"), member(7, "박태호")]
        )

        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)

        #expect(participants.map(\.memberID) == [7, 3, 42])
        #expect(participants.map(\.name) == ["박태호", "이동현", me])
        #expect(participants.map(\.isAuthor) == [true, false, false])
        #expect(participants.map(\.isAssigned) == [true, false, true])
        #expect(participants[0].hasProfilePhoto == true && participants[0].profilePhotoVersion == 4)
    }

    /// On your own to-do you are the author, named "me", wearing the account's photo.
    @Test
    func participantsOnYourOwnTodoLeadWithYou() {
        let me = todoLocalized("todo.field.me")
        let todo = makeTodo(
            isTagged: false,
            owner: "박재현",
            tags: [member(1, "김하나"), member(2, "이두리")],
            assignees: [member(2, "이두리")]
        )
        let photo = DPAccountProfilePhoto(hasProfilePhoto: true, profilePhotoVersion: 9)

        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42, accountPhoto: photo)

        #expect(participants.map(\.memberID) == [42, 1, 2])
        #expect(participants.map(\.name) == [me, "김하나", "이두리"])
        #expect(participants.map(\.isAuthor) == [true, false, false])
        #expect(participants.map(\.isAssigned) == [false, false, true])
        #expect(participants[0].hasProfilePhoto == true && participants[0].profilePhotoVersion == 9)

        // Without the account's profile the photo is unknown, so the avatar still asks.
        let unknown = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)
        #expect(unknown[0].hasProfilePhoto == nil)
    }

    /// An older shared to-do remembers its author by name only: the author still leads,
    /// without a face, and cannot be picked.
    @Test
    func aNameOnlyAuthorStillLeadsTheParticipants() {
        let todo = makeTodo(isTagged: true, owner: "박태호", tags: [member(42, "나")])

        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)

        #expect(participants.map(\.memberID) == [nil, 42])
        #expect(participants.map(\.name) == ["박태호", todoLocalized("todo.field.me")])
        #expect(participants[0].isAuthor)
        #expect(participants[0].hasProfilePhoto == false)
        #expect(TodoAssigneePickerSelection.candidates(from: participants).map(\.memberID) == [42])
    }

    // MARK: Summary (R5)

    @Test
    func summaryNamesTheAuthorAndCountsTheOthers() {
        let todo = makeTodo(
            isTagged: true, owner: "지은", taggedByMember: member(7, "지은"),
            tags: [member(42, "나"), member(3, "민수"), member(4, "서연")]
        )
        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)

        let ko = Locale(identifier: "ko")
        let en = Locale(identifier: "en")
        #expect(TodoParticipantSummary.text(for: participants, locale: ko) == "지은 외 3명")
        #expect(TodoParticipantSummary.text(for: participants, locale: en) == "지은 and 3 others")
        #expect(TodoParticipantSummary.text(for: Array(participants.prefix(2)), locale: en) == "지은 and 1 other")
        #expect(TodoParticipantSummary.text(for: Array(participants.prefix(1)), locale: ko) == "지은")
        #expect(TodoParticipantSummary.text(for: [], locale: ko).isEmpty)
        #expect(TodoParticipantSummary.sheetTitle(count: 4, locale: ko) == "참여자 4")
        #expect(TodoParticipantSummary.sheetTitle(count: 4, locale: en) == "Participants 4")
        #expect(TodoParticipantSummary.maximumAvatars == 4)
    }

    @Test
    func headerNamesTheAuthorOrYou() {
        let ko = Locale(identifier: "ko")
        let en = Locale(identifier: "en")
        let shared = makeTodo(isTagged: true, owner: "지은", taggedByMember: member(7, "지은"))
        let own = makeTodo(isTagged: false, owner: "박재현")

        #expect(TodoDetailHeader.createdBy(shared, timestamp: "11월 28일 오후 3:12", locale: ko) == "지은 · 11월 28일 오후 3:12 작성")
        #expect(TodoDetailHeader.createdBy(own, timestamp: "Nov 28, 3:12 PM", locale: en) == "Created by you · Nov 28, 3:12 PM")
        #expect(TodoDetailHeader.createdBy(own, timestamp: "11월 28일", locale: ko) == "나 · 11월 28일 작성")
    }

    // MARK: Picker (R7)

    /// The picker lists every participant who can be picked, author first, with the
    /// current assignees checked. Done sends the ids in participant order.
    @Test
    func pickerStartsFromTheCurrentAssigneesAndSendsParticipantOrder() {
        let todo = makeTodo(
            isTagged: true, owner: "지은", taggedByMember: member(7, "지은"),
            tags: [member(42, "나"), member(3, "민수")],
            assignees: [member(3, "민수"), member(7, "지은")]
        )
        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)
        var selection = TodoAssigneePickerSelection(todo: todo)

        #expect(selection.selectedIDs == [3, 7])
        #expect(!selection.hasChanges(from: todo))
        selection.toggle(42)
        selection.toggle(7)
        #expect(selection.hasChanges(from: todo))
        #expect(selection.orderedIDs(in: participants) == [42, 3], "Author, then tags in order")
        selection.toggle(3)
        selection.toggle(42)
        #expect(selection.orderedIDs(in: participants).isEmpty, "Unchecking everyone is allowed")
        #expect(TodoAssigneePickerFeedback.toggle(isEnabled: true) == .selection)
        #expect(TodoAssigneePickerFeedback.toggle(isEnabled: false) == nil)
    }

    // MARK: View model

    @Test
    func replaceAssigneesSavesOnceAndPatchesTheDetailFromTheResponse() async throws {
        let todo = makeTodo(isTagged: false, owner: "나", tags: [member(3, "민수")])
        let saved = makeTodo(id: todo.id, isTagged: false, owner: "나", tags: [member(3, "민수")], assignees: [member(3, "민수")])
        let repository = AssigneeRepository(board: board(todo), response: saved)
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()

        let succeeded = await model.replaceAssignees(todo: todo, ids: [3])

        #expect(succeeded)
        #expect(await repository.calls.map(\.ids) == [[3]])
        #expect(await repository.calls.map(\.id) == [todo.uuid])
        #expect(model.todos(for: .todo).first?.assignees == [member(3, "민수")])
        #expect(haptics.event?.kind == .success)
        #expect(model.errorKey == nil)
    }

    @Test
    func anUnchangedSelectionClosesWithoutARequestOrFeedback() async {
        let todo = makeTodo(isTagged: false, owner: "나", tags: [member(3, "민수")], assignees: [member(3, "민수")])
        let repository = AssigneeRepository(board: board(todo), response: todo)
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()

        #expect(await model.replaceAssignees(todo: todo, ids: [3]))
        #expect(await repository.calls.isEmpty)
        #expect(haptics.event == nil)
    }

    @Test
    func aFailedSaveSurfacesTheReplaceErrorWithErrorFeedback() async {
        let todo = makeTodo(isTagged: false, owner: "나", tags: [member(3, "민수")])
        let repository = AssigneeRepository(board: board(todo), response: nil)
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()

        let succeeded = await model.replaceAssignees(todo: todo, ids: [3])

        #expect(!succeeded)
        #expect(await repository.calls.count == 1)
        #expect(model.errorKey == "todo.error.replaceAssignees")
        #expect(haptics.event?.kind == .error)
        #expect(model.todos(for: .todo).first?.assignees.isEmpty == true)
        #expect(todoLocalized("todo.error.replaceAssignees", locale: Locale(identifier: "en")) == "Couldn't change assignees.")
    }

    /// Q6: the picker needs the network; offline, Done fails with the offline error.
    @Test
    func offlineDoneReturnsTheOfflineErrorWithoutARequest() async {
        let todo = makeTodo(isTagged: false, owner: "나", tags: [member(3, "민수")])
        let repository = AssigneeRepository(board: board(todo), response: todo)
        let model = TodoViewModel(repository: repository, hapticCenter: DPHapticCenter())
        model.configureSession(accountID: 42, availability: .offline)

        #expect(!(await model.replaceAssignees(todo: todo, ids: [3])))
        #expect(model.errorKey == "todo.error.offlineReadOnly")
        #expect(await repository.calls.isEmpty)
    }

    // MARK: Repository (§3.1)

    @Test
    func repositoryPutsTheWholeAssigneeList() async throws {
        let todo = makeTodo(isTagged: false, owner: "나", tags: [member(3, "민수")], assignees: [member(3, "민수")])
        let responseData = try JSONEncoder().encode(todo)
        let recorder = AssigneeRequestRecorder()
        AssigneeURLProtocolStub.handler = { request in
            recorder.record(request, body: Self.requestBody(request))
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                responseData
            )
        }
        defer { AssigneeURLProtocolStub.handler = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AssigneeURLProtocolStub.self]
        let repository = TodoAPIRepository(client: APIClient(
            baseURL: URL(string: "https://dutypark.test/api/")!,
            session: URLSession(configuration: configuration)
        ))

        let response = try await repository.replaceAssignees(id: todo.uuid, assigneeIDs: [3, 42])

        #expect(response == todo)
        let request = try #require(recorder.requests.first)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/api/todos/\(todo.uuid.uuidString)/assignees")
        let body = try #require(recorder.bodies.first ?? nil)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["assigneeIds"] as? [Int] == [3, 42])
        #expect(json.count == 1)
    }

    // MARK: Source checks (R2, R3, R8, R9)

    @Test
    func detailDropsTheAuthorRowAndShowsTheCreatedByLine() throws {
        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        #expect(!detail.contains("todo.field.owner"))
        #expect(!detail.contains("detailAuthorItems"))
        #expect(!detail.contains("detailTagItems"))
        #expect(detail.contains("TodoDetailHeader.createdBy("))
        #expect(detail.contains("TodoMemberTagAdapter.detailParticipants(of: currentTodo"))
        #expect(detail.contains("TodoMemberTagAdapter.detailAssigneeItems(of: currentTodo, accountID: accountID)"))
        #expect(detail.contains(#"todoLocalized("todo.field.status")"#))
        #expect(detail.contains(#"todoLocalized("todo.detail.due")"#))
        #expect(detail.contains(#"todoLocalized("todo.field.assignees")"#))
        #expect(detail.contains(#"todoLocalized("todo.field.tags")"#))
        #expect(detail.contains(#"todoLocalized("todo.action.change")"#))
        #expect(detail.contains(#"todoLocalized("todo.action.assign")"#))
        // R7: assignees are edited in place; nothing opens on top of the detail.
        #expect(!detail.contains("TodoAssigneePickerSheet"))
        #expect(!detail.contains("showingAssigneePicker"))
        #expect(detail.contains("TodoAssigneeEditorView("))
        #expect(detail.contains("TodoParticipantsSheet("))
        // R13: content stays selectable, with no copy button.
        #expect(detail.contains(".textSelection(.enabled)"))
        #expect(!detail.contains("UIPasteboard"))
    }

    /// R8: the tagged viewer's leave button is danger-tinted, keeps the `.warning` press,
    /// and sits beside the report menu; no extra "more" button is added.
    @Test
    func leaveUsesTheTintedDestructiveStyle() throws {
        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        let actionsStart = try #require(detail.range(of: "private var secondaryActions: some View"))
        let menuStart = try #require(detail.range(of: "private var reportMenu: some View"))
        let actions = String(detail[actionsStart.lowerBound..<menuStart.lowerBound])
        #expect(actions.contains("TodoModalLeaveAction(\n                    title: todoLocalized(\"todo.action.leaveTag\")"))
        #expect(actions.contains("reportMenu"))
        #expect(detail.components(separatedBy: #"Image(systemName: "ellipsis")"#).count == 2)

        let leaveStart = try #require(detail.range(of: "private struct TodoModalLeaveAction: View"))
        let leave = String(detail[leaveStart.lowerBound...].prefix(900))
        #expect(leave.contains(".buttonStyle(DPDestructiveOutlineButtonStyle(isTinted: true))"))
        #expect(!leave.contains("emitHaptic"))

        let style = try source(of: "Dutypark/Components/DPDestructiveOutlineButtonStyle.swift")
        #expect(style.contains("isTinted ? DPColor.dangerSoft"))
    }

    /// R3/R8: the status menu lives once, in the 상태 row of the property table, as a bordered
    /// button with the status dot, label and chevron. Offline the row shows a read-only badge.
    /// The footer holds only the actions.
    @Test
    func statusMenuLivesInThePropertyTableAndNotInTheFooter() throws {
        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        let tableStart = try #require(detail.range(of: "private var propertyTable: some View"))
        let rowStart = try #require(detail.range(of: "private func propertyRow<Value: View>("))
        let table = String(detail[tableStart.lowerBound..<rowStart.lowerBound])
        #expect(table.contains("propertyRow(todoLocalized(\"todo.field.status\")) {\n                statusControl\n            }"))

        let controlStart = try #require(detail.range(of: "private var statusControl: some View"))
        let menuStart = try #require(detail.range(of: "private var statusMenu: some View"))
        let blockedStart = try #require(detail.range(of: "private var statusChangeIsBlocked: Bool"))
        let control = String(detail[controlStart.lowerBound..<menuStart.lowerBound])
        let menu = String(detail[menuStart.lowerBound..<blockedStart.lowerBound])
        #expect(control.contains("if model.canPerformOnlineMutations {\n            statusMenu\n        } else {\n            statusBadge\n        }"))
        #expect(menu.contains("changeStatus(to: destination)"))
        #expect(menu.contains(".disabled(destination == currentStatus || statusChangeIsBlocked)"))
        #expect(menu.contains("TodoDetailStatusMenuLabel("))
        #expect(menu.contains("isLoading: isChangingStatus"))
        #expect(menu.contains(#"accessibilityIdentifier("todo.detail.status")"#))
        #expect(menu.contains(".disabled(statusChangeIsBlocked)"))
        // The view model gives the outcome feedback once the change completes.
        #expect(!menu.contains("emitHaptic"))
        #expect(detail.components(separatedBy: #"accessibilityIdentifier("todo.detail.status")"#).count == 2)

        let labelStart = try #require(detail.range(of: "private struct TodoDetailStatusMenuLabel: View"))
        let labelEnd = try #require(
            detail.range(of: "private struct TodoModalBorderedAction", range: labelStart.upperBound..<detail.endIndex)
        )
        let label = String(detail[labelStart.lowerBound..<labelEnd.lowerBound])
        #expect(label.contains(".fill(color)"))
        #expect(label.contains(#"Image(systemName: "chevron.down")"#))
        #expect(label.contains(".strokeBorder(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)"))
        #expect(label.contains("minHeight: DPSize.minimumTouchTarget"))

        let footerStart = try #require(detail.range(of: "private var footer: some View"))
        let reportStart = try #require(detail.range(of: "private var reportMenu: some View"))
        let footer = String(detail[footerStart.lowerBound..<reportStart.lowerBound])
        #expect(!footer.contains("statusMenu"))
        #expect(!footer.contains("statusAction"))
        #expect(!footer.contains("statusControl"))
        #expect(!detail.contains("TodoModalFooterActionLabel"))
    }

    // MARK: In-place editor (R7, R9)

    /// 변경 (or + 담당자 지정) enters edit mode with the current assignees checked. Toggles are
    /// local and tick `.selection`; 취소 discards them silently, without a request.
    @Test
    func editingStartsFromTheAssigneesAndCancelDiscardsSilently() async {
        let todo = makeTodo(
            isTagged: true, owner: "지은", taggedByMember: member(7, "지은"),
            tags: [member(42, "나"), member(3, "민수")],
            assignees: [member(3, "민수")]
        )
        let repository = AssigneeRepository(board: board(todo), response: todo)
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()
        let editor = TodoAssigneeEditor()

        #expect(!editor.isEditing)
        #expect(editor.selectedIDs.isEmpty)
        editor.begin(todo: todo)
        #expect(editor.isEditing)
        #expect(editor.selectedIDs == [3])
        #expect(haptics.event == nil, "Entering edit mode is not an outcome")

        editor.toggle(42, model: model)
        editor.toggle(3, model: model)
        #expect(editor.selectedIDs == [42])
        #expect(haptics.event?.kind == .selection)
        #expect(await repository.calls.isEmpty, "Toggling only changes local state")
        #expect(model.todos(for: .todo).first?.assignees == [member(3, "민수")])

        let lastEvent = haptics.event
        editor.cancel()
        #expect(!editor.isEditing)
        #expect(editor.selectedIDs.isEmpty)
        #expect(haptics.event == lastEvent, "취소 is silent")
        #expect(await repository.calls.isEmpty)

        // A new edit starts again from the saved assignees, not the discarded draft.
        editor.begin(todo: todo)
        #expect(editor.selectedIDs == [3])
    }

    /// 완료 saves the whole selection once, in participant order, then leaves edit mode; the
    /// detail reads the patched to-do and the view model gives `.success`.
    @Test
    func doneSavesTheSelectionOnceAndLeavesEditMode() async {
        let todo = makeTodo(
            isTagged: true, owner: "지은", taggedByMember: member(7, "지은"),
            tags: [member(42, "나"), member(3, "민수")],
            assignees: [member(3, "민수")]
        )
        let saved = makeTodo(
            id: todo.id, isTagged: true, owner: "지은", taggedByMember: member(7, "지은"),
            tags: [member(42, "나"), member(3, "민수")],
            assignees: [member(7, "지은"), member(3, "민수")]
        )
        let repository = AssigneeRepository(board: board(todo), response: saved)
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()
        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)
        let editor = TodoAssigneeEditor()
        editor.begin(todo: todo)
        editor.toggle(7, model: model)

        let outcome = await editor.save(todo: todo, participants: participants, model: model)

        #expect(outcome == .saved)
        #expect(await repository.calls.map(\.ids) == [[7, 3]], "Author first, then tags in order")
        #expect(!editor.isEditing)
        #expect(!editor.isSaving)
        #expect(model.todos(for: .todo).first?.assignees == [member(7, "지은"), member(3, "민수")])
        #expect(haptics.event?.kind == .success)
        #expect(model.errorKey == nil)
    }

    /// 완료 with an unchanged selection leaves edit mode without a request or feedback.
    @Test
    func doneWithAnUnchangedSelectionLeavesWithoutARequest() async {
        let todo = makeTodo(isTagged: false, owner: "나", tags: [member(3, "민수")], assignees: [member(3, "민수")])
        let repository = AssigneeRepository(board: board(todo), response: todo)
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()
        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)
        let editor = TodoAssigneeEditor()
        editor.begin(todo: todo)
        editor.toggle(42, model: model)
        editor.toggle(42, model: model)
        let lastEvent = haptics.event

        let outcome = await editor.save(todo: todo, participants: participants, model: model)

        #expect(outcome == .unchanged)
        #expect(!editor.isEditing)
        #expect(await repository.calls.isEmpty)
        #expect(haptics.event == lastEvent)
    }

    /// A failed save stays in edit mode with the selection kept; the detail's alert shows the
    /// error and the view model gives `.error`.
    @Test
    func aFailedSaveKeepsEditModeAndTheSelection() async {
        let todo = makeTodo(isTagged: false, owner: "나", tags: [member(3, "민수")])
        let repository = AssigneeRepository(board: board(todo), response: nil)
        let haptics = DPHapticCenter()
        let model = TodoViewModel(repository: repository, hapticCenter: haptics)
        await model.load()
        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)
        let editor = TodoAssigneeEditor()
        editor.begin(todo: todo)
        editor.toggle(3, model: model)

        let outcome = await editor.save(todo: todo, participants: participants, model: model)

        #expect(outcome == .failed)
        #expect(await repository.calls.count == 1)
        #expect(editor.isEditing)
        #expect(!editor.isSaving)
        #expect(editor.selectedIDs == [3])
        #expect(model.errorKey == "todo.error.replaceAssignees")
        #expect(haptics.event?.kind == .error)
        #expect(model.todos(for: .todo).first?.assignees.isEmpty == true)
    }

    /// Q6: offline, 완료 fails with the offline error and keeps the selection.
    @Test
    func offlineDoneKeepsTheSelectionWithTheOfflineError() async {
        let todo = makeTodo(isTagged: false, owner: "나", tags: [member(3, "민수")])
        let repository = AssigneeRepository(board: board(todo), response: todo)
        let model = TodoViewModel(repository: repository, hapticCenter: DPHapticCenter())
        model.configureSession(accountID: 42, availability: .offline)
        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)
        let editor = TodoAssigneeEditor()
        editor.begin(todo: todo)
        editor.toggle(3, model: model)

        let outcome = await editor.save(todo: todo, participants: participants, model: model)

        #expect(outcome == .failed)
        #expect(editor.isEditing)
        #expect(editor.selectedIDs == [3])
        #expect(model.errorKey == "todo.error.offlineReadOnly")
        #expect(await repository.calls.isEmpty)
    }

    /// While a save is in flight, toggles, 취소 and a second 완료 do nothing.
    @Test
    func controlsAreLockedWhileSaving() async {
        let todo = makeTodo(isTagged: false, owner: "나", tags: [member(3, "민수")])
        let saved = makeTodo(id: todo.id, isTagged: false, owner: "나", tags: [member(3, "민수")], assignees: [member(3, "민수")])
        let repository = AssigneeRepository(board: board(todo), response: saved, isGated: true)
        let model = TodoViewModel(repository: repository, hapticCenter: DPHapticCenter())
        await model.load()
        let participants = TodoMemberTagAdapter.detailParticipants(of: todo, accountID: 42)
        let editor = TodoAssigneeEditor()
        editor.begin(todo: todo)
        editor.toggle(3, model: model)

        let save = Task { await editor.save(todo: todo, participants: participants, model: model) }
        while await repository.calls.isEmpty { await Task.yield() }
        #expect(editor.isSaving)

        editor.toggle(42, model: model)
        editor.cancel()
        #expect(await editor.save(todo: todo, participants: participants, model: model) == .ignored)
        #expect(editor.isEditing)
        #expect(editor.selectedIDs == [3])

        await repository.open()
        #expect(await save.value == .saved)
        #expect(await repository.calls.count == 1)
        #expect(!editor.isEditing)
    }

    /// R7/R9: the 담당자 row turns into the checklist in place. 변경 and + 담당자 지정 both enter
    /// it, 변경 and the collapsed 참여자 row are hidden while editing, and nothing is presented.
    @Test
    func theAssigneesRowEditsInPlace() throws {
        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        #expect(detail.contains("@StateObject private var assigneeEditor = TodoAssigneeEditor()"))
        #expect(detail.components(separatedBy: "Button(action: beginAssigneeEditing)").count == 3)
        #expect(!detail.contains(".sheet(isPresented: $showingAssigneePicker)"))
        #expect(detail.components(separatedBy: ".sheet(").count == 2, "Only the participants sheet")

        let tableStart = try #require(detail.range(of: "private var propertyTable: some View"))
        let rowStart = try #require(detail.range(of: "private func propertyRow<Value: View>("))
        let table = String(detail[tableStart.lowerBound..<rowStart.lowerBound])
        let editing = try #require(table.range(of: "if assigneeEditor.isEditing {"))
        let otherwise = try #require(table.range(of: "} else {", range: editing.upperBound..<table.endIndex))
        let editingBranch = String(table[editing.upperBound..<otherwise.lowerBound])
        let viewingBranch = String(table[otherwise.upperBound...])
        #expect(editingBranch.contains("TodoAssigneeEditorView("))
        #expect(!editingBranch.contains("participantsValue"))
        #expect(!editingBranch.contains("assigneesValue"))
        #expect(viewingBranch.contains("assigneesValue"))
        #expect(viewingBranch.contains("participantsValue"))

        let picker = try source(of: "Dutypark/Features/Todo/TodoAssigneePicker.swift")
        #expect(!picker.contains("TodoAssigneePickerSheet"))
        #expect(!picker.contains("todo.assigneePicker.title"))
        #expect(!picker.contains("todo.assigneePicker.hint"))
        #expect(!picker.contains("todo.assigneePicker.doneWithCount"))
    }

    /// Haptics: toggles tick `.selection` through the editor; 완료's outcome comes from the
    /// view model, and neither 취소 nor 완료 has a press feedback of its own.
    @Test
    func editorButtonsLeaveFeedbackToTheEditorAndViewModel() throws {
        #expect(TodoAssigneePickerFeedback.toggle(isEnabled: true) == .selection)
        #expect(TodoAssigneePickerFeedback.toggle(isEnabled: false) == nil)

        let picker = try source(of: "Dutypark/Features/Todo/TodoAssigneePicker.swift")
        let viewStart = try #require(picker.range(of: "struct TodoAssigneeEditorView: View"))
        let view = String(picker[viewStart.lowerBound...])
        #expect(!view.contains("DPOutlineButtonStyle"))
        #expect(!view.contains("DPPrimaryButtonStyle"))
        #expect(!view.contains("emitHaptic"))
        #expect(!view.contains("sensoryFeedback"))
        #expect(view.contains(#"todoLocalized("common.cancel")"#))
        #expect(view.contains(#"todoLocalized("common.done")"#))
        #expect(view.contains("TodoAssigneeEditor.selectedCountText(editor.selectedIDs.count)"))
        #expect(picker.contains(#""todo.assigneePicker.selectedCount""#))
        #expect(view.contains(".todoAuthorCrown("))
        #expect(view.contains("TodoParticipantAccessibility.label(for: participant, includesAssignment: false)"))
        #expect(!view.contains(#"todoLocalized("todo.detail.authorBadge")"#))
    }

    /// The count line reads the same as on web.
    @Test
    func selectedCountMatchesTheWebCopy() {
        let ko = Locale(identifier: "ko")
        let en = Locale(identifier: "en")
        #expect(TodoAssigneeEditor.selectedCountText(2, locale: ko) == "2명 선택")
        #expect(TodoAssigneeEditor.selectedCountText(2, locale: en) == "2 selected")
        #expect(TodoAssigneeEditor.selectedCountText(0, locale: en) == "0 selected")
        #expect(todoLocalized("common.done", locale: ko) == "완료")
        #expect(todoLocalized("common.done", locale: en) == "Done")
    }

    // MARK: Visual fixes

    /// D1: on the narrowest supported phone (iPhone 13 mini, a 343pt panel) the collapsed
    /// participants row keeps "Me and 4 others" and a three-syllable author with two others
    /// whole beside the widest label, in both languages.
    @Test(arguments: ["en", "ko"])
    func participantsSummaryFitsBesideItsLabelOnTheNarrowestPhone(language: String) throws {
        let locale = Locale(identifier: language)
        let labelFont = try #require(UIFont(name: DPFont.boldPostScriptName, size: 12))
        let summaryFont = try #require(UIFont(name: DPFont.lightPostScriptName, size: 14))
        let labelWidth = ["todo.field.status", "todo.detail.due", "todo.field.assignees", "todo.field.tags"]
            .map { Self.textWidth(todoLocalized($0, locale: locale), font: labelFont) }
            .max() ?? 0
        let chevron = try #require(UIImage(
            systemName: "chevron.right",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        ))

        let me = todoLocalized("todo.field.me", locale: locale)
        for (author, others) in [(me, 4), ("박루나", 2)] {
            let participants = [TodoParticipant(memberID: 1, name: author, isAuthor: true)]
                + (0..<others).map { TodoParticipant(memberID: MemberID(10 + $0), name: "친구\($0)") }
            let summary = TodoParticipantSummary.text(for: participants, locale: locale)
            let available = TodoDetailPropertyLayout.participantsSummaryWidth(
                panelWidth: 343,
                labelWidth: labelWidth,
                chevronWidth: chevron.size.width,
                avatarCount: participants.count
            )
            #expect(
                Self.textWidth(summary, font: summaryFont) <= available,
                "\(summary) needs \(Self.textWidth(summary, font: summaryFont))pt of \(available)pt"
            )
        }
    }

    /// D1: the row lays out with the measured budget, not ad-hoc spacing.
    @Test
    func participantsRowUsesThePropertyLayoutBudget() throws {
        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        let rowStart = try #require(detail.range(of: "private var participantsValue: some View"))
        let rowEnd = try #require(detail.range(of: "private func beginAssigneeEditing()"))
        let row = String(detail[rowStart.lowerBound..<rowEnd.lowerBound])
        #expect(row.contains("TodoDetailPropertyLayout.summaryLeadingSpacing"))
        #expect(row.contains("TodoDetailPropertyLayout.summaryTrailingSpacing"))
        #expect(!row.contains("Spacer(minLength: 0)"))
        #expect(detail.contains("horizontalSpacing: TodoDetailPropertyLayout.columnSpacing"))
        #expect(detail.contains(".padding(.horizontal, TodoDetailPropertyLayout.tableInset)"))

        let participants = try source(of: "Dutypark/Features/Todo/TodoParticipants.swift")
        let stackStart = try #require(participants.range(of: "struct TodoParticipantAvatarStack: View"))
        let stack = String(participants[stackStart.lowerBound...].prefix(1_800))
        #expect(stack.contains("HStack(spacing: -Self.overlap)"))
        #expect(stack.contains("size: Self.avatarSize"))
    }

    /// D3: the participants sheet fits its content: one measured detent when it fits under
    /// the cap, else the cap and `.large`. Before the first measurement, `.medium`.
    @Test
    func sheetsSizeToTheirContent() throws {
        #expect(TodoSheetSizing.detents(idealHeight: 0, maximumHeight: 600) == [.medium])
        #expect(TodoSheetSizing.detents(idealHeight: 420.4, maximumHeight: 600) == [.height(421)])
        #expect(TodoSheetSizing.detents(idealHeight: 900, maximumHeight: 600) == [.height(600), .large])

        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        #expect(!detail.contains(".presentationDetents([.medium, .large])"))
        #expect(detail.components(separatedBy: "maximumHeight: maximumPanelHeight").count == 2)

        let picker = try source(of: "Dutypark/Features/Todo/TodoAssigneePicker.swift")
        let participants = try source(of: "Dutypark/Features/Todo/TodoParticipants.swift")
        #expect(participants.contains(".todoSheetFitsContent(idealHeight:"))
        #expect(!picker.contains(".todoSheetFitsContent(idealHeight:"))
    }

    /// D4: Edit and Delete share one label layout, so their titles sit on the same line with
    /// the same weight whatever the icon's height.
    @Test
    func editAndDeleteShareOneLabelLayout() throws {
        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        let editStart = try #require(detail.range(of: "private struct TodoModalBorderedAction: View"))
        let deleteStart = try #require(detail.range(of: "private struct TodoModalDestructiveAction: View"))
        let leaveStart = try #require(detail.range(of: "private struct TodoModalLeaveAction: View"))
        let edit = String(detail[editStart.lowerBound..<deleteStart.lowerBound])
        let delete = String(detail[deleteStart.lowerBound..<leaveStart.lowerBound])
        for action in [edit, delete] {
            #expect(action.contains("TodoModalActionContent(title: title, systemImage: systemImage)"))
            #expect(!action.contains("Label(title, systemImage: systemImage)"))
            #expect(!action.contains(".font("))
        }

        let contentStart = try #require(detail.range(of: "private struct TodoModalActionContent: View"))
        let content = String(detail[contentStart.lowerBound...].prefix(900))
        #expect(content.contains(".frame(width: TodoModalActionContent.iconSize, height: TodoModalActionContent.iconSize)"))
    }

    /// D6: the neutral pill stands out on the picker's accent-tinted selected row as well as on
    /// plain rows, and the participants sheet right-aligns the pills as the board does.
    @Test
    func pillsStandOutAndSitAtTheRowEndInTheParticipantsSheet() throws {
        let participants = try source(of: "Dutypark/Features/Todo/TodoParticipants.swift")
        let pillStart = try #require(participants.range(of: "struct TodoParticipantPill: View"))
        let pillEnd = try #require(participants.range(of: "struct TodoParticipantAvatarStack: View"))
        let pill = String(participants[pillStart.lowerBound..<pillEnd.lowerBound])
        #expect(pill.contains("isAccent ? DPColor.accentSoft : DPColor.backgroundHover"))
        #expect(!pill.contains("backgroundTertiary"))

        let rowStart = try #require(participants.range(of: "private func row(_ participant: TodoParticipant) -> some View"))
        let row = String(participants[rowStart.lowerBound...])
        let spacer = try #require(row.range(of: "Spacer(minLength: DPSpacing.small)"))
        let firstPill = try #require(row.range(of: "TodoParticipantPill("))
        #expect(spacer.lowerBound < firstPill.lowerBound)
    }

    // MARK: Author crown

    /// The author is marked by a crown on their avatar, not a text pill, in the participants
    /// sheet, the collapsed avatar stack and the in-place assignee checklist.
    @Test
    func theAuthorWearsACrownInsteadOfAPill() throws {
        let participants = try source(of: "Dutypark/Features/Todo/TodoParticipants.swift")
        let picker = try source(of: "Dutypark/Features/Todo/TodoAssigneePicker.swift")
        for file in [participants, picker] {
            #expect(!file.contains(#"TodoParticipantPill(title: todoLocalized("todo.detail.authorBadge"))"#))
        }

        let rowStart = try #require(participants.range(of: "private func row(_ participant: TodoParticipant) -> some View"))
        let row = String(participants[rowStart.lowerBound...])
        #expect(row.contains(".todoAuthorCrown(participant.isAuthor, avatarSize: Self.avatarSize)"))
        #expect(row.contains(#"TodoParticipantPill(title: todoLocalized("todo.detail.assignedBadge"), isAccent: true)"#))
        #expect(row.contains("TodoParticipantAccessibility.label(for: participant)"))

        let stackStart = try #require(participants.range(of: "struct TodoParticipantAvatarStack: View"))
        let stack = String(participants[stackStart.lowerBound...].prefix(2_400))
        #expect(stack.contains("TodoAuthorCrownBadge(avatarSize: Self.avatarSize, ringColor: ringColor)"))

        let badgeStart = try #require(participants.range(of: "struct TodoAuthorCrownBadge: View"))
        let badge = String(participants[badgeStart.lowerBound...].prefix(1_600))
        #expect(badge.contains(#"Image(systemName: "crown.fill")"#))
        #expect(badge.contains("DPColor.warning"))
        #expect(badge.contains(".accessibilityHidden(true)"))
    }

    /// The avatars grew with the crown: larger in the sheet and the checklist, and modestly in
    /// the collapsed row, whose summary still fits (see the narrowest-phone test).
    @Test
    func participantAvatarsAreLargerThanBefore() {
        #expect(TodoParticipantsSheet.avatarSize == 40)
        #expect(TodoAssigneeEditorView.avatarSize == 32)
        #expect(TodoParticipantAvatarStack.avatarSize == 24)
        #expect(TodoParticipantAvatarStack.width(count: 5) == CGFloat(4 * 24 - 3 * 10))
    }

    /// The crown scales with its avatar and sits centred on the avatar's top-right edge (45°).
    @Test(arguments: [24.0, 32.0, 40.0] as [CGFloat])
    func crownScalesWithItsAvatarAndSitsOnTheTopRightEdge(avatarSize: CGFloat) {
        let diameter = TodoAuthorCrownBadge.diameter(avatarSize: avatarSize)
        #expect(diameter >= 12)
        #expect(diameter <= avatarSize / 2)
        let offset = TodoAuthorCrownBadge.offset(avatarSize: avatarSize)
        let centre = CGPoint(x: offset.width + diameter / 2, y: offset.height + diameter / 2)
        let radius = avatarSize / 2
        let angle = atan2(radius - centre.y, centre.x - radius)
        #expect(abs(angle - .pi / 4) < 0.001)
        #expect(abs(hypot(centre.x - radius, centre.y - radius) - radius) < 0.001)
        #expect(TodoAuthorCrownBadge.diameter(avatarSize: 40) > TodoAuthorCrownBadge.diameter(avatarSize: 24))
    }

    /// VoiceOver still hears who wrote the to-do: the crown is decorative, so the row names it.
    @Test(arguments: ["ko", "en"])
    func participantRowsAnnounceTheAuthorInWords(language: String) {
        let locale = Locale(identifier: language)
        let author = todoLocalized("todo.detail.authorBadge", locale: locale)
        let assigned = todoLocalized("todo.detail.assignedBadge", locale: locale)
        let authorAndAssignee = TodoParticipant(memberID: 7, name: "박태호", isAuthor: true, isAssigned: true)
        let assignee = TodoParticipant(memberID: 3, name: "이동현", isAssigned: true)
        let other = TodoParticipant(memberID: 4, name: "김하나")

        #expect(TodoParticipantAccessibility.label(for: authorAndAssignee, locale: locale) == "박태호, \(author), \(assigned)")
        #expect(TodoParticipantAccessibility.label(for: assignee, locale: locale) == "이동현, \(assigned)")
        #expect(TodoParticipantAccessibility.label(for: other, locale: locale) == "김하나")
        // The checklist's checkbox already says who is assigned.
        #expect(
            TodoParticipantAccessibility.label(for: authorAndAssignee, includesAssignment: false, locale: locale)
                == "박태호, \(author)"
        )
    }

    nonisolated private static func textWidth(_ text: String, font: UIFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    // MARK: Helpers

    nonisolated private static func requestBody(_ request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }

    private func source(of relativePath: String) throws -> String {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: projectRoot.appending(path: relativePath), encoding: .utf8)
    }

    private func board(_ todo: TodoDTO) -> TodoBoardDTO {
        TodoBoardDTO(
            todo: [todo],
            inProgress: [],
            done: [],
            counts: TodoCountsDTO(todo: 1, inProgress: 0, done: 0, total: 1)
        )
    }

    private func makeTodo(
        id: String = UUID().uuidString,
        isTagged: Bool,
        owner: String,
        taggedByMember: MemberPreviewDTO? = nil,
        tags: [MemberPreviewDTO] = [],
        assignees: [MemberPreviewDTO] = []
    ) -> TodoDTO {
        TodoDTO(
            id: id,
            title: "장보기",
            content: "",
            position: 0,
            status: .todo,
            createdDate: LocalDateTimeValue(rawValue: "2026-11-28T15:12:00"),
            completedDate: nil,
            dueDate: nil,
            isOverdue: false,
            isTagged: isTagged,
            owner: owner,
            taggedByMember: taggedByMember,
            tags: tags,
            hasAttachments: false,
            assignees: assignees,
            isAssignedToMe: false
        )
    }

    private func member(_ id: MemberID?, _ name: String, hasProfilePhoto: Bool = false) -> MemberPreviewDTO {
        MemberPreviewDTO(
            id: id,
            name: name,
            teamId: nil,
            team: nil,
            hasProfilePhoto: hasProfilePhoto,
            profilePhotoVersion: hasProfilePhoto ? 4 : 0
        )
    }
}

/// Records `replaceAssignees` calls; a `nil` response fails the save. A gated repository
/// holds each save until `open()`.
private actor AssigneeRepository: TodoRepository {
    let board: TodoBoardDTO
    let response: TodoDTO?
    private(set) var calls: [(id: TodoID, ids: [MemberID])] = []
    private var isGated: Bool
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(board: TodoBoardDTO, response: TodoDTO?, isGated: Bool = false) {
        self.board = board
        self.response = response
        self.isGated = isGated
    }

    func open() {
        isGated = false
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }

    func replaceAssignees(id: TodoID, assigneeIDs: [MemberID]) async throws -> TodoDTO {
        calls.append((id, assigneeIDs))
        if isGated {
            await withCheckedContinuation { waiters.append($0) }
        }
        guard let response else { throw APIError.transport }
        return response
    }

    func fetchBoard() async throws -> TodoBoardDTO { board }
    func fetchFriends() async throws -> [FriendDTO] { [] }
    func fetchAttachments(todoID: TodoID) async throws -> [AttachmentDTO] { [] }
    func create(_ request: TodoRequest) async throws -> TodoDTO { throw APIError.transport }
    func update(id: TodoID, request: TodoRequest) async throws -> TodoDTO { throw APIError.transport }
    func delete(id: TodoID) async throws { throw APIError.transport }
    func complete(id: TodoID) async throws -> TodoDTO { throw APIError.transport }
    func reopen(id: TodoID) async throws -> TodoDTO { throw APIError.transport }
    func changeStatus(id: TodoID, request: TodoStatusChangeRequest) async throws -> TodoDTO { throw APIError.transport }
    func updatePositions(_ request: TodoPositionUpdateRequest) async throws { throw APIError.transport }
    func leaveTag(id: TodoID) async throws { throw APIError.transport }
    func clearCompleted(todoIDs: [TodoID]) async throws -> TodoCompletedCleanupResponse { throw APIError.transport }
}

private final class AssigneeRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URLRequest] = []
    private var bodyStorage: [Data?] = []

    func record(_ request: URLRequest, body: Data?) {
        lock.lock()
        storage.append(request)
        bodyStorage.append(body)
        lock.unlock()
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var bodies: [Data?] {
        lock.lock()
        defer { lock.unlock() }
        return bodyStorage
    }
}

private final class AssigneeURLProtocolStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            guard let handler = Self.handler else { throw APIError.invalidResponse }
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
