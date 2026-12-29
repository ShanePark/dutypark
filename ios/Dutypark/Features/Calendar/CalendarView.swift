import SwiftUI
import UniformTypeIdentifiers

enum DDayModalSelection: Identifiable, Equatable {
    case create
    case detail(DDayDTO)

    var id: String {
        switch self {
        case .create: "create"
        case .detail(let item): "detail-\(item.id)"
        }
    }
}

private struct CalendarTodoSelection: Identifiable {
    let todo: TodoDTO
    var id: String { todo.id }
}

private struct CalendarMonthPage: Identifiable {
    let key: OfflineMonthKey
    let days: [CalendarDayContent]

    var id: OfflineMonthKey { key }
}

private struct CalendarMonthTransition: Identifiable {
    let id: UUID
    var pages: [CalendarMonthPage]
    let viewport: CalendarMonthBodyViewport
}

private struct CalendarMonthBodyHeightsPreferenceKey: PreferenceKey {
    static let defaultValue: [OfflineMonthKey: CGFloat] = [:]

    static func reduce(value: inout [OfflineMonthKey: CGFloat], nextValue: () -> [OfflineMonthKey: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { max($0, $1) })
    }
}

struct CalendarMonthCellGrid<Item: Identifiable, Cell: View>: View {
    let items: [Item]
    @ViewBuilder let content: (Int, Item) -> Cell

    var body: some View {
        // Not a LazyVGrid: it keeps the row heights it estimated for the previous month, so the
        // month body measures wrong and the swipe viewport and D-Day cards jump on commit.
        CalendarMonthRowsLayout(spacing: DPCalendarCellStyle.gutterWidth) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                content(index, item)
            }
        }
    }
}

/// Seven equal columns, each row as tall as its tallest tile, every tile measured.
private struct CalendarMonthRowsLayout: Layout {
    let spacing: CGFloat
    private let columns = 7

    init(spacing: CGFloat) {
        self.spacing = spacing
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? idealWidth(subviews)
        let heights = rowHeights(subviews, columnWidth: columnWidth(width))
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let columnWidth = columnWidth(bounds.width)
        var y = bounds.minY
        for (row, height) in rowHeights(subviews, columnWidth: columnWidth).enumerated() {
            for column in 0..<columns {
                let index = row * columns + column
                guard index < subviews.count else { break }
                subviews[index].place(
                    at: CGPoint(x: bounds.minX + CGFloat(column) * (columnWidth + spacing), y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: columnWidth, height: height)
                )
            }
            y += height + spacing
        }
    }

    private func columnWidth(_ width: CGFloat) -> CGFloat {
        max((width - spacing * CGFloat(columns - 1)) / CGFloat(columns), 0)
    }

    private func idealWidth(_ subviews: Subviews) -> CGFloat {
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return widest * CGFloat(columns) + spacing * CGFloat(columns - 1)
    }

    private func rowHeights(_ subviews: Subviews, columnWidth: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }
                .max() ?? 0
        }
    }
}

struct CalendarMonthPageTrack<Page: Identifiable, Content: View>: View {
    let pages: [Page]
    let width: CGFloat
    let height: CGFloat?
    let offset: CGFloat
    @ViewBuilder let content: (Page, Int) -> Content

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                content(page, index)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: width, height: height, alignment: .top)
                    .clipShape(CalendarMonthBodyClip())
            }
        }
        .offset(x: offset)
        .frame(width: width, height: height, alignment: .topLeading)
        .clipShape(CalendarMonthBodyClip())
    }
}

/// Clips a month body at its sides and bottom, but leaves the weekday strip's height open
/// above it so today's lifted card in the first week can rise over the strip.
struct CalendarMonthBodyClip: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        let reach = DPCalendarCellStyle.weekdayHeaderHeight + DPCalendarCellStyle.gutterWidth
        return Path(CGRect(x: rect.minX, y: rect.minY - reach, width: rect.width, height: rect.height + reach))
    }
}

struct CalendarWeekdayStrip: View {
    /// Today's column, filled with the accent only while today's month is shown.
    var todayIndex: Int?

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: DPCalendarCellStyle.gutterWidth), count: 7),
            spacing: 0
        ) {
            ForEach(Array(["sun", "mon", "tue", "wed", "thu", "fri", "sat"].enumerated()), id: \.element) { index, weekday in
                DPCalendarWeekdayHeaderCell(
                    label: CalendarLocalization.text("calendar.weekday.\(weekday)"),
                    weekdayIndex: index,
                    isToday: index == todayIndex
                )
            }
        }
    }
}

nonisolated enum CalendarMainLayout {
    static func shouldShowDutyToolbar(
        hasDutySummary: Bool,
        hasComparisonAction: Bool,
        hasQuickEditAction: Bool,
        hasImportAction: Bool,
        isQuickDutyEditing: Bool
    ) -> Bool {
        isQuickDutyEditing
            || hasDutySummary
            || hasComparisonAction
            || hasQuickEditAction
            || hasImportAction
    }
}

nonisolated enum CalendarReportPolicy {
    static func canReport(
        isSignedIn: Bool,
        isMyCalendar: Bool,
        isTagged: Bool,
        scheduleOwnerID: MemberID?,
        reporterID: MemberID?
    ) -> Bool {
        guard isSignedIn, let reporterID else { return false }
        return (!isMyCalendar || isTagged) && scheduleOwnerID != reporterID
    }
}

/// The day detail lists only schedules, so for a reader who cannot write, a day without any
/// stays shut rather than answer the tap with an empty sheet. For one who can, an empty day
/// opens because that is how a schedule is added.
nonisolated enum CalendarDayOpenPolicy {
    static func showsNothing(_ day: CalendarDayContent) -> Bool {
        day.schedules.isEmpty
    }

    static func opensDetail(_ day: CalendarDayContent, canEdit: Bool) -> Bool {
        canEdit || !showsNothing(day)
    }
}

/// Compared duties, between the date number and the ribbon lanes. Every member compared in the
/// month gets a fixed-height row in every tile, so the lanes line up across a week row.
nonisolated enum CalendarComparedDutyRows {
    static let chipHeight: CGFloat = 17

    static func rows(for days: [[ComparedDuty]], selection: [MemberID]) -> [[ComparedDuty?]] {
        days.map { duties in
            selection.map { member in duties.first { $0.memberID == member } }
        }
    }
}

private struct ComparisonNumber: View {
    let number: Int
    var compact = false

    private var color: Color {
        switch number {
        case 1: Color(red: 34 / 255, green: 87 / 255, blue: 169 / 255)
        case 2: Color(red: 0, green: 105 / 255, blue: 98 / 255)
        default: Color(red: 111 / 255, green: 67 / 255, blue: 156 / 255)
        }
    }

    var body: some View {
        Text(verbatim: String(number))
            .font(.system(size: compact ? 9 : 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: compact ? 13 : 18, height: compact ? 13 : 18)
            .background(color, in: Circle())
    }
}

/// Who a schedule names, in the web's order: whoever did the tagging first, and never the
/// member whose calendar is being read.
nonisolated enum ScheduleTagDisplayPolicy {
    static func displayTags(for schedule: ScheduleDTO, calendarMemberID: MemberID?) -> [DPMemberTagItem] {
        var items = schedule.tags
            .filter { !$0.name.isEmpty && $0.id != calendarMemberID }
            .map(DPMemberTagItem.init)

        guard schedule.isTagged else { return items }

        let taggedByMember = schedule.taggedByMember.flatMap { $0.name.isEmpty ? nil : $0 }
        if let taggedBy = schedule.createdBy ?? taggedByMember {
            let owner = item(for: taggedBy, isAuthor: true)
            if let ownerID = owner.memberID { items.removeAll { $0.memberID == ownerID } }
            items.insert(owner, at: 0)
        } else if !schedule.owner.isEmpty {
            // No known tagger: name the schedule's owner instead, without a photo.
            items.insert(DPMemberTagItem(memberID: nil, name: schedule.owner, isAuthor: true), at: 0)
        }

        return items
    }

    /// The tag for a schedule's creator or last editor. The server sends an empty name
    /// for a member whose account was deleted, so the tag says that instead.
    static func item(for member: MemberPreviewDTO, isAuthor: Bool = false) -> DPMemberTagItem {
        DPMemberTagItem(
            memberID: member.id,
            name: member.name.isEmpty
                ? CalendarLocalization.text("calendar.schedule.deletedMember")
                : member.name,
            hasProfilePhoto: member.hasProfilePhoto,
            profilePhotoVersion: member.profilePhotoVersion,
            isAuthor: isAuthor
        )
    }
}

private struct CalendarTopScrollEdgeEffectModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // Keeps the top edge readable when rows scroll under the fixed navigation controls.
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

struct CalendarView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: SessionStore
    @StateObject private var offlineNetworkMonitor = OfflineNetworkMonitor.shared
    @StateObject private var model: CalendarViewModel
    @StateObject private var todoDetailModel = TodoViewModel()
    @State private var showsSearch = false
    /// Set once UIKit reports the screen fully on, after any push or tab transition.
    @State private var hasFinishedAppearing = false
    /// Unlike `showsSearch`, stays true until the search cover has finished sliding away.
    @State private var isSearchCoverOnScreen = false
    @State private var dDayModalSelection: DDayModalSelection?
    @State private var showsMonthPicker = false
    @State private var showsDutyComparison = false
    @State private var importsDutyBatch = false
    @State private var todoSelection: CalendarTodoSelection?
    @State private var todoDetailCanDismiss = true
    @State private var todoDetailDismissRequest = 0
    @State private var dayModalCanDismiss = true
    @State private var dDayModalCanDismiss = true
    @State private var monthPickerCanDismiss = true
    @State private var searchModalCanDismiss = true
    @State private var dayDismissRequest = 0
    @State private var dDayDismissRequest = 0
    @State private var reportTarget: ReportTarget?
    @State private var reportCanDismiss = true
    @State private var showsBlockConfirmation = false
    @State private var monthTrackOffset: CGFloat = 0
    @State private var calendarGridWidth: CGFloat = 0
    @State private var calendarBodyHeight: CGFloat = 0
    @State private var monthTransition: CalendarMonthTransition?
    @State private var monthPreviewTask: Task<Void, Never>?
    @State private var monthSlideTask: Task<Void, Never>?
    @State private var isSlidingMonth = false
    @State private var isSwipingMonth = false
    @State private var isCalendarZoomActive = false
    @State private var isCalendarScrollLocked = false
    @State private var isCalendarTapIgnored = false
    @State private var leavesAfterBlock = false
    @State private var refreshesAfterReportedBlock = false
    @StateObject private var blockModel = MemberBlockViewModel()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let isPushedMemberCalendar: Bool
    private let isTabRoot: Bool
    private let currentMonthRequestID: Int
    private let dataRefreshRequestID: Int
    private let onOpenTeam: () -> Void

    /// - Parameter model: The root tab's, loaded before the tab is opened. Every other calendar
    ///   keeps one of its own.
    init(
        model: CalendarViewModel? = nil,
        memberID: MemberID? = nil,
        date: DateOnly? = nil,
        scheduleID: ScheduleID? = nil,
        isPushed: Bool = false,
        currentMonthRequestID: Int = 0,
        dataRefreshRequestID: Int = 0,
        onOpenTeam: @escaping () -> Void = {}
    ) {
        _model = StateObject(
            wrappedValue: model ?? CalendarViewModel(memberID: memberID, date: date, scheduleID: scheduleID)
        )
        isPushedMemberCalendar = isPushed
        isTabRoot = model != nil
        self.currentMonthRequestID = currentMonthRequestID
        self.dataRefreshRequestID = dataRefreshRequestID
        self.onOpenTeam = onOpenTeam
    }

    var body: some View {
        Group {
            if let denial = model.accessDenial {
                accessDeniedState(denial)
            } else if model.isLoading && model.days.isEmpty {
                DPLoadingState(label: CalendarLocalization.text("calendar.loading"))
            } else if let error = model.errorMessage, model.days.isEmpty {
                DPErrorState(
                    title: CalendarLocalization.text("calendar.error.title"),
                    message: error,
                    retryTitle: CalendarLocalization.text("calendar.retry"),
                    retryAction: { Task { await model.load(emitErrorFeedback: true) } }
                )
            } else if model.days.isEmpty && isTabRoot {
                // The stored month is still being read; an empty grid or a spinner would flash.
                Color.clear
            } else {
                calendarContent
            }
        }
        .dpKeyboardDismissToolbar()
        .background(DPColor.backgroundPrimary)
        .navigationBarBackButtonHidden(isPushedMemberCalendar)
        // The identity bar's chevron replaces the system back button, so the edge pop has to be
        // restored here; the gesture policy declines it at the tab root, where nothing can pop.
        .dpInteractivePopGestureEnabled()
        .background(CalendarAppearanceReporter { hasFinishedAppearing = $0 })
        .onChange(of: isDateSpotlightRevealable, initial: true) { _, revealable in
            model.setDateSpotlightRevealable(revealable)
        }
        .toolbar { calendarToolbar }
        .task {
            configureFromSession()
            if isTabRoot {
                await model.openTab()
            } else if model.days.isEmpty {
                await model.load()
            } else {
                model.resumeServerRecoveryIfNeeded()
            }
        }
        .onChange(of: currentMonthRequestID) { _, _ in
            Task { await model.goToToday(emitFeedback: false) }
        }
        .onChange(of: dataRefreshRequestID) { _, _ in
            guard session.availability == .online else { return }
            Task { await model.refreshAfterCalendarTabReturn() }
        }
        .onDisappear {
            monthPreviewTask?.cancel()
            monthPreviewTask = nil
            monthSlideTask?.cancel()
            monthSlideTask = nil
            withTransaction(Transaction(animation: nil)) {
                monthTransition = nil
                monthTrackOffset = 0
                isSlidingMonth = false
                isSwipingMonth = false
            }
            model.cancelBackgroundTasks()
        }
        .onChange(of: session.availability) { _, availability in
            configureFromSession()
            Task {
                if availability == .online || model.days.isEmpty {
                    await model.load()
                }
            }
        }
        .onChange(of: session.state) { _, state in
            // The Calendar can stay mounted while the authenticated account
            // changes. Rebind the detail-only Todo model before a cached item
            // can issue a mutation with the previous account's context.
            todoSelection = nil
            configureFromSession()
            guard case .authenticated = state else { return }
            Task { await model.refreshIdentityAfterTeamChange() }
        }
        .onChange(of: offlineNetworkMonitor.status) { _, status in
            guard status == .satisfied, session.availability == .online else { return }
            Task { await model.handleNetworkBecameReachable() }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: Notification.Name("offlineSyncDidComplete")
        )) { notification in
            guard case .authenticated(let member) = session.state,
                  offlineSyncAccountID(from: notification) == member.id
            else { return }
            Task { await model.handleOfflineSyncCompleted() }
        }
        .fullScreenCover(item: $model.selectedDay) { day in
            DPModalOverlay(
                onDismiss: {
                    model.selectedDay = nil
                    dayModalCanDismiss = true
                    finishDayDismissal()
                },
                canDismiss: dayModalCanDismiss,
                onDismissRequest: { _ in dayDismissRequest += 1 }
            ) { availableSize, dismiss in
                DayDetailView(
                    model: model,
                    initialDay: day,
                    maximumHeight: availableSize.height,
                    onDismissabilityChange: { dayModalCanDismiss = $0 },
                    onBlockedScheduleOwner: { leavesCalendar in
                        refreshesAfterReportedBlock = true
                        leavesAfterBlock = leavesCalendar
                    },
                    dismissRequest: dayDismissRequest
                ) {
                    dismiss()
                }
            }
        }
        // Clears the search only after its cover has finished closing, whichever way it
        // closed, so a picked result has already jumped and queued its spotlight.
        .onChange(of: isSearchCoverOnScreen) { _, isOnScreen in
            if !isOnScreen { model.resetSearch() }
        }
        .fullScreenCover(isPresented: $showsSearch, onDismiss: { isSearchCoverOnScreen = false }) {
            DPModalOverlay(
                onDismiss: {
                    showsSearch = false
                    searchModalCanDismiss = true
                },
                canDismiss: searchModalCanDismiss
            ) { availableSize, dismiss in
                ScheduleSearchView(
                    model: model,
                    maximumHeight: availableSize.height,
                    onDismissabilityChange: { searchModalCanDismiss = $0 },
                    dismiss: dismiss
                )
            }
        }
        .fullScreenCover(item: $dDayModalSelection) { selection in
            DPModalOverlay(
                onDismiss: {
                    dDayModalSelection = nil
                    dDayModalCanDismiss = true
                },
                canDismiss: dDayModalCanDismiss,
                onDismissRequest: { _ in dDayDismissRequest += 1 }
            ) { availableSize, dismiss in
                DDayModalView(
                    model: model,
                    selection: selection,
                    maximumHeight: availableSize.height,
                    onDismissabilityChange: { dDayModalCanDismiss = $0 },
                    dismissRequest: dDayDismissRequest,
                    dismiss: dismiss,
                    onDeleteSuccess: {
                        dDayModalCanDismiss = true
                        dDayModalSelection = nil
                    }
                )
            }
        }
        .fullScreenCover(isPresented: $showsMonthPicker) {
            DPModalOverlay(
                onDismiss: {
                    showsMonthPicker = false
                    monthPickerCanDismiss = true
                },
                canDismiss: monthPickerCanDismiss
            ) { availableSize, dismiss in
                DPMonthPickerModal(
                    selectedYear: model.year,
                    selectedMonth: model.month,
                    availableHeight: availableSize.height,
                    labels: CalendarMonthPickerLabels.labels,
                    identifierPrefix: "calendar.monthPicker",
                    onDismissabilityChange: { monthPickerCanDismiss = $0 },
                    onSelect: { year, month in
                        await model.selectYearMonth(year: year, month: month, emitFeedback: false)
                    },
                    onCurrentMonth: { await model.goToToday(emitFeedback: false) },
                    dismiss: dismiss
                )
            }
        }
        .fullScreenCover(isPresented: $showsDutyComparison) {
            DPModalOverlay(onDismiss: { showsDutyComparison = false }) { availableSize, dismiss in
                DutyComparisonView(model: model, maximumHeight: availableSize.height) {
                    dismiss()
                }
            }
        }
        .fullScreenCover(item: $todoSelection) { selection in
            DPModalOverlay(
                onDismiss: {
                    todoSelection = nil
                    todoDetailCanDismiss = true
                },
                canDismiss: todoDetailCanDismiss && !todoDetailModel.isSaving,
                onDismissRequest: { _ in todoDetailDismissRequest += 1 }
            ) { availableSize, dismiss in
                TodoDetailModal(
                    model: todoDetailModel,
                    todo: selection.todo,
                    maximumHeight: availableSize.height,
                    accountID: authenticatedAccountID,
                    sessionGeneration: session.authenticationSessionGenerationForCurrentAccount,
                    onTodoChanged: { await model.refreshTodoBoard() },
                    onDismissabilityChange: { todoDetailCanDismiss = $0 },
                    dismissRequest: todoDetailDismissRequest,
                    dismiss: dismiss
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("calendar.todo.detail")
            }
        }
        .fullScreenCover(item: $reportTarget) { target in
            DPModalOverlay(
                onDismiss: { finishReportDismissal() },
                canDismiss: reportCanDismiss
            ) { availableSize, dismiss in
                ReportSheet(
                    target: target,
                    maximumHeight: availableSize.height,
                    onDismissabilityChange: { reportCanDismiss = $0 },
                    // The menu that opens this sheet only exists on somebody else's
                    // calendar, so the blocked member is this calendar's own.
                    onBlocked: { leavesAfterBlock = true },
                    dismiss: dismiss
                )
            }
        }
        .dpConfirmation(
            isPresented: $showsBlockConfirmation,
            copy: DPConfirmationCopy(
                title: CalendarLocalization.text("calendar.block.confirm.title"),
                message: CalendarLocalization.text("calendar.block.confirm.message"),
                confirmTitle: CalendarLocalization.text("calendar.block.confirm.action"),
                cancelTitle: CalendarLocalization.text("calendar.cancel"),
                isDestructive: true
            ),
            isWorking: blockModel.isBlocking,
            canDismiss: !blockModel.isBlocking,
            finishDismissal: { finishBlockConfirmationDismissal() },
            confirm: { dismiss in confirmBlock(dismissConfirmation: dismiss) }
        )
        .alert(CalendarLocalization.text("calendar.error.title"), isPresented: Binding(
            get: { blockModel.errorMessage != nil },
            set: { if !$0 { blockModel.errorMessage = nil } }
        )) {
            Button(CalendarLocalization.text("calendar.ok"), role: .cancel) { blockModel.errorMessage = nil }
        } message: {
            Text(blockModel.errorMessage ?? "")
        }
        .alert(CalendarLocalization.text(model.errorMessage == nil ? "calendar.schedule.title" : "calendar.error.title"), isPresented: Binding(
            get: { (model.errorMessage != nil || (model.scheduleSaveNotice != nil && model.selectedDay == nil)) && !model.days.isEmpty },
            set: { if !$0 { model.errorMessage = nil; model.scheduleSaveNotice = nil } }
        )) {
            Button(CalendarLocalization.text("calendar.ok"), role: .cancel) {
                model.errorMessage = nil
                model.scheduleSaveNotice = nil
            }
        } message: {
            Text(model.errorMessage ?? model.scheduleSaveNotice ?? "")
        }
        .fileImporter(isPresented: $importsDutyBatch, allowedContentTypes: dutyBatchContentTypes) { result in
            if case .success(let url) = result { Task { await model.uploadDutyBatch(url: url) } }
        }
        .alert(CalendarLocalization.text("calendar.duty.excel.title"), isPresented: Binding(
            get: { model.dutyBatchMessage != nil }, set: { if !$0 { model.dutyBatchMessage = nil } }
        )) { Button(CalendarLocalization.text("calendar.ok"), role: .cancel) { model.dutyBatchMessage = nil } } message: { Text(model.dutyBatchMessage ?? "") }
    }

    /// The spotlight waits until it can be seen: the screen is fully in and the search is gone.
    private var isDateSpotlightRevealable: Bool {
        hasFinishedAppearing && !isSearchCoverOnScreen
    }

    private var calendarContent: some View {
        ZStack(alignment: .top) {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: DPSpacing.small) {
                        if model.isShowingCachedData || model.pendingScheduleCount > 0 {
                            offlineStateBanner
                        }
                        if model.isMyCalendar, model.me != nil, model.me?.teamId == nil {
                            noTeamDutyBanner
                        }
                        if showsDutyToolbar {
                            dutyToolbar
                        }
                        if !model.isQuickDutyEditing && !model.comparedMemberIDs.isEmpty {
                            comparisonLegend
                        }
                        swipeableCalendarGrid
                        if !model.isQuickDutyEditing {
                            monthDDayPager
                        }
                    }
                    .padding(.horizontal, DPSpacing.small)
                    .padding(.top, DPSpacing.extraSmall)
                    .padding(.bottom, DPSpacing.large)
                    .animation(
                        reduceMotion ? nil : .easeInOut(duration: CalendarMonthSwipe.slideInDuration),
                        value: visibleCalendarDays.count
                    )
                }
                .scrollDisabled(isCalendarScrollLocked)
                // Brings a spotlit day into view; one that is already visible stays put.
                .onChange(of: model.dateFlash?.id) { _, _ in
                    guard let target = CalendarDateFlash.scrollTarget(for: model.dateFlash) else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                        scroll.scrollTo(target, anchor: nil)
                    }
                }
            }

            thisMonthCalloutLayer
                .offset(y: DPThisMonthCallout.verticalOffset)
                .alignmentGuide(HorizontalAlignment.center) { _ in DPThisMonthCallout.tailCenter }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: showsThisMonthCallout)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(CalendarTopScrollEdgeEffectModifier())
        .refreshable { await model.load() }
    }

    private var offlineStateBanner: some View {
        VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
            if model.isShowingCachedData {
                Label {
                    Text(CalendarLocalization.text("calendar.offline.cached"))
                } icon: {
                    Image(systemName: "wifi.slash")
                }
                if let storedAt = model.cacheStoredAt {
                    Text(CalendarLocalization.format(
                        "calendar.offline.cachedAt",
                        DateFormatter.localizedString(from: storedAt, dateStyle: .short, timeStyle: .short)
                    ))
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textSecondary)
                }
            }
            if model.pendingScheduleCount > 0 {
                Text(CalendarLocalization.format(
                    "calendar.offline.pending",
                    model.pendingScheduleCount
                ))
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textSecondary)
            }
        }
        .font(DPTypography.caption)
        .foregroundStyle(DPColor.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DPSpacing.small)
        .padding(.vertical, DPSpacing.extraSmall)
        .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("calendar.offline.banner")
    }

    // A refusal is not a failed load, so it offers no retry.
    private func accessDeniedState(_ denial: CalendarAccessDenial) -> some View {
        ContentUnavailableView {
            Label {
                Text(verbatim: CalendarLocalization.text(denial.messageKey, table: "Errors"))
                    .font(DPTypography.heading)
                    .foregroundStyle(DPColor.textPrimary)
            } icon: {
                Image(systemName: "lock")
                    .foregroundStyle(DPColor.textSecondary)
                    .accessibilityHidden(true)
            }
        } actions: {
            if denial == .friendsOnly {
                friendRequestAction
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("calendar.accessDenied")
    }

    @ViewBuilder
    private var friendRequestAction: some View {
        if model.friendRequestState == .sent {
            Text(verbatim: AppLocalization.format(
                "social.request.sent",
                table: "Social",
                arguments: [CalendarLocalization.text("social.request.friend", table: "Social")]
            ))
            .font(DPTypography.supporting)
            .foregroundStyle(DPColor.textSecondary)
            .accessibilityIdentifier("calendar.accessDenied.requestSent")
        } else {
            VStack(spacing: DPSpacing.small) {
                Button {
                    Task { await model.sendFriendRequestFromAccessDenial() }
                } label: {
                    HStack(spacing: DPSpacing.small) {
                        if model.friendRequestState == .sending {
                            ProgressView()
                        }
                        Text(verbatim: CalendarLocalization.text("social.action.addFriend", table: "Social"))
                    }
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(model.friendRequestState != .idle)
                .accessibilityIdentifier("calendar.accessDenied.addFriend")
                if let message = model.friendRequestErrorMessage {
                    Text(verbatim: message)
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.danger)
                }
            }
        }
    }

    private var noTeamDutyBanner: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            Label {
                Text(CalendarLocalization.text("calendar.duty.noTeam.title"))
                    .font(DPTypography.heading)
                    .foregroundStyle(DPColor.textPrimary)
            } icon: {
                Image(systemName: "building.2")
                    .foregroundStyle(DPColor.accent)
            }
            Text(CalendarLocalization.text("calendar.duty.noTeam.message"))
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                onOpenTeam()
            } label: {
                Label(
                    CalendarLocalization.text("calendar.duty.noTeam.openTeam"),
                    systemImage: "arrow.right"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(DPPrimaryButtonStyle())
            .accessibilityIdentifier("calendar.duty.noTeam.openTeam")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DPSpacing.medium)
        .background(DPColor.accentSoft)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(DPColor.accentBorder)
        }
        .accessibilityIdentifier("calendar.duty.noTeam.banner")
    }

    private func configureFromSession() {
        guard case .authenticated(let member) = session.state else {
            todoDetailModel.configureSession(accountID: nil, availability: .offline)
            return
        }
        model.configure(
            accountID: member.id,
            isOffline: session.availability.isOffline,
            sessionGeneration: session.authenticationSessionGenerationForCurrentAccount
        )
        todoDetailModel.configureSession(
            accountID: member.id,
            availability: session.availability,
            sessionGeneration: session.authenticationSessionGenerationForCurrentAccount
        )
    }

    private var authenticatedAccountID: MemberID? {
        guard case .authenticated(let member) = session.state else { return nil }
        return member.id
    }

    private func offlineSyncAccountID(from notification: Notification) -> MemberID? {
        if let accountID = notification.object as? MemberID { return accountID }
        if let accountID = notification.object as? NSNumber { return accountID.int64Value }
        if let accountID = notification.userInfo?["accountID"] as? MemberID { return accountID }
        if let accountID = notification.userInfo?["accountID"] as? NSNumber { return accountID.int64Value }
        return nil
    }

    // One principal header keeps the capsule on the bar's centre; separate side items let the
    // bar slide it by the identity's width.
    @ToolbarContentBuilder
    private var calendarToolbar: some ToolbarContent {
        DPDashboardHeaderToolbarItem(placement: .principal) {
            DPMonthHeaderBar {
                memberIdentityBar
            } center: {
                monthControls
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("calendar.month.controls")
            } trailing: {
                if model.canSearchSchedules {
                    searchControl
                }
            }
        }
    }

    private var showsMemberActions: Bool {
        isPushedMemberCalendar && !model.isMyCalendar && model.me != nil
    }

    private var memberActionsMenu: some View {
        Menu {
            Button(role: .destructive) {
                guard let memberID = model.targetMemberID else { return }
                DPHapticCenter.shared.emit(.routine)
                withoutPresentationAnimation {
                    reportTarget = ReportTarget(
                        type: .member,
                        targetID: String(memberID),
                        name: model.targetName
                    )
                }
            } label: {
                Label {
                    Text(CalendarLocalization.text("calendar.report.member"))
                } icon: {
                    DPReportBeaconIcon()
                }
            }
            .accessibilityIdentifier("calendar.member.report")

            Button(role: .destructive) {
                withoutPresentationAnimation { showsBlockConfirmation = true }
            } label: {
                Label(CalendarLocalization.text("calendar.block.member"), systemImage: "hand.raised")
            }
            .accessibilityIdentifier("calendar.member.block")
        } label: {
            memberIdentity
                .contentShape(Rectangle())
        }
        .accessibilityLabel(CalendarLocalization.text("calendar.more"))
        .accessibilityValue(model.targetName)
        .accessibilityIdentifier("calendar.member.menu")
    }

    // Depends on the push, not on whose calendar it is: a team shift grid and Admin can push
    // your own calendar too, and that push needs a way back.
    private var memberBackAction: (() -> Void)? {
        guard isPushedMemberCalendar else { return nil }
        return {
            DPHapticCenter.shared.emit(.routine)
            dismiss()
        }
    }

    private var memberIdentityBar: some View {
        HStack(spacing: 0) {
            if let memberBackAction {
                Button(action: memberBackAction) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DPColor.accent)
                        .frame(width: Self.barBackWidth, height: DPSize.minimumTouchTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CalendarLocalization.text("calendar.member.back"))
                .accessibilityValue(model.targetName)
                .accessibilityIdentifier("calendar.member.back")
                // The header reaches into the bar's margin, where the bar drops touches.
                .padding(.leading, DPMonthHeaderPlacement.marginOutset)
            }
            if showsMemberActions {
                memberActionsMenu
            } else {
                memberIdentity
            }
        }
        .frame(minHeight: DPSize.minimumTouchTarget)
    }

    private var memberIdentity: some View {
        HStack(spacing: memberBackAction == nil ? 6 : 4) {
            CalendarMemberAvatar(
                memberID: model.targetMemberID,
                hasProfilePhoto: model.targetHasProfilePhoto,
                profilePhotoVersion: model.targetProfilePhotoVersion,
                size: memberBackAction == nil ? Self.barAvatarSize : Self.barAvatarSizeBesideBack
            )
            DPFittedMemberName(name: model.targetName)
                .font(DPFont.bold(size: 12, relativeTo: .caption))
                .foregroundStyle(DPColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(minHeight: DPSize.minimumTouchTarget)
        .accessibilityElement(children: .combine)
    }

    private var showsThisMonthCallout: Bool {
        CalendarVisualLogic.showsThisMonthCallout(year: model.year, month: model.month, today: Date())
    }

    // Narrower than `DPSize.minimumTouchTarget` because the navigation bar cannot fit the
    // identity, the month navigation and this control otherwise. Height stays at the full target.
    private static let barControlWidth: CGFloat = 36

    // The leading slot cannot fit two 44pt-wide controls, so back is barely wider than its
    // chevron. Height stays at the full touch target.
    private static let barBackWidth: CGFloat = 16

    // The centred capsule leaves the leading slot about 73pt on a 375pt screen. Beside the
    // back chevron a smaller avatar keeps room for a short name instead of one letter.
    private static let barAvatarSize: CGFloat = 32
    private static let barAvatarSizeBesideBack: CGFloat = 24

    // Hosted by the calendar body, not the navigation-bar item, so the item keeps its native
    // 44pt height and the callout keeps its scaled hit area.
    @ViewBuilder
    private var thisMonthCalloutLayer: some View {
        if showsThisMonthCallout {
            DPThisMonthCallout(label: CalendarLocalization.text("calendar.month.goToThisMonth")) {
                Task { await model.goToToday() }
            }
            .disabled(model.isLoading || isSlidingMonth)
            .transition(.offset(y: -4).combined(with: .opacity))
        }
    }

    private var monthControls: some View {
        DPMonthCapsule(
            yearMonth: String(format: "%04d-%02d", model.year, model.month),
            monthFontSize: DPMonthCapsuleMetrics.compactMonthFontSize,
            monthAccessibilityLabel: CalendarLocalization.text("calendar.month.choose"),
            monthIdentifier: "calendar.month.display",
            previous: DPMonthCapsuleArrow(
                label: CalendarLocalization.text("calendar.month.previous"),
                identifier: "calendar.month.previous"
            ) {
                Task { await model.changeMonth(by: -1) }
            },
            next: DPMonthCapsuleArrow(
                label: CalendarLocalization.text("calendar.month.next"),
                identifier: "calendar.month.next"
            ) {
                Task { await model.changeMonth(by: 1) }
            }
        ) {
            DPHapticCenter.shared.emit(.routine)
            withoutPresentationAnimation { showsMonthPicker = true }
        }
        .disabled(model.isLoading || isSlidingMonth)
    }

    private var searchControl: some View {
        Button(action: performSearch) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(DPColor.accentHover)
                .frame(width: Self.barControlWidth, height: DPSize.minimumTouchTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(CalendarLocalization.text("calendar.search"))
    }

    private func confirmBlock(dismissConfirmation: @escaping () -> Void) {
        guard let memberID = model.targetMemberID, !blockModel.isBlocking else { return }
        Task {
            leavesAfterBlock = await blockModel.block(memberID: memberID)
            await Task.yield()
            dismissConfirmation()
        }
    }

    private func finishBlockConfirmationDismissal() {
        showsBlockConfirmation = false
        leaveBlockedMemberCalendar()
    }

    private func finishReportDismissal() {
        reportTarget = nil
        reportCanDismiss = true
        leaveBlockedMemberCalendar()
    }

    private func finishDayDismissal() {
        let shouldRefresh = refreshesAfterReportedBlock && !leavesAfterBlock
        refreshesAfterReportedBlock = false
        if shouldRefresh {
            Task { await model.load() }
        }
        leaveBlockedMemberCalendar()
    }

    // A blocked member's calendar no longer loads, so leave it. Call only from a cover's dismissal
    // callback: SwiftUI drops navigation requested while a cover is still on screen.
    private func leaveBlockedMemberCalendar() {
        guard leavesAfterBlock else { return }
        leavesAfterBlock = false
        Task {
            await Task.yield()
            memberBackAction?()
        }
    }

    private func performSearch() {
        guard model.canSearchSchedules else { return }
        DPHapticCenter.shared.emit(.routine)
        withoutPresentationAnimation {
            isSearchCoverOnScreen = true
            showsSearch = true
        }
        if !model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Task { await model.search() }
        }
    }

    private var dutyToolbar: some View {
        Group {
            if model.isQuickDutyEditing {
                quickDutyPanel
            } else {
                HStack(spacing: DPSpacing.small) {
                    dutySummary
                        .frame(maxWidth: .infinity, alignment: .leading)
                    normalDutyActions
                }
            }
        }
    }

    private var comparisonLegend: some View {
        HStack(spacing: DPSpacing.extraSmall) {
            ForEach(Array(model.comparedMemberIDs.enumerated()), id: \.element) { index, id in
                let name = model.me?.id == id ? model.me?.name : model.friends.first { $0.id == id }?.name
                HStack(spacing: DPSpacing.extraSmall) {
                    ComparisonNumber(number: index + 1)
                    Text(verbatim: name ?? "")
                        .font(DPTypography.label)
                        .foregroundStyle(DPColor.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(DPSpacing.small)
        .background(DPColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
    }

    private var showsDutyToolbar: Bool {
        CalendarMainLayout.shouldShowDutyToolbar(
            hasDutySummary: model.days.contains { $0.duty?.month == model.month },
            hasComparisonAction: (model.isMyCalendar && !model.friends.isEmpty)
                || (!model.isMyCalendar && model.me?.id != nil),
            hasQuickEditAction: model.canEditDuty && !quickDutyTypes.isEmpty,
            hasImportAction: model.isMyCalendar && model.team?.dutyBatchTemplate != nil,
            isQuickDutyEditing: model.isQuickDutyEditing
        )
    }

    private var normalDutyActions: some View {
        HStack(spacing: 0) {
            if model.isMyCalendar && !model.friends.isEmpty {
                Button {
                    DPHapticCenter.shared.emit(.routine)
                    withoutPresentationAnimation { showsDutyComparison = true }
                } label: {
                    Image(systemName: "person.2")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(CalendarLocalization.text("calendar.compare"))
            } else if !model.isMyCalendar, model.me?.id != nil {
                Button { Task { await model.toggleMyDutyComparison() } } label: {
                    Image(systemName: model.comparedMemberIDs.isEmpty ? "person.2" : "person.2.fill")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(CalendarLocalization.text("calendar.compare.mine"))
            }
            if model.canEditDuty && !quickDutyTypes.isEmpty {
                Button { model.setQuickDutyEditing(true) } label: {
                    Image(systemName: "pencil.line")
                        .foregroundStyle(DPColor.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(CalendarLocalization.text("calendar.duty.quick.start"))
                .accessibilityIdentifier("calendar.duty.quick.start")
            }
            if model.isMyCalendar, model.team?.dutyBatchTemplate != nil {
                Button {
                    DPHapticCenter.shared.emit(.routine)
                    importsDutyBatch = true
                } label: {
                    Image(systemName: "doc.badge.arrow.up")
                        .foregroundStyle(DPColor.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(CalendarLocalization.text("calendar.duty.excel"))
            }
        }
        .foregroundStyle(DPColor.textSecondary)
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay(RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderSecondary))
    }

    private var quickDutyPanel: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            editModeHeader
            Text("calendar.duty.quick.description", tableName: "Calendar")
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(DPColor.warningBorder)
            quickDutyBar
        }
        .padding(DPSpacing.small)
        .background(DPColor.warningSoft)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.large))
        .overlay(RoundedRectangle(cornerRadius: DPRadius.large).stroke(DPColor.warningBorder))
    }

    private var editModeHeader: some View {
        HStack(spacing: DPSpacing.small) {
            Image(systemName: "pencil.line")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DPColor.warningHover)
                .frame(width: 28, height: 28)
                .background(DPColor.backgroundCard, in: RoundedRectangle(cornerRadius: DPRadius.compact))
                .overlay {
                    RoundedRectangle(cornerRadius: DPRadius.compact)
                        .stroke(DPColor.warningBorder, lineWidth: DPChrome.borderWidth)
                }

            Text(CalendarLocalization.text("calendar.duty.quick.active"))
                .font(DPFont.bold(size: 13, relativeTo: .subheadline))
                .foregroundStyle(DPColor.textPrimary)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            DPIconActionButton(
                systemImage: "xmark",
                label: CalendarLocalization.text("calendar.duty.quick.exit"),
                showsLabel: true,
                tone: .warning
            ) {
                model.setQuickDutyEditing(false, emitFeedback: false)
            }
            .fixedSize()
            .padding(.trailing, -DPIconActionMetrics.touchPadding)
            .accessibilityIdentifier("calendar.duty.quick.exit")
        }
    }

    private func openTodo(_ todo: TodoDTO) {
        guard TodoID(uuidString: todo.id) != nil else { return }
        DPHapticCenter.shared.emit(.routine)
        todoSelection = CalendarTodoSelection(todo: todo)
    }

    private var dutyBatchContentTypes: [UTType] {
        let extensions = CalendarFeatureLogic.normalizedFileExtensions(
            model.team?.dutyBatchTemplate?.fileExtensions ?? []
        )
        let types = extensions.compactMap {
            UTType(filenameExtension: String($0.dropFirst()))
        }
        return types.isEmpty ? [.spreadsheet] : types
    }

    private var dutySummary: some View {
        let counts = Dictionary(grouping: model.dutySummaryDuties, by: { $0.dutyType ?? CalendarLocalization.text("calendar.off") })
        return AnyView(ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DPSpacing.small) {
                ForEach(counts.keys.sorted(), id: \.self) { name in
                    HStack(spacing: DPSpacing.extraSmall) {
                        RoundedRectangle(cornerRadius: 2).fill(color(hex: counts[name]?.first?.dutyColor)).frame(width: 16, height: 16)
                        Text(name).foregroundStyle(DPColor.textSecondary)
                        Text("\(counts[name]?.count ?? 0)").bold().foregroundStyle(DPColor.textPrimary)
                    }
                    .font(DPTypography.caption)
                }
            }
            .frame(minHeight: DPSize.minimumTouchTarget)
        })
    }

    private var quickDutyBar: some View {
        CalendarFlowLayout(spacing: DPSpacing.small) {
            HStack(spacing: 0) {
                quickDutyStep(offset: -1, label: CalendarLocalization.text("calendar.duty.quick.prevDay"))
                Text(CalendarLocalization.monthDay(
                    year: model.quickDutyDay?.cell.year ?? model.year,
                    month: model.quickDutyDay?.cell.month ?? model.month,
                    day: model.quickDutyDay?.cell.day ?? 1
                ))
                    .font(DPFont.bold(size: 14, relativeTo: .subheadline))
                    .foregroundStyle(DPColor.warningHover)
                    .frame(minWidth: 38)
                quickDutyStep(offset: 1, label: CalendarLocalization.text("calendar.duty.quick.nextDay"))
            }
            .background(DPColor.backgroundCard)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay(RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderSecondary))

            ForEach(quickDutyTypes, id: \.id) { type in
                quickDutyButton(
                    id: type.id,
                    name: type.displayName(isMyCalendar: model.isMyCalendar),
                    color: color(hex: type.color),
                    foreground: CalendarVisualLogic.usesLightForeground(on: type.color)
                        ? DPColor.textOnDark
                        : DPColor.textOnLight
                )
                .accessibilityLabel(Text(verbatim: type.name))
            }

        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quickDutyStep(offset: Int, label: String) -> some View {
        Button { model.moveQuickDutyFocus(by: offset) } label: {
            Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim: label))
    }

    private func quickDutyButton(
        id: DutyTypeID?,
        name: String,
        color: Color,
        foreground: Color
    ) -> some View {
        let selected = model.quickDutyDay?.duty?.dutyTypeId == id
        return Button { Task { await model.applyQuickDuty(dutyTypeID: id) } } label: {
            Text(name)
                .font(DPTypography.label)
                .foregroundStyle(foreground)
                .padding(.horizontal, DPSpacing.compact)
                .frame(minWidth: DPSize.minimumTouchTarget, minHeight: DPSize.minimumTouchTarget)
                .background(color)
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                .overlay {
                    RoundedRectangle(cornerRadius: DPRadius.standard)
                        .stroke(
                            selected ? DPColor.warningHover : DPColor.borderPrimary,
                            lineWidth: selected ? 2 : DPChrome.borderWidth
                        )
                }
                .shadow(
                    color: DPColor.warningHover.opacity(selected ? 0.35 : 0),
                    radius: 3,
                    y: 1
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var visibleCalendarDays: [CalendarDayContent] {
        let cells = model.days.map(\.cell)
        let visibleRange = CalendarDateSupport.displayedCellRange(in: cells)
        return Array(model.days[visibleRange])
    }

    private var displayedMonthKey: OfflineMonthKey {
        guard let cell = model.days.first(where: { $0.cell.isCurrentMonth }) else {
            return OfflineMonthKey(year: model.year, month: model.month)
        }
        return OfflineMonthKey(year: cell.cell.year, month: cell.cell.month)
    }

    private var calendarWeekdayHeader: some View {
        CalendarWeekdayStrip(todayIndex: DPCalendarCellStyle.todayWeekdayIndex(
            year: displayedMonthKey.year,
            month: displayedMonthKey.month,
            today: Date(),
            calendar: CalendarDateSupport.calendar
        ))
    }

    private var calendarGrid: some View {
        VStack(spacing: DPCalendarCellStyle.gutterWidth) {
            calendarWeekdayHeader
            monthBodyPager
        }
        .background(DPCalendarCellStyle.gutterColor)
        .overlayPreferenceValue(CalendarDateSpotlightTargetKey.self) { target in
            if let target, let flash = model.dateFlash {
                GeometryReader { proxy in
                    CalendarDateSpotlight(target: proxy[target.bounds], lift: target.lift).id(flash.id)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DPCalendarCellStyle.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: DPCalendarCellStyle.cornerRadius)
                .stroke(DPCalendarCellStyle.gutterColor, lineWidth: 1)
        )
    }

    // Swipes move only the date rows; the weekday strip above them stays still.
    private var monthBodyPager: some View {
        Group {
            if let transition = monthTransition {
                CalendarMonthPageTrack(
                    pages: transition.pages,
                    width: calendarGridWidth,
                    height: transitionBodyHeight,
                    offset: monthTrackOffset
                ) { page, index in
                    calendarMonthBody(page: page, isInteractive: index == 1 && !isSlidingMonth)
                }
                // The track and the resting month show the same page in the same place
                // when a swipe commits; a fade would dissolve the grid through the gutter.
                .transition(.identity)
            } else {
                calendarMonthBody(
                    page: CalendarMonthPage(key: displayedMonthKey, days: model.days),
                    isInteractive: true
                )
                .fixedSize(horizontal: false, vertical: true)
                .transition(.identity)
            }
        }
        .onPreferenceChange(CalendarMonthBodyHeightsPreferenceKey.self) { heights in
            guard !heights.isEmpty else { return }
            if monthTransition == nil,
               let height = heights[displayedMonthKey],
               height > 0 {
                calendarBodyHeight = height
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { updateCalendarGridWidth(proxy.size.width) }
                    .onChange(of: proxy.size.width) { _, width in updateCalendarGridWidth(width) }
            }
        }
        .background(DPCalendarCellStyle.gutterColor)
        .clipShape(CalendarMonthBodyClip())
        // A plain DragGesture claims a drag with the slightest sideways lean, which keeps the
        // page underneath from scrolling.
        .dpHorizontalPan(
            isEnabled: !isCalendarZoomActive,
            onChanged: followMonthSwipe,
            onEnded: finishMonthSwipe,
            onCancelled: cancelMonthSwipe
        )
    }

    private func calendarMonthBody(
        page: CalendarMonthPage,
        isInteractive: Bool
    ) -> some View {
        let cells = page.days.map(\.cell)
        let range = CalendarDateSupport.displayedCellRange(in: cells)
        let days = Array(page.days[range])

        let openDDay: ((DDayDTO) -> Void)? = isInteractive
            ? { item in if !isCalendarTapIgnored { openDDayDetail(item) } }
            : nil
        let spanLanes = DPCalendarSpanLanes.layout(
            days.map(\.schedules),
            id: \.id,
            daysFromStart: \.daysFromStart,
            totalDays: \.totalDays
        )
        let today = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: Date())
        let ribbonDays = days.map {
            DPCalendarSpanRibbonDay(
                dutyColor: $0.duty?.dutyColor,
                isCurrentMonth: $0.cell.isCurrentMonth,
                isToday: $0.cell.year == today.year && $0.cell.month == today.month && $0.cell.day == today.day
            )
        }
        let comparedDutyRows = CalendarComparedDutyRows.rows(for: days.map(\.comparedDuties), selection: model.comparedMemberIDs)

        return CalendarMonthCellGrid(items: days) { index, day in
                let opensDetail = isInteractive
                    && CalendarDayOpenPolicy.opensDetail(day, canEdit: model.canEdit)
                let cell = CalendarDayCell(
                    day: day,
                    weekday: index % 7,
                    isLastRow: index / 7 == (days.count - 1) / 7,
                    comparedDuties: comparedDutyRows[index],
                    spanLanes: spanLanes[index],
                    weekDays: DPCalendarSpanRibbonDay.week(containing: index, in: ribbonDays),
                    highlighted: model.highlightedDate == day.cell.date,
                    // A swipe also lays out the neighbouring months, whose outside-month
                    // copy of the date must not take the spotlight hole off screen.
                    isSpotlit: day.cell.isCurrentMonth && model.dateFlash?.date == day.cell.date,
                    pinnedDDay: model.pinnedDDay,
                    hidesDetails: model.isQuickDutyEditing,
                    calendarMemberID: model.targetMemberID,
                    isMyCalendar: model.isMyCalendar,
                    opensDetail: opensDetail,
                    openTodo: { todo in if !isCalendarTapIgnored { openTodo(todo) } },
                    openDDay: openDDay
                )
                if opensDetail {
                    cell.onTapGesture {
                        // A sideways pull is a swipe, even when it stops short of the next month.
                        guard !isSwipingMonth, !isSlidingMonth else { return }
                        // The finger lifted last after a pinch was zooming, not tapping.
                        guard !isCalendarTapIgnored else { return }
                        if model.isQuickDutyEditing { model.focusQuickDuty(on: day) }
                        else {
                            withoutPresentationAnimation { model.selectDay(day) }
                        }
                    }
                } else {
                    cell
                }
        }
        .background(DPCalendarCellStyle.gutterColor)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: CalendarMonthBodyHeightsPreferenceKey.self,
                    value: [page.key: proxy.size.height]
                )
            }
        }
        .allowsHitTesting(isInteractive && !isSlidingMonth)
        .accessibilityHidden(!isInteractive)
    }

    private func placeholderMonthPage(for key: OfflineMonthKey) -> CalendarMonthPage {
        if let days = model.readyMonthPreview(year: key.year, month: key.month) {
            return CalendarMonthPage(key: key, days: days)
        }
        return CalendarMonthPage(
            key: key,
            days: CalendarDateSupport.placeholderCells(year: key.year, month: key.month).map {
                CalendarDayContent(
                    cell: $0,
                    duty: nil,
                    schedules: [],
                    holidays: [],
                    todos: [],
                    dDays: [],
                    comparedDuties: []
                )
            }
        )
    }

    private var transitionBodyHeight: CGFloat {
        monthTransition?.viewport.height
            ?? max(calendarBodyHeight, minimumBodyHeight(for: CalendarMonthPage(key: displayedMonthKey, days: model.days)))
    }

    private func minimumBodyHeight(for page: CalendarMonthPage) -> CGFloat {
        let rows = CGFloat(visibleRowCount(for: page))
        return rows * CalendarVisualLogic.compactCellMinimumHeight
            + max(rows - 1, 0) * DPCalendarCellStyle.gutterWidth
    }

    private func visibleRowCount(for page: CalendarMonthPage) -> Int {
        let cells = page.days.map(\.cell)
        let range = CalendarDateSupport.displayedCellRange(in: cells)
        return max(range.count / 7, 1)
    }

    private func updateCalendarGridWidth(_ width: CGFloat) {
        guard width > 0 else { return }
        calendarGridWidth = width
    }

    // VoiceOver never sees this drag; it changes months with the navigation bar's chevrons.
    private var swipeableCalendarGrid: some View {
        DPCalendarZoom(
            resetID: AnyHashable("\(model.targetMemberID?.description ?? "self")-\(displayedMonthKey.year)-\(displayedMonthKey.month)-\(model.isQuickDutyEditing)"),
            isActive: $isCalendarZoomActive,
            isScrollLocked: $isCalendarScrollLocked,
            ignoresTaps: $isCalendarTapIgnored
        ) {
            calendarGrid
        }
    }

    private func beginMonthTransitionIfNeeded() {
        guard monthTransition == nil,
              !model.isLoading,
              model.days.count == 42,
              displayedMonthKey == OfflineMonthKey(year: model.year, month: model.month)
        else { return }

        let source = displayedMonthKey
        let previous = source.offsetByMonths(-1)
        let next = source.offsetByMonths(1)
        let transition = CalendarMonthTransition(
            id: UUID(),
            pages: [
                placeholderMonthPage(for: previous),
                CalendarMonthPage(key: source, days: model.days),
                placeholderMonthPage(for: next)
            ],
            viewport: CalendarMonthBodyViewport(sourceHeight: max(
                calendarBodyHeight,
                minimumBodyHeight(for: CalendarMonthPage(key: source, days: model.days))
            ))
        )
        withTransaction(Transaction(animation: nil)) {
            monthTransition = transition
            monthTrackOffset = CalendarMonthSwipe.trackOffset(width: calendarGridWidth, drag: 0)
        }

        monthPreviewTask?.cancel()
        monthPreviewTask = Task {
            async let previousDays = model.cachedMonthPreview(year: previous.year, month: previous.month)
            async let nextDays = model.cachedMonthPreview(year: next.year, month: next.month)
            let (loadedPrevious, loadedNext) = await (previousDays, nextDays)
            guard !Task.isCancelled,
                  var activeTransition = monthTransition,
                  activeTransition.id == transition.id
            else { return }
            if let loadedPrevious {
                activeTransition.pages[0] = CalendarMonthPage(key: previous, days: loadedPrevious)
            }
            if let loadedNext {
                activeTransition.pages[2] = CalendarMonthPage(key: next, days: loadedNext)
            }
            monthTransition = activeTransition
        }
    }

    private func followMonthSwipe(translation: CGSize) {
        guard !isCalendarZoomActive, !isSlidingMonth, !model.isLoading else { return }
        beginMonthTransitionIfNeeded()
        guard monthTransition != nil else { return }
        let drag = CalendarMonthSwipe.followOffset(
            translation: translation,
            viewportWidth: calendarGridWidth
        )
        monthTrackOffset = CalendarMonthSwipe.trackOffset(width: calendarGridWidth, drag: drag)
        if drag != 0 { isSwipingMonth = true }
    }

    private func finishMonthSwipe(translation: CGSize, velocity: CGSize) {
        guard !isCalendarZoomActive, !isSlidingMonth else { return }
        let offset = CalendarMonthSwipe.monthOffset(
            translation: translation,
            velocity: velocity,
            viewportWidth: calendarGridWidth
        )
        guard offset != 0, let transition = monthTransition else {
            settleUncommittedMonthSwipe()
            return
        }

        isSlidingMonth = true
        let width = calendarGridWidth
        let destinationOffset = CalendarMonthSwipe.settledTrackOffset(width: width, monthOffset: offset)
        withAnimation(reduceMotion ? nil : .easeOut(duration: CalendarMonthSwipe.slideOutDuration)) {
            monthTrackOffset = destinationOffset
        }

        monthSlideTask?.cancel()
        monthSlideTask = Task {
            if !reduceMotion {
                try? await Task.sleep(for: .seconds(CalendarMonthSwipe.slideOutDuration))
            }
            guard !Task.isCancelled, monthTransition?.id == transition.id else { return }

            let didLoadMonth = await model.changeMonth(by: offset)
            guard !Task.isCancelled, monthTransition?.id == transition.id else { return }
            if didLoadMonth {
                monthPreviewTask?.cancel()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: CalendarMonthSwipe.slideInDuration)) {
                    monthTransition = nil
                    monthTrackOffset = 0
                    isSlidingMonth = false
                }
            } else {
                withAnimation(reduceMotion ? nil : .easeOut(duration: CalendarMonthSwipe.slideInDuration)) {
                    monthTrackOffset = CalendarMonthSwipe.trackOffset(width: width, drag: 0)
                }
                if !reduceMotion {
                    try? await Task.sleep(for: .seconds(CalendarMonthSwipe.slideInDuration))
                }
                guard !Task.isCancelled else { return }
                monthPreviewTask?.cancel()
                withTransaction(Transaction(animation: nil)) {
                    monthTransition = nil
                    monthTrackOffset = 0
                    isSlidingMonth = false
                }
            }
        }

        Task {
            try? await Task.sleep(for: .milliseconds(100))
            isSwipingMonth = false
        }
    }

    private func cancelMonthSwipe(translation _: CGSize) {
        guard !isSlidingMonth else { return }
        settleUncommittedMonthSwipe()
    }

    private func settleUncommittedMonthSwipe() {
        guard monthTransition != nil else {
            isSwipingMonth = false
            return
        }
        isSlidingMonth = true
        let width = calendarGridWidth
        withAnimation(reduceMotion ? nil : .easeOut(duration: CalendarMonthSwipe.slideInDuration)) {
            monthTrackOffset = CalendarMonthSwipe.trackOffset(width: width, drag: 0)
        }
        monthSlideTask?.cancel()
        monthSlideTask = Task {
            if !reduceMotion {
                try? await Task.sleep(for: .seconds(CalendarMonthSwipe.slideInDuration))
            }
            guard !Task.isCancelled else { return }
            monthPreviewTask?.cancel()
            withTransaction(Transaction(animation: nil)) {
                monthTransition = nil
                monthTrackOffset = 0
                isSlidingMonth = false
                isSwipingMonth = false
            }
        }
    }

    private var monthDDayPager: some View {
        Group {
            if let transition = monthTransition {
                CalendarMonthPageTrack(
                    pages: transition.pages,
                    width: calendarGridWidth,
                    height: nil,
                    offset: monthTrackOffset
                ) { _, index in
                    dDaySection
                        .allowsHitTesting(index == 1 && !isSwipingMonth && !isSlidingMonth)
                        .accessibilityHidden(index != 1)
                }
                .transition(.identity)
            } else {
                dDaySection
                    .transition(.identity)
            }
        }
    }

    private func openDDayDetail(_ item: DDayDTO) {
        DPHapticCenter.shared.emit(.routine)
        withoutPresentationAnimation { dDayModalSelection = .detail(item) }
    }

    @ViewBuilder
    private var dDaySection: some View {
        if !model.dDays.isEmpty || model.isMyCalendar {
            VStack(alignment: .leading, spacing: DPSpacing.small) {
                HStack(alignment: .center, spacing: DPSpacing.small) {
                    HStack(alignment: .firstTextBaseline, spacing: DPSpacing.small) {
                        Text("calendar.dday.title", tableName: "Calendar")
                            .font(DPTypography.heading)
                            .foregroundStyle(DPColor.textPrimary)
                        Text(verbatim: "\(model.dDays.count)")
                            .font(DPTypography.supporting)
                            .monospacedDigit()
                            .foregroundStyle(DPColor.textMuted)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    if model.isMyCalendar {
                        Button {
                            DPHapticCenter.shared.emit(.routine)
                            withoutPresentationAnimation { dDayModalSelection = .create }
                        } label: {
                            HStack(spacing: DPSpacing.extraSmall) {
                                Image(systemName: "plus")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("calendar.dday.add.short", tableName: "Calendar")
                                    .font(DPTypography.label)
                            }
                            .foregroundStyle(DPColor.textPrimary)
                            .padding(.horizontal, DPSpacing.compact)
                            .frame(height: 30)
                            .background(DPColor.backgroundTertiary, in: RoundedRectangle(cornerRadius: DPRadius.compact))
                            .frame(minHeight: DPSize.minimumTouchTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("calendar.dday.add", tableName: "Calendar"))
                    }
                }
                .padding(.horizontal, 2)
                .frame(minHeight: DPSize.minimumTouchTarget)

                if model.dDays.isEmpty {
                    dDayEmptyState
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(model.dDays.enumerated()), id: \.element.id) { index, item in
                            DDayRow(
                                item: item,
                                isPinned: model.pinnedDDayID == item.id,
                                showsRule: index > 0,
                                canPin: model.isMyCalendar,
                                open: { openDDayDetail(item) },
                                togglePin: { model.togglePinnedDDay(item) }
                            )
                        }
                    }
                    .background(DPColor.backgroundCard)
                    .clipShape(RoundedRectangle(cornerRadius: DPRadius.compact))
                    .overlay(
                        RoundedRectangle(cornerRadius: DPRadius.compact)
                            .stroke(DPColor.borderPrimary, lineWidth: 1)
                    )
                }
            }
            .padding(.top, DPSpacing.extraSmall)
        }
    }

    /// Only the owner sees the section without D-Days, so it always offers the add action.
    private var dDayEmptyState: some View {
        VStack(spacing: DPSpacing.small) {
            Image(systemName: "calendar.badge.plus")
                .font(DPTypography.heading)
                .foregroundStyle(DPColor.textMuted)
                .accessibilityHidden(true)
            Text("calendar.dday.empty", tableName: "Calendar")
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                withoutPresentationAnimation { dDayModalSelection = .create }
            } label: {
                Label(CalendarLocalization.text("calendar.dday.add"), systemImage: "plus")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(DPOutlineButtonStyle())
            .accessibilityIdentifier("calendar.dday.empty.add")
        }
        .frame(maxWidth: .infinity)
        .padding(DPSpacing.medium)
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.compact))
        .overlay(
            RoundedRectangle(cornerRadius: DPRadius.compact)
                .stroke(DPColor.borderPrimary, lineWidth: 1)
        )
        .accessibilityIdentifier("calendar.dday.empty")
    }

    private func color(hex: String?) -> Color {
        guard let hex else { return DPColor.textMuted }
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted), radix: 16) ?? 0x6B7280
        return Color(red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255, blue: Double(value & 0xff) / 255)
    }

    private var quickDutyTypes: [DutyTypeDTO] {
        model.visibleDutyTypes
    }
}

private struct CalendarFlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        layout(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let result = layout(proposal: proposal, subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                proposal: .unspecified
            )
        }
    }

    private func layout(
        proposal: ProposedViewSize,
        subviews: Subviews
    ) -> (size: CGSize, points: [CGPoint]) {
        let availableWidth = proposal.width ?? .infinity
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > availableWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }

        return (CGSize(width: availableWidth, height: y + rowHeight), points)
    }
}

enum CalendarCompactModalLayout {
    static let maximumPanelHeightRatio: CGFloat = 0.9
    /// Tall screens size compact modals as if they were this tall, so they stay compact.
    static let maximumReferenceHeight: CGFloat = 874
    static let minimumBodyHeight: CGFloat = 1

    static func bodyHeight(
        contentHeight: CGFloat,
        maximumPanelHeight: CGFloat,
        fixedChromeHeight: CGFloat
    ) -> CGFloat {
        let availableHeight = max(minimumBodyHeight, maximumPanelHeight - fixedChromeHeight)
        return min(max(contentHeight, minimumBodyHeight), availableHeight)
    }
}

enum CalendarMonthPickerLabels {
    static var labels: DPMonthPickerModal.Labels {
        DPMonthPickerModal.Labels(
            title: CalendarLocalization.text("calendar.month.choose"),
            cancel: CalendarLocalization.text("calendar.cancel"),
            currentMonth: CalendarLocalization.text("calendar.month.current"),
            month: { CalendarLocalization.format("calendar.month.short", $0) }
        )
    }
}

private struct DutyComparisonView: View {
    @ObservedObject var model: CalendarViewModel
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    @State private var selection: [MemberID]
    @State private var isApplying = false

    init(model: CalendarViewModel, maximumHeight: CGFloat, dismiss: @escaping () -> Void) {
        self.model = model
        self.maximumHeight = maximumHeight
        self.dismiss = dismiss
        _selection = State(initialValue: CalendarComparisonPolicy.normalizedSelection(
            model.comparedMemberIDs,
            friends: model.friends
        ))
    }

    var body: some View {
        DPModalPanel(
            maximumPanelHeight: maximumHeight * CalendarCompactModalLayout.maximumPanelHeightRatio
        ) {
            header
        } content: {
            friendGrid
        } footer: {
            footerActions
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            DPModalHeader(isCloseDisabled: isApplying, onClose: dismiss) {
                HStack(spacing: DPSpacing.small) {
                    Image(systemName: "person.2.fill")
                        .foregroundStyle(DPColor.accent)
                    Text(CalendarLocalization.text("calendar.compare"))
                }
            }

            Text(CalendarLocalization.format("calendar.compare.description", 3))
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.accentHover)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DPSpacing.medium)
                .padding(.vertical, DPSpacing.small)
                .background(DPColor.accentSoft)
        }
    }

    private var friendGrid: some View {
        Group {
            if model.friends.isEmpty {
                Text(CalendarLocalization.text("calendar.compare.empty"))
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 88)
            } else {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: DPSpacing.small), GridItem(.flexible())],
                    spacing: DPSpacing.small
                ) {
                    ForEach(model.friends, id: \.id) { friend in
                        friendButton(friend)
                    }
                }
            }
        }
        .padding(DPSpacing.medium)
    }

    private var footerActions: some View {
        VStack(spacing: DPSpacing.small) {
            Text(CalendarLocalization.format("calendar.compare.count", selection.count, 3))
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: DPSpacing.small) {
                Button {
                    selection.removeAll()
                } label: {
                    Text(CalendarLocalization.text("calendar.compare.reset"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(selection.isEmpty || isApplying)

                Button(action: dismiss) {
                    Text(CalendarLocalization.text("calendar.cancel"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(isApplying)

                Button {
                    isApplying = true
                    Task {
                        await model.setFriendDutyComparisons(selection)
                        dismiss()
                    }
                } label: {
                    Group {
                        if isApplying {
                            ProgressView()
                        } else {
                            Text(CalendarLocalization.text("calendar.ok"))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(isApplying)
            }
        }
        .padding(DPSpacing.medium)
    }

    private func friendButton(_ friend: FriendDTO) -> some View {
        let selectable = CalendarComparisonPolicy.isSelectable(friend)
        let selected = selectable && selection.contains(friend.id)
        let disabled = !selectable || (!selected && selection.count >= CalendarComparisonPolicy.maximumSelectionCount)
        return Button {
            model.toggleComparisonFriend(friend, in: &selection)
        } label: {
            HStack(spacing: DPSpacing.small) {
                CalendarMemberAvatar(
                    memberID: friend.id,
                    hasProfilePhoto: friend.hasProfilePhoto,
                    profilePhotoVersion: friend.profilePhotoVersion,
                    size: 34
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(friend.name)
                        .font(DPTypography.label)
                        .foregroundStyle(DPColor.textPrimary)
                        .lineLimit(1)
                    if selectable, let team = friend.team, !team.isEmpty {
                        Text(team)
                            .font(DPTypography.caption)
                            .foregroundStyle(DPColor.textMuted)
                            .lineLimit(1)
                    } else if !selectable {
                        Text(CalendarLocalization.text("calendar.compare.noTeam"))
                            .font(DPTypography.caption)
                            .foregroundStyle(DPColor.textMuted)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let index = selection.firstIndex(of: friend.id) {
                    ComparisonNumber(number: index + 1)
                } else {
                    Image(systemName: "circle")
                        .foregroundStyle(DPColor.textMuted)
                }
            }
            .padding(.horizontal, DPSpacing.small)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(selected ? DPColor.accentSoft : DPColor.backgroundSecondary)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(selected ? DPColor.accent : DPColor.borderPrimary, lineWidth: selected ? 2 : 1)
            }
            .opacity(disabled ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled || isApplying)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct CalendarMemberAvatar: View {
    let memberID: MemberID?
    let hasProfilePhoto: Bool
    let profilePhotoVersion: Int64
    let size: CGFloat

    var body: some View {
        DPProfileAvatar(
            memberID: memberID,
            hasProfilePhoto: hasProfilePhoto,
            profilePhotoVersion: profilePhotoVersion,
            size: size
        )
        .accessibilityHidden(true)
    }
}

/// Reports when the screen has finished appearing or begins to leave. SwiftUI's `onAppear`
/// fires as a push starts sliding in; UIKit's `viewDidAppear` waits for it to land.
private struct CalendarAppearanceReporter: UIViewControllerRepresentable {
    let onChange: (Bool) -> Void

    func makeUIViewController(context: Context) -> Controller {
        Controller(onChange: onChange)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onChange = onChange
    }

    final class Controller: UIViewController {
        var onChange: (Bool) -> Void

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onChange(true)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            onChange(false)
        }
    }
}

/// The spotlit day's laid-out frame, and how it is lifted when it is today.
private struct CalendarDateSpotlightTarget {
    let bounds: Anchor<CGRect>
    let lift: DPCalendarTodayLift.Placement?
}

private struct CalendarDateSpotlightTargetKey: PreferenceKey {
    static let defaultValue: CalendarDateSpotlightTarget? = nil

    static func reduce(value: inout CalendarDateSpotlightTarget?, nextValue: () -> CalendarDateSpotlightTarget?) {
        value = value ?? nextValue()
    }
}

/// Dims the month grid around the jumped-to day, then fades away. Each new flash needs a
/// fresh view so the timeline replays from the start.
private struct CalendarDateSpotlight: View {
    let target: CGRect
    /// Today's lift: the hole is then its lifted, rounded card.
    let lift: DPCalendarTodayLift.Placement?
    @State private var dim = 0.0

    var body: some View {
        Cutout(
            hole: lift.map { DPCalendarTodayLift.liftedFrame(target, placement: $0) } ?? target,
            cornerRadius: lift == nil ? 0 : DPCalendarTodayLift.cornerRadius * DPCalendarTodayLift.scale
        )
            .fill(Color.black, style: FillStyle(eoFill: true))
            .opacity(dim)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                for step in CalendarDateFlash.steps {
                    withAnimation(Self.animation(for: step)) { dim = step.dim }
                    do { try await Task.sleep(for: .seconds(step.duration)) } catch { return }
                }
            }
    }

    private static func animation(for step: CalendarDateFlash.Step) -> Animation {
        switch step.curve {
        case .easeIn: .easeIn(duration: step.duration)
        case .linear: .linear(duration: step.duration)
        case .easeOut: .easeOut(duration: step.duration)
        }
    }

    private struct Cutout: Shape {
        let hole: CGRect
        let cornerRadius: CGFloat

        nonisolated func path(in rect: CGRect) -> Path {
            var path = Path(rect)
            path.addRoundedRect(in: hole, cornerSize: CGSize(width: cornerRadius, height: cornerRadius))
            return path
        }
    }
}

private struct CalendarDayCell: View {
    let day: CalendarDayContent
    let weekday: Int
    let isLastRow: Bool
    /// The month's compared-duty rows for this day; `nil` keeps an empty row.
    let comparedDuties: [ComparedDuty?]
    let spanLanes: [DPCalendarSpanLanes.Placement<ScheduleDTO>?]
    let weekDays: [DPCalendarSpanRibbonDay]
    let highlighted: Bool
    let isSpotlit: Bool
    let pinnedDDay: DDayDTO?
    let hidesDetails: Bool
    let calendarMemberID: MemberID?
    let isMyCalendar: Bool
    let opensDetail: Bool
    let openTodo: (TodoDTO) -> Void
    let openDDay: ((DDayDTO) -> Void)?

    var body: some View {
        DPCalendarDayTile(
            day: day.cell.day,
            weekdayIndex: weekday,
            dutyColor: dutyColor,
            isCurrentMonth: isCurrentMonth,
            isToday: isToday,
            hasHoliday: !hidesDetails && !day.holidays.isEmpty,
            highlight: highlightBorder,
            ribbonColumn: !hidesDetails && DPCalendarSpanLanes.startsRibbon(spanLanes, column: weekday) ? weekday : nil,
            isLastRow: isLastRow
        ) {
            if let label = pinLabel {
                Text(verbatim: label)
                    .font(label == "D-Day"
                        ? DPFont.bold(size: CalendarTypography.cellMicro, relativeTo: .caption2)
                        : DPFont.light(size: CalendarTypography.cellMicro, relativeTo: .caption2))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(label == "D-Day" ? primaryForeground : secondaryForeground)
            }
        } content: {
            if !hidesDetails {
                details
            }
        }
        .anchorPreference(key: CalendarDateSpotlightTargetKey.self, value: .bounds) {
            isSpotlit && !hidesDetails ? CalendarDateSpotlightTarget(bounds: $0, lift: isToday ? liftPlacement : nil) : nil
        }
        .contentShape(Rectangle())
        // Without this boundary SwiftUI copies the date label and button trait onto every nested
        // schedule, chip and Todo button, giving VoiceOver and UI automation duplicate targets.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.cell.date.rawValue)
        .accessibilityValue(Text(verbatim: comparisonDescription))
        .accessibilityIdentifier("calendar.day.\(day.cell.date.rawValue)")
        // A day that opens nothing has no tap gesture, so it must not be offered as a button.
        .accessibilityAddTraits(opensDetail ? .isButton : [])
        // The collapsed cell hides its Todo and D-Day buttons, so offer them as custom actions.
        .accessibilityActions {
            if !hidesDetails {
                if let openDDay {
                    ForEach(day.dDays, id: \.id) { item in
                        Button(item.title) { openDDay(item) }
                    }
                }
                ForEach(day.todos, id: \.id) { todo in
                    Button(todo.title) { openTodo(todo) }
                }
            }
        }
    }

    private var comparisonDescription: String {
        guard !hidesDetails else { return "" }
        return comparedDuties.enumerated().compactMap { index, item -> String? in
            guard let item else { return nil }
            let duty = item.duty.dutyType ?? CalendarLocalization.text("calendar.off")
            return "\(index + 1), \(item.name), \(duty)"
        }.joined(separator: ", ")
    }

    // Draws every schedule and due to-do: the tile grows instead of hiding any behind a count.
    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !comparedDuties.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(comparedDuties.enumerated()), id: \.offset) { index, item in
                        if let item {
                            comparedDutyChip(item, number: index + 1)
                        } else {
                            Color.clear.frame(height: CalendarComparedDutyRows.chipHeight)
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            DPCalendarSpanLaneStack(lanes: spanLanes, column: weekday) { placement in
                spanRibbon(placement)
            }
            ForEach(Array(day.holidays.enumerated()), id: \.offset) { _, holiday in
                Text(verbatim: holiday.dateName)
                    .font(DPFont.light(size: CalendarTypography.cellContent, relativeTo: .caption2))
                    .lineLimit(1)
                    .padding(.horizontal, 1)
                    .foregroundStyle(holiday.isHoliday
                        ? DPCalendarCellStyle.holidayForeground(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth)
                        : secondaryForeground)
            }
            ForEach(Array(day.dDays.enumerated()), id: \.element.id) { index, item in
                DPCalendarItemRow(showsRule: index > 0, rule: ruleColor) {
                    dDayMarker(item)
                }
            }
            ForEach(Array(singleDaySchedules.enumerated()), id: \.element.id) { index, schedule in
                DPCalendarItemRow(showsRule: index + day.dDays.count > 0, rule: ruleColor) {
                    scheduleItem(schedule)
                }
            }
            ForEach(day.todos, id: \.id) { todo in
                Button { openTodo(todo) } label: {
                    todoBubble(todo)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                .accessibilityIdentifier("calendar.day.todo.\(todo.id)")
            }
        }
    }

    private var dutyColor: String? { day.duty?.dutyColor }
    private var isCurrentMonth: Bool { day.cell.isCurrentMonth }

    /// Multi-day schedules ride in the ribbon lanes above; the tile lists the rest.
    private var singleDaySchedules: [ScheduleDTO] {
        day.schedules.filter {
            !DPCalendarSpanLanes.isSpan(daysFromStart: $0.daysFromStart, totalDays: $0.totalDays)
        }
    }

    private var isOnFill: Bool {
        DPCalendarCellStyle.tone(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth) != .theme
    }

    private var primaryForeground: Color {
        DPCalendarCellStyle.primaryForeground(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth)
    }

    private var secondaryForeground: Color {
        DPCalendarCellStyle.secondaryForeground(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth)
    }

    private var ruleColor: Color {
        DPCalendarCellStyle.ruleColor(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth)
    }

    /// Quick duty editing keeps its accent focus; a jumped-to date is only spotlit.
    private var highlightBorder: Color? {
        highlighted && hidesDetails ? DPColor.accent : nil
    }

    private var isToday: Bool {
        let today = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: Date())
        return day.cell.year == today.year && day.cell.month == today.month && day.cell.day == today.day
    }


    private var liftPlacement: DPCalendarTodayLift.Placement {
        DPCalendarTodayLift.placement(column: weekday, isLastRow: isLastRow)
    }

    private var pinLabel: String? {
        guard let pinnedDDay, !hidesDetails else { return nil }
        return relativeLabel(pinnedDDay)
    }

    @ViewBuilder
    private func dDayMarker(_ item: DDayDTO) -> some View {
        let label = (Text(Image(systemName: "calendar.badge.checkmark")).font(.system(size: 7)) + Text(verbatim: " \(item.title)"))
            .font(DPFont.bold(size: CalendarTypography.cellContent, relativeTo: .caption2))
            .foregroundStyle(primaryForeground)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        if let openDDay {
            Button { openDDay(item) } label: { label }
                .buttonStyle(.plain)
                .accessibilityIdentifier("calendar.day.dday.\(item.id)")
        } else {
            label
        }
    }

    private func scheduleItem(_ schedule: ScheduleDTO) -> some View {
        let tags = ScheduleTagDisplayPolicy.displayTags(for: schedule, calendarMemberID: calendarMemberID)
        return VStack(alignment: .leading, spacing: 1) {
            DPCalendarScheduleLine(
                title: schedule.content,
                time: CalendarVisualLogic.calendarScheduleTimeText(
                    start: schedule.startDateTime,
                    end: schedule.endDateTime,
                    daysFromStart: schedule.daysFromStart,
                    totalDays: schedule.totalDays
                ),
                hasDetails: !schedule.description.isEmpty || !schedule.attachments.isEmpty,
                showsPrivateLock: showsPrivateBadge(schedule),
                dutyColor: dutyColor,
                isCurrentMonth: isCurrentMonth
            )

            if !tags.isEmpty {
                // Two tags already outgrow a 47pt cell, so they wrap.
                DPMemberTagChips(
                    items: tags,
                    size: .micro,
                    limit: CalendarVisualLogic.maximumTagsPerCellSchedule,
                    alignment: .trailing,
                    onCalendarFill: isOnFill
                )
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func showsPrivateBadge(_ schedule: ScheduleDTO) -> Bool {
        isMyCalendar && !schedule.isTagged && schedule.visibility == .privateAccess
    }

    /// One week-row segment of a multi-day schedule.
    private func spanRibbon(_ placement: DPCalendarSpanLanes.Placement<ScheduleDTO>) -> some View {
        let schedule = placement.item
        return DPCalendarSpanRibbonBand(
            isTrueStart: placement.isTrueStart,
            isTrueEnd: placement.isTrueEnd,
            times: CalendarVisualLogic.spanSegmentTimes(
                start: schedule.startDateTime,
                end: schedule.endDateTime,
                holdsStart: placement.isTrueStart,
                holdsEnd: placement.isTrueEnd
            ),
            days: placement.columns.map { weekDays[$0] },
            tags: ScheduleTagDisplayPolicy.displayTags(for: schedule, calendarMemberID: calendarMemberID),
            titleFloorLeading: showsPrivateBadge(schedule) ? DPCalendarLockBadge.diameter + 2 : 0
        ) {
            HStack(spacing: 2) {
                if showsPrivateBadge(schedule) {
                    DPCalendarLockBadge(onFill: isOnFill)
                }
                scheduleTitleLine(schedule)
            }
        }
    }

    /// Ribbon titles share one flow with their details mark.
    private func scheduleTitleLine(_ schedule: ScheduleDTO) -> Text {
        var line = Text(verbatim: schedule.content)
        if !schedule.description.isEmpty || !schedule.attachments.isEmpty {
            line = line + Text(verbatim: " ") + Text(Image(systemName: "text.bubble"))
        }
        return line
    }

    private func todoBubble(_ todo: TodoDTO) -> some View {
        let inProgress = todo.status == .inProgress
        let colors = CalendarTodoBubbleColors(inProgress: inProgress, onFill: isOnFill)
        return (Text(Image(systemName: "checkmark.square")).font(.system(size: 8, weight: .semibold))
            + Text(verbatim: " \(CalendarVisualLogic.cellTodoTitle(todo.title))"))
            .font(DPFont.light(size: CalendarTypography.cellContent, relativeTo: .caption2))
            .foregroundStyle(colors.foreground)
            .lineLimit(2)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
            .background(colors.background, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(colors.border, lineWidth: 1))
    }

    private func comparedDutyChip(_ item: ComparedDuty, number: Int) -> some View {
        let color = item.duty.dutyColor
        let background = DPCalendarCellStyle.rgb(color) == nil
            ? Self.comparedDutyFallback
            : DPCalendarCellStyle.cellBackground(dutyColor: color, isCurrentMonth: true)
        let foreground = DPCalendarCellStyle.rgb(color) == nil || DPCalendarCellStyle.usesLightForeground(on: color)
            ? DPColor.textOnDark
            : DPColor.textOnLight
        return HStack(spacing: 2) {
            ComparisonNumber(number: number, compact: true)
            Text(item.duty.dutyType ?? CalendarLocalization.text("calendar.off"))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(DPFont.light(size: CalendarTypography.cellContent, relativeTo: .caption2))
        .foregroundStyle(foreground)
        .padding(.leading, 2)
        .padding(.trailing, 3)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: CalendarComparedDutyRows.chipHeight)
        .background(background, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.5), lineWidth: 1))
    }

    /// The web's `--dp-duty-fallback`.
    private static let comparedDutyFallback = Color(red: 108 / 255, green: 117 / 255, blue: 125 / 255)

    private func relativeLabel(_ item: DDayDTO) -> String? {
        CalendarVisualLogic.pinnedDDayLabel(cell: day.cell.date, target: item.date)
    }
}

/// To-do bubble colours. On a duty fill they are fixed, so the bubble reads the same in
/// light and dark; on an empty tile they follow the theme.
nonisolated struct CalendarTodoBubbleColors: Equatable {
    let background: Color
    let border: Color
    let foreground: Color

    init(inProgress: Bool, onFill: Bool) {
        switch (inProgress, onFill) {
        case (false, true):
            background = Self.rgb(0xEFF6FF)
            border = Self.rgb(0x93C5FD)
            foreground = Self.rgb(0x1D4ED8)
        case (true, true):
            background = Self.rgb(0xFFFBEB)
            border = Self.rgb(0xFCD34D)
            foreground = Self.rgb(0xB45309)
        case (false, false):
            background = DPColor.accentSoft
            border = DPColor.accentBorder
            foreground = DPColor.accentHover
        case (true, false):
            background = DPColor.warningSoft
            border = DPColor.warningBorder
            foreground = DPColor.warningHover
        }
    }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

enum CalendarScheduleDestructiveAction: Identifiable {
    case delete(ScheduleDTO)
    case untag(ScheduleDTO)

    var id: String {
        switch self {
        case .delete(let schedule): "delete-\(schedule.id)"
        case .untag(let schedule): "untag-\(schedule.id)"
        }
    }

    var titleKey: String {
        switch self {
        case .delete: "calendar.schedule.delete.confirm.title"
        case .untag: "calendar.schedule.untag.confirm.title"
        }
    }

    var actionKey: String {
        switch self {
        case .delete: "calendar.delete"
        case .untag: "calendar.schedule.untag.confirm.action"
        }
    }

    var message: String {
        switch self {
        case .delete(let schedule):
            CalendarLocalization.format("calendar.schedule.delete.confirm.message", schedule.content)
        case .untag(let schedule):
            CalendarLocalization.format("calendar.schedule.untag.confirm.message", schedule.content)
        }
    }
}

enum CalendarDestructiveActionPolicy {
    static func canBegin(isWorking: Bool) -> Bool { !isWorking }
}

enum CalendarDDayDeleteSuccessDismissalPolicy {
    static func prepareForDismiss(
        authorizeDismiss: () -> Void,
        dismissPresentation: () -> Void,
        yieldTurn: () async -> Void = { await Task.yield() }
    ) async {
        authorizeDismiss()
        await yieldTurn()
        dismissPresentation()
    }
}

enum CalendarModalDismissabilityPolicy {
    static func dayCanDismiss(
        isEditorWorking: Bool,
        hasDestructiveAction: Bool,
        isPerformingDestructiveAction: Bool
    ) -> Bool {
        !isEditorWorking && !hasDestructiveAction && !isPerformingDestructiveAction
    }

    static func dDayCanDismiss(
        isWorking: Bool,
        isConfirmingDelete: Bool,
        deleteSucceeded: Bool
    ) -> Bool {
        deleteSucceeded || (!isWorking && !isConfirmingDelete)
    }
}

private struct DayDetailView: View {
    @ObservedObject var model: CalendarViewModel
    let initialDay: CalendarDayContent
    let maximumHeight: CGFloat
    let onDismissabilityChange: (Bool) -> Void
    /// Raised after a report blocks the schedule owner. The argument says whether that
    /// owner is also the calendar owner, whose block ends access to this screen.
    let onBlockedScheduleOwner: (Bool) -> Void
    let dismissRequest: Int
    let dismiss: () -> Void
    @State private var editorSchedule: ScheduleDTO?
    @State private var createsSchedule = false
    @State private var destructiveAction: CalendarScheduleDestructiveAction?
    @State private var isPerformingDestructiveAction = false
    /// Shown once the confirmation has left; no alert can be presented while it covers this view.
    @State private var deferredDestructiveErrorMessage: String?
    @State private var isEditorWorking = false
    @State private var editorDismissRequest = 0
    @State private var reportTarget: ReportTarget?
    @State private var reportCanDismiss = true
    @State private var reportBlockEndsCalendarAccess = false
    @State private var dismissesAfterReportedBlock = false

    private var day: CalendarDayContent {
        model.selectedDay ?? initialDay
    }

    private var showsEditor: Bool {
        createsSchedule || editorSchedule != nil
    }

    var body: some View {
        Group {
            if showsEditor {
                ScheduleEditorView(
                    model: model,
                    day: day,
                    existing: editorSchedule,
                    maximumPanelHeight: maximumHeight,
                    onCancel: closeEditor,
                    onClose: dismiss,
                    onSaved: closeEditor,
                    dismissRequest: editorDismissRequest,
                    onWorkingChange: updateEditorWorking
                ) { startDay, actions in
                    modalHeader(date: startDay, onBack: actions.back, onClose: actions.close)
                }
                .id(editorSchedule?.id.uuidString ?? "new-\(day.id)")
            } else if model.canEdit {
                DPModalPanel(
                    maximumPanelHeight: maximumHeight * CalendarCompactModalLayout.maximumPanelHeightRatio
                ) {
                    modalHeader(date: day.cell.date, onClose: requestDismissal)
                } content: {
                    scheduleList
                } footer: {
                    modalFooter
                }
            } else {
                // Read-only: the header X is the only dismiss control, so there is no footer.
                DPModalPanel(
                    maximumPanelHeight: maximumHeight * CalendarCompactModalLayout.maximumPanelHeightRatio
                ) {
                    modalHeader(date: day.cell.date, onClose: requestDismissal)
                } content: {
                    scheduleList
                }
            }
        }
        .onAppear(perform: reportDismissability)
        .onChange(of: showsEditor) { _, _ in reportDismissability() }
        .onChange(of: destructiveAction != nil) { _, _ in reportDismissability() }
        .onChange(of: isPerformingDestructiveAction) { _, _ in reportDismissability() }
        .onChange(of: dismissRequest) { _, _ in requestDismissal() }
        .onDisappear {
            // The confirmation cover can hide this view; the Day detail stays guarded.
            guard destructiveAction == nil else { return }
            onDismissabilityChange(true)
        }
        .fullScreenCover(item: $reportTarget) { target in
            DPModalOverlay(
                onDismiss: { finishReportDismissal() },
                canDismiss: reportCanDismiss
            ) { availableSize, dismissReport in
                ReportSheet(
                    target: target,
                    maximumHeight: availableSize.height,
                    onDismissabilityChange: { reportCanDismiss = $0 },
                    onBlocked: { dismissesAfterReportedBlock = true },
                    dismiss: dismissReport
                )
            }
        }
        .dpConfirmation(
            item: $destructiveAction,
            copy: { action in
                DPConfirmationCopy(
                    title: CalendarLocalization.text(action.titleKey),
                    message: action.message,
                    confirmTitle: CalendarLocalization.text(action.actionKey),
                    cancelTitle: CalendarLocalization.text("calendar.cancel"),
                    isDestructive: true
                )
            },
            isWorking: isPerformingDestructiveAction,
            canDismiss: !isPerformingDestructiveAction,
            finishDismissal: { finishDestructiveConfirmationDismissal() },
            confirm: { action, dismissConfirmation in
                performDestructiveAction(action, dismissConfirmation: dismissConfirmation)
            }
        )
        .alert(
            CalendarLocalization.text(model.errorMessage == nil ? "calendar.schedule.title" : "calendar.error.title"),
            isPresented: Binding(
                get: { model.errorMessage != nil || model.scheduleSaveNotice != nil },
                set: { if !$0 { model.errorMessage = nil; model.scheduleSaveNotice = nil } }
            )
        ) {
            Button(CalendarLocalization.text("calendar.ok"), role: .cancel) {
                model.errorMessage = nil
                model.scheduleSaveNotice = nil
            }
        } message: {
            Text(model.errorMessage ?? model.scheduleSaveNotice ?? "")
        }
    }

    private func modalHeader(
        date: DateOnly,
        onBack: (() -> Void)? = nil,
        onClose: @escaping () -> Void
    ) -> some View {
        let label = DatePickerGridLogic.fieldLabel(date, locale: CalendarLocalization.selectedLocale)
        let formattedDate = label.isEmpty ? date.rawValue : label
        return DPModalHeader(
            onBack: onBack,
            isBackDisabled: !dayModalCanRequestDismissal,
            isCloseDisabled: !dayModalCanRequestDismissal,
            onClose: onClose
        ) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DPSpacing.small) {
                    modalModeBadge
                        .fixedSize(horizontal: true, vertical: false)
                    Text(formattedDate)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                    modalModeBadge
                    Text(formattedDate)
                }
            }
        } accessory: {
            // The duty types are for editing only; the grid already shows the day's duty colour.
            if model.canEditDuty, !showsEditor, !model.visibleDutyTypes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.visibleDutyTypes, id: \.id) { type in
                            dutyButton(
                                id: type.id,
                                name: type.displayName(isMyCalendar: model.isMyCalendar),
                                color: calendarColor(type.color)
                            )
                            .accessibilityLabel(Text(verbatim: type.name))
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var modalModeBadge: some View {
        if createsSchedule {
            modeBadge("calendar.schedule.add")
        } else if editorSchedule != nil {
            modeBadge("calendar.schedule.edit")
        }
    }

    private var scheduleList: some View {
        VStack(alignment: .leading, spacing: DPSpacing.compact) {
            if day.schedules.isEmpty {
                Text("calendar.schedule.empty", tableName: "Calendar")
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 56)
            } else {
                ForEach(day.schedules, id: \.id) { schedule in
                    scheduleCard(schedule)
                }
            }
        }
        .padding(DPSpacing.compact)
    }

    private var modalFooter: some View {
        HStack {
            Button {
                createsSchedule = true
            } label: {
                Label(CalendarLocalization.text("calendar.schedule.add"), systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(DPPrimaryButtonStyle())
        }
        .padding(DPSpacing.compact)
    }

    private func scheduleCard(_ schedule: ScheduleDTO) -> some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            HStack(alignment: .top, spacing: DPSpacing.small) {
                HStack(spacing: DPSpacing.extraSmall) {
                    scheduleTitleLine(schedule)
                    if schedule.totalDays > 1 {
                        Text("(\(schedule.daysFromStart)/\(schedule.totalDays))")
                            .font(DPTypography.caption)
                            .foregroundStyle(DPColor.accent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 0) {
                    if model.canEditSchedule(schedule) {
                        DPIconActionButton(
                            systemImage: "pencil",
                            label: CalendarLocalization.text("calendar.schedule.edit"),
                            tone: .accent
                        ) {
                            DPHapticCenter.shared.emit(.routine)
                            editorSchedule = schedule
                        }
                    }

                    if model.canEdit, !schedule.isTagged {
                        DPIconActionButton(
                            systemImage: "trash",
                            label: CalendarLocalization.text("calendar.schedule.delete"),
                            tone: .danger
                        ) {
                            withoutPresentationAnimation { destructiveAction = .delete(schedule) }
                        }
                    }

                    if canUntag(schedule) || canReport(schedule) {
                        scheduleOverflowMenu(schedule)
                    }
                }
                // Cancels the chips' own touch padding so they line up with the title.
                .padding(.top, -DPIconActionMetrics.touchPadding)
                .padding(.trailing, -DPIconActionMetrics.touchPadding)
            }

            scheduleMetadata(schedule)
            if let editor = schedule.distinctLastEditor {
                HStack(spacing: DPSpacing.small) {
                    Text(CalendarLocalization.text("calendar.schedule.lastEditor"))
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textMuted)
                    DPMemberTagChips(items: [ScheduleTagDisplayPolicy.item(for: editor)], size: .regular)
                    if let editedAt = schedule.lastEditedAt,
                       let date = NotificationPresentation.date(from: editedAt) {
                        Text(NotificationPresentation.absoluteDate(date))
                            .font(DPTypography.caption)
                            .foregroundStyle(DPColor.textMuted)
                    }
                }
            }

            if !schedule.description.isEmpty {
                Divider().overlay(DPColor.borderPrimary)
                Text(schedule.description)
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textSecondary)
                    .textSelection(.enabled)
            }

            if !schedule.attachments.isEmpty {
                Divider().overlay(DPColor.borderPrimary)
                ScheduleAttachmentGallery(
                    schedule: schedule,
                    canEdit: model.canEditSchedule(schedule)
                )
            }
        }
        .padding(DPSpacing.compact)
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(DPColor.borderPrimary, lineWidth: 1)
        }
    }

    private func scheduleTitleLine(_ schedule: ScheduleDTO) -> Text {
        var line = Text(verbatim: schedule.content)
            .font(DPFont.light(size: CalendarTypography.detailTitle, relativeTo: .body))
            .foregroundColor(DPColor.textPrimary)
        if let time = scheduleTime(schedule) {
            line = line + Text(verbatim: " \(time)")
                .font(DPFont.light(size: CalendarTypography.detailMetadata, relativeTo: .subheadline))
                .foregroundColor(DPColor.textSecondary)
        }
        return line
    }

    private func scheduleOverflowMenu(_ schedule: ScheduleDTO) -> some View {
        Menu {
            if canUntag(schedule) {
                Button {
                    withoutPresentationAnimation { destructiveAction = .untag(schedule) }
                } label: {
                    Label(CalendarLocalization.text("calendar.schedule.untag"), systemImage: "tag.slash")
                }
                .accessibilityIdentifier("calendar.schedule.untag")
            }

            if canReport(schedule) {
                Button(role: .destructive) {
                    withoutPresentationAnimation {
                        reportBlockEndsCalendarAccess = blockEndsCalendarAccess(schedule)
                        reportTarget = ReportTarget(
                            type: .schedule,
                            targetID: schedule.id.uuidString,
                            name: schedule.content,
                            scheduleVersion: schedule.version,
                            canBlockWithReport: schedule.canBlockWithReport ?? true
                        )
                    }
                } label: {
                    Label {
                        Text(CalendarLocalization.text("calendar.report.schedule"))
                    } icon: {
                        DPReportBeaconIcon()
                    }
                }
                .accessibilityIdentifier("calendar.schedule.report")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: DPIconActionMetrics.iconSize, weight: .semibold))
                .foregroundStyle(DPIconActionTone.neutral.foreground)
                .frame(
                    minWidth: DPIconActionMetrics.controlSize,
                    minHeight: DPIconActionMetrics.controlSize
                )
                .background(
                    RoundedRectangle(cornerRadius: DPRadius.standard)
                        .fill(DPIconActionTone.neutral.background)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DPRadius.standard)
                        .stroke(DPIconActionTone.neutral.border, lineWidth: DPChrome.borderWidth)
                )
                .padding(DPIconActionMetrics.touchPadding)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(CalendarLocalization.text("calendar.schedule.more"))
        .accessibilityIdentifier("calendar.schedule.menu")
    }

    // Only the tagged member can remove their tag, and only from their own calendar.
    private func canUntag(_ schedule: ScheduleDTO) -> Bool {
        schedule.isTagged && model.isMyCalendar
    }

    private func canReport(_ schedule: ScheduleDTO) -> Bool {
        schedule.canReport ?? CalendarReportPolicy.canReport(
            isSignedIn: model.me != nil,
            isMyCalendar: model.isMyCalendar,
            isTagged: schedule.isTagged,
            scheduleOwnerID: schedule.ownerMemberId ?? schedule.taggedByMember?.id ?? model.targetMemberID,
            reporterID: model.me?.id
        )
    }

    // Reporting with "also block" blocks the schedule's owner, which ends access here only when
    // that is the calendar's own member. A tagged schedule belongs to a third party.
    private func blockEndsCalendarAccess(_ schedule: ScheduleDTO) -> Bool {
        !model.isMyCalendar && !schedule.isTagged
    }

    @ViewBuilder
    private func scheduleMetadata(_ schedule: ScheduleDTO) -> some View {
        let tags = ScheduleTagDisplayPolicy.displayTags(
            for: schedule,
            calendarMemberID: model.targetMemberID
        )
        let showsVisibility = schedule.visibility != nil && model.isMyCalendar

        if !tags.isEmpty || showsVisibility {
            HStack(spacing: DPSpacing.small) {
                if !tags.isEmpty {
                    DPMemberTagChips(items: tags, size: .regular)
                }
                if let visibility = schedule.visibility, model.isMyCalendar {
                    Label(
                        CalendarLocalization.text("calendar.visibility.\(visibilityKey(visibility))"),
                        systemImage: "eye"
                    )
                    .font(DPFont.light(size: CalendarTypography.detailMetadata, relativeTo: .subheadline))
                    .foregroundStyle(DPColor.textMuted)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func dutyButton(id: DutyTypeID?, name: String, color: Color) -> some View {
        let selected = day.duty?.dutyTypeId == id
        return Button {
            Task { await model.updateDuty(day: day, dutyTypeID: id) }
        } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(color)
                    .frame(width: 12, height: 12)
                    .overlay {
                        RoundedRectangle(cornerRadius: 3).stroke(DPColor.borderSecondary)
                    }
                Text(name)
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textPrimary)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background(selected ? color.opacity(0.20) : DPColor.backgroundCard)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.compact))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.compact)
                    .stroke(selected ? DPColor.accent : DPColor.borderPrimary, lineWidth: selected ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func modeBadge(_ key: String) -> some View {
        Text(CalendarLocalization.text(key))
            .font(DPTypography.caption)
            .foregroundStyle(DPColor.accent)
            .padding(.horizontal, DPSpacing.small)
            .padding(.vertical, 3)
            .background(DPColor.accent.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.small))
    }

    private func closeEditor() {
        createsSchedule = false
        editorSchedule = nil
        isEditorWorking = false
        reportDismissability()
    }

    // Blocking removes this schedule from every board or calendar where it was tagged,
    // so the detail closes and lets the calendar refresh or leave once the cover is gone.
    private func finishReportDismissal() {
        reportTarget = nil
        reportCanDismiss = true
        guard dismissesAfterReportedBlock else { return }
        dismissesAfterReportedBlock = false
        onBlockedScheduleOwner(reportBlockEndsCalendarAccess)
        Task {
            await Task.yield()
            dismiss()
        }
    }

    private var dayModalCanRequestDismissal: Bool {
        !isEditorWorking && destructiveAction == nil && !isPerformingDestructiveAction
    }

    private func requestDismissal() {
        guard dayModalCanRequestDismissal else { return }
        if showsEditor {
            editorDismissRequest += 1
        } else {
            dismiss()
        }
    }

    private func updateEditorWorking(_ isWorking: Bool) {
        isEditorWorking = isWorking
        reportDismissability()
    }

    private func performDestructiveAction(
        _ action: CalendarScheduleDestructiveAction,
        dismissConfirmation: @escaping DPConfirmationDismiss
    ) {
        guard destructiveAction?.id == action.id,
              CalendarDestructiveActionPolicy.canBegin(isWorking: isPerformingDestructiveAction)
        else { return }
        isPerformingDestructiveAction = true
        Task {
            let succeeded: Bool
            switch action {
            case .delete(let schedule):
                succeeded = await model.deleteSchedule(schedule)
            case .untag(let schedule):
                succeeded = await model.untagSelf(schedule)
            }
            isPerformingDestructiveAction = false
            if !succeeded {
                deferredDestructiveErrorMessage = model.errorMessage
                model.errorMessage = nil
            }
            await Task.yield()
            dismissConfirmation()
        }
    }

    private func finishDestructiveConfirmationDismissal() {
        destructiveAction = nil
        guard let deferredDestructiveErrorMessage else { return }
        self.deferredDestructiveErrorMessage = nil
        Task {
            await Task.yield()
            model.errorMessage = deferredDestructiveErrorMessage
        }
    }

    private func reportDismissability() {
        onDismissabilityChange(
            CalendarModalDismissabilityPolicy.dayCanDismiss(
                isEditorWorking: isEditorWorking,
                hasDestructiveAction: destructiveAction != nil,
                isPerformingDestructiveAction: isPerformingDestructiveAction
            )
        )
    }

    private func scheduleTime(_ schedule: ScheduleDTO) -> String? {
        CalendarVisualLogic.scheduleListTimeText(
            start: schedule.startDateTime,
            end: schedule.endDateTime
        )
    }

    private func visibilityKey(_ visibility: Visibility) -> String {
        switch visibility {
        case .publicAccess: "public"
        case .friends: "friends"
        case .family: "family"
        case .privateAccess, .unknown: "private"
        }
    }

    private func calendarColor(_ hex: String?) -> Color {
        guard let hex else { return DPColor.backgroundCard }
        let value = UInt64(
            hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted),
            radix: 16
        ) ?? 0x6B7280
        return Color(
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }
}

enum CalendarDiscardConfirmation {
    static var copy: DPConfirmationCopy {
        DPConfirmationCopy(
            title: CalendarLocalization.text("calendar.discard.title"),
            message: CalendarLocalization.text("calendar.discard.message"),
            confirmTitle: CalendarLocalization.text("calendar.discard.action"),
            cancelTitle: CalendarLocalization.text("calendar.cancel"),
            isDestructive: true
        )
    }
}

nonisolated enum ScheduleEditorExit: Equatable, Sendable {
    /// `<`, the footer cancel and outside requests: back to the day's schedule list.
    case returnToList
    /// The header X: closes the whole Day detail modal.
    case closeModal
}

struct ScheduleEditorHeaderActions {
    let back: () -> Void
    let close: () -> Void
}

private struct ScheduleEditorView<Header: View>: View {
    @ObservedObject var model: CalendarViewModel
    let day: CalendarDayContent
    let existing: ScheduleDTO?
    let maximumPanelHeight: CGFloat
    let onCancel: () -> Void
    let onClose: () -> Void
    let onSaved: () -> Void
    let dismissRequest: Int
    let onWorkingChange: (Bool) -> Void
    let header: (DateOnly, ScheduleEditorHeaderActions) -> Header
    @State private var initialContent: String
    @State private var initialDescription: String
    @State private var initialVisibility: Visibility
    @State private var initialStart: Date
    @State private var initialEnd: Date
    @State private var initialTagIDs: Set<MemberID>
    @State private var initialAttachmentIDs: [AttachmentID]
    @State private var content: String
    @State private var description: String
    @State private var visibility: Visibility
    @State private var startDate: Date
    @State private var startTime: Date?
    @State private var endDate: Date
    @State private var endTime: Date?
    @State private var tagIDs: Set<MemberID>
    @State private var isSaving = false
    @State private var isDiscarding = false
    @State private var showsDiscardConfirmation = false
    @State private var discardsAfterConfirmation = false
    @State private var pendingExit: ScheduleEditorExit = .returnToList
    /// The title shows as invalid only once it has been edited or left.
    @State private var titleTouched = false
    /// A failed save is shown above the footer buttons until the next attempt or edit.
    @State private var saveError: String?
    @State private var pendingAIConsentPolicy: PolicyDTO?
    @StateObject private var attachmentModel: AttachmentPickerModel
    @StateObject private var aiConsent = AIScheduleParsingConsentStore.shared
    @FocusState private var focusedField: Field?
    @State private var isTagSearchFocused = false
    @State private var isTagSelectorExpanded = false
    @ScaledMetric(relativeTo: .subheadline) private var rowLabelWidth: CGFloat =
        CalendarVisualLogic.formLabelWidth(locale: CalendarLocalization.selectedLocale)
    /// Each label's own one-line width, keyed by its string key.
    @State private var labelWidths: [String: CGFloat] = [:]
    /// What the start and end rows need, so both put their time in the same place.
    @State private var dateAccessoryFit = DPDateFieldAccessoryFit()
    /// Follows the body text style because the pickers it has to fit do.
    @ScaledMetric(relativeTo: .body) private var dateRowHeight: CGFloat =
        CalendarVisualLogic.scheduleDateRowHeight

    private enum Field {
        case title
        case details
        case tags
    }

    /// The date row whose calendar is open. The editor holds it so an outside tap can close the
    /// calendar instead of the form, and the panel can scroll the calendar's confirm into view.
    private enum ScheduleDateField: Hashable {
        case start
        case end
    }

    @State private var expandedDateField: ScheduleDateField?

    init(
        model: CalendarViewModel,
        day: CalendarDayContent,
        existing: ScheduleDTO?,
        maximumPanelHeight: CGFloat,
        onCancel: @escaping () -> Void,
        onClose: @escaping () -> Void,
        onSaved: @escaping () -> Void,
        dismissRequest: Int = 0,
        onWorkingChange: @escaping (Bool) -> Void = { _ in },
        @ViewBuilder header: @escaping (DateOnly, ScheduleEditorHeaderActions) -> Header
    ) {
        self.model = model
        self.day = day
        self.existing = existing
        self.maximumPanelHeight = maximumPanelHeight
        self.onCancel = onCancel
        self.onClose = onClose
        self.onSaved = onSaved
        self.dismissRequest = dismissRequest
        self.onWorkingChange = onWorkingChange
        self.header = header
        let base = CalendarDateSupport.date(from: day.cell.date) ?? Date()
        let initialContent = existing?.content ?? ""
        let initialDescription = existing?.description ?? ""
        let initialVisibility = existing?.visibility ?? .family
        let initialStart = existing.flatMap { CalendarDateSupport.date(from: $0.startDateTime) } ?? base
        let initialEnd = existing.flatMap { CalendarDateSupport.date(from: $0.endDateTime) } ?? base
        let initialTagIDs = Set(existing?.tags.compactMap(\.id) ?? [])
        let initialAttachmentIDs = existing?.attachments.map(\.id) ?? []
        _initialContent = State(initialValue: initialContent)
        _initialDescription = State(initialValue: initialDescription)
        _initialVisibility = State(initialValue: initialVisibility)
        _initialStart = State(initialValue: initialStart)
        _initialEnd = State(initialValue: initialEnd)
        _initialTagIDs = State(initialValue: initialTagIDs)
        _initialAttachmentIDs = State(initialValue: initialAttachmentIDs)
        _content = State(initialValue: initialContent)
        _description = State(initialValue: initialDescription)
        _visibility = State(initialValue: initialVisibility)
        _startDate = State(initialValue: initialStart)
        _startTime = State(initialValue: ScheduleEditorTimePolicy.time(
            of: initialStart,
            calendar: CalendarDateSupport.calendar
        ))
        _endDate = State(initialValue: initialEnd)
        _endTime = State(initialValue: ScheduleEditorTimePolicy.endTime(
            of: initialEnd,
            start: initialStart,
            calendar: CalendarDateSupport.calendar
        ))
        _tagIDs = State(initialValue: initialTagIDs)
        _attachmentModel = StateObject(wrappedValue: AttachmentPickerModel(
            contextType: .schedule,
            targetContextId: existing?.id.uuidString,
            existingAttachments: existing?.attachments ?? []
        ))
    }

    private var start: Date {
        ScheduleEditorTimePolicy.combine(
            date: startDate,
            time: startTime,
            calendar: CalendarDateSupport.calendar
        )
    }

    private var end: Date {
        ScheduleEditorTimePolicy.effectiveEnd(
            start: start,
            endDate: endDate,
            endTime: endTime,
            calendar: CalendarDateSupport.calendar
        )
    }

    /// An open date calendar comes first because its own confirm lands below the modal's footer.
    /// The tag search is separate because `DPFriendTagSelector` keeps its own focus. Expanding tags
    /// targets the selector's summary, so the zero-selection state shows before the first pick.
    private var scrollTarget: AnyHashable? {
        if let expandedDateField { return AnyHashable(expandedDateField) }
        if let focusedField { return AnyHashable(focusedField) }
        if isTagSearchFocused { return AnyHashable(Field.tags) }
        return isTagSelectorExpanded
            ? AnyHashable(DPFriendTagSelectorScrollAnchor.selectionSummary)
            : nil
    }

    var body: some View {
        DPModalPanel(
            maximumPanelHeight: maximumPanelHeight,
            scrollTarget: scrollTarget
        ) {
            header(startDay, ScheduleEditorHeaderActions(
                back: { requestDismissal(.returnToList) },
                close: { requestDismissal(.closeModal) }
            ))
        } content: {
            editorForm
        } footer: {
            editorActions
        }
        .onAppear { onWorkingChange(interactionsDisabled) }
        .onChange(of: interactionsDisabled) { _, isWorking in
            onWorkingChange(isWorking)
        }
        .onChange(of: dismissRequest) { _, _ in handleOutsideDismissRequest() }
        .onDisappear { onWorkingChange(false) }
        .dpConfirmation(
            isPresented: $showsDiscardConfirmation,
            copy: CalendarDiscardConfirmation.copy,
            finishDismissal: {
                showsDiscardConfirmation = false
                // Exit only once the panel has left: closing the whole Day detail
                // while its confirmation is still up would race the two covers.
                guard discardsAfterConfirmation else { return }
                discardsAfterConfirmation = false
                discardAndExit(pendingExit)
            },
            confirm: { dismissConfirmation in
                discardsAfterConfirmation = true
                dismissConfirmation()
            }
        )
        .alert(
            CalendarLocalization.text("calendar.aiConsent.prompt.title"),
            isPresented: Binding(
                get: { pendingAIConsentPolicy != nil },
                set: { if !$0 { pendingAIConsentPolicy = nil } }
            )
        ) {
            Button(CalendarLocalization.text("calendar.aiConsent.prompt.agree")) {
                guard let memberID = model.me?.id,
                      let version = pendingAIConsentPolicy?.version
                else {
                    pendingAIConsentPolicy = nil
                    saveWithoutConsentRequest()
                    return
                }
                pendingAIConsentPolicy = nil
                isSaving = true
                Task {
                    let granted = await aiConsent.grant(
                        for: memberID,
                        policyVersion: version,
                        emitsHaptic: false
                    )
                    await performSave(aiTimeParsingRequested: granted)
                }
            }
            Button(CalendarLocalization.text("calendar.aiConsent.prompt.decline"), role: .destructive) {
                let memberID = model.me?.id
                pendingAIConsentPolicy = nil
                isSaving = true
                Task {
                    if let memberID {
                        _ = await aiConsent.revoke(for: memberID, emitsHaptic: false)
                    }
                    await performSave(aiTimeParsingRequested: false)
                }
            }
            Button(CalendarLocalization.text("calendar.cancel"), role: .cancel) {}
        } message: {
            Text(CalendarLocalization.text("calendar.aiConsent.prompt.message"))
        }
    }

    private var editorForm: some View {
        VStack(spacing: DPSpacing.small) {
            if let existing, existing.isTagged {
                Text(existing.owner)
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            formRow("calendar.schedule.content") {
                ZStack(alignment: .trailing) {
                    TextField(CalendarLocalization.text("calendar.schedule.content.placeholder"), text: $content)
                        .textInputAutocapitalization(.sentences)
                        .font(DPFont.light(size: 15, relativeTo: .body))
                        .focused($focusedField, equals: .title)
                        .padding(.trailing, 54)
                        .dpInputChrome(
                            isInvalid: titleTouched
                                && (content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || content.count > 50)
                        )
                    Text("\(content.count)/50")
                        .font(DPTypography.caption)
                        .foregroundStyle(content.count > 50 ? DPColor.danger : DPColor.textMuted)
                        .padding(.trailing, DPSpacing.small)
                }
            }
            .id(Field.title)

            scheduleDateSection

            formRow("calendar.schedule.description", alignment: .top) {
                VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                    TextField(
                        CalendarLocalization.text("calendar.schedule.description.placeholder"),
                        text: $description,
                        axis: .vertical
                    )
                    .font(DPFont.light(size: 15, relativeTo: .body))
                    .focused($focusedField, equals: .details)
                    .lineLimit(2...4)
                    .dpInputChrome(isInvalid: isDescriptionTooLong)
                    if isDescriptionTooLong {
                        DPInlineErrorMessage(ScheduleDescriptionPolicy.lengthErrorMessage())
                    }
                }
            }
            .id(Field.details)

            formRow("calendar.schedule.visibility", alignment: .top) {
                HStack(spacing: DPSpacing.extraSmall) {
                    visibilityButton(.publicAccess, icon: "globe")
                    visibilityButton(.friends, icon: "person.2")
                    visibilityButton(.family, icon: "heart")
                    visibilityButton(.privateAccess, icon: "lock")
                }
            }

            formRow("calendar.schedule.attachments", alignment: .top) {
                AttachmentPicker(model: attachmentModel, compactWhenEmpty: existing == nil && maximumPanelHeight <= 720)
            }

            if ScheduleFriendTagSelectorPolicy.shouldShow(
                isMyCalendar: model.isMyCalendar && existing?.isTagged != true,
                currentFriendCount: model.friends.count,
                selectedIDs: tagIDs,
                preservedValidIDCount: existing?.tags.compactMap(\.id).count ?? 0
            ) {
                formRow("calendar.schedule.tags", alignment: .top) {
                    DPFriendTagSelector(
                        items: model.friends.map(DPFriendTagAdapter.item),
                        preservedItems: (existing?.tags ?? []).compactMap(DPFriendTagAdapter.item),
                        selection: $tagIDs,
                        disabled: interactionsDisabled,
                        isSearchFocused: $isTagSearchFocused,
                        onExpand: {
                            expandedDateField = nil
                            focusedField = nil
                            isTagSelectorExpanded = true
                        }
                    )
                }
                .id(Field.tags)
            }
        }
        .padding(DPSpacing.compact)
        .onChange(of: content) { _, _ in
            titleTouched = true
            saveError = nil
        }
        .onChange(of: focusedField) { previous, _ in
            if previous == .title { titleTouched = true }
        }
        .onChange(of: description) { _, _ in saveError = nil }
        .onChange(of: visibility) { _, _ in saveError = nil }
        .onChange(of: start) { _, _ in saveError = nil }
        .onChange(of: end) { _, _ in saveError = nil }
        .onChange(of: tagIDs) { _, _ in saveError = nil }
    }

    private var editorActions: some View {
        VStack(spacing: DPSpacing.small) {
            if let saveError {
                DPInlineErrorMessage(saveError)
            }
            HStack(spacing: DPSpacing.small) {
                Button {
                    requestDismissal(.returnToList)
                } label: {
                    Text(CalendarLocalization.text("calendar.cancel"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(interactionsDisabled)

                Button {
                    save()
                } label: {
                    Text(CalendarLocalization.text("calendar.save"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(saveDisabled)
            }
        }
        .padding(DPSpacing.compact)
    }

    /// The day calendar bleeds back across the label column: in the width the label leaves, its
    /// seven columns would be only 29 points wide in English.
    private var scheduleDateSection: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            formRow("calendar.schedule.start", alignment: .top) {
                startDateControl
            }
            .id(ScheduleDateField.start)
            formRow("calendar.schedule.end", alignment: .top) {
                endDateControl
            }
            .id(ScheduleDateField.end)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onPreferenceChange(DPDateFieldAccessoryFitKey.self) { dateAccessoryFit = $0 }
        // The open calendar needs the height the keyboard is holding.
        .onChange(of: expandedDateField) { _, field in
            if field != nil { focusedField = nil }
        }
        // The end date is watched too: the bound on the end time only works while its clock stays
        // anchored to the day it is shown on.
        .onChange(of: startDate) { _, _ in alignEndWithStart() }
        .onChange(of: startTime) { _, _ in alignEndWithStart() }
        .onChange(of: endDate) { _, _ in alignEndWithStart() }
    }

    private var startDay: DateOnly {
        ScheduleEditorTimePolicy.day(of: startDate)
    }

    private func alignEndWithStart() {
        let aligned = ScheduleEditorTimePolicy.endFollowingStart(
            start: start,
            endDate: endDate,
            endTime: endTime,
            calendar: CalendarDateSupport.calendar
        )
        if aligned.date != endDate { endDate = aligned.date }
        if aligned.time != endTime { endTime = aligned.time }
    }

    /// A new schedule belongs to the day that opened the editor, so its start date is read-only.
    /// The start stays single-select: only the end is picked as a range, as on the web.
    private var startDateControl: some View {
        dateControl(
            $startDate,
            fieldKey: "calendar.schedule.start",
            field: .start,
            isReadOnly: existing == nil
        ) {
            timeControl(
                time: $startTime,
                fieldKey: "calendar.schedule.start",
                canAdd: true,
                add: {
                    startTime = ScheduleEditorTimePolicy.defaultStartTime(
                        on: startDate,
                        now: Date(),
                        calendar: CalendarDateSupport.calendar
                    )
                },
                remove: {
                    startTime = nil
                    // An end time cannot exist without a start time.
                    endTime = nil
                }
            )
        }
    }

    private var endDateControl: some View {
        dateControl(
            $endDate,
            fieldKey: "calendar.schedule.end",
            field: .end,
            mode: .range(anchor: startDay),
            minimum: startDay
        ) {
            timeControl(
                time: $endTime,
                fieldKey: "calendar.schedule.end",
                canAdd: startTime != nil,
                notEarlierThan: start,
                add: {
                    let defaultEnd = ScheduleEditorTimePolicy.defaultEnd(
                        start: start,
                        endDate: endDate,
                        calendar: CalendarDateSupport.calendar
                    )
                    // The default can roll the end onto the next day, so it sets the date too.
                    endDate = defaultEnd
                    endTime = ScheduleEditorTimePolicy.time(
                        of: defaultEnd,
                        calendar: CalendarDateSupport.calendar
                    )
                },
                remove: { endTime = nil }
            )
        }
    }

    /// No fixed height wraps the field: it grows past its row height when its calendar opens.
    private func dateControl<Accessory: View>(
        _ selection: Binding<Date>,
        fieldKey: String,
        field: ScheduleDateField,
        mode: DPDateFieldMode = .single,
        minimum: DateOnly? = nil,
        isReadOnly: Bool = false,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        DPDateField(
            value: dayBinding(selection),
            fieldName: CalendarLocalization.text(fieldKey),
            rowHeight: dateRowHeight,
            mode: mode,
            minimum: minimum,
            isReadOnly: isReadOnly,
            locale: CalendarLocalization.selectedLocale,
            calendarLeadingBleed: CalendarVisualLogic.formRowContentInset(labelWidth: labelColumnWidth),
            expansion: expansion(of: field),
            accessoryLayout: dateAccessoryFit.layout(spacing: DPSpacing.small),
            accessory: accessory
        )
    }

    /// Writing `false` closes only this field's own calendar, never one that has since taken over.
    private func expansion(of field: ScheduleDateField) -> Binding<Bool> {
        Binding(
            get: { expandedDateField == field },
            set: { isExpanded in
                if isExpanded {
                    expandedDateField = field
                } else if expandedDateField == field {
                    expandedDateField = nil
                }
            }
        )
    }

    private func dayBinding(_ selection: Binding<Date>) -> Binding<DateOnly> {
        Binding(
            get: { ScheduleEditorTimePolicy.day(of: selection.wrappedValue) },
            set: {
                selection.wrappedValue = ScheduleEditorTimePolicy.date(
                    selection.wrappedValue,
                    movedTo: $0,
                    calendar: CalendarDateSupport.calendar
                )
            }
        )
    }

    /// Until a start time exists the end offers no button, because its time depends on the start.
    /// The cell is then no view at all, so a stacked row leaves no band under its date.
    @ViewBuilder
    private func timeControl(
        time: Binding<Date?>,
        fieldKey: String,
        canAdd: Bool,
        notEarlierThan lowerBound: Date? = nil,
        add: @escaping () -> Void,
        remove: @escaping () -> Void
    ) -> some View {
        // The add button is shorter than the picker, so without one fixed height the fields below
        // would move when a time is added. A minimum height would not do: the picker grows into it.
        if time.wrappedValue != nil {
            HStack(spacing: DPSpacing.extraSmall) {
                // The bound is an instant, so it narrows the wheel only while the end is on the
                // start's day. That relies on the end's clock being anchored to the end's own date.
                DatePicker(
                    CalendarLocalization.text(fieldKey),
                    selection: Binding(
                        get: { time.wrappedValue ?? startDate },
                        set: { time.wrappedValue = $0 }
                    ),
                    in: (lowerBound ?? .distantPast)...,
                    displayedComponents: .hourAndMinute
                )
                .labelsHidden()
                .datePickerStyle(.compact)
                .environment(\.locale, CalendarLocalization.selectedLocale)

                Button {
                    remove()
                    DPHapticCenter.shared.emit(.selection)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(DPColor.textMuted)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(CalendarLocalization.text("calendar.schedule.time.remove"))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: dateRowHeight, alignment: .leading)
        } else if canAdd {
            Button {
                add()
                DPHapticCenter.shared.emit(.selection)
            } label: {
                Label(
                    CalendarLocalization.text("calendar.schedule.time.add"),
                    systemImage: "clock"
                )
                .font(DPFont.light(size: 13, relativeTo: .subheadline))
                .foregroundStyle(DPColor.accent)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, DPSpacing.small)
                .padding(.vertical, 7)
                .background(DPColor.accentSoft)
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.compact))
            }
            .buttonStyle(.plain)
            .frame(height: dateRowHeight, alignment: .leading)
        }
    }

    private var labelColumnWidth: CGFloat {
        CalendarVisualLogic.formLabelColumnWidth(minimum: rowLabelWidth, labelWidths: labelWidths.values)
    }

    private func rowLabel(_ key: String, topPadding: CGFloat = 0) -> some View {
        Text(CalendarLocalization.text(key))
            .font(DPFont.light(size: 13, relativeTo: .subheadline))
            .foregroundStyle(DPColor.textSecondary)
            .lineLimit(1)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidths[key] = $0 }
            .frame(width: labelColumnWidth, alignment: .leading)
            .padding(.top, topPadding)
    }

    private func formRow<Content: View>(
        _ key: String,
        alignment: VerticalAlignment = .center,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: alignment, spacing: DPSpacing.small) {
            rowLabel(key, topPadding: alignment == .top ? 10 : 0)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func visibilityButton(_ option: Visibility, icon: String) -> some View {
        let selected = visibility == option
        return Button {
            guard visibility != option else { return }
            visibility = option
            DPHapticCenter.shared.emit(.selection)
        } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DPColor.accent)
                            .offset(x: 9, y: -8)
                    }
                }
                    .font(.system(size: 15, weight: .semibold))
                Text(CalendarLocalization.text("calendar.visibility.\(visibilityKey(option))"))
                    .font(DPFont.light(size: 11, relativeTo: .caption))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? DPColor.accent : DPColor.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(selected ? DPColor.accentSoft : DPColor.backgroundCard)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(selected ? DPColor.accent : DPColor.borderPrimary, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
    }

    private func handleOutsideDismissRequest() {
        switch ScheduleEditorDismissalPolicy.outsideRequest(
            hasOpenDateCalendar: expandedDateField != nil
        ) {
        case .closeDateCalendar:
            expandedDateField = nil
        case .requestEditorDismissal:
            requestDismissal(.returnToList)
        }
    }

    private func requestDismissal(_ exit: ScheduleEditorExit) {
        guard !interactionsDisabled else { return }
        if isDirty {
            pendingExit = exit
            withoutPresentationAnimation { showsDiscardConfirmation = true }
        } else {
            discardAndExit(exit)
        }
    }

    private func discardAndExit(_ exit: ScheduleEditorExit) {
        guard !interactionsDisabled else { return }
        isDiscarding = true
        Task {
            let discarded = await attachmentModel.discard()
            isDiscarding = false
            if discarded {
                await Task.yield()
                switch exit {
                case .returnToList: onCancel()
                case .closeModal: onClose()
                }
            }
        }
    }

    private var isDirty: Bool {
        ScheduleEditorDismissalPolicy.isDirty(
            initialContent: initialContent,
            content: content,
            initialDescription: initialDescription,
            description: description,
            initialVisibility: initialVisibility,
            visibility: visibility,
            initialStart: initialStart,
            start: start,
            initialEnd: initialEnd,
            end: end,
            initialTagIDs: initialTagIDs,
            tagIDs: tagIDs,
            initialAttachmentIDs: initialAttachmentIDs,
            attachmentIDs: attachmentModel.attachments.map(\.id),
            hasAttachmentSession: attachmentModel.attachmentSessionId != nil
        )
    }

    private func save() {
        isSaving = true
        saveError = nil
        Task {
            guard model.isMyCalendar && existing?.isTagged != true else {
                await performSave(aiTimeParsingRequested: true)
                return
            }
            guard let memberID = model.me?.id else {
                await performSave(aiTimeParsingRequested: false)
                return
            }
            let decision = await aiConsent.saveDecision(
                for: memberID,
                start: start,
                end: end
            )
            switch decision {
            case .save(let aiTimeParsingRequested):
                await performSave(aiTimeParsingRequested: aiTimeParsingRequested)
            case .requestConsent(let policy):
                isSaving = false
                pendingAIConsentPolicy = policy
            }
        }
    }

    private func saveWithoutConsentRequest() {
        isSaving = true
        saveError = nil
        Task { await performSave(aiTimeParsingRequested: false) }
    }

    private func performSave(aiTimeParsingRequested: Bool) async {
        guard let attachments = await attachmentModel.resultForSave() else {
            isSaving = false
            return
        }
        let saved = await model.saveSchedule(
            existing: existing,
            content: content,
            description: description,
            visibility: visibility,
            start: start,
            end: end,
            tagFriendIDs: DPFriendTagSelectionLogic.sortedIDs(tagIDs),
            attachmentSessionID: attachments.attachmentSessionId,
            orderedAttachmentIDs: attachments.orderedAttachmentIds,
            aiTimeParsingRequested: aiTimeParsingRequested
        )
        isSaving = false
        if saved {
            onSaved()
        } else if let message = model.errorMessage {
            // Shown inline so the input stays in place; the model already emitted the haptic.
            saveError = message
            model.errorMessage = nil
        }
    }

    private var saveDisabled: Bool {
        interactionsDisabled
            || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || content.count > 50
            || isDescriptionTooLong
            || end < start
    }

    private var isDescriptionTooLong: Bool {
        !ScheduleDescriptionPolicy.isWithinLimit(description)
    }

    private var interactionsDisabled: Bool {
        ScheduleEditorInteractionPolicy.interactionsDisabled(
            isSaving: isSaving,
            isUploading: attachmentModel.isBusy,
            isDiscarding: isDiscarding
        )
    }

    private func visibilityKey(_ value: Visibility) -> String {
        switch value {
        case .publicAccess: "public"
        case .friends: "friends"
        case .family: "family"
        case .privateAccess, .unknown: "private"
        }
    }
}

nonisolated enum DPFriendTagAdapter {
    static func item(_ friend: FriendDTO) -> DPFriendTagItem {
        DPFriendTagItem(
            id: friend.id,
            name: friend.name,
            team: friend.team,
            hasProfilePhoto: friend.hasProfilePhoto,
            profilePhotoVersion: friend.profilePhotoVersion,
            isFamily: friend.isFamily,
            displayOrder: friend.displayOrder
        )
    }

    static func item(_ member: MemberDTO) -> DPFriendTagItem? {
        guard let id = member.id else { return nil }
        return DPFriendTagItem(
            id: id,
            name: member.name,
            team: member.team,
            hasProfilePhoto: member.hasProfilePhoto,
            profilePhotoVersion: member.profilePhotoVersion
        )
    }

    static func item(_ member: MemberPreviewDTO) -> DPFriendTagItem? {
        guard let id = member.id else { return nil }
        return DPFriendTagItem(
            id: id,
            name: member.name,
            team: member.team,
            hasProfilePhoto: member.hasProfilePhoto,
            profilePhotoVersion: member.profilePhotoVersion
        )
    }
}

nonisolated enum ScheduleFriendTagSelectorPolicy {
    static func shouldShow(
        isMyCalendar: Bool,
        currentFriendCount: Int,
        selectedIDs: Set<MemberID>,
        preservedValidIDCount: Int
    ) -> Bool {
        isMyCalendar
            && (currentFriendCount > 0 || !selectedIDs.isEmpty || preservedValidIDCount > 0)
    }
}

/// The schedule model has no "has a time" flag: midnight means no time. The editor therefore
/// keeps each date and its optional time apart and combines them only to save or compare.
nonisolated enum ScheduleEditorTimePolicy {
    /// `nil` when the stored value means "no time".
    static func time(of date: Date, calendar: Foundation.Calendar) -> Date? {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        let isMidnight = (parts.hour ?? 0) == 0
            && (parts.minute ?? 0) == 0
            && (parts.second ?? 0) == 0
        return isMidnight ? nil : date
    }

    static func combine(date: Date, time: Date?, calendar: Foundation.Calendar) -> Date {
        var parts = calendar.dateComponents([.year, .month, .day], from: date)
        let timeParts = time.map { calendar.dateComponents([.hour, .minute, .second], from: $0) }
        parts.hour = timeParts?.hour ?? 0
        parts.minute = timeParts?.minute ?? 0
        parts.second = timeParts?.second ?? 0
        return calendar.date(from: parts) ?? date
    }

    /// Read in the app calendar's own time zone, so a late-evening start stays on its day.
    static func day(of date: Date) -> DateOnly {
        DatePickerGridLogic.day(from: date)
    }

    /// Keeps the clock of `date`; a `day` that names no real day leaves the instant alone.
    static func date(_ date: Date, movedTo day: DateOnly, calendar: Foundation.Calendar) -> Date {
        guard DatePickerGridLogic.isValidDay(day),
              let target = CalendarDateSupport.date(from: day)
        else { return date }
        return combine(date: target, time: date, calendar: calendar)
    }

    /// The model rejects an end before the start, so an end equal to it means "no end time".
    static func endTime(of end: Date, start: Date, calendar: Foundation.Calendar) -> Date? {
        end == start ? nil : time(of: end, calendar: calendar)
    }

    /// Without an end time the end means that whole day, but the model rejects an end before the
    /// start, so a same-day end collapses onto the start.
    static func effectiveEnd(
        start: Date,
        endDate: Date,
        endTime: Date?,
        calendar: Foundation.Calendar
    ) -> Date {
        let composed = combine(date: endDate, time: endTime, calendar: calendar)
        guard endTime == nil, calendar.isDate(endDate, inSameDayAs: start) else { return composed }
        return start
    }

    /// The next full hour, or 9:00 when that would be midnight, which reads back as no time.
    static func defaultStartTime(on date: Date, now: Date, calendar: Foundation.Calendar) -> Date {
        let nextHour = calendar.component(.hour, from: now) + 1
        var parts = calendar.dateComponents([.year, .month, .day], from: date)
        parts.hour = nextHour > 23 ? 9 : nextHour
        parts.minute = 0
        parts.second = 0
        return calendar.date(from: parts) ?? date
    }

    /// An hour after the start, but never midnight (reads back as no time) or the start itself
    /// (reads back as no end time): a late start gets the end date's last minute or the next day.
    static func defaultEnd(start: Date, endDate: Date, calendar: Foundation.Calendar) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: start)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        if hour + 1 <= 23 {
            return at(hour: hour + 1, minute: minute, on: endDate, calendar: calendar)
        }
        let lastMinute = at(hour: 23, minute: 59, on: endDate, calendar: calendar)
        if lastMinute > start { return lastMinute }
        let nextDay = calendar.date(byAdding: .day, value: 1, to: endDate) ?? endDate
        return at(hour: 0, minute: minute, on: nextDay, calendar: calendar)
    }

    /// The start of the start's day, so the start's own date stays selectable whatever its time.
    static func endDateLowerBound(start: Date, calendar: Foundation.Calendar) -> Date {
        calendar.startOfDay(for: start)
    }

    /// Edit mode can move the start past the end, so the end follows it; an end time that no
    /// longer falls after the start gets the default again. An end without a time needs no
    /// change because `effectiveEnd` already folds a same-day one onto the start.
    static func endFollowingStart(
        start: Date,
        endDate: Date,
        endTime: Date?,
        calendar: Foundation.Calendar
    ) -> (date: Date, time: Date?) {
        let floor = endDateLowerBound(start: start, calendar: calendar)
        let date = calendar.startOfDay(for: endDate) < floor ? floor : endDate
        guard let endTime else { return (date, nil) }
        // Kept on the end's own day, which the bound on the end time control relies on.
        let anchored = combine(date: date, time: endTime, calendar: calendar)
        if anchored > start { return (date, anchored) }
        let proposed = defaultEnd(start: start, endDate: date, calendar: calendar)
        return (proposed, time(of: proposed, calendar: calendar))
    }

    private static func at(
        hour: Int,
        minute: Int,
        on date: Date,
        calendar: Foundation.Calendar
    ) -> Date {
        var parts = calendar.dateComponents([.year, .month, .day], from: date)
        parts.hour = hour
        parts.minute = minute
        parts.second = 0
        return calendar.date(from: parts) ?? date
    }
}

nonisolated enum ScheduleEditorInteractionPolicy {
    static func interactionsDisabled(
        isSaving: Bool,
        isUploading: Bool,
        isDiscarding: Bool = false
    ) -> Bool {
        isSaving || isUploading || isDiscarding
    }
}

/// What an outside request (a backdrop tap or a VoiceOver escape) closes.
nonisolated enum ScheduleEditorOutsideRequestAction: Equatable, Sendable {
    case closeDateCalendar
    case requestEditorDismissal
}

nonisolated enum ScheduleEditorDismissalPolicy {
    /// Closes the innermost open thing. The date calendar expands inside the editor without a
    /// backdrop of its own, so a tap beside it would otherwise close the whole form. The close
    /// button does not come through here: pressing it always means leaving.
    static func outsideRequest(hasOpenDateCalendar: Bool) -> ScheduleEditorOutsideRequestAction {
        hasOpenDateCalendar ? .closeDateCalendar : .requestEditorDismissal
    }

    static func isDirty(
        initialContent: String,
        content: String,
        initialDescription: String,
        description: String,
        initialVisibility: Visibility,
        visibility: Visibility,
        initialStart: Date,
        start: Date,
        initialEnd: Date,
        end: Date,
        initialTagIDs: Set<MemberID>,
        tagIDs: Set<MemberID>,
        initialAttachmentIDs: [AttachmentID],
        attachmentIDs: [AttachmentID],
        hasAttachmentSession: Bool
    ) -> Bool {
        initialContent != content
            || initialDescription != description
            || initialVisibility != visibility
            || initialStart != start
            || initialEnd != end
            || initialTagIDs != tagIDs
            || initialAttachmentIDs != attachmentIDs
            || hasAttachmentSession
    }
}

private struct ScheduleAttachmentGallery: View {
    let schedule: ScheduleDTO
    let canEdit: Bool
    @StateObject private var gallery: AttachmentGalleryModel

    init(schedule: ScheduleDTO, canEdit: Bool) {
        self.schedule = schedule
        self.canEdit = canEdit
        _gallery = StateObject(wrappedValue: AttachmentGalleryModel(
            contextType: .schedule,
            contextId: schedule.id.uuidString,
            attachments: schedule.attachments
        ))
    }

    var body: some View {
        AttachmentGallery(model: gallery, canEdit: canEdit)
            .onChange(of: schedule.attachments) { _, attachments in
                gallery.apply(attachments)
            }
    }
}

private struct ScheduleSearchView: View {
    @ObservedObject var model: CalendarViewModel
    let maximumHeight: CGFloat
    let onDismissabilityChange: (Bool) -> Void
    let dismiss: () -> Void
    @State private var isSelectingResult = false
    @FocusState private var isQueryFocused: Bool

    private var trimmedQuery: String {
        model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var maximumPanelHeight: CGFloat {
        min(maximumHeight, CalendarCompactModalLayout.maximumReferenceHeight) * 0.85
    }

    var body: some View {
        DPModalPanel(maximumPanelHeight: maximumPanelHeight) {
            header
        } content: {
            results
        }
        .onAppear { reportDismissability() }
        .onChange(of: model.isSearching) { _, _ in reportDismissability() }
        .onChange(of: isSelectingResult) { _, _ in reportDismissability() }
        .onDisappear { onDismissabilityChange(true) }
    }

    private var header: some View {
        VStack(spacing: 0) {
            DPModalHeader(isCloseDisabled: isWorking, onClose: guardedDismiss) {
                Label(CalendarLocalization.text("calendar.search"), systemImage: "magnifyingglass")
            }

            Divider().overlay(DPColor.borderPrimary)

            HStack(spacing: DPSpacing.small) {
                TextField(CalendarLocalization.text("calendar.search.placeholder"), text: $model.searchQuery)
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textPrimary)
                    .submitLabel(.search)
                    .focused($isQueryFocused)
                    .onSubmit(performSearch)
                    .padding(.horizontal, DPSpacing.compact)
                    .frame(minHeight: DPSize.minimumTouchTarget)
                    .background(DPColor.backgroundInput)
                    .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                    .overlay(RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderInput))

                Button(action: performSearch) {
                    Group {
                        if model.isSearching {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "magnifyingglass")
                        }
                    }
                    .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(trimmedQuery.isEmpty || model.isSearching)
                .accessibilityLabel(CalendarLocalization.text("calendar.search.short"))
            }
            .padding(.horizontal, DPSpacing.medium)
            .padding(.top, DPSpacing.medium)
            .padding(.bottom, DPSpacing.small)

            if let searchedQuery = model.searchedQuery {
                HStack {
                    Text(CalendarLocalization.format("calendar.search.summary", searchedQuery, model.searchResults.count))
                    Spacer(minLength: 0)
                }
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textMuted)
                .padding(.horizontal, DPSpacing.medium)
                .padding(.bottom, DPSpacing.small)
            }
        }
    }

    private var results: some View {
        LazyVStack(spacing: DPSpacing.small) {
            if model.searchResults.isEmpty {
                Text(CalendarLocalization.text(model.searchedQuery == nil ? "calendar.search.hint" : "calendar.search.empty"))
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textMuted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 68)
            } else {
                ForEach(Array(model.searchResults.enumerated()), id: \.offset) { _, item in
                    Button {
                        Task {
                            guard !isWorking else { return }
                            isSelectingResult = true
                            await model.showSearchResult(item)
                            dismiss()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                            Text(item.content)
                                .font(DPTypography.label)
                                .foregroundStyle(DPColor.textPrimary)
                            Label(
                                CalendarVisualLogic.searchResultDateText(item.startDateTime),
                                systemImage: "calendar"
                            )
                            Text(item.author)
                        }
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textMuted)
                        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                        .padding(.horizontal, DPSpacing.compact)
                        .background(DPColor.backgroundCard)
                        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                        .overlay(RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderPrimary))
                    }
                    .buttonStyle(.plain)
                }
            }

            if model.canLoadMoreSearchResults {
                Button {
                    Task { await model.loadMoreSearchResults() }
                } label: {
                    HStack(spacing: DPSpacing.extraSmall) {
                        if model.isSearching { ProgressView().controlSize(.small) }
                        Text(CalendarLocalization.text("calendar.search.more"))
                    }
                    .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(model.isSearching)
            }
        }
        .padding(DPSpacing.medium)
    }

    private func performSearch() {
        isQueryFocused = false
        guard !trimmedQuery.isEmpty, !model.isSearching else { return }
        Task { await model.search() }
    }

    private func guardedDismiss() {
        guard !isWorking else { return }
        dismiss()
    }

    private var isWorking: Bool { model.isSearching || isSelectingResult }

    private func reportDismissability() {
        onDismissabilityChange(!isWorking)
    }
}

enum CalendarDDayDetailPolicy {
    static func canManage(isMyCalendar: Bool) -> Bool { isMyCalendar }
}

private struct DDayModalView: View {
    private enum Route: Equatable {
        case detail
        case edit
    }

    @ObservedObject var model: CalendarViewModel
    let selection: DDayModalSelection
    let maximumHeight: CGFloat
    let onDismissabilityChange: (Bool) -> Void
    let dismissRequest: Int
    let dismiss: () -> Void
    let onDeleteSuccess: () -> Void
    @State private var route: Route
    @State private var isConfirmingDelete = false
    @State private var isDeleting = false
    @State private var deleteSucceeded = false
    /// Shown once the confirmation has left; no alert can be presented while it covers this modal.
    @State private var deferredDeleteErrorMessage: String?
    @State private var isChildWorking = false

    init(
        model: CalendarViewModel,
        selection: DDayModalSelection,
        maximumHeight: CGFloat,
        onDismissabilityChange: @escaping (Bool) -> Void,
        dismissRequest: Int,
        dismiss: @escaping () -> Void,
        onDeleteSuccess: @escaping () -> Void
    ) {
        self.model = model
        self.selection = selection
        self.maximumHeight = maximumHeight
        self.onDismissabilityChange = onDismissabilityChange
        self.dismissRequest = dismissRequest
        self.dismiss = dismiss
        self.onDeleteSuccess = onDeleteSuccess
        _route = State(initialValue: selection == .create ? .edit : .detail)
    }

    @ViewBuilder
    var body: some View {
        Group {
            switch selection {
            case .create:
                DDayEditorView(
                    model: model,
                    existing: nil,
                    maximumHeight: maximumHeight,
                    dismiss: dismiss,
                    dismissRequest: dismissRequest,
                    onWorkingChange: updateChildWorking
                )
            case .detail(let item):
                switch route {
                case .detail:
                    DDayDetailModal(
                        item: item,
                        isPinned: model.pinnedDDayID == item.id,
                        canManage: CalendarDDayDetailPolicy.canManage(isMyCalendar: model.isMyCalendar),
                        maximumHeight: maximumHeight,
                        dismiss: dismiss,
                        edit: { route = .edit },
                        delete: requestDelete,
                        togglePin: { model.togglePinnedDDay(item) }
                    )
                case .edit:
                    DDayEditorView(
                        model: model,
                        existing: item,
                        maximumHeight: maximumHeight,
                        dismiss: dismiss,
                        onCancel: { route = .detail },
                        dismissRequest: dismissRequest,
                        onWorkingChange: updateChildWorking
                    )
                }
            }
        }
        .onAppear(perform: reportDismissability)
        .onChange(of: route) { _, _ in reportDismissability() }
        .onChange(of: isConfirmingDelete) { _, _ in reportDismissability() }
        .onChange(of: isDeleting) { _, _ in reportDismissability() }
        .onChange(of: dismissRequest) { _, _ in
            if selection != .create, route == .detail, !isConfirmingDelete, !isDeleting, !isChildWorking {
                dismiss()
            }
        }
        .onDisappear {
            // The confirmation cover can hide this view; the D-Day modal stays guarded.
            guard !isConfirmingDelete else { return }
            onDismissabilityChange(true)
        }
        .dpConfirmation(
            isPresented: $isConfirmingDelete,
            copy: DPConfirmationCopy(
                title: CalendarLocalization.text("calendar.dday.delete.confirm.title"),
                message: CalendarLocalization.format(
                    "calendar.dday.delete.confirm.message",
                    deletionTarget?.title ?? ""
                ),
                confirmTitle: CalendarLocalization.text("calendar.delete"),
                cancelTitle: CalendarLocalization.text("calendar.cancel"),
                isDestructive: true
            ),
            isWorking: isDeleting,
            canDismiss: !isDeleting,
            finishDismissal: { finishDeleteConfirmationDismissal() },
            confirm: { dismissConfirmation in
                performDelete(dismissConfirmation: dismissConfirmation)
            }
        )
        .alert(
            CalendarLocalization.text("calendar.error.title"),
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button(CalendarLocalization.text("calendar.ok"), role: .cancel) {
                model.errorMessage = nil
            }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private func updateChildWorking(_ isWorking: Bool) {
        isChildWorking = isWorking
        reportDismissability()
    }

    private var deletionTarget: DDayDTO? {
        if case .detail(let item) = selection { return item }
        return nil
    }

    private func requestDelete() {
        guard deletionTarget != nil else { return }
        withoutPresentationAnimation { isConfirmingDelete = true }
    }

    private func performDelete(dismissConfirmation: @escaping DPConfirmationDismiss) {
        guard let item = deletionTarget,
              CalendarDestructiveActionPolicy.canBegin(isWorking: isDeleting)
        else { return }
        isDeleting = true
        Task {
            let succeeded = await model.deleteDDay(item)
            deleteSucceeded = succeeded
            isDeleting = false
            if !succeeded {
                deferredDeleteErrorMessage = model.errorMessage
                model.errorMessage = nil
            }
            await Task.yield()
            dismissConfirmation()
        }
    }

    private func finishDeleteConfirmationDismissal() {
        isConfirmingDelete = false
        if deleteSucceeded {
            Task {
                await CalendarDDayDeleteSuccessDismissalPolicy.prepareForDismiss(
                    authorizeDismiss: { onDismissabilityChange(true) },
                    dismissPresentation: onDeleteSuccess
                )
            }
        } else if let deferredDeleteErrorMessage {
            self.deferredDeleteErrorMessage = nil
            Task {
                await Task.yield()
                model.errorMessage = deferredDeleteErrorMessage
            }
        }
    }

    private func reportDismissability() {
        onDismissabilityChange(
            CalendarModalDismissabilityPolicy.dDayCanDismiss(
                isWorking: isDeleting || isChildWorking,
                isConfirmingDelete: isConfirmingDelete,
                deleteSucceeded: deleteSucceeded
            )
        )
    }
}

private struct DDayDetailModal: View {
    let item: DDayDTO
    let isPinned: Bool
    let canManage: Bool
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    let togglePin: () -> Void

    private var maximumPanelHeight: CGFloat {
        min(maximumHeight, CalendarCompactModalLayout.maximumReferenceHeight) * CalendarCompactModalLayout.maximumPanelHeightRatio
    }

    var body: some View {
        // The header X is the only dismiss control; the footer only carries management actions.
        if canManage {
            DPModalPanel(maximumPanelHeight: maximumPanelHeight) {
                header
            } content: {
                detailBody
            } footer: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DPSpacing.small) { footerActions }
                    VStack(spacing: DPSpacing.small) { footerActions }
                }
                .padding(DPSpacing.compact)
            }
        } else {
            DPModalPanel(maximumPanelHeight: maximumPanelHeight) {
                header
            } content: {
                detailBody
            }
        }
    }

    private var header: some View {
        DPModalHeader(
            Text(CalendarLocalization.text("calendar.dday.detail.title")),
            onClose: dismiss
        )
    }

    private var detailBody: some View {
        VStack(alignment: .leading, spacing: DPSpacing.large) {
            Text(verbatim: DDayListPresentation.label(calc: item.calc))
                .font(DPTypography.pageTitle)
                .monospacedDigit()
                .foregroundStyle(DDayRow.valueColor(for: state))
                .padding(.horizontal, DPSpacing.large)
                .padding(.vertical, DPSpacing.compact)
                .background(DDayRow.badgeFill(for: state), in: Capsule())
                .frame(maxWidth: .infinity)

            detailField(
                label: CalendarLocalization.text("calendar.dday.name"),
                value: item.title,
                systemImage: item.isPrivate ? "lock.fill" : nil
            )
            detailField(
                label: CalendarLocalization.text("calendar.dday.date"),
                value: formattedDate,
                systemImage: "calendar.badge.checkmark"
            )

            if canManage {
                HStack(spacing: DPSpacing.small) {
                    Label(
                        CalendarLocalization.text("calendar.dday.pin.action"),
                        systemImage: isPinned ? "star.fill" : "star"
                    )
                    .font(DPTypography.label)
                    .foregroundStyle(isPinned ? DPColor.warning : DPColor.textPrimary)
                    Spacer(minLength: 0)
                    Toggle(CalendarLocalization.text("calendar.dday.pin.action"), isOn: Binding(
                        get: { isPinned },
                        set: { _ in togglePin() }
                    ))
                    .labelsHidden()
                }
                .padding(DPSpacing.compact)
                .background(DPColor.backgroundSecondary)
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            }
        }
        .padding(DPSpacing.medium)
    }

    @ViewBuilder
    private var footerActions: some View {
        Button(action: delete) {
            Label(CalendarLocalization.text("calendar.delete"), systemImage: "trash")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        // Only opens the confirmation, so it is outlined; the red fill belongs to the final Delete.
        .buttonStyle(DPDestructiveOutlineButtonStyle())
        .frame(maxWidth: .infinity, alignment: .leading)

        Button(action: edit) {
            Label(CalendarLocalization.text("calendar.dday.edit.action"), systemImage: "pencil")
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .buttonStyle(DPPrimaryButtonStyle())
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func detailField(label: String, value: String, systemImage: String?) -> some View {
        VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
            Text(label)
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textMuted)
            if let systemImage {
                Label(value, systemImage: systemImage)
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textPrimary)
            } else {
                Text(value)
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var formattedDate: String {
        guard let date = CalendarDateSupport.date(from: item.date) else { return item.date.rawValue }
        return DPDisplayDateFormat.date(
            date,
            locale: CalendarLocalization.selectedLocale,
            timeZone: CalendarDateSupport.calendar.timeZone
        )
    }

    private var state: DDayListPresentation.State {
        DDayListPresentation.state(calc: item.calc)
    }
}

/// One row of the flat D-Day list, shared by member and guest calendars. Without
/// `open` the row is read-only and is not offered as a button.
struct DDayRow: View {
    let item: DDayDTO
    let isPinned: Bool
    let showsRule: Bool
    let canPin: Bool
    let open: (() -> Void)?
    let togglePin: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if let open {
                Button(action: open) { rowContent }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("calendar.dday.row.\(item.id)")
            } else {
                rowContent
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("calendar.dday.row.\(item.id)")
            }

            if canPin {
                Button(action: togglePin) {
                    Image(systemName: isPinned ? "star.fill" : "star")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(isPinned ? DPColor.warning : DPColor.textMuted)
                        .frame(width: 44, height: DDayListPresentation.rowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    Text(isPinned ? "calendar.dday.unpin" : "calendar.dday.pin", tableName: "Calendar")
                )
                .accessibilityAddTraits(isPinned ? .isSelected : [])
            } else {
                Color.clear.frame(width: 44)
            }
        }
        .frame(height: DDayListPresentation.rowHeight)
        .overlay(alignment: .top) {
            if showsRule {
                Rectangle()
                    .fill(DPColor.borderPrimary)
                    .frame(height: 1)
                    .padding(.leading, 14)
            }
        }
        .overlay(alignment: .leading) {
            if isPinned {
                UnevenRoundedRectangle(bottomTrailingRadius: 2, topTrailingRadius: 2)
                    .fill(DPColor.warning)
                    .frame(width: 3)
                    .padding(.vertical, 12)
                    .accessibilityHidden(true)
            }
        }
    }

    private var rowContent: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(verbatim: DDayListPresentation.label(calc: item.calc))
                .font(DPFont.bold(size: 15, relativeTo: .subheadline))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .frame(width: 60, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    lockSlot
                    Text(verbatim: item.title)
                        .font(DPFont.bold(size: 14, relativeTo: .subheadline))
                        .foregroundStyle(state == .past ? DPColor.textSecondary : DPColor.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Text(verbatim: DDayListPresentation.dateText(item.date, locale: CalendarLocalization.selectedLocale))
                    .font(DPFont.light(size: 12, relativeTo: .caption))
                    .monospacedDigit()
                    .foregroundStyle(DPColor.textMuted)
                    .lineLimit(1)
                    .padding(.leading, 19)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var state: DDayListPresentation.State {
        DDayListPresentation.state(calc: item.calc)
    }

    /// The lock keeps its slot on every row so titles line up whether or not a D-Day is private.
    private var lockSlot: some View {
        Image(systemName: "lock")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(DPColor.textMuted)
            .frame(width: 13)
            .opacity(item.isPrivate ? 1 : 0)
            .accessibilityHidden(!item.isPrivate)
            .accessibilityLabel(Text("calendar.dday.private", tableName: "Calendar"))
    }

    private var valueColor: Color { Self.valueColor(for: state) }

    static func valueColor(for state: DDayListPresentation.State) -> Color {
        switch state {
        case .past: DPColor.textMuted
        case .urgent: urgentColor
        case .soon: soonColor
        case .future: DPColor.textPrimary
        }
    }

    /// A light tint of the counter colour, so the coloured text keeps its contrast on every state.
    static func badgeFill(for state: DDayListPresentation.State) -> Color {
        state == .future ? DPColor.backgroundTertiary : valueColor(for: state).opacity(0.12)
    }

    /// Web: `--dp-danger-hover` / `--dp-warning-hover`, lifted toward white in dark mode.
    private static let urgentColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 244 / 255, green: 124 / 255, blue: 124 / 255, alpha: 1)
            : UIColor(red: 220 / 255, green: 38 / 255, blue: 38 / 255, alpha: 1)
    })
    private static let soonColor = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 247 / 255, green: 173 / 255, blue: 48 / 255, alpha: 1)
            : UIColor(red: 217 / 255, green: 119 / 255, blue: 6 / 255, alpha: 1)
    })
}

/// The D-Day editor's "Today" step. Blue text on the dark accent surface is about 2.2:1, so
/// dark mode writes it in the primary text colour; the accent surface still marks the chip.
nonisolated enum DDayQuickDateChipStyle {
    static let todayBackground = DPColor.accentSoft

    static func todayForeground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? DPColor.textPrimary : DPColor.accentHover
    }
}

private struct DDayEditorView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var model: CalendarViewModel
    let existing: DDayDTO?
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    /// Set when the editor is nested in the D-Day detail; returns there.
    let onCancel: (() -> Void)?
    let dismissRequest: Int
    let onWorkingChange: (Bool) -> Void
    /// The dismissal baseline is pinned to the snapshot that seeded the editable state: a new D-Day
    /// falls back to a fresh `Date()`, so recomputing it would mark an untouched editor dirty.
    @State private var initialTitle: String
    @State private var initialDate: Date
    @State private var initialIsPrivate: Bool
    @State private var title: String
    @State private var date: Date
    @State private var isPrivate: Bool
    @State private var isSaving = false
    @State private var showsDiscardConfirmation = false
    @State private var discardsAfterConfirmation = false
    @State private var pendingExit: Exit = .back
    /// The name shows as invalid only once it has been edited or left.
    @State private var titleTouched = false
    /// A failed save is shown above the footer buttons until the next attempt or edit.
    @State private var saveError: String?
    @State private var isDateCalendarOpen = false
    @FocusState private var focusedField: Field?

    /// `date` is never focused; it only names the row the panel scrolls to.
    private enum Field { case title, date }

    /// Where a dismissal goes: `.back` is `<`, the footer cancel and outside requests
    /// (back to the detail when nested); `.close` is the header X (the whole modal).
    private enum Exit { case back, close }

    init(
        model: CalendarViewModel,
        existing: DDayDTO?,
        maximumHeight: CGFloat,
        dismiss: @escaping () -> Void,
        onCancel: (() -> Void)? = nil,
        dismissRequest: Int = 0,
        onWorkingChange: @escaping (Bool) -> Void = { _ in }
    ) {
        self.model = model
        self.existing = existing
        self.maximumHeight = maximumHeight
        self.dismiss = dismiss
        self.onCancel = onCancel
        self.dismissRequest = dismissRequest
        self.onWorkingChange = onWorkingChange
        let initialTitle = existing?.title ?? ""
        let initialDate = existing.flatMap { CalendarDateSupport.date(from: $0.date) } ?? Date()
        let initialIsPrivate = existing?.isPrivate ?? false
        _initialTitle = State(initialValue: initialTitle)
        _initialDate = State(initialValue: initialDate)
        _initialIsPrivate = State(initialValue: initialIsPrivate)
        _title = State(initialValue: initialTitle)
        _date = State(initialValue: initialDate)
        _isPrivate = State(initialValue: initialIsPrivate)
    }

    private var maximumPanelHeight: CGFloat {
        min(maximumHeight, CalendarCompactModalLayout.maximumReferenceHeight) * CalendarCompactModalLayout.maximumPanelHeightRatio
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 30
    }

    var body: some View {
        DPModalPanel(
            maximumPanelHeight: maximumPanelHeight,
            // Anchored at the name, not the date: once the day steps make way, the name, the date
            // and the open calendar fit an iPhone 13 mini together.
            scrollTarget: isDateCalendarOpen ? Field.title : focusedField
        ) {
            header
        } content: {
            editorBody
        } footer: {
            footer
        }
        .onAppear { onWorkingChange(isSaving) }
        .onChange(of: isSaving) { _, isWorking in onWorkingChange(isWorking) }
        .onChange(of: isPrivate) { _, _ in
            saveError = nil
            guard !isSaving else { return }
            DPHapticCenter.shared.emit(.selection)
        }
        .onChange(of: title) { _, _ in
            titleTouched = true
            saveError = nil
        }
        .onChange(of: focusedField) { previous, _ in
            if previous == .title { titleTouched = true }
        }
        .onChange(of: dismissRequest) { _, _ in requestExit(.back) }
        .onDisappear { onWorkingChange(false) }
        .dpConfirmation(
            isPresented: $showsDiscardConfirmation,
            copy: CalendarDiscardConfirmation.copy,
            finishDismissal: {
                showsDiscardConfirmation = false
                guard discardsAfterConfirmation else { return }
                discardsAfterConfirmation = false
                performExit(pendingExit)
            },
            confirm: { dismissConfirmation in
                discardsAfterConfirmation = true
                dismissConfirmation()
            }
        )
    }

    private var header: some View {
        DPModalHeader(
            Text(CalendarLocalization.text(existing == nil ? "calendar.dday.add" : "calendar.dday.edit")),
            onBack: onCancel == nil ? nil : { requestExit(.back) },
            isBackDisabled: isSaving,
            isCloseDisabled: isSaving,
            onClose: { requestExit(.close) }
        )
    }

    private var editorBody: some View {
        VStack(alignment: .leading, spacing: DPSpacing.medium) {
            VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                HStack {
                    Text("calendar.dday.name", tableName: "Calendar")
                        .font(DPTypography.label)
                        .foregroundStyle(DPColor.textSecondary)
                    Spacer()
                    Text("\(title.count)/30")
                        .font(DPTypography.caption)
                        .foregroundStyle(title.count > 30 ? DPColor.danger : DPColor.textMuted)
                }
                TextField(CalendarLocalization.text("calendar.dday.name"), text: $title)
                    .focused($focusedField, equals: .title)
                    .dpInputChrome(isInvalid: titleTouched && !canSave)
                    .disabled(isSaving)
            }
            .id(Field.title)

            VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                Text("calendar.dday.date", tableName: "Calendar")
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textSecondary)
                DPDateField(
                    value: dayBinding,
                    fieldName: CalendarLocalization.text("calendar.dday.date"),
                    rowHeight: DPSize.minimumTouchTarget,
                    locale: CalendarLocalization.selectedLocale,
                    expansion: $isDateCalendarOpen,
                    accessibilityIdentifier: "calendar.dday.form.date"
                )
                .disabled(isSaving)
            }
            .id(Field.date)
            .onChange(of: isDateCalendarOpen) { _, isOpen in
                if isOpen { focusedField = nil }
            }

            // The open calendar needs this room; the steps would push the name off screen.
            if !isDateCalendarOpen {
                dayStepButtons
            }

            HStack {
                Label(CalendarLocalization.text("calendar.dday.private"), systemImage: isPrivate ? "lock.fill" : "lock.open")
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textPrimary)
                Spacer()
                Toggle(CalendarLocalization.text("calendar.dday.private"), isOn: $isPrivate)
                    .labelsHidden()
                    .disabled(isSaving)
            }
            .padding(DPSpacing.compact)
            .background(DPColor.backgroundSecondary)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        }
        .padding(DPSpacing.medium)
        .opacity(isSaving ? DPChrome.disabledOpacity : 1)
    }

    private var dayStepButtons: some View {
        HStack(spacing: DPSpacing.extraSmall) {
            ForEach([-7, -1, 0, 1, 7], id: \.self) { offset in
                Button {
                    let moved = CalendarDateSupport.calendar.date(
                        byAdding: .day,
                        value: offset,
                        to: offset == 0 ? Date() : date
                    ) ?? date
                    guard !CalendarDateSupport.calendar.isDate(moved, inSameDayAs: date) else { return }
                    date = moved
                    DPHapticCenter.shared.emit(.selection)
                } label: {
                    Text(offset == 0 ? CalendarLocalization.text("calendar.today") : (offset > 0 ? "+\(offset)" : "\(offset)"))
                        .font(DPTypography.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(
                            offset == 0 ? DDayQuickDateChipStyle.todayForeground(for: colorScheme) : DPColor.textPrimary
                        )
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                        .background(offset == 0 ? DDayQuickDateChipStyle.todayBackground : DPColor.backgroundTertiary)
                        .clipShape(RoundedRectangle(cornerRadius: DPRadius.small))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            }
        }
    }

    private var dayBinding: Binding<DateOnly> {
        Binding(
            get: { ScheduleEditorTimePolicy.day(of: date) },
            set: {
                // The field emits its own haptic for the pick.
                saveError = nil
                date = ScheduleEditorTimePolicy.date(date, movedTo: $0, calendar: CalendarDateSupport.calendar)
            }
        )
    }

    private var footer: some View {
        VStack(spacing: DPSpacing.small) {
            if let saveError {
                DPInlineErrorMessage(saveError)
            }
            footerButtons
        }
        .padding(DPSpacing.compact)
    }

    private var footerButtons: some View {
        HStack(spacing: DPSpacing.small) {
            Button {
                requestExit(.back)
            } label: {
                Text(CalendarLocalization.text("calendar.cancel"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(DPOutlineButtonStyle())
            .disabled(isSaving)

            Button(action: save) {
                HStack(spacing: DPSpacing.extraSmall) {
                    if isSaving { ProgressView().controlSize(.small) }
                    Text(CalendarLocalization.text("calendar.save"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(DPPrimaryButtonStyle())
            .disabled(!canSave || isSaving)
        }
    }

    private func requestExit(_ exit: Exit) {
        guard !isSaving else { return }
        if DDayEditorDismissalPolicy.isDirty(
            initialTitle: initialTitle,
            title: title,
            initialDate: initialDate,
            date: date,
            initialIsPrivate: initialIsPrivate,
            isPrivate: isPrivate
        ) {
            pendingExit = exit
            withoutPresentationAnimation { showsDiscardConfirmation = true }
        } else {
            performExit(exit)
        }
    }

    private func performExit(_ exit: Exit) {
        guard !isSaving else { return }
        switch exit {
        case .back: if let onCancel { onCancel() } else { dismiss() }
        case .close: dismiss()
        }
    }

    private func save() {
        guard canSave, !isSaving else { return }
        isSaving = true
        saveError = nil
        Task {
            let saved = await model.saveDDay(
                existing: existing,
                title: title,
                date: date,
                isPrivate: isPrivate
            )
            isSaving = false
            onWorkingChange(false)
            if saved {
                dismiss()
            } else if let message = model.errorMessage {
                // Shown inline so the input stays in place; the model already emitted the haptic.
                saveError = message
                model.errorMessage = nil
            }
        }
    }

}

nonisolated enum DDayEditorDismissalPolicy {
    static func isDirty(
        initialTitle: String,
        title: String,
        initialDate: Date,
        date: Date,
        initialIsPrivate: Bool,
        isPrivate: Bool
    ) -> Bool {
        initialTitle != title || initialDate != date || initialIsPrivate != isPrivate
    }
}
