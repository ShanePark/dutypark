import SwiftUI

func homeLocalized(_ key: String, locale: Locale? = nil) -> String {
    AppLocalization.string(key, table: "Home", locale: locale)
}

enum HomeFriendCardLayout {
    static let spacing: CGFloat = 10
    /// Rendering nothing would shorten the card; a written placeholder would read as a
    /// team name.
    static let blankLine = " "
    static let dragAutoScrollDuration: TimeInterval = 0.24
    static let dragAutoScrollInterval = Duration.milliseconds(280)

    nonisolated static func photoDiameter(contentWidth: CGFloat, textHeight: CGFloat) -> CGFloat {
        min(contentWidth * 0.45, textHeight)
    }

    static func teamLine(for team: String?) -> String {
        guard let team, !team.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return blankLine
        }
        return team
    }

    static func dutyLine(for duty: DutyDTO?, locale: Locale? = nil) -> String {
        guard let duty else { return homeLocalized("home.noDutyInfo", locale: locale) }
        guard let dutyType = duty.dutyType,
              !dutyType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return homeLocalized("home.offDuty", locale: locale)
        }
        return dutyType
    }
}

/// Laid out hidden under the spinner so the panels keep their height when data arrives. A
/// duty badge and no schedules is the most common loaded shape.
enum HomeLoadingPlaceholder {
    private static let duty = DutyDTO(
        year: 2000,
        month: 1,
        day: 1,
        dutyType: nil,
        dutyColor: nil,
        isOff: true,
        dutyTypeId: nil,
        source: .pattern
    )

    static let myDashboard = DashboardMyDetailDTO(
        member: MemberDTO(
            id: nil,
            name: "",
            email: nil,
            teamId: nil,
            team: nil,
            calendarVisibility: .friends,
            kakaoId: nil,
            naverId: nil,
            appleId: nil,
            hasPassword: false,
            hasProfilePhoto: false,
            profilePhotoVersion: 0
        ),
        duty: duty,
        schedules: []
    )

    static let friend = DashboardFriendDetailDTO(
        member: MemberPreviewDTO(
            id: nil,
            name: " ",
            teamId: nil,
            team: nil,
            hasProfilePhoto: false,
            profilePhotoVersion: 0
        ),
        duty: duty,
        schedules: [],
        isFamily: false,
        displayOrder: nil
    )
}

struct HomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var viewModel: HomeViewModel
    @State private var inlineFriendOrder: [MemberID]?
    @State private var draggedFriendID: MemberID?
    /// The card currently under the finger, used only by the press progress ring.
    @State private var pressedFriendID: MemberID?
    @State private var friendDragLocation: CGPoint?
    @State private var friendDragInitialLocation: CGPoint?
    @State private var friendDragPreviewSize: CGSize?
    @State private var friendDragGrabOffset: CGSize?
    @State private var friendDropTargets: [DPFriendDropTarget] = []
    @State private var friendGridFrame: CGRect = .zero
    @State private var friendDragOriginalOrder: [MemberID] = []
    @State private var pageViewport: CGRect = .zero
    @State private var friendDragAutoScrollDirection: HomeFriendGridAutoScrollDirection?
    @State private var friendDragAutoScrollTask: Task<Void, Never>?
    @State private var dragSuppressedFriendID: MemberID?
    @State private var isSavingFriendOrder = false
    @State private var showsFriendOrderError = false
    private let refreshID: Int
    private let onRoute: (HomeRoute) -> Void
    private let onProfilePhotoStateChanged: (Bool, Int64) -> Void
    private let onLoadSettled: () -> Void
    private let repository: any SocialRepository

    init(
        service: any HomeDashboardServing = HomeDashboardService(),
        repository: any SocialRepository = LiveSocialRepository(),
        refreshID: Int = 0,
        onRoute: @escaping (HomeRoute) -> Void = { _ in },
        onProfilePhotoStateChanged: @escaping (Bool, Int64) -> Void = { _, _ in },
        onLoadSettled: @escaping () -> Void = {}
    ) {
        _viewModel = StateObject(wrappedValue: HomeViewModel(service: service))
        self.repository = repository
        self.refreshID = refreshID
        self.onRoute = onRoute
        self.onProfilePhotoStateChanged = onProfilePhotoStateChanged
        self.onLoadSettled = onLoadSettled
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(spacing: DPSpacing.medium) {
                    myDashboardPanel
                    friendsDashboardPanel(scrollProxy)
                }
                .padding(DPSpacing.medium)
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                CGRect(origin: .zero, size: proxy.size).inset(by: UIEdgeInsets(
                    top: proxy.safeAreaInsets.top, left: 0,
                    bottom: proxy.safeAreaInsets.bottom, right: 0
                ))
            } action: { pageViewport = $0 }
        }
        .background(DPColor.backgroundSecondary)
        .task(id: refreshID) {
            if refreshID == 0 {
                await viewModel.loadIfNeeded()
            } else {
                await viewModel.refresh()
            }
            onLoadSettled()
        }
        .onChange(of: viewModel.myDashboard?.member) { _, member in
            guard let member else { return }
            onProfilePhotoStateChanged(member.hasProfilePhoto, member.profilePhotoVersion)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            pressedFriendID = nil
            if let draggedFriendID { cancelFriendDrag(draggedFriendID) }
        }
        .refreshable {
            await viewModel.refresh()
        }
        .coordinateSpace(name: HomeFriendDragCoordinateSpace.name)
        .onPreferenceChange(DPFriendDropTargetPreferenceKey.self) {
            friendDropTargets = $0
        }
        .scrollDisabled(draggedFriendID != nil)
        .dpDragFeedback(dragID: draggedFriendID)
        .dpDragRetargetFeedback(target: friendDragRetargetSlot)
        .overlay {
            if let draggedFriendID,
               let friendDragLocation,
               let friendDragPreviewSize,
               let friendDragGrabOffset,
               let friend = displayedFriends.first(where: { $0.member.id == draggedFriendID }) {
                HomeFriendCard(
                    friend: friend,
                    openCalendar: {},
                    consumeDragSuppression: { false }
                )
                .frame(width: friendDragPreviewSize.width, height: friendDragPreviewSize.height)
                .dpDragLift(tint: DPColor.accent, cornerRadius: DPRadius.large)
                .position(
                    x: friendDragLocation.x - friendDragGrabOffset.width,
                    y: friendDragLocation.y - friendDragGrabOffset.height
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .alert(
            Text("home.error.reorder", tableName: "Home"),
            isPresented: $showsFriendOrderError
        ) {
            Button {} label: {
                Text("home.action.ok", tableName: "Home")
            }
        }
        .accessibilityIdentifier("home.dashboard")
    }

    private var myDashboardPanel: some View {
        VStack(spacing: 0) {
            if let dashboard = viewModel.myDashboard {
                Button {
                    openCalendar(for: dashboard.member.id)
                } label: {
                    HStack(spacing: DPSpacing.compact) {
                        HomeAvatar(
                            memberId: dashboard.member.id,
                            name: dashboard.member.name,
                            hasProfilePhoto: dashboard.member.hasProfilePhoto,
                            profilePhotoVersion: dashboard.member.profilePhotoVersion,
                            size: 36
                        )
                        Text(dashboard.member.name)
                            .font(DPTypography.heading)
                            .foregroundStyle(DPColor.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        headerAction(Text("home.action.myCalendar", tableName: "Home"))
                    }
                    .padding(.horizontal, DPSpacing.medium)
                    .padding(.vertical, DPSpacing.extraSmall)
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                    .background(headerBackground)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    Text("home.action.myCalendar", tableName: "Home") + Text(" \(dashboard.member.name)")
                )
            } else {
                Label {
                    Text("home.myDashboard", tableName: "Home")
                        .font(DPTypography.heading)
                } icon: {
                    Image(systemName: "person.fill")
                }
                .foregroundStyle(DPColor.textPrimary)
                .padding(.horizontal, DPSpacing.medium)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .background(headerBackground)
            }

            Divider()
            Group {
                switch viewModel.myState {
                case .idle, .loading:
                    myDashboardContent(HomeLoadingPlaceholder.myDashboard)
                        .hidden()
                        .accessibilityHidden(true)
                        .overlay { loadingState }
                case .failed:
                    errorState(title: "home.error.my") {
                        await viewModel.retryMyDashboard()
                    }
                case .loaded(let dashboard):
                    myDashboardContent(dashboard)
                }
            }
        }
        .homeCard()
    }

    private var headerBackground: some View {
        LinearGradient(
            colors: [DPColor.accentSoft, DPColor.backgroundCard],
            startPoint: .leading, endPoint: .trailing
        )
    }

    private var actionColor: Color {
        colorScheme == .dark ? Color(red: 0.58, green: 0.74, blue: 1) : DPColor.accentHover
    }

    private func headerAction(_ label: Text) -> some View {
        HStack(spacing: DPSpacing.extraSmall) {
            label.font(DPFont.bold(size: 14, relativeTo: .subheadline))
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(actionColor)
        .multilineTextAlignment(.trailing)
        .layoutPriority(1)
    }

    private func dashboardRow<Left: View, Right: View>(_ left: Left, _ right: Right) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DPSpacing.small) {
                left
                Spacer(minLength: 0)
                right
            }
            VStack(alignment: .leading, spacing: DPSpacing.small) {
                left
                right
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func myDashboardContent(_ dashboard: DashboardMyDetailDTO) -> some View {
        let date = Label {
            Text(verbatim: DPDisplayDateFormat.date(Date.now))
        } icon: {
            Image(systemName: "calendar")
        }
        let duty = HStack(spacing: DPSpacing.small) {
            Text("home.duty", tableName: "Home")
            if let duty = dashboard.duty {
                DutyBadge(duty: duty)
            } else {
                Text("home.none", tableName: "Home")
            }
        }
        .font(DPTypography.label)
        .foregroundStyle(DPColor.textSecondary)

        let schedules = Label {
            Text("home.todaySchedules", tableName: "Home")
        } icon: {
            Image(systemName: "list.bullet.clipboard")
        }
        return VStack(alignment: .leading, spacing: DPSpacing.compact) {
            dashboardRow(date, duty)
            Divider()
            if dashboard.schedules.isEmpty {
                dashboardRow(schedules, Text("home.noSchedules", tableName: "Home")
                    .font(DPFont.light(size: 13, relativeTo: .footnote))
                    .foregroundStyle(DPColor.textSecondary))
            } else {
                schedules
                VStack(spacing: 0) {
                    ForEach(dashboard.schedules, id: \.id) { schedule in
                        HomeScheduleRow(schedule: schedule)
                        if schedule.id != dashboard.schedules.last?.id { Divider() }
                    }
                }
            }
        }
        .font(DPFont.light(size: 15, relativeTo: .subheadline))
        .foregroundStyle(DPColor.textPrimary)
        .padding(DPSpacing.medium)
    }

    private var friendColumns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: HomeFriendCardLayout.spacing),
            count: dynamicTypeSize.isAccessibilitySize ? 1 : 2
        )
    }

    private func friendsDashboardPanel(_ scrollProxy: ScrollViewProxy) -> some View {
        let count = viewModel.sortedFriends.count
        return VStack(spacing: 0) {
            Button {
                DPHapticCenter.shared.emit(.routine)
                onRoute(.friends)
            } label: {
                HStack(spacing: DPSpacing.small) {
                    Image(systemName: "person.2")
                    Text("home.friends", tableName: "Home")
                        .font(DPTypography.heading)
                    if count > 0 {
                        Text("\(count)")
                            .font(DPFont.bold(size: 13, relativeTo: .footnote))
                            .foregroundStyle(actionColor)
                            .padding(.horizontal, DPSpacing.small)
                            .padding(.vertical, 2)
                            .background(DPColor.accentSoft, in: Capsule())
                    }
                    Spacer(minLength: 0)
                    headerAction(Text("home.action.manageFriends", tableName: "Home"))
                }
                .foregroundStyle(DPColor.textPrimary)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("home.action.manageFriends", tableName: "Home"))
            .accessibilityValue(String(count))
            .accessibilityIdentifier("home.friends.total")

            Group {
                switch viewModel.friendsState {
                case .idle, .loading:
                    LazyVGrid(columns: friendColumns) {
                        HomeFriendCard(
                            friend: HomeLoadingPlaceholder.friend,
                            openCalendar: {},
                            consumeDragSuppression: { false }
                        )
                    }
                    .hidden()
                    .accessibilityHidden(true)
                    .overlay { loadingState }
                case .failed:
                    errorState(title: "home.error.friends") {
                        await viewModel.retryFriendsDashboard()
                    }
                case .loaded:
                    friendsDashboardContent(scrollProxy)
                }
            }
        }
    }

    @ViewBuilder
    private func friendsDashboardContent(_ scrollProxy: ScrollViewProxy) -> some View {
        if viewModel.sortedFriends.isEmpty {
            VStack(spacing: DPSpacing.compact) {
                Image(systemName: "person.2")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(DPColor.textMuted)
                Text("home.noFriends", tableName: "Home")
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DPSpacing.extraLarge)
            .padding(20)
            .accessibilityIdentifier("home.friends.empty")
        } else {
            friendsGrid(scrollProxy)
        }
    }

    private var displayedFriends: [DashboardFriendDetailDTO] {
        let friends = viewModel.sortedFriends
        guard let inlineFriendOrder else { return friends }
        let positions = Dictionary(
            uniqueKeysWithValues: inlineFriendOrder.enumerated().map { ($1, $0) }
        )
        return friends.sorted {
            positions[$0.member.id ?? -1, default: .max]
                < positions[$1.member.id ?? -1, default: .max]
        }
    }

    private func friendsGrid(_ scrollProxy: ScrollViewProxy) -> some View {
        LazyVGrid(columns: friendColumns, spacing: HomeFriendCardLayout.spacing) {
            ForEach(displayedFriends, id: \.member.id) { friend in
                HomeFriendCard(
                    friend: friend,
                    openCalendar: { openCalendar(for: friend.member.id) },
                    consumeDragSuppression: {
                        consumeDragSuppression(for: friend.member.id)
                    }
                )
                .id(friend.member.id ?? -1)
                .dpDragSourceSlot(
                    isLifted: draggedFriendID == friend.member.id,
                    tint: DPColor.accent,
                    cornerRadius: DPRadius.large
                )
                .background {
                    if let memberID = friend.member.id {
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: DPFriendDropTargetPreferenceKey.self,
                                value: [DPFriendDropTarget(
                                    memberID: memberID,
                                    frame: proxy.frame(in: .named(HomeFriendDragCoordinateSpace.name))
                                )]
                            )
                        }
                    }
                }
                .modifier(friendReorderGesture(friend) { memberID, direction in
                    withAnimation(.smooth(
                        duration: HomeFriendCardLayout.dragAutoScrollDuration,
                        extraBounce: 0
                    )) {
                        scrollProxy.scrollTo(
                            memberID,
                            anchor: direction == .forward ? .bottom : .top
                        )
                    }
                })
                .dpPressProgress(
                    isPressing: pressedFriendID == friend.member.id,
                    isDragging: draggedFriendID == friend.member.id,
                    tint: DPColor.accent
                )
                .accessibilityActions {
                    ForEach(accessibleFriendMoves(friend), id: \.offset) { move in
                        Button(homeLocalized(move.key)) {
                            guard let memberID = friend.member.id else { return }
                            moveFriend(memberID: memberID, to: move.destinationIndex)
                        }
                    }
                }
            }
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named(HomeFriendDragCoordinateSpace.name))
        } action: { friendGridFrame = $0 }
    }

    private var friendDragRetargetSlot: Int? {
        guard let draggedFriendID, let inlineFriendOrder else { return nil }
        return inlineFriendOrder.firstIndex(of: draggedFriendID)
    }

    private func isFriendReorderEnabled(
        _ friend: DashboardFriendDetailDTO
    ) -> Bool {
        !isSavingFriendOrder
            && friend.member.id != nil
            && displayedFriends.count >= 2
    }

    private func accessibleFriendMoves(
        _ friend: DashboardFriendDetailDTO
    ) -> [HomeFriendAccessibleMove] {
        guard isFriendReorderEnabled(friend),
              let memberID = friend.member.id else { return [] }
        let friendIDs = displayedFriends.compactMap(\.member.id)
        guard let index = friendIDs.firstIndex(of: memberID) else { return [] }

        var moves: [HomeFriendAccessibleMove] = []
        if index > 0 {
            moves.append(.init(offset: -1, destinationIndex: index - 1, key: "home.action.moveUp"))
        }
        if index < friendIDs.count - 1 {
            moves.append(.init(offset: 1, destinationIndex: index + 1, key: "home.action.moveDown"))
        }
        return moves
    }

    private func friendReorderGesture(
        _ friend: DashboardFriendDetailDTO,
        scrollTo: @escaping (MemberID, HomeFriendGridAutoScrollDirection) -> Void
    ) -> DPFriendReorderGesture {
        DPFriendReorderGesture(
            isEnabled: isFriendReorderEnabled(friend),
            coordinateSpaceName: HomeFriendDragCoordinateSpace.name,
            onPressBegan: {
                guard let memberID = friend.member.id else { return }
                pressedFriendID = memberID
            },
            onPressEnded: {
                guard pressedFriendID == friend.member.id else { return }
                pressedFriendID = nil
            },
            onBegan: { location in
                guard let memberID = friend.member.id else { return }
                updateFriendDrag(memberID: memberID, location: location, scrollTo: scrollTo)
            },
            onChanged: { location in
                guard let memberID = friend.member.id else { return }
                updateFriendDrag(memberID: memberID, location: location, scrollTo: scrollTo)
            },
            onEnded: { _ in finishFriendDrag(friend.member.id) },
            onCancelled: {
                guard let memberID = friend.member.id else { return }
                cancelFriendDrag(memberID)
            }
        )
    }

    private func cancelFriendDrag(_ memberID: MemberID) {
        guard DPFriendLiveOrder.cancel(memberID, draggedID: draggedFriendID, inlineOrder: &inlineFriendOrder) else { return }
        clearFriendDrag()
        scheduleDragSuppressionReset(for: memberID)
    }

    /// A completed drag can otherwise be interpreted as the tap that opens the
    /// friend's calendar.
    private func consumeDragSuppression(for memberID: MemberID?) -> Bool {
        guard let memberID, dragSuppressedFriendID == memberID else { return false }
        dragSuppressedFriendID = nil
        return true
    }

    private func scheduleDragSuppressionReset(for memberID: MemberID) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if dragSuppressedFriendID == memberID {
                dragSuppressedFriendID = nil
            }
        }
    }

    private func updateFriendDrag(
        memberID: MemberID,
        location: CGPoint,
        scrollTo: @escaping (MemberID, HomeFriendGridAutoScrollDirection) -> Void
    ) {
        guard !isSavingFriendOrder else { return }
        if draggedFriendID != memberID {
            let ids = displayedFriends.compactMap(\.member.id)
            guard ids.contains(memberID) else { return }
            inlineFriendOrder = ids
            draggedFriendID = memberID
            dragSuppressedFriendID = memberID
            friendDragInitialLocation = location
            friendDragOriginalOrder = ids
            if let frame = friendDropTargets.last(where: { $0.memberID == memberID })?.frame {
                friendDragPreviewSize = frame.size
                friendDragGrabOffset = CGSize(
                    width: location.x - frame.midX,
                    height: location.y - frame.midY
                )
            }
        }
        friendDragLocation = location
        retargetFriendDrag(memberID)
        let autoScrollDirection = friendDragInitialLocation.flatMap { initialLocation in
            HomeFriendGridDragPolicy.autoScrollDirection(
                location: location,
                initialLocation: initialLocation,
                viewport: pageViewport,
                minimumMovement: DPFriendDragLayout.activationDistance
            )
        }
        updateFriendAutoScroll(
            direction: autoScrollDirection,
            memberID: memberID,
            scrollTo: scrollTo
        )
    }

    private func retargetFriendDrag(_ memberID: MemberID) {
        guard let previewFrame = currentFriendPreviewFrame() else { return }
        let nextOrder = HomeFriendGridDragPolicy.reordered(
            friendDragOriginalOrder,
            draggedID: memberID,
            previewFrame: previewFrame,
            grid: friendGridFrame,
            columns: friendColumns.count,
            spacing: HomeFriendCardLayout.spacing
        )
        guard nextOrder != inlineFriendOrder else { return }
        withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
            inlineFriendOrder = nextOrder
        }
    }

    private func updateFriendAutoScroll(
        direction: HomeFriendGridAutoScrollDirection?,
        memberID: MemberID,
        scrollTo: @escaping (MemberID, HomeFriendGridAutoScrollDirection) -> Void
    ) {
        guard direction != friendDragAutoScrollDirection else { return }
        friendDragAutoScrollTask?.cancel()
        friendDragAutoScrollTask = nil
        friendDragAutoScrollDirection = direction

        guard let direction, let cardHeight = friendDragPreviewSize?.height else { return }

        friendDragAutoScrollTask = Task { @MainActor in
            while !Task.isCancelled,
                  draggedFriendID == memberID,
                  friendDragAutoScrollDirection == direction,
                  let target = HomeFriendGridDragPolicy.scrollTarget(
                    order: inlineFriendOrder ?? friendDragOriginalOrder,
                    direction: direction,
                    viewport: pageViewport,
                    grid: friendGridFrame,
                    cardHeight: cardHeight,
                    columns: friendColumns.count,
                    spacing: HomeFriendCardLayout.spacing
                  ) {
                scrollTo(target, direction)
                try? await Task.sleep(for: HomeFriendCardLayout.dragAutoScrollInterval)
                guard !Task.isCancelled, draggedFriendID == memberID else { return }
                retargetFriendDrag(memberID)
            }
        }
    }

    private func friendPreviewFrame(
        location: CGPoint,
        previewSize: CGSize,
        grabOffset: CGSize
    ) -> CGRect {
        CGRect(
            x: location.x - grabOffset.width - previewSize.width / 2,
            y: location.y - grabOffset.height - previewSize.height / 2,
            width: previewSize.width,
            height: previewSize.height
        )
    }

    private func currentFriendPreviewFrame() -> CGRect? {
        guard let location = friendDragLocation,
              let previewSize = friendDragPreviewSize,
              let grabOffset = friendDragGrabOffset else { return nil }
        return friendPreviewFrame(
            location: location,
            previewSize: previewSize,
            grabOffset: grabOffset
        )
    }

    private func finishFriendDrag(_ memberID: MemberID?) {
        guard scenePhase == .active, let memberID, draggedFriendID == memberID else { return }
        let finalOrder = inlineFriendOrder
        clearFriendDrag()
        scheduleDragSuppressionReset(for: memberID)
        guard let finalOrder,
              finalOrder != viewModel.sortedFriends.compactMap(\.member.id) else {
            inlineFriendOrder = nil
            return
        }
        saveFriendOrder(finalOrder)
    }

    private func moveFriend(memberID: MemberID, to destinationIndex: Int) {
        guard !isSavingFriendOrder else { return }
        var ids = displayedFriends.compactMap(\.member.id)
        guard let sourceIndex = ids.firstIndex(of: memberID), sourceIndex != destinationIndex else { return }
        ids.remove(at: sourceIndex)
        ids.insert(memberID, at: min(max(0, destinationIndex), ids.count))
        withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
            inlineFriendOrder = ids
        }
        saveFriendOrder(ids)
    }

    private func saveFriendOrder(_ memberIDs: [MemberID]) {
        guard !isSavingFriendOrder else { return }
        let currentIDs = viewModel.sortedFriends.compactMap(\.member.id)
        guard memberIDs.count == currentIDs.count,
              Set(memberIDs) == Set(currentIDs) else {
            inlineFriendOrder = nil
            return
        }

        let previousDashboard = viewModel.friendsDashboard
        viewModel.setFriendOrder(memberIDs)
        isSavingFriendOrder = true
        Task { @MainActor in
            defer { isSavingFriendOrder = false }
#if DEBUG
            if isUITesting {
                withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
                    inlineFriendOrder = nil
                }
                return
            }
#endif
            do {
                try await repository.updateFriendOrder(memberIDs)
                DPHapticCenter.shared.emit(.success)
            } catch {
                viewModel.replaceFriendsDashboardForMutation(previousDashboard)
                showsFriendOrderError = true
                DPHapticCenter.shared.emit(.error)
            }
            withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
                inlineFriendOrder = nil
            }
        }
    }

    private func clearFriendDrag() {
        friendDragAutoScrollTask?.cancel()
        friendDragAutoScrollTask = nil
        friendDragAutoScrollDirection = nil
        draggedFriendID = nil
        friendDragLocation = nil
        friendDragInitialLocation = nil
        friendDragPreviewSize = nil
        friendDragGrabOffset = nil
        friendDragOriginalOrder = []
        pressedFriendID = nil
    }

    private var loadingState: some View {
        VStack(spacing: DPSpacing.small) {
            ProgressView()
                .tint(DPColor.textPrimary)
            Text("home.loading", tableName: "Home")
                .font(DPTypography.label)
                .foregroundStyle(DPColor.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DPSpacing.large)
        .accessibilityIdentifier("home.loading")
    }

    private func errorState(
        title: LocalizedStringKey,
        retry: @escaping () async -> Void
    ) -> some View {
        VStack(spacing: DPSpacing.medium) {
            Image(systemName: "exclamationmark.triangle")
                .font(.title)
                .foregroundStyle(DPColor.danger)
            Text(title, tableName: "Home")
                .font(DPTypography.heading)
                .multilineTextAlignment(.center)
                .foregroundStyle(DPColor.textPrimary)
            Text("home.error.message", tableName: "Home")
                .font(DPTypography.label)
                .multilineTextAlignment(.center)
                .foregroundStyle(DPColor.textSecondary)
            Button {
                Task { await retry() }
            } label: {
                Text("home.retry", tableName: "Home")
            }
            .buttonStyle(DPPrimaryButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DPSpacing.large)
        .accessibilityIdentifier("home.error")
    }

    private func openCalendar(for memberId: MemberID?) {
        guard let memberId else { return }
        DPHapticCenter.shared.emit(.routine)
        onRoute(.memberCalendar(memberId))
    }

#if DEBUG
    private var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("-ui-testing-authenticated")
    }
#endif
}

private struct HomeScheduleRow: View {
    let schedule: ScheduleDTO

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DPSpacing.small) {
            Text(schedule.homeDisplayContent)
                .font(DPTypography.body)
                .foregroundStyle(DPColor.textPrimary)
                .lineLimit(1)
            Spacer(minLength: DPSpacing.small)
            if let time = schedule.displayTime {
                Text(time)
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textMuted)
            }
        }
        .padding(.vertical, 6)
    }
}

/// Places a round photo beside the text. The text alone sets the height; each of its lines
/// is limited to one, so that height does not depend on the width.
private struct HomeFriendCardColumns: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: textHeight(of: subviews[1], width: width))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let diameter = HomeFriendCardLayout.photoDiameter(
            contentWidth: bounds.width,
            textHeight: textHeight(of: subviews[1], width: bounds.width)
        )
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: diameter, height: diameter)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + diameter + spacing, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: max(0, bounds.width - diameter - spacing), height: nil)
        )
    }

    private func textHeight(of text: LayoutSubview, width: CGFloat) -> CGFloat {
        text.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }
}

private struct HomeFriendCard: View {
    let friend: DashboardFriendDetailDTO
    let openCalendar: () -> Void
    let consumeDragSuppression: () -> Bool

    var body: some View {
        HomeFriendCardColumns(spacing: DPSpacing.small) {
            GeometryReader { proxy in
                DPProfileAvatar(
                    memberID: friend.member.id,
                    hasProfilePhoto: friend.member.hasProfilePhoto,
                    profilePhotoVersion: friend.member.profilePhotoVersion,
                    size: proxy.size
                )
                .overlay { Circle().stroke(DPColor.borderPrimary) }
            }
            .accessibilityHidden(true)

            VStack(spacing: DPSpacing.small) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DPSpacing.extraSmall) {
                        DPFittedMemberName(name: friend.member.name)
                            .font(DPFont.bold(size: 15, relativeTo: .subheadline))
                            .foregroundStyle(DPColor.textPrimary)
                            .lineLimit(1)
                        if friend.isFamily {
                            Image(systemName: "house.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(DPColor.warning)
                                .accessibilityLabel(Text("home.family", tableName: "Home"))
                        }
                    }
                    Text(HomeFriendCardLayout.teamLine(for: friend.member.team))
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HomeFriendDutyBadge(duty: friend.duty)
            }
        }
        .padding(.vertical, 11)
        .padding(.horizontal, DPSpacing.small)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !consumeDragSuppression() else { return }
            openCalendar()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home.friend.\(friend.member.id ?? -1)")
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.large))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.large)
                .stroke(DPColor.borderPrimary)
        }
        .shadow(color: Color.black.opacity(0.05), radius: 2, y: 1)
        .accessibilityHint(Text("home.openCalendar", tableName: "Home"))
    }
}

/// Single-line badges keep every card the same height.
private struct HomeFriendDutyBadge: View {
    let duty: DutyDTO?

    var body: some View {
        Text(HomeFriendCardLayout.dutyLine(for: duty))
            .font(DPFont.bold(size: 13, relativeTo: .footnote))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, duty == nil ? 2 : 6)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, minHeight: 26)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.compact))
            .accessibilityLabel(
                Text("home.duty", tableName: "Home")
                    + Text(" \(HomeFriendCardLayout.dutyLine(for: duty))")
            )
    }

    private var parsedColor: HomeHexColor? {
        duty.flatMap { HomeHexColor($0.dutyColor) }
    }

    private var background: Color {
        guard duty != nil else { return DPColor.backgroundTertiary }
        return parsedColor?.color ?? DPColor.dutyFallback
    }

    private var foreground: Color {
        guard duty != nil else { return DPColor.textSecondary }
        return parsedColor?.isLight == true ? Color.black : Color.white
    }
}

private struct DutyBadge: View {
    let duty: DutyDTO

    var body: some View {
        Text(duty.displayName)
            .font(DPFont.bold(size: 14, relativeTo: .subheadline))
            .foregroundStyle(parsedColor?.isLight == true ? Color.black : Color.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 2)
            .background(parsedColor?.color ?? DPColor.dutyFallback)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.compact))
    }

    private var parsedColor: HomeHexColor? {
        HomeHexColor(duty.dutyColor)
    }
}

private struct HomeAvatar: View {
    let memberId: MemberID?
    let name: String
    let hasProfilePhoto: Bool
    let profilePhotoVersion: Int64
    let size: CGFloat

    var body: some View {
        DPProfileAvatar(
            memberID: memberId,
            hasProfilePhoto: hasProfilePhoto,
            profilePhotoVersion: profilePhotoVersion,
            size: size
        )
        .overlay { Circle().stroke(DPColor.borderPrimary, lineWidth: 2) }
        .accessibilityLabel(name)
    }
}

private struct HomeHexColor {
    let red: Int
    let green: Int
    let blue: Int

    init?(_ value: String?) {
        guard var value else { return nil }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") {
            value.removeFirst()
        }
        guard value.count == 6, let rgb = Int(value, radix: 16) else { return nil }
        red = (rgb >> 16) & 0xFF
        green = (rgb >> 8) & 0xFF
        blue = rgb & 0xFF
    }

    var color: Color {
        Color(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }

    var isLight: Bool {
        (red * 299 + green * 587 + blue * 114) > 186_000
    }
}

private extension ScheduleDTO {
    var homeDisplayContent: String {
        var text = content
        if totalDays > 1 {
            text += " (\(daysFromStart)/\(totalDays))"
        }
        if isTagged {
            text += " (by \(owner))"
        }
        return text
    }

    var displayTime: String? {
        let value = startDateTime.rawValue
        guard value.count >= 16,
              String(value.prefix(10)) == curDate.rawValue
        else {
            return nil
        }
        let start = value.index(value.startIndex, offsetBy: 11)
        let end = value.index(start, offsetBy: 5)
        let time = String(value[start..<end])
        return time == "00:00" ? nil : time
    }
}

private extension DutyDTO {
    var displayName: String {
        guard let dutyType, !dutyType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return homeLocalized("home.offDuty")
        }
        return dutyType
    }
}

private extension View {
    func homeCard() -> some View {
        background(DPColor.backgroundCard)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.extraLarge))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.extraLarge)
                    .stroke(DPColor.borderPrimary)
            }
            .shadow(color: Color.black.opacity(0.05), radius: 3, y: 1)
    }
}

private nonisolated enum HomeFriendDragCoordinateSpace {
    static let name = "home-friend-drag"
}

private struct HomeFriendAccessibleMove {
    let offset: Int
    let destinationIndex: Int
    let key: String
}
