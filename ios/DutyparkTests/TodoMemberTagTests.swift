import Foundation
import SwiftUI
import Testing
import UIKit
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

    /// A card keeps its tag chips: assigned friends lead the list, once each, and stand
    /// out; the rest stay plain. The account's own assignment is
    /// left to the detail.
    @Test
    func cardChipsLeadWithHighlightedAssigneesThenTags() {
        let role = todoLocalized("todo.field.assignee")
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
        #expect(DPMemberTagPresentation.accessibilityLabel(for: items[0])
            == AppLocalization.format("todo.chip.accessibilityLabel", table: "Todo", arguments: ["이동현", role]))
        #expect(DPMemberTagPresentation.accessibilityLabel(for: items[1]) == "박재현")

        let unassigned = makeTodo(isTagged: false, owner: "나", tags: [member(6, "박재현")])
        #expect(TodoMemberTagAdapter.cardItems(of: unassigned, accountID: 42) == TodoMemberTagAdapter.items(of: unassigned))
        let onlyMe = makeTodo(isTagged: false, owner: "나", assignees: [member(42, "나")])
        #expect(TodoMemberTagAdapter.cardItems(of: onlyMe, accountID: 42).isEmpty)
    }

    /// A to-do shared with you leads with its author, who stands out once assigned, then
    /// names everyone else tagged, with the assignees badged. The account's own chip is
    /// left to the detail.
    @Test
    func cardOnASharedTodoLeadsWithTheAuthorThenTheOtherTaggedPeople() {
        let role = todoLocalized("todo.field.assignee")
        let owner = member(7, "박태호")
        let assigned = makeTodo(
            isTagged: true, owner: "박태호", taggedByMember: owner,
            tags: [member(42, "나"), member(3, "이동현")], assignees: [owner, member(42, "나")]
        )
        #expect(TodoMemberTagAdapter.cardItems(of: assigned, accountID: 42) == [
            DPMemberTagItem(memberID: 7, name: "박태호", isAuthor: true, highlightRole: role),
            DPMemberTagItem(memberID: 3, name: "이동현"),
        ])

        let friendAssigned = makeTodo(
            isTagged: true, owner: "박태호", taggedByMember: owner,
            tags: [member(6, "박재현"), member(42, "나"), member(3, "이동현")], assignees: [member(3, "이동현")]
        )
        #expect(TodoMemberTagAdapter.cardItems(of: friendAssigned, accountID: 42) == [
            DPMemberTagItem(memberID: 7, name: "박태호", isAuthor: true),
            DPMemberTagItem(memberID: 3, name: "이동현", highlightRole: role),
            DPMemberTagItem(memberID: 6, name: "박재현"),
        ])

        let nameOnly = makeTodo(isTagged: true, owner: "박태호", tags: [member(42, "나")])
        #expect(TodoMemberTagAdapter.cardItems(of: nameOnly, accountID: 42) == [
            DPMemberTagItem(memberID: nil, name: "박태호", isAuthor: true)
        ])
    }

    /// The detail's author row is a plain chip: the row titles name the roles, so an
    /// assigned author goes without the badge.
    @Test
    func detailAuthorRowShowsTheAuthorUnbadged() throws {
        let owner = member(7, "박태호")
        let assigned = makeTodo(
            isTagged: true, owner: "박태호", taggedByMember: owner,
            tags: [member(42, "나")], assignees: [owner]
        )
        #expect(TodoMemberTagAdapter.detailAuthorItems(of: assigned) == [DPMemberTagItem(memberID: 7, name: "박태호")])
        let notAssigned = makeTodo(
            isTagged: true, owner: "박태호", taggedByMember: owner,
            tags: [member(42, "나")], assignees: [member(42, "나")]
        )
        #expect(TodoMemberTagAdapter.detailAuthorItems(of: notAssigned) == [DPMemberTagItem(memberID: 7, name: "박태호")])
        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        #expect(detail.contains("TodoMemberTagAdapter.detailAuthorItems(of: currentTodo)"))
    }

    /// The detail's tag row keeps every tagged member, assignees included, as plain chips:
    /// the assignee row already names them, so nobody is badged here.
    @Test
    func detailTagRowKeepsAssigneesUnbadged() throws {
        let todo = makeTodo(
            isTagged: true, owner: "박태호", taggedByMember: member(7, "박태호"),
            tags: [member(42, "나"), member(3, "이동현"), member(6, "박재현")],
            assignees: [member(7, "박태호"), member(3, "이동현")]
        )
        #expect(TodoMemberTagAdapter.detailTagItems(of: todo) == [
            DPMemberTagItem(memberID: 42, name: "나"),
            DPMemberTagItem(memberID: 3, name: "이동현"),
            DPMemberTagItem(memberID: 6, name: "박재현"),
        ])
        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        #expect(detail.contains("TodoMemberTagAdapter.detailTagItems(of: currentTodo)"))
    }

    /// Every people row in the detail draws the same neutral chip: no badge, no author
    /// outline, the same size, whatever role the row names.
    @Test
    func detailPeopleRowsDrawTheSamePlainChip() {
        let owner = member(7, "박태호")
        let todo = makeTodo(
            isTagged: true, owner: "박태호", taggedByMember: owner,
            tags: [member(42, "나"), member(3, "이동현")],
            assignees: [owner, member(42, "나"), member(3, "이동현")]
        )
        let rows = TodoMemberTagAdapter.detailAuthorItems(of: todo)
            + TodoMemberTagAdapter.detailAssigneeItems(of: todo, accountID: 42)
            + TodoMemberTagAdapter.detailTagItems(of: todo)
        #expect(rows.count == 6)
        #expect(rows.allSatisfy { $0.highlightRole == nil && !$0.isAuthor })
        // The card on the same to-do still badges its assignees.
        #expect(TodoMemberTagAdapter.cardItems(of: todo, accountID: 42).allSatisfy { $0.highlightRole != nil })
    }

    /// An assignee is one person, so the chip speaks the singular role after the name, in the
    /// catalog's "{name}, {role}" format rather than a hard-coded separator.
    @Test
    func assigneeChipSpeaksTheSingularRoleAfterTheName() {
        let ko = Locale(identifier: "ko")
        let en = Locale(identifier: "en")
        #expect(todoLocalized("todo.field.assignee", locale: ko) == "담당자")
        #expect(todoLocalized("todo.field.assignee", locale: en) == "Assignee")
        let item = DPMemberTagItem(memberID: 5, name: "이동현", highlightRole: "Assignee")
        #expect(DPMemberTagPresentation.accessibilityLabel(for: item, locale: en) == "이동현, Assignee")
        let author = DPMemberTagItem(memberID: 5, name: "이동현", isAuthor: true, highlightRole: "담당자")
        #expect(DPMemberTagPresentation.accessibilityLabel(for: author, locale: ko) == "이동현, 작성자, 담당자")
    }

    /// The badge matches the web's: a 14pt accent circle 5pt above and 1pt past the chip's
    /// top-right corner, ringed 2pt in the card colour, with an 8pt bold check.
    @Test
    func assigneeBadgeMatchesTheWebGeometry() {
        #expect(DPMemberTagBadge.diameter == 14)
        #expect(DPMemberTagBadge.ringWidth == 2)
        #expect(DPMemberTagBadge.topOverhang == 5)
        #expect(DPMemberTagBadge.trailingOverhang == 1)
        #expect(DPMemberTagBadge.glyphSize == 8)
    }

    /// A card chip is 20pt tall, so the badge would cover the end of the name; a badged
    /// chip pads its name clear of the badge, ring included. Unbadged chips keep their padding.
    @Test
    func badgedChipKeepsItsNameClearOfTheBadge() {
        for size in [DPMemberTagSize.compact, .regular] {
            #expect(size.trailingPadding(badged: false) == size.horizontalPadding)
            #expect(size.trailingPadding(badged: true) >= DPMemberTagBadge.nameClearance, "\(size)")
        }
        #expect(DPMemberTagBadge.nameClearance == 15)
    }

    /// An assignee's chip is the plain tag chip, widened only by the room its badge needs,
    /// plus an accent check badge on its top-right corner. Nothing else about it changes.
    @MainActor
    @Test
    func assigneeChipIsThePlainChipWithACornerCheckBadge() throws {
        let plain = DPMemberTagItem(memberID: 5, name: "이동현")
        let assigned = DPMemberTagItem(memberID: 5, name: "이동현", highlightRole: "Assignee")
        let size = DPMemberTagSize.compact
        let inset: CGFloat = 10
        let scale: CGFloat = 2
        for theme in [ColorScheme.light, .dark] {
            func render(_ item: DPMemberTagItem) throws -> RGBAImage {
                let renderer = ImageRenderer(content: DPMemberTagChip(item: item, size: size)
                    .fixedSize()
                    .padding(inset)
                    .background(DPColor.backgroundCard)
                    .environment(\.colorScheme, theme))
                renderer.scale = scale
                return try RGBAImage(try #require(renderer.cgImage))
            }
            let plainImage = try render(plain)
            let badgedImage = try render(assigned)
            let extra = Int((size.trailingPadding(badged: true) - size.horizontalPadding) * scale)
            #expect(badgedImage.width == plainImage.width + extra && plainImage.height == badgedImage.height, "\(theme)")

            // The badge's outer box, ring included, in image pixels.
            let outer = DPMemberTagBadge.diameter + DPMemberTagBadge.ringWidth * 2
            let right = (CGFloat(badgedImage.width) / scale - inset + DPMemberTagBadge.trailingOverhang + DPMemberTagBadge.ringWidth) * scale
            let top = (inset - DPMemberTagBadge.topOverhang - DPMemberTagBadge.ringWidth) * scale
            let badgeBox = CGRect(x: right - outer * scale, y: top, width: outer * scale, height: outer * scale).insetBy(dx: -1, dy: -1)

            // Avatar and name draw exactly as on the plain chip, up to a little before its end
            // cap, whose antialiased edge starts curving there.
            let chipHeight = CGFloat(plainImage.height) / scale - inset * 2
            let plainCapStart = Int((CGFloat(plainImage.width) / scale - inset - chipHeight / 2 - 2) * scale)
            var differing: [String] = []
            for y in 0..<plainImage.height {
                for x in 0..<plainCapStart where !badgeBox.contains(CGPoint(x: x, y: y)) {
                    if plainImage.pixel(x, y) != badgedImage.pixel(x, y) { differing.append("\(x),\(y)") }
                }
            }
            #expect(differing.isEmpty, "Only the badge and its room differ from the plain chip (\(theme)): \(differing.prefix(20)) of width \(plainImage.width)")

            // Left of the check, inside the accent circle.
            let centerX = Int(right - (DPMemberTagBadge.ringWidth + DPMemberTagBadge.diameter / 2) * scale)
            let centerY = Int(top + (DPMemberTagBadge.ringWidth + DPMemberTagBadge.diameter / 2) * scale)
            let fill = badgedImage.pixel(centerX - Int(5 * scale), centerY)
            #expect(abs(Int(fill.0) - 0x3B) <= 6 && abs(Int(fill.1) - 0x82) <= 6 && abs(Int(fill.2) - 0xF6) <= 6, "accent fill \(fill) (\(theme))")
            // The check itself is white.
            let glyph = (Int(centerY - Int(scale))..<Int(centerY + Int(2 * scale))).flatMap { y in
                (centerX - Int(3 * scale)..<centerX + Int(3 * scale)).map { badgedImage.pixel($0, y) }
            }
            #expect(glyph.contains { $0.0 > 235 && $0.1 > 235 && $0.2 > 235 }, "white check (\(theme))")
        }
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

    /// The detail's assignee row is read-only: only the members actually assigned, the
    /// account named "me". The row title already says they are assignees, so no chip is
    /// badged. Nobody assigned, no row. Only the owner changes assignees, through the edit
    /// form, so the detail mounts no picker and makes no assignment call.
    @Test
    func detailAssigneeRowShowsOnlyTheAssigneesUnbadged() throws {
        let me = todoLocalized("todo.field.me")
        let owned = makeTodo(
            isTagged: false,
            owner: "나",
            tags: [member(1, "김하나"), member(2, "이두리")],
            assignees: [member(42, "박재현", hasProfilePhoto: true), member(2, "이두리")]
        )
        #expect(TodoMemberTagAdapter.detailAssigneeItems(of: owned, accountID: 42) == [
            DPMemberTagItem(memberID: 42, name: me, hasProfilePhoto: true, profilePhotoVersion: 4),
            DPMemberTagItem(memberID: 2, name: "이두리"),
        ])

        let shared = makeTodo(
            isTagged: true,
            owner: "박태호",
            taggedByMember: member(7, "박태호"),
            tags: [member(42, "나"), member(3, "최셋")],
            assignees: [member(7, "박태호"), member(42, "나")]
        )
        #expect(TodoMemberTagAdapter.detailAssigneeItems(of: shared, accountID: 42).map(\.memberID) == [7, 42])
        #expect(TodoMemberTagAdapter.detailAssigneeItems(of: shared, accountID: 42).map(\.name) == ["박태호", me])
        #expect(TodoMemberTagAdapter.detailAssigneeItems(of: shared, accountID: 42).allSatisfy { $0.highlightRole == nil })

        let unassigned = makeTodo(isTagged: false, owner: "나", tags: [member(1, "김하나")])
        #expect(TodoMemberTagAdapter.detailAssigneeItems(of: unassigned, accountID: 42).isEmpty)

        let detail = try source(of: "Dutypark/Features/Todo/TodoModalViews.swift")
        #expect(detail.contains("TodoMemberTagAdapter.detailAssigneeItems(of: currentTodo, accountID: accountID)"))
        #expect(!detail.contains("TodoAssigneePicker("))
        #expect(!detail.contains("setAssignment"))
    }

    /// Friends are tagged first, so the form offers the account and then only the tagged
    /// members in tag order: the to-do's own tags first, then newly tagged friends in friend
    /// order. A friend who is not tagged is not offered.
    @Test
    func formCandidatesListAccountThenTaggedMembersInTagOrder() {
        let friends = [
            FriendDTO(id: 3, name: "다", teamId: nil, team: nil, hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: 2),
            FriendDTO(id: 2, name: "나나", teamId: nil, team: nil, hasProfilePhoto: true, profilePhotoVersion: 5, isFamily: false, displayOrder: 1),
            FriendDTO(id: 5, name: "마", teamId: nil, team: nil, hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: 3),
            FriendDTO(id: 6, name: "바", teamId: nil, team: nil, hasProfilePhoto: false, profilePhotoVersion: 0, isFamily: false, displayOrder: 4),
        ]
        let candidates = TodoAssigneeCandidates.form(
            accountID: 42,
            taggedIDs: [2, 3, 6, 9],
            friends: friends,
            preservedTags: [member(9, "옛친구"), member(3, "다"), member(5, "마"), member(nil, "이름만")],
            preservedAssignees: []
        )

        #expect(candidates.map(\.id) == [42, 9, 3, 2, 6])
        #expect(candidates[3] == TodoAssigneeCandidate(id: 2, name: "나나", hasProfilePhoto: true, profilePhotoVersion: 5))
        #expect(TodoAssigneeCandidates.form(
            accountID: 42, taggedIDs: [], friends: friends, preservedTags: [], preservedAssignees: []
        ).map(\.id) == [42])
        #expect(TodoAssigneeCandidates.form(
            accountID: nil, taggedIDs: [3, 2], friends: friends, preservedTags: [], preservedAssignees: []
        ).map(\.id) == [2, 3])
    }

    /// The form reads top to bottom: tag friends, then assign from the tags. Until a friend
    /// is tagged, a hint says why only the account is offered.
    @Test
    func formPlacesTagsBeforeAssigneesWithATagHint() throws {
        let source = try source(of: "Dutypark/Features/Todo/TodoView.swift")
        let tags = try #require(source.range(of: "TodoFormSection(title: todoLocalized(\"todo.field.tags\"))"))
        let assignees = try #require(source.range(of: "TodoFormSection(title: todoLocalized(\"todo.field.assignees\"))"))
        #expect(tags.lowerBound < assignees.lowerBound)
        #expect(source.contains("todoLocalized(\"todo.field.assigneeTagHint\")"))
        #expect(todoLocalized("todo.field.assigneeTagHint", locale: Locale(identifier: "ko")) == "친구를 태그하면 담당자로 지정할 수 있습니다.")
        #expect(todoLocalized("todo.field.assigneeTagHint", locale: Locale(identifier: "en")) == "Tag friends to assign them.")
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

        #expect(TodoAssigneeCandidates.form(accountID: 42, accountPhoto: photo, taggedIDs: [], friends: [], preservedTags: [], preservedAssignees: []).first == me)
        #expect(TodoAssigneeCandidates.form(
            accountID: 42, taggedIDs: [], friends: [], preservedTags: [], preservedAssignees: [member(42, "나", hasProfilePhoto: true)]
        ).first == meFromRecord)
        #expect(TodoAssigneeCandidates.form(accountID: 42, taggedIDs: [], friends: [], preservedTags: [], preservedAssignees: []).first == unknown)
        #expect(TodoAssigneeCandidates.form(
            accountID: 42,
            accountPhoto: DPAccountProfilePhoto(hasProfilePhoto: false, profilePhotoVersion: 9),
            taggedIDs: [],
            friends: [],
            preservedTags: [],
            preservedAssignees: [member(42, "나", hasProfilePhoto: true)]
        ).first == TodoAssigneeCandidate(id: 42, name: "", hasProfilePhoto: false, profilePhotoVersion: 9))

    }

    /// Untagging an assigned friend also drops their assignment; the visible tag selector
    /// reports that change, so the picker stays silent and the toggle produces one event.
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
        #expect(TodoAssigneeFeedback.feedback(isEnabled: true, previous: state([42, 1], [1]), current: state([42], [])) == nil)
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

/// A rendered image's pixels, top row first, as straight 8-bit RGBA.
private struct RGBAImage {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        width = image.width
        height = image.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        try #require(drawn)
        bytes = buffer
    }

    func pixel(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8, UInt8) {
        let offset = (y * width + x) * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
    }
}
