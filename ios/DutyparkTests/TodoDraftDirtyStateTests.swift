import Foundation
import Testing
@testable import Dutypark

@MainActor
@Suite
struct TodoDraftDirtyStateTests {
    @Test
    func inactiveDueDateDifferenceDoesNotMakeDraftDirty() {
        let initial = TodoDraft(status: .inProgress)
        var draft = initial
        draft.dueDate = initial.dueDate.addingTimeInterval(86_400)

        #expect(!isDirty(initial: initial, draft: draft))
    }

    @Test
    func activeDueDateDifferenceMakesDraftDirty() {
        var initial = TodoDraft(status: .inProgress)
        initial.hasDueDate = true
        var draft = initial
        draft.dueDate = initial.dueDate.addingTimeInterval(86_400)

        #expect(isDirty(initial: initial, draft: draft))
    }

    /// The date field speaks calendar days. Picking the day the draft already holds closes the
    /// calendar but must not move the stored instant, or an untouched form would read as dirty.
    @Test
    func pickingTheSameDueDayLeavesTheDraftUnchanged() {
        var initial = TodoDraft(status: .inProgress)
        initial.hasDueDate = true
        var draft = initial

        draft.dueDay = initial.dueDay

        #expect(draft == initial)
        #expect(!isDirty(initial: initial, draft: draft))
    }

    @Test
    func pickingADueDayIsWhatTheRequestSends() {
        var draft = TodoDraft(status: .inProgress)
        draft.hasDueDate = true

        draft.dueDay = DateOnly(rawValue: "2026-08-24")

        #expect(draft.dueDay == DateOnly(rawValue: "2026-08-24"))
        #expect(draft.request().dueDate == DateOnly(rawValue: "2026-08-24"))
    }

    @Test
    func editableFieldDifferencesMakeDraftDirty() {
        let initial = TodoDraft(status: .inProgress)

        var title = initial
        title.title = "Changed"
        #expect(isDirty(initial: initial, draft: title))

        var content = initial
        content.content = "Changed"
        #expect(isDirty(initial: initial, draft: content))

        var status = initial
        status.status = .done
        #expect(isDirty(initial: initial, draft: status))

        var tags = initial
        tags.taggedFriendIDs = [42]
        #expect(isDirty(initial: initial, draft: tags))
    }

    @Test
    func assigneeChangesMakeDraftDirty() {
        let initial = TodoDraft(status: .inProgress)
        var draft = initial
        draft.assigneeIDs = [42]

        #expect(isDirty(initial: initial, draft: draft))

        draft.assigneeIDs = []
        #expect(!isDirty(initial: initial, draft: draft))
    }

    /// Friends are tagged first and assigned from the tags, so an assigned friend stays
    /// among the draft's tags.
    @Test
    func draftFromTodoKeepsAssigneesAmongTags() {
        let todo = makeTodo(
            tags: [member(1), member(2), member(3)],
            assignees: [member(42), member(2)]
        )

        let draft = TodoDraft(todo: todo)

        #expect(draft.assigneeIDs == [42, 2])
        #expect(draft.taggedFriendIDs == [1, 2, 3])
    }

    @Test
    func untaggingDropsTheAssignmentAndUnassigningKeepsTheTag() {
        var draft = TodoDraft()
        draft.taggedFriendIDs = [1, 2, 3]
        draft.assigneeIDs = [42, 2, 3]

        draft.taggedFriendIDs.remove(2)
        #expect(draft.assigneeIDs == [42, 3])

        draft.assigneeIDs.remove(3)
        #expect(draft.taggedFriendIDs == [1, 3])
    }

    @Test
    func requestSendsEveryTagAndTheAssignees() {
        var draft = TodoDraft()
        draft.title = "Shared"
        draft.taggedFriendIDs = [3, 2, 1]
        draft.assigneeIDs = [42, 2]

        let request = draft.request()

        #expect(request.tagFriendIds == [1, 2, 3])
        #expect(request.assigneeIds == [2, 42])
    }

    private func member(_ id: MemberID) -> MemberPreviewDTO {
        MemberPreviewDTO(id: id, name: "Member \(id)", teamId: nil, team: nil, hasProfilePhoto: false, profilePhotoVersion: 0)
    }

    private func makeTodo(tags: [MemberPreviewDTO], assignees: [MemberPreviewDTO]) -> TodoDTO {
        TodoDTO(
            id: UUID().uuidString,
            title: "Shared",
            content: "",
            position: 0,
            status: .todo,
            createdDate: LocalDateTimeValue(rawValue: "2026-11-29T10:00:00"),
            completedDate: nil,
            dueDate: nil,
            isOverdue: false,
            isTagged: false,
            owner: "Me",
            taggedByMember: nil,
            tags: tags,
            hasAttachments: false,
            assignees: assignees,
            isAssignedToMe: true
        )
    }

    private func isDirty(initial: TodoDraft, draft: TodoDraft) -> Bool {
        TodoFormDismissalPolicy.isDirty(
            initialDraft: initial,
            draft: draft,
            initialAttachmentIDs: [],
            attachmentIDs: [],
            hasAttachmentSession: false
        )
    }
}
