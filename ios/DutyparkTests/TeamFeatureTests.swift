import Foundation
import Combine
import SwiftUI
import Testing
import UIKit
@testable import Dutypark

@Suite(.serialized)
struct TeamFeatureTests {
    @Test
    func teamMonthSwipeUsesLoadedNeighbourPagesInsteadOfEmptyDutyPlaceholders() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        #expect(source.contains(".task(id: viewModel.calendarPreviewRevision)"))
        #expect(source.contains("viewModel.monthPreview(for: key)"))
        #expect(source.contains("previewPages[key]"))
    }

    @Test(arguments: [false, true])
    func scheduleDeleteConfirmationOnlyAllowsInteractionWhileIdle(isDeleting: Bool) {
        #expect(
            TeamScheduleDeleteConfirmationPolicy.canSubmit(isDeleting: isDeleting)
                == !isDeleting
        )
        #expect(
            TeamScheduleDeleteConfirmationPolicy.canDismiss(isDeleting: isDeleting)
                == !isDeleting
        )
    }

    @Test @MainActor
    func scheduleDeleteConfirmationNamesTheScheduleAndExplainsTheIrreversibleImpact() {
        let korean = TeamLocalization.scheduleDeletionMessage(title: "회의", locale: .korean)
        #expect(korean.contains("\"회의\""))
        #expect(korean.contains("삭제된 일정은 복구할 수 없습니다"))

        let english = TeamLocalization.scheduleDeletionMessage(title: "Meeting", locale: .english)
        #expect(english.contains("\"Meeting\""))
        #expect(english.contains("Deleted schedules cannot be restored"))
    }

    @Test @MainActor
    func shiftMemberCountIncludesTheLocalizedUnit() {
        #expect(TeamLocalization.shiftMemberCount(3, locale: .korean) == "3명")
        #expect(TeamLocalization.shiftMemberCount(3, locale: .english) == "3 people")
    }

    @Test
    func scheduleDeletionUsesCenteredPanelAndKeepsTheGeneralErrorAlert() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(source.contains("DPConfirmationPanel("))
        #expect(source.contains(".fullScreenCover("))
        #expect(source.contains("Text(\"team.common.error\", tableName: \"Team\")"))
    }

    @Test
    func scheduleEditorDismissalHasASinglePresentationOwner() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let editor = try #require(source.range(of: "private struct TeamScheduleEditor"))
        let editorSource = source[editor.lowerBound...]

        #expect(editorSource.contains("viewModel.scheduleDraft = nil") == false)
        #expect(editorSource.contains("Binding($viewModel.scheduleDraft)") == false)
        #expect(editorSource.contains("@State private var draft: TeamScheduleDraft"))
        #expect(editorSource.contains("dismiss()"))
    }

    @Test
    func teamHapticsStayAtSemanticSelectionNavigationAndResultBoundaries() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        let viewModel = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamViewModel.swift"),
            encoding: .utf8
        )

        #expect(teamView.contains("DPHapticCenter.shared.emit(.routine)"))
        // Schedule dates go through DPDateField, which emits its own selection haptic.
        #expect(teamView.contains("DPDateField("))
        #expect(teamView.contains("DPHapticCenter.shared.emit(.selection)") == false)
        #expect(manageView.contains("DPHapticCenter.shared.emit(.selection)"))
        #expect(manageView.contains("if !action.isDestructive"))
        #expect(manageView.contains("present(.removeMember(id))"))
        #expect(manageView.contains("dismissHaptic: nil"))
        #expect(viewModel.contains("DPHapticCenter.shared.emit(.success)"))
        #expect(viewModel.contains("DPHapticCenter.shared.emit(.error)"))
    }

    @Test
    func emptyShiftListDoesNotReuseTheScheduleEmptyMessage() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(source.components(separatedBy: "team.view.schedule.empty").count - 1 == 1)
    }

    @Test @MainActor
    func monthNamesFollowTheAppLanguageInsteadOfTheDeviceRegion() {
        var englishDeviceCalendar = Calendar(identifier: .gregorian)
        englishDeviceCalendar.locale = Locale(identifier: "en_US")
        #expect(englishDeviceCalendar.monthSymbols[7] == "August")

        #expect(DPYearMonthPickerLocalization.monthName(8, locale: .korean) == "8월")
        #expect(DPYearMonthPickerLocalization.monthName(8, locale: .english) == "August")
    }

    @Test @MainActor
    func weekdayNamesFollowTheAppLanguageInsteadOfTheDeviceRegion() {
        var englishDeviceCalendar = Calendar(identifier: .gregorian)
        englishDeviceCalendar.locale = Locale(identifier: "en_US")
        #expect(englishDeviceCalendar.shortStandaloneWeekdaySymbols.first == "Sun")

        #expect(TeamLocalization.shortStandaloneWeekdaySymbols(locale: .korean).first == "일")
        #expect(TeamLocalization.shortStandaloneWeekdaySymbols(locale: .english).first == "Sun")
    }

    @Test
    func teamCalendarReusesTheSharedDateAndWeekdayPresentation() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let dayCellStart = try #require(source.range(of: "private struct TeamCalendarDayCell"))
        let dayCellEnd = try #require(source[dayCellStart.lowerBound...].range(of: "private enum TeamScheduleField"))
        let dayCell = source[dayCellStart.lowerBound..<dayCellEnd.lowerBound]
        let calendarStart = try #require(source.range(of: "private var calendar: some View"))
        let calendarEnd = try #require(source[calendarStart.lowerBound...].range(of: "private var selectedSchedules: some View"))
        let calendar = source[calendarStart.lowerBound..<calendarEnd.lowerBound]

        // The shared flat tile draws the date number, the duty fill and today's ring.
        #expect(dayCell.contains("DPCalendarDayTile("))
        #expect(dayCell.contains("DPCalendarItemRow("))
        #expect(!dayCell.contains("opacity("))
        #expect(calendar.contains("DPCalendarWeekdayHeaderCell("))
        #expect(calendar.contains("DPCalendarCellStyle.todayWeekdayIndex("))

        // This gray sits between the old team cutoff (0.64) and the general calendar
        // cutoff (127.5/255), where the two calendars used to choose opposite text colors.
        #expect(!DPCalendarCellStyle.usesLightForeground(on: "#999999"))
        #expect(DPCalendarCellStyle.primaryForeground(dutyColor: "#999999") == DPColor.textOnLight)
    }

    @Test
    func teamAdminToolPermissionIsLimitedToTheTeamLeadAndServiceAdmins() {
        let team = managedTeam(
            adminID: 1,
            members: [
                TeamMemberDTO(
                    id: 2,
                    name: "Manager",
                    isManager: true,
                    isAdmin: false,
                    hasProfilePhoto: false,
                    profilePhotoVersion: 0
                ),
                TeamMemberDTO(
                    id: 3,
                    name: "Member",
                    isManager: false,
                    isAdmin: false,
                    hasProfilePhoto: false,
                    profilePhotoVersion: 0
                )
            ]
        )

        #expect(TeamManageViewModel.canUseAdminTools(loginID: 1, isAppAdmin: false, team: team))
        #expect(TeamManageViewModel.canUseAdminTools(loginID: 2, isAppAdmin: false, team: team) == false)
        #expect(TeamManageViewModel.canUseAdminTools(loginID: 3, isAppAdmin: false, team: team) == false)
        #expect(TeamManageViewModel.canUseAdminTools(loginID: 99, isAppAdmin: true, team: team))
        #expect(TeamManageViewModel.canUseAdminTools(loginID: nil, isAppAdmin: false, team: nil) == false)
    }

    @Test
    func teamMemberPayloadsDropEmailAndDecodeWithOrWithoutIt() throws {
        let member = try JSONDecoder().decode(
            TeamMemberDTO.self,
            from: Data(#"{"id":2,"name":"A","isManager":false,"isAdmin":false,"hasProfilePhoto":false,"profilePhotoVersion":0}"#.utf8)
        )
        let legacyMember = try JSONDecoder().decode(
            TeamMemberDTO.self,
            from: Data(#"{"id":2,"name":"A","email":"a@example.com","isManager":false,"isAdmin":false,"hasProfilePhoto":false,"profilePhotoVersion":0}"#.utf8)
        )
        let candidate = try JSONDecoder().decode(
            MemberInviteCandidateDTO.self,
            from: Data(#"{"id":9,"name":"B","teamId":null,"team":null,"hasProfilePhoto":false,"profilePhotoVersion":0}"#.utf8)
        )

        #expect(member == legacyMember)
        #expect(Mirror(reflecting: member).children.contains { $0.label == "email" } == false)
        #expect(Mirror(reflecting: candidate).children.contains { $0.label == "email" } == false)
    }

    @Test
    func teamScreensGateLeaveAndRemoveActionsByRole() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )

        #expect(manageView.contains("if let id = member.id, !member.isAdmin {"))
        #expect(manageView.contains("viewModel.canUseAdminTools(loginID: loginID, isAppAdmin: isAppAdmin)"))
        #expect(manageView.contains("member.email") == false)
        #expect(teamView.contains("if viewModel.canLeaveTeam {"))
        #expect(teamView.contains("viewModel.requestLeaveTeam()"))
        #expect(teamView.contains("await viewModel.leaveTeam()"))
        #expect(teamView.contains("_ = await session.refreshCurrentMember()"))
        // The leave panel must keep rendering while it animates out after the
        // team state is cleared, so the cover reads the captured name instead.
        #expect(teamView.contains("if let teamName = viewModel.leaveConfirmationTeamName {"))
        #expect(teamView.contains("leaveTeamMessage(name: teamName)"))
    }

    @Test @MainActor
    func failedMemberRemovalShowsTheTranslatedServerReason() async {
        TeamURLProtocolStub.handler = { request in
            if request.httpMethod == "DELETE" {
                return Self.response(
                    request,
                    status: 400,
                    body: #"{"status":400,"code":"team.member.adminTransferRequired"}"#
                )
            }
            return Self.successfulTeamLoadResponse(request)
        }
        defer { TeamURLProtocolStub.handler = nil }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        await viewModel.load()

        let succeeded = await viewModel.removeMember(1)

        #expect(succeeded == false)
        #expect(viewModel.showsError)
        #expect(viewModel.errorMessage == APIErrorLocalization.message(code: "team.member.adminTransferRequired"))
        #expect(viewModel.errorMessage != APIErrorLocalization.message(code: nil))
    }

    @Test @MainActor
    func failedMemberAddShowsTheTranslatedServerReason() async {
        TeamURLProtocolStub.handler = { request in
            Self.response(
                request,
                status: 400,
                body: #"{"status":400,"code":"team.member.blocked"}"#
            )
        }
        defer { TeamURLProtocolStub.handler = nil }
        let viewModel = TeamMemberSearchViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        let candidate = MemberInviteCandidateDTO(
            id: 9,
            name: "Blocked",
            teamId: nil,
            team: nil,
            hasProfilePhoto: false,
            profilePhotoVersion: 0
        )

        let invited = await viewModel.invite(candidate)

        #expect(invited == false)
        #expect(viewModel.showsError)
        #expect(viewModel.errorMessage == APIErrorLocalization.message(code: "team.member.blocked"))
        #expect(viewModel.errorMessage != APIErrorLocalization.message(code: nil))
    }

    @Test @MainActor
    func leavingTheTeamWarnsBeforeConfirmationAndSucceedsOnlyAfterTheRequest() async throws {
        TeamURLProtocolStub.handler = { request in
            if request.httpMethod == "DELETE" {
                return request.url?.path == "/api/teams/my/membership"
                    ? Self.response(request, status: 200)
                    : Self.response(request, status: 404)
            }
            return Self.successfulTeamLoadResponse(request)
        }
        defer { TeamURLProtocolStub.handler = nil }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )
        await viewModel.load(memberID: 3)
        #expect(viewModel.canLeaveTeam)

        viewModel.requestLeaveTeam()
        #expect(viewModel.leaveConfirmationPresented)
        #expect(viewModel.leaveConfirmationTeamName == "Team")
        #expect(haptics.event?.kind == .warning)
        let warningID = haptics.event?.id

        viewModel.cancelLeaveTeam()
        #expect(viewModel.leaveConfirmationPresented == false)
        #expect(viewModel.leaveConfirmationTeamName == nil)
        #expect(haptics.event?.id == warningID)

        viewModel.requestLeaveTeam()
        let left = await viewModel.leaveTeam()

        #expect(left)
        #expect(haptics.event?.kind == .success)
        let successID = haptics.event?.id
        #expect(viewModel.team == nil)
        // The confirmation stays presented with its captured name until the
        // panel's own dismissal animation finishes and closes the cover.
        #expect(viewModel.leaveConfirmationPresented)
        #expect(viewModel.leaveConfirmationTeamName == "Team")

        viewModel.cancelLeaveTeam()
        #expect(viewModel.leaveConfirmationPresented == false)
        #expect(viewModel.leaveConfirmationTeamName == nil)
        #expect(haptics.event?.id == successID)
        #expect(viewModel.isTeamManager == false)
        #expect(viewModel.showsError == false)
    }

    @Test @MainActor
    func failedTeamLeaveKeepsTheTeamAndShowsTheTranslatedServerReason() async throws {
        TeamURLProtocolStub.handler = { request in
            if request.httpMethod == "DELETE" {
                return Self.response(
                    request,
                    status: 400,
                    body: #"{"status":400,"code":"team.member.adminTransferRequired"}"#
                )
            }
            return Self.successfulTeamLoadResponse(request)
        }
        defer { TeamURLProtocolStub.handler = nil }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )
        await viewModel.load(memberID: 3)
        viewModel.requestLeaveTeam()

        let left = await viewModel.leaveTeam()

        #expect(left == false)
        #expect(viewModel.team?.id == 7)
        #expect(viewModel.leaveConfirmationPresented)
        #expect(viewModel.leaveConfirmationTeamName == "Team")
        #expect(viewModel.showsError)
        #expect(viewModel.errorMessage == APIErrorLocalization.message(code: "team.member.adminTransferRequired"))
        #expect(haptics.event?.kind == .error)
    }

    @Test @MainActor
    func teamLeadCannotStartLeavingTheTeam() async throws {
        TeamURLProtocolStub.handler = { request in Self.successfulTeamLoadResponse(request) }
        defer { TeamURLProtocolStub.handler = nil }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )
        await viewModel.load(memberID: 1)
        let eventIDBeforeRequest = haptics.event?.id

        viewModel.requestLeaveTeam()

        #expect(viewModel.canLeaveTeam == false)
        #expect(viewModel.leaveConfirmationPresented == false)
        #expect(viewModel.leaveConfirmationTeamName == nil)
        #expect(haptics.event?.id == eventIDBeforeRequest)
    }

    @Test
    func teamManagementHasNoServiceAdminOnlyDeletePath() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        let viewModel = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamViewModel.swift"),
            encoding: .utf8
        )

        #expect(manageView.contains("isServiceAdmin") == false)
        #expect(viewModel.contains("isServiceAdmin") == false)
        #expect(manageView.contains("TeamManageDeletePolicy") == false)
        #expect(manageView.contains("deleteTeam") == false)
    }

    @Test @MainActor
    func resetLeadConfirmationNamesTheCurrentLeadInEachAppLanguage() {
        #expect(
            TeamManageConfirmationCopy.resetAdminMessage(name: "테스트 관리자", locale: .korean)
                == "테스트 관리자님의 팀 대표 권한을 초기화할까요?"
        )
        #expect(
            TeamManageConfirmationCopy.resetAdminMessage(name: "Test Admin", locale: .english)
                == "Remove Test Admin as the team lead?"
        )
    }

    @Test
    func resolvesTheCurrentLeadNameFromPayloadThenMemberFallback() {
        let members = [
            TeamMemberDTO(
                id: 1,
                name: "Member Lead",
                isManager: true,
                isAdmin: true,
                hasProfilePhoto: false,
                profilePhotoVersion: 0
            )
        ]

        #expect(
            TeamManageConfirmationCopy.currentAdminName(
                adminName: "Payload Lead",
                adminID: 1,
                members: members,
                fallback: "N/A"
            ) == "Payload Lead"
        )
        #expect(
            TeamManageConfirmationCopy.currentAdminName(
                adminName: "  ",
                adminID: 1,
                members: members,
                fallback: "N/A"
            ) == "Member Lead"
        )
        #expect(
            TeamManageConfirmationCopy.currentAdminName(
                adminName: nil,
                adminID: nil,
                members: members,
                fallback: "N/A"
            ) == "N/A"
        )
    }

    @Test @MainActor
    func reportsManagementMutationFailureWithoutLosingRetryState() async {
        TeamURLProtocolStub.handler = { request in
            Self.response(request, status: 503)
        }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )

        let succeeded = await viewModel.removeMember(3)

        #expect(succeeded == false)
        #expect(viewModel.showsError)
        #expect(viewModel.showsSuccess == false)
        #expect(DPHapticCenter.shared.event?.kind == .error)
        TeamURLProtocolStub.handler = nil
    }

    @Test @MainActor
    func reportsManagementMutationSuccessWithoutRefreshingTeam() async {
        TeamURLProtocolStub.handler = { request in
            switch (request.httpMethod, request.url?.path) {
            case ("DELETE", "/api/teams/manage/7/members"):
                Self.response(request, status: 204)
            case ("GET", "/api/teams/manage/7"):
                Self.response(
                    request,
                    status: 200,
                    body: #"{"id":7,"name":"Team","description":null,"dutyTypes":[],"members":[],"createdDate":"2026-08-12T00:00:00","lastModifiedDate":"2026-08-12T00:00:00","adminId":null,"adminName":null,"dutyBatchTemplate":null}"#
                )
            default:
                Self.response(request, status: 404)
            }
        }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        await viewModel.load()

        let succeeded = await viewModel.removeMember(3)

        #expect(succeeded)
        #expect(viewModel.team?.id == 7)
        #expect(viewModel.showsError == false)
        #expect(viewModel.showsSuccess)
        #expect(DPHapticCenter.shared.event?.kind == .success)
        TeamURLProtocolStub.handler = nil
    }

    @Test @MainActor
    func sentInvitationLeavesTheRosterUnchangedAndOnlyConfirmsTheSend() async {
        TeamURLProtocolStub.handler = { request in
            Self.successfulTeamLoadResponse(request)
        }
        defer { TeamURLProtocolStub.handler = nil }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        await viewModel.load()
        let membersBefore = viewModel.team?.members
        let candidate = MemberInviteCandidateDTO(
            id: 9,
            name: "New member",
            teamId: nil,
            team: nil,
            hasProfilePhoto: true,
            profilePhotoVersion: 4
        )

        viewModel.invitationSent(to: candidate)

        #expect(viewModel.team?.members == membersBefore)
        #expect(viewModel.team?.members.contains { $0.id == 9 } == false)
        // An alert cannot appear while the search cover is still closing, so the notice waits for it.
        #expect(viewModel.invitationSentNotice == nil)

        viewModel.memberSearchDidDismiss()

        #expect(viewModel.invitationSentNotice == String(
            format: teamLocalized("team.memberSearch.addedSuccess"),
            locale: AppLocalization.locale,
            "New member"
        ))
    }

    @Test @MainActor
    func closingTheMemberSearchWithoutAnInvitationShowsNoNotice() {
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )

        viewModel.memberSearchDidDismiss()

        #expect(viewModel.invitationSentNotice == nil)
    }

    @Test @MainActor
    func invitingAMemberPostsTheInvitationAndSucceedsOnlyAfterTheRequest() async {
        let recorder = TeamRequestRecorder()
        TeamURLProtocolStub.handler = { request in
            recorder.record(request)
            return Self.response(request, status: 200)
        }
        defer { TeamURLProtocolStub.handler = nil }
        let viewModel = TeamMemberSearchViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        let candidate = MemberInviteCandidateDTO(
            id: 9,
            name: "New member",
            teamId: nil,
            team: nil,
            hasProfilePhoto: false,
            profilePhotoVersion: 0
        )

        let invited = await viewModel.invite(candidate)

        #expect(invited)
        #expect(viewModel.showsError == false)
        #expect(DPHapticCenter.shared.event?.kind == .success)
        let request = recorder.requests.last
        #expect(request?.httpMethod == "POST")
        #expect(request?.url?.path == "/api/teams/manage/7/members")
        #expect(URLComponents(url: request!.url!, resolvingAgainstBaseURL: false)?
            .queryItems == [URLQueryItem(name: "memberId", value: "9")])
    }

    @Test @MainActor
    func memberSearchWaitsForATrimmedNameOfTwoCharacters() async {
        let recorder = TeamRequestRecorder()
        TeamURLProtocolStub.handler = { request in
            recorder.record(request)
            return Self.response(
                request,
                status: 200,
                body: #"{"content":[],"totalPages":1,"totalElements":0,"last":true,"first":true,"size":5,"number":0,"numberOfElements":0,"empty":true}"#
            )
        }
        defer { TeamURLProtocolStub.handler = nil }
        let viewModel = TeamMemberSearchViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        #expect(viewModel.needsLongerKeyword)
        #expect(!viewModel.canSearch)

        for keyword in ["", "   ", " 김 ", "a"] {
            let previousEventID = DPHapticCenter.shared.event?.id
            viewModel.keyword = keyword
            #expect(!viewModel.canSearch)
            await viewModel.search(resetPage: true)
            #expect(viewModel.needsLongerKeyword, "\(keyword)")
            #expect(DPHapticCenter.shared.event?.kind == .warning, "\(keyword)")
            #expect(DPHapticCenter.shared.event?.id != previousEventID, "\(keyword)")
        }
        #expect(recorder.requests.isEmpty)

        viewModel.keyword = "  김듀  "
        #expect(viewModel.canSearch)
        #expect(!viewModel.needsLongerKeyword)
        #expect(!viewModel.showsCurrentSearch)
        await viewModel.search(resetPage: true)

        #expect(viewModel.needsLongerKeyword == false)
        #expect(viewModel.showsCurrentSearch)
        let request = recorder.requests.last
        #expect(request?.url?.path == "/api/teams/manage/members")
        let query = URLComponents(url: request!.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.first { $0.name == "keyword" }?.value == "김듀")
        #expect(query.first { $0.name == "teamId" }?.value == "7")
        viewModel.keyword = "other"
        #expect(viewModel.canSearch)
        #expect(!viewModel.showsCurrentSearch)
        viewModel.keyword = "a"
        #expect(!viewModel.canSearch)
        #expect(viewModel.needsLongerKeyword)
    }

    @Test
    func memberSearchKeywordMinimumCountsCharactersAfterTrimming() {
        #expect(TeamMemberSearchViewModel.searchableKeyword("") == nil)
        #expect(TeamMemberSearchViewModel.searchableKeyword(" \n김\t ") == nil)
        #expect(TeamMemberSearchViewModel.searchableKeyword(" 김듀 ") == "김듀")
        #expect(TeamMemberSearchViewModel.searchableKeyword("ab") == "ab")
        #expect(TeamMemberSearchViewModel.searchableKeyword("%") == nil)
    }

    @Test
    func memberSearchDismissDoesNotReloadTheManagementScreen() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamManageView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(source.contains("didInvite: { viewModel.invitationSent(to: $0) }"))
        #expect(source.contains("onDismiss: {\n            Task { await viewModel.load() }") == false)
    }

    @Test
    func memberSearchDoesNotListCandidatesBeforeAQueryIsSubmitted() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamManageView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let searchView = try #require(
            source.components(separatedBy: "private struct TeamMemberSearchView: View").last?
                .components(separatedBy: "private struct TeamBatchUploadView").first
        )

        #expect(searchView.contains("didLoadInitialResults") == false)
        #expect(searchView.contains("teamLocalized(\"team.invite.searchHint\")"))
    }

    @Test
    func existingTeamContentIsNotReplacedByAFullScreenLoadingState() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(source.contains("if viewModel.isLoading && viewModel.team == nil"))
        #expect(source.contains("else if viewModel.loadFailed && viewModel.team == nil"))
    }

    @Test @MainActor
    func neighbouringMonthPreviewIncludesDutyColorsWithoutChangingTheActiveCalendar() async throws {
        TeamURLProtocolStub.handler = { request in
            if request.url?.path == "/api/duty" {
                return Self.response(request, status: 200, body: ##"[{"year":2026,"month":9,"day":12,"dutyType":"Day","dutyColor":"#445566","isOff":false,"dutyTypeId":11,"source":"MANUAL"}]"##)
            }
            return Self.fullMonthTeamLoadResponse(request)
        }
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1))
        )
        await viewModel.load(memberID: 1)
        let activeDays = viewModel.days
        let selection = viewModel.selectedDay
        let revision = viewModel.calendarPreviewRevision
        let preview = try #require(await viewModel.monthPreview(for: OfflineMonthKey(year: 2026, month: 9)))
        #expect(preview.key == OfflineMonthKey(year: 2026, month: 9))
        #expect(preview.days.count == 42)
        #expect(preview.duties.first?.dutyColor == "#445566")
        #expect(preview.holidays.count == 42)
        #expect(preview.schedules.count == 42)
        #expect(viewModel.days == activeDays)
        #expect(viewModel.selectedDay == selection)
        #expect(viewModel.month == 8)
        #expect(viewModel.isLoading == false)
        #expect(viewModel.calendarPreviewRevision == revision)
    }

    @Test @MainActor
    func cancelledNeighbourPreviewDoesNotReturnDataOrEmitOutcomeFeedback() async throws {
        TeamURLProtocolStub.handler = { Self.fullMonthTeamLoadResponse($0) }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )
        await viewModel.load(memberID: 1)
        let task = Task { await viewModel.monthPreview(for: OfflineMonthKey(year: 2026, month: 9)) }
        task.cancel()
        #expect(await task.value == nil)
        #expect(viewModel.month == 8)
        #expect(viewModel.showsError == false)
        #expect(haptics.event == nil)
    }

    @Test @MainActor
    func changedTeamInvalidatesAnInflightNeighbourPreview() async throws {
        TeamURLProtocolStub.handler = { Self.fullMonthTeamLoadResponse($0) }
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1))
        )
        await viewModel.load(memberID: 1)
        let gate = TeamRequestGate()
        TeamURLProtocolStub.handler = { request in
            if request.url?.path == "/api/duty" { gate.waitForRelease() }
            return Self.fullMonthTeamLoadResponse(request)
        }
        let task = Task { await viewModel.monthPreview(for: OfflineMonthKey(year: 2026, month: 9)) }
        defer { gate.release() }
        for _ in 0..<1_000 {
            if gate.hasStarted { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(gate.hasStarted)
        viewModel.applyManagedTeam(try #require(viewModel.team))
        gate.release()
        #expect(await task.value == nil)
        #expect(viewModel.month == 8)
    }

    @Test @MainActor
    func repeatedLoadAndMonthNavigationPreserveTheSelectedDay() async throws {
        TeamURLProtocolStub.handler = { request in
            Self.successfulTeamLoadResponse(request)
        }
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1))
        )

        await viewModel.load(memberID: 1)
        await viewModel.selectDay(at: 1)
        #expect(viewModel.selectedDay?.day == 13)

        await viewModel.load(memberID: 1)
        #expect(viewModel.selectedDay?.day == 13)

        await viewModel.nextMonth()
        #expect(viewModel.year == 2026)
        #expect(viewModel.month == 9)
        #expect(viewModel.selectedDay?.year == 2026)
        #expect(viewModel.selectedDay?.month == 9)
        #expect(viewModel.selectedDay?.day == 13)
        TeamURLProtocolStub.handler = nil
    }

    @Test @MainActor
    func monthNavigationKeepsTheLoadedCalendarRowsUntilReplacementArrives() async throws {
        TeamURLProtocolStub.handler = { request in
            Self.fullMonthTeamLoadResponse(request)
        }
        defer { TeamURLProtocolStub.handler = nil }
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1))
        )
        await viewModel.load(memberID: 1)
        let loadedRange = viewModel.calendarVisibleRange
        #expect(loadedRange.count == 42)
        var rangeWhileLoading: Range<Int>?
        let observer = viewModel.$isLoading.sink { loading in
            if loading { rangeWhileLoading = viewModel.calendarVisibleRange }
        }

        await viewModel.nextMonth()

        #expect(rangeWhileLoading == loadedRange)
        #expect(viewModel.calendarVisibleRange.count == 35)
        #expect(viewModel.selectedDay?.month == 9)
        withExtendedLifetime(observer) {}
    }

    @Test @MainActor
    func failedMonthNavigationKeepsTheLoadedCalendarRowsAndStaysSilentExceptForTheError() async throws {
        TeamURLProtocolStub.handler = { request in
            Self.fullMonthTeamLoadResponse(request)
        }
        defer { TeamURLProtocolStub.handler = nil }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )
        await viewModel.load(memberID: 1)
        let loadedDays = viewModel.days
        let loadedRange = viewModel.calendarVisibleRange
        var rangeWhileLoading: Range<Int>?
        let observer = viewModel.$isLoading.sink { loading in
            if loading { rangeWhileLoading = viewModel.calendarVisibleRange }
        }
        TeamURLProtocolStub.handler = { request in Self.response(request, status: 503) }

        await viewModel.nextMonth()

        #expect(rangeWhileLoading == loadedRange)
        #expect(viewModel.days == loadedDays)
        #expect(viewModel.calendarVisibleRange == loadedRange)
        #expect(viewModel.month == 8)
        #expect(haptics.event?.kind == .error)
        #expect(haptics.event?.id == 1)
        withExtendedLifetime(observer) {}
    }

    @Test @MainActor
    func cancelledMonthNavigationKeepsItsCalendarAndDoesNotEmitFeedback() async throws {
        TeamURLProtocolStub.handler = { request in Self.fullMonthTeamLoadResponse(request) }
        defer { TeamURLProtocolStub.handler = nil }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )
        await viewModel.load(memberID: 1)
        let days = viewModel.days
        let task = Task { await viewModel.nextMonth() }
        task.cancel()
        await task.value

        #expect(viewModel.month == 8)
        #expect(viewModel.calendarMonth == OfflineMonthKey(year: 2026, month: 8))
        #expect(viewModel.days == days)
        #expect(haptics.event == nil)
    }

    @Test @MainActor
    func cancellingWhileTheNewShiftListLoadsKeepsTheEntirePreviousMonth() async throws {
        let gate = TeamRequestGate()
        TeamURLProtocolStub.handler = { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
            if request.url?.path == "/api/teams/shift",
               components?.queryItems?.contains(where: { $0.name == "month" && $0.value == "9" }) == true {
                gate.waitForRelease()
            }
            return Self.fullMonthTeamLoadResponse(request)
        }
        defer { gate.release(); TeamURLProtocolStub.handler = nil }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )
        await viewModel.load(memberID: 1)
        let days = viewModel.days
        let selectedDay = viewModel.selectedDay
        let task = Task { await viewModel.nextMonth() }
        for _ in 0..<100 where !gate.hasStarted {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(gate.hasStarted)
        #expect(viewModel.days == days)
        #expect(viewModel.calendarMonth == OfflineMonthKey(year: 2026, month: 8))
        task.cancel()
        gate.release()
        await task.value

        #expect(viewModel.month == 8)
        #expect(viewModel.days == days)
        #expect(viewModel.selectedDay == selectedDay)
        #expect(viewModel.calendarMonth == OfflineMonthKey(year: 2026, month: 8))
        #expect(haptics.event == nil)
    }

    @Test @MainActor
    func teamCalendarPinchCoexistsWithInteractiveTilesAndOuterScrolling() async throws {
        TeamURLProtocolStub.handler = { request in Self.fullMonthTeamLoadResponse(request) }
        defer { TeamURLProtocolStub.handler = nil }
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1))
        )
        await viewModel.load(memberID: 1)
        let session = SessionStore(initialState: .guest)
        let host = UIHostingController(rootView:
            NavigationStack {
                TeamView(viewModel: viewModel)
                    .environmentObject(session)
            }
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 480))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func render() {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            host.view.layoutIfNeeded()
        }

        func recognizers(in view: UIView) -> [UIGestureRecognizer] {
            (view.gestureRecognizers ?? []) + view.subviews.flatMap { recognizers(in: $0) }
        }

        render()
        let gestures = recognizers(in: host.view)
        let pinch = try #require(gestures.first { $0 is UIPinchGestureRecognizer && $0.delegate is DPCalendarZoomCoordinator })
        let zoom = try #require(pinch.delegate as? DPCalendarZoomCoordinator)
        let anchor = try #require(zoom.anchor)
        let outerScroll = try #require(pinch.view as? UIScrollView)
        let monthPan = try #require(gestures.first { $0.delegate is DPHorizontalPanCoordinator })
        #expect(anchor.bounds.width > 0)
        #expect(anchor.bounds.height > 0)
        #expect(monthPan.view === outerScroll)

        let scrollDistance = min(40, max(0, outerScroll.contentSize.height - outerScroll.bounds.height))
        #expect(scrollDistance > 0)
        outerScroll.setContentOffset(CGPoint(x: 0, y: scrollDistance), animated: false)
        render()
        let visibleAnchor = anchor.convert(anchor.bounds, to: host.view).intersection(host.view.bounds)
        #expect(!visibleAnchor.isEmpty)
        #expect(outerScroll.contentOffset.y > 0)
        #expect(
            zoom.gestureRecognizer(pinch, shouldRecognizeSimultaneouslyWith: outerScroll.panGestureRecognizer),
            "The calendar pinch must coexist with its enclosing scroll recognizer until the pinch begins"
        )
        let competitors = (outerScroll.gestureRecognizers ?? []).filter {
            $0 !== pinch && $0 !== zoom.pan && !($0 is UIHoverGestureRecognizer)
        }
        #expect(!competitors.isEmpty)
        for competitor in competitors {
            #expect(
                zoom.gestureRecognizer(pinch, shouldRecognizeSimultaneouslyWith: competitor),
                "A native pinch must be able to begin alongside the existing \(String(describing: type(of: competitor)))"
            )
            #expect(!zoom.gestureRecognizer(zoom.pan, shouldRecognizeSimultaneouslyWith: competitor))
        }

        let focus = CGPoint(x: anchor.bounds.midX, y: anchor.bounds.midY)
        zoom.handlePinch(state: .began, scale: 1, location: focus)
        zoom.handlePinch(state: .changed, scale: 2, location: focus)
        zoom.handlePinch(state: .ended, scale: 2, location: focus)
        render()
        #expect(zoom.isZoomed())
        #expect(!monthPan.isEnabled)
        #expect(outerScroll.panGestureRecognizer.isEnabled)
        #expect(viewModel.calendarMonth == OfflineMonthKey(year: 2026, month: 8))
        window.isHidden = true
        window.rootViewController = nil
        render()
        try await Task.sleep(for: .milliseconds(100))
    }

    @Test @MainActor
    func teamCalendarPanPreservesScrollingAndSupportsCancelSuccessFailureAndRetry() async throws {
        TeamURLProtocolStub.handler = { request in Self.fullMonthTeamLoadResponse(request) }
        TeamURLProtocolStub.calendarRequestCount = 0
        TeamURLProtocolStub.calendarRequestsByMonth = [:]
        defer { TeamURLProtocolStub.handler = nil }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )
        await viewModel.load(memberID: 1)
        let session = SessionStore(initialState: .guest)
        let host = UIHostingController(rootView:
            NavigationStack {
                TeamView(viewModel: viewModel)
                    .environmentObject(session)
            }
        )
        host.view.frame = CGRect(x: 0, y: 0, width: 375, height: 800)
        let window = UIWindow(frame: host.view.frame)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        func render() {
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03))
            host.view.layoutIfNeeded()
        }
        func pans(in view: UIView) -> [UIPanGestureRecognizer] {
            (view.gestureRecognizers ?? []).compactMap {
                guard let pan = $0 as? UIPanGestureRecognizer,
                      pan.delegate is DPHorizontalPanCoordinator else { return nil }
                return pan
            } + view.subviews.flatMap { pans(in: $0) }
        }
        render()
        let pan = try #require(pans(in: host.view).first)
        let coordinator = try #require(pan.delegate as? DPHorizontalPanCoordinator)
        let anchor = try #require(coordinator.anchor)
        let anchorBeforeDrag = anchor.convert(anchor.bounds, to: host.view)
        #expect(anchorBeforeDrag.minY > 0)
        #expect(anchorBeforeDrag.height < host.view.bounds.height)
        #expect(pan.cancelsTouchesInView == false)

        coordinator.handlePan(state: .began, translation: CGPoint(x: 4, y: 80), velocity: .zero)
        coordinator.handlePan(state: .ended, translation: CGPoint(x: -180, y: 190), velocity: .zero)
        #expect(viewModel.month == 8)
        #expect(haptics.event == nil)

        coordinator.handlePan(state: .began, translation: CGPoint(x: -40, y: 4), velocity: .zero)
        render()
        #expect(pans(in: host.view).count == 1)
        #expect(pans(in: host.view).first === pan)
        #expect(coordinator.anchor === anchor)
        #expect(abs(anchor.convert(anchor.bounds, to: host.view).height - anchorBeforeDrag.height) < 1)
        coordinator.handlePan(state: .cancelled, translation: CGPoint(x: -40, y: 4), velocity: .zero)
        try await Task.sleep(for: .milliseconds(350))
        render()
        #expect(viewModel.month == 8)
        #expect(TeamURLProtocolStub.calendarRequestsByMonth[8] == 1)
        #expect(haptics.event == nil)

        coordinator.handlePan(state: .began, translation: CGPoint(x: -35, y: 4), velocity: .zero)
        coordinator.handlePan(state: .ended, translation: CGPoint(x: -35, y: 4), velocity: .zero)
        try await Task.sleep(for: .milliseconds(350))
        #expect(viewModel.month == 8)
        #expect(TeamURLProtocolStub.calendarRequestsByMonth[8] == 1)
        #expect(haptics.event == nil)

        coordinator.handlePan(state: .began, translation: CGPoint(x: -150, y: 4), velocity: .zero)
        coordinator.handlePan(state: .ended, translation: CGPoint(x: -150, y: 4), velocity: .zero)
        coordinator.handlePan(state: .ended, translation: CGPoint(x: -150, y: 4), velocity: .zero)
        try await waitForTeamMonth(viewModel, month: 9)
        render()
        #expect(TeamURLProtocolStub.calendarRequestsByMonth[9] == 2)
        #expect(haptics.event?.kind == .routine)
        #expect(haptics.event?.id == 1)

        let loadedDays = viewModel.days
        TeamURLProtocolStub.handler = { request in Self.response(request, status: 503) }
        coordinator.handlePan(state: .began, translation: CGPoint(x: -150, y: 4), velocity: .zero)
        coordinator.handlePan(state: .ended, translation: CGPoint(x: -150, y: 4), velocity: .zero)
        for _ in 0..<100 where haptics.event?.id != 2 {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(300))
        render()
        #expect(viewModel.month == 9)
        #expect(viewModel.calendarMonth == OfflineMonthKey(year: 2026, month: 9))
        #expect(viewModel.days == loadedDays)
        #expect(haptics.event?.kind == .error)
        #expect(haptics.event?.id == 2)

        TeamURLProtocolStub.handler = { request in Self.fullMonthTeamLoadResponse(request) }
        coordinator.handlePan(state: .began, translation: CGPoint(x: 150, y: 4), velocity: .zero)
        coordinator.handlePan(state: .ended, translation: CGPoint(x: 150, y: 4), velocity: .zero)
        try await waitForTeamMonth(viewModel, month: 8)
        #expect(haptics.event?.kind == .routine)
        #expect(haptics.event?.id == 3)
    }

    @MainActor
    private func waitForTeamMonth(_ viewModel: TeamViewModel, month: Int) async throws {
        for _ in 0..<100 {
            if viewModel.month == month, !viewModel.isLoading {
                try await Task.sleep(for: .milliseconds(50))
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(viewModel.month == month)
        #expect(viewModel.isLoading == false)
    }

    @Test @MainActor
    func passiveInitialTeamLoadFailureDoesNotEmitHaptics() async {
        TeamURLProtocolStub.handler = { request in
            Self.response(request, status: 503)
        }
        defer { TeamURLProtocolStub.handler = nil }

        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            haptics: haptics
        )

        await viewModel.load(memberID: 1)

        #expect(viewModel.loadFailed)
        #expect(haptics.event == nil)
    }

    @Test @MainActor
    func passiveInitialTeamLoadShiftFailureDoesNotEmitHaptics() async {
        TeamURLProtocolStub.handler = { request in
            if request.url?.path == "/api/teams/shift" {
                return Self.response(request, status: 503)
            }
            return Self.successfulTeamLoadResponse(request)
        }
        defer { TeamURLProtocolStub.handler = nil }

        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            haptics: haptics
        )

        await viewModel.load(memberID: 1)

        #expect(viewModel.team != nil)
        #expect(viewModel.loadFailed == false)
        #expect(viewModel.shifts.isEmpty)
        #expect(haptics.event == nil)
    }

    @Test @MainActor
    func explicitTeamLoadRetryEmitsOneErrorHaptic() async {
        TeamURLProtocolStub.handler = { request in
            Self.response(request, status: 503)
        }
        defer { TeamURLProtocolStub.handler = nil }

        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            haptics: haptics
        )

        await viewModel.load(memberID: 1, emitErrorFeedback: true)

        #expect(viewModel.loadFailed)
        #expect(haptics.event?.kind == .error)
        #expect(haptics.event?.id == 1)
    }

    @Test @MainActor
    func daySelectionTicksOnlyWhenTheSelectedDayActuallyChanges() async throws {
        TeamURLProtocolStub.handler = { request in
            Self.successfulTeamLoadResponse(request)
        }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )

        await viewModel.load(memberID: 1)
        let eventIDBeforeSelection = haptics.event?.id

        await viewModel.selectDay(at: viewModel.selectedIndex)

        #expect(haptics.event?.id == eventIDBeforeSelection)

        let nextIndex = viewModel.selectedIndex == 0 ? 1 : 0
        await viewModel.selectDay(at: nextIndex)

        #expect(haptics.event?.kind == .selection)
        #expect(haptics.event?.id != eventIDBeforeSelection)
        TeamURLProtocolStub.handler = nil
    }

    @Test @MainActor
    func monthNavigationTicksOnlyAfterASuccessfulActualMonthChange() async throws {
        TeamURLProtocolStub.handler = { request in
            Self.successfulTeamLoadResponse(request)
        }
        let haptics = DPHapticCenter()
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1)),
            haptics: haptics
        )

        await viewModel.load(memberID: 1)
        await viewModel.goTo(year: 2026, month: 9)
        let changedEventID = try #require(haptics.event?.id)
        #expect(haptics.event?.kind == .routine)

        await viewModel.goTo(year: 2026, month: 9)

        #expect(haptics.event?.id == changedEventID)
        TeamURLProtocolStub.handler = nil
    }

    @Test @MainActor
    func managementMutationPatchesTheLoadedTeamWithoutARefreshRequest() async {
        TeamURLProtocolStub.handler = { request in
            Self.successfulTeamLoadResponse(request)
        }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        await viewModel.load()
        #expect(viewModel.team?.members.contains { $0.id == 3 } == true)

        TeamURLProtocolStub.handler = { request in
            if request.httpMethod == "DELETE",
               request.url?.path == "/api/teams/manage/7/members" {
                return Self.response(request, status: 204)
            }
            return Self.response(request, status: 503)
        }

        let succeeded = await viewModel.removeMember(3)

        #expect(succeeded)
        #expect(viewModel.team?.members.contains { $0.id == 3 } == false)
        #expect(viewModel.showsError == false)
        TeamURLProtocolStub.handler = nil
    }

    @Test @MainActor
    func resettingTeamAdminClearsTheLocalAdminWithoutARefreshRequest() async {
        TeamURLProtocolStub.handler = { request in
            Self.successfulTeamLoadResponse(request)
        }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        await viewModel.load()
        TeamURLProtocolStub.handler = { request in
            if request.httpMethod == "PUT", request.url?.path == "/api/teams/manage/7/admin" {
                return Self.response(request, status: 204)
            }
            return Self.response(request, status: 503)
        }

        let succeeded = await viewModel.changeAdmin(memberID: nil)

        #expect(succeeded)
        #expect(viewModel.team?.adminId == nil)
        #expect(viewModel.team?.adminName == nil)
        #expect(viewModel.team?.members.first { $0.id == 1 }?.isAdmin == false)
        TeamURLProtocolStub.handler = nil
    }

    @Test @MainActor
    func dutyTypeSaveBlocksBannedNameBeforeCallingTheRepository() async {
        let suiteName = "team-content-filter-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(["시발"], forKey: "dp-banned-words")
        let contentFilter = ContentFilterStore(defaults: defaults)
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient()),
            contentFilter: contentFilter
        )
        TeamURLProtocolStub.requestCount = 0
        TeamURLProtocolStub.handler = { request in
            Self.response(request, status: 204)
        }
        defer {
            TeamURLProtocolStub.handler = nil
            defaults.removePersistentDomain(forName: suiteName)
        }

        await viewModel.saveDutyType(name: "시.발", color: "#112233")

        #expect(viewModel.showsError)
        #expect(viewModel.errorMessage == teamLocalized("team.common.contentFilterError"))
        #expect(TeamURLProtocolStub.requestCount == 0)
        #expect(DPHapticCenter.shared.event?.kind == .error)
    }

    @Test @MainActor
    func dutyTypeSaveMapsServerContentFilterErrorToTheLocalizedMessage() async {
        TeamURLProtocolStub.handler = { request in
            Self.response(
                request,
                status: 400,
                body: #"{"code":"contentFilter.blocked"}"#
            )
        }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        defer { TeamURLProtocolStub.handler = nil }

        await viewModel.saveDutyType(name: "A safe duty", color: "#112233")

        #expect(viewModel.showsError)
        #expect(viewModel.errorMessage == teamLocalized("team.common.contentFilterError"))
        #expect(viewModel.showsSuccess == false)
        #expect(DPHapticCenter.shared.event?.kind == .error)
    }

    @Test @MainActor
    func dutyTypeSaveMapsDetailedServerContentFilterErrorToTheLocalizedMessage() async {
        TeamURLProtocolStub.handler = { request in
            Self.response(
                request,
                status: 400,
                body: #"{"code":"contentFilter.blocked","details":{"remainingAttempts":1}}"#
            )
        }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        defer { TeamURLProtocolStub.handler = nil }

        await viewModel.saveDutyType(name: "A safe duty", color: "#112233")

        #expect(viewModel.showsError)
        #expect(viewModel.errorMessage == teamLocalized("team.common.contentFilterError"))
        #expect(viewModel.showsSuccess == false)
        #expect(DPHapticCenter.shared.event?.kind == .error)
    }

    @Test @MainActor
    func defaultDutyTypeSaveUsesTheSameContentFilterGuard() async {
        let suiteName = "team-default-content-filter-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(["시발"], forKey: "dp-banned-words")
        let contentFilter = ContentFilterStore(defaults: defaults)
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient()),
            contentFilter: contentFilter
        )
        viewModel.editingDutyType = DutyTypeDTO(
            id: nil,
            teamId: 7,
            name: "Off",
            position: -1,
            color: "#112233",
            hidden: false
        )
        TeamURLProtocolStub.requestCount = 0
        TeamURLProtocolStub.handler = { request in
            Self.response(request, status: 204)
        }
        defer {
            TeamURLProtocolStub.handler = nil
            defaults.removePersistentDomain(forName: suiteName)
        }

        await viewModel.saveDutyType(name: "시.발", color: "#112233")

        #expect(viewModel.showsError)
        #expect(viewModel.errorMessage == teamLocalized("team.common.contentFilterError"))
        #expect(TeamURLProtocolStub.requestCount == 0)
    }

    @Test @MainActor
    func scheduleMutationsPatchTheLoadedMonthWithoutARefreshRequest() async throws {
        TeamURLProtocolStub.handler = { request in
            Self.successfulTeamLoadResponse(request)
        }
        let viewModel = TeamViewModel(
            repository: TeamRepository(client: makeClient()),
            now: try #require(Self.date(year: 2026, month: 8, day: 1))
        )
        await viewModel.load(memberID: 1)
        let date = try #require(Self.date(year: 2026, month: 8, day: 12))
        viewModel.scheduleDraft = TeamScheduleDraft(
            id: nil,
            content: "Local schedule",
            description: "No refresh",
            startDate: date,
            endDate: date
        )
        let scheduleID = UUID(uuidString: "B4F66F4B-95C2-4E52-B9BA-8840185C8843")!
        TeamURLProtocolStub.handler = { request in
            if request.httpMethod == "POST", request.url?.path == "/api/teams/schedules" {
                return Self.response(
                    request,
                    status: 200,
                    body: #"{"id":"B4F66F4B-95C2-4E52-B9BA-8840185C8843","teamId":7,"content":"Local schedule","description":"No refresh","position":0,"year":2026,"month":8,"dayOfMonth":12,"daysFromStart":null,"totalDays":null,"startDateTime":"2026-08-12T00:00:00","endDateTime":"2026-08-12T23:59:59","createMember":"Manager","updateMember":"Manager","curDate":"2026-08-12"}"#
                )
            }
            return Self.response(request, status: 503)
        }

        await viewModel.saveSchedule()

        let saved = try #require(viewModel.selectedSchedules.first)
        #expect(saved.id == scheduleID)
        #expect(saved.content == "Local schedule")
        #expect(viewModel.scheduleDraft == nil)
        #expect(viewModel.showsError == false)
        #expect(DPHapticCenter.shared.event?.kind == .success)

        viewModel.schedulePendingDeletion = saved
        TeamURLProtocolStub.handler = { request in
            if request.httpMethod == "DELETE",
               request.url?.path == "/api/teams/schedules/\(scheduleID.uuidString)" {
                return Self.response(request, status: 204)
            }
            return Self.response(request, status: 503)
        }

        await viewModel.deleteSchedule()

        #expect(viewModel.selectedSchedules.isEmpty)
        #expect(viewModel.schedulePendingDeletion == nil)
        #expect(viewModel.showsError == false)
        #expect(DPHapticCenter.shared.event?.kind == .success)
        TeamURLProtocolStub.handler = nil
    }

    @Test @MainActor
    func preservesLoadFailureUntilSuccessfulNoTeamResponse() async {
        TeamURLProtocolStub.handler = { request in
            Self.response(request, status: 503)
        }
        let viewModel = TeamViewModel(repository: TeamRepository(client: makeClient()))

        await viewModel.load(memberID: 1)

        #expect(viewModel.loadFailed)
        #expect(viewModel.team == nil)

        TeamURLProtocolStub.handler = { request in
            switch request.url?.path {
            case "/api/calendar":
                Self.response(request, status: 200, body: "[]")
            case "/api/teams/my":
                Self.response(
                    request,
                    status: 200,
                    body: #"{"year":2026,"month":8,"team":null,"teamDays":[],"isTeamManager":false}"#
                )
            default:
                Self.response(request, status: 404)
            }
        }

        await viewModel.load(memberID: 1)

        #expect(viewModel.loadFailed == false)
        #expect(viewModel.team == nil)
        TeamURLProtocolStub.handler = nil
    }

    @Test
    func findsVisibleDutyTypeNeighborAcrossHiddenRows() {
        let dutyTypes = [
            dutyType(id: nil, hidden: false),
            dutyType(id: 1, hidden: false),
            dutyType(id: 2, hidden: true),
            dutyType(id: 3, hidden: false)
        ]

        #expect(
            TeamFeatureLogic.visibleDutyTypeNeighbor(
                in: dutyTypes,
                from: 1,
                direction: 1
            ) == 3
        )
        #expect(
            TeamFeatureLogic.visibleDutyTypeNeighbor(
                in: dutyTypes,
                from: 3,
                direction: -1
            ) == 1
        )
    }

    @Test
    func managementListKeepsVisibleTypesFirstAndGroupsHiddenTypesLast() {
        let dutyTypes = [
            dutyType(id: nil, hidden: false),
            dutyType(id: 1, hidden: true),
            dutyType(id: 2, hidden: false),
            dutyType(id: 3, hidden: true)
        ]

        #expect(TeamFeatureLogic.dutyTypeManagementDisplayOrder(in: dutyTypes) == [0, 2, 1, 3])
    }

    @Test
    func excludesDefaultAndHiddenDutyTypesFromReorderTargets() {
        let dutyTypes = [
            dutyType(id: nil, hidden: false),
            dutyType(id: 1, hidden: true),
            dutyType(id: 2, hidden: false),
            dutyType(id: 3, hidden: true)
        ]

        #expect(
            TeamFeatureLogic.visibleDutyTypeNeighbor(
                in: dutyTypes,
                from: 2,
                direction: -1
            ) == nil
        )
        #expect(
            TeamFeatureLogic.visibleDutyTypeNeighbor(
                in: dutyTypes,
                from: 2,
                direction: 1
            ) == nil
        )
    }

    @Test
    func returnsNoNeighborForInvalidIndexesOrDirection() {
        let dutyTypes = [dutyType(id: 1, hidden: false)]

        #expect(
            TeamFeatureLogic.visibleDutyTypeNeighbor(
                in: dutyTypes,
                from: -1,
                direction: 1
            ) == nil
        )
        #expect(
            TeamFeatureLogic.visibleDutyTypeNeighbor(
                in: dutyTypes,
                from: 0,
                direction: 0
            ) == nil
        )
    }

    @Test
    func buildsDutyUploadMultipartBody() {
        let boundary = "Dutypark-Test-Boundary"
        let fileData = Data([0x00, 0x41, 0xFF, 0x42])
        let form = TeamMultipartForm(boundary: boundary)

        let body = form.makeBody(
            fileName: "roster.xlsx",
            fileData: fileData,
            year: 2026,
            month: 8
        )
        let text = String(decoding: body, as: UTF8.self)

        #expect(form.contentType == "multipart/form-data; boundary=\(boundary)")
        #expect(text.contains("name=\"year\"\r\n\r\n2026\r\n"))
        #expect(text.contains("name=\"month\"\r\n\r\n8\r\n"))
        #expect(
            text.contains(
                "name=\"file\"; filename=\"roster.xlsx\"\r\n"
                    + "Content-Type: application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            )
        )
        #expect(body.range(of: fileData) != nil)
        #expect(body.suffix(Data("\r\n--\(boundary)--\r\n".utf8).count) == Data("\r\n--\(boundary)--\r\n".utf8))
    }

    @Test
    func sanitizesDutyUploadFilenameBeforePuttingItInMultipartHeaders() {
        let controls = "\t\n\r\u{0B}\u{1F}\u{7F}"
        let fileName = "roster\"\\" + controls + ".xlsx"
        let form = TeamMultipartForm(boundary: "Dutypark-Test-Boundary")

        #expect(
            TeamFeatureLogic.sanitizedDutyBatchFileName(fileName)
                == "roster\\\"\\\\.xlsx"
        )

        let body = form.makeBody(
            fileName: fileName,
            fileData: Data([0x01]),
            year: 2026,
            month: 8
        )
        let text = String(decoding: body, as: UTF8.self)
        #expect(
            text.contains(
                "filename=\"\(TeamFeatureLogic.sanitizedDutyBatchFileName(fileName))\"\r\n"
            )
        )
    }

    @Test
    func rejectsDutyUploadFilesLargerThanTheConfiguredLimit() {
        let maximum = TeamFeatureLogic.maximumDutyBatchFileSize(
            for: "roster.xlsx",
            year: 2026,
            month: 8
        )

        #expect(TeamFeatureLogic.isValidDutyBatchFileSize(0))
        #expect(
            TeamFeatureLogic.isValidDutyBatchFileSize(
                maximum,
                fileName: "roster.xlsx",
                year: 2026,
                month: 8
            )
        )
        #expect(
            !TeamFeatureLogic.isValidDutyBatchFileSize(
                maximum + 1,
                fileName: "roster.xlsx",
                year: 2026,
                month: 8
            )
        )
        #expect(!TeamFeatureLogic.isValidDutyBatchFileSize(-1))
    }

    @Test
    func keepsTheMaximumDutyUploadBodyBelowTenMiBIncludingMultipartOverhead() {
        let fileName = "roster\"\\.xlsx"
        let year = 2026
        let month = 8
        let boundary = String(repeating: "B", count: 45)
        let form = TeamMultipartForm(boundary: boundary)
        let maximum = TeamFeatureLogic.maximumDutyBatchFileSize(
            for: fileName,
            year: year,
            month: month
        )

        #expect(
            TeamFeatureLogic.isValidDutyBatchFileSize(
                maximum,
                fileName: fileName,
                year: year,
                month: month
            )
        )
        #expect(
            !TeamFeatureLogic.isValidDutyBatchFileSize(
                maximum + 1,
                fileName: fileName,
                year: year,
                month: month
            )
        )

        let body = form.makeBody(
            fileName: fileName,
            fileData: Data(repeating: 0, count: maximum),
            year: year,
            month: month
        )
        #expect(body.count == TeamFeatureLogic.maximumDutyBatchRequestBodySize - 1)
        #expect(body.count < TeamFeatureLogic.maximumDutyBatchRequestBodySize)
    }

    @Test
    func repositoryRejectsOversizedDutyUploadWithoutSendingARequest() async {
        TeamURLProtocolStub.requestCount = 0
        TeamURLProtocolStub.handler = { request in
            TeamURLProtocolStub.requestCount += 1
            return Self.response(request, status: 200, body: "{}")
        }
        defer {
            TeamURLProtocolStub.handler = nil
            TeamURLProtocolStub.requestCount = 0
        }

        let repository = TeamRepository(client: makeClient())
        await #expect(throws: TeamBatchUploadError.requestBodyTooLarge) {
            _ = try await repository.uploadDutyBatch(
                teamID: 7,
                fileName: "roster.xlsx",
                fileData: Data(repeating: 0, count: TeamFeatureLogic.maximumDutyBatchRequestBodySize),
                year: 2026,
                month: 8
            )
        }

        #expect(TeamURLProtocolStub.requestCount == 0)
    }

    @Test
    func checksDutyUploadFileSizeBeforeReadingTheFileData() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamViewModel.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let sizeCheck = try #require(source.range(of: "resourceValues(forKeys: [.fileSizeKey])"))
        let dataRead = try #require(source.range(of: "Data(contentsOf: fileURL)"))

        #expect(source.contains("TeamFeatureLogic.isValidDutyBatchFileSize"))
        #expect(sizeCheck.lowerBound < dataRead.lowerBound)
    }

    @Test
    func showsTheLocalizedDutyUploadErrorMessage() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamManageView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(source.contains("viewModel.errorMessage ?? teamLocalized(\"team.common.error\")"))
    }

    @Test
    func decodesJacksonPairObjectInTeamBatchResult() throws {
        let result = try JSONDecoder().decode(
            TeamBatchResultDTO.self,
            from: Data(
                #"""
                {
                  "result": true,
                  "errorDetails": {"year": 2026, "month": 8},
                  "startDate": "2026-08-01",
                  "endDate": "2026-08-31",
                  "dutyBatchResult": [
                    {
                      "first": "Alice",
                      "second": {
                        "result": true,
                        "errorDetails": {"sheet": "August"},
                        "startDate": "2026-08-01",
                        "endDate": "2026-08-31",
                        "workingDays": 20,
                        "offDays": 11
                      }
                    }
                  ]
                }
                """#.utf8
            )
        )

        #expect(result.dutyBatchResult.count == 1)
        #expect(result.errorDetails?["year"] == .integer(2026))
        #expect(result.dutyBatchResult.first?.memberName == "Alice")
        #expect(result.dutyBatchResult.first?.result.result == true)
        #expect(result.dutyBatchResult.first?.result.workingDays == 20)
        #expect(result.dutyBatchResult.first?.result.offDays == 11)
        #expect(result.dutyBatchResult.first?.result.errorDetails?["sheet"] == .string("August"))
    }

    @Test
    func decodesTupleArrayInTeamBatchResult() throws {
        let result = try JSONDecoder().decode(
            TeamBatchResultDTO.self,
            from: Data(
                #"""
                {
                  "result": true,
                  "startDate": "2026-08-01",
                  "endDate": "2026-08-31",
                  "dutyBatchResult": [
                    [
                      "Bob",
                      {
                        "result": false,
                        "errorCode": "dutyBatch.nameNotFound",
                        "errorDetails": {"name": "Bob"},
                        "startDate": null,
                        "endDate": null,
                        "workingDays": 0,
                        "offDays": 0
                      }
                    ]
                  ]
                }
                """#.utf8
            )
        )

        #expect(result.dutyBatchResult.count == 1)
        #expect(result.dutyBatchResult.first?.memberName == "Bob")
        #expect(result.dutyBatchResult.first?.result.result == false)
        #expect(result.dutyBatchResult.first?.result.errorCode == "dutyBatch.nameNotFound")
        #expect(result.dutyBatchResult.first?.result.errorDetails?["name"] == .string("Bob"))
        #expect(result.dutyBatchResult.first?.result.startDate == nil)
    }

    @Test
    func validatesTeamScheduleDraft() {
        let start = Date(timeIntervalSince1970: 1_000)
        let end = Date(timeIntervalSince1970: 2_000)

        #expect(schedule(content: "Team meeting", start: start, end: end).isValid)
        #expect(schedule(content: "   \n", start: start, end: end).isValid == false)
        #expect(schedule(content: String(repeating: "a", count: 51), start: start, end: end).isValid == false)
        #expect(schedule(content: "Team meeting", start: end, end: start).isValid == false)
        #expect(schedule(content: "Team meeting", start: start, end: start).isValid)
    }

    @Test
    func validatesWebParityDutyBatchInputs() {
        #expect(TeamFeatureLogic.isValidDutyBatchFileName("duty.xlsx"))
        #expect(TeamFeatureLogic.isValidDutyBatchFileName("DUTY.XLSX"))
        #expect(TeamFeatureLogic.isValidDutyBatchFileName("duty.xls") == false)
        #expect(TeamFeatureLogic.isValidDutyBatchFileName("duty.csv") == false)

        #expect(TeamFeatureLogic.isValidDutyBatchYear(2026, currentYear: 2026))
        #expect(TeamFeatureLogic.isValidDutyBatchYear(2027, currentYear: 2026))
        #expect(TeamFeatureLogic.isValidDutyBatchYear(2025, currentYear: 2026) == false)
        #expect(TeamFeatureLogic.isValidDutyBatchYear(2028, currentYear: 2026) == false)
    }

    @Test
    func teamCreationInputsFollowTheServerConstraints() {
        #expect(TeamCreationLogic.isValidName("AB"))
        #expect(TeamCreationLogic.isValidName(String(repeating: "가", count: 20)))
        #expect(TeamCreationLogic.isValidName("A") == false)
        #expect(TeamCreationLogic.isValidName(String(repeating: "A", count: 21)) == false)
        #expect(TeamCreationLogic.isValidDescription(String(repeating: "A", count: 50)))
        #expect(TeamCreationLogic.isValidDescription(String(repeating: "A", count: 51)) == false)
        #expect(TeamCreationLogic.normalizedName("  응급 팀  ") == "응급 팀")
    }

    @Test @MainActor
    func teamCreationRequiresAnAvailableNameBeforePosting() async {
        TeamURLProtocolStub.requestCount = 0
        TeamURLProtocolStub.handler = { request in
            Self.response(request, status: 200, body: #""DUPLICATED""#)
        }
        defer {
            TeamURLProtocolStub.handler = nil
            TeamURLProtocolStub.requestCount = 0
        }

        let viewModel = TeamCreationViewModel(
            repository: TeamRepository(client: makeClient()),
            haptics: DPHapticCenter()
        )
        let created = await viewModel.createTeam(name: "Existing", description: "")

        #expect(created == nil)
        #expect(viewModel.nameCheckResult == .duplicated)
        #expect(TeamURLProtocolStub.requestCount == 1)
    }

    @Test @MainActor
    func teamCreationChecksThenPostsAndReturnsTheCreatedTeam() async throws {
        TeamURLProtocolStub.requestCount = 0
        TeamURLProtocolStub.handler = { request in
            switch (request.httpMethod, request.url?.path) {
            case ("POST", "/api/teams/check"):
                return Self.response(request, status: 200, body: #""OK""#)
            case ("POST", "/api/teams"):
                return Self.response(request, status: 200, body: Self.managedTeamJSON)
            default:
                return Self.response(request, status: 404)
            }
        }
        defer {
            TeamURLProtocolStub.handler = nil
            TeamURLProtocolStub.requestCount = 0
        }

        let viewModel = TeamCreationViewModel(
            repository: TeamRepository(client: makeClient()),
            haptics: DPHapticCenter()
        )
        let created = try #require(
            await viewModel.createTeam(name: "New Team", description: "A team")
        )

        #expect(created.id == 7)
        #expect(created.name == "Team")
        #expect(viewModel.nameCheckResult == .ok)
        #expect(TeamURLProtocolStub.requestCount == 2)
    }

    @Test
    func teamCreationQueuesManagementNavigationUntilTheModalCloses() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(source.contains("@State private var teamManagementDestination: TeamID?"))
        #expect(source.contains("@State private var pendingTeamManagementDestination: TeamID?"))
        #expect(source.contains(".navigationDestination(item: $teamManagementDestination)"))
        #expect(source.contains("pendingTeamManagementDestination = createdTeam.id"))
        #expect(source.contains("TeamNavigationHapticPolicy.automaticManagementNavigation"))
        #expect(source.contains("teamManagementDestination = destination"))

        let creationCompletion = try #require(
            source.range(of: "viewModel.applyCreatedTeam(createdTeam)")
        )
        let completionSource = source[creationCompletion.lowerBound...]
        let completionEnd = try #require(completionSource.range(of: "pendingTeamManagementDestination = createdTeam.id"))
        let routePreparation = completionSource[..<completionEnd.upperBound]
        #expect(routePreparation.contains(".routine") == false)
        #expect(TeamNavigationHapticPolicy.automaticManagementNavigation == .routine)
    }

    @Test
    func teamCreationModalBlocksEveryDismissalPathWhileBusy() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let creationCover = try #require(source.range(of: ".fullScreenCover(isPresented: $teamCreationPresented)"))
        let creationSource = source[creationCover.lowerBound...]

        #expect(creationSource.contains(
            "canDismiss: !teamCreationViewModel.isCreating && !teamCreationFinishing"
        ))
        #expect(creationSource.contains(
            ".interactiveDismissDisabled(teamCreationViewModel.isCreating || teamCreationFinishing)"
        ))
        #expect(creationSource.contains("isFinishing: $teamCreationFinishing"))
    }

    @Test
    func teamCreationFieldsDisableEditingWhileCreatingOrFinishing() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)
        let creationView = try #require(source.range(of: "private struct TeamCreationView"))
        let creationSource = source[creationView.lowerBound...]
        let disabledModifier = ".disabled(viewModel.isCreating || isFinishing)"
        let nameField = try #require(creationSource.range(of: "TextField("))
        let nameFieldEnd = try #require(
            creationSource.range(
                of: ".onChange(of: name)",
                range: nameField.upperBound..<creationSource.endIndex
            )
        )
        let descriptionField = try #require(creationSource.range(of: "TextEditor(text: $description)"))
        let descriptionFieldEnd = try #require(
            creationSource.range(
                of: ".onChange(of: description)",
                range: descriptionField.upperBound..<creationSource.endIndex
            )
        )

        #expect(creationSource[nameField.lowerBound..<nameFieldEnd.lowerBound].contains(disabledModifier))
        #expect(creationSource[descriptionField.lowerBound..<descriptionFieldEnd.lowerBound].contains(disabledModifier))
    }

    @Test
    func limitsAndNormalizesDutyNamesForCompactEditor() {
        #expect(TeamManageModalLogic.limitedDutyName("12345678901") == "1234567890")
        #expect(TeamManageModalLogic.normalizedDutyName("  Day  ") == "Day")
        #expect(TeamManageModalLogic.normalizedDutyName("          Day") == "")
    }

    @Test
    func abbreviationEditorUsesTheThreeCharacterContractWithoutFilteringIMEInput() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        let viewModel = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamViewModel.swift"),
            encoding: .utf8
        )

        #expect(manageView.contains(".textInputAutocapitalization(.never)"))
        #expect(!manageView.contains("uppercaseASCIILetters"))
        #expect(DutyAbbreviation.maximumLength == 3)
        #expect(manageView.contains("team.dutyType.abbreviation.invalid"))
        #expect(viewModel.contains("DutyAbbreviation.normalizeForSubmission(abbreviation)"))
    }

    @Test
    func dutyTypeEditorAlignsNameAndAbbreviationAndMarksOnlyNameRequired() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        let editorStart = try #require(manageView.range(of: "struct TeamDutyTypeEditor"))
        let editor = manageView[editorStart.lowerBound...]
        let catalogData = try Data(contentsOf: root.appending(path: "Dutypark/Resources/Team.xcstrings"))
        let catalog = try #require(JSONSerialization.jsonObject(with: catalogData) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: Any])
        let abbreviationEntry = try #require(strings["team.dutyType.abbreviation.label"] as? [String: Any])
        let localizations = try #require(abbreviationEntry["localizations"] as? [String: Any])
        let korean = try #require(localizations["ko"] as? [String: Any])
        let koreanUnit = try #require(korean["stringUnit"] as? [String: Any])
        let english = try #require(localizations["en"] as? [String: Any])
        let englishUnit = try #require(english["stringUnit"] as? [String: Any])

        #expect(koreanUnit["value"] as? String == "단축어")
        #expect(englishUnit["value"] as? String == "Abbreviation")
        #expect(editor.contains("Text(\"team.dutyType.fields.name\", tableName: \"Team\")"))
        #expect(editor.contains("Circle()"))
        #expect(editor.contains(".fill(DPColor.danger)"))
        #expect(editor.contains("team.dutyType.fields.name.requiredHint"))
        #expect(editor.contains(".lineLimit(1)"))
    }

    @Test
    func teamModalsUseTheSharedHeaderAndCancelOnlyInFormFooters() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )

        func declaration(_ signature: String, in source: String) throws -> Substring {
            let start = try #require(source.range(of: signature))
            let rest = source[start.upperBound...]
            let end = ["\nstruct ", "\nprivate struct "]
                .compactMap { rest.range(of: $0)?.lowerBound }
                .min() ?? rest.endIndex
            return source[start.lowerBound..<end]
        }

        #expect(manageView.contains("teamModalHeader") == false)
        #expect(manageView.contains("team.common.close") == false)
        #expect(teamView.contains("team.common.close") == false)

        func squashed(_ text: some StringProtocol) -> String {
            String(text.filter { !$0.isWhitespace })
        }

        let dutyEditor = try declaration("struct TeamDutyTypeEditor: View", in: manageView)
        #expect(dutyEditor.contains("DPModalHeader("))
        #expect(dutyEditor.contains("isWorking: isSubmitting || viewModel.isWorking"))
        #expect(dutyEditor.contains("onClose: requestDismiss"))
        #expect(squashed(dutyEditor).contains(
            squashed("requestDismiss() } label: { Text(verbatim: teamLocalized(\"team.common.cancel\"))")
        ))

        let memberSearch = try declaration("private struct TeamMemberSearchView: View", in: manageView)
        #expect(memberSearch.contains("DPModalHeader("))
        #expect(memberSearch.contains("isWorking: viewModel.isWorking"))
        #expect(memberSearch.contains("onClose: dismiss"))
        #expect(memberSearch.contains("} footer: {") == false)

        let batchUpload = try declaration("private struct TeamBatchUploadView: View", in: manageView)
        #expect(batchUpload.contains("DPModalHeader("))
        #expect(batchUpload.contains("isWorking: viewModel.isWorking"))
        #expect(batchUpload.contains("onClose: requestDismiss"))
        #expect(squashed(batchUpload).contains(
            squashed("requestDismiss() } label: { Text(verbatim: teamLocalized(\"team.common.cancel\"))")
        ))

        let scheduleEditor = try declaration("private struct TeamScheduleEditor: View", in: teamView)
        #expect(scheduleEditor.contains("DPModalHeader("))
        #expect(scheduleEditor.contains("onClose: requestDismiss"))
        #expect(squashed(scheduleEditor).contains(
            squashed("requestDismiss() } label: { Text(verbatim: teamLocalized(\"team.common.cancel\"))")
        ))

        let creation = try declaration("private struct TeamCreationView: View", in: teamView)
        #expect(creation.contains("DPModalHeader("))
        #expect(creation.contains("isCloseDisabled: viewModel.isCreating || isFinishing"))
        #expect(creation.contains("onClose: dismiss"))
        #expect(squashed(creation).contains(
            squashed("dismiss() } label: { Text(\"team.create.cancel\", tableName: \"Team\")")
        ))
    }

    @Test
    func choosesTeamModalDismissBehaviorForPristineDirtyAndBusyStates() {
        #expect(TeamModalInteractionState().dismissDecision == .dismiss)
        #expect(TeamModalInteractionState(isDirty: true).dismissDecision == .confirmDiscard)
        #expect(
            TeamModalInteractionState(isDirty: true, isWorking: true).dismissDecision == .blocked
        )
    }

    @Test
    func closesConfirmationOnlyAfterSuccessfulRequest() {
        #expect(TeamManageModalLogic.shouldDismissConfirmation(didSucceed: true))
        #expect(TeamManageModalLogic.shouldDismissConfirmation(didSucceed: false) == false)
    }

    @Test
    func blocksDuplicateTeamConfirmationSubmissionsWhileWorkIsInFlight() {
        #expect(TeamConfirmationSubmissionPolicy.canSubmit(isSubmitting: false, isWorking: false))
        #expect(!TeamConfirmationSubmissionPolicy.canSubmit(isSubmitting: true, isWorking: false))
        #expect(!TeamConfirmationSubmissionPolicy.canSubmit(isSubmitting: false, isWorking: true))
    }

    @Test
    func dutyTypeVisibilityActionsUseTheCentralConfirmationFlow() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamManageView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(source.contains("present(.setDutyTypeVisibility(dutyType), emitRoutineHaptic: false)"))
        #expect(source.contains("Task { await viewModel.toggleVisibility(dutyType) }") == false)
        #expect(source.contains("case .setDutyTypeVisibility(let dutyType):"))
        #expect(source.contains("team.dutyType.messages.hideConfirm"))
        #expect(source.contains("team.dutyType.messages.restoreConfirm"))
        #expect(source.contains("await viewModel.toggleVisibility(dutyType)"))
    }

    @Test
    func teamManageActionsUseRoleIconAndMatchTheActualDutyBadgeStyle() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )

        #expect(manageView.contains("person.crop.circle.badge.checkmark"))
        #expect(manageView.contains("TeamDutyTypeBadge("))
        #expect(manageView.contains("accessory: .edit"))
        #expect(manageView.contains(".accessibilityHint(Text(\"team.dutyType.actions.edit\", tableName: \"Team\"))"))
        #expect(manageView.contains("color.opacity(0.78)") == false)
        #expect(teamView.contains("TeamDutyTypeBadge("))
        #expect(teamView.contains("nonisolated struct TeamDutyTypeBadge"))
        #expect(teamView.contains("accessory: .memberCount(shift.members.count)"))
        #expect(teamView.contains("case .edit:\n                Image(systemName: \"pencil\")"))
        #expect(teamView.contains("enum TeamVisualStyle"))
        #expect(teamView.contains("static func foregroundColor(on hex: String?)"))
    }

    @Test
    func teamManagementConfirmationsUseTheCenteredSharedPanel() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamManageView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(!source.contains("TeamActionConfirmationModal"))
        #expect(!source.contains(".confirmationDialog("))
        #expect(source.components(separatedBy: ".alert(").count - 1 == 4)
        #expect(source.contains("DPConfirmationPanel("))
        #expect(source.contains("dpConfirmation("))
    }

    @Test
    func bothTeamModalsShareASingleDiscardConfirmation() throws {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Dutypark/Features/Team/TeamManageView.swift")
        let source = try String(contentsOf: sourceURL, encoding: .utf8)

        #expect(source.components(separatedBy: "TeamConfirmationCopyKind.discardChanges.title()").count - 1 == 1)
        #expect(source.contains("team.modal.discard.continue") == false)
        #expect(
            source.components(separatedBy: ".teamDiscardConfirmation(isPresented:").count - 1 == 2
        )
    }

    @Test
    func teamConfirmationsAskAboutTheTargetWithShortVerbsAndCancel() throws {
        let expected: [TeamConfirmationCopyKind: (koTitle: String, koConfirm: String, enTitle: String, enConfirm: String)] = [
            .removeMember: ("팀원을 제외할까요?", "제외", "Remove this member?", "Remove"),
            .assignManager: ("매니저로 지정할까요?", "지정", "Make this member a manager?", "Assign"),
            .revokeManager: ("매니저 권한을 해제할까요?", "해제", "Remove the manager role?", "Remove"),
            .resetAdmin: ("팀 대표 권한을 초기화할까요?", "초기화", "Reset the team lead?", "Reset"),
            .transferAdmin: ("팀 대표를 위임할까요?", "위임", "Transfer the team lead?", "Transfer"),
            .hideDutyType: ("근무 유형을 숨길까요?", "숨기기", "Hide this duty type?", "Hide"),
            .restoreDutyType: ("근무 유형을 복원할까요?", "복원", "Restore this duty type?", "Restore"),
            .addMember: ("팀원을 초대할까요?", "초대", "Invite this member?", "Invite"),
            .deleteSchedule: ("팀 일정을 삭제할까요?", "삭제", "Delete this team schedule?", "Delete"),
            .leaveTeam: ("팀에서 나갈까요?", "나가기", "Leave the team?", "Leave"),
            .discardChanges: ("변경 사항을 버릴까요?", "버리기", "Discard changes?", "Discard"),
        ]

        #expect(Set(expected.keys) == Set(TeamConfirmationCopyKind.allCases))
        for kind in TeamConfirmationCopyKind.allCases {
            let copy = try #require(expected[kind])
            #expect(kind.title(locale: .korean) == copy.koTitle, "\(kind)")
            #expect(kind.confirmTitle(locale: .korean) == copy.koConfirm, "\(kind)")
            #expect(kind.cancelTitle(locale: .korean) == "취소", "\(kind)")
            #expect(kind.title(locale: .english) == copy.enTitle, "\(kind)")
            #expect(kind.confirmTitle(locale: .english) == copy.enConfirm, "\(kind)")
            #expect(kind.cancelTitle(locale: .english) == "Cancel", "\(kind)")
        }
    }

    @Test
    func teamFieldsShowValidationOnlyAfterEditAndBlurOrClear() {
        var fields = TeamTouchedFields<String>()
        #expect(fields.showsInvalid("name", isInvalid: true) == false)

        // Leaving a field the user never edited does not mark it.
        fields.focusChanged(from: "name", to: "description")
        #expect(fields.showsInvalid("name", isInvalid: true) == false)

        // Typing alone is not enough; the field must lose focus.
        fields.edited("name", value: "A")
        #expect(fields.showsInvalid("name", isInvalid: true) == false)
        fields.focusChanged(from: "name", to: nil)
        #expect(fields.showsInvalid("name", isInvalid: true))
        #expect(fields.showsInvalid("name", isInvalid: false) == false)

        // Clearing a field marks it immediately.
        fields.edited("description", value: "")
        #expect(fields.showsInvalid("description", isInvalid: true))

        fields.reset()
        #expect(fields.showsInvalid("name", isInvalid: true) == false)
        #expect(fields.showsInvalid("description", isInvalid: true) == false)
    }

    @Test @MainActor
    func failedMemberSearchReplacesTheResultsWithARetryableErrorState() async {
        TeamURLProtocolStub.handler = { request in Self.response(request, status: 503) }
        defer { TeamURLProtocolStub.handler = nil }
        let viewModel = TeamMemberSearchViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        viewModel.keyword = "김듀"

        await viewModel.search(resetPage: true)

        #expect(viewModel.searchFailed)
        #expect(viewModel.showsError == false)

        TeamURLProtocolStub.handler = { request in
            Self.response(
                request,
                status: 200,
                body: #"{"content":[],"totalPages":1,"totalElements":0,"last":true,"first":true,"size":5,"number":0,"numberOfElements":0,"empty":true}"#
            )
        }
        await viewModel.search(resetPage: true)

        #expect(viewModel.searchFailed == false)
    }

    @Test @MainActor
    func failedDutyTypeSaveMovesItsErrorInlineAndClearsTheScreenAlert() async {
        TeamURLProtocolStub.handler = { request in Self.successfulTeamLoadResponse(request) }
        defer { TeamURLProtocolStub.handler = nil }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        await viewModel.load()
        TeamURLProtocolStub.handler = { request in Self.response(request, status: 503) }

        await viewModel.saveDutyType(name: "새 근무", color: "#123456")

        #expect(viewModel.showsError)
        let message = viewModel.takeInlineError()
        #expect(message == teamLocalized("team.common.error"))
        #expect(viewModel.showsError == false)
        #expect(viewModel.errorMessage == nil)
    }

    @Test
    func teamModalSaveFailuresAreShownInlineAboveTheFooterButtons() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        func squashed(_ text: some StringProtocol) -> String {
            String(text.filter { !$0.isWhitespace })
        }
        let inlineFooter = squashed(
            "VStack(spacing: DPSpacing.small) { if let saveError { DPInlineErrorMessage(saveError) } HStack(spacing: DPSpacing.small) {"
        )

        #expect(squashed(manageView).components(separatedBy: inlineFooter).count - 1 == 2)
        #expect(squashed(teamView).components(separatedBy: inlineFooter).count - 1 == 1)
        #expect(squashed(teamView).contains(squashed(
            "VStack(spacing: DPSpacing.small) { if let errorMessage = viewModel.errorMessage { DPInlineErrorMessage(errorMessage) } HStack(spacing: DPSpacing.small) {"
        )))
        #expect(teamView.contains("Text(verbatim: errorMessage)\n                    .font(DPTypography.caption)") == false)
        #expect(manageView.contains("} else if viewModel.showsCurrentSearch, viewModel.searchFailed {\n                        DPErrorState("))
    }

    @Test
    func teamModalFootersUseAccentPrimaryOutlineCancelAndNoDarkBand() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let sources = try ["TeamView.swift", "TeamManageView.swift"].map {
            try String(
                contentsOf: root.appending(path: "Dutypark/Features/Team/\($0)"),
                encoding: .utf8
            )
        }
        func squashed(_ text: some StringProtocol) -> String {
            String(text.filter { !$0.isWhitespace })
        }
        let outlineCancel = squashed(
            "Text(verbatim: teamLocalized(\"team.common.cancel\")) .frame(maxWidth: .infinity) } .buttonStyle(DPOutlineButtonStyle())"
        )
        let outlineCreationCancel = squashed(
            "Text(\"team.create.cancel\", tableName: \"Team\") .frame(maxWidth: .infinity) } .buttonStyle(DPOutlineButtonStyle())"
        )

        for source in sources {
            #expect(source.contains("DPSuccessButtonStyle") == false)
            #expect(source.contains("DPColor.backgroundFooter") == false)
        }
        let combined = squashed(sources.joined())
        // Duty type editor, batch upload and schedule editor; then team creation.
        #expect(combined.components(separatedBy: outlineCancel).count - 1 == 3)
        #expect(combined.components(separatedBy: outlineCreationCancel).count - 1 == 1)
        #expect(combined.contains(squashed("DPSecondaryButtonStyle()) .disabled(!canCheckName)")))
    }

    @Test
    func teamScheduleEditorTitlesNameTheActionAndSavingBlocksDismissal() throws {
        let ko = Locale.korean
        let en = Locale.english
        let add = TeamScheduleEditorCopy.titleKey(isEditing: false)
        let edit = TeamScheduleEditorCopy.titleKey(isEditing: true)
        #expect(AppLocalization.string(add, table: "Team", locale: ko) == "팀 일정 추가")
        #expect(AppLocalization.string(edit, table: "Team", locale: ko) == "팀 일정 수정")
        #expect(AppLocalization.string(add, table: "Team", locale: en) == "Add team schedule")
        #expect(AppLocalization.string(edit, table: "Team", locale: en) == "Edit team schedule")

        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        let start = try #require(teamView.range(of: "struct TeamScheduleEditor: View"))
        let rest = teamView[start.upperBound...]
        let end = ["\nstruct ", "\nprivate struct "]
            .compactMap { rest.range(of: $0)?.lowerBound }
            .min() ?? rest.endIndex
        let editor = teamView[start.lowerBound..<end]
        #expect(editor.contains(".teamDiscardConfirmation("))
        #expect(editor.contains("if viewModel.isWorking {"))
        #expect(editor.contains("ProgressView()"))
        #expect(teamView.contains("canDismiss: !scheduleEditorInteraction.isWorking"))
        #expect(teamView.contains(".interactiveDismissDisabled(scheduleEditorInteraction.isWorking)"))
    }

    @Test
    func teamDisplayDatesUseTheSharedDisplayFormat() {
        let utc = TimeZone(identifier: "UTC")!
        #expect(TeamDisplayDate.day(year: 2026, month: 4, day: 8, locale: .korean, timeZone: utc) == "2026.04.08 (수)")
        #expect(TeamDisplayDate.day(year: 2026, month: 4, day: 8, locale: .english, timeZone: utc) == "2026.04.08 (Wed)")
        #expect(
            TeamDisplayDate.scheduleRange(
                start: "2026-04-08T00:00:00",
                end: "2026-04-10T23:59:59",
                locale: .korean,
                timeZone: utc
            ) == "2026.04.08 (수) – 2026.04.10 (금)"
        )
    }

    @Test @MainActor
    func teamMonthPickerUsesTheSharedModalWithCompactMonthLabels() throws {
        let korean = TeamMonthPickerCopy.labels(locale: .korean)
        let english = TeamMonthPickerCopy.labels(locale: .english)
        #expect(korean.title == "연월 선택")
        #expect(korean.cancel == "취소")
        #expect(korean.currentMonth == "이번 달")
        #expect(korean.month(9) == "9월")
        // A short grid label, never the full "September".
        #expect(english.month(9) == "9")
        #expect(english.currentMonth == "This month")

        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        #expect(teamView.contains("DPMonthPickerModal("))
        #expect(teamView.contains("DPYearMonthPicker(") == false)
        #expect(teamView.contains(".sheet(isPresented: $monthPickerPresented)") == false)
        #expect(teamView.contains("identifierPrefix: \"team.calendar.monthPicker\""))
        #expect(teamView.contains("onCurrentMonth: { await viewModel.goToToday(emitFeedback: false) }"))
        #expect(teamView.contains("withoutPresentationAnimation { monthPickerPresented = true }"))
    }

    @Test
    func teamManageUsesTheStandardNavigationBarSectionTitlesAndRoleBadges() throws {
        #expect(TeamManageCopy.title(teamName: "관리팀", locale: .korean) == "관리팀 관리")
        #expect(TeamManageCopy.title(teamName: "Ops", locale: .english) == "Manage Ops")

        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        #expect(manageView.contains(".navigationTitle(TeamManageCopy.title(teamName: viewModel.team?.name))"))
        #expect(manageView.contains(".navigationBarBackButtonHidden(true)") == false)
        #expect(manageView.contains("func manageHeader") == false)
        // No dark header or section band; the member search button is accent like the others.
        #expect(manageView.contains("DPColor.surfaceStrong") == false)
        #expect(manageView.contains("systemImage: \"trash\"") == false)
        #expect(manageView.contains("DPDestructiveButtonStyle()") == false)
        #expect(manageView.contains("if member.isManager { managerBadge }"))
        #expect(manageView.contains("DPHapticCenter.shared.emit(.warning)\n                                present(.removeMember(id))"))

        // No team: the standard empty state, without the dark title band.
        #expect(teamView.contains("private var noTeamState: some View {\n        ContentUnavailableView {"))
        #expect(teamView.contains("team.view.calendar.title") == false)
        // The team name is a plain title, not a chip.
        let chipStart = try #require(teamView.range(of: "private func teamNameChip(_ team: TeamDTO) -> some View {"))
        let chip = teamView[chipStart.lowerBound...].prefix(900)
        #expect(chip.contains("Capsule()") == false)
        #expect(chip.contains(".background(") == false)
        #expect(chip.contains(".accessibilityAddTraits(.isHeader)"))
        // A name too long for one line wraps, so it can be read in full.
        #expect(chip.contains("ViewThatFits(in: .horizontal)"))
        #expect(chip.contains(".lineLimit(3)"))
    }

    @Test
    func memberSearchAddPillStaysOnOneLine() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        #expect(manageView.contains(
            ".font(DPFont.light(size: 14, relativeTo: .subheadline))\n                    .foregroundStyle(member.teamId == nil ? DPColor.textOnDark : DPColor.textMuted)\n                    .lineLimit(1)\n                    .minimumScaleFactor(0.8)"
        ))
    }

    @Test
    func managerReleaseMessageMatchesItsReleaseTitleAndButton() {
        let korean = AppLocalization.format(
            "team.manage.messages.unassignManagerConfirm",
            table: "Team",
            arguments: ["김듀티"],
            locale: .korean
        )
        let english = AppLocalization.format(
            "team.manage.messages.unassignManagerConfirm",
            table: "Team",
            arguments: ["Kim"],
            locale: .english
        )
        #expect(korean == "김듀티님의 매니저 권한을 해제합니다.")
        #expect(english == "Kim will no longer be a team manager.")
        #expect(korean.contains("취소") == false)

        let manager: [String: (ko: String, en: String)] = [
            "team.manage.actions.revokeManager": ("매니저 해제", "Remove manager"),
            "team.manage.messages.unassignManagerSuccess": ("매니저 권한이 해제되었습니다.", "Manager permissions removed."),
            "team.manage.messages.unassignManagerFailed": ("매니저 권한 해제에 실패했습니다.", "Couldn't remove manager permissions."),
        ]
        for (key, copy) in manager {
            #expect(AppLocalization.string(key, table: "Team", locale: .korean) == copy.ko, "\(key)")
            #expect(AppLocalization.string(key, table: "Team", locale: .english) == copy.en, "\(key)")
        }
    }

    @Test
    func teamConfirmationPresentationsTakeTheirCopyFromTheSharedKinds() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )

        #expect(teamView.contains("TeamConfirmationCopyKind.deleteSchedule.title()"))
        #expect(teamView.contains("TeamConfirmationCopyKind.leaveTeam.title()"))
        #expect(manageView.contains("action.copyKind.title()"))
        #expect(manageView.contains("action.copyKind.confirmTitle()"))
        #expect(manageView.contains("TeamConfirmationCopyKind.addMember.title()"))
        // Titles must not reuse the row action labels, which are not questions.
        #expect(teamView.contains("title: teamLocalized(\"team.view.actions.deleteSchedule\")") == false)
        #expect(manageView.contains("title: teamLocalized(\"team.memberSearch.add\")") == false)
    }

    @Test @MainActor
    func dutyTypeVisibilityConfirmationMutatesLocallyWithOneRequestPerConfirmation() async throws {
        TeamURLProtocolStub.handler = { request in
            Self.successfulTeamLoadResponse(request)
        }
        let viewModel = TeamManageViewModel(
            teamID: 7,
            repository: TeamRepository(client: makeClient())
        )
        await viewModel.load()
        TeamURLProtocolStub.visibilityRequestCount = 0
        TeamURLProtocolStub.handler = { request in
            if request.httpMethod == "PATCH",
               request.url?.path == "/api/teams/manage/7/duty-types/11/visibility" {
                TeamURLProtocolStub.visibilityRequestCount += 1
                return Self.response(request, status: 204)
            }
            return Self.response(request, status: 503)
        }

        let visibleDuty = try #require(viewModel.team?.dutyTypes.first { $0.id == 11 })
        let didHide = await viewModel.toggleVisibility(visibleDuty)

        #expect(didHide)
        #expect(TeamURLProtocolStub.visibilityRequestCount == 1)
        #expect(viewModel.team?.dutyTypes.first { $0.id == 11 }?.hidden == true)
        let hiddenDuty = try #require(viewModel.team?.dutyTypes.first { $0.id == 11 })
        let didRestore = await viewModel.toggleVisibility(hiddenDuty)

        #expect(didRestore)
        #expect(TeamURLProtocolStub.visibilityRequestCount == 2)
        #expect(viewModel.team?.dutyTypes.first { $0.id == 11 }?.hidden == false)
        TeamURLProtocolStub.handler = nil
        TeamURLProtocolStub.visibilityRequestCount = 0
    }

    @Test
    func detectsDuplicateDutyNamesWhileExcludingEditedRow() {
        let defaultDuty = DutyTypeDTO(
            id: nil,
            teamId: 7,
            name: "Off",
            position: -1,
            color: "#FFB3BA",
            hidden: false
        )
        let day = dutyType(id: 1, hidden: false)
        let night = DutyTypeDTO(
            id: 2,
            teamId: 7,
            name: "Night",
            position: 2,
            color: "#112233",
            hidden: false
        )
        let dutyTypes = [defaultDuty, day, night]

        #expect(
            TeamManageModalLogic.hasDuplicateDutyName(
                "Night",
                editingID: 1,
                editingDefaultDuty: false,
                dutyTypes: dutyTypes
            )
        )
        #expect(
            TeamManageModalLogic.hasDuplicateDutyName(
                day.name,
                editingID: 1,
                editingDefaultDuty: false,
                dutyTypes: dutyTypes
            ) == false
        )
        #expect(
            TeamManageModalLogic.hasDuplicateDutyName(
                "Off",
                editingID: nil,
                editingDefaultDuty: true,
                dutyTypes: dutyTypes
            ) == false
        )
    }

    private func dutyType(id: DutyTypeID?, hidden: Bool) -> DutyTypeDTO {
        DutyTypeDTO(
            id: id,
            teamId: 7,
            name: id.map { "Duty \($0)" } ?? "Off",
            position: Int(id ?? 0),
            color: "#112233",
            hidden: hidden
        )
    }

    private func managedTeam(adminID: MemberID?, members: [TeamMemberDTO]) -> TeamDTO {
        TeamDTO(
            id: 7,
            name: "Team",
            description: nil,
            dutyTypes: [],
            members: members,
            createdDate: LocalDateTimeValue(rawValue: "2026-08-12T00:00:00"),
            lastModifiedDate: LocalDateTimeValue(rawValue: "2026-08-12T00:00:00"),
            adminId: adminID,
            adminName: nil,
            dutyBatchTemplate: nil
        )
    }

    private func schedule(content: String, start: Date, end: Date) -> TeamScheduleDraft {
        TeamScheduleDraft(
            id: nil,
            content: content,
            description: "",
            startDate: start,
            endDate: end
        )
    }

    private func makeClient() -> APIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TeamURLProtocolStub.self]
        return APIClient(
            baseURL: URL(string: "https://dutypark.test/api/")!,
            session: URLSession(configuration: configuration)
        )
    }

    private static func response(
        _ request: URLRequest,
        status: Int,
        body: String = ""
    ) -> (HTTPURLResponse, Data) {
        (
            HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: nil,
                headerFields: nil
            )!,
            Data(body.utf8)
        )
    }

    private static func successfulTeamLoadResponse(
        _ request: URLRequest
    ) -> (HTTPURLResponse, Data) {
        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
        let month = Int(components?.queryItems?.first { $0.name == "month" }?.value ?? "8") ?? 8
        let year = Int(components?.queryItems?.first { $0.name == "year" }?.value ?? "2026") ?? 2026
        switch request.url?.path {
        case "/api/calendar":
            return response(
                request,
                status: 200,
                body: "[{\"year\":\(year),\"month\":\(month),\"day\":12},{\"year\":\(year),\"month\":\(month),\"day\":13}]"
            )
        case "/api/teams/my":
            return response(
                request,
                status: 200,
                body: "{\"year\":\(year),\"month\":\(month),\"team\":\(managedTeamJSON),\"teamDays\":[],\"isTeamManager\":true}"
            )
        case "/api/teams/schedules", "/api/holidays":
            return response(request, status: 200, body: "[[],[]]")
        case "/api/duty", "/api/teams/shift":
            return response(request, status: 200, body: "[]")
        case "/api/teams/manage/7":
            return response(request, status: 200, body: managedTeamJSON)
        case "/api/duty_batch/templates":
            return response(request, status: 200, body: "[]")
        default:
            return response(request, status: 404)
        }
    }

    private static func fullMonthTeamLoadResponse(_ request: URLRequest) -> (HTTPURLResponse, Data) {
        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
        let month = Int(components?.queryItems?.first { $0.name == "month" }?.value ?? "8") ?? 8
        let year = Int(components?.queryItems?.first { $0.name == "year" }?.value ?? "2026") ?? 2026
        if request.url?.path == "/api/calendar" {
            let days = CalendarDateSupport.placeholderCells(year: year, month: month).map {
                TeamDayDTO(year: $0.year, month: $0.month, day: $0.day)
            }
            return response(request, status: 200, body: String(decoding: try! JSONEncoder().encode(days), as: UTF8.self))
        }
        if request.url?.path == "/api/teams/schedules" || request.url?.path == "/api/holidays" {
            return response(request, status: 200, body: "[" + Array(repeating: "[]", count: 42).joined(separator: ",") + "]")
        }
        return successfulTeamLoadResponse(request)
    }

    private static var managedTeamJSON: String {
        ##"{"id":7,"name":"Team","description":null,"dutyTypes":[{"id":null,"teamId":7,"name":"Off","position":-1,"color":"#112233","hidden":false},{"id":11,"teamId":7,"name":"Day","position":0,"color":"#445566","hidden":false}],"members":[{"id":1,"name":"Manager","email":"manager@example.com","isManager":true,"isAdmin":true,"hasProfilePhoto":false,"profilePhotoVersion":0},{"id":3,"name":"Member","email":"member@example.com","isManager":false,"isAdmin":false,"hasProfilePhoto":false,"profilePhotoVersion":0}],"createdDate":"2026-08-12T00:00:00","lastModifiedDate":"2026-08-12T00:00:00","adminId":1,"adminName":"Manager","dutyBatchTemplate":null}"##
    }

    private static func date(year: Int, month: Int, day: Int) -> Date? {
        Calendar(identifier: .gregorian).date(
            from: DateComponents(year: year, month: month, day: day)
        )
    }

    // MARK: Copy and form styles

    @Test @MainActor
    func shiftMemberCountUsesEnglishPluralVariations() {
        #expect(TeamLocalization.shiftMemberCount(1, locale: .english) == "1 person")
        #expect(TeamLocalization.shiftMemberCount(0, locale: .english) == "0 people")
        #expect(TeamLocalization.shiftMemberCount(1, locale: .korean) == "1명")
    }

    @Test
    func dutyTypeVisibilityMessagesQuoteTheNameLikeTheCalendarConfirmations() {
        let hideKo = AppLocalization.format(
            "team.dutyType.messages.hideConfirm", table: "Team", arguments: ["주간"], locale: .korean
        )
        let restoreKo = AppLocalization.format(
            "team.dutyType.messages.restoreConfirm", table: "Team", arguments: ["야간"], locale: .korean
        )
        let hideEn = AppLocalization.format(
            "team.dutyType.messages.hideConfirm", table: "Team", arguments: ["Day"], locale: .english
        )
        let restoreEn = AppLocalization.format(
            "team.dutyType.messages.restoreConfirm", table: "Team", arguments: ["Night"], locale: .english
        )
        #expect(hideKo == "\"주간\" 근무 유형을 숨길까요? 과거 근무 기록은 유지됩니다.")
        #expect(restoreKo == "\"야간\" 근무 유형을 다시 사용할까요?")
        #expect(hideEn.contains("\"Day\""))
        #expect(restoreEn.contains("\"Night\""))
        for message in [hideKo, restoreKo, hideEn, restoreEn] {
            #expect(!message.contains("[") && !message.contains("]"))
        }
        // The calendar's delete confirmations are the reference for the quote characters.
        let calendar = AppLocalization.format(
            "calendar.dday.delete.confirm.message", table: "Calendar", arguments: ["주간"], locale: .korean
        )
        #expect(calendar.hasPrefix("\"주간\" "))
    }

    @Test
    func teamCopyFollowsTheSharedCopyStyle() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Dutypark/Resources/Team.xcstrings")
        let catalog = try #require(
            try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        )
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        func values(_ localization: Any?) -> [String] {
            guard let localization = localization as? [String: Any] else { return [] }
            if let unit = localization["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
                return [value]
            }
            let variations = localization["variations"] as? [String: Any] ?? [:]
            return variations.values.flatMap { ($0 as? [String: Any] ?? [:]).values.flatMap { values($0) } }
        }
        let shared = ["...", "“", "”", "[%"]
        let koreanOnly = ["시겠습니까", "해주세요", "해보세요", "할일", "진행중", "이번달", "전체공개", "변경사항"]
        for (key, entry) in strings {
            let localizations = entry["localizations"] as? [String: Any] ?? [:]
            for value in values(localizations["ko"]) {
                for banned in shared + koreanOnly {
                    #expect(!value.contains(banned), "\(key) ko: \(value)")
                }
            }
            for value in values(localizations["en"]) {
                for banned in shared {
                    #expect(!value.contains(banned), "\(key) en: \(value)")
                }
            }
        }
    }

    @Test
    func teamScheduleFormLabelsMatchThePersonalScheduleEditor() {
        let pairs = [
            ("team.view.schedule.form.contentLabel", "calendar.schedule.content"),
            ("team.view.schedule.form.descriptionLabel", "calendar.schedule.description"),
            ("team.view.schedule.form.startDate", "calendar.schedule.start"),
            ("team.view.schedule.form.endDate", "calendar.schedule.end"),
        ]
        for locale in [Locale.korean, Locale.english] {
            for (teamKey, calendarKey) in pairs {
                #expect(
                    AppLocalization.string(teamKey, table: "Team", locale: locale)
                        == AppLocalization.string(calendarKey, table: "Calendar", locale: locale)
                )
            }
        }
    }

    @Test
    func teamScheduleEditorUsesTheSharedDateFieldAndLabelColumn() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        let start = try #require(teamView.range(of: "private struct TeamScheduleEditor: View {"))
        let end = try #require(teamView.range(of: "nonisolated enum TeamScheduleEditorCopy"))
        let editor = String(teamView[start.lowerBound..<end.lowerBound])
        #expect(editor.contains("DatePicker(") == false)
        #expect(editor.components(separatedBy: "DPDateField(").count - 1 == 1)
        #expect(editor.contains("mode: .range(anchor: startDay)"))
        #expect(editor.contains("TeamScheduleEditorLayout.labelWidth(locale: AppLocalization.locale)"))
        #expect(editor.contains("CalendarVisualLogic.formRowContentInset(labelWidth: rowLabelWidth)"))
        #expect(editor.contains(".font(DPFont.light(size: 13, relativeTo: .subheadline))"))
        #expect(editor.contains("DPTypography.label") == false)
    }

    /// The team editor has only short labels, so the personal editor's English column (sized
    /// for "Attachments") left a wide gap and squeezed the title placeholder into "Enter a schedule…".
    /// The team column hugs its own longest label with the same few points of slack the personal
    /// column leaves after its longest one, and the title placeholder then fits on iPhone 13 mini.
    @Test @MainActor
    func teamScheduleEditorLabelColumnHugsItsLabelsAndTheTitlePlaceholderFits() throws {
        let labelFont = try #require(UIFont(name: DPFont.lightPostScriptName, size: 13))
        let fieldFont = try #require(UIFont(name: DPFont.lightPostScriptName, size: 15))
        func width(_ text: String, _ font: UIFont) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width
        }
        let labelKeys = [
            "team.view.schedule.form.contentLabel",
            "team.view.schedule.form.descriptionLabel",
            "team.view.schedule.form.startDate",
            "team.view.schedule.form.endDate",
        ]
        for locale in [Locale.korean, Locale.english] {
            let column = TeamScheduleEditorLayout.labelWidth(locale: locale)
            let widest = labelKeys
                .map { width(AppLocalization.string($0, table: "Team", locale: locale), labelFont) }
                .max() ?? 0
            #expect(widest <= column, "\(locale.identifier)")
            #expect(column - widest <= 6, "\(locale.identifier): \(column) for \(widest)")
            #expect(column <= CalendarVisualLogic.formLabelWidth(locale: locale))

            // iPhone 13 mini: the modal panel, the form padding, the label column and its gap,
            // the input chrome and the trailing room the "0/50" counter keeps.
            let panel: CGFloat = 375 - 32
            let field = panel - DPSpacing.compact * 2
                - CalendarVisualLogic.formRowContentInset(labelWidth: column)
            let textRoom = field - DPChrome.inputHorizontalPadding * 2 - 54
            let placeholder = AppLocalization.string(
                "team.view.schedule.form.contentPlaceholder", table: "Team", locale: locale
            )
            #expect(width(placeholder, fieldFont) <= textRoom, "\(locale.identifier): \(placeholder)")
        }
    }

    /// Submitting a search puts the keyboard away so the results are not hidden behind it.
    @Test
    func memberSearchSubmitDismissesTheKeyboard() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        let start = try #require(manageView.range(of: "private var searchPanel: some View {"))
        let panel = String(manageView[start.lowerBound...].prefix(2_000))
        #expect(panel.contains(".onSubmit { submitSearch() }"))
        #expect(panel.contains(".disabled(!viewModel.canSearch)"))
        #expect(panel.components(separatedBy: "submitSearch()").count - 1 == 2)
        let submit = try #require(manageView.range(of: "private func submitSearch() {"))
        let body = String(manageView[submit.lowerBound...].prefix(200))
        #expect(body.contains("guard viewModel.canSearch else { return }"))
        #expect(body.contains("focusedField = nil"))
        #expect(body.contains("await viewModel.search(resetPage: true)"))
    }

    @Test
    func dutyGroupCardsUseTheStandardHairlineCardBorder() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let teamView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )
        let start = try #require(teamView.range(of: "private var shiftList: some View {"))
        let end = try #require(teamView.range(of: "private struct TeamMemberAvatar: View {"))
        let shiftList = String(teamView[start.lowerBound..<end.lowerBound])
        #expect(shiftList.contains("lineWidth: 2") == false)
        #expect(shiftList.contains("? 2 : 1") == false)
        #expect(shiftList.contains("DPColor.textPrimary") == false)
        #expect(shiftList.contains(".stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)"))
    }

    @Test
    func teamManageControlsFollowTheSharedFormAndButtonStyles() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let manageView = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Team/TeamManageView.swift"),
            encoding: .utf8
        )
        // Menus show the value in the text colour with a chevron, never the tinted system label.
        #expect(manageView.contains(".pickerStyle(.menu)") == false)
        #expect(manageView.components(separatedBy: "teamMenuLabel(").count - 1 >= 3)
        #expect(manageView.contains("Image(systemName: \"chevron.up.chevron.down\")"))
        // Both section add actions share one style.
        #expect(manageView.contains("secondary: true") == false)
        #expect(manageView.contains("secondary ? DPColor.backgroundTertiary") == false)
        // The member search button is the accent primary, like the other search buttons.
        #expect(manageView.contains("DPColor.surfaceStrong") == false)
        let searchStart = try #require(manageView.range(of: "Image(systemName: \"magnifyingglass\")"))
        let searchTail = manageView[searchStart.lowerBound...].prefix(400)
        #expect(searchTail.contains(".buttonStyle(DPPrimaryButtonStyle())"))
        // Result row actions get a real touch target inside their own background.
        let rowStart = try #require(manageView.range(of: "private func memberRow("))
        let row = manageView[rowStart.lowerBound...].prefix(2200)
        #expect(row.contains(".controlSize(.small)") == false)
        #expect(row.contains(".frame(minHeight: DPSize.minimumTouchTarget)\n                    .background("))
    }

}

private final class TeamRequestGate: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var started = false

    var hasStarted: Bool { lock.withLock { started } }

    func waitForRelease() {
        lock.withLock { started = true }
        semaphore.wait()
    }

    func release() { semaphore.signal() }
}

private final class TeamRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storedRequests: [URLRequest] = []

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return storedRequests
    }

    func record(_ request: URLRequest) {
        lock.lock()
        storedRequests.append(request)
        lock.unlock()
    }
}

private final class TeamURLProtocolStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var visibilityRequestCount = 0
    nonisolated(unsafe) static var requestCount = 0
    nonisolated(unsafe) static var calendarRequestCount = 0
    nonisolated(unsafe) static var calendarRequestsByMonth: [Int: Int] = [:]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // A cancelled request can reach startLoading after its test returned and cleared the handler.
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        Self.requestCount += 1
        if request.url?.path == "/api/calendar" {
            Self.calendarRequestCount += 1
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems
            if let value = query?.first(where: { $0.name == "month" })?.value,
               let month = Int(value) {
                Self.calendarRequestsByMonth[month, default: 0] += 1
            }
        }
        let (response, data) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
