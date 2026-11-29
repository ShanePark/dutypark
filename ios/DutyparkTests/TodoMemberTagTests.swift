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
        tags: [MemberPreviewDTO] = []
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
            hasAttachments: false
        )
    }
}
