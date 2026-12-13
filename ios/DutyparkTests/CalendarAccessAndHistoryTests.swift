import Foundation
import Testing
@testable import Dutypark

/// Another member's calendar can be refused by visibility, and a member who left their
/// team keeps their own past duties. A refusal must read as a refusal rather than a failed
/// load, and neither case may show data the viewer is not allowed to see.
@MainActor
struct CalendarAccessAndHistoryTests {
    private static let friendsOnly = APIError.server(status: 403, code: "member.visibility.friendsOnly")
    private static let forbidden = APIError.server(status: 403, code: "member.visibility.forbidden")

    // MARK: - Access denial

    @Test func onlyTheTwoVisibilityCodesAreDenials() {
        #expect(CalendarAccessDenial(error: Self.friendsOnly) == .friendsOnly)
        #expect(CalendarAccessDenial(error: Self.forbidden) == .forbidden)
        #expect(CalendarAccessDenial(error: APIError.serverWithDetails(
            status: 403,
            code: "member.visibility.friendsOnly",
            details: APIErrorDetails(remainingAttempts: nil)
        )) == .friendsOnly)
        #expect(CalendarAccessDenial(error: APIError.server(status: 403, code: "auth.forbidden")) == nil)
        #expect(CalendarAccessDenial(error: APIError.server(status: 403, code: nil)) == nil)
        #expect(CalendarAccessDenial(error: APIError.server(status: 404, code: "member.visibility.forbidden")) == nil)
        #expect(CalendarAccessDenial(error: APIError.transport) == nil)
    }

    @Test func aFriendsOnlyRefusalIsADenialNotALoadFailure() async {
        let repository = AccessRepository(memberError: Self.friendsOnly)
        let haptics = DPHapticCenter()
        let model = Self.model(repository: repository, memberID: 2, haptics: haptics)

        await model.load()

        #expect(model.accessDenial == .friendsOnly)
        #expect(model.errorMessage == nil)
        #expect(model.days.isEmpty)
        #expect(model.targetMember == nil)
        #expect(haptics.event == nil)
    }

    @Test func aForbiddenRefusalOffersNoFriendRequest() async {
        let repository = AccessRepository(memberError: Self.forbidden)
        let social = FriendRequestSpy()
        let model = Self.model(repository: repository, memberID: 2, social: social)

        await model.load()
        await model.sendFriendRequestFromAccessDenial()

        #expect(model.accessDenial == .forbidden)
        #expect(model.errorMessage == nil)
        #expect(model.friendRequestState == .idle)
        #expect(await social.sentMemberIDs.isEmpty)
    }

    @Test func aRefusedMonthDropsEverythingAlreadyLoadedForThatMember() async {
        let repository = AccessRepository(dutiesError: Self.friendsOnly)
        let model = Self.model(repository: repository, memberID: 2)

        await model.load()

        #expect(model.accessDenial == .friendsOnly)
        #expect(model.targetMember == nil)
        #expect(model.targetName.isEmpty)
        #expect(model.team == nil)
        #expect(model.days.isEmpty)
        #expect(model.dDays.isEmpty)
        #expect(!model.canManage)
    }

    @Test func aRefusalOnALaterMonthReplacesTheShownMonth() async {
        let repository = AccessRepository()
        let model = Self.model(repository: repository, memberID: 2)
        await model.load()
        #expect(model.days.count == 42)

        await repository.setDutiesError(Self.forbidden)
        await model.changeMonth(by: 1)

        #expect(model.accessDenial == .forbidden)
        #expect(model.days.isEmpty)
        #expect(model.errorMessage == nil)
    }

    @Test func genuineFailuresKeepTheRetryableLoadError() async {
        for error in [APIError.transport, APIError.server(status: 403, code: "auth.forbidden"), APIError.server(status: 500, code: nil)] {
            let model = Self.model(repository: AccessRepository(dutiesError: error), memberID: 2)

            await model.load()

            #expect(model.accessDenial == nil)
            #expect(model.errorMessage == CalendarLocalization.text("calendar.error.load"))
        }
    }

    @Test func myOwnCalendarIsNeverTreatedAsADenial() async {
        let model = Self.model(repository: AccessRepository(ownDutiesError: Self.forbidden), memberID: nil)

        await model.load()

        #expect(model.accessDenial == nil)
        #expect(model.errorMessage == CalendarLocalization.text("calendar.error.load"))
    }

    @Test func sendingAFriendRequestCompletesOnceWithSuccessFeedback() async {
        let social = FriendRequestSpy()
        let haptics = DPHapticCenter()
        let model = Self.model(
            repository: AccessRepository(memberError: Self.friendsOnly),
            memberID: 2,
            social: social,
            haptics: haptics
        )
        await model.load()

        await model.sendFriendRequestFromAccessDenial()
        await model.sendFriendRequestFromAccessDenial()

        #expect(model.friendRequestState == .sent)
        #expect(model.friendRequestErrorMessage == nil)
        #expect(await social.sentMemberIDs == [2])
        #expect(haptics.event?.kind == .success)
        #expect(model.accessDenial == .friendsOnly)
    }

    @Test func repeatedTapsWhileSendingSendOneRequest() async {
        let social = FriendRequestSpy(delay: .milliseconds(200))
        let model = Self.model(
            repository: AccessRepository(memberError: Self.friendsOnly),
            memberID: 2,
            social: social
        )
        await model.load()

        let first = Task { await model.sendFriendRequestFromAccessDenial() }
        for _ in 0..<100 where model.friendRequestState != .sending {
            await Task.yield()
        }
        #expect(model.friendRequestState == .sending)
        await model.sendFriendRequestFromAccessDenial()
        await first.value

        #expect(await social.sentMemberIDs == [2])
        #expect(model.friendRequestState == .sent)
    }

    @Test func anAlreadyPendingRequestShowsAsSentWithoutAnError() async {
        let social = FriendRequestSpy(error: APIError.server(status: 400, code: "friend.request.alreadyRequested"))
        let haptics = DPHapticCenter()
        let model = Self.model(
            repository: AccessRepository(memberError: Self.friendsOnly),
            memberID: 2,
            social: social,
            haptics: haptics
        )
        await model.load()

        await model.sendFriendRequestFromAccessDenial()

        #expect(model.friendRequestState == .sent)
        #expect(model.friendRequestErrorMessage == nil)
        #expect(haptics.event == nil)
    }

    @Test func aFailedRequestCanBeTriedAgain() async {
        let social = FriendRequestSpy(error: APIError.transport)
        let haptics = DPHapticCenter()
        let model = Self.model(
            repository: AccessRepository(memberError: Self.friendsOnly),
            memberID: 2,
            social: social,
            haptics: haptics
        )
        await model.load()

        await model.sendFriendRequestFromAccessDenial()

        #expect(model.friendRequestState == .idle)
        #expect(model.friendRequestErrorMessage == CalendarLocalization.text("social.error.sendFriend", table: "Social"))
        #expect(haptics.event?.kind == .error)

        await social.setError(nil)
        await model.sendFriendRequestFromAccessDenial()

        #expect(model.friendRequestState == .sent)
        #expect(model.friendRequestErrorMessage == nil)
        #expect(await social.sentMemberIDs == [2, 2])
    }

    @Test func alreadyBeingFriendsReloadsTheNowVisibleCalendar() async {
        let repository = AccessRepository(memberError: Self.friendsOnly)
        let social = FriendRequestSpy(error: APIError.server(status: 400, code: "friend.request.alreadyFriend"))
        let model = Self.model(repository: repository, memberID: 2, social: social)
        await model.load()
        await repository.allowAccess()

        await model.sendFriendRequestFromAccessDenial()

        #expect(model.accessDenial == nil)
        #expect(model.days.count == 42)
        #expect(model.friendRequestState == .idle)
    }

    // MARK: - Past duties after leaving a team

    @Test func aTeamlessMemberSeesTheirPastDutiesReadOnly() async {
        let repository = AccessRepository(ownTeamID: nil)
        let model = Self.model(repository: repository, memberID: nil)

        await model.load()

        #expect(model.team == nil)
        #expect(!model.canEditDuty)
        #expect(model.errorMessage == nil)
        #expect(model.dutySummaryDuties == AccessRepository.pastDuties)
        let offDay = model.days.first { $0.cell.date.rawValue == "2026-08-03" }
        #expect(offDay?.duty?.dutyType == "Ward A off")
        #expect(offDay?.duty?.isOff == true)
    }

    @Test func leavingTheTeamKeepsPastDutiesButEndsDutyEditing() async {
        let repository = AccessRepository(ownTeamID: 7)
        let model = Self.model(repository: repository, memberID: nil)
        await model.load()
        #expect(model.canEditDuty)

        await repository.setOwnTeamID(nil)
        await model.refreshIdentityAfterTeamChange()

        #expect(model.team == nil)
        #expect(!model.canEditDuty)
        #expect(model.dutySummaryDuties == AccessRepository.pastDuties)
    }

    @Test func anotherMembersCalendarNeverFallsBackToMyCachedHistory() async {
        let cache = OwnHistoryCache(snapshot: Self.ownHistorySnapshot())
        let model = Self.model(
            repository: AccessRepository(dutiesError: APIError.transport),
            memberID: 2,
            accountID: 1,
            cache: cache
        )

        await model.load()

        #expect(model.days.isEmpty)
        #expect(!model.isShowingCachedData)
        #expect(model.errorMessage == CalendarLocalization.text("calendar.error.load"))
    }

    @Test func aRefusedCalendarNeverShowsMyCachedHistoryOffline() async {
        let cache = OwnHistoryCache(snapshot: Self.ownHistorySnapshot())
        let model = Self.model(
            repository: AccessRepository(memberError: Self.forbidden),
            memberID: 2,
            accountID: 1,
            isOffline: true,
            cache: cache
        )

        await model.load()

        #expect(model.days.isEmpty)
        #expect(!model.isShowingCachedData)
    }

    // MARK: - Helpers

    private static func model(
        repository: AccessRepository,
        memberID: MemberID?,
        accountID: MemberID? = nil,
        isOffline: Bool = false,
        social: FriendRequestSpy? = nil,
        haptics: DPHapticCenter = DPHapticCenter(),
        cache: OwnHistoryCache? = nil
    ) -> CalendarViewModel {
        CalendarViewModel(
            repository: repository,
            socialRepository: social ?? FriendRequestSpy(),
            now: CalendarDateSupport.calendar.date(from: DateComponents(year: 2026, month: 8, day: 12))!,
            memberID: memberID,
            accountID: accountID,
            isOffline: isOffline,
            hapticCenter: haptics,
            cache: cache ?? OwnHistoryCache(),
            outbox: AccessOutbox()
        )
    }

    private static func ownHistorySnapshot() -> OfflineMonthSnapshot {
        let cells = CalendarDateSupport.placeholderCells(year: 2026, month: 8)
        return OfflineMonthSnapshot(
            accountID: 1,
            key: OfflineMonthKey(year: 2026, month: 8),
            calendar: cells.map { TeamDayDTO(year: $0.year, month: $0.month, day: $0.day) },
            schedules: Array(repeating: [], count: 42),
            duties: AccessRepository.pastDuties,
            holidays: Array(repeating: [], count: 42),
            otherDuties: [],
            comparedMemberIDs: [],
            storedAt: Date()
        )
    }
}

private actor AccessRepository: CalendarRepositoryProtocol {
    static let pastDuties = [
        DutyDTO(
            year: 2026, month: 8, day: 3, dutyType: "Ward A off", dutyColor: "#E5E7EB",
            isOff: true, dutyTypeId: nil, source: .defaultOff
        ),
        DutyDTO(
            year: 2026, month: 8, day: 4, dutyType: "Day", dutyColor: "#3B82F6",
            isOff: false, dutyTypeId: 71, source: .override
        ),
    ]

    private var memberError: APIError?
    private var dutiesError: APIError?
    private let ownDutiesError: APIError?
    private var ownTeamID: TeamID?

    init(
        memberError: APIError? = nil,
        dutiesError: APIError? = nil,
        ownDutiesError: APIError? = nil,
        ownTeamID: TeamID? = nil
    ) {
        self.memberError = memberError
        self.dutiesError = dutiesError
        self.ownDutiesError = ownDutiesError
        self.ownTeamID = ownTeamID
    }

    func setDutiesError(_ error: APIError?) { dutiesError = error }
    func setOwnTeamID(_ teamID: TeamID?) { ownTeamID = teamID }
    func allowAccess() {
        memberError = nil
        dutiesError = nil
    }

    func member() async throws -> MemberDTO {
        MemberDTO(
            id: 1, name: "Viewer", email: "test@duty.park", teamId: ownTeamID,
            team: ownTeamID == nil ? nil : "Ward A", calendarVisibility: .friends,
            kakaoId: nil, naverId: nil, hasPassword: true,
            hasProfilePhoto: false, profilePhotoVersion: 0
        )
    }

    func member(id: MemberID) async throws -> MemberPreviewDTO {
        if let memberError { throw memberError }
        return MemberPreviewDTO(id: id, name: "Secret owner", teamId: 9, team: "Ward B", hasProfilePhoto: false, profilePhotoVersion: 0)
    }

    func friends() async throws -> [FriendDTO] { [] }

    func team(id: TeamID) async throws -> TeamDTO {
        TeamDTO(
            id: id, name: id == 9 ? "Ward B" : "Ward A", description: nil,
            dutyTypes: [DutyTypeDTO(id: 71, teamId: id, name: "Day", position: 0, color: "#3B82F6", hidden: false)],
            members: [],
            createdDate: LocalDateTimeValue(rawValue: "2026-01-01T00:00:00"),
            lastModifiedDate: LocalDateTimeValue(rawValue: "2026-01-01T00:00:00"),
            adminId: nil, adminName: nil, dutyBatchTemplate: nil
        )
    }

    func canManage(memberID: MemberID) async throws -> Bool { false }

    func calendar(year: Int, month: Int) async throws -> [TeamDayDTO] {
        CalendarDateSupport.placeholderCells(year: year, month: month).map {
            TeamDayDTO(year: $0.year, month: $0.month, day: $0.day)
        }
    }

    func duties(memberID: MemberID, year: Int, month: Int) async throws -> [DutyDTO] {
        if memberID == 1 {
            if let ownDutiesError { throw ownDutiesError }
            return Self.pastDuties.filter { $0.year == year && $0.month == month }
        }
        if let dutiesError { throw dutiesError }
        return [DutyDTO(
            year: year, month: month, day: 12, dutyType: "Night", dutyColor: "#111111",
            isOff: false, dutyTypeId: 91, source: .override
        )]
    }

    func otherDuties(memberIDs: [MemberID], year: Int, month: Int) async throws -> [OtherDutyResponse] { [] }
    func schedules(memberID: MemberID, year: Int, month: Int) async throws -> [[ScheduleDTO]] {
        Array(repeating: [], count: 42)
    }
    func holidays(year: Int, month: Int) async throws -> [[HolidayDTO]] { Array(repeating: [], count: 42) }
    func dDays(memberID: MemberID, isMine: Bool) async throws -> [DDayDTO] { [] }
    func todoBoard() async throws -> TodoBoardDTO {
        TodoBoardDTO(todo: [], inProgress: [], done: [], counts: TodoCountsDTO(todo: 0, inProgress: 0, done: 0, total: 0))
    }
    func saveSchedule(_ request: ScheduleSaveDTO) async throws -> ScheduleSaveResponse { throw APIError.invalidResponse }
    func deleteSchedule(id: ScheduleID) async throws {}
    func untagSelf(scheduleID: ScheduleID) async throws {}
    func searchSchedules(memberID: MemberID, query: String, page: Int) async throws -> PageResponse<ScheduleSearchResultDTO> {
        throw APIError.invalidResponse
    }
    func scheduleBasic(id: ScheduleID) async throws -> ScheduleBasicInfoDTO { throw APIError.invalidResponse }
    func updateDuty(_ request: DutyUpdateDTO) async throws {}
    func uploadDutyBatch(memberID: MemberID, year: Int, month: Int, filename: String, data: Data) async throws -> DutyBatchUploadResult {
        throw APIError.invalidResponse
    }
    func saveDDay(_ request: DDaySaveDTO) async throws -> DDayDTO { throw APIError.invalidResponse }
    func deleteDDay(id: Int64) async throws {}
}

private actor FriendRequestSpy: SocialRepository {
    private(set) var sentMemberIDs: [MemberID] = []
    private var error: APIError?
    private let delay: Duration?

    init(error: APIError? = nil, delay: Duration? = nil) {
        self.error = error
        self.delay = delay
    }

    func setError(_ error: APIError?) { self.error = error }

    func sendFriendRequest(to memberID: MemberID) async throws {
        sentMemberIDs.append(memberID)
        if let delay { try await Task.sleep(for: delay) }
        if let error { throw error }
    }

    func friendInfo() async throws -> DashboardFriendInfoDTO { throw APIError.invalidResponse }
    func search(keyword: String, page: Int, size: Int) async throws -> PageResponse<MemberPreviewDTO> {
        throw APIError.invalidResponse
    }
    func cancelRequest(to memberID: MemberID) async throws {}
    func acceptRequest(from memberID: MemberID) async throws {}
    func rejectRequest(from memberID: MemberID) async throws {}
    func sendFamilyRequest(to memberID: MemberID) async throws {}
    func removeFromFamily(_ memberID: MemberID) async throws {}
    func removeFriend(_ memberID: MemberID) async throws {}
    func updateFriendOrder(_ memberIDs: [MemberID]) async throws {}
    func block(_ memberID: MemberID) async throws {}
    func unblock(_ memberID: MemberID) async throws {}
    func blockedMembers() async throws -> [BlockedMemberDTO] { [] }
}

private actor OwnHistoryCache: OfflineCacheProviding {
    private let snapshot: OfflineMonthSnapshot?

    init(snapshot: OfflineMonthSnapshot? = nil) {
        self.snapshot = snapshot
    }

    func saveAccount(_ snapshot: OfflineAccountSnapshot) async throws {}
    func saveAccount(member: LoginMember, friends: [FriendDTO], dDays: [DDayDTO], now: Date) async throws {}
    func loadAccount(memberID: MemberID) async -> OfflineAccountSnapshot? { nil }
    func saveMonth(_ snapshot: OfflineMonthSnapshot) async throws {}
    func loadMonth(accountID: MemberID, key: OfflineMonthKey) async -> OfflineMonthSnapshot? {
        snapshot.flatMap { $0.accountID == accountID && $0.key == key ? $0 : nil }
    }
    func loadCachedMonths(accountID: MemberID, around current: OfflineMonthKey) async -> [OfflineMonthSnapshot] { [] }
    func saveTodoBoard(accountID: MemberID, board: TodoBoardDTO, now: Date) async throws {}
    func loadTodoBoard(accountID: MemberID) async -> TodoBoardDTO? { nil }
    func searchSchedules(accountID: MemberID, query: String, keys: [OfflineMonthKey]?) async -> [ScheduleSearchResultDTO] { [] }
    func purge(accountID: MemberID) async throws {}
}

private actor AccessOutbox: OfflineOutboxProviding {
    func enqueueScheduleCreate(
        accountID: MemberID, request: ScheduleSaveDTO, operationID: UUID, now: Date
    ) async throws -> OfflineOutboxEntry {
        throw APIError.invalidResponse
    }
    func enqueueTodoCreate(
        accountID: MemberID, request: TodoRequest, operationID: UUID, now: Date
    ) async throws -> OfflineOutboxEntry {
        throw APIError.invalidResponse
    }
    func entries(accountID: MemberID) async -> [OfflineOutboxEntry] { [] }
    func pendingEntries(accountID: MemberID, now: Date) async -> [OfflineOutboxEntry] { [] }
    func recordRetry(
        accountID: MemberID, operationID: UUID, error: OfflineOutboxFailure, nextAttemptAt: Date?
    ) async throws {}
    func markPermanentFailure(accountID: MemberID, operationID: UUID, error: OfflineOutboxFailure) async throws {}
    func retryPermanentFailure(accountID: MemberID, operationID: UUID, now: Date) async throws {}
    func markSucceeded(accountID: MemberID, operationID: UUID) async throws {}
    func purge(accountID: MemberID) async throws {}
}
