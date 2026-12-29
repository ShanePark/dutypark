import Combine
import XCTest
@testable import Dutypark

/// The signed-in member's own month is ready before the Calendar tab opens, and later refreshes
/// change only what differs.
@MainActor
final class CalendarPreloadTests: XCTestCase {
    // MARK: Disk cache first

    func testCachedMonthIsShownOnlineWithoutLookingOffline() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository, cache: Self.filledCache())

        await model.showCachedMonth()

        XCTAssertEqual(model.days.count, 42)
        XCTAssertEqual(Self.contents(model), ["Cached"])
        XCTAssertEqual(model.me?.id, 42)
        XCTAssertEqual(model.friends.map(\.id), [2])
        XCTAssertEqual(model.team, Self.team, "The duty legend must not pop in after the grid")
        XCTAssertEqual(model.dDays.map(\.id), [5])
        XCTAssertNotNil(model.todoBoard)
        XCTAssertFalse(model.isOfflineMode)
        XCTAssertFalse(model.isShowingCachedData)
        XCTAssertNil(model.cacheStoredAt)
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.errorMessage)
        let requests = await repository.months
        XCTAssertEqual(requests, [])
    }

    func testOpeningTheTabKeepsTheCachedMonthUsableDuringTheRefresh() async throws {
        let repository = PreloadRepository()
        let member = await repository.hold(.member)
        let model = makeModel(repository: repository, cache: Self.filledCache())
        var loadingStates: [Bool] = []
        let observation = model.$isLoading.dropFirst().sink { loadingStates.append($0) }

        let opening = Task { await model.openTab() }
        await member.waitForRead()

        XCTAssertEqual(Self.contents(model), ["Cached"])
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(model.isOfflineMode)

        await member.release()
        await opening.value

        XCTAssertEqual(Self.contents(model), ["Server"])
        XCTAssertEqual(loadingStates, [], "A quiet refresh never locks the month arrows")
        withExtendedLifetime(observation) {}
    }

    func testMonthNavigationWinsOverTheRefreshBehindTheCachedMonth() async throws {
        let repository = PreloadRepository()
        let member = await repository.hold(.member)
        let model = makeModel(repository: repository, cache: Self.filledCache())
        let opening = Task { await model.openTab() }
        await member.waitForRead()

        let september = await repository.hold(.duties)
        let navigation = Task { await model.changeMonth(by: 1) }
        await september.waitForRead()
        await member.release()
        await opening.value
        await september.release()
        let changed = await navigation.value

        XCTAssertTrue(changed)
        XCTAssertEqual(model.month, 9)
        XCTAssertTrue(model.days.contains { $0.cell.isCurrentMonth && $0.cell.month == 9 })
    }

    func testLoadingStateAppearsOnlyWithoutAnyMonthToShow() async throws {
        let repository = PreloadRepository()
        let member = await repository.hold(.member)
        let model = makeModel(repository: repository)

        let opening = Task { await model.openTab() }
        await member.waitForRead()
        XCTAssertTrue(model.isLoading)
        XCTAssertTrue(model.days.isEmpty)

        await member.release()
        await opening.value
        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(Self.contents(model), ["Server"])
    }

    func testAnotherAccountsCacheIsNeverShown() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository, cache: Self.filledCache(checksAccount: false))
        model.configure(accountID: 7, isOffline: false)

        await model.showCachedMonth()

        XCTAssertTrue(model.days.isEmpty)
        XCTAssertNil(model.me)
        XCTAssertTrue(model.friends.isEmpty)
        XCTAssertNil(model.team)
    }

    // MARK: Preload

    func testPreloadedMonthIsReadyBeforeTheTabOpens() async throws {
        let repository = PreloadRepository()
        let haptics = DPHapticCenter()
        let model = makeModel(repository: repository, haptics: haptics)
        var loadingStates: [Bool] = []
        let observation = model.$isLoading.dropFirst().sink { loadingStates.append($0) }

        await model.preload()

        XCTAssertEqual(Self.contents(model), ["Server"])
        XCTAssertEqual(model.team, Self.team)
        XCTAssertEqual(loadingStates, [])
        XCTAssertNil(haptics.event)
        withExtendedLifetime(observation) {}
    }

    func testPreloadRequestsOnlyTheCurrentMonth() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository)

        await model.preload()
        for _ in 0..<50 { await Task.yield() }
        let preloaded = await repository.months
        XCTAssertEqual(preloaded, [Self.august], "An app launch must not start the rolling prefetch")

        await model.openTab()
        // Adjacent month previews can request the same months as the rolling prefetch.
        let expected = Set((-6...6).map { Self.august.offsetByMonths($0) })
        await waitUntil { Set(await repository.months).isSuperset(of: expected) }
        let opened = await repository.months
        XCTAssertTrue(opened.contains(Self.august.offsetByMonths(6)), "Opening the tab still starts it")
    }

    func testOpeningTheTabJoinsThePreloadInFlight() async throws {
        let repository = PreloadRepository()
        let duties = await repository.hold(.duties)
        let model = makeModel(repository: repository, cache: Self.filledCache())
        await model.showCachedMonth()
        let preload = Task { await model.preload() }
        await duties.waitForRead()

        let opening = Task { await model.openTab() }
        for _ in 0..<50 { await Task.yield() }
        XCTAssertEqual(Self.contents(model), ["Cached"])
        XCTAssertFalse(model.isLoading)

        await duties.release()
        await preload.value
        await opening.value

        XCTAssertEqual(Self.contents(model), ["Server"])
        let memberRequests = await repository.memberRequests
        let augustRequests = await repository.months.filter { $0 == Self.august }.count
        XCTAssertEqual(memberRequests, 1)
        XCTAssertEqual(augustRequests, 1)
    }

    func testJoiningAPreloadWithNothingToShowUsesTheLoadingState() async throws {
        let repository = PreloadRepository()
        let duties = await repository.hold(.duties)
        let model = makeModel(repository: repository)
        let preload = Task { await model.preload() }
        await duties.waitForRead()
        XCTAssertFalse(model.isLoading)

        let opening = Task { await model.openTab() }
        await waitUntil { model.isLoading }
        await duties.release()
        await preload.value
        await opening.value

        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(Self.contents(model), ["Server"])
        let augustRequests = await repository.months.filter { $0 == Self.august }.count
        XCTAssertEqual(augustRequests, 1)
    }

    func testOpeningTheTabSkipsTheRefreshOnlyWithinFiveSecondsOfThePreload() async throws {
        for (elapsed, expectedRequests) in [(4.9, 1), (5.0, 2)] {
            let repository = PreloadRepository()
            let clock = PreloadClock()
            let model = makeModel(repository: repository, clock: clock)
            await model.preload()

            clock.now += elapsed
            await model.openTab()

            let requests = await repository.memberRequests
            XCTAssertEqual(requests, expectedRequests, "after \(elapsed) s")
        }
    }

    func testPreloadWithAQueuedScheduleIsAlwaysRefreshed() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository, outbox: Self.pendingOutbox())
        await model.preload()
        XCTAssertEqual(model.pendingScheduleCount, 1)

        await model.openTab()

        let requests = await repository.memberRequests
        XCTAssertEqual(requests, 2, "The queue may have been sent since")
    }

    func testFailedPreloadIsSilentAndTheTabLoadsNormally() async throws {
        for failure in [APIError.transport, .server(status: 503, code: nil), .server(status: 400, code: nil)] {
            let repository = PreloadRepository()
            await repository.fail(with: failure)
            let haptics = DPHapticCenter()
            let recovery = PreloadCounter()
            let model = makeModel(
                repository: repository,
                cache: Self.filledCache(),
                haptics: haptics,
                recoverySleeper: { _ in await recovery.increment() }
            )

            await model.preload()

            XCTAssertNil(model.errorMessage)
            XCTAssertFalse(model.isOfflineMode)
            XCTAssertFalse(model.isShowingCachedData)
            XCTAssertFalse(model.isLoading)
            XCTAssertNil(haptics.event)
            let recoveries = await recovery.value
            XCTAssertEqual(recoveries, 0)

            await repository.fail(with: nil)
            await model.openTab()
            XCTAssertEqual(Self.contents(model), ["Server"])
            XCTAssertNil(model.errorMessage)
        }
    }

    func testPreloadThatFailedAtTheTeamIsCompletedOnEntry() async throws {
        let repository = PreloadRepository()
        await repository.failTeam(with: .transport)
        let model = makeModel(repository: repository)
        await model.preload()
        XCTAssertNil(model.errorMessage)

        await repository.failTeam(with: nil)
        await model.openTab()

        XCTAssertEqual(model.team, Self.team)
        XCTAssertEqual(Self.contents(model), ["Server"])
    }

    func testPreloadResultIsDroppedAfterTheAccountChanges() async throws {
        let repository = PreloadRepository()
        let duties = await repository.hold(.duties)
        let cache = PreloadCache()
        let model = makeModel(repository: repository, cache: cache)
        let preload = Task { await model.preload() }
        await duties.waitForRead()

        model.configure(accountID: 7, isOffline: false)
        await duties.release()
        await preload.value

        XCTAssertTrue(model.days.isEmpty)
        let savedMonths = await cache.savedMonths
        XCTAssertEqual(savedMonths, 0)
    }

    func testFirstEntryAfterMidnightOfANewMonthShowsThatMonth() async throws {
        let repository = PreloadRepository()
        let clock = PreloadClock()
        let model = makeModel(repository: repository, clock: clock)
        await model.preload()

        clock.now = Self.date(2026, 9, 1)
        await model.openTab()

        XCTAssertEqual(model.month, 9)
        XCTAssertTrue(model.days.contains { $0.cell.isCurrentMonth && $0.cell.month == 9 })
    }

    func testChangedSessionMakesTheFirstEntryReloadTheMember() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository)
        await model.preload()

        model.invalidatePreload()
        await model.openTab()

        let requests = await repository.memberRequests
        XCTAssertEqual(requests, 2)
    }

    // MARK: Quiet refresh

    func testUnchangedRefreshPublishesNothing() async throws {
        let repository = PreloadRepository()
        let clock = PreloadClock()
        let model = makeModel(repository: repository, outbox: Self.pendingOutbox(), clock: clock)
        await model.preload()
        XCTAssertEqual(Self.contents(model), ["Pending", "Server"])
        var publishCount = 0
        let observation = model.objectWillChange.sink { publishCount += 1 }

        clock.now += 60
        await model.openTab()
        await model.refreshAfterCalendarTabReturn()

        let requests = await repository.months.filter { $0 == Self.august }.count
        XCTAssertEqual(requests, 3)
        XCTAssertEqual(publishCount, 0)
        withExtendedLifetime(observation) {}
    }

    func testRefreshEqualToTheStoredMonthPublishesNoGrid() async throws {
        let repository = PreloadRepository()
        let cache = try PreloadDiskCache()
        defer { cache.remove() }
        await makeModel(repository: repository, cache: cache.store, outbox: Self.pendingOutbox()).preload()
        let model = makeModel(repository: repository, cache: cache.store, outbox: Self.pendingOutbox())
        await model.showCachedMonth()
        XCTAssertEqual(Self.contents(model), ["Pending", "Server"])
        var publishCount = 0
        let observation = model.objectWillChange.sink { publishCount += 1 }

        await model.openTab()

        XCTAssertEqual(publishCount, 0)
        withExtendedLifetime(observation) {}
    }

    func testChangedRefreshReplacesTheMonthInPlace() async throws {
        let repository = PreloadRepository()
        let clock = PreloadClock()
        let model = makeModel(repository: repository, clock: clock)
        await model.preload()
        var grids: [[CalendarDayContent]] = []
        let observation = model.$days.dropFirst().sink { grids.append($0) }

        await repository.rename(schedule: "Moved")
        clock.now += 60
        await model.openTab()

        XCTAssertEqual(grids.count, 1)
        XCTAssertEqual(Self.contents(model), ["Moved"])
        XCTAssertFalse(model.isLoading)
        withExtendedLifetime(observation) {}
    }

    func testRejectedQuietRefreshKeepsTheCalendarWithoutAnAlert() async throws {
        let repository = PreloadRepository()
        let haptics = DPHapticCenter()
        let model = makeModel(repository: repository, cache: Self.filledCache(), haptics: haptics)
        await repository.fail(with: .server(status: 400, code: nil))

        await model.openTab()

        XCTAssertEqual(Self.contents(model), ["Cached"])
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(haptics.event)
        XCTAssertFalse(model.isLoading)
        XCTAssertFalse(model.isOfflineMode)
    }

    func testUnreachableServerOnEntryStillUsesTheOfflinePath() async throws {
        let repository = PreloadRepository()
        let haptics = DPHapticCenter()
        let model = makeModel(repository: repository, cache: Self.filledCache(), haptics: haptics)
        await repository.fail(with: .transport)

        await model.openTab()

        XCTAssertEqual(Self.contents(model), ["Cached"])
        XCTAssertTrue(model.isOfflineMode)
        XCTAssertTrue(model.isShowingCachedData)
        XCTAssertEqual(model.cacheStoredAt, Self.storedAt)
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(haptics.event)
    }

    func testInterruptedFirstEntryRefreshesAgainWithoutAnAlert() async throws {
        let repository = PreloadRepository()
        let member = await repository.hold(.member)
        let model = makeModel(repository: repository, cache: Self.filledCache())
        let opening = Task { await model.openTab() }
        await member.waitForRead()
        opening.cancel()
        await member.release()
        await opening.value
        XCTAssertEqual(Self.contents(model), ["Cached"])

        await model.refreshAfterCalendarTabReturn()
        await model.openTab()

        XCTAssertEqual(Self.contents(model), ["Server"])
        XCTAssertNil(model.errorMessage)
        let requests = await repository.months.filter { $0 == Self.august }.count
        XCTAssertEqual(requests, 1, "The first entry's refresh runs again once, not twice")
    }

    // MARK: Edits win

    func testDutyChangedDuringAStaleRefreshStays() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository, cache: Self.filledCache())
        let duties = await repository.hold(.duties)
        let opening = Task { await model.openTab() }
        await duties.waitForRead()

        let day = try XCTUnwrap(model.days.first { $0.cell.date.rawValue == "2026-08-12" })
        await model.updateDuty(day: day, dutyTypeID: 2)
        XCTAssertEqual(Self.duty(model), "Night")
        await duties.release()
        await opening.value

        XCTAssertEqual(Self.duty(model), "Night")
        XCTAssertEqual(Self.contents(model), ["Server"], "The rest of the month is still refreshed")
    }

    func testScheduleDeletedDuringATabReturnRefreshStaysDeleted() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository)
        await model.preload()
        await model.openTab()
        let schedules = await repository.hold(.schedules)
        let refresh = Task { await model.refreshAfterCalendarTabReturn() }
        await schedules.waitForRead()

        let schedule = try XCTUnwrap(model.days.flatMap(\.schedules).first)
        let deleted = await model.deleteSchedule(schedule)
        XCTAssertTrue(deleted)
        await schedules.release()
        await refresh.value

        XCTAssertEqual(Self.contents(model), [])
    }

    func testDDaySavedDuringAStaleRefreshStays() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository, cache: Self.filledCache())
        let dDays = await repository.hold(.dDays)
        let opening = Task { await model.openTab() }
        await dDays.waitForRead()

        let saved = await model.saveDDay(
            existing: nil,
            title: "Exam",
            date: Self.date(2026, 8, 20),
            isPrivate: true
        )
        XCTAssertTrue(saved)
        await dDays.release()
        await opening.value

        XCTAssertTrue(model.dDays.contains { $0.title == "Exam" })
        XCTAssertTrue(
            model.days.contains { $0.cell.date.rawValue == "2026-08-20" && !$0.dDays.isEmpty }
        )
    }

    // MARK: Offline stays as it was

    func testOfflineSessionOpensTheTabAsBefore() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository, cache: Self.filledCache(), isOffline: true)

        await model.showCachedMonth()
        await model.preload()
        XCTAssertTrue(model.days.isEmpty)

        await model.openTab()

        XCTAssertEqual(Self.contents(model), ["Cached"])
        XCTAssertTrue(model.isOfflineMode)
        XCTAssertTrue(model.isShowingCachedData)
        XCTAssertEqual(model.cacheStoredAt, Self.storedAt)
        let requests = await repository.months
        XCTAssertEqual(requests, [])
    }

    func testMonthLoadedAheadOpensAsTheStoredOneWhenTheSessionWentOffline() async throws {
        let repository = PreloadRepository()
        let model = makeModel(repository: repository, cache: Self.filledCache())
        await model.preload()
        model.configure(accountID: 42, isOffline: true)

        await model.openTab()

        XCTAssertEqual(Self.contents(model), ["Server"])
        XCTAssertTrue(model.isOfflineMode)
        XCTAssertTrue(model.isShowingCachedData)
        XCTAssertNotNil(model.cacheStoredAt)
        let requests = await repository.memberRequests
        XCTAssertEqual(requests, 1)
    }

    // MARK: Stored snapshots

    func testAccountSnapshotWithoutATeamStillDecodes() throws {
        let encoded = try JSONEncoder().encode(Self.accountSnapshot(team: Self.team))
        XCTAssertEqual(
            try JSONDecoder().decode(OfflineAccountSnapshot.self, from: encoded).team,
            Self.team
        )
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["team"] = nil
        let legacy = try JSONSerialization.data(withJSONObject: object)

        let snapshot = try JSONDecoder().decode(OfflineAccountSnapshot.self, from: legacy)

        XCTAssertNil(snapshot.team)
        XCTAssertTrue(snapshot.isCurrentSchema)
    }

    /// An edit started from the cached month must still carry the version the server checks.
    func testStoredScheduleKeepsWhatAnOnlineEditNeeds() throws {
        let schedule = PreloadRepository.schedule(content: "Server")
        XCTAssertNotNil(schedule.version)
        let snapshot = Self.monthSnapshot(schedule: schedule)

        let decoded = try JSONDecoder().decode(
            OfflineMonthSnapshot.self,
            from: JSONEncoder().encode(snapshot)
        )

        XCTAssertEqual(decoded.schedules.flatMap { $0 }, [schedule])
    }

    func testOpeningAFriendsCalendarKeepsTheOwnersStoredTeamAndDDays() async throws {
        let repository = PreloadRepository()
        let cache = Self.filledCache()
        let model = makeModel(repository: repository, cache: cache, memberID: 2)

        await model.load()

        XCTAssertEqual(model.team?.id, 8)
        let account = await cache.account
        XCTAssertEqual(account?.team, Self.team)
        XCTAssertEqual(account?.dDays.map(\.id), [5])
    }

    // MARK: Wiring

    func testRootOwnsTheCalendarModelWithoutObservingIt() throws {
        let root = try Self.source("Dutypark/App/RootTabView.swift")
        XCTAssertTrue(root.contains("@State private var calendarModel = CalendarViewModel()"))
        XCTAssertTrue(root.contains("model: calendarModel,"))
        XCTAssertTrue(
            root.contains("guard !calendarModel.hasOpenedTab"),
            "Configuring an opened tab from outside would end its offline mode"
        )
        XCTAssertTrue(root.contains("await calendarModel.showCachedMonth()"))
        XCTAssertTrue(root.contains("onLoadSettled: preloadCalendar"))
        XCTAssertTrue(root.contains("calendarModel.invalidatePreload()"))

        let home = try Self.source("Dutypark/Features/Home/HomeView.swift")
        let load = try XCTUnwrap(home.range(of: "await viewModel.loadIfNeeded()"))
        XCTAssertNotNil(home.range(of: "onLoadSettled()", range: load.upperBound..<home.endIndex))

        let calendar = try Self.source("Dutypark/Features/Calendar/CalendarView.swift")
        XCTAssertTrue(calendar.contains("await model.openTab()"))
        XCTAssertTrue(calendar.contains("model.days.isEmpty && isTabRoot"))
    }
}

// MARK: - Doubles

@MainActor
private final class PreloadClock {
    var now = CalendarDateSupport.calendar.date(
        from: DateComponents(year: 2026, month: 8, day: 12, hour: 9)
    )!
}

private actor PreloadCounter {
    private(set) var value = 0

    func increment() { value += 1 }
}

private struct PreloadDiskCache {
    let root: URL
    let store: OfflineCacheStore

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appending(path: "CalendarPreloadTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        store = OfflineCacheStore(rootURL: root, now: { Date(timeIntervalSince1970: 1_786_500_000) })
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private actor PreloadCache: OfflineCacheProviding {
    private(set) var account: OfflineAccountSnapshot?
    private var months: [OfflineMonthKey: OfflineMonthSnapshot] = [:]
    private var board: TodoBoardDTO?
    private(set) var savedMonths = 0
    private let checksAccount: Bool

    init(
        account: OfflineAccountSnapshot? = nil,
        month: OfflineMonthSnapshot? = nil,
        board: TodoBoardDTO? = nil,
        checksAccount: Bool = true
    ) {
        self.account = account
        if let month { months[month.key] = month }
        self.board = board
        self.checksAccount = checksAccount
    }

    func saveAccount(_ snapshot: OfflineAccountSnapshot) async throws { account = snapshot }
    func saveAccount(member: LoginMember, friends: [FriendDTO], dDays: [DDayDTO], now: Date) async throws {}
    func loadAccount(memberID: MemberID) async -> OfflineAccountSnapshot? {
        !checksAccount || account?.memberID == memberID ? account : nil
    }
    func saveMonth(_ snapshot: OfflineMonthSnapshot) async throws {
        savedMonths += 1
        months[snapshot.key] = snapshot
    }
    func loadMonth(accountID: MemberID, key: OfflineMonthKey) async -> OfflineMonthSnapshot? {
        !checksAccount || months[key]?.accountID == accountID ? months[key] : nil
    }
    func loadCachedMonths(accountID: MemberID, around current: OfflineMonthKey) async -> [OfflineMonthSnapshot] { [] }
    func saveTodoBoard(accountID: MemberID, board: TodoBoardDTO, now: Date) async throws { self.board = board }
    func loadTodoBoard(accountID: MemberID) async -> TodoBoardDTO? { board }
    func searchSchedules(accountID: MemberID, query: String, keys: [OfflineMonthKey]?) async -> [ScheduleSearchResultDTO] { [] }
    func purge(accountID: MemberID) async throws {}
}

private actor PreloadOutbox: OfflineOutboxProviding {
    private let storedEntries: [OfflineOutboxEntry]

    init(entries: [OfflineOutboxEntry] = []) {
        storedEntries = entries
    }

    func enqueueScheduleCreate(accountID: MemberID, request: ScheduleSaveDTO, operationID: UUID, now: Date) async throws -> OfflineOutboxEntry {
        fatalError("Not used by the preload tests")
    }
    func enqueueTodoCreate(accountID: MemberID, request: TodoRequest, operationID: UUID, now: Date) async throws -> OfflineOutboxEntry {
        fatalError("Not used by the preload tests")
    }
    func entries(accountID: MemberID) async -> [OfflineOutboxEntry] { storedEntries.filter { $0.accountID == accountID } }
    func pendingEntries(accountID: MemberID, now: Date) async -> [OfflineOutboxEntry] { await entries(accountID: accountID) }
    func recordRetry(accountID: MemberID, operationID: UUID, error: OfflineOutboxFailure, nextAttemptAt: Date?) async throws {}
    func markPermanentFailure(accountID: MemberID, operationID: UUID, error: OfflineOutboxFailure) async throws {}
    func retryPermanentFailure(accountID: MemberID, operationID: UUID, now: Date) async throws {}
    func markSucceeded(accountID: MemberID, operationID: UUID) async throws {}
    func purge(accountID: MemberID) async throws {}
}

/// Holds one read after its answer is already decided, so releasing it later delivers a stale one.
/// Both waits are bounded: a regression fails the test instead of hanging the run.
private actor PreloadGate {
    private var isReached = false
    private var isReleased = false

    func hold() async {
        isReached = true
        for _ in 0..<5_000 where !isReleased {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    func waitForRead(file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<1_000 where !isReached {
            try? await Task.sleep(for: .milliseconds(1))
        }
        if !isReached { XCTFail("The read never started", file: file, line: line) }
    }

    func release() { isReleased = true }
}

private actor PreloadRepository: CalendarRepositoryProtocol {
    enum Read: Hashable { case member, duties, schedules, dDays }

    private var gates: [Read: PreloadGate] = [:]
    private var failure: APIError?
    private var teamFailure: APIError?
    private var scheduleContent: String? = "Server"
    private var dutyTypeID: DutyTypeID = 1
    private var dDayValues = [PreloadRepository.dDay(id: 5, title: "Server D-Day", date: "2026-08-15")]
    private(set) var memberRequests = 0
    private(set) var months: [OfflineMonthKey] = []

    /// The next read of this kind waits at the returned gate.
    func hold(_ read: Read) -> PreloadGate {
        let gate = PreloadGate()
        gates[read] = gate
        return gate
    }

    func fail(with error: APIError?) { failure = error }
    func failTeam(with error: APIError?) { teamFailure = error }
    func rename(schedule content: String) { scheduleContent = content }

    private func answer<Value: Sendable>(_ read: Read? = nil, _ value: Value) async throws -> Value {
        if let failure { throw failure }
        if let read, let gate = gates.removeValue(forKey: read) { await gate.hold() }
        return value
    }

    func member() async throws -> MemberDTO {
        memberRequests += 1
        return try await answer(.member, Self.memberValue)
    }
    func member(id: MemberID) async throws -> MemberPreviewDTO {
        MemberPreviewDTO(id: id, name: "Member", teamId: nil, team: nil, hasProfilePhoto: false, profilePhotoVersion: 0)
    }
    func friends() async throws -> [FriendDTO] { try await answer(nil, [Self.friend]) }
    func team(id: TeamID) async throws -> TeamDTO {
        if let teamFailure { throw teamFailure }
        return try await answer(nil, Self.team(id: id))
    }
    func canManage(memberID: MemberID) async throws -> Bool { false }
    func calendar(year: Int, month: Int) async throws -> [TeamDayDTO] {
        months.append(OfflineMonthKey(year: year, month: month))
        return try await answer(nil, Self.gridDays(year: year, month: month))
    }
    func duties(memberID: MemberID, year: Int, month: Int) async throws -> [DutyDTO] {
        try await answer(.duties, [DutyDTO(
            year: year,
            month: month,
            day: 12,
            dutyType: dutyTypeID == 1 ? "Day" : "Night",
            dutyColor: "#3B82F6",
            isOff: false,
            dutyTypeId: dutyTypeID,
            source: .override
        )])
    }
    func otherDuties(memberIDs: [MemberID], year: Int, month: Int) async throws -> [OtherDutyResponse] {
        try await answer(nil, [])
    }
    func schedules(memberID: MemberID, year: Int, month: Int) async throws -> [[ScheduleDTO]] {
        guard year == 2026, month == 8, let scheduleContent else {
            return try await answer(.schedules, Array(repeating: [], count: 42))
        }
        return try await answer(.schedules, Self.grid(Self.schedule(content: scheduleContent)))
    }
    func holidays(year: Int, month: Int) async throws -> [[HolidayDTO]] {
        try await answer(nil, Array(repeating: [], count: 42))
    }
    func dDays(memberID: MemberID, isMine: Bool) async throws -> [DDayDTO] {
        try await answer(.dDays, dDayValues)
    }
    func todoBoard() async throws -> TodoBoardDTO { try await answer(nil, Self.board) }
    func saveSchedule(_ request: ScheduleSaveDTO) async throws -> ScheduleSaveResponse { fatalError("Not used") }
    func deleteSchedule(id: ScheduleID) async throws { scheduleContent = nil }
    func untagSelf(scheduleID: ScheduleID) async throws {}
    func searchSchedules(memberID: MemberID, query: String, page: Int) async throws -> PageResponse<ScheduleSearchResultDTO> { fatalError("Not used") }
    func scheduleBasic(id: ScheduleID) async throws -> ScheduleBasicInfoDTO { fatalError("Not used") }
    func updateDuty(_ request: DutyUpdateDTO) async throws { dutyTypeID = request.dutyTypeId ?? 1 }
    func uploadDutyBatch(memberID: MemberID, year: Int, month: Int, filename: String, data: Data) async throws -> DutyBatchUploadResult { fatalError("Not used") }
    func saveDDay(_ request: DDaySaveDTO) async throws -> DDayDTO {
        let saved = Self.dDay(id: 6, title: request.title, date: request.date.rawValue)
        dDayValues.append(saved)
        return saved
    }
    func deleteDDay(id: Int64) async throws {}

    static let memberValue = MemberDTO(
        id: 42, name: "Tester", email: "tester@example.com", teamId: 7, team: "Ward",
        calendarVisibility: .friends, kakaoId: nil, naverId: nil, appleId: nil, hasPassword: true,
        hasProfilePhoto: false, profilePhotoVersion: 0
    )
    static let friend = FriendDTO(
        id: 2, name: "Friend", teamId: 8, team: "Other ward", hasProfilePhoto: false,
        profilePhotoVersion: 0, isFamily: false, displayOrder: nil
    )
    static let board = TodoBoardDTO(
        todo: [], inProgress: [], done: [],
        counts: TodoCountsDTO(todo: 0, inProgress: 0, done: 0, total: 0)
    )

    static func team(id: TeamID) -> TeamDTO {
        TeamDTO(
            id: id,
            name: "Ward \(id)",
            description: nil,
            dutyTypes: [
                DutyTypeDTO(id: 1, teamId: id, name: "Day", position: 0, color: "#3B82F6", hidden: false),
                DutyTypeDTO(id: 2, teamId: id, name: "Night", position: 1, color: "#4338CA", hidden: false),
            ],
            members: [],
            createdDate: LocalDateTimeValue(rawValue: "2026-01-01T00:00:00"),
            lastModifiedDate: LocalDateTimeValue(rawValue: "2026-01-01T00:00:00"),
            adminId: nil,
            adminName: nil,
            dutyBatchTemplate: nil
        )
    }

    static func dDay(id: Int64, title: String, date: String) -> DDayDTO {
        DDayDTO(id: id, title: title, date: DateOnly(rawValue: date), isPrivate: true, calc: 3, daysLeft: 3)
    }

    static func schedule(content: String) -> ScheduleDTO {
        let date = DateOnly(rawValue: "2026-08-12")
        let author = MemberPreviewDTO(
            id: 42, name: "Tester", teamId: 7, team: "Ward", hasProfilePhoto: false, profilePhotoVersion: 0
        )
        return ScheduleDTO(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000042")!,
            content: content,
            description: "",
            position: 0,
            year: 2026,
            month: 8,
            dayOfMonth: 12,
            startDateTime: LocalDateTimeValue(rawValue: "2026-08-12T09:00:00"),
            endDateTime: LocalDateTimeValue(rawValue: "2026-08-12T10:00:00"),
            isTagged: false,
            owner: "Tester",
            taggedByMember: nil,
            tags: [],
            visibility: .privateAccess,
            dateToCompare: date,
            attachments: [],
            startDate: date,
            daysFromStart: 1,
            endDate: date,
            curDate: date,
            totalDays: 1,
            ownerMemberId: 42,
            canEdit: true,
            canReport: false,
            canBlockWithReport: false,
            version: 9,
            createdBy: author,
            lastEditedBy: author,
            lastEditedAt: LocalDateTimeValue(rawValue: "2026-08-11T10:00:00")
        )
    }

    /// The month's grid with one schedule on the twelfth.
    static func grid(_ schedule: ScheduleDTO) -> [[ScheduleDTO]] {
        gridDays(year: 2026, month: 8).map { $0.month == 8 && $0.day == 12 ? [schedule] : [] }
    }

    static func gridDays(year: Int, month: Int) -> [TeamDayDTO] {
        let calendar = CalendarDateSupport.calendar
        let first = calendar.date(from: DateComponents(year: year, month: month, day: 1))!
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let start = calendar.date(byAdding: .day, value: -offset, to: first)!
        return (0..<42).map { index in
            let parts = calendar.dateComponents(
                [.year, .month, .day],
                from: calendar.date(byAdding: .day, value: index, to: start)!
            )
            return TeamDayDTO(year: parts.year!, month: parts.month!, day: parts.day!)
        }
    }
}

// MARK: - Fixtures

private extension CalendarPreloadTests {
    static let august = OfflineMonthKey(year: 2026, month: 8)
    static let storedAt = Date(timeIntervalSince1970: 123)
    static let team = PreloadRepository.team(id: 7)

    func makeModel(
        repository: PreloadRepository,
        cache: any OfflineCacheProviding = PreloadCache(),
        outbox: any OfflineOutboxProviding = PreloadOutbox(),
        memberID: MemberID? = nil,
        isOffline: Bool = false,
        haptics: DPHapticCenter = DPHapticCenter(),
        recoverySleeper: @escaping @Sendable (TimeInterval) async throws -> Void = { _ in
            try await Task.sleep(for: .seconds(60))
        },
        clock: PreloadClock = PreloadClock()
    ) -> CalendarViewModel {
        CalendarViewModel(
            repository: repository,
            now: Self.date(2026, 8, 12),
            memberID: memberID,
            accountID: 42,
            isOffline: isOffline,
            hapticCenter: haptics,
            cache: cache,
            outbox: outbox,
            serverRecoverySleeper: recoverySleeper,
            requestOfflineSync: { _ in },
            clock: { clock.now }
        )
    }

    func waitUntil(
        _ condition: () async -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for _ in 0..<2_000 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
        XCTFail("The condition was not met in time", file: file, line: line)
    }

    static func contents(_ model: CalendarViewModel) -> [String] {
        model.days.flatMap(\.schedules).map(\.content).sorted()
    }

    static func duty(_ model: CalendarViewModel) -> String? {
        model.days.first { $0.cell.date.rawValue == "2026-08-12" }?.duty?.dutyType
    }

    static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        CalendarDateSupport.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    static func source(_ path: String) throws -> String {
        try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: path),
            encoding: .utf8
        )
    }

    static func accountSnapshot(team: TeamDTO?) -> OfflineAccountSnapshot {
        OfflineAccountSnapshot(
            member: PreloadRepository.memberValue,
            friends: [PreloadRepository.friend],
            dDays: [PreloadRepository.dDay(id: 5, title: "Cached D-Day", date: "2026-08-15")],
            team: team,
            storedAt: storedAt
        )
    }

    static func monthSnapshot(schedule: ScheduleDTO) -> OfflineMonthSnapshot {
        OfflineMonthSnapshot(
            accountID: 42,
            key: august,
            calendar: PreloadRepository.gridDays(year: 2026, month: 8),
            schedules: PreloadRepository.grid(schedule),
            duties: [],
            holidays: Array(repeating: [], count: 42),
            otherDuties: [],
            storedAt: storedAt
        )
    }

    static func filledCache(checksAccount: Bool = true) -> PreloadCache {
        PreloadCache(
            account: accountSnapshot(team: team),
            month: monthSnapshot(schedule: PreloadRepository.schedule(content: "Cached")),
            board: PreloadRepository.board,
            checksAccount: checksAccount
        )
    }

    static func pendingOutbox() -> PreloadOutbox {
        PreloadOutbox(entries: [OfflineOutboxEntry(
            operationID: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!,
            accountID: 42,
            payload: .scheduleCreate(ScheduleSaveDTO(
                id: nil,
                memberId: 42,
                content: "Pending",
                description: "",
                visibility: .privateAccess,
                startDateTime: LocalDateTimeValue(rawValue: "2026-08-18T09:00:00"),
                endDateTime: LocalDateTimeValue(rawValue: "2026-08-18T10:00:00"),
                tagFriendIds: [],
                attachmentSessionId: nil,
                orderedAttachmentIds: [],
                aiTimeParsingRequested: false
            )),
            createdAt: storedAt
        )])
    }
}
