import Foundation
import Testing
@testable import Dutypark

struct TodoMemberTagTests {
    @Test
    func aSharedTodoTagsWhoeverTaggedYouIntoIt() {
        let tagger = MemberPreviewDTO(
            id: 7,
            name: "박태호",
            teamId: nil,
            team: nil,
            hasProfilePhoto: true,
            profilePhotoVersion: 3
        )
        let items = TodoMemberTagAdapter.items(of: makeTodo(
            isTagged: true,
            owner: "박태호",
            taggedByMember: tagger
        ))

        #expect(items == [
            DPMemberTagItem(memberID: 7, name: "박태호", hasProfilePhoto: true, profilePhotoVersion: 3)
        ])
    }

    // The owner's name is all an older shared to-do remembers, so the tag keeps the
    // name and goes without a face rather than disappearing.
    @Test
    func aSharedTodoWithoutAMemberFallsBackToTheOwnersName() {
        let items = TodoMemberTagAdapter.items(of: makeTodo(
            isTagged: true,
            owner: "박태호",
            taggedByMember: nil
        ))

        #expect(items == [DPMemberTagItem(memberID: nil, name: "박태호")])
        #expect(items.first?.hasProfilePhoto == false)
    }

    @Test
    func yourOwnTodoTagsEveryFriendYouTaggedInOrder() {
        let items = TodoMemberTagAdapter.items(of: makeTodo(
            isTagged: false,
            owner: "나",
            tags: [
                MemberPreviewDTO(
                    id: 1,
                    name: "김하나",
                    teamId: nil,
                    team: nil,
                    hasProfilePhoto: true,
                    profilePhotoVersion: 2
                ),
                MemberPreviewDTO(
                    id: 2,
                    name: "이두리",
                    teamId: nil,
                    team: "안전팀",
                    hasProfilePhoto: false,
                    profilePhotoVersion: 0
                ),
            ]
        ))

        #expect(items == [
            DPMemberTagItem(memberID: 1, name: "김하나", hasProfilePhoto: true, profilePhotoVersion: 2),
            DPMemberTagItem(memberID: 2, name: "이두리"),
        ])
    }

    @Test
    func anUntaggedTodoNamesNobody() {
        #expect(TodoMemberTagAdapter.items(of: makeTodo(isTagged: false, owner: "나")).isEmpty)
    }

    /// A card keeps its tag chips: assigned friends, who leave the tags when assigned,
    /// lead the list and stand out; the rest stay plain. The account's own assignment is
    /// left to the detail.
    @Test
    func cardChipsLeadWithHighlightedAssigneesThenTags() {
        let role = todoLocalized("todo.field.assignees")
        let todo = makeTodo(
            isTagged: false,
            owner: "나",
            tags: [member(6, "박재현"), member(5, "이동현")],
            assignees: [member(42, "나"), member(5, "이동현", hasProfilePhoto: true), member(nil, "이름만")]
        )

        let items = TodoMemberTagAdapter.cardItems(of: todo, accountID: 42)
        #expect(items == [
            DPMemberTagItem(memberID: 5, name: "이동현", hasProfilePhoto: true, profilePhotoVersion: 4, highlightRole: role),
            DPMemberTagItem(memberID: 6, name: "박재현"),
        ])
        #expect(DPMemberTagPresentation.accessibilityLabel(for: items[0]) == "이동현, \(role)")
        #expect(DPMemberTagPresentation.accessibilityLabel(for: items[1]) == "박재현")

        let unassigned = makeTodo(isTagged: false, owner: "나", tags: [member(6, "박재현")])
        #expect(TodoMemberTagAdapter.cardItems(of: unassigned, accountID: 42) == TodoMemberTagAdapter.items(of: unassigned))
        let onlyMe = makeTodo(isTagged: false, owner: "나", assignees: [member(42, "나")])
        #expect(TodoMemberTagAdapter.cardItems(of: onlyMe, accountID: 42).isEmpty)
    }

    /// A to-do shared with you keeps its owner's chip, which stands out once the owner is assigned.
    @Test
    func cardOwnerChipStandsOutWhenTheOwnerIsAssigned() {
        let role = todoLocalized("todo.field.assignees")
        let owner = member(7, "박태호")
        let assigned = makeTodo(
            isTagged: true, owner: "박태호", taggedByMember: owner,
            tags: [member(42, "나")], assignees: [owner, member(42, "나")]
        )
        #expect(TodoMemberTagAdapter.cardItems(of: assigned, accountID: 42) == [
            DPMemberTagItem(memberID: 7, name: "박태호", highlightRole: role)
        ])

        let notAssigned = makeTodo(
            isTagged: true, owner: "박태호", taggedByMember: owner,
            tags: [member(42, "나")], assignees: [member(42, "나")]
        )
        #expect(TodoMemberTagAdapter.cardItems(of: notAssigned, accountID: 42) == [DPMemberTagItem(memberID: 7, name: "박태호")])
    }

    /// The card has no assignee row or label of its own: its chips carry the assignees.
    @Test
    func cardDrawsItsChipsWithoutAnAssigneeRow() throws {
        let source = try source(of: "Dutypark/Features/Todo/TodoView.swift")
        let cardStart = try #require(source.range(of: "private struct TodoCard: View"))
        let cardEnd = try #require(
            source.range(of: "private struct TodoCardGestureModifier", range: cardStart.upperBound..<source.endIndex)
        )
        let card = String(source[cardStart.lowerBound..<cardEnd.lowerBound])
        #expect(card.contains("TodoMemberTagAdapter.cardItems(of: todo, accountID: accountID)"))
        #expect(card.contains("DPMemberTagChips(items: tags, size: .compact, limit: 2)"))
        #expect(!source.contains("TodoCardAssigneeRow"))
        #expect(!source.contains("todo.field.assigneeShort"))
    }

    /// The detail lists everyone already on the to-do: its owner, then each tagged member.
    @Test
    func detailParticipantsListOwnerThenTags() {
        let owned = makeTodo(
            isTagged: false,
            owner: "나",
            tags: [member(1, "김하나"), member(nil, "이름만"), member(2, "이두리")]
        )
        #expect(TodoAssigneeCandidates.participants(of: owned, accountID: 42).map(\.id) == [42, 1, 2])
        #expect(TodoAssigneeCandidates.participants(of: owned, accountID: nil).map(\.id) == [1, 2])

        let shared = makeTodo(
            isTagged: true,
            owner: "박태호",
            taggedByMember: member(7, "박태호", hasProfilePhoto: true),
            tags: [member(42, "나"), member(3, "최셋")]
        )
        let participants = TodoAssigneeCandidates.participants(of: shared, accountID: 42)
        #expect(participants.map(\.id) == [7, 42, 3])
        #expect(participants.first == TodoAssigneeCandidate(id: 7, name: "박태호", hasProfilePhoto: true, profilePhotoVersion: 4))

        let ownerless = makeTodo(isTagged: true, owner: "박태호", taggedByMember: nil, tags: [member(42, "나")])
        #expect(TodoAssigneeCandidates.participants(of: ownerless, accountID: 42).map(\.id) == [42])
    }

    /// The form offers the account first, then friends in friend order, then assignees
    /// who are no longer friends so saving keeps them.
    @Test
    func formCandidatesListAccountFriendsThenFormerFriends() {
        let friends = [
            FriendDTO(id: 3, name: "다", teamId: nil, team: nil, hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: 2),
            FriendDTO(id: 2, name: "나나", teamId: nil, team: nil, hasProfilePhoto: true, profilePhotoVersion: 5, isFamily: false, displayOrder: 1),
        ]
        let candidates = TodoAssigneeCandidates.form(
            accountID: 42,
            friends: friends,
            preservedAssignees: [member(2, "나나"), member(42, "나"), member(9, "옛친구"), member(nil, "이름만")]
        )

        #expect(candidates.map(\.id) == [42, 2, 3, 9])
        #expect(candidates[1] == TodoAssigneeCandidate(id: 2, name: "나나", hasProfilePhoto: true, profilePhotoVersion: 5))
        #expect(TodoAssigneeCandidates.form(accountID: nil, friends: friends, preservedAssignees: []).map(\.id) == [2, 3])
    }

    /// The account's own pill wears the account's photo, as its card chip does: the
    /// account's profile first, then the to-do's own record of the account, and when
    /// neither is known the avatar still asks for a photo rather than assuming none.
    @Test
    func accountCandidateCarriesTheAccountsPhoto() {
        let photo = DPAccountProfilePhoto(hasProfilePhoto: true, profilePhotoVersion: 7)
        let me = TodoAssigneeCandidate(id: 42, name: "", hasProfilePhoto: true, profilePhotoVersion: 7)
        let meFromRecord = TodoAssigneeCandidate(id: 42, name: "", hasProfilePhoto: true, profilePhotoVersion: 4)
        let unknown = TodoAssigneeCandidate(id: 42, name: "", hasProfilePhoto: nil)

        #expect(TodoAssigneeCandidates.form(accountID: 42, accountPhoto: photo, friends: [], preservedAssignees: []).first == me)
        #expect(TodoAssigneeCandidates.form(
            accountID: 42, friends: [], preservedAssignees: [member(42, "나", hasProfilePhoto: true)]
        ).first == meFromRecord)
        #expect(TodoAssigneeCandidates.form(accountID: 42, friends: [], preservedAssignees: []).first == unknown)
        #expect(TodoAssigneeCandidates.form(
            accountID: 42,
            accountPhoto: DPAccountProfilePhoto(hasProfilePhoto: false, profilePhotoVersion: 9),
            friends: [],
            preservedAssignees: [member(42, "나", hasProfilePhoto: true)]
        ).first == TodoAssigneeCandidate(id: 42, name: "", hasProfilePhoto: false, profilePhotoVersion: 9))

        let owned = makeTodo(isTagged: false, owner: "나", tags: [member(1, "김하나")])
        #expect(TodoAssigneeCandidates.participants(of: owned, accountID: 42, accountPhoto: photo).first == me)
        #expect(TodoAssigneeCandidates.participants(of: owned, accountID: 42).first == unknown)
        let assignedToMe = makeTodo(isTagged: false, owner: "나", assignees: [member(42, "나", hasProfilePhoto: true)])
        #expect(TodoAssigneeCandidates.participants(of: assignedToMe, accountID: 42).first == meFromRecord)
    }

    /// Assigning a tagged friend also drops their tag; the visible tag selector reports
    /// that change, so the picker stays silent and the toggle produces one event.
    @Test
    func formAssigneeFeedbackFiresOncePerToggle() {
        func state(_ assignees: Set<MemberID>, _ tags: Set<MemberID>, selector: Bool = true) -> TodoAssigneeFeedbackState {
            TodoAssigneeFeedbackState(assigneeIDs: assignees, taggedFriendIDs: tags, showsTagSelector: selector)
        }

        #expect(TodoAssigneeFeedback.feedback(isEnabled: true, previous: state([], [1]), current: state([2], [1])) == .selection)
        #expect(TodoAssigneeFeedback.feedback(isEnabled: true, previous: state([2], [1]), current: state([], [1])) == DPButtonFeedback.routineImpact)
        #expect(TodoAssigneeFeedback.feedback(isEnabled: true, previous: state([], [1]), current: state([1], [])) == nil)
        #expect(TodoAssigneeFeedback.feedback(isEnabled: true, previous: state([], [1]), current: state([1], [], selector: false)) == .selection)
        #expect(TodoAssigneeFeedback.feedback(isEnabled: false, previous: state([], []), current: state([2], [])) == nil)
        #expect(TodoAssigneeFeedback.feedback(isEnabled: true, previous: state([2], [1]), current: state([2], [])) == nil)
    }

    @Test
    func theMoreControlIsTranslatedInBothLanguages() {
        #expect(todoLocalized("todo.action.more", locale: Locale(identifier: "ko")) == "더보기")
        #expect(todoLocalized("todo.action.more", locale: Locale(identifier: "en")) == "More")
    }

    @Test
    func taggedTodoExposesStatusAndUntagActionsInTheFooter() throws {
        let source = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")

        let footerStart = try #require(source.range(of: "private var footer: some View"))
        let footerEnd = try #require(
            source.range(
                of: "private struct TodoModalBorderedAction",
                range: footerStart.upperBound..<source.endIndex
            )
        )
        let footer = String(source[footerStart.lowerBound..<footerEnd.lowerBound])

        #expect(footer.contains("statusAction"))
        #expect(footer.contains("if currentTodo.isTagged"))
        #expect(footer.contains(#"title: todoLocalized("todo.action.leaveTag")"#))
        #expect(footer.contains("reportMenu"))

        let menuStart = try #require(source.range(of: "private var reportMenu: some View"))
        let menu = String(source[menuStart.lowerBound..<source.endIndex])
        #expect(menu.contains("Text(todoLocalized(\"todo.action.report\"))"))
        #expect(menu.contains("DPReportBeaconIcon()"))
        #expect(!menu.contains(#"Label(todoLocalized("todo.action.leaveTag")"#))
        #expect(source.contains("ReportSheet("))
        #expect(!source.contains("private var overflowMenu: some View"))
        #expect(source.contains(#"Image(systemName: "ellipsis")"#))
    }

    /// Edit and Delete are one pair: the same outline, size and weight as the D-Day detail's,
    /// with only Delete in red. Both styles emit their own press feedback, so the actions add
    /// none. The overflow control beside "Remove my tag" wears the same outline.
    @Test
    func detailFooterActionsShareTheOutlineTreatment() throws {
        let source = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        let actionsStart = try #require(source.range(of: "private var secondaryActions: some View"))
        let menuStart = try #require(source.range(of: "private var reportMenu: some View"))
        let labelStart = try #require(source.range(of: "private struct TodoModalFooterActionLabel: View"))
        let editStart = try #require(source.range(of: "private struct TodoModalBorderedAction: View"))
        let destructiveStart = try #require(source.range(of: "private struct TodoModalDestructiveAction: View"))
        let actions = String(source[actionsStart.lowerBound..<menuStart.lowerBound])
        let menu = String(source[menuStart.lowerBound..<labelStart.lowerBound])
        let label = String(source[labelStart.lowerBound..<editStart.lowerBound])
        let edit = String(source[editStart.lowerBound..<destructiveStart.lowerBound])

        #expect(edit.contains(".buttonStyle(DPOutlineButtonStyle())"))
        #expect(!edit.contains(".buttonStyle(.plain)"))
        #expect(edit.contains(".lineLimit(1)"))
        #expect(edit.contains(".minimumScaleFactor(0.8)"))
        #expect(!actions.contains("color: DPColor.accent"), "Edit is neutral, not blue")
        #expect(!actions.contains("model.emitHaptic("), "The outline styles own the press feedback")
        #expect(label.contains(".font(DPTypography.bodyMedium)"), "The status action matches its neighbours' size")
        #expect(menu.contains(".stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)"))
        #expect(menu.contains("RoundedRectangle(cornerRadius: DPRadius.standard)"))
    }

    private func source(of relativePath: String) throws -> String {
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: projectRoot.appending(path: relativePath), encoding: .utf8)
    }

    private func makeTodo(
        isTagged: Bool,
        owner: String,
        taggedByMember: MemberPreviewDTO? = nil,
        tags: [MemberPreviewDTO] = [],
        assignees: [MemberPreviewDTO] = []
    ) -> TodoDTO {
        TodoDTO(
            id: UUID().uuidString,
            title: "장보기",
            content: "",
            position: 0,
            status: .todo,
            createdDate: LocalDateTimeValue(rawValue: "2026-08-20T10:00:00"),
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
