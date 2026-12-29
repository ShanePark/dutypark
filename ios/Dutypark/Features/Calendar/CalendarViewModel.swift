import Foundation
import Combine

nonisolated struct CalendarDayContent: Identifiable, Equatable, Sendable {
    let cell: CalendarCell
    let duty: DutyDTO?
    let schedules: [ScheduleDTO]
    let holidays: [HolidayDTO]
    let todos: [TodoDTO]
    let dDays: [DDayDTO]
    let comparedDuties: [ComparedDuty]

    var id: String { cell.id }
}

nonisolated struct ComparedDuty: Equatable, Sendable {
    let memberID: MemberID
    let name: String
    let hasProfilePhoto: Bool
    let profilePhotoVersion: Int64
    let duty: DutyDTO
}

/// A date spotlit for a moment after a jump to it. A new `id` replays it for the same date.
nonisolated struct CalendarDateFlash: Equatable, Sendable {
    struct Step: Equatable, Sendable {
        enum Curve: Equatable, Sendable {
            case easeIn, linear, easeOut
        }

        /// The opacity of the black layer over the rest of the grid at the step's end.
        let dim: Double
        let duration: TimeInterval
        let curve: Curve
    }

    let date: DateOnly
    let id: Int

    /// Matches the web: ease in to 40% over 0.25s, hold until 1.05s, ease out over 0.9s.
    /// A fading dim is not motion, so Reduce Motion keeps the same timeline.
    static let steps = [
        Step(dim: 0.4, duration: 0.25, curve: .easeIn),
        Step(dim: 0.4, duration: 0.8, curve: .linear),
        Step(dim: 0, duration: 0.9, curve: .easeOut),
    ]

    static let duration: TimeInterval = 1.95

    static func scrollTarget(for flash: CalendarDateFlash?) -> String? {
        flash?.date.rawValue
    }
}

/// The buttons, a swipe and the picker all change the month through this rule. Nil means nothing
/// changed, so there is no haptic.
nonisolated enum CalendarHapticPolicy {
    static func monthNavigation(
        fromYear: Int,
        fromMonth: Int,
        toYear: Int,
        toMonth: Int
    ) -> DPHapticKind? {
        fromYear == toYear && fromMonth == toMonth ? nil : .routine
    }

    static func selectionChanged(from: DateOnly?, to: DateOnly?) -> DPHapticKind? {
        from == to ? nil : .selection
    }

    static func mutationResult(succeeded: Bool) -> DPHapticKind {
        succeeded ? .success : .error
    }

    static func validationFailure(isActionable: Bool = true) -> DPHapticKind? {
        isActionable ? .warning : nil
    }
}

/// A duty roster needs a team's duty types, so a friend without a team cannot be compared.
nonisolated enum CalendarComparisonPolicy {
    static let maximumSelectionCount = 3

    static func isSelectable(_ friend: FriendDTO) -> Bool {
        friend.teamId != nil
    }

    static func normalizedSelection(
        _ memberIDs: [MemberID],
        friends: [FriendDTO]
    ) -> [MemberID] {
        var remaining = Set(friends.filter(isSelectable).map(\.id))
        return Array(memberIDs.filter { remaining.remove($0) != nil }.prefix(maximumSelectionCount))
    }
}

/// A short retry window for when the path monitor stays satisfied but the API server is
/// restarting. The shared outbox coordinator owns durable queue retries separately.
nonisolated enum CalendarServerRecoveryPolicy {
    static let delays: [TimeInterval] = [5, 10, 20]

    static func delay(forAttempt attempt: Int) -> TimeInterval? {
        guard delays.indices.contains(attempt) else { return nil }
        return delays[attempt]
    }
}

/// Only the two visibility codes count; any other failure keeps the generic retry state.
nonisolated enum CalendarAccessDenial: Equatable, Sendable {
    /// The owner shares with friends and the viewer may ask to become one.
    case friendsOnly
    /// Private, family-only, blocked or otherwise closed; no request is offered.
    case forbidden

    init?(error: Error) {
        let code: String?
        switch error as? APIError {
        case .server(status: 403, code: let value)?, .serverWithDetails(status: 403, code: let value, _)?:
            code = value
        default:
            return nil
        }
        switch code {
        case "member.visibility.friendsOnly": self = .friendsOnly
        case "member.visibility.forbidden": self = .forbidden
        default: return nil
        }
    }

    var messageKey: String {
        switch self {
        case .friendsOnly: "member.visibility.friendsOnly"
        case .forbidden: "member.visibility.forbidden"
        }
    }
}

nonisolated enum CalendarFriendRequestState: Equatable, Sendable {
    case idle
    case sending
    case sent
}

nonisolated enum CalendarDutyBatchFileSizeValidation: Equatable, Sendable {
    case allowed
    case tooLarge
    case unavailable
}

private nonisolated struct CalendarMemberMonthPreview: Sendable {
    let calendar: [TeamDayDTO]
    let schedules: [[ScheduleDTO]]
    let duties: [DutyDTO]
    let holidays: [[HolidayDTO]]
    let compared: [OtherDutyResponse]
}

private nonisolated struct CalendarMemberPreviewIdentity: Equatable, Sendable {
    let memberID: MemberID
    let accountID: MemberID?
    let isMine: Bool
    let comparedMemberIDs: Set<MemberID>
}

@MainActor
final class CalendarViewModel: ObservableObject {
    private struct MonthRequestContext: Equatable {
        let year: Int
        let month: Int
        let memberID: MemberID
        let accountID: MemberID?
        let isMine: Bool
        let comparedMemberIDs: Set<MemberID>
        let generation: Int
    }

    private let repository: CalendarRepositoryProtocol
    private let socialRepository: any SocialRepository
    private let cache: any OfflineCacheProviding
    private let outbox: any OfflineOutboxProviding
    private var initialAccountID: MemberID?
    private var monthLoadGeneration = 0
    // Identity requests can overlap a session/team refresh, so month generations
    // alone cannot prevent a delayed member response from restoring stale state.
    private var identityLoadGeneration = 0
    private var prefetchGeneration = 0
    private var prefersOfflineCache: Bool
    private var prefetchTask: Task<Void, Never>?
    // The months a swipe reveals, held only in memory: another member's months are never written
    // to the offline cache, and the owner's cache may be up to a day old. The revision discards
    // in-flight results once the store is invalidated.
    private var memberPreviewIdentity: CalendarMemberPreviewIdentity?
    private var memberPreviews: [OfflineMonthKey: CalendarMemberMonthPreview] = [:]
    private var memberPreviewTasks: [OfflineMonthKey: Task<Void, Never>] = [:]
    private var memberPreviewRevision = 0
    private var serverRecoveryTask: Task<Void, Never>?
    private var widgetSessionGeneration: UInt64?
    private var scheduleRefreshGeneration: UInt64 = 0
    private var todoRefreshGeneration: UInt64 = 0
    private var serverRecoveryPending = false
    private var serverRecoveryNeedsIdentity = false
    private var serverRecoveryAttemptInProgress = false
    private let serverRecoverySleeper: @Sendable (TimeInterval) async throws -> Void
    private let dateFlashSleeper: @Sendable (TimeInterval) async throws -> Void
    private var dateFlashTask: Task<Void, Never>?
    private var dateFlashCount = 0
    /// A date waiting to be spotlit until its day is on screen and nothing hides it.
    private var pendingFlashDate: DateOnly?
    /// Whether the screen has finished appearing with nothing covering the month grid,
    /// so the dim is seen arriving rather than fading in under a push or closing modal.
    private var isDateSpotlightRevealable = false
    private let requestOfflineSync: @MainActor @Sendable (MemberID) async -> Void
    private let clock: @MainActor () -> Date
    private static let preloadFreshness: TimeInterval = 5
    private var preloadTask: Task<Void, Never>?
    private var preloadedAt: Date?
    private(set) var hasOpenedTab = false
    /// Set from the first opening until the refresh behind it succeeds, so one that was
    /// interrupted or failed runs again on the next appearance, still without an alert.
    private var awaitsFirstRefresh = false
    /// Bumped by every completed edit. A month read requested before the edit is read again;
    /// bumping the month generation instead would drop it, along with the edit's own follow-up.
    private var editGeneration = 0
    @Published private(set) var me: MemberDTO?
    @Published private(set) var targetMember: MemberPreviewDTO?
    @Published private(set) var friends: [FriendDTO] = []
    @Published private(set) var team: TeamDTO?
    @Published private(set) var days: [CalendarDayContent] = []
    @Published private(set) var dDays: [DDayDTO] = []
    @Published private(set) var todoBoard: TodoBoardDTO?
    @Published private(set) var canManage = false
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published var scheduleSaveNotice: String?
    @Published private(set) var searchResults: [ScheduleSearchResultDTO] = []

    @Published var year: Int
    @Published var month: Int
    @Published var selectedMemberID: MemberID?
    @Published var selectedDay: CalendarDayContent?
    @Published var searchQuery = ""
    /// The query of the last search that ran; `searchQuery` is only the field being edited.
    @Published private(set) var searchedQuery: String?
    @Published var isSearching = false
    /// The focused day of quick duty editing, a persistent selection.
    @Published var highlightedDate: DateOnly?
    @Published private(set) var dateFlash: CalendarDateFlash?
    /// Selection order defines the legend numbers. Only network and cache identity use a set.
    @Published var comparedMemberIDs: [MemberID] = []
    @Published var isQuickDutyEditing = false
    @Published private(set) var quickDutyDay: CalendarDayContent?
    @Published private(set) var canLoadMoreSearchResults = false
    @Published private(set) var pinnedDDayID: Int64?
    @Published private(set) var isShowingCachedData = false
    @Published private(set) var cacheStoredAt: Date?
    @Published private(set) var isOfflineMode = false
    @Published private(set) var pendingScheduleCount = 0
    @Published var dutyBatchMessage: String?
    /// Set when another member's calendar is closed to the viewer; nothing of theirs is kept.
    @Published private(set) var accessDenial: CalendarAccessDenial?
    @Published private(set) var friendRequestState: CalendarFriendRequestState = .idle
    @Published private(set) var friendRequestErrorMessage: String?
    private var searchPage = 0
    /// Bumped when the search closes, so an answer to a search from before then is dropped.
    private var searchGeneration = 0
    private let initialScheduleID: ScheduleID?
    private let contentFilter: ContentFilterStore
    private let hapticCenter: DPHapticCenter

    init(
        repository: CalendarRepositoryProtocol = CalendarRepository(),
        socialRepository: any SocialRepository = LiveSocialRepository(),
        now: Date = Date(),
        memberID: MemberID? = nil,
        accountID: MemberID? = nil,
        isOffline: Bool = false,
        date: DateOnly? = nil,
        scheduleID: ScheduleID? = nil,
        contentFilter: ContentFilterStore = .shared,
        hapticCenter: DPHapticCenter = .shared,
        cache: any OfflineCacheProviding = OfflineCacheStore.shared,
        outbox: any OfflineOutboxProviding = OfflineOutboxStore.shared,
        serverRecoverySleeper: @escaping @Sendable (TimeInterval) async throws -> Void = { delay in
            try await Task.sleep(for: .seconds(delay))
        },
        requestOfflineSync: @escaping @MainActor @Sendable (MemberID) async -> Void = { accountID in
            await OfflineSyncCoordinator.shared.synchronize(
                accountID: accountID,
                networkStatus: .satisfied
            )
        },
        dateFlashSleeper: @escaping @Sendable (TimeInterval) async throws -> Void = { delay in
            try await Task.sleep(for: .seconds(delay))
        },
        clock: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.repository = repository
        self.socialRepository = socialRepository
        self.cache = cache
        self.outbox = outbox
        initialAccountID = accountID
        prefersOfflineCache = isOffline
        isOfflineMode = isOffline
        self.contentFilter = contentFilter
        self.hapticCenter = hapticCenter
        self.serverRecoverySleeper = serverRecoverySleeper
        self.dateFlashSleeper = dateFlashSleeper
        self.requestOfflineSync = requestOfflineSync
        self.clock = clock
        initialScheduleID = scheduleID
        let initialDate = date.flatMap(CalendarDateSupport.date(from:)) ?? now
        let parts = CalendarDateSupport.calendar.dateComponents([.year, .month], from: initialDate)
        year = parts.year ?? 2026
        month = parts.month ?? 1
        selectedMemberID = memberID
        pendingFlashDate = date
    }

    deinit {
        dateFlashTask?.cancel()
        preloadTask?.cancel()
        prefetchTask?.cancel()
        serverRecoveryTask?.cancel()
        memberPreviewTasks.values.forEach { $0.cancel() }
    }

    var targetMemberID: MemberID? { selectedMemberID ?? me?.id }
    var isMyCalendar: Bool { targetMemberID == me?.id }
    var canEdit: Bool { isMyCalendar || canManage }
    func canEditSchedule(_ schedule: ScheduleDTO) -> Bool {
        !isOfflineMode && (schedule.canEdit ?? (canEdit && !schedule.isTagged))
    }

    var canEditDuty: Bool { canEdit && team != nil }
    var canSearchSchedules: Bool { canEdit }
    var targetName: String {
        guard let targetMemberID else { return me?.name ?? "" }
        if targetMemberID == me?.id { return me?.name ?? "" }
        return friends.first(where: { $0.id == targetMemberID })?.name ?? targetMember?.name ?? ""
    }
    var targetHasProfilePhoto: Bool {
        guard let targetMemberID else { return me?.hasProfilePhoto ?? false }
        if targetMemberID == me?.id { return me?.hasProfilePhoto ?? false }
        return friends.first(where: { $0.id == targetMemberID })?.hasProfilePhoto
            ?? targetMember?.hasProfilePhoto
            ?? false
    }
    var targetProfilePhotoVersion: Int64 {
        guard let targetMemberID else { return me?.profilePhotoVersion ?? 0 }
        if targetMemberID == me?.id { return me?.profilePhotoVersion ?? 0 }
        return friends.first(where: { $0.id == targetMemberID })?.profilePhotoVersion
            ?? targetMember?.profilePhotoVersion
            ?? 0
    }
    var dutySummaryDuties: [DutyDTO] {
        days.filter(\.cell.isCurrentMonth).compactMap(\.duty)
    }

    var visibleDutyTypes: [DutyTypeDTO] { team?.dutyTypes.filter { !$0.hidden } ?? [] }

    /// Capped at three like the web; neither the API nor the month cache enforces it. One
    /// canonical set keeps the cache identity equal to the request that populated `otherDuties`.
    private var activeComparedMemberIDs: Set<MemberID> {
        let normalized = isMyCalendar
            ? CalendarComparisonPolicy.normalizedSelection(comparedMemberIDs, friends: friends)
            : comparedMemberIDs
        return Set(normalized.prefix(CalendarComparisonPolicy.maximumSelectionCount))
    }

    func configure(
        accountID: MemberID,
        isOffline: Bool,
        sessionGeneration: UInt64? = nil
    ) {
        if initialAccountID != accountID
            || prefersOfflineCache != isOffline
            || widgetSessionGeneration != sessionGeneration {
            monthLoadGeneration += 1
            scheduleRefreshGeneration &+= 1
            todoRefreshGeneration &+= 1
            identityLoadGeneration &+= 1
            invalidatePreload()
            invalidatePrefetch()
            invalidateMemberMonthPreviews()
        }
        if initialAccountID != accountID {
            cancelServerRecovery(clearPending: true)
        } else if isOffline {
            cancelServerRecovery(clearPending: false)
        }
        initialAccountID = accountID
        prefersOfflineCache = isOffline
        setIfChanged(\.isOfflineMode, to: isOffline)
        widgetSessionGeneration = sessionGeneration
    }

    /// Clears the cached identity so the next load re-reads `/members/me` and picks up the new
    /// team instead of the no-team snapshot.
    func refreshIdentityAfterTeamChange() async {
        guard isMyCalendar else { return }
        identityLoadGeneration &+= 1
        monthLoadGeneration += 1
        invalidatePrefetch()
        me = nil
        team = nil
        canManage = false
        await load()
    }

    /// Team management can change duty colors while this tab remains mounted, so its in-memory
    /// month must not be reused.
    func refreshAfterCalendarTabReturn() async {
        // `openTab()` owns the refresh until the first one is done.
        guard !awaitsFirstRefresh, let currentMember = me, isMyCalendar, !isLoading else { return }
        guard days.count == 42,
              days.contains(where: { $0.cell.isCurrentMonth && $0.cell.year == year && $0.cell.month == month })
        else {
            await load()
            return
        }
        identityLoadGeneration &+= 1
        monthLoadGeneration += 1
        invalidatePrefetch()

        let identityGeneration = identityLoadGeneration
        let refreshMonthGeneration = monthLoadGeneration
        let accountID = currentMember.id
        // The displayed month stays interactive during a tab refresh. A foreground
        // month request supersedes this refresh and owns its own loading lock.
        setIfChanged(\.errorMessage, to: nil)

        func isCurrentRefresh(monthGeneration: Int) -> Bool {
            isCurrentIdentityLoad(identityGeneration, accountID: accountID)
                && isMyCalendar
                && monthLoadGeneration == monthGeneration
        }

        var teamRefreshFailed = false
        if let teamID = currentMember.teamId {
            do {
                let refreshedTeam = try await repository.team(id: teamID)
                guard isCurrentRefresh(monthGeneration: refreshMonthGeneration) else { return }
                setIfChanged(\.team, to: refreshedTeam)
            } catch is CancellationError {
                return
            } catch {
                teamRefreshFailed = true
            }
        } else {
            setIfChanged(\.team, to: nil)
        }
        guard isCurrentRefresh(monthGeneration: refreshMonthGeneration) else { return }

        do {
            try await loadMonth(forceOnlineRequest: true)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentRefresh(monthGeneration: refreshMonthGeneration + 1) else { return }
            errorMessage = CalendarLocalization.text("calendar.error.load")
            return
        }
        guard isCurrentRefresh(monthGeneration: refreshMonthGeneration + 1) else { return }

        if teamRefreshFailed {
            errorMessage = CalendarLocalization.text("calendar.error.load")
        }
        startPrefetchIfNeeded()
    }

    /// A pending server recovery remains resumable when the same view reappears.
    func cancelBackgroundTasks() {
        invalidatePrefetch()
        invalidateMemberMonthPreviews()
        cancelServerRecovery(clearPending: false)
    }

    func resumeServerRecoveryIfNeeded() {
        if serverRecoveryPending, !prefersOfflineCache, isOfflineMode {
            scheduleServerRecovery()
        } else if !isOfflineMode {
            startPrefetchIfNeeded()
            startMemberMonthPreviews()
        }
    }

    /// Called by the app-level outbox coordinator after a successful drain. No haptic, because
    /// the user did not start this refresh.
    func handleOfflineSyncCompleted() async {
        guard cacheAccountID != nil else { return }
        cancelServerRecovery(clearPending: true)
        // The drain notification can arrive before the availability observer updates this view,
        // so clear the cache-only preference here or the load would read the cache.
        prefersOfflineCache = false
        isOfflineMode = false
        await load()
    }

    /// Session availability can remain online when only a calendar request failed, so waiting
    /// for the session observer would keep the cached calendar until the next month change.
    func handleNetworkBecameReachable() async {
        guard !prefersOfflineCache,
              isOfflineMode,
              !serverRecoveryAttemptInProgress,
              isMyCalendar,
              let accountID = cacheAccountID
        else { return }

        cancelServerRecovery(clearPending: false)
        serverRecoveryPending = true
        switch await attemptServerRecovery(accountID: accountID) {
        case .recovered, .stop:
            serverRecoveryPending = false
        case .retry:
            scheduleServerRecovery()
        }
    }

    // MARK: Root tab

    /// Shows the stored month while the server is still to be asked, so this is not offline mode
    /// and sets none of its flags.
    func showCachedMonth() async {
        guard !usesUITestingFixture,
              !prefersOfflineCache,
              !isOfflineMode,
              days.isEmpty,
              let accountID = initialAccountID,
              selectedMemberID == nil || selectedMemberID == accountID
        else { return }
        let key = OfflineMonthKey(year: year, month: month)
        let sessionGeneration = widgetSessionGeneration
        guard let account = await cache.loadAccount(memberID: accountID),
              account.memberID == accountID,
              let snapshot = await cache.loadMonth(accountID: accountID, key: key),
              snapshot.accountID == accountID,
              snapshot.key == key,
              snapshot.isCurrentSchema
        else { return }
        let cachedTodoBoard = await cache.loadTodoBoard(accountID: accountID)
        let pending = await outbox.entries(accountID: accountID)
        guard !Task.isCancelled,
              !prefersOfflineCache,
              !isOfflineMode,
              days.isEmpty,
              initialAccountID == accountID,
              widgetSessionGeneration == sessionGeneration,
              year == key.year,
              month == key.month
        else { return }

        // A preload in flight may already have read a newer identity.
        if me == nil {
            me = Self.member(from: account.profile)
            friends = account.friends
        }
        if team == nil, account.team?.id == me?.teamId {
            setIfChanged(\.team, to: account.team)
        }
        if selectedMemberID == nil { selectedMemberID = accountID }
        dDays = account.dDays.sorted(by: DDayDTO.listOrder)
        todoBoard = cachedTodoBoard
        applyMonth(
            snapshot,
            comparing: activeComparedMemberIDs,
            memberID: accountID,
            pending: pending
        )
    }

    /// Loads the member's own month before the tab is opened. Nothing reports a failure:
    /// opening the tab loads again and owns the feedback.
    func preload() async {
        guard !usesUITestingFixture,
              !hasOpenedTab,
              !prefersOfflineCache,
              initialAccountID != nil,
              preloadTask == nil
        else { return }
        let task = Task { [weak self] in
            _ = try? await self?.loadAhead()
        }
        preloadTask = task
        await task.value
    }

    private func loadAhead() async throws {
        try await loadOnlineIdentity()
        // With a month on screen, a load in progress is the user's own and must not be replaced.
        guard let memberID = targetMemberID, days.isEmpty || !isLoading else { return }
        let context = beginMonthRequest(memberID: memberID)
        try await loadMonthFromServer(context: context, startsNeighbourPreviews: false)
        if isCurrentMonthRequest(context) { preloadedAt = clock() }
    }

    /// Drops what was loaded ahead for a session or team that is no longer current. A month that
    /// is already in memory stays, and the first opening refreshes it.
    func invalidatePreload() {
        preloadTask?.cancel()
        preloadTask = nil
        preloadedAt = nil
    }

    /// Called every time the root tab appears.
    func openTab() async {
        if !hasOpenedTab {
            hasOpenedTab = true
            awaitsFirstRefresh = true
            selectCurrentMonthIfItChanged()
        }
        guard awaitsFirstRefresh, !prefersOfflineCache, !usesUITestingFixture else {
            // Offline, a month loaded ahead is still opened as the stored one, with its banner.
            if days.isEmpty || awaitsFirstRefresh {
                awaitsFirstRefresh = false
                await load()
            } else {
                resumeServerRecoveryIfNeeded()
            }
            return
        }

        await showCachedMonth()
        if let preloadTask {
            let showsLoading = days.isEmpty
            if showsLoading { isLoading = true }
            await preloadTask.value
            if showsLoading { isLoading = false }
        }
        guard !Task.isCancelled else { return }

        if days.isEmpty {
            // A preload that failed halfway leaves an identity without its team.
            setIfChanged(\.me, to: nil)
            await load()
            awaitsFirstRefresh = Task.isCancelled
        } else if isPreloadFresh {
            awaitsFirstRefresh = false
            resumeServerRecoveryIfNeeded()
        } else {
            awaitsFirstRefresh = await !refreshQuietly()
        }
    }

    /// A schedule still queued then may have been sent since, so it never counts as fresh.
    private var isPreloadFresh: Bool {
        guard let preloadedAt, pendingScheduleCount == 0 else { return false }
        return (0..<Self.preloadFreshness).contains(clock().timeIntervalSince(preloadedAt))
    }

    /// The model exists from launch on, which can be a month before the first opening.
    private func selectCurrentMonthIfItChanged() {
        let current = CalendarDateSupport.calendar.dateComponents([.year, .month], from: clock())
        guard let currentYear = current.year,
              let currentMonth = current.month,
              (currentYear, currentMonth) != (year, month)
        else { return }
        invalidatePreload()
        year = currentYear
        month = currentMonth
        days = []
    }

    /// Refreshes behind the visible month. The user did not ask for it, so a failure keeps the
    /// month without an alert; an unreachable server still switches to the offline path.
    private func refreshQuietly() async -> Bool {
        do {
            try await loadIdentityAndMonth(quietly: true)
            return !Task.isCancelled
        } catch {
            if isOfflineMode, !Task.isCancelled { scheduleServerRecovery() }
            return false
        }
    }

    private var usesUITestingFixture: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-ui-testing-authenticated")
#else
        false
#endif
    }

    // MARK: Loading

    func load(emitErrorFeedback: Bool = false) async {
#if DEBUG
        if usesUITestingFixture {
            loadUITestingFixture()
            return
        }
#endif
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await loadIdentityAndMonth()
        } catch is CancellationError {
            return
        } catch {
            if presentAccessDenial(for: error) { return }
            errorMessage = CalendarLocalization.text("calendar.error.load")
            if emitErrorFeedback { emit(.error) }
        }
    }

    private func loadIdentityAndMonth(quietly: Bool = false) async throws {
        if prefersOfflineCache {
            guard try await restoreCachedIdentity() else { throw APIError.transport }
        } else if quietly || me == nil {
            do {
                try await loadOnlineIdentity()
            } catch {
                guard isRecoverableOfflineError(error) else {
                    throw error
                }
                guard try await restoreCachedIdentity() else { throw error }
                isOfflineMode = true
                serverRecoveryNeedsIdentity = true
            }
        }
        // A month the user asked for meanwhile is the newer request.
        if quietly, isLoading { return }
        try await loadMonth()
        startPendingDateFlashIfReady()
        if isOfflineMode {
            scheduleServerRecovery()
        }
        setIfChanged(\.pendingScheduleCount, to: pendingScheduleEntryCount(
            await outbox.entries(accountID: cacheAccountID ?? 0)
        ))
        startPrefetchIfNeeded()
    }

    /// `@Published` announces an equal value too, which would redraw an unchanged calendar.
    private func setIfChanged<Value: Equatable>(
        _ keyPath: ReferenceWritableKeyPath<CalendarViewModel, Value>,
        to value: Value
    ) {
        guard self[keyPath: keyPath] != value else { return }
        self[keyPath: keyPath] = value
    }

    /// Drops everything loaded for that member, so nothing private stays on screen.
    private func presentAccessDenial(for error: Error) -> Bool {
        guard !isMyCalendar, let denial = CalendarAccessDenial(error: error) else { return false }
        monthLoadGeneration += 1
        invalidateMemberMonthPreviews()
        accessDenial = denial
        errorMessage = nil
        targetMember = nil
        team = nil
        canManage = false
        days = []
        dDays = []
        selectedDay = nil
        quickDutyDay = nil
        isQuickDutyEditing = false
        searchResults = []
        return true
    }

    /// The calendar stays closed until the owner accepts; this only changes the denial's action.
    func sendFriendRequestFromAccessDenial() async {
        guard accessDenial == .friendsOnly,
              friendRequestState == .idle,
              !isMyCalendar,
              let memberID = targetMemberID
        else { return }
        friendRequestState = .sending
        friendRequestErrorMessage = nil
        do {
            try await socialRepository.sendFriendRequest(to: memberID)
            guard targetMemberID == memberID else { return }
            friendRequestState = .sent
            emit(.success)
        } catch {
            guard targetMemberID == memberID else { return }
            switch Self.serverCode(of: error) {
            case "friend.request.alreadyRequested":
                // An earlier request is still waiting, which is the state the tap asked for.
                friendRequestState = .sent
            case "friend.request.alreadyFriend":
                friendRequestState = .idle
                await load()
            default:
                friendRequestState = .idle
                friendRequestErrorMessage = CalendarLocalization.text("social.error.sendFriend", table: "Social")
                emit(.error)
            }
        }
    }

    private static func serverCode(of error: Error) -> String? {
        switch error as? APIError {
        case .server(_, let code)?, .serverWithDetails(_, let code, _)?: code
        default: nil
        }
    }

    private var cacheAccountID: MemberID? {
        initialAccountID ?? me?.id
    }

    /// Drops selected friends who can no longer be compared (for example after a team is
    /// removed) before they affect the count, cache identity, or API payload.
    private func pruneUnavailableFriendComparisons() {
        guard isMyCalendar else { return }
        let normalized = CalendarComparisonPolicy.normalizedSelection(
            comparedMemberIDs,
            friends: friends
        )
        guard normalized != comparedMemberIDs else { return }
        comparedMemberIDs = normalized
    }

    private func beginMonthRequest(memberID: MemberID) -> MonthRequestContext {
        monthLoadGeneration += 1
        scheduleRefreshGeneration &+= 1
        todoRefreshGeneration &+= 1
        if memberPreviewIdentity != nil, memberPreviewIdentity != currentMemberPreviewIdentity {
            invalidateMemberMonthPreviews()
        }
        return MonthRequestContext(
            year: year,
            month: month,
            memberID: memberID,
            accountID: cacheAccountID,
            isMine: memberID == me?.id,
            comparedMemberIDs: activeComparedMemberIDs,
            generation: monthLoadGeneration
        )
    }

    private func isCurrentMonthRequest(_ context: MonthRequestContext) -> Bool {
        !Task.isCancelled
            && context.generation == monthLoadGeneration
            && context.year == year
            && context.month == month
            && context.memberID == targetMemberID
            && context.accountID == cacheAccountID
            && context.isMine == isMyCalendar
            && context.comparedMemberIDs == activeComparedMemberIDs
    }

    private func loadOnlineIdentity() async throws {
        identityLoadGeneration &+= 1
        let generation = identityLoadGeneration
        let accountID = cacheAccountID
        let member = try await repository.member()
        guard isCurrentIdentityLoad(generation, accountID: accountID) else { throw CancellationError() }
        setIfChanged(\.me, to: member)
        let loadedFriends = try await repository.friends()
        guard isCurrentIdentityLoad(generation, accountID: accountID) else { throw CancellationError() }
        setIfChanged(\.friends, to: loadedFriends)
        if let initialScheduleID {
            let schedule = try await repository.scheduleBasic(id: initialScheduleID)
            guard isCurrentIdentityLoad(generation, accountID: accountID) else { throw CancellationError() }
            if selectedMemberID == nil {
                selectedMemberID = schedule.memberId
            }
            if let date = CalendarDateSupport.date(from: schedule.startDateTime) {
                let parts = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: date)
                year = parts.year ?? year
                month = parts.month ?? month
                pendingFlashDate = DateOnly(rawValue: String(format: "%04d-%02d-%02d", year, month, parts.day ?? 1))
            }
        }
        if selectedMemberID == nil { selectedMemberID = member.id }
        pruneUnavailableFriendComparisons()
        if let selectedMemberID,
           selectedMemberID != member.id,
           !friends.contains(where: { $0.id == selectedMemberID }) {
            let loadedTargetMember = try await repository.member(id: selectedMemberID)
            guard isCurrentIdentityLoad(generation, accountID: accountID) else { throw CancellationError() }
            targetMember = loadedTargetMember
        }
        let targetTeamID = selectedMemberID == member.id
            ? member.teamId
            : friends.first(where: { $0.id == selectedMemberID })?.teamId ?? targetMember?.teamId
        if let teamID = targetTeamID {
            let loadedTeam = try await repository.team(id: teamID)
            guard isCurrentIdentityLoad(generation, accountID: accountID) else { throw CancellationError() }
            setIfChanged(\.team, to: loadedTeam)
        } else {
            setIfChanged(\.team, to: nil)
        }
        if member.id == cacheAccountID {
            var ownDDays = dDays
            var ownTeam = team
            if !isMyCalendar, let accountID = cacheAccountID {
                // What is loaded here belongs to the other member, so the stored ones stay.
                let stored = await cache.loadAccount(memberID: accountID)
                ownDDays = stored?.dDays ?? []
                ownTeam = stored?.team
            }
            guard isCurrentIdentityLoad(generation, accountID: accountID) else { throw CancellationError() }
            try? await cache.saveAccount(OfflineAccountSnapshot(
                member: member,
                friends: friends,
                dDays: ownDDays,
                team: ownTeam,
                storedAt: .now
            ))
        }
    }

    private func isCurrentIdentityLoad(
        _ generation: Int,
        accountID: MemberID? = nil
    ) -> Bool {
        !Task.isCancelled
            && generation == identityLoadGeneration
            && (accountID == nil || accountID == cacheAccountID)
    }

    private func restoreCachedIdentity() async throws -> Bool {
        identityLoadGeneration &+= 1
        let generation = identityLoadGeneration
        guard let accountID = cacheAccountID else { return false }
        let snapshot = await cache.loadAccount(memberID: accountID)
        guard isCurrentIdentityLoad(generation, accountID: accountID) else {
            throw CancellationError()
        }
        guard let snapshot, snapshot.memberID == accountID else { return false }

        let loadedMember = Self.member(from: snapshot.profile)
        let loadedFriends = snapshot.friends
        let loadedDDays = snapshot.dDays.sorted(by: DDayDTO.listOrder)
        let loadedTodoBoard = await cache.loadTodoBoard(accountID: accountID)
        guard isCurrentIdentityLoad(generation, accountID: accountID) else {
            throw CancellationError()
        }

        // Publish the complete snapshot only after both cache reads have passed
        // the same generation/account check; these MainActor writes are contiguous.
        me = loadedMember
        friends = loadedFriends
        dDays = loadedDDays
        if selectedMemberID == nil { selectedMemberID = loadedMember.id }
        pruneUnavailableFriendComparisons()
        todoBoard = loadedTodoBoard
        isOfflineMode = true
        if let loadedTodoBoard,
           let sessionGeneration = widgetSessionGeneration {
            publishTodoWidgetSnapshot(
                accountID: accountID,
                board: loadedTodoBoard,
                updatedAt: snapshot.storedAt,
                sessionGeneration: sessionGeneration
            )
        }
        return true
    }

    private static func member(from profile: OfflineProfileSnapshot) -> MemberDTO {
        MemberDTO(
            id: profile.memberID,
            name: profile.name,
            email: profile.email,
            teamId: profile.teamID,
            team: profile.teamName,
            calendarVisibility: profile.calendarVisibility,
            kakaoId: nil,
            naverId: nil,
            appleId: nil,
            hasPassword: profile.hasPassword,
            hasProfilePhoto: profile.hasProfilePhoto,
            profilePhotoVersion: profile.profilePhotoVersion
        )
    }

    func loadMonth(
        scheduleRecovery: Bool = true,
        forceOnlineRequest: Bool = false
    ) async throws {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-authenticated") {
            loadUITestingFixture()
            return
        }
#endif
        guard let memberID = targetMemberID else { throw APIError.invalidResponse }
        pruneUnavailableFriendComparisons()
        let context = beginMonthRequest(memberID: memberID)
        if isOfflineMode, !forceOnlineRequest {
            guard context.isMine, let accountID = context.accountID else {
                throw APIError.transport
            }
            let snapshot = await cache.loadMonth(
                accountID: accountID,
                key: OfflineMonthKey(year: context.year, month: context.month)
            )
            guard isCurrentMonthRequest(context) else { return }
            guard let snapshot else { throw APIError.transport }
            let pending = await pendingEntries(for: context)
            guard isCurrentMonthRequest(context) else { return }
            applyCachedMonth(snapshot, context: context, pending: pending)
            isShowingCachedData = true
            return
        }

        do {
            try await loadMonthFromServer(context: context)
        } catch {
            guard isCurrentMonthRequest(context) else { return }
            guard isRecoverableOfflineError(error),
                  context.isMine,
                  let accountID = context.accountID
            else { throw error }
            let snapshot = await cache.loadMonth(
                accountID: accountID,
                key: OfflineMonthKey(year: context.year, month: context.month)
            )
            guard isCurrentMonthRequest(context) else { return }
            guard let snapshot else { throw error }
            if let accountID = context.accountID {
                if todoBoard == nil {
                    let cachedTodoBoard = await cache.loadTodoBoard(accountID: accountID)
                    guard isCurrentMonthRequest(context) else { return }
                    todoBoard = cachedTodoBoard
                }
                if dDays.isEmpty {
                    let account = await cache.loadAccount(memberID: accountID)
                    guard isCurrentMonthRequest(context) else { return }
                    if let account {
                        dDays = account.dDays.sorted(by: DDayDTO.listOrder)
                    }
                }
            }
            let pending = await pendingEntries(for: context)
            guard isCurrentMonthRequest(context) else { return }
            applyCachedMonth(snapshot, context: context, pending: pending)
            isOfflineMode = true
            isShowingCachedData = true
            cacheStoredAt = snapshot.storedAt
            if scheduleRecovery {
                scheduleServerRecovery()
                // Let the recovery task enter its first wait, so a test with a zero-delay
                // recovery stays deterministic.
                await Task.yield()
            }
        }
    }

    private struct ServerMonth {
        let calendar: [TeamDayDTO]
        let duties: [DutyDTO]
        let schedules: [[ScheduleDTO]]
        let holidays: [[HolidayDTO]]
        let dDays: [DDayDTO]
        let canManage: Bool
        let todoBoard: TodoBoardDTO?
        let compared: [OtherDutyResponse]
    }

    private func fetchMonth(context: MonthRequestContext) async throws -> ServerMonth {
        async let calendarResult = repository.calendar(year: context.year, month: context.month)
        async let dutiesResult = repository.duties(memberID: context.memberID, year: context.year, month: context.month)
        async let schedulesResult = repository.schedules(memberID: context.memberID, year: context.year, month: context.month)
        async let holidaysResult = repository.holidays(year: context.year, month: context.month)
        async let dDaysResult = repository.dDays(memberID: context.memberID, isMine: context.isMine)
        async let manageResult = context.isMine ? false : repository.canManage(memberID: context.memberID)
        async let todoResult: TodoBoardDTO? = context.isMine ? repository.todoBoard() : nil
        async let comparedResult = repository.otherDuties(memberIDs: Array(context.comparedMemberIDs.sorted()), year: context.year, month: context.month)

        let calendar = try await calendarResult
        let cells = CalendarDateSupport.cells(year: context.year, month: context.month, serverDays: calendar)
        guard cells.count == 42 else { throw APIError.invalidResponse }
        return ServerMonth(
            calendar: calendar,
            duties: try await dutiesResult,
            schedules: try await schedulesResult,
            holidays: try await holidaysResult,
            dDays: try await dDaysResult,
            canManage: try await manageResult,
            todoBoard: try await todoResult,
            compared: try await comparedResult
        )
    }

    private func loadMonthFromServer(
        context: MonthRequestContext,
        startsNeighbourPreviews: Bool = true
    ) async throws {
        var requestStartedAt: Date
        var requestEditGeneration: Int
        var loaded: ServerMonth
        var pending: [OfflineOutboxEntry]?
        repeat {
            requestStartedAt = Date()
            requestEditGeneration = editGeneration
            loaded = try await fetchMonth(context: context)
            guard isCurrentMonthRequest(context) else { return }
            pending = await pendingEntries(for: context)
            guard isCurrentMonthRequest(context) else { return }
        } while requestEditGeneration != editGeneration

        setIfChanged(\.accessDenial, to: nil)
        setIfChanged(\.friendRequestErrorMessage, to: nil)
        setIfChanged(\.canManage, to: loaded.canManage)
        setIfChanged(\.todoBoard, to: loaded.todoBoard)
        setIfChanged(\.dDays, to: loaded.dDays.sorted(by: DDayDTO.listOrder))
        applyMonth(
            year: context.year,
            month: context.month,
            calendar: loaded.calendar,
            schedules: loaded.schedules,
            duties: loaded.duties,
            holidays: loaded.holidays,
            compared: loaded.compared,
            memberID: context.memberID,
            pending: pending
        )
        let finalSchedules = days.map(\.schedules)
        setIfChanged(\.isOfflineMode, to: false)
        setIfChanged(\.isShowingCachedData, to: false)
        setIfChanged(\.cacheStoredAt, to: nil)
        if !serverRecoveryAttemptInProgress {
            cancelServerRecovery(clearPending: true)
        }
        if startsNeighbourPreviews { startMemberMonthPreviews() }

        guard isCurrentMonthRequest(context),
              context.isMine,
              let accountID = context.accountID,
              accountID == context.memberID
        else { return }
        // Best effort: a filesystem failure must not turn a successful response into an error.
        try? await cache.saveMonth(OfflineMonthSnapshot(
            accountID: accountID,
            key: OfflineMonthKey(year: context.year, month: context.month),
            calendar: loaded.calendar,
            schedules: finalSchedules,
            duties: loaded.duties,
            holidays: loaded.holidays,
            otherDuties: loaded.compared,
            comparedMemberIDs: context.comparedMemberIDs,
            storedAt: requestStartedAt
        ))
        if isCurrentMonthRequest(context) {
            publishWidgetSnapshot(
                accountID: accountID,
                key: OfflineMonthKey(year: context.year, month: context.month),
                calendar: loaded.calendar,
                schedules: finalSchedules,
                duties: loaded.duties,
                holidays: loaded.holidays,
                updatedAt: requestStartedAt
            )
        }
        guard isCurrentMonthRequest(context) else { return }
        if let member = me, member.id == accountID {
            try? await cache.saveAccount(OfflineAccountSnapshot(
                member: member,
                friends: friends,
                dDays: dDays,
                team: team,
                storedAt: .now
            ))
        }
        guard isCurrentMonthRequest(context) else { return }
        if let board = todoBoard {
            try? await cache.saveTodoBoard(accountID: accountID, board: board, now: .now)
            if isCurrentMonthRequest(context) {
                publishTodoWidgetSnapshot(
                    accountID: accountID,
                    board: board,
                    updatedAt: requestStartedAt
                )
            }
        }
    }

    private func applyCachedMonth(
        _ snapshot: OfflineMonthSnapshot,
        context: MonthRequestContext,
        pending: [OfflineOutboxEntry]?
    ) {
        applyMonth(
            snapshot,
            comparing: context.comparedMemberIDs,
            memberID: context.memberID,
            pending: pending
        )
        cacheStoredAt = snapshot.storedAt
        if context.isMine,
           let accountID = context.accountID,
           accountID == context.memberID {
            publishWidgetSnapshotIfMissing(snapshot)
        }
    }

    private func applyMonth(
        _ snapshot: OfflineMonthSnapshot,
        comparing memberIDs: Set<MemberID>,
        memberID: MemberID,
        pending: [OfflineOutboxEntry]?
    ) {
        applyMonth(
            year: snapshot.key.year,
            month: snapshot.key.month,
            calendar: snapshot.calendar,
            schedules: snapshot.schedules,
            duties: snapshot.duties,
            holidays: snapshot.holidays,
            compared: Self.comparedDuties(in: snapshot, memberIDs: memberIDs),
            memberID: memberID,
            pending: pending
        )
    }

    /// A legacy snapshot has a nil selection. Treat it as a mismatch: its schedules and
    /// duties stay useful, but another member's duties never leak.
    private static func comparedDuties(
        in snapshot: OfflineMonthSnapshot,
        memberIDs: Set<MemberID>
    ) -> [OtherDutyResponse] {
        guard snapshot.comparedMemberIDs == memberIDs else { return [] }
        return snapshot.otherDuties.filter { memberIDs.contains($0.memberId) }
    }

    /// The offline snapshot comes before waiting for an in-flight fetch, so a slow network never
    /// holds the swipe on date-only cells the cache could fill.
    func cachedMonthPreview(year: Int, month: Int) async -> [CalendarDayContent]? {
        if let ready = readyMonthPreview(year: year, month: month) { return ready }
        if let offline = await offlineMonthPreview(year: year, month: month) { return offline }
        return await memberMonthPreview(key: OfflineMonthKey(year: year, month: month))
    }

    private func offlineMonthPreview(year: Int, month: Int) async -> [CalendarDayContent]? {
        guard let memberID = targetMemberID,
              isMyCalendar,
              let accountID = cacheAccountID,
              accountID == memberID
        else { return nil }

        let comparisonIDs = activeComparedMemberIDs
        let key = OfflineMonthKey(year: year, month: month)
        guard let snapshot = await cache.loadMonth(accountID: accountID, key: key),
              snapshot.accountID == accountID,
              snapshot.key == key,
              snapshot.isCurrentSchema,
              targetMemberID == memberID,
              cacheAccountID == accountID,
              isMyCalendar,
              activeComparedMemberIDs == comparisonIDs
        else { return nil }

        return makeMonthDays(
            cells: CalendarDateSupport.cells(year: year, month: month, serverDays: snapshot.calendar),
            schedules: snapshot.schedules,
            duties: snapshot.duties,
            holidays: snapshot.holidays,
            compared: Self.comparedDuties(in: snapshot, memberIDs: comparisonIDs)
        )
    }

    func readyMonthPreview(year: Int, month: Int) -> [CalendarDayContent]? {
        guard !isOfflineMode,
              let identity = memberPreviewIdentity,
              identity == currentMemberPreviewIdentity,
              let preview = memberPreviews[OfflineMonthKey(year: year, month: month)]
        else { return nil }
        let cells = CalendarDateSupport.cells(year: year, month: month, serverDays: preview.calendar)
        guard cells.count == 42 else { return nil }
        return makeMonthDays(
            cells: cells,
            schedules: preview.schedules,
            duties: preview.duties,
            holidays: preview.holidays,
            compared: preview.compared
        )
    }

    private var currentMemberPreviewIdentity: CalendarMemberPreviewIdentity? {
        guard let memberID = targetMemberID else { return nil }
        return CalendarMemberPreviewIdentity(
            memberID: memberID,
            accountID: cacheAccountID,
            isMine: isMyCalendar,
            comparedMemberIDs: activeComparedMemberIDs
        )
    }

    private func memberMonthPreview(key: OfflineMonthKey) async -> [CalendarDayContent]? {
        if let ready = readyMonthPreview(year: key.year, month: key.month) { return ready }
        guard let identity = memberPreviewIdentity,
              identity == currentMemberPreviewIdentity,
              let task = memberPreviewTasks[key]
        else { return nil }
        let revision = memberPreviewRevision
        await task.value
        guard !Task.isCancelled, revision == memberPreviewRevision else { return nil }
        return readyMonthPreview(year: key.year, month: key.month)
    }

    /// Failures stay silent: the committed month load owns feedback.
    private func startMemberMonthPreviews() {
        invalidateMemberMonthPreviews()
        // Same gate as the owner prefetch: test doubles and guest screens never
        // start background requests.
        guard initialAccountID != nil,
              !isOfflineMode,
              let identity = currentMemberPreviewIdentity
        else { return }
        memberPreviewIdentity = identity
        let revision = memberPreviewRevision
        let visible = OfflineMonthKey(year: year, month: month)
        for key in [visible.offsetByMonths(-1), visible.offsetByMonths(1)] {
            let repository = repository
            memberPreviewTasks[key] = Task { [weak self] in
                let preview = await Self.fetchMemberMonthPreview(
                    repository: repository,
                    key: key,
                    identity: identity
                )
                guard let self,
                      let preview,
                      !Task.isCancelled,
                      revision == self.memberPreviewRevision,
                      identity == self.currentMemberPreviewIdentity,
                      !self.isOfflineMode
                else { return }
                self.memberPreviews[key] = preview
            }
        }
    }

    private func invalidateMemberMonthPreviews() {
        memberPreviewRevision &+= 1
        memberPreviewTasks.values.forEach { $0.cancel() }
        memberPreviewTasks = [:]
        memberPreviews = [:]
        memberPreviewIdentity = nil
    }

    private nonisolated static func fetchMemberMonthPreview(
        repository: CalendarRepositoryProtocol,
        key: OfflineMonthKey,
        identity: CalendarMemberPreviewIdentity
    ) async -> CalendarMemberMonthPreview? {
        async let calendar = repository.calendar(year: key.year, month: key.month)
        async let duties = repository.duties(memberID: identity.memberID, year: key.year, month: key.month)
        async let schedules = repository.schedules(memberID: identity.memberID, year: key.year, month: key.month)
        async let holidays = repository.holidays(year: key.year, month: key.month)
        async let compared = repository.otherDuties(
            memberIDs: Array(identity.comparedMemberIDs.sorted()),
            year: key.year,
            month: key.month
        )
        do {
            return CalendarMemberMonthPreview(
                calendar: try await calendar,
                schedules: try await schedules,
                duties: try await duties,
                holidays: try await holidays,
                compared: try await compared
            )
        } catch {
            return nil
        }
    }

    private func applyMonth(
        year: Int,
        month: Int,
        calendar: [TeamDayDTO],
        schedules: [[ScheduleDTO]],
        duties: [DutyDTO],
        holidays: [[HolidayDTO]],
        compared: [OtherDutyResponse],
        memberID: MemberID,
        pending: [OfflineOutboxEntry]?
    ) {
        let cells = CalendarDateSupport.cells(year: year, month: month, serverDays: calendar)
        guard cells.count == 42 else { return }
        let pinKey = pinnedDDayKey(memberID)
        setIfChanged(
            \.pinnedDDayID,
            to: UserDefaults.standard.object(forKey: pinKey) == nil ? nil : Int64(UserDefaults.standard.integer(forKey: pinKey))
        )
        if let pending {
            setIfChanged(\.pendingScheduleCount, to: pendingScheduleEntryCount(pending))
        }
        setIfChanged(\.days, to: overlaying(
            pending ?? [],
            on: makeMonthDays(
                cells: cells,
                schedules: schedules,
                duties: duties,
                holidays: holidays,
                compared: compared
            ),
            year: year,
            month: month
        ))
        rebindPresentedDays()
    }

    private func makeMonthDays(
        cells: [CalendarCell],
        schedules: [[ScheduleDTO]],
        duties: [DutyDTO],
        holidays: [[HolidayDTO]],
        compared: [OtherDutyResponse]
    ) -> [CalendarDayContent] {
        let activeTodos = (todoBoard?.todo ?? []) + (todoBoard?.inProgress ?? [])
        return cells.enumerated().map { index, cell in
            CalendarDayContent(
                cell: cell,
                duty: duties.first { $0.year == cell.year && $0.month == cell.month && $0.day == cell.day },
                schedules: index < schedules.count ? schedules[index] : [],
                holidays: index < holidays.count ? holidays[index] : [],
                todos: activeTodos.filter { $0.dueDate == cell.date },
                dDays: dDays.filter { $0.date == cell.date },
                comparedDuties: compared.compactMap { response in
                    response.duties.first(where: { $0.year == cell.year && $0.month == cell.month && $0.day == cell.day })
                        .map {
                            ComparedDuty(
                                memberID: response.memberId,
                                name: response.name,
                                hasProfilePhoto: response.hasProfilePhoto,
                                profilePhotoVersion: response.profilePhotoVersion,
                                duty: $0
                            )
                        }
                }
            )
        }
    }

    /// Fetches one month at a time so a slow connection does not get thirteen requests at once.
    func prefetchCachedMonths(around current: OfflineMonthKey? = nil) async {
        await prefetchCachedMonths(around: current, generation: prefetchGeneration)
    }

    private func prefetchCachedMonths(
        around current: OfflineMonthKey? = nil,
        generation: Int
    ) async {
        guard !isOfflineMode, let accountID = cacheAccountID else { return }
        let current = current ?? OfflineMonthKey(year: year, month: month)
        let comparisonIDs = activeComparedMemberIDs
        let widgetGeneration = widgetSessionGeneration
        for key in OfflineCacheRangePolicy.rollingThirteenMonths.months(around: current) {
            guard isCurrentPrefetch(
                generation: generation,
                accountID: accountID,
                comparisonIDs: comparisonIDs,
                sessionGeneration: widgetGeneration
            ) else { return }
            if let snapshot = await cache.loadMonth(accountID: accountID, key: key),
               Date().timeIntervalSince(snapshot.storedAt) < 24 * 60 * 60 {
                guard isCurrentPrefetch(
                    generation: generation,
                    accountID: accountID,
                    comparisonIDs: comparisonIDs,
                    sessionGeneration: widgetGeneration
                ) else { return }
                publishWidgetSnapshotIfMissing(
                    snapshot,
                    sessionGeneration: widgetGeneration
                )
                continue
            }
            guard isCurrentPrefetch(
                generation: generation,
                accountID: accountID,
                comparisonIDs: comparisonIDs,
                sessionGeneration: widgetGeneration
            ) else { return }
            do {
                let requestStartedAt = Date()
                async let calendarResult = repository.calendar(year: key.year, month: key.month)
                async let dutiesResult = repository.duties(memberID: accountID, year: key.year, month: key.month)
                async let schedulesResult = repository.schedules(memberID: accountID, year: key.year, month: key.month)
                async let holidaysResult = repository.holidays(year: key.year, month: key.month)
                async let comparedResult = repository.otherDuties(
                    memberIDs: Array(comparisonIDs.sorted()),
                    year: key.year,
                    month: key.month
                )
                let calendar = try await calendarResult
                let duties = try await dutiesResult
                let schedules = try await schedulesResult
                let holidays = try await holidaysResult
                let compared = try await comparedResult
                guard isCurrentPrefetch(
                    generation: generation,
                    accountID: accountID,
                    comparisonIDs: comparisonIDs,
                    sessionGeneration: widgetGeneration
                ) else { return }
                guard calendar.count == 42, schedules.count == 42, holidays.count == 42 else { continue }
                try? await cache.saveMonth(OfflineMonthSnapshot(
                    accountID: accountID,
                    key: key,
                    calendar: calendar,
                    schedules: schedules,
                    duties: duties,
                    holidays: holidays,
                    otherDuties: compared,
                    comparedMemberIDs: comparisonIDs,
                    storedAt: requestStartedAt
                ))
                guard isCurrentPrefetch(
                    generation: generation,
                    accountID: accountID,
                    comparisonIDs: comparisonIDs,
                    sessionGeneration: widgetGeneration
                ) else { return }
                publishWidgetSnapshot(
                    accountID: accountID,
                    key: key,
                    calendar: calendar,
                    schedules: schedules,
                    duties: duties,
                    holidays: holidays,
                    updatedAt: requestStartedAt,
                    sessionGeneration: widgetGeneration
                )
            } catch is CancellationError {
                return
            } catch {
                // Prefetch is opportunistic, so a failed future month is skipped.
                continue
            }
        }
    }

    private func startPrefetchIfNeeded() {
        // The authenticated root passes the session member ID. Without this gate, test doubles
        // and deep-linked guest screens would start a background refresh.
        guard initialAccountID != nil, isMyCalendar else { return }
        invalidatePrefetch()
        let generation = prefetchGeneration
        prefetchTask = Task { [weak self] in
            await self?.prefetchCachedMonths(generation: generation)
        }
    }

    private func isCurrentPrefetch(
        generation: Int,
        accountID: MemberID,
        comparisonIDs: Set<MemberID>,
        sessionGeneration: UInt64? = nil
    ) -> Bool {
        !Task.isCancelled
            && generation == prefetchGeneration
            && accountID == cacheAccountID
            && comparisonIDs == activeComparedMemberIDs
            && (sessionGeneration == nil || widgetSessionGeneration == sessionGeneration)
            && !isOfflineMode
            && isMyCalendar
    }

    private func invalidatePrefetch() {
        prefetchGeneration &+= 1
        prefetchTask?.cancel()
        prefetchTask = nil
    }

    private func scheduleServerRecovery() {
        guard !prefersOfflineCache,
              isOfflineMode,
              isMyCalendar,
              let accountID = cacheAccountID
        else { return }
        serverRecoveryPending = true
        guard serverRecoveryTask == nil else { return }

        serverRecoveryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for attempt in CalendarServerRecoveryPolicy.delays.indices {
                guard self.isServerRecoveryCurrent(accountID: accountID),
                      let delay = CalendarServerRecoveryPolicy.delay(forAttempt: attempt)
                else { break }
                do {
                    try await self.serverRecoverySleeper(delay)
                } catch {
                    return
                }
                guard self.isServerRecoveryCurrent(accountID: accountID) else { return }
                switch await self.attemptServerRecovery(accountID: accountID) {
                case .recovered, .stop:
                    self.serverRecoveryPending = false
                    self.serverRecoveryTask = nil
                    return
                case .retry:
                    continue
                }
            }
            self.serverRecoveryPending = false
            self.serverRecoveryTask = nil
        }
    }

    private func attemptServerRecovery(accountID: MemberID) async -> CalendarServerRecoveryAttempt {
        guard isServerRecoveryCurrent(accountID: accountID) else { return .stop }
        serverRecoveryAttemptInProgress = true
        defer { serverRecoveryAttemptInProgress = false }
        let needsIdentity = serverRecoveryNeedsIdentity
        serverRecoveryNeedsIdentity = false
        prefersOfflineCache = false

        if needsIdentity {
            do {
                try await loadOnlineIdentity()
                guard isServerRecoveryAccountCurrent(accountID: accountID) else { return .stop }
            } catch is CancellationError {
                return .stop
            } catch {
                guard isServerRecoveryAccountCurrent(accountID: accountID) else { return .stop }
                guard isRecoverableOfflineError(error) else {
                    _ = try? await restoreCachedIdentity()
                    return .stop
                }
                guard (try? await restoreCachedIdentity()) == true else { return .stop }
                serverRecoveryNeedsIdentity = true
                return .retry
            }
        }

        do {
            try await loadMonth(
                scheduleRecovery: false,
                forceOnlineRequest: true
            )
        } catch {
            guard isServerRecoveryAccountCurrent(accountID: accountID) else { return .stop }
            isOfflineMode = true
            return isRecoverableOfflineError(error) ? .retry : .stop
        }
        guard isServerRecoveryAccountCurrent(accountID: accountID) else { return .stop }
        guard !isOfflineMode else { return .retry }

        let pendingEntries = await outbox.entries(accountID: accountID)
        if pendingEntries.contains(where: { $0.state == .pending }) {
            // The server is reachable even if NWPath has not changed, so ask the shared
            // coordinator to drain the account queue. It owns retry policy and haptics.
            await requestOfflineSync(accountID)
        }
        return .recovered
    }

    private func isServerRecoveryCurrent(accountID: MemberID) -> Bool {
        isServerRecoveryAccountCurrent(accountID: accountID)
            && !prefersOfflineCache
            && isOfflineMode
            && isMyCalendar
    }

    private func isServerRecoveryAccountCurrent(accountID: MemberID) -> Bool {
        !Task.isCancelled
            && cacheAccountID == accountID
            && isMyCalendar
    }

    private func cancelServerRecovery(clearPending: Bool) {
        serverRecoveryTask?.cancel()
        serverRecoveryTask = nil
        if clearPending {
            serverRecoveryPending = false
            serverRecoveryNeedsIdentity = false
        }
    }

    private func isRecoverableOfflineError(_ error: Error) -> Bool {
        guard let apiError = error as? APIError else { return false }
        switch apiError {
        case .transport:
            return true
        case .server(let status, _), .serverWithDetails(let status, _, _):
            return status >= 500
        default:
            return false
        }
    }

    /// An empty or malformed 2xx body may mean the server committed the row, so the create path
    /// also queues these response-shape errors. Reads keep the stricter transport/5xx policy.
    private func isRecoverableScheduleCreateError(_ error: Error) -> Bool {
        guard let apiError = error as? APIError else { return false }
        switch apiError {
        case .invalidResponse, .decoding:
            return true
        default:
            return isRecoverableOfflineError(error)
        }
    }

    private func isContentFilterBlocked(_ error: Error) -> Bool {
        guard let apiError = error as? APIError else { return false }
        switch apiError {
        case .server(_, let code), .serverWithDetails(_, let code, _):
            return code == "contentFilter.blocked"
        default:
            return false
        }
    }

    private enum CalendarServerRecoveryAttempt {
        case recovered
        case retry
        case stop
    }

    func toggleMyDutyComparison() async {
        guard !isMyCalendar, let myID = me?.id else { return }
        invalidatePrefetch()
        comparedMemberIDs = comparedMemberIDs.contains(myID) ? [] : [myID]
        emit(.selection)
        await reloadMonth()
    }

#if DEBUG
    private func loadUITestingFixture() {
        let includesCalendarParity = ProcessInfo.processInfo.arguments.contains("-ui-testing-calendar-parity")
        let member = MemberDTO(
            id: 1,
            name: "UI Test",
            email: nil,
            teamId: nil,
            team: nil,
            calendarVisibility: .friends,
            kakaoId: nil,
            naverId: nil,
            appleId: nil,
            hasPassword: true,
            hasProfilePhoto: false,
            profilePhotoVersion: 0
        )
        me = member
        selectedMemberID = member.id
        targetMember = nil
        let parityFriend = FriendDTO(
            id: 2,
            name: "Profile friend",
            teamId: nil,
            team: "Ward A",
            hasProfilePhoto: false,
            profilePhotoVersion: 17,
            isFamily: false,
            displayOrder: nil
        )
        friends = includesCalendarParity ? [parityFriend] : []
        // Duty editing needs a team, so the duty-types fixture joins one that has them.
        team = ProcessInfo.processInfo.arguments.contains("-ui-testing-calendar-duty-types")
            ? TeamDTO(
                id: 1,
                name: "UI Test Team",
                description: nil,
                dutyTypes: [
                    DutyTypeDTO(id: 101, teamId: 1, name: "주간", position: 0, color: "#3B82F6", hidden: false),
                    DutyTypeDTO(id: 102, teamId: 1, name: "야간", position: 1, color: "#4338CA", hidden: false),
                ],
                members: [],
                createdDate: LocalDateTimeValue(rawValue: "2026-01-01T00:00:00"),
                lastModifiedDate: LocalDateTimeValue(rawValue: "2026-01-01T00:00:00"),
                adminId: nil,
                adminName: nil,
                dutyBatchTemplate: nil
            )
            : nil
        // Enough D-Days to push the calendar past the bottom, so the scroll test has something
        // to scroll. Their dates sit outside the grid, so its cells stay as they were.
        dDays = ProcessInfo.processInfo.arguments.contains("-ui-testing-calendar-tall")
            ? (1...6).map { index in
                DDayDTO(
                    id: Int64(900 + index),
                    title: "D-Day \(index)",
                    date: DateOnly(rawValue: String(format: "2030-01-%02d", index)),
                    isPrivate: false,
                    calc: 0,
                    daysLeft: Int64(index)
                )
            }
            : []
        let parityTodo = TodoDTO(
            id: "A11CE000-0000-4000-8000-000000000011",
            title: "Calendar detail check",
            content: "Only this Todo detail should be visible.",
            position: 0,
            status: .inProgress,
            createdDate: LocalDateTimeValue(rawValue: "2026-08-15T09:00:00"),
            completedDate: nil,
            // Day 12 of the shown month, where the parity compared duty also sits.
            dueDate: DateOnly(rawValue: String(format: "%04d-%02d-12", year, month)),
            isOverdue: false,
            isTagged: false,
            owner: "UI Test",
            taggedByMember: nil,
            tags: [],
            hasAttachments: false
        )
        todoBoard = TodoBoardDTO(
            todo: [],
            inProgress: includesCalendarParity ? [parityTodo] : [],
            done: [],
            counts: TodoCountsDTO(
                todo: 0,
                inProgress: includesCalendarParity ? 1 : 0,
                done: 0,
                total: includesCalendarParity ? 1 : 0
            )
        )
        comparedMemberIDs = includesCalendarParity ? [parityFriend.id] : []
        canManage = false
        errorMessage = nil
        let firstOfMonth = CalendarDateSupport.calendar.date(
            from: DateComponents(year: year, month: month, day: 1)
        ) ?? Date()
        let weekday = CalendarDateSupport.calendar.component(.weekday, from: firstOfMonth)
        let gridStart = CalendarDateSupport.calendar.date(
            byAdding: .day,
            value: -(weekday - CalendarDateSupport.calendar.firstWeekday + 7) % 7,
            to: firstOfMonth
        ) ?? firstOfMonth
        days = (0..<42).compactMap { offset in
            guard let date = CalendarDateSupport.calendar.date(byAdding: .day, value: offset, to: gridStart) else {
                return nil
            }
            let parts = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: date)
            guard let cellYear = parts.year, let cellMonth = parts.month, let cellDay = parts.day else {
                return nil
            }
            let cell = CalendarCell(
                date: DateOnly(rawValue: String(format: "%04d-%02d-%02d", cellYear, cellMonth, cellDay)),
                year: cellYear,
                month: cellMonth,
                day: cellDay,
                isCurrentMonth: cellYear == year && cellMonth == month
            )
            let comparedDuties: [ComparedDuty] = if includesCalendarParity && cell.isCurrentMonth && cell.day == 12 {
                [ComparedDuty(
                    memberID: parityFriend.id,
                    name: parityFriend.name,
                    hasProfilePhoto: parityFriend.hasProfilePhoto,
                    profilePhotoVersion: parityFriend.profilePhotoVersion,
                    duty: DutyDTO(
                        year: cell.year,
                        month: cell.month,
                        day: cell.day,
                        dutyType: "Day",
                        dutyColor: "#3B82F6",
                        isOff: false,
                        dutyTypeId: 7,
                        source: .override
                    )
                )]
            } else {
                []
            }
            return CalendarDayContent(
                cell: cell,
                duty: nil,
                schedules: [],
                holidays: [],
                todos: includesCalendarParity && parityTodo.dueDate == cell.date ? [parityTodo] : [],
                dDays: [],
                comparedDuties: comparedDuties
            )
        }
    }
#endif

    func toggleComparisonFriend(_ friend: FriendDTO, in draft: inout [MemberID]) {
        guard CalendarComparisonPolicy.isSelectable(friend) else { return }
        if let index = draft.firstIndex(of: friend.id) {
            draft.remove(at: index)
        } else {
            guard draft.count < CalendarComparisonPolicy.maximumSelectionCount else { return }
            draft.append(friend.id)
        }
        emit(.selection)
    }

    func setFriendDutyComparisons(_ memberIDs: [MemberID]) async {
        guard isMyCalendar else { return }
        let validIDs = CalendarComparisonPolicy.normalizedSelection(memberIDs, friends: friends)
        guard validIDs != comparedMemberIDs else { return }
        let changedMembers = Set(validIDs) != Set(comparedMemberIDs)
        comparedMemberIDs = validIDs
        guard changedMembers else { return }
        invalidatePrefetch()
        await reloadMonth()
    }

    func selectYearMonth(year: Int, month: Int, emitFeedback: Bool = true) async {
        guard (1...12).contains(month) else { return }
        let feedback = CalendarHapticPolicy.monthNavigation(
            fromYear: self.year,
            fromMonth: self.month,
            toYear: year,
            toMonth: month
        )
        self.year = year
        self.month = month
        if emitFeedback, feedback != nil { emit(.routine) }
        await reloadMonth()
    }

    func setQuickDutyEditing(_ enabled: Bool, emitFeedback: Bool = true) {
        guard !enabled || canEditDuty else {
            if enabled { presentDutyUnavailable() }
            return
        }
        guard isQuickDutyEditing != enabled else { return }
        isQuickDutyEditing = enabled
        quickDutyDay = enabled ? (days.first(where: { $0.cell.date == highlightedDate && $0.cell.isCurrentMonth }) ?? days.first(where: \.cell.isCurrentMonth)) : nil
        // The focused day is where the next duty lands, so it is ringed from the start.
        if let quickDutyDay { highlightedDate = quickDutyDay.cell.date }
        if emitFeedback { emit(.selection) }
    }

    func focusQuickDuty(on day: CalendarDayContent, emitFeedback: Bool = true) {
        guard canEditDuty, day.cell.isCurrentMonth else { return }
        let previousDate = quickDutyDay?.cell.date
        quickDutyDay = day
        highlightedDate = day.cell.date
        if emitFeedback,
           CalendarHapticPolicy.selectionChanged(from: previousDate, to: day.cell.date) != nil {
            emit(.selection)
        }
    }

    func selectDay(_ day: CalendarDayContent) {
        let previousDate = selectedDay?.cell.date
        selectedDay = day
        if CalendarHapticPolicy.selectionChanged(from: previousDate, to: day.cell.date) != nil {
            emit(.selection)
        }
    }

    func moveQuickDutyFocus(by offset: Int) {
        let currentMonthDays = days.filter(\.cell.isCurrentMonth)
        guard !currentMonthDays.isEmpty else { return }
        let currentIndex = quickDutyDay.flatMap { selected in currentMonthDays.firstIndex(where: { $0.id == selected.id }) } ?? 0
        let index = min(max(currentIndex + offset, 0), currentMonthDays.count - 1)
        focusQuickDuty(on: currentMonthDays[index])
    }

    func applyQuickDuty(dutyTypeID: DutyTypeID?) async {
        guard canEditDuty else {
            presentDutyUnavailable()
            return
        }
        guard let day = quickDutyDay, let memberID = targetMemberID else { return }
        // A month transition updates the visible month before its request finishes. Do not let
        // the still-presented previous month's focus write a duty while that request is pending.
        guard day.cell.year == year, day.cell.month == month, day.cell.isCurrentMonth else { return }
        let currentMonthDays = days.filter(\.cell.isCurrentMonth)
        let nextDate = currentMonthDays.firstIndex(where: { $0.id == day.id }).flatMap { index in
            currentMonthDays.indices.contains(index + 1) ? currentMonthDays[index + 1].cell.date : nil
        }
        do {
            try await repository.updateDuty(DutyUpdateDTO(
                year: day.cell.year, month: day.cell.month, day: day.cell.day,
                dutyTypeId: dutyTypeID, memberId: memberID
            ))
            editGeneration &+= 1
            emit(.success)
            do {
                try await refreshDuties()
            } catch {
                errorMessage = CalendarLocalization.text("calendar.error.save")
            }
            if let nextDate, let next = days.first(where: { $0.cell.date == nextDate }) {
                focusQuickDuty(on: next, emitFeedback: false)
            }
        } catch {
            errorMessage = CalendarLocalization.text("calendar.error.save")
            emit(.error)
        }
    }

    @discardableResult
    func changeMonth(by offset: Int) async -> Bool {
        guard !isLoading else { return false }
        let previousYear = year
        let previousMonth = month
        var components = DateComponents(year: year, month: month, day: 1)
        guard let date = CalendarDateSupport.calendar.date(from: components),
              let changed = CalendarDateSupport.calendar.date(byAdding: .month, value: offset, to: date)
        else { return false }
        components = CalendarDateSupport.calendar.dateComponents([.year, .month], from: changed)
        let nextYear = components.year ?? year
        let nextMonth = components.month ?? month
        guard CalendarHapticPolicy.monthNavigation(
            fromYear: year,
            fromMonth: month,
            toYear: nextYear,
            toMonth: nextMonth
        ) != nil else { return false }
        year = nextYear
        month = nextMonth
        emit(.routine)
        await reloadMonth()
        guard year == nextYear, month == nextMonth else { return false }
        guard days.contains(where: {
            $0.cell.isCurrentMonth && $0.cell.year == nextYear && $0.cell.month == nextMonth
        }) else {
            year = previousYear
            month = previousMonth
            return false
        }
        return true
    }

    /// Shows the current month. Today keeps its own mark, so nothing is highlighted.
    func goToToday(emitFeedback: Bool = true) async {
        let components = CalendarDateSupport.calendar.dateComponents([.year, .month], from: Date())
        let nextYear = components.year ?? year
        let nextMonth = components.month ?? month
        let monthChanged = CalendarHapticPolicy.monthNavigation(
            fromYear: year,
            fromMonth: month,
            toYear: nextYear,
            toMonth: nextMonth
        ) != nil
        year = nextYear
        month = nextMonth
        endDateFlash()
        if emitFeedback, monthChanged { emit(.routine) }
        await reloadMonth()
    }

    var pinnedDDay: DDayDTO? { dDays.first { $0.id == pinnedDDayID } }

    func togglePinnedDDay(_ item: DDayDTO) {
        guard let memberID = targetMemberID else { return }
        if pinnedDDayID == item.id {
            pinnedDDayID = nil
            UserDefaults.standard.removeObject(forKey: pinnedDDayKey(memberID))
        } else {
            pinnedDDayID = item.id
            UserDefaults.standard.set(item.id, forKey: pinnedDDayKey(memberID))
        }
        emit(.selection)
    }

    func refreshTodoBoard() async {
        guard isMyCalendar else { return }
        // Called after a to-do changed.
        editGeneration &+= 1
        let requestAccountID = cacheAccountID
        let requestTargetMemberID = targetMemberID
        let requestSessionGeneration = widgetSessionGeneration
        let requestMonthGeneration = monthLoadGeneration
        todoRefreshGeneration &+= 1
        let refreshGeneration = todoRefreshGeneration
        do {
            let loadedBoard = try await repository.todoBoard()
            guard isCurrentTodoRefresh(
                generation: refreshGeneration,
                accountID: requestAccountID,
                targetMemberID: requestTargetMemberID,
                monthGeneration: requestMonthGeneration,
                sessionGeneration: requestSessionGeneration
            ) else { return }
            if let accountID = requestAccountID {
                try? await cache.saveTodoBoard(accountID: accountID, board: loadedBoard, now: .now)
                guard isCurrentTodoRefresh(
                    generation: refreshGeneration,
                    accountID: requestAccountID,
                    targetMemberID: requestTargetMemberID,
                    monthGeneration: requestMonthGeneration,
                    sessionGeneration: requestSessionGeneration
                ) else { return }
            }
            todoBoard = loadedBoard
            if let accountID = requestAccountID {
                publishTodoWidgetSnapshot(
                    accountID: accountID,
                    board: loadedBoard,
                    sessionGeneration: requestSessionGeneration
                )
            }
            rebuildTodoDays()
        } catch {
            guard isCurrentTodoRefresh(
                generation: refreshGeneration,
                accountID: requestAccountID,
                targetMemberID: requestTargetMemberID,
                monthGeneration: requestMonthGeneration,
                sessionGeneration: requestSessionGeneration
            ) else { return }
            if isRecoverableOfflineError(error),
               let accountID = requestAccountID,
               let cached = await cache.loadTodoBoard(accountID: accountID) {
                guard isCurrentTodoRefresh(
                    generation: refreshGeneration,
                    accountID: requestAccountID,
                    targetMemberID: requestTargetMemberID,
                    monthGeneration: requestMonthGeneration,
                    sessionGeneration: requestSessionGeneration
                ) else { return }
                todoBoard = cached
                isOfflineMode = true
                publishTodoWidgetSnapshot(
                    accountID: accountID,
                    board: cached,
                    sessionGeneration: requestSessionGeneration
                )
                rebuildTodoDays()
            } else {
                errorMessage = CalendarLocalization.text("calendar.error.load")
                emit(.error)
            }
        }
    }

    private func isCurrentTodoRefresh(
        generation: UInt64,
        accountID: MemberID?,
        targetMemberID: MemberID?,
        monthGeneration: Int,
        sessionGeneration: UInt64?
    ) -> Bool {
        !Task.isCancelled
            && generation == todoRefreshGeneration
            && accountID == cacheAccountID
            && targetMemberID == self.targetMemberID
            && monthGeneration == monthLoadGeneration
            && sessionGeneration == widgetSessionGeneration
            && isMyCalendar
    }

    func updateDuty(day: CalendarDayContent, dutyTypeID: DutyTypeID?) async {
        guard canEdit else { return }
        guard team != nil else {
            presentDutyUnavailable()
            return
        }
        guard let memberID = targetMemberID else { return }
        guard !isOfflineMode else {
            errorMessage = CalendarLocalization.text("calendar.offline.onlineOnly")
            emit(.warning)
            return
        }
        do {
            try await repository.updateDuty(DutyUpdateDTO(
                year: day.cell.year, month: day.cell.month, day: day.cell.day,
                dutyTypeId: dutyTypeID, memberId: memberID
            ))
            editGeneration &+= 1
            emit(.success)
            do {
                try await refreshDuties()
            } catch {
                errorMessage = CalendarLocalization.text("calendar.error.save")
            }
        } catch {
            errorMessage = CalendarLocalization.text("calendar.error.save")
            emit(.error)
        }
    }

    func uploadDutyBatch(url: URL) async {
        guard isMyCalendar else { return }
        guard let team, let template = team.dutyBatchTemplate, let memberID = targetMemberID else {
            presentDutyUnavailable()
            return
        }
        guard !isOfflineMode else {
            dutyBatchMessage = CalendarLocalization.text("calendar.offline.onlineOnly")
            emit(.warning)
            return
        }
        guard CalendarFeatureLogic.isSupportedDutyBatchFile(
            fileName: url.lastPathComponent,
            fileExtensions: template.fileExtensions
        ) else {
            dutyBatchMessage = CalendarFeatureLogic.dutyBatchFailureMessage(
                errorCode: "dutyBatch.notSupportedFile",
                details: [
                    "supportedFile": .string(
                        CalendarFeatureLogic.normalizedFileExtensions(template.fileExtensions)
                            .joined(separator: ", ")
                    )
                ]
            )
            emit(.warning)
            return
        }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let resourceValues = try url.resourceValues(forKeys: [.fileSizeKey])
            switch CalendarFeatureLogic.dutyBatchFileSizeValidation(resourceValues.fileSize) {
            case .allowed:
                break
            case .tooLarge:
                dutyBatchMessage = CalendarLocalization.text("calendar.duty.excel.tooLarge")
                emit(.warning)
                return
            case .unavailable:
                dutyBatchMessage = CalendarLocalization.text("calendar.duty.excel.failed")
                emit(.error)
                return
            }

            let data = try Data(contentsOf: url)
            guard case .allowed = CalendarFeatureLogic.dutyBatchDataSizeValidation(data.count) else {
                dutyBatchMessage = CalendarLocalization.text("calendar.duty.excel.tooLarge")
                emit(.warning)
                return
            }
            let result = try await repository.uploadDutyBatch(
                memberID: memberID, year: year, month: month,
                filename: url.lastPathComponent, data: data
            )
            if result.result {
                editGeneration &+= 1
                let period = if let start = result.startDate, let end = result.endDate {
                    CalendarLocalization.format("calendar.duty.excel.period", start.rawValue, end.rawValue)
                } else { "" }
                dutyBatchMessage = [period, CalendarLocalization.format("calendar.duty.excel.success", result.workingDays, result.offDays)]
                    .filter { !$0.isEmpty }.joined(separator: "\n")
                emit(.success)
                do {
                    try await refreshDuties()
                } catch {
                    dutyBatchMessage = CalendarLocalization.text("calendar.duty.excel.failed")
                }
            } else {
                dutyBatchMessage = CalendarFeatureLogic.dutyBatchFailureMessage(result)
                emit(.error)
            }
        } catch {
            dutyBatchMessage = CalendarLocalization.text("calendar.duty.excel.failed")
            emit(.error)
        }
    }

    func saveSchedule(
        existing: ScheduleDTO?, content: String, description: String,
        visibility: Visibility, start: Date, end: Date, tagFriendIDs: [MemberID],
        attachmentSessionID: UUID?, orderedAttachmentIDs: [AttachmentID],
        aiTimeParsingRequested: Bool
    ) async -> Bool {
        guard let memberID = existing?.ownerMemberId ?? targetMemberID else { return false }
        if let existing {
            guard canEditSchedule(existing) else { return false }
        } else {
            guard canEdit else { return false }
        }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 50, end >= start else {
            emit(.warning)
            return false
        }
        guard ScheduleDescriptionPolicy.isWithinLimit(description) else {
            errorMessage = ScheduleDescriptionPolicy.lengthErrorMessage()
            emit(.warning)
            return false
        }
        guard !contentFilter.isBlocked(trimmed, description) else {
            errorMessage = CalendarLocalization.text("calendar.error.contentFilter")
            emit(.error)
            return false
        }
        if isOfflineMode {
            guard existing == nil else {
                errorMessage = CalendarLocalization.text("calendar.offline.onlineOnly")
                emit(.warning)
                return false
            }
            guard tagFriendIDs.isEmpty,
                  attachmentSessionID == nil,
                  orderedAttachmentIDs.isEmpty,
                  !aiTimeParsingRequested
            else {
                errorMessage = CalendarLocalization.text("calendar.offline.scheduleLimit")
                emit(.warning)
                return false
            }
        }

        // Generated before the first create request so a recoverable failure queues one durable
        // operation. The server applies the content-based duplicate policy to every create.
        let operationID = existing == nil ? UUID() : nil
        let request = ScheduleSaveDTO(
            id: existing?.id,
            memberId: memberID,
            content: trimmed,
            description: description,
            visibility: visibility,
            startDateTime: CalendarDateSupport.localDateTime(start),
            endDateTime: CalendarDateSupport.localDateTime(end),
            tagFriendIds: isMyCalendar && existing?.isTagged != true ? tagFriendIDs : nil,
            attachmentSessionId: attachmentSessionID,
            orderedAttachmentIds: orderedAttachmentIDs,
            aiTimeParsingRequested: aiTimeParsingRequested,
            expectedVersion: existing?.version
        )

        if isOfflineMode {
            guard let accountID = cacheAccountID, let operationID else { return false }
            do {
                _ = try await outbox.enqueueScheduleCreate(
                    accountID: accountID,
                    request: request,
                    operationID: operationID,
                    now: .now
                )
                appendProvisionalSchedule(request, provisionalID: operationID)
                await persistCurrentMonthCache(allowOffline: true)
                publishCurrentMonthWidgetSnapshot()
                pendingScheduleCount = pendingScheduleEntryCount(
                    await outbox.entries(accountID: accountID)
                )
                // A schedule saved to the local queue is a completed user action.
                emit(.success)
                return true
            } catch {
                // Storage failure must not manufacture a false local success.
                errorMessage = CalendarLocalization.text("calendar.error.save")
                return false
            }
        }

        do {
            let savedResponse: ScheduleSaveResponse
            savedResponse = try await repository.saveSchedule(request)
            editGeneration &+= 1
            if existing == nil && !savedResponse.created {
                scheduleSaveNotice = CalendarLocalization.text("calendar.schedule.duplicate")
                emit(.warning)
            } else {
                scheduleSaveNotice = nil
                let changed = existing.map {
                    $0.content != request.content || $0.description != request.description
                        || $0.visibility != request.visibility
                        || $0.startDateTime != request.startDateTime || $0.endDateTime != request.endDateTime
                        || $0.attachments.map(\.id) != request.orderedAttachmentIds
                        || request.tagFriendIds.map { Set($0) != Set(existing?.tags.compactMap(\.id) ?? []) } == true
                } ?? true
                if changed { emit(.success) }
            }
            do {
                try await refreshSchedules()
            } catch {
                // The POST has already completed, so a failed follow-up read must not undo the
                // success: keep the change locally and let the bounded recovery refresh it.
                if existing == nil && savedResponse.created {
                    appendProvisionalSchedule(
                        request,
                        provisionalID: savedResponse.id
                    )
                }
                await persistCurrentMonthCache(allowOffline: true)
                publishCurrentMonthWidgetSnapshot()
                if isRecoverableOfflineError(error) {
                    isOfflineMode = true
                    scheduleServerRecovery()
                    await Task.yield()
                }
            }
            return true
        } catch {
            if existing == nil,
               isMyCalendar,
               isRecoverableScheduleCreateError(error),
               let accountID = cacheAccountID,
               let operationID,
               tagFriendIDs.isEmpty,
               attachmentSessionID == nil,
               orderedAttachmentIDs.isEmpty,
               !aiTimeParsingRequested {
                isOfflineMode = true
                do {
                    _ = try await outbox.enqueueScheduleCreate(
                        accountID: accountID,
                        request: request,
                        operationID: operationID,
                        now: .now
                    )
                    appendProvisionalSchedule(request, provisionalID: operationID)
                    await persistCurrentMonthCache(allowOffline: true)
                    publishCurrentMonthWidgetSnapshot()
                    pendingScheduleCount = pendingScheduleEntryCount(
                        await outbox.entries(accountID: accountID)
                    )
                    emit(.success)
                    // Drain now: an unchanged NWPath would otherwise leave the queue waiting.
                    let sync = requestOfflineSync
                    Task { @MainActor in
                        await sync(accountID)
                    }
                    return true
                } catch {
                    // Intentionally no haptic for a queue write failure.
                    isOfflineMode = false
                    errorMessage = CalendarLocalization.text("calendar.error.save")
                    return false
                }
            }
            if case APIError.server(status: 409, code: _) = error {
                try? await refreshSchedules()
                errorMessage = CalendarLocalization.text("calendar.schedule.versionConflict")
            } else {
                errorMessage = CalendarLocalization.text("calendar.error.save")
            }
            emit(.error)
            return false
        }
    }

    func deleteSchedule(_ schedule: ScheduleDTO) async -> Bool {
        guard canEdit, !schedule.isTagged else { return false }
        guard !isOfflineMode else {
            errorMessage = CalendarLocalization.text("calendar.offline.onlineOnly")
            emit(.warning)
            return false
        }
        do {
            try await repository.deleteSchedule(id: schedule.id)
        } catch {
            errorMessage = CalendarLocalization.text("calendar.error.delete")
            emit(.error)
            return false
        }
        editGeneration &+= 1
        removeSchedule(id: schedule.id)
        await persistCurrentMonthCache(allowOffline: true)
        publishCurrentMonthWidgetSnapshot()
        emit(.success)
        return true
    }

    func untagSelf(_ schedule: ScheduleDTO) async -> Bool {
        guard isMyCalendar, schedule.isTagged else { return false }
        guard !isOfflineMode else {
            errorMessage = CalendarLocalization.text("calendar.offline.onlineOnly")
            emit(.warning)
            return false
        }
        do {
            try await repository.untagSelf(scheduleID: schedule.id)
        } catch {
            errorMessage = CalendarLocalization.text("calendar.error.delete")
            emit(.error)
            return false
        }
        editGeneration &+= 1
        removeSchedule(id: schedule.id)
        await persistCurrentMonthCache(allowOffline: true)
        publishCurrentMonthWidgetSnapshot()
        emit(.success)
        return true
    }

    func search() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canEdit, let memberID = targetMemberID, !query.isEmpty else {
            searchResults = []
            searchedQuery = nil
            return
        }
        let generation = searchGeneration
        isSearching = true
        defer { isSearching = false }
        do {
            let response = try await repository.searchSchedules(memberID: memberID, query: query, page: 0)
            guard generation == searchGeneration else { return }
            searchResults = response.content
            searchedQuery = query
            searchPage = 0
            canLoadMoreSearchResults = !response.last
        }
        catch {
            guard generation == searchGeneration else { return }
            if isRecoverableOfflineError(error), isMyCalendar,
               let accountID = cacheAccountID,
               await useCachedSearch(query: query, accountID: accountID) {
                isOfflineMode = true
                scheduleServerRecovery()
                await Task.yield()
                return
            }
            errorMessage = CalendarLocalization.text("calendar.error.search")
            emit(.error)
        }
    }

    /// Every way out of the search, including picking a result, starts the next one empty.
    func resetSearch() {
        searchGeneration &+= 1
        searchQuery = ""
        searchedQuery = nil
        searchResults = []
        searchPage = 0
        canLoadMoreSearchResults = false
    }

    func loadMoreSearchResults() async {
        guard canEdit, let memberID = targetMemberID, let query = searchedQuery, canLoadMoreSearchResults, !isSearching else { return }
        let generation = searchGeneration
        isSearching = true
        defer { isSearching = false }
        do {
            let nextPage = searchPage + 1
            let response = try await repository.searchSchedules(memberID: memberID, query: query, page: nextPage)
            guard generation == searchGeneration else { return }
            searchResults.append(contentsOf: response.content)
            searchPage = nextPage
            canLoadMoreSearchResults = !response.last
        } catch {
            guard generation == searchGeneration else { return }
            if isRecoverableOfflineError(error), isMyCalendar,
               let accountID = cacheAccountID,
               await useCachedSearch(query: query, accountID: accountID) {
                isOfflineMode = true
                scheduleServerRecovery()
                await Task.yield()
                return
            }
            errorMessage = CalendarLocalization.text("calendar.error.search")
            emit(.error)
        }
    }

    private func useCachedSearch(query: String, accountID: MemberID) async -> Bool {
        let keys = OfflineCacheRangePolicy.rollingThirteenMonths.months(
            around: OfflineMonthKey(year: year, month: month)
        )
        guard !(await cache.loadCachedMonths(accountID: accountID, around: OfflineMonthKey(year: year, month: month))).isEmpty
        else { return false }
        searchResults = await cache.searchSchedules(accountID: accountID, query: query, keys: keys)
        searchedQuery = query
        searchPage = 0
        canLoadMoreSearchResults = false
        return true
    }

    func showSearchResult(_ result: ScheduleSearchResultDTO) async {
        guard let date = CalendarDateSupport.date(from: result.startDateTime) else { return }
        let parts = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: date)
        let nextYear = parts.year ?? year
        let nextMonth = parts.month ?? month
        let nextDate = DateOnly(rawValue: String(format: "%04d-%02d-%02d", nextYear, nextMonth, parts.day ?? 1))
        year = nextYear
        month = nextMonth
        await reloadMonth()
        pendingFlashDate = nextDate
        startPendingDateFlashIfReady()
    }

    func setDateSpotlightRevealable(_ revealable: Bool) {
        isDateSpotlightRevealable = revealable
        startPendingDateFlashIfReady()
    }

    private func startPendingDateFlashIfReady() {
        guard isDateSpotlightRevealable,
              let date = pendingFlashDate,
              days.contains(where: { $0.cell.date == date })
        else { return }
        pendingFlashDate = nil
        flash(date)
    }

    private func flash(_ date: DateOnly) {
        dateFlashTask?.cancel()
        dateFlashCount &+= 1
        let flash = CalendarDateFlash(date: date, id: dateFlashCount)
        dateFlash = flash
        let sleeper = dateFlashSleeper
        dateFlashTask = Task { [weak self] in
            do { try await sleeper(CalendarDateFlash.duration) } catch { return }
            guard !Task.isCancelled, let self, self.dateFlash == flash else { return }
            self.dateFlash = nil
        }
    }

    private func endDateFlash() {
        pendingFlashDate = nil
        dateFlashTask?.cancel()
        dateFlashTask = nil
        dateFlash = nil
    }

    func saveDDay(existing: DDayDTO?, title: String, date: Date, isPrivate: Bool) async -> Bool {
        guard isMyCalendar else { return false }
        guard !isOfflineMode else {
            errorMessage = CalendarLocalization.text("calendar.offline.onlineOnly")
            emit(.warning)
            return false
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 30 else {
            emit(.warning)
            return false
        }
        guard isPrivate || !contentFilter.isBlocked(trimmed) else {
            errorMessage = CalendarLocalization.text("calendar.error.contentFilter")
            emit(.error)
            return false
        }
        let parts = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: date)
        let dateOnly = DateOnly(rawValue: String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0))
        do {
            let saved = try await repository.saveDDay(
                DDaySaveDTO(id: existing?.id, title: trimmed, date: dateOnly, isPrivate: isPrivate)
            )
            editGeneration &+= 1
            upsertDDay(saved)
            await persistAccountCache()
            emit(.success)
            return true
        } catch {
            errorMessage = isContentFilterBlocked(error)
                ? CalendarLocalization.text("calendar.error.contentFilter")
                : CalendarLocalization.text("calendar.error.save")
            emit(.error)
            return false
        }
    }

    func deleteDDay(_ dDay: DDayDTO) async -> Bool {
        guard isMyCalendar else { return false }
        guard !isOfflineMode else {
            errorMessage = CalendarLocalization.text("calendar.offline.onlineOnly")
            emit(.warning)
            return false
        }
        do {
            try await repository.deleteDDay(id: dDay.id)
        } catch {
            errorMessage = CalendarLocalization.text("calendar.error.delete")
            emit(.error)
            return false
        }
        editGeneration &+= 1
        removeDDay(id: dDay.id)
        await persistAccountCache()
        emit(.success)
        return true
    }

    private func refreshSchedules() async throws {
        guard let memberID = targetMemberID else { throw APIError.invalidResponse }
        let context = MonthRequestContext(
            year: year,
            month: month,
            memberID: memberID,
            accountID: cacheAccountID,
            isMine: memberID == me?.id,
            comparedMemberIDs: activeComparedMemberIDs,
            generation: monthLoadGeneration
        )
        scheduleRefreshGeneration &+= 1
        let refreshGeneration = scheduleRefreshGeneration
        let widgetGeneration = widgetSessionGeneration
        let requestStartedAt = Date()
        let loadedSchedules = try await repository.schedules(
            memberID: memberID,
            year: year,
            month: month
        )
        let pending = await pendingEntries(for: context)
        guard isCurrentMonthRequest(context),
              refreshGeneration == scheduleRefreshGeneration,
              widgetSessionGeneration == widgetGeneration
        else { return }
        if let pending { pendingScheduleCount = pendingScheduleEntryCount(pending) }
        // Without this overlay, the cache/widget publish below would erase queued schedules.
        days = overlaying(
            pending ?? [],
            on: days.enumerated().map { index, day in
                replacing(day, schedules: loadedSchedules.indices.contains(index) ? loadedSchedules[index] : [])
            },
            year: context.year,
            month: context.month
        )
        rebindPresentedDays()
        refreshMemberMonthPreviewsIfNeeded()
        await persistCurrentMonthCache()
        guard isCurrentMonthRequest(context),
              refreshGeneration == scheduleRefreshGeneration,
              widgetSessionGeneration == widgetGeneration
        else { return }
        publishCurrentMonthWidgetSnapshot(updatedAt: requestStartedAt)
    }

    private func refreshDuties() async throws {
        guard let memberID = targetMemberID else { throw APIError.invalidResponse }
        let requestStartedAt = Date()
        let requestKey = OfflineMonthKey(year: year, month: month)
        let widgetGeneration = widgetSessionGeneration
        let loadedDuties = try await repository.duties(
            memberID: memberID,
            year: requestKey.year,
            month: requestKey.month
        )
        days = days.map { day in
            let duty = loadedDuties.first {
                $0.year == day.cell.year && $0.month == day.cell.month && $0.day == day.cell.day
            }
            return CalendarDayContent(
                cell: day.cell,
                duty: duty,
                schedules: day.schedules,
                holidays: day.holidays,
                todos: day.todos,
                dDays: day.dDays,
                comparedDuties: day.comparedDuties
            )
        }
        rebindPresentedDays()
        refreshMemberMonthPreviewsIfNeeded()
        await persistCurrentMonthCache()
        guard isMyCalendar,
              targetMemberID == memberID,
              cacheAccountID == memberID,
              year == requestKey.year,
              month == requestKey.month,
              days.count == 42,
              let widgetGeneration
        else { return }
        publishWidgetSnapshot(
            accountID: memberID,
            key: requestKey,
            calendar: days.map {
                TeamDayDTO(year: $0.cell.year, month: $0.cell.month, day: $0.cell.day)
            },
            schedules: days.map(\.schedules),
            duties: loadedDuties,
            holidays: days.map(\.holidays),
            updatedAt: requestStartedAt,
            sessionGeneration: widgetGeneration
        )
    }

    private func rebuildTodoDays() {
        let visibleTodos = (todoBoard?.todo ?? []) + (todoBoard?.inProgress ?? [])
        days = days.map { day in
            replacing(day, todos: visibleTodos.filter { $0.dueDate == day.cell.date })
        }
        rebindPresentedDays()
    }

    private func persistCurrentMonthCache(allowOffline: Bool = false) async {
        guard (allowOffline || !isOfflineMode),
              let accountID = cacheAccountID,
              isMyCalendar,
              days.count == 42
        else { return }
        let key = OfflineMonthKey(year: year, month: month)
        let existing = await cache.loadMonth(accountID: accountID, key: key)
        let calendar = days.map { TeamDayDTO(year: $0.cell.year, month: $0.cell.month, day: $0.cell.day) }
        let duties = days.compactMap(\.duty)
        let holidays = days.map(\.holidays)
        let schedules = days.map(\.schedules)
        let comparisonIDs = activeComparedMemberIDs
        let retainedComparison = existing?.comparedMemberIDs == comparisonIDs
            ? (existing?.otherDuties ?? []).filter { comparisonIDs.contains($0.memberId) }
            : []
        try? await cache.saveMonth(OfflineMonthSnapshot(
            accountID: accountID,
            key: key,
            calendar: calendar,
            schedules: schedules,
            duties: duties,
            holidays: holidays,
            otherDuties: retainedComparison,
            comparedMemberIDs: comparisonIDs
        ))
    }

    private func publishWidgetSnapshotIfMissing(
        _ snapshot: OfflineMonthSnapshot,
        sessionGeneration: UInt64? = nil
    ) {
        guard let sessionGeneration = sessionGeneration ?? widgetSessionGeneration,
              let widgetSnapshot = DutyparkWidgetSnapshotBuilder.make(
                  accountID: snapshot.accountID,
                  key: snapshot.key,
                  calendar: snapshot.calendar,
                  duties: snapshot.duties,
                  schedules: snapshot.schedules,
                  holidays: snapshot.holidays,
                  updatedAt: snapshot.storedAt
              )
        else { return }
        _ = DutyparkWidgetRefreshService.publishIfMissing(
            widgetSnapshot,
            sessionGeneration: sessionGeneration
        )
    }

    private func publishWidgetSnapshot(
        accountID: MemberID,
        key: OfflineMonthKey,
        calendar: [TeamDayDTO],
        schedules: [[ScheduleDTO]]? = nil,
        duties: [DutyDTO],
        holidays: [[HolidayDTO]]? = nil,
        updatedAt: Date = .now,
        sessionGeneration: UInt64? = nil
    ) {
        guard let sessionGeneration = sessionGeneration ?? widgetSessionGeneration,
              let widgetSnapshot = DutyparkWidgetSnapshotBuilder.make(
                  accountID: accountID,
                  key: key,
                  calendar: calendar,
                  duties: duties,
                  schedules: schedules,
                  holidays: holidays,
                  updatedAt: updatedAt
              )
        else { return }
        _ = DutyparkWidgetRefreshService.publish(
            widgetSnapshot,
            sessionGeneration: sessionGeneration
        )
    }

    private func publishCurrentMonthWidgetSnapshot(updatedAt: Date = .now) {
        guard isMyCalendar,
              let accountID = cacheAccountID,
              accountID == targetMemberID,
              days.count == 42,
              let sessionGeneration = widgetSessionGeneration
        else { return }
        publishWidgetSnapshot(
            accountID: accountID,
            key: OfflineMonthKey(year: year, month: month),
            calendar: days.map {
                TeamDayDTO(year: $0.cell.year, month: $0.cell.month, day: $0.cell.day)
            },
            schedules: days.map(\.schedules),
            duties: days.compactMap(\.duty),
            holidays: days.map(\.holidays),
            updatedAt: updatedAt,
            sessionGeneration: sessionGeneration
        )
    }

    private func publishTodoWidgetSnapshot(
        accountID: MemberID,
        board: TodoBoardDTO,
        updatedAt: Date = .now,
        sessionGeneration: UInt64? = nil
    ) {
        guard let sessionGeneration = sessionGeneration ?? widgetSessionGeneration else { return }
        _ = DutyparkWidgetRefreshService.publishTodoBoard(
            accountID: accountID,
            board: board,
            updatedAt: updatedAt,
            sessionGeneration: sessionGeneration
        )
    }


    private func removeSchedule(id: ScheduleID) {
        days = days.map { day in
            replacing(day, schedules: day.schedules.filter { $0.id != id })
        }
        rebindPresentedDays()
        refreshMemberMonthPreviewsIfNeeded()
    }

    /// Neighbouring grids share leading and trailing days with the visible month,
    /// so an edit refetches the previews.
    private func refreshMemberMonthPreviewsIfNeeded() {
        startMemberMonthPreviews()
    }

    private func persistAccountCache() async {
        guard let member = me, member.id == cacheAccountID else { return }
        try? await cache.saveAccount(OfflineAccountSnapshot(
            member: member,
            friends: friends,
            dDays: dDays,
            team: team,
            storedAt: .now
        ))
    }

    private func appendProvisionalSchedule(
        _ request: ScheduleSaveDTO,
        provisionalID: UUID
    ) {
        days = adding(request, provisionalID: provisionalID, to: days)
        rebindPresentedDays()
    }

    private func adding(
        _ request: ScheduleSaveDTO,
        provisionalID: UUID,
        to days: [CalendarDayContent]
    ) -> [CalendarDayContent] {
        guard let start = CalendarDateSupport.date(from: request.startDateTime),
              let end = CalendarDateSupport.date(from: request.endDateTime)
        else { return days }
        let parts = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: start)
        let endParts = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: end)
        guard let startYear = parts.year, let startMonth = parts.month, let startDay = parts.day else { return days }
        let startDate = DateOnly(rawValue: String(format: "%04d-%02d-%02d", startYear, startMonth, startDay))
        let endDate = DateOnly(rawValue: String(
            format: "%04d-%02d-%02d",
            endParts.year ?? startYear,
            endParts.month ?? startMonth,
            endParts.day ?? startDay
        ))
        let totalDays = max(
            1,
            (CalendarDateSupport.calendar.dateComponents(
                [.day],
                from: CalendarDateSupport.date(from: startDate) ?? start,
                to: CalendarDateSupport.date(from: endDate) ?? end
            ).day ?? 0) + 1
        )
        // A stored month may already hold this entry; counting it would move it on every overlay.
        let position = (days.first { $0.cell.date == startDate }?.schedules
            .filter { $0.id != provisionalID }.map(\.position).max() ?? -1) + 1
        let calendar = CalendarDateSupport.calendar
        guard let startDayDate = CalendarDateSupport.date(from: startDate),
              let endDayDate = CalendarDateSupport.date(from: endDate)
        else { return days }
        var updatedDays = days
        for index in updatedDays.indices {
            let current = updatedDays[index].cell.date
            guard let currentDate = CalendarDateSupport.date(from: current),
                  currentDate >= startDayDate,
                  currentDate <= endDayDate
            else { continue }
            let daysFromStart = (calendar.dateComponents(
                [.day],
                from: startDayDate,
                to: currentDate
            ).day ?? 0) + 1
            let provisional = ScheduleDTO(
                id: provisionalID,
                content: request.content,
                description: request.description,
                position: position,
                year: updatedDays[index].cell.year,
                month: updatedDays[index].cell.month,
                dayOfMonth: updatedDays[index].cell.day,
                startDateTime: request.startDateTime,
                endDateTime: request.endDateTime,
                isTagged: false,
                owner: me?.name ?? "",
                taggedByMember: nil,
                tags: [],
                visibility: request.visibility,
                dateToCompare: current,
                attachments: [],
                startDate: startDate,
                daysFromStart: daysFromStart,
                endDate: endDate,
                curDate: current,
                totalDays: totalDays
            )
            let schedules = updatedDays[index].schedules.filter { $0.id != provisionalID } + [provisional]
            updatedDays[index] = replacing(updatedDays[index], schedules: schedules)
        }
        return updatedDays
    }

    /// The member's queued entries, read before a month is published so their schedules never
    /// drop out of it for a frame. Nil when the calendar has no queue of its own.
    private func pendingEntries(for context: MonthRequestContext) async -> [OfflineOutboxEntry]? {
        guard let accountID = context.accountID, me?.id == accountID else { return nil }
        return await outbox.entries(accountID: accountID)
    }

    private func overlaying(
        _ entries: [OfflineOutboxEntry],
        on days: [CalendarDayContent],
        year: Int,
        month: Int
    ) -> [CalendarDayContent] {
        entries.reduce(days) { days, entry in
            guard entry.state == .pending,
                  case .scheduleCreate(let request) = entry.payload,
                  let start = CalendarDateSupport.date(from: request.startDateTime)
            else { return days }
            let parts = CalendarDateSupport.calendar.dateComponents([.year, .month], from: start)
            guard parts.year == year, parts.month == month else { return days }
            return adding(request, provisionalID: entry.operationID, to: days)
        }
    }

    private func pendingScheduleEntryCount(_ entries: [OfflineOutboxEntry]) -> Int {
        entries.filter {
            $0.state == .pending && $0.kind == .scheduleCreate
        }.count
    }

    private func upsertDDay(_ item: DDayDTO) {
        dDays.removeAll { $0.id == item.id }
        dDays.append(item)
        dDays.sort(by: DDayDTO.listOrder)
        rebuildDDayDays()
    }

    private func removeDDay(id: Int64) {
        dDays.removeAll { $0.id == id }
        if pinnedDDayID == id, let memberID = targetMemberID {
            pinnedDDayID = nil
            UserDefaults.standard.removeObject(forKey: pinnedDDayKey(memberID))
        }
        rebuildDDayDays()
    }

    private func rebuildDDayDays() {
        days = days.map { day in
            replacing(day, dDays: dDays.filter { $0.date == day.cell.date })
        }
        rebindPresentedDays()
    }

    private func rebindPresentedDays() {
        setIfChanged(\.selectedDay, to: selectedDay.flatMap { selected in days.first { $0.id == selected.id } })
        if isQuickDutyEditing {
            let preferredDay = quickDutyDay?.cell.day ?? 1
            let lastDay = DatePickerGridLogic.daysInMonth(year: year, month: month)
            let clampedDay = min(preferredDay, max(1, lastDay))
            setIfChanged(\.quickDutyDay, to: days.first {
                $0.cell.isCurrentMonth && $0.cell.day == clampedDay
            } ?? days.first(where: \.cell.isCurrentMonth))
            if let quickDutyDay { setIfChanged(\.highlightedDate, to: quickDutyDay.cell.date) }
        } else {
            setIfChanged(\.quickDutyDay, to: quickDutyDay.flatMap { selected in days.first { $0.id == selected.id } })
        }
    }

    private func replacing(
        _ day: CalendarDayContent,
        schedules: [ScheduleDTO]? = nil,
        todos: [TodoDTO]? = nil,
        dDays: [DDayDTO]? = nil
    ) -> CalendarDayContent {
        CalendarDayContent(
            cell: day.cell,
            duty: day.duty,
            schedules: schedules ?? day.schedules,
            holidays: day.holidays,
            todos: todos ?? day.todos,
            dDays: dDays ?? day.dDays,
            comparedDuties: day.comparedDuties
        )
    }

    private func reloadMonth() async {
        invalidatePrefetch()
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do { try await loadMonth() }
        catch is CancellationError { return }
        catch {
            if presentAccessDenial(for: error) { return }
            errorMessage = CalendarLocalization.text("calendar.error.load")
            emit(.error)
        }
    }

    private func pinnedDDayKey(_ memberID: MemberID) -> String { "selectedDday_\(memberID)" }

    private func emit(_ kind: DPHapticKind) {
        hapticCenter.emit(kind)
    }

    private func presentDutyUnavailable() {
        errorMessage = CalendarLocalization.text("calendar.duty.noTeam.message")
        emit(.warning)
    }
}

enum CalendarFeatureLogic {
    static func dutyBatchFileSizeValidation(_ fileSize: Int?) -> CalendarDutyBatchFileSizeValidation {
        guard let fileSize, fileSize >= 0 else { return .unavailable }
        return dutyBatchDataSizeValidation(fileSize)
    }

    static func dutyBatchDataSizeValidation(_ byteCount: Int) -> CalendarDutyBatchFileSizeValidation {
        guard byteCount >= 0 else { return .unavailable }
        return byteCount < AttachmentUploadPolicy.safeMaximumBytes ? .allowed : .tooLarge
    }

    static func dutyBatchFailureMessage(_ result: DutyBatchUploadResult) -> String {
        dutyBatchFailureMessage(errorCode: result.errorCode, details: result.errorDetails)
    }

    static func dutyBatchFailureMessage(errorCode: String?, details: [String: JSONValue]?) -> String {
        if let errorCode {
            let localized = CalendarLocalization.text(errorCode, table: "Errors")
            if localized != errorCode { return interpolate(localized, details: details) }
        }
        return CalendarLocalization.text("calendar.duty.excel.failed")
    }

    static func normalizedFileExtensions(_ fileExtensions: [String]) -> [String] {
        var seen = Set<String>()
        return fileExtensions.compactMap { value in
            let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                .lowercased()
            guard !normalized.isEmpty, seen.insert(normalized).inserted else { return nil }
            return ".\(normalized)"
        }
    }

    static func isSupportedDutyBatchFile(fileName: String, fileExtensions: [String]) -> Bool {
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        return normalizedFileExtensions(fileExtensions).contains(".\(fileExtension)")
    }

    private static func interpolate(_ message: String, details: [String: JSONValue]?) -> String {
        details?.reduce(into: message) { result, entry in
            result = result.replacingOccurrences(of: "{\(entry.key)}", with: display(entry.value))
        } ?? message
    }

    private static func display(_ value: JSONValue) -> String {
        switch value {
        case .string(let value): value
        case .integer(let value): String(value)
        case .number(let value): String(value)
        case .boolean(let value): String(value)
        case .array(let values): values.map(display).joined(separator: ", ")
        case .object(let values): values.sorted(by: { $0.key < $1.key }).map { "\($0.key): \(display($0.value))" }.joined(separator: ", ")
        case .null: "-"
        }
    }
}
