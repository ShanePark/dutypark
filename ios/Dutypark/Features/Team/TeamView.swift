import SwiftUI

private struct TeamTopScrollEdgeEffectModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // Same soft top edge as Calendar: only the bar controls float over the scrolled
            // content instead of the default opaque band.
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

private struct TeamCalendarMonthTransition: Identifiable {
    let id = UUID()
    var pages: [TeamCalendarMonthPage]
    let viewport: CalendarMonthBodyViewport
}

private struct TeamCalendarMonthHeights: PreferenceKey {
    static let defaultValue: [OfflineMonthKey: CGFloat] = [:]

    static func reduce(value: inout [OfflineMonthKey: CGFloat], nextValue: () -> [OfflineMonthKey: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { max($0, $1) })
    }
}

struct TeamView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var viewModel: TeamViewModel
    @StateObject private var teamCreationViewModel = TeamCreationViewModel()
    @State private var monthPickerPresented = false
    @State private var monthPickerCanDismiss = true
    @State private var teamCreationPresented = false
    @State private var teamCreationFinishing = false
    @State private var teamManagementDestination: TeamID?
    @State private var pendingTeamManagementDestination: TeamID?
    @State private var scheduleDeletionCandidate: TeamScheduleDTO?
    @State private var scheduleDeletionIsWorking = false
    @State private var scheduleEditorInteraction = TeamModalInteractionState()
    @State private var previewPages: [OfflineMonthKey: TeamCalendarMonthPage] = [:]
    @State private var monthTransition: TeamCalendarMonthTransition?
    @State private var monthTrackOffset: CGFloat = 0
    @State private var calendarWidth: CGFloat = 0
    @State private var calendarBodyHeight: CGFloat = 0
    @State private var isSwipingMonth = false
    @State private var isSlidingMonth = false
    @State private var isCalendarZoomActive = false
    @State private var isCalendarScrollLocked = false
    @State private var isCalendarTapIgnored = false
    @State private var monthSlideTask: Task<Void, Never>?
    private let refreshRequestID: Int
    private let onOpenCalendar: (MemberID) -> Void

    init(
        viewModel: TeamViewModel = TeamViewModel(),
        refreshRequestID: Int = 0,
        onOpenCalendar: @escaping (MemberID) -> Void = { _ in }
    ) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.refreshRequestID = refreshRequestID
        self.onOpenCalendar = onOpenCalendar
    }

    private var memberID: MemberID? {
        if case .authenticated(let member) = session.state { member.id } else { nil }
    }

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.team == nil {
                DPLoadingState(label: teamLocalized("team.common.loading"))
            } else if viewModel.loadFailed && viewModel.team == nil {
                DPErrorState(
                    title: teamLocalized("team.common.error"),
                    message: nil,
                    retryTitle: teamLocalized("team.common.retry")
                ) {
                    Task { await viewModel.load(memberID: memberID, emitErrorFeedback: true) }
                }
            } else if let team = viewModel.team {
                teamContent(team)
            } else {
                noTeamState
            }
        }
        .task { await viewModel.loadIfNeeded(memberID: memberID) }
        // Membership changed elsewhere, such as an accepted team invitation.
        .onChange(of: refreshRequestID) { _, _ in
            Task { await viewModel.load(memberID: memberID, emitErrorFeedback: false) }
        }
        .task(id: viewModel.calendarPreviewRevision) { await loadMonthPreviews() }
        .onDisappear {
            monthSlideTask?.cancel()
            resetMonthTransition()
        }
        .navigationDestination(item: $teamManagementDestination) { teamID in
            teamManagementView(teamID: teamID)
        }
        .onChange(of: teamCreationPresented) { _, isPresented in
            guard !isPresented, let destination = pendingTeamManagementDestination else {
                return
            }
            pendingTeamManagementDestination = nil
            DPHapticCenter.shared.emit(
                TeamNavigationHapticPolicy.automaticManagementNavigation
            )
            teamManagementDestination = destination
        }
        .refreshable {
            await viewModel.load(memberID: memberID, emitErrorFeedback: true)
        }
        .alert(
            Text("team.common.error", tableName: "Team"),
            isPresented: $viewModel.showsError
        ) {
            Button(teamLocalized("team.common.confirm"), role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? teamLocalized("team.common.error"))
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { viewModel.scheduleDraft != nil },
                set: { if !$0 { viewModel.scheduleDraft = nil } }
            )
        ) {
            if let draft = viewModel.scheduleDraft {
                DPModalOverlay(
                    onDismiss: { viewModel.scheduleDraft = nil },
                    canDismiss: !scheduleEditorInteraction.isWorking,
                    onDismissRequest: { _ in scheduleEditorInteraction.dismissRequestSerial += 1 }
                ) { availableSize, dismiss in
                    TeamScheduleEditor(
                        viewModel: viewModel,
                        draft: draft,
                        maximumHeight: availableSize.height,
                        interaction: $scheduleEditorInteraction,
                        dismiss: dismiss
                    )
                }
                .interactiveDismissDisabled(scheduleEditorInteraction.isWorking)
            }
        }
        .fullScreenCover(isPresented: $teamCreationPresented) {
            DPModalOverlay(
                onDismiss: { teamCreationPresented = false },
                canDismiss: !teamCreationViewModel.isCreating && !teamCreationFinishing
            ) { availableSize, dismiss in
                TeamCreationView(
                    viewModel: teamCreationViewModel,
                    maximumHeight: availableSize.height,
                    isFinishing: $teamCreationFinishing,
                    dismiss: dismiss
                ) { createdTeam in
                    viewModel.applyCreatedTeam(createdTeam)
                    _ = await session.refreshCurrentMember(fallbackTeam: createdTeam)
                    await viewModel.load(
                        memberID: memberID,
                        emitErrorFeedback: false
                    )
                    pendingTeamManagementDestination = createdTeam.id
                }
            }
            .interactiveDismissDisabled(teamCreationViewModel.isCreating || teamCreationFinishing)
        }
        .fullScreenCover(isPresented: $monthPickerPresented) {
            DPModalOverlay(
                onDismiss: {
                    monthPickerPresented = false
                    monthPickerCanDismiss = true
                },
                canDismiss: monthPickerCanDismiss
            ) { availableSize, dismiss in
                DPMonthPickerModal(
                    selectedYear: viewModel.year,
                    selectedMonth: viewModel.month,
                    availableHeight: availableSize.height,
                    labels: TeamMonthPickerCopy.labels(),
                    identifierPrefix: "team.calendar.monthPicker",
                    onDismissabilityChange: { monthPickerCanDismiss = $0 },
                    onSelect: { year, month in
                        await viewModel.goTo(year: year, month: month)
                    },
                    onCurrentMonth: { await viewModel.goToToday(emitFeedback: false) },
                    dismiss: dismiss
                )
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { scheduleDeletionCandidate != nil },
                set: {
                    if !$0, TeamScheduleDeleteConfirmationPolicy.canDismiss(
                        isDeleting: scheduleDeletionIsWorking
                    ) {
                        clearScheduleDeletion()
                    }
                }
            )
        ) {
            if let scheduleDeletionCandidate {
                DPModalOverlay(
                    maximumContentWidth: DPConfirmationPanel.maximumWidth,
                    onDismiss: {
                        guard TeamScheduleDeleteConfirmationPolicy.canDismiss(
                            isDeleting: scheduleDeletionIsWorking
                        ) else { return }
                        clearScheduleDeletion()
                    },
                    canDismiss: TeamScheduleDeleteConfirmationPolicy.canDismiss(
                        isDeleting: scheduleDeletionIsWorking
                    ),
                    dismissHaptic: nil
                ) { availableSize, dismiss in
                    DPConfirmationPanel(
                        title: TeamConfirmationCopyKind.deleteSchedule.title(),
                        message: TeamLocalization.scheduleDeletionMessage(
                            title: scheduleDeletionCandidate.content
                        ),
                        confirmTitle: TeamConfirmationCopyKind.deleteSchedule.confirmTitle(),
                        cancelTitle: TeamConfirmationCopyKind.deleteSchedule.cancelTitle(),
                        isDestructive: true,
                        isWorking: scheduleDeletionIsWorking,
                        maximumHeight: availableSize.height,
                        cancel: {
                            guard TeamScheduleDeleteConfirmationPolicy.canDismiss(
                                isDeleting: scheduleDeletionIsWorking
                            ) else { return }
                            dismiss()
                        },
                        confirm: {
                            deleteSchedule(dismiss: dismiss)
                        }
                    )
                    .alert(
                        Text("team.common.error", tableName: "Team"),
                        isPresented: $viewModel.showsError
                    ) {
                        Button(teamLocalized("team.common.confirm"), role: .cancel) {}
                    } message: {
                        Text(viewModel.errorMessage ?? teamLocalized("team.common.error"))
                    }
                }
                .interactiveDismissDisabled(scheduleDeletionIsWorking)
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { viewModel.leaveConfirmationPresented },
                set: { if !$0 { viewModel.cancelLeaveTeam() } }
            )
        ) {
            if let teamName = viewModel.leaveConfirmationTeamName {
                DPModalOverlay(
                    maximumContentWidth: DPConfirmationPanel.maximumWidth,
                    onDismiss: {
                        guard !viewModel.isWorking else { return }
                        viewModel.cancelLeaveTeam()
                    },
                    canDismiss: !viewModel.isWorking,
                    dismissHaptic: nil
                ) { availableSize, dismiss in
                    DPConfirmationPanel(
                        title: TeamConfirmationCopyKind.leaveTeam.title(),
                        message: TeamLocalization.leaveTeamMessage(name: teamName),
                        confirmTitle: TeamConfirmationCopyKind.leaveTeam.confirmTitle(),
                        cancelTitle: TeamConfirmationCopyKind.leaveTeam.cancelTitle(),
                        isDestructive: true,
                        isWorking: viewModel.isWorking,
                        maximumHeight: availableSize.height,
                        cancel: {
                            guard !viewModel.isWorking else { return }
                            dismiss()
                        },
                        confirm: {
                            Task {
                                guard await viewModel.leaveTeam() else { return }
                                dismiss()
                                _ = await session.refreshCurrentMember()
                                await viewModel.load(memberID: memberID, emitErrorFeedback: false)
                            }
                        }
                    )
                    .alert(
                        Text("team.common.error", tableName: "Team"),
                        isPresented: $viewModel.showsError
                    ) {
                        Button(teamLocalized("team.common.confirm"), role: .cancel) {}
                    } message: {
                        Text(viewModel.errorMessage ?? teamLocalized("team.common.error"))
                    }
                }
                .interactiveDismissDisabled(viewModel.isWorking)
            }
        }
    }

    private var leaveTeamButton: some View {
        Button(role: .destructive) {
            viewModel.requestLeaveTeam()
        } label: {
            Label(teamLocalized("team.view.leave.action"), systemImage: "rectangle.portrait.and.arrow.right")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(DPDestructiveButtonStyle())
        .disabled(viewModel.isWorking)
        .padding(.top, DPSpacing.medium)
        .accessibilityIdentifier("team.leave")
    }

    private func teamContent(_ team: TeamDTO) -> some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: DPSpacing.compact) {
                    DPCalendarZoom(
                        resetID: AnyHashable("\(team.id)-\(viewModel.calendarMonth.year)-\(viewModel.calendarMonth.month)"),
                        isActive: $isCalendarZoomActive,
                        isScrollLocked: $isCalendarScrollLocked,
                        ignoresTaps: $isCalendarTapIgnored
                    ) {
                        calendar
                    }
                    selectedSchedules
                    shiftList
                    if viewModel.canLeaveTeam {
                        leaveTeamButton
                    }
                }
                .padding(.horizontal, DPSpacing.small)
                .padding(.top, DPSpacing.medium + Self.thisMonthCalloutClearance)
                .padding(.bottom, DPSpacing.medium)
            }
            .scrollDisabled(isCalendarScrollLocked)

            thisMonthCalloutLayer
                .offset(y: DPThisMonthCallout.verticalOffset)
                .alignmentGuide(HorizontalAlignment.center) { _ in DPThisMonthCallout.tailCenter }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isCurrentMonth)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(TeamTopScrollEdgeEffectModifier())
        .background(DPColor.backgroundPrimary)
        .toolbar { teamToolbar(team) }
    }

    // The calendar starts right below the bar, where Calendar has its legend row, so the
    // callout would cover the weekday row. The room stays open in every month so the
    // calendar does not jump when the callout appears.
    private static let thisMonthCalloutClearance: CGFloat = 10

    // Hosted by the body rather than the navigation-bar item, as on Calendar, so the bar
    // keeps its native height.
    @ViewBuilder
    private var thisMonthCalloutLayer: some View {
        if !isCurrentMonth {
            DPThisMonthCallout(label: teamLocalized("team.view.calendar.thisMonth")) {
                Task { await viewModel.goToToday() }
            }
            .disabled(viewModel.isLoading || isSlidingMonth)
            .transition(.offset(y: -4).combined(with: .opacity))
        }
    }

    // The same principal header as Calendar, so the capsule sits on the same centre in both tabs.
    @ToolbarContentBuilder
    private func teamToolbar(_ team: TeamDTO) -> some ToolbarContent {
        DPDashboardHeaderToolbarItem(placement: .principal) {
            DPMonthHeaderBar {
                teamNameChip(team)
            } center: {
                monthHeader
            } trailing: {
                if viewModel.isTeamManager {
                    manageControl(team)
                }
            }
        }
    }

    private var noTeamState: some View {
        ContentUnavailableView {
            Label {
                Text("team.view.emptyTitle", tableName: "Team")
                    .font(DPTypography.heading)
                    .foregroundStyle(DPColor.textPrimary)
            } icon: {
                Image(systemName: "building.2")
                    .foregroundStyle(DPColor.textMuted)
                    .accessibilityHidden(true)
            }
        } description: {
            Text("team.view.emptyDescription", tableName: "Team")
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textSecondary)
        } actions: {
            Button {
                teamCreationViewModel.reset()
                teamCreationFinishing = false
                teamCreationPresented = true
            } label: {
                Label(teamLocalized("team.view.actions.create"), systemImage: "plus")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(DPPrimaryButtonStyle())
            .accessibilityIdentifier("team.create.open")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // Not interactive, so it reads as the bar's title, like Calendar's member name, not a chip.
    private func teamNameChip(_ team: TeamDTO) -> some View {
        Text(verbatim: team.name)
            .font(DPFont.bold(size: 12, relativeTo: .caption))
            .foregroundStyle(DPColor.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .accessibilityAddTraits(.isHeader)
    }

    private func manageControl(_ team: TeamDTO) -> some View {
        NavigationLink {
            teamManagementView(teamID: team.id)
        } label: {
            Image(systemName: "gearshape")
                .frame(width: 36, height: DPSize.minimumTouchTarget)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            TapGesture().onEnded {
                DPHapticCenter.shared.emit(.routine)
            }
        )
        .accessibilityLabel(Text("team.view.actions.manage", tableName: "Team"))
    }

    private func teamManagementView(teamID: TeamID) -> some View {
        TeamManageView(
            teamID: teamID,
            onTeamChanged: { viewModel.applyManagedTeam($0) },
            onDutyBatchChanged: { year, month in
                Task {
                    await viewModel.refreshDutiesAfterBatch(year: year, month: month)
                }
            }
        )
    }

    private var monthHeader: some View {
        DPMonthCapsule(
            yearMonth: "\(viewModel.year)-\(String(format: "%02d", locale: AppLocalization.locale, viewModel.month))",
            monthFontSize: DPMonthCapsuleMetrics.compactMonthFontSize,
            monthAccessibilityLabel: teamLocalized("team.view.calendar.chooseMonth"),
            monthIdentifier: "team.calendar.month.display",
            previous: DPMonthCapsuleArrow(
                label: teamLocalized("team.view.calendar.previousMonth"),
                identifier: "team.calendar.month.previous"
            ) {
                Task { await viewModel.previousMonth() }
            },
            next: DPMonthCapsuleArrow(
                label: teamLocalized("team.view.calendar.nextMonth"),
                identifier: "team.calendar.month.next"
            ) {
                Task { await viewModel.nextMonth() }
            }
        ) {
            withoutPresentationAnimation { monthPickerPresented = true }
        }
        .disabled(viewModel.isLoading || isSlidingMonth)
    }

    private var isCurrentMonth: Bool {
        let now = Calendar.current.dateComponents([.year, .month], from: Date())
        return now.year == viewModel.year && now.month == viewModel.month
    }

    private var currentMonthPage: TeamCalendarMonthPage {
        TeamCalendarMonthPage(
            key: viewModel.calendarMonth,
            days: viewModel.days,
            duties: viewModel.duties,
            holidays: viewModel.holidays,
            schedules: viewModel.schedules,
            selectedDay: viewModel.selectedDay,
            visibleIndices: viewModel.calendarVisibleRange
        )
    }

    private var calendar: some View {
        let gutter = DPCalendarCellStyle.gutterWidth
        let columns = Array(repeating: GridItem(.flexible(), spacing: gutter), count: 7)
        let todayIndex = DPCalendarCellStyle.todayWeekdayIndex(
            year: viewModel.calendarMonth.year,
            month: viewModel.calendarMonth.month,
            today: Date(),
            calendar: CalendarDateSupport.calendar
        )
        // The weekday header and the day cells are indexed from zero, so sharing one
        // grid makes the first week collide with the header row in the grid's
        // identity space and render blank. Two grids keep the identities apart.
        return VStack(spacing: gutter) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(TeamLocalization.shortStandaloneWeekdaySymbols().enumerated()), id: \.offset) { index, weekday in
                    DPCalendarWeekdayHeaderCell(label: weekday, weekdayIndex: index, isToday: index == todayIndex)
                }
            }
            monthBodyPager
        }
        .background(DPCalendarCellStyle.gutterColor)
        .clipShape(RoundedRectangle(cornerRadius: DPCalendarCellStyle.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: DPCalendarCellStyle.cornerRadius)
                .stroke(DPCalendarCellStyle.gutterColor, lineWidth: 1)
        }
    }

    private var monthBodyPager: some View {
        Group {
            if let transition = monthTransition {
                CalendarMonthPageTrack(
                    pages: transition.pages,
                    width: calendarWidth,
                    height: transition.viewport.height,
                    offset: monthTrackOffset
                ) { page, index in
                    calendarMonthBody(page, isInteractive: index == 1)
                }
            } else {
                calendarMonthBody(currentMonthPage, isInteractive: true)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onPreferenceChange(TeamCalendarMonthHeights.self) { heights in
            if monthTransition == nil, let height = heights[viewModel.calendarMonth], height > 0 {
                calendarBodyHeight = height
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { calendarWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, width in calendarWidth = width }
            }
        }
        .background(DPCalendarCellStyle.gutterColor)
        .clipShape(CalendarMonthBodyClip())
        .dpHorizontalPan(
            isEnabled: !isCalendarZoomActive,
            onChanged: followMonthSwipe,
            onEnded: finishMonthSwipe,
            onCancelled: cancelMonthSwipe
        )
    }

    private func calendarMonthBody(_ page: TeamCalendarMonthPage, isInteractive: Bool) -> some View {
        let firstIndex = page.visibleIndices.first ?? 0
        let spanLanes = DPCalendarSpanLanes.layout(
            page.visibleIndices.map { page.schedules.indices.contains($0) ? page.schedules[$0] : [] },
            id: \.id,
            daysFromStart: \.daysFromStart,
            totalDays: \.totalDays
        )
        let duties = page.visibleIndices.map { index in
            let day = page.days[index]
            return page.duties.first { $0.year == day.year && $0.month == day.month && $0.day == day.day }
        }
        let today = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: Date())
        let ribbonDays = page.visibleIndices.map { index in
            let day = page.days[index]
            return DPCalendarSpanRibbonDay(
                dutyColor: duties[index - firstIndex]?.dutyColor,
                isCurrentMonth: day.month == page.key.month,
                isToday: day.year == today.year && day.month == today.month && day.day == today.day
            )
        }
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: DPCalendarCellStyle.gutterWidth), count: 7),
            spacing: DPCalendarCellStyle.gutterWidth
        ) {
                ForEach(Array(page.visibleIndices), id: \.self) { index in
                    let day = page.days[index]
                    TeamCalendarDayCell(
                        day: day,
                        currentMonth: page.key.month,
                        duty: duties[index - firstIndex],
                        holidays: page.holidays.indices.contains(index)
                            ? page.holidays[index]
                            : [],
                        schedules: page.schedules.indices.contains(index)
                            ? page.schedules[index]
                            : [],
                        weekdayIndex: index % 7,
                        isLastRow: (index - firstIndex) / 7 == (page.visibleIndices.count - 1) / 7,
                        spanLanes: spanLanes[index - firstIndex],
                        weekDays: DPCalendarSpanRibbonDay.week(containing: index - firstIndex, in: ribbonDays),
                        isSelected: day == page.selectedDay
                    ) {
                        guard !isCalendarTapIgnored, !isSwipingMonth, !isSlidingMonth, !viewModel.isLoading else { return }
                        Task { await viewModel.selectDay(at: index) }
                    }
                }
        }
        .background(DPCalendarCellStyle.gutterColor)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: TeamCalendarMonthHeights.self, value: [page.key: proxy.size.height])
            }
        }
        .allowsHitTesting(isInteractive && !viewModel.isLoading && !isSlidingMonth)
        .accessibilityHidden(!isInteractive)
    }

    private func loadMonthPreviews() async {
        previewPages = [:]
        let revision = viewModel.calendarPreviewRevision
        let source = viewModel.calendarMonth
        await withTaskGroup(of: TeamCalendarMonthPage?.self) { group in
            for offset in [-1, 1] {
                let key = source.offsetByMonths(offset)
                group.addTask { await viewModel.monthPreview(for: key) }
            }
            for await page in group {
                guard !Task.isCancelled,
                      revision == viewModel.calendarPreviewRevision,
                      let page else { continue }
                previewPages[page.key] = page
                if var transition = monthTransition,
                   transition.pages[1].key == source,
                   let index = transition.pages.firstIndex(where: { $0.key == page.key }) {
                    transition.pages[index] = page
                    withTransaction(Transaction(animation: nil)) { monthTransition = transition }
                }
            }
        }
    }

    private func placeholderMonthPage(_ key: OfflineMonthKey) -> TeamCalendarMonthPage {
        if let page = previewPages[key] { return page }
        let cells = CalendarDateSupport.placeholderCells(year: key.year, month: key.month)
        return TeamCalendarMonthPage(
            key: key,
            days: cells.map {
                TeamDayDTO(year: $0.year, month: $0.month, day: $0.day)
            },
            duties: [], holidays: [], schedules: [], selectedDay: nil,
            visibleIndices: CalendarDateSupport.displayedCellRange(in: cells)
        )
    }

    private func followMonthSwipe(_ translation: CGSize) {
        guard !isCalendarZoomActive, !isSlidingMonth, !viewModel.isLoading, calendarWidth > 0 else { return }
        if monthTransition == nil {
            let page = currentMonthPage
            guard page.days.count == 42,
                  page.key == OfflineMonthKey(year: viewModel.year, month: viewModel.month)
            else { return }
            let transition = TeamCalendarMonthTransition(
                pages: [placeholderMonthPage(page.key.offsetByMonths(-1)), page, placeholderMonthPage(page.key.offsetByMonths(1))],
                viewport: CalendarMonthBodyViewport(sourceHeight: max(
                    calendarBodyHeight, CGFloat(page.visibleIndices.count / 7) * 60
                ))
            )
            withTransaction(Transaction(animation: nil)) {
                monthTransition = transition
                monthTrackOffset = CalendarMonthSwipe.trackOffset(width: calendarWidth, drag: 0)
            }
        }
        let drag = CalendarMonthSwipe.followOffset(translation: translation, viewportWidth: calendarWidth)
        monthTrackOffset = CalendarMonthSwipe.trackOffset(width: calendarWidth, drag: drag)
        if drag != 0 { isSwipingMonth = true }
    }

    private func finishMonthSwipe(_ translation: CGSize, velocity: CGSize) {
        guard !isCalendarZoomActive, !isSlidingMonth else { return }
        let offset = CalendarMonthSwipe.monthOffset(translation: translation, velocity: velocity, viewportWidth: calendarWidth)
        guard offset != 0, let transition = monthTransition else {
            settleMonthSwipe()
            return
        }
        isSlidingMonth = true
        let width = calendarWidth
        withAnimation(reduceMotion ? nil : .easeOut(duration: CalendarMonthSwipe.slideOutDuration)) {
            monthTrackOffset = CalendarMonthSwipe.settledTrackOffset(width: width, monthOffset: offset)
        }
        monthSlideTask?.cancel()
        monthSlideTask = Task {
            if !reduceMotion { try? await Task.sleep(for: .seconds(CalendarMonthSwipe.slideOutDuration)) }
            guard !Task.isCancelled, monthTransition?.id == transition.id else { return }
            if offset > 0 { await viewModel.nextMonth() }
            else { await viewModel.previousMonth() }
            guard !Task.isCancelled, monthTransition?.id == transition.id else { return }
            let destination = transition.pages[1].key.offsetByMonths(offset)
            if !viewModel.loadFailed, viewModel.calendarMonth == destination {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: CalendarMonthSwipe.slideInDuration)) {
                    resetMonthTransition()
                }
            } else {
                await returnMonthSwipeToCenter(width: width)
            }
        }
    }

    private func cancelMonthSwipe(_ translation: CGSize) {
        guard !isSlidingMonth else { return }
        settleMonthSwipe()
    }

    private func settleMonthSwipe() {
        guard monthTransition != nil else { isSwipingMonth = false; return }
        isSlidingMonth = true
        monthSlideTask?.cancel()
        monthSlideTask = Task { await returnMonthSwipeToCenter(width: calendarWidth) }
    }

    private func returnMonthSwipeToCenter(width: CGFloat) async {
        withAnimation(reduceMotion ? nil : .easeOut(duration: CalendarMonthSwipe.slideInDuration)) {
            monthTrackOffset = CalendarMonthSwipe.trackOffset(width: width, drag: 0)
        }
        if !reduceMotion { try? await Task.sleep(for: .seconds(CalendarMonthSwipe.slideInDuration)) }
        guard !Task.isCancelled else { return }
        withTransaction(Transaction(animation: nil)) { resetMonthTransition() }
    }

    private func resetMonthTransition() {
        monthTransition = nil
        monthTrackOffset = 0
        isSwipingMonth = false
        isSlidingMonth = false
    }

    private var selectedSchedules: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            VStack(alignment: .leading, spacing: DPSpacing.small) {
                HStack {
                    if let day = viewModel.selectedDay {
                        Text(
                            String(
                                format: teamLocalized("team.view.selectedDate"),
                                locale: AppLocalization.locale,
                                teamSelectedDate(day)
                            )
                        )
                        .font(DPTypography.heading)
                    }
                    Spacer()
                }
                if viewModel.isTeamManager {
                    Button {
                        guard viewModel.selectedDay != nil else { return }
                        viewModel.newSchedule()
                    } label: {
                        Label {
                            Text("team.view.actions.addSchedule", tableName: "Team")
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                    .buttonStyle(DPPrimaryButtonStyle())
                    .frame(maxWidth: .infinity)
                    .disabled(viewModel.isWorking)
                }
            }

            if viewModel.selectedSchedules.isEmpty {
                Text("team.view.schedule.empty", tableName: "Team")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textMuted)
                    .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
            } else {
                ForEach(viewModel.selectedSchedules, id: \.id) { schedule in
                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: schedule.content).font(DPTypography.bodyMedium)
                                Text(
                                    String(
                                        format: teamLocalized("team.view.schedule.createdBy"),
                                        locale: AppLocalization.locale,
                                        schedule.createMember
                                    )
                                )
                                .font(DPTypography.caption)
                                .foregroundStyle(DPColor.textSecondary)
                                if !schedule.description.isEmpty {
                                    Text(verbatim: schedule.description)
                                        .font(DPTypography.supporting)
                                        .foregroundStyle(DPColor.textSecondary)
                                }
                                Text(verbatim: teamScheduleDateRange(schedule))
                                    .font(DPTypography.caption)
                                    .foregroundStyle(DPColor.textMuted)
                            }
                            Spacer()
                            if viewModel.isTeamManager {
                                HStack(spacing: 0) {
                                    DPIconActionButton(
                                        systemImage: "pencil",
                                        label: teamLocalized("team.view.actions.editSchedule"),
                                        tone: .accent
                                    ) {
                                        viewModel.editSchedule(schedule)
                                    }
                                    DPIconActionButton(
                                        systemImage: "trash",
                                        label: teamLocalized("team.view.actions.deleteSchedule"),
                                        tone: .danger
                                    ) {
                                        viewModel.schedulePendingDeletion = schedule
                                        scheduleDeletionCandidate = schedule
                                    }
                                }
                                .padding(.top, -DPIconActionMetrics.touchPadding)
                                .padding(.trailing, -DPIconActionMetrics.touchPadding)
                            }
                        }
                    }
                    .padding(DPSpacing.small)
                    .background(DPColor.backgroundSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                    .overlay { RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderPrimary) }
                }
            }
        }
        .padding(DPSpacing.medium)
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay { RoundedRectangle(cornerRadius: DPRadius.standard).stroke(DPColor.borderPrimary) }
    }

    private func deleteSchedule(dismiss: @escaping () -> Void) {
        guard TeamScheduleDeleteConfirmationPolicy.canSubmit(
            isDeleting: scheduleDeletionIsWorking
        ) else { return }

        scheduleDeletionIsWorking = true
        Task {
            await viewModel.deleteSchedule()
            scheduleDeletionIsWorking = false
            if viewModel.schedulePendingDeletion == nil {
                dismiss()
            }
        }
    }

    private func clearScheduleDeletion() {
        scheduleDeletionCandidate = nil
        viewModel.schedulePendingDeletion = nil
    }

    private var shiftList: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            ForEach(Array(TeamShiftListPolicy.visibleShifts(viewModel.shifts).enumerated()), id: \.offset) { _, shift in
                VStack(alignment: .leading, spacing: 0) {
                    TeamDutyTypeBadge(
                        name: shift.dutyType.name,
                        color: shift.dutyType.color,
                        memberCount: shift.members.count
                    )

                    let memberColumns = Array(repeating: GridItem(.flexible(), spacing: DPSpacing.small), count: 2)
                    LazyVGrid(columns: memberColumns, spacing: DPSpacing.small) {
                        ForEach(Array(shift.members.enumerated()), id: \.offset) { _, member in
                            Group {
                                if let id = member.id {
                                    Button {
                                        DPHapticCenter.shared.emit(.routine)
                                        onOpenCalendar(id)
                                    } label: { memberCard(member) }
                                        .buttonStyle(.plain)
                                } else {
                                    memberCard(member)
                                }
                            }
                        }
                    }
                    .padding(DPSpacing.compact)
                }
                .background(DPColor.backgroundCard)
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
                .overlay {
                    RoundedRectangle(cornerRadius: DPRadius.standard)
                        .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
                }
            }
        }
    }

    private func memberCard(_ member: MemberPreviewDTO) -> some View {
        VStack(spacing: DPSpacing.extraSmall) {
            TeamMemberAvatar(member: member, size: 28)
            DPFittedMemberName(name: member.name)
                .font(DPTypography.caption)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .padding(DPSpacing.small)
        .frame(maxWidth: .infinity, minHeight: 68)
        .background(DPColor.backgroundSecondary)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(
                    member.id == memberID ? DPColor.accentBorder : DPColor.borderSecondary,
                    lineWidth: DPChrome.borderWidth
                )
        }
    }
}

private struct TeamMemberAvatar: View {
    let member: MemberPreviewDTO
    let size: CGFloat

    var body: some View {
        DPProfileAvatar(
            memberID: member.id,
            hasProfilePhoto: member.hasProfilePhoto,
            profilePhotoVersion: member.profilePhotoVersion,
            size: size
        )
        .accessibilityHidden(true)
    }
}

nonisolated enum TeamCalendarCellSchedules {
    /// Multi-day schedules ride in the ribbon lanes, as in the personal calendar; the tile
    /// lists the rest in their incoming order.
    static func singleDay(_ schedules: [TeamScheduleDTO]) -> [TeamScheduleDTO] {
        schedules.filter { !DPCalendarSpanLanes.isSpan(daysFromStart: $0.daysFromStart, totalDays: $0.totalDays) }
    }
}

private struct TeamCalendarDayCell: View {
    let day: TeamDayDTO
    let currentMonth: Int
    let duty: DutyDTO?
    let holidays: [HolidayDTO]
    let schedules: [TeamScheduleDTO]
    let weekdayIndex: Int
    let isLastRow: Bool
    let spanLanes: [DPCalendarSpanLanes.Placement<TeamScheduleDTO>?]
    let weekDays: [DPCalendarSpanRibbonDay]
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DPCalendarDayTile(
                day: day.day,
                weekdayIndex: weekdayIndex,
                dutyColor: dutyColor,
                isCurrentMonth: isCurrentMonth,
                isToday: isToday,
                hasHoliday: !holidays.isEmpty,
                highlight: isSelected ? DPColor.accent : nil,
                ribbonColumn: ribbonColumn,
                isLastRow: isLastRow
            ) {
                EmptyView()
            } content: {
                VStack(alignment: .leading, spacing: 0) {
                    DPCalendarSpanLaneStack(lanes: spanLanes, column: weekdayIndex) { placement in
                        spanRibbon(placement)
                    }
                    ForEach(Array(holidays.enumerated()), id: \.offset) { _, holiday in
                        Text(verbatim: holiday.dateName)
                            .font(DPFont.light(size: 10, relativeTo: .caption2))
                            .foregroundStyle(holiday.isHoliday
                                ? DPCalendarCellStyle.holidayForeground(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth)
                                : mutedInk)
                            .lineLimit(1)
                    }
                    // Every schedule is drawn; the tile grows instead of hiding any behind a count.
                    ForEach(Array(TeamCalendarCellSchedules.singleDay(schedules).enumerated()), id: \.offset) { index, schedule in
                        DPCalendarItemRow(showsRule: index > 0, rule: rule) {
                            Text(verbatim: schedule.content)
                                .font(DPFont.light(size: 10, relativeTo: .caption2))
                                .tracking(-0.3)
                                .foregroundStyle(ink)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        // The tile's own layer stays inside the button, so the button carries it into the grid.
        .zIndex(DPCalendarTileRing.zIndex(
            ring: DPCalendarTileRing(hasHighlight: isSelected),
            ribbonColumn: ribbonColumn,
            isToday: isToday
        ))
        .accessibilityLabel(Text(verbatim: "\(day.year)-\(day.month)-\(day.day)"))
    }

    private var ribbonColumn: Int? {
        DPCalendarSpanLanes.startsRibbon(spanLanes, column: weekdayIndex) ? weekdayIndex : nil
    }

    private func spanRibbon(_ placement: DPCalendarSpanLanes.Placement<TeamScheduleDTO>) -> some View {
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
            days: placement.columns.map { weekDays[$0] }
        ) {
            Text(verbatim: schedule.content)
        }
    }

    private var isToday: Bool {
        let today = CalendarDateSupport.calendar.dateComponents([.year, .month, .day], from: Date())
        return today.year == day.year && today.month == day.month && today.day == day.day
    }

    private var dutyColor: String? { duty?.dutyColor }
    private var isCurrentMonth: Bool { day.month == currentMonth }
    private var ink: Color {
        DPCalendarCellStyle.primaryForeground(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth)
    }
    private var mutedInk: Color {
        DPCalendarCellStyle.secondaryForeground(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth)
    }
    private var rule: Color {
        DPCalendarCellStyle.ruleColor(dutyColor: dutyColor, isCurrentMonth: isCurrentMonth)
    }
}

nonisolated private enum TeamScheduleField: Hashable, Sendable {
    case content
    case description
}

nonisolated private enum TeamScheduleDateField: Hashable, Sendable {
    case start
    case end
}

private struct TeamScheduleEditor: View {
    @ObservedObject var viewModel: TeamViewModel
    let maximumHeight: CGFloat
    @Binding var interaction: TeamModalInteractionState
    let dismiss: () -> Void
    @State private var draft: TeamScheduleDraft
    @State private var touchedFields = TeamTouchedFields<TeamScheduleField>()
    @State private var saveError: String?
    @State private var showsDiscardConfirmation = false
    @FocusState private var focusedField: TeamScheduleField?
    @State private var expandedDateField: TeamScheduleDateField?
    @ScaledMetric(relativeTo: .subheadline) private var rowLabelWidth =
        TeamScheduleEditorLayout.labelWidth(locale: AppLocalization.locale)
    @ScaledMetric(relativeTo: .body) private var dateRowHeight = CalendarVisualLogic.scheduleDateRowHeight
    private let initialDraft: TeamScheduleDraft

    init(
        viewModel: TeamViewModel,
        draft: TeamScheduleDraft,
        maximumHeight: CGFloat,
        interaction: Binding<TeamModalInteractionState>,
        dismiss: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.maximumHeight = maximumHeight
        _interaction = interaction
        self.dismiss = dismiss
        _draft = State(initialValue: draft)
        initialDraft = draft
    }

    var body: some View {
        DPModalPanel(
            maximumPanelHeight: maximumHeight,
            scrollTarget: expandedDateField.map(AnyHashable.init) ?? focusedField.map(AnyHashable.init)
        ) {
            editorHeader
        } content: {
            editorForm
        } footer: {
            editorFooter
        }
        .onAppear { updateInteractionState() }
        .onChange(of: draft) { _, _ in
            saveError = nil
            updateInteractionState()
        }
        .onChange(of: viewModel.isWorking) { _, _ in updateInteractionState() }
        .onChange(of: focusedField) { oldField, newField in
            touchedFields.focusChanged(from: oldField, to: newField)
        }
        // An outside tap closes an open date calendar before it asks to close the editor.
        .onChange(of: interaction.dismissRequestSerial) { _, _ in
            if expandedDateField != nil {
                expandedDateField = nil
            } else {
                requestDismiss()
            }
        }
        .teamDiscardConfirmation(isPresented: $showsDiscardConfirmation) {
            showsDiscardConfirmation = false
            dismiss()
        }
    }

    private var editorHeader: some View {
        DPModalHeader(
            Text(
                verbatim: teamLocalized(
                    TeamScheduleEditorCopy.titleKey(isEditing: initialDraft.id != nil)
                )
            ),
            isWorking: viewModel.isWorking,
            onClose: requestDismiss
        )
    }

    // The same label style, gap and date field as the personal schedule editor, so a team
    // schedule reads and edits like any other schedule.
    private var editorForm: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            formRow("team.view.schedule.form.contentLabel") {
                ZStack(alignment: .trailing) {
                    TextField(
                        teamLocalized("team.view.schedule.form.contentPlaceholder"),
                        text: $draft.content
                    )
                    .font(DPFont.light(size: 15, relativeTo: .body))
                    .focused($focusedField, equals: .content)
                    .padding(.trailing, 54)
                    .dpInputChrome(
                        isInvalid: touchedFields.showsInvalid(
                            .content,
                            isInvalid: draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        )
                    )
                    .onChange(of: draft.content) { _, value in
                        if value.count > 50 { draft.content = String(value.prefix(50)) }
                        touchedFields.edited(.content, value: value)
                    }
                    Text(verbatim: "\(draft.content.count)/50")
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textMuted)
                        .padding(.trailing, DPSpacing.compact)
                        .allowsHitTesting(false)
                }
            }
            .id(TeamScheduleField.content)
            formRow("team.view.schedule.form.descriptionLabel", alignment: .top) {
                VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                    TextField(
                        teamLocalized("team.view.schedule.form.descriptionPlaceholder"),
                        text: $draft.description,
                        axis: .vertical
                    )
                    .font(DPFont.light(size: 15, relativeTo: .body))
                    .lineLimit(2...4)
                    .focused($focusedField, equals: .description)
                    .dpInputChrome(isInvalid: draft.isDescriptionTooLong)
                    if draft.isDescriptionTooLong {
                        DPInlineErrorMessage(ScheduleDescriptionPolicy.lengthErrorMessage())
                    }
                }
            }
            .id(TeamScheduleField.description)
            formRow("team.view.schedule.form.startDate", alignment: .top) {
                dateField($draft.startDate, fieldKey: "team.view.schedule.form.startDate", field: .start)
            }
            .id(TeamScheduleDateField.start)
            formRow("team.view.schedule.form.endDate", alignment: .top) {
                dateField(
                    $draft.endDate,
                    fieldKey: "team.view.schedule.form.endDate",
                    field: .end,
                    mode: .range(anchor: startDay),
                    minimum: startDay
                )
            }
            .id(TeamScheduleDateField.end)
        }
        .padding(DPSpacing.compact)
        // An opening calendar needs the height the keyboard is holding.
        .onChange(of: expandedDateField) { _, field in
            if field != nil { focusedField = nil }
        }
        // Edits that move the start past the end carry the end along, as the personal editor does.
        .onChange(of: draft.startDate) { _, start in
            if draft.endDate < start { draft.endDate = start }
        }
    }

    private var startDay: DateOnly {
        ScheduleEditorTimePolicy.day(of: draft.startDate)
    }

    private func rowLabel(_ key: String, topPadding: CGFloat = 0) -> some View {
        Text(verbatim: teamLocalized(key))
            .font(DPFont.light(size: 13, relativeTo: .subheadline))
            .foregroundStyle(DPColor.textSecondary)
            .frame(width: rowLabelWidth, alignment: .leading)
            .padding(.top, topPadding)
    }

    private func formRow<Content: View>(
        _ key: String,
        alignment: VerticalAlignment = .center,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: alignment, spacing: DPSpacing.small) {
            rowLabel(key, topPadding: alignment == .top ? 10 : 0)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func dateField(
        _ selection: Binding<Date>,
        fieldKey: String,
        field: TeamScheduleDateField,
        mode: DPDateFieldMode = .single,
        minimum: DateOnly? = nil
    ) -> some View {
        DPDateField(
            value: dayBinding(selection),
            fieldName: teamLocalized(fieldKey),
            rowHeight: dateRowHeight,
            mode: mode,
            minimum: minimum,
            isReadOnly: viewModel.isWorking,
            locale: AppLocalization.locale,
            calendarLeadingBleed: CalendarVisualLogic.formRowContentInset(labelWidth: rowLabelWidth),
            expansion: expansion(of: field)
        )
    }

    /// Writing `false` only closes the field's own calendar, never one that has since taken over.
    private func expansion(of field: TeamScheduleDateField) -> Binding<Bool> {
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

    private var editorFooter: some View {
        VStack(spacing: DPSpacing.small) {
            if let saveError {
                DPInlineErrorMessage(saveError)
            }
            HStack(spacing: DPSpacing.small) {
                Button {
                    requestDismiss()
                } label: {
                    Text(verbatim: teamLocalized("team.common.cancel"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(viewModel.isWorking)
                Button {
                    guard draft.isValid, !viewModel.isWorking else { return }
                    saveError = nil
                    Task {
                        await viewModel.saveSchedule(draft)
                        if viewModel.showsError {
                            saveError = viewModel.takeInlineError()
                        }
                    }
                } label: {
                    Group {
                        if viewModel.isWorking {
                            ProgressView()
                                .tint(DPColor.textOnDark)
                        } else {
                            Text(verbatim: teamLocalized("team.common.save"))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(!draft.isValid || viewModel.isWorking)
            }
        }
        .padding(DPSpacing.compact)
    }

    private func updateInteractionState() {
        interaction.isDirty = draft != initialDraft
        interaction.isWorking = viewModel.isWorking
    }

    private func requestDismiss() {
        switch interaction.dismissDecision {
        case .blocked:
            return
        case .confirmDiscard:
            showsDiscardConfirmation = true
        case .dismiss:
            dismiss()
        }
    }
}

nonisolated enum TeamScheduleEditorLayout {
    /// The personal editor's English column is sized for "Attachments", a row this editor does
    /// not have. Its own longest label is "Details", so the column hugs that with the same few
    /// points of slack, which also leaves the title placeholder room to show in full.
    static func labelWidth(locale: Locale) -> CGFloat {
        locale.language.languageCode?.identifier == "ko"
            ? CalendarVisualLogic.formLabelWidth(locale: locale)
            : 48
    }
}

nonisolated enum TeamScheduleEditorCopy {
    static func titleKey(isEditing: Bool) -> String {
        isEditing ? "team.view.schedule.modal.titleEdit" : "team.view.schedule.modal.titleAdd"
    }
}

private struct TeamCreationView: View {
    nonisolated private enum Field: Hashable, Sendable {
        case name
        case description
    }

    @ObservedObject private var viewModel: TeamCreationViewModel
    @State private var name = ""
    @State private var description = ""
    @Binding private var isFinishing: Bool
    @State private var touchedFields = TeamTouchedFields<Field>()
    @FocusState private var focusedField: Field?

    let maximumHeight: CGFloat
    let dismiss: () -> Void
    let didCreate: @MainActor (TeamDTO) async -> Void

    init(
        viewModel: TeamCreationViewModel,
        maximumHeight: CGFloat,
        isFinishing: Binding<Bool>,
        dismiss: @escaping () -> Void,
        didCreate: @escaping @MainActor (TeamDTO) async -> Void
    ) {
        self.viewModel = viewModel
        self.maximumHeight = maximumHeight
        self._isFinishing = isFinishing
        self.dismiss = dismiss
        self.didCreate = didCreate
    }

    private var normalizedName: String {
        TeamCreationLogic.normalizedName(name)
    }

    private var normalizedDescription: String {
        TeamCreationLogic.normalizedDescription(description)
    }

    private var isNameCheckedForCurrentValue: Bool {
        viewModel.checkedName == normalizedName
    }

    private var canCheckName: Bool {
        TeamCreationLogic.isValidName(normalizedName)
            && !viewModel.isChecking
            && !viewModel.isCreating
            && !isFinishing
    }

    private var canCreate: Bool {
        TeamCreationLogic.isValidName(normalizedName)
            && TeamCreationLogic.isValidDescription(normalizedDescription)
            && isNameCheckedForCurrentValue
            && viewModel.nameCheckResult == .ok
            && !viewModel.isChecking
            && !viewModel.isCreating
            && !isFinishing
    }

    var body: some View {
        DPModalPanel(
            maximumPanelHeight: min(maximumHeight * 0.8, 620),
            scrollTarget: focusedField
        ) {
            header
        } content: {
            form
        } footer: {
            footer
        }
        .accessibilityIdentifier("team.create.form")
        .onChange(of: focusedField) { oldField, newField in
            touchedFields.focusChanged(from: oldField, to: newField)
        }
    }

    private var header: some View {
        DPModalHeader(
            Text("team.create.title", tableName: "Team"),
            isCloseDisabled: viewModel.isCreating || isFinishing,
            onClose: dismiss
        )
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: DPSpacing.medium) {
            VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                HStack(alignment: .firstTextBaseline) {
                    Text("team.create.name", tableName: "Team")
                        .font(DPTypography.label)
                    Spacer()
                    Text("team.create.nameLength", tableName: "Team")
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textMuted)
                }
                HStack(spacing: DPSpacing.extraSmall) {
                    TextField(
                        teamLocalized("team.create.namePlaceholder"),
                        text: $name
                    )
                    .focused($focusedField, equals: .name)
                    .textInputAutocapitalization(.sentences)
                    .autocorrectionDisabled()
                    .dpInputChrome(
                        isFocused: focusedField == .name,
                        isInvalid: touchedFields.showsInvalid(
                            .name,
                            isInvalid: !TeamCreationLogic.isValidName(normalizedName)
                        ),
                        isDisabled: viewModel.isCreating || isFinishing
                    )
                    .disabled(viewModel.isCreating || isFinishing)
                    .onChange(of: name) { _, value in
                        if value.count > TeamCreationLogic.maximumNameLength {
                            name = String(value.prefix(TeamCreationLogic.maximumNameLength))
                        }
                        touchedFields.edited(.name, value: value)
                        viewModel.invalidateNameCheck()
                    }

                    Button {
                        Task { await viewModel.checkName(name) }
                    } label: {
                        if viewModel.isChecking {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("team.create.checkName", tableName: "Team")
                        }
                    }
                    .buttonStyle(DPSecondaryButtonStyle())
                    .disabled(!canCheckName)
                    .accessibilityIdentifier("team.create.checkName")
                }
                .id(Field.name)

                if isNameCheckedForCurrentValue {
                    nameCheckMessage
                }
            }

            VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                HStack(alignment: .firstTextBaseline) {
                    Text("team.create.description", tableName: "Team")
                        .font(DPTypography.label)
                    Spacer()
                    Text(verbatim: "\(description.count)/\(TeamCreationLogic.maximumDescriptionLength)")
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textMuted)
                }
                TextEditor(text: $description)
                    .frame(minHeight: 88)
                    .focused($focusedField, equals: .description)
                    .dpInputChrome(
                        isFocused: focusedField == .description,
                        isInvalid: touchedFields.showsInvalid(
                            .description,
                            isInvalid: !TeamCreationLogic.isValidDescription(normalizedDescription)
                        ),
                        isDisabled: viewModel.isCreating || isFinishing
                    )
                    .disabled(viewModel.isCreating || isFinishing)
                    .overlay(alignment: .topLeading) {
                        if description.isEmpty {
                            Text("team.create.descriptionPlaceholder", tableName: "Team")
                                .font(DPTypography.body)
                                .foregroundStyle(DPColor.textPlaceholder)
                                .padding(.horizontal, DPChrome.inputHorizontalPadding)
                                .padding(.vertical, DPChrome.inputVerticalPadding)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: description) { _, value in
                        if value.count > TeamCreationLogic.maximumDescriptionLength {
                            description = String(value.prefix(TeamCreationLogic.maximumDescriptionLength))
                        }
                        touchedFields.edited(.description, value: value)
                        viewModel.clearError()
                    }
                .id(Field.description)
            }
        }
        .padding(DPSpacing.medium)
    }

    @ViewBuilder
    private var nameCheckMessage: some View {
        switch viewModel.nameCheckResult {
        case .ok:
            Text("team.create.nameAvailable", tableName: "Team")
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.success)
        case .duplicated:
            Text("team.create.nameDuplicated", tableName: "Team")
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.danger)
        case .tooShort:
            Text("team.create.nameTooShort", tableName: "Team")
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.warning)
        case .tooLong:
            Text("team.create.nameTooLong", tableName: "Team")
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.warning)
        case nil:
            EmptyView()
        }
    }

    private var footer: some View {
        VStack(spacing: DPSpacing.small) {
            if let errorMessage = viewModel.errorMessage {
                DPInlineErrorMessage(errorMessage)
            }
            HStack(spacing: DPSpacing.small) {
                Button {
                    dismiss()
                } label: {
                    Text("team.create.cancel", tableName: "Team")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(viewModel.isCreating || isFinishing)

                Button {
                    guard !isFinishing else { return }
                    isFinishing = true
                    Task {
                        guard let createdTeam = await viewModel.createTeam(
                            name: name,
                            description: description
                        ) else {
                            isFinishing = false
                            return
                        }
                        await didCreate(createdTeam)
                        dismiss()
                    }
                } label: {
                    Group {
                        if viewModel.isCreating {
                            ProgressView()
                                .tint(DPColor.textOnDark)
                        } else {
                            Text("team.create.submit", tableName: "Team")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(!canCreate)
                .accessibilityIdentifier("team.create.submit")
            }
        }
        .padding(DPSpacing.compact)
    }
}

nonisolated enum TeamVisualStyle {
    static func foregroundColor(on hex: String?) -> Color {
        isLightColor(hex) ? DPColor.textOnLight : DPColor.textOnDark
    }

    static func isLightColor(_ hex: String?) -> Bool {
        guard let hex else { return false }
        let value = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard value.count == 6, let number = UInt64(value, radix: 16) else { return false }
        let red = Double((number >> 16) & 0xff) / 255
        let green = Double((number >> 8) & 0xff) / 255
        let blue = Double(number & 0xff) / 255
        return (red * 0.299 + green * 0.587 + blue * 0.114) > 0.64
    }
}

/// Like the web, a duty nobody works that day gets no card: its header would sit over an
/// empty band.
nonisolated enum TeamShiftListPolicy {
    static func visibleShifts(_ shifts: [DutyByShiftDTO]) -> [DutyByShiftDTO] {
        shifts.filter { !$0.members.isEmpty }
    }
}

nonisolated struct TeamDutyTypeBadge: View {
    let name: String
    let color: String?
    let memberCount: Int?

    var body: some View {
        HStack {
            Text(verbatim: name)
                .font(DPTypography.bodyMedium)
                .foregroundStyle(TeamVisualStyle.foregroundColor(on: color))
            Spacer()
            if let memberCount {
                Text(verbatim: TeamLocalization.shiftMemberCount(memberCount))
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textOnLight)
                    .padding(.horizontal, DPSpacing.small)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.65))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("team.shift.memberCount")
            }
        }
        .padding(DPSpacing.compact)
        .background(Color(teamHex: color))
    }
}

private func teamSelectedDate(_ day: TeamDayDTO) -> String {
    TeamDisplayDate.day(year: day.year, month: day.month, day: day.day)
}

private func teamScheduleDateRange(_ schedule: TeamScheduleDTO) -> String {
    TeamDisplayDate.scheduleRange(
        start: schedule.startDateTime.rawValue,
        end: schedule.endDateTime.rawValue
    )
}

enum TeamMonthPickerCopy {
    static func labels(locale: Locale? = nil) -> DPMonthPickerModal.Labels {
        DPMonthPickerModal.Labels(
            title: teamLocalized("team.view.calendar.chooseMonth", locale: locale),
            cancel: teamLocalized("team.common.cancel", locale: locale),
            currentMonth: teamLocalized("team.view.calendar.thisMonth", locale: locale),
            month: { month in
                AppLocalization.format(
                    "team.view.calendar.monthShort",
                    table: "Team",
                    arguments: [month],
                    locale: locale
                )
            },
            previousYear: { _ in teamLocalized("team.view.calendar.previousYear", locale: locale) },
            nextYear: { _ in teamLocalized("team.view.calendar.nextYear", locale: locale) }
        )
    }
}

nonisolated enum TeamDisplayDate {
    static func day(
        year: Int,
        month: Int,
        day: Int,
        locale: Locale = AppLocalization.locale,
        timeZone: TimeZone = .current
    ) -> String {
        guard let date = date(year: year, month: month, day: day, timeZone: timeZone) else {
            return "\(year)-\(month)-\(day)"
        }
        return DPDisplayDateFormat.date(date, locale: locale, timeZone: timeZone)
    }

    /// Team schedules are whole days, so only the `yyyy-MM-dd` part of each timestamp is shown.
    static func scheduleRange(
        start: String,
        end: String,
        locale: Locale = AppLocalization.locale,
        timeZone: TimeZone = .current
    ) -> String {
        "\(displayDay(start, locale: locale, timeZone: timeZone)) – \(displayDay(end, locale: locale, timeZone: timeZone))"
    }

    private static func displayDay(_ timestamp: String, locale: Locale, timeZone: TimeZone) -> String {
        let prefix = String(timestamp.prefix(10))
        let parts = prefix.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = date(year: parts[0], month: parts[1], day: parts[2], timeZone: timeZone) else {
            return prefix
        }
        return DPDisplayDateFormat.date(date, locale: locale, timeZone: timeZone)
    }

    private static func date(year: Int, month: Int, day: Int, timeZone: TimeZone) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }
}

func teamLocalized(_ key: String, locale: Locale? = nil) -> String {
    AppLocalization.string(key, table: "Team", locale: locale)
}

nonisolated enum TeamLocalization {
    static func shortStandaloneWeekdaySymbols(locale: Locale? = nil) -> [String] {
        var calendar = Calendar.current
        calendar.locale = locale ?? AppLocalization.locale
        return calendar.shortStandaloneWeekdaySymbols
    }

    static func leaveTeamMessage(name: String, locale: Locale? = nil) -> String {
        AppLocalization.format(
            "team.view.leave.confirm",
            table: "Team",
            arguments: [name],
            locale: locale
        )
    }

    static func scheduleDeletionMessage(title: String, locale: Locale? = nil) -> String {
        AppLocalization.format(
            "team.view.schedule.deleteConfirm",
            table: "Team",
            arguments: [title],
            locale: locale
        )
    }

    static func shiftMemberCount(_ count: Int, locale: Locale? = nil) -> String {
        AppLocalization.format(
            "team.view.shift.memberCount",
            table: "Team",
            arguments: [Int64(count)],
            locale: locale
        )
    }
}

nonisolated enum TeamScheduleDeleteConfirmationPolicy {
    static func canSubmit(isDeleting: Bool) -> Bool {
        !isDeleting
    }

    static func canDismiss(isDeleting: Bool) -> Bool {
        !isDeleting
    }
}

extension Color {
    init(teamHex: String?) {
        guard let teamHex else {
            self = DPColor.accent
            return
        }
        let value = teamHex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard value.count == 6, let number = UInt64(value, radix: 16) else {
            self = DPColor.accent
            return
        }
        self = Color(
            red: Double((number >> 16) & 0xff) / 255,
            green: Double((number >> 8) & 0xff) / 255,
            blue: Double(number & 0xff) / 255
        )
    }
}
