import SwiftUI

@MainActor
enum RootAuthenticatedStartupAction {
    static func perform(
        isOffline: Bool = false,
        startPolling: () -> Void,
        refreshNotifications: () async -> Void,
        activatePush: () async -> Void,
        consumePendingPush: () async -> Void,
        consumePendingDestination: () -> Void
    ) async {
        guard !isOffline else { return }
        startPolling()
        await refreshNotifications()
        await activatePush()
        await consumePendingPush()
        consumePendingDestination()
    }
}

@MainActor
enum RootSceneLifecycleAction {
    static func perform(
        isActive: Bool,
        isNetworkAvailable: Bool = true,
        setNotificationForeground: (Bool) async -> Void,
        refreshHome: () -> Void,
        refreshConsent: () -> Void,
        resumePush: () async -> Void,
        consumePendingPush: () async -> Void
    ) async {
        // Going foreground refreshes notifications. Stay false while offline so scene
        // activation cannot create a request storm.
        await setNotificationForeground(isActive && isNetworkAvailable)
        guard isActive, isNetworkAvailable else { return }
        refreshHome()
        refreshConsent()
        await resumePush()
        await consumePendingPush()
    }
}

/// The path monitor only permits an attempt; `revalidate` decides whether the server
/// session is actually alive.
@MainActor
enum RootConnectivityRecoveryAction {
    static func perform(
        networkStatus: OfflineNetworkStatus,
        availability: () -> SessionAvailability,
        revalidate: () async -> Void,
        startOnlineWork: () async -> Void
    ) async {
        guard networkStatus.isSatisfied else { return }
        if availability().isOffline {
            await revalidate()
        }
        guard !availability().isOffline else { return }
        await startOnlineWork()
    }
}

nonisolated enum RootOfflineDefaultTabPolicy {
    static func selectedTab(
        availability: SessionAvailability,
        current: AppTab,
        hasApplied: Bool
    ) -> AppTab {
        guard !hasApplied, availability.isOffline else { return current }
        return .calendar
    }
}

@MainActor
enum RootPendingPushAction {
    static func perform(
        isAuthenticated: Bool,
        isOnline: Bool,
        isActive: Bool,
        consume: () -> NotificationID?,
        showNotificationCenter: (NotificationID) -> Void
    ) async {
        guard isAuthenticated, isOnline, isActive else { return }
        guard let notificationID = consume() else { return }
        showNotificationCenter(notificationID)
    }
}

@MainActor
enum RootPendingDestinationAction {
    static func perform(
        consume: () -> URL?,
        open: (URL) -> Bool,
        showUnsupported: () -> Void
    ) {
        guard let destination = consume() else { return }
        guard !open(destination), RootNavigationPolicy.isFirstPartyWebURL(destination) else {
            return
        }
        showUnsupported()
    }
}

struct RootNotificationDropdownReadPolicy {
    private var shouldMarkAllAsReadOnClose = false

    mutating func prepareForOpen() {
        shouldMarkAllAsReadOnClose = false
    }

    mutating func finishLoading(didLoad: Bool, isPresented: Bool, hasUnread: Bool) {
        shouldMarkAllAsReadOnClose = didLoad && isPresented && hasUnread
    }

    /// An admin acting as a managed account only looks at that member's notifications,
    /// so closing must leave them unread; tapping one or "mark all read" still reads them.
    mutating func consumeClose(isActingAsManagedAccount: Bool) -> Bool {
        defer { shouldMarkAllAsReadOnClose = false }
        return shouldMarkAllAsReadOnClose && !isActingAsManagedAccount
    }
}

struct RootNotificationDropdownSwipePolicy {
    static let minimumVerticalTranslation: CGFloat = 60

    static func followOffset(translation: CGSize) -> CGFloat {
        min(translation.height, 0)
    }

    static func shouldDismiss(translation: CGSize) -> Bool {
        translation.height < -minimumVerticalTranslation &&
            abs(translation.height) > abs(translation.width)
    }
}

struct RootHomeRefreshPolicy {
    static let minimumAutomaticInterval: TimeInterval = 5

    private var lastAutomaticRefreshAt: Date?

    init(initialRefreshAt: Date? = nil) {
        lastAutomaticRefreshAt = initialRefreshAt
    }

    mutating func shouldRefreshAutomatically(at now: Date = Date()) -> Bool {
        if let lastAutomaticRefreshAt,
           now.timeIntervalSince(lastAutomaticRefreshAt) < Self.minimumAutomaticInterval {
            return false
        }
        lastAutomaticRefreshAt = now
        return true
    }
}

struct RootTabView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: SessionStore
    @StateObject private var notifications = NotificationStore()
    @StateObject private var pushCenter = NotificationPushCenter.shared
    @StateObject private var offlineNetworkMonitor = OfflineNetworkMonitor.shared
    @StateObject private var offlineSyncCoordinator = OfflineSyncCoordinator.shared
    @State private var selectedTab = AppTab.home
    @State private var didApplyOfflineDefaultTab = false
    @State private var didStartOnlineWork = false
    @State private var isRecoveringConnectivity = false
    @State private var homeRefreshID = 0
    @State private var homeRefreshPolicy = RootHomeRefreshPolicy(initialRefreshAt: Date())
    @State private var homePath: [HomeDestination] = []
    @State private var calendarPath: [MemberCalendarRoute] = []
    // Not observed: the calendar's own updates must not redraw every tab.
    @State private var calendarModel = CalendarViewModel()
    @State private var calendarCurrentMonthRequestID = 0
    @State private var calendarDataRefreshRequestID = 0
    @State private var teamPath: [MemberCalendarRoute] = []
    @State private var teamRefreshRequestID = 0
    @State private var morePath: [MoreDestination] = []
    @State private var todoTarget: TodoID?
    @State private var settingsDestination: SettingsDestination?
    @State private var supportPresentationID = 0
    // Bumped so the cached "more" tab avatar is refetched after a photo change.
    @State private var profilePhotoVersion: Int64 = 0
    // Nil until Home or My Info publishes the full member: the auth status carries no
    // profile-photo metadata.
    @State private var hasProfilePhoto: Bool?
    @State private var showsNotifications = false
    @State private var notificationTargetID: NotificationID?
    @State private var notificationDropdownReadPolicy = RootNotificationDropdownReadPolicy()
    @State private var showsUnsupportedLink = false
    @State private var showsLogoutConfirmation = false
    @State private var isLoggingOut = false

    var body: some View {
        // Not `safeAreaInset`: the tabs' UIKit navigation bars do not adopt an inset
        // applied outside the `TabView`, so the banner would paint on top of the header.
        VStack(spacing: 0) {
            if authenticatedMember?.isImpersonating == true {
                ImpersonationBanner()
            }
            rootContent
        }
        .tint(DPColor.accent)
        .environment(\.dpAccountProfilePhoto, hasProfilePhoto.map {
            DPAccountProfilePhoto(hasProfilePhoto: $0, profilePhotoVersion: profilePhotoVersion)
        })
    }

    private var rootContent: some View {
        ZStack(alignment: .topTrailing) {
            TabView(selection: tabSelection) {
                homeTab
                primaryTab(.calendar, path: $calendarPath, showsNavigationBar: true) {
                    CalendarView(
                        model: calendarModel,
                        currentMonthRequestID: calendarCurrentMonthRequestID,
                        dataRefreshRequestID: calendarDataRefreshRequestID,
                        onOpenTeam: openTeam
                    )
                        .navigationDestination(for: MemberCalendarRoute.self) { route in
                            memberCalendar(route)
                        }
                }
                // The status selector heads the board and adding lives on each column, so
                // an empty navigation bar would only push the board down.
                primaryTab(.todo) {
                    TodoView(initialTodoID: todoTarget) {
                        todoTarget = nil
                    }
                }
                primaryTab(.team, path: $teamPath, showsNavigationBar: true) {
                    if session.availability.isOffline {
                        RootOnlineRequiredView(feature: .team)
                    } else {
                        TeamView(
                            refreshRequestID: teamRefreshRequestID,
                            onOpenCalendar: openMemberCalendar
                        )
                            .navigationDestination(for: MemberCalendarRoute.self) { route in
                                memberCalendar(route)
                            }
                    }
                }
                primaryTab(.more, path: $morePath) {
                    MoreView(
                        profile: moreProfile,
                        onOpenMyInfo: openMyInfo,
                        onSelect: openMoreMenuItem
                    )
                    .navigationDestination(for: MoreDestination.self) { destination in
                        moreDestinationView(destination)
                    }
                }
            }
            .accessibilityIdentifier("primary.tabbar")

            if showsNotifications {
                notificationDropdownLayer
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: showsNotifications)
        .fullScreenCover(
            isPresented: Binding(
                get: { showsLogoutConfirmation },
                set: { isPresented in
                    if !isPresented,
                       RootLogoutConfirmationPolicy.canDismiss(isLoggingOut: isLoggingOut) {
                        showsLogoutConfirmation = false
                    }
                }
            )
        ) {
            DPModalOverlay(
                maximumContentWidth: DPConfirmationPanel.maximumWidth,
                onDismiss: { showsLogoutConfirmation = false },
                canDismiss: RootLogoutConfirmationPolicy.canDismiss(isLoggingOut: isLoggingOut),
                onDismissRequest: { _ in
                    guard RootLogoutConfirmationPolicy.canDismiss(isLoggingOut: isLoggingOut)
                    else { return }
                    showsLogoutConfirmation = false
                    DPHapticCenter.shared.emit(.routine)
                },
                // Confirmation buttons already acknowledge their press. Backdrop and
                // VoiceOver dismissal requests emit the routine event above instead.
                dismissHaptic: nil
            ) { availableSize, dismiss in
                DPConfirmationPanel(
                    title: SettingsLocalization.string("settings.logout.confirmTitle"),
                    message: SettingsLocalization.string("settings.logout.confirmMessage"),
                    confirmTitle: SettingsLocalization.string("settings.logout"),
                    cancelTitle: SettingsLocalization.string("settings.action.cancel"),
                    isDestructive: true,
                    isWorking: isLoggingOut,
                    maximumHeight: availableSize.height,
                    cancel: dismiss,
                    confirm: { logout(dismiss: dismiss) }
                )
            }
            .interactiveDismissDisabled(isLoggingOut)
        }
        .task {
            offlineNetworkMonitor.start()
            applyOfflineDefaultTabIfNeeded()
            await startOnlineWorkIfAllowed()
            await publishOfflineWidgetCacheIfAllowed()
            await recoverConnectivityIfReachable()
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui-testing-show-notifications"),
               ProcessInfo.processInfo.arguments.contains("-ui-testing-notification-fixture") {
                showsNotifications = true
            }
#endif
        }
        .task {
            guard configureUnopenedCalendar() else { return }
            await calendarModel.showCachedMonth()
        }
        .onDisappear {
            notifications.stopPolling()
            offlineSyncCoordinator.cancelAll()
            calendarModel.invalidatePreload()
        }
        // The member's team may have changed; the calendar reloads it once it is opened.
        .onChange(of: session.state) { _, _ in
            calendarModel.invalidatePreload()
        }
        .onChange(of: scenePhase) { _, phase in
            Task {
                await RootSceneLifecycleAction.perform(
                    isActive: phase == .active,
                    isNetworkAvailable: session.availability == .online
                        && offlineNetworkMonitor.status != .unsatisfied,
                    setNotificationForeground: {
                        await notifications.setForeground($0)
                    },
                    refreshHome: refreshHomeIfStale,
                    refreshConsent: refreshConsentIfNeeded,
                    resumePush: {
                        await APNsRegistrationManager.shared.resumeRegistration()
                    },
                    consumePendingPush: { await openPendingPushIfNeeded() }
                )
                guard phase == .active else { return }
                await recoverConnectivityIfReachable()
            }
        }
        .onChange(of: offlineNetworkMonitor.status) { _, status in
            guard status == .satisfied else { return }
            Task { await recoverConnectivityIfReachable() }
        }
        .onChange(of: session.availability) { _, availability in
            applyOfflineDefaultTabIfNeeded()
            if availability == .offline {
                Task { await publishOfflineWidgetCacheIfAllowed() }
            } else if availability == .online {
                Task { await startOnlineWorkIfAllowed() }
            }
        }
        .onChange(of: selectedTab) { _, tab in
            if tab == .home {
                refreshHomeIfStale()
            }
        }
        .onChange(of: showsNotifications) { _, isPresented in
            guard isPresented else { return }
            notificationDropdownReadPolicy.prepareForOpen()
            Task {
                let didLoad = await notifications.refreshIfStale()
                notificationDropdownReadPolicy.finishLoading(
                    didLoad: didLoad,
                    isPresented: showsNotifications,
                    hasUnread: notifications.unreadCount > 0
                        || notifications.notifications.contains(where: { !$0.isRead })
                )
            }
        }
        .onChange(of: pushCenter.pendingNotificationID) { _, notificationID in
            guard notificationID != nil else { return }
            Task { await openPendingPushIfNeeded() }
        }
        .onOpenURL { url in
            if !open(url), url.scheme?.lowercased() == "https",
               url.host?.lowercased() == "dutypark.o-r.kr" {
                showsUnsupportedLink = true
            }
        }
        .alert("link.unsupported.title", isPresented: $showsUnsupportedLink) {
            Button("link.unsupported.ok", role: .cancel) {}
        } message: {
            Text("link.unsupported.message")
        }
    }

    private var homeTab: some View {
        NavigationStack(path: $homePath) {
            Group {
                if session.availability.isOffline {
                    RootOnlineRequiredView(feature: .home)
                } else {
                    HomeView(
                        refreshID: homeRefreshID,
                        onRoute: openHomeRoute,
                        onProfilePhotoStateChanged: { hasPhoto, version in
                            hasProfilePhoto = hasPhoto
                            profilePhotoVersion = version
                        },
                        onLoadSettled: preloadCalendar
                    )
                }
            }
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .accessibilityIdentifier("screen.home")
                .toolbar {
                    DPDashboardHeaderToolbarItem(placement: .topBarLeading) {
                        DPBrandMark(action: openHome)
                    }
                    DPDashboardHeaderToolbarItem(placement: .topBarTrailing) {
                        notificationBell
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .navigationDestination(for: HomeDestination.self) { destination in
                    switch destination {
                    case .notifications:
                        if session.availability.isOffline {
                            RootOnlineRequiredView(feature: .notifications)
                        } else {
                            notificationCenter(targetID: $notificationTargetID)
                        }
                    case .friends:
                        if session.availability.isOffline {
                            RootOnlineRequiredView(feature: .social)
                        } else {
                            SocialView(
                                onMutation: socialDidMutate,
                                onOpenCalendar: openMemberCalendar
                            )
                        }
                    case .memberCalendar(let route):
                        memberCalendar(route)
                    }
                }
        }
        .primaryTabItem(.home)
    }

    private func applyOfflineDefaultTabIfNeeded() {
        guard !didApplyOfflineDefaultTab else { return }
        didApplyOfflineDefaultTab = true
        let nextTab = RootOfflineDefaultTabPolicy.selectedTab(
            availability: session.availability,
            current: selectedTab,
            hasApplied: false
        )
        if nextTab != selectedTab {
            selectedTab = nextTab
            homePath.removeAll()
        }
    }

    private func startOnlineWorkIfAllowed() async {
        guard session.availability == .online,
              offlineNetworkMonitor.status != .unsatisfied,
              let accountID = authenticatedMemberID
        else { return }

        if !didStartOnlineWork {
            didStartOnlineWork = true
            await RootAuthenticatedStartupAction.perform(
                isOffline: false,
                startPolling: { notifications.startPolling() },
                refreshNotifications: { await notifications.refresh() },
                activatePush: {
                    await APNsRegistrationManager.shared.activateForAuthenticatedSession()
                },
                consumePendingPush: { await openPendingPushIfNeeded() },
                consumePendingDestination: openPendingDestinationIfNeeded
            )
        }
        guard session.availability == .online,
              authenticatedMemberID == accountID,
              let sessionGeneration = session.authenticationSessionGenerationForCurrentAccount
        else { return }
        await notifications.setForeground(scenePhase == .active)
        await openPendingPushIfNeeded()
        await offlineSyncCoordinator.synchronize(
            accountID: accountID,
            networkStatus: offlineNetworkMonitor.status == .unsatisfied
                ? .unsatisfied
                : .satisfied
        )
        guard session.availability == .online,
              authenticatedMemberID == accountID,
              session.authenticationSessionGenerationForCurrentAccount == sessionGeneration
        else { return }
        await DutyparkWidgetRefreshService.refreshCurrentMonth(
            accountID: accountID,
            sessionGeneration: sessionGeneration
        )
    }

    private func publishOfflineWidgetCacheIfAllowed() async {
        guard session.availability == .offline,
              let accountID = authenticatedMemberID,
              let sessionGeneration = session.authenticationSessionGenerationForCurrentAccount
        else { return }
        await DutyparkWidgetRefreshService.publishCachedMonths(
            accountID: accountID,
            sessionGeneration: sessionGeneration,
            around: OfflineMonthKey(date: .now)
        )
    }

    private func recoverConnectivityIfReachable() async {
        guard offlineNetworkMonitor.status.isSatisfied,
              !isRecoveringConnectivity
        else { return }

        isRecoveringConnectivity = true
        defer { isRecoveringConnectivity = false }
        await RootConnectivityRecoveryAction.perform(
            networkStatus: offlineNetworkMonitor.status,
            availability: { session.availability },
            revalidate: { await session.revalidate() },
            startOnlineWork: { await startOnlineWorkIfAllowed() }
        )
    }

    private func primaryTab<Content: View>(
        _ tab: AppTab,
        showsNavigationBar: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        NavigationStack {
            tabRoot(tab, showsNavigationBar: showsNavigationBar) {
                content()
            }
        }
        .primaryTabItem(tab)
    }

    private func primaryTab<Destination: Hashable, Content: View>(
        _ tab: AppTab,
        path: Binding<[Destination]>,
        showsNavigationBar: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        NavigationStack(path: path) {
            tabRoot(tab, showsNavigationBar: showsNavigationBar) {
                content()
            }
        }
        .primaryTabItem(tab)
    }

    private func tabRoot<Content: View>(
        _ tab: AppTab,
        showsNavigationBar: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(showsNavigationBar ? .visible : .hidden, for: .navigationBar)
            .accessibilityIdentifier("screen.\(tab.rawValue)")
    }

    private func memberCalendar(_ route: MemberCalendarRoute) -> some View {
        CalendarView(
            memberID: route.memberID,
            date: route.date,
            scheduleID: route.scheduleID,
            isPushed: true
        )
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .accessibilityIdentifier("screen.calendar.member")
        // A route that replaces another on the stack would otherwise keep its screen and model.
        .id(route)
    }

    private var notificationBell: some View {
        NotificationBellButton(
            store: notifications,
            isPresented: notificationPresentationBinding
        )
    }

    private func notificationCenter(targetID: Binding<NotificationID?>) -> some View {
        NotificationCenterView(
            store: notifications,
            targetNotificationID: targetID,
            onOpen: { route in
                let didOpen = await openNotificationRoute(route)
                if didOpen {
                    DPHapticCenter.shared.emit(RootHapticPolicy.notificationNavigationFeedback)
                }
                return didOpen
            },
            onTeamInvitationAccepted: teamMembershipDidChange
        )
    }

    // Joining a team changes the session's team and every screen that shows it.
    private func teamMembershipDidChange() async {
        _ = await session.refreshCurrentMember()
        teamRefreshRequestID &+= 1
        homeRefreshID &+= 1
    }

    private var notificationPresentationBinding: Binding<Bool> {
        Binding(
            get: { showsNotifications },
            set: { isPresented in
                guard !session.availability.isOffline else { return }
                guard isPresented != showsNotifications else { return }
                showsNotifications = isPresented
                DPHapticCenter.shared.emit(RootHapticPolicy.notificationDropdownFeedback)
            }
        )
    }

    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selectedTab },
            set: { destination in
                if selectedTab == .calendar,
                   destination == .calendar,
                   calendarPath.isEmpty {
                    calendarCurrentMonthRequestID &+= 1
                } else if selectedTab != .calendar,
                          destination == .calendar {
                    calendarDataRefreshRequestID &+= 1
                }
                let feedback = RootHapticPolicy.tabSelectionFeedback(
                    from: selectedTab,
                    to: destination
                )
                popToRoot(destination, origin: .tabBar)
                selectedTab = destination
                if let feedback {
                    DPHapticCenter.shared.emit(feedback)
                }
            }
        )
    }

    private func popToRoot(_ tab: AppTab, origin: RootTabSelectionOrigin) {
        guard RootNavigationPolicy.popsToRoot(origin: origin) else { return }
        switch tab {
        case .home:
            homePath.removeAll()
        case .calendar:
            calendarPath.removeAll()
        case .team:
            teamPath.removeAll()
        case .more:
            morePath.removeAll()
        case .todo:
            break
        }
    }

    private func openHome() {
        homePath.removeAll()
        selectedTab = .home
    }

    private func openTeam() {
        // Route the CTA through the same binding as a tab-bar tap so the team
        // stack is reset and exactly one selection haptic is emitted.
        tabSelection.wrappedValue = .team
    }

    // A routed entry has no "more" menu behind it, so friends open on the home stack.
    private func openFriends() {
        homePath = [.friends]
        selectedTab = .home
    }

    // The bell lives on the home tab, so back returns to the dashboard it belongs to.
    private func openNotifications() {
        notificationTargetID = nil
        homePath = [.notifications]
        selectedTab = .home
    }

    private func openNotifications(targeting notificationID: NotificationID) {
        // A system push opens the full list without applying the dropdown's
        // mark-all-on-close policy to unrelated notifications.
        notificationDropdownReadPolicy.prepareForOpen()
        showsNotifications = false
        notificationTargetID = notificationID
        homePath = [.notifications]
        selectedTab = .home
    }

    private var moreProfile: MoreProfileSummary? {
        authenticatedMember.map {
            MoreProfileSummary(
                member: $0,
                hasProfilePhoto: hasProfilePhoto,
                profilePhotoVersion: profilePhotoVersion
            )
        }
    }

    private func openMyInfo() {
        DPHapticCenter.shared.emit(.routine)
        morePath.append(.myInfo)
    }

    private func openMoreMenuItem(_ item: MoreMenuItem) {
        if let feedback = RootHapticPolicy.moreMenuFeedback(for: item) {
            DPHapticCenter.shared.emit(feedback)
        }
        switch item {
        case .logout:
            showsLogoutConfirmation = true
        case .notifications, .friends, .guide, .support, .settings:
            guard let destination = RootNavigationPolicy.moreDestination(for: item) else { return }
            openMore(destination)
        }
    }

    @ViewBuilder
    private func moreDestinationView(_ destination: MoreDestination) -> some View {
        switch destination {
        case .notifications:
            if session.availability.isOffline {
                RootOnlineRequiredView(feature: .notifications)
            } else {
                notificationCenter(targetID: .constant(nil))
            }
        case .friends:
            if session.availability.isOffline {
                RootOnlineRequiredView(feature: .social)
            } else {
                SocialView(
                    onMutation: socialDidMutate,
                    onOpenCalendar: openMemberCalendar
                )
            }
        case .guide:
            PublicGuideView()
        case .support(let route):
            SupportView(
                isSignedIn: authenticatedMember != nil,
                initialTab: route.tab
            )
            // The screen owns its tab once it exists, so only a new route may rebuild it.
            // Root state read here can lag behind the push, and a later re-render would
            // then rebuild the screen and drop the tab the member picked.
            .id(route)
        case .myInfo:
            MyInfoView(
                onProfilePhotoChanged: {
                    homeRefreshID &+= 1
                    profilePhotoVersion &+= 1
                },
                onProfilePhotoStateChanged: { hasPhoto, version in
                    hasProfilePhoto = hasPhoto
                    profilePhotoVersion = version
                },
                onProfileNameChanged: {
                    homeRefreshID &+= 1
                }
            )
            .navigationTitle(RootChromeLocalization.localizable("root.menu.myInfo"))
            .navigationBarTitleDisplayMode(.inline)
        case .settings:
            SettingsView(destination: $settingsDestination)
                .navigationTitle(RootChromeLocalization.localizable("root.menu.settings"))
                .navigationBarTitleDisplayMode(.inline)
        case .memberCalendar(let route):
            memberCalendar(route)
        }
    }

    // Replaces the stack so a routed entry does not pile on whatever was open.
    private func openMore(
        _ destination: MoreDestination,
        settingsDestination: SettingsDestination? = nil,
        supportTab: SupportTab? = nil
    ) {
        self.settingsDestination = RootNavigationPolicy.settingsDestination(
            for: destination,
            requested: settingsDestination
        )
        let entry = RootNavigationPolicy.moreStackEntry(
            for: destination,
            supportTab: supportTab,
            lastSupportPresentationID: supportPresentationID
        )
        if case .support(let route) = entry {
            supportPresentationID = route.presentationID
        }
        morePath = [entry]
        selectedTab = .more
    }

    private func logout(dismiss: @escaping () -> Void) {
        guard RootLogoutConfirmationPolicy.canSubmit(isLoggingOut: isLoggingOut) else { return }
        isLoggingOut = true

        Task {
            await session.logout()
            isLoggingOut = false
            dismiss()
        }
    }

    private var notificationDropdownLayer: some View {
        ZStack(alignment: .topTrailing) {
            DPColor.overlayScrim
                .background {
                    Rectangle()
                        .fill(DPChrome.overlayMaterial)
                        .opacity(DPChrome.overlayMaterialOpacity)
                }
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: closeNotificationDropdown)
                .accessibilityLabel(
                    RootChromeLocalization.notifications("notifications.common.close")
                )
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("notifications.dropdown.closeBackground")
                .accessibilityAction { closeNotificationDropdown() }

            NotificationDropdown(
                store: notifications,
                onOpen: openDropdownNotification,
                onViewAll: {
                    closeNotificationDropdown()
                    openNotifications()
                },
                onDismiss: closeNotificationDropdown
            )
            .frame(maxWidth: 384)
            .padding(.horizontal, DPSpacing.medium)
            .padding(.top, DPSpacing.extraSmall)
        }
        .accessibilityAction(.escape) { closeNotificationDropdown() }
        .zIndex(10)
    }

    private func closeNotificationDropdown() {
        closeNotificationDropdown(emitHaptic: true)
    }

    private func closeNotificationDropdown(emitHaptic: Bool) {
        let wasPresented = showsNotifications
        let shouldMarkAllAsRead = notificationDropdownReadPolicy.consumeClose(
            isActingAsManagedAccount: authenticatedMember?.isImpersonating == true
        )
        showsNotifications = false
        if wasPresented, emitHaptic {
            DPHapticCenter.shared.emit(RootHapticPolicy.notificationDropdownFeedback)
        }
        guard shouldMarkAllAsRead else { return }
        Task { try? await notifications.markAllAsRead(emitsHaptic: false) }
    }

    private func openDropdownNotification(_ notification: NotificationDTO) async {
        // The dropdown row has no room for accept and reject; the full list has them.
        if RootNotificationDropdownPolicy.opensInFullList(notification) {
            DPHapticCenter.shared.emit(RootHapticPolicy.notificationNavigationFeedback)
            openNotifications(targeting: notification.id)
            return
        }
        guard let route = await notifications.open(notification) else { return }
        if await openNotificationRoute(route) {
            DPHapticCenter.shared.emit(RootHapticPolicy.notificationNavigationFeedback)
            closeNotificationDropdown(emitHaptic: false)
        }
    }

    private func openHomeRoute(_ route: HomeRoute) {
        switch route {
        case .memberCalendar(let memberID):
            openMemberCalendar(memberID)
        case .friends:
            homePath.append(.friends)
        }
    }

    private func openMemberCalendar(_ memberID: MemberID) {
        let host = RootNavigationPolicy.memberCalendarHost(for: selectedTab)
        push(MemberCalendarRoute(memberID: memberID), onto: host)
        selectedTab = host
    }

    private func push(_ route: MemberCalendarRoute, onto tab: AppTab) {
        switch tab {
        case .home:
            homePath.append(.memberCalendar(route))
        case .team:
            teamPath.append(route)
        case .more:
            morePath.append(.memberCalendar(route))
        case .calendar, .todo:
            calendarPath.append(route)
        }
    }

    // Routed entries push onto the calendar tab: back lands on the member's own calendar,
    // not a stale origin.
    private func routeToMemberCalendar(_ memberID: MemberID) {
        routeToCalendar(MemberCalendarRoute(memberID: memberID))
    }

    private func routeToCalendar(_ route: MemberCalendarRoute) {
        calendarPath = [route]
        selectedTab = .calendar
    }

    private func socialDidMutate(_ affectsReceivedRequestCount: Bool) async {
        homeRefreshID &+= 1
        if affectsReceivedRequestCount {
            await notifications.refreshFriendRequestCount()
        }
    }

    private func refreshHomeIfStale() {
        guard homeRefreshPolicy.shouldRefreshAutomatically() else { return }
        homeRefreshID &+= 1
    }

    private func openNotificationRoute(_ route: NotificationRoute) async -> Bool {
        switch route {
        case .friends:
            openFriends()
            return true
        case .schedule(let scheduleID), .taggedSchedule(let scheduleID):
            return await openScheduleCalendar(scheduleID, route: route)
        case .member(let memberID):
            routeToMemberCalendar(memberID)
            return true
        case .todo(let todoID):
            todoTarget = todoID
            selectedTab = .todo
            return true
        case .support(let tab):
            openMore(.support(), supportTab: tab)
            return true
        case .myInfo:
            openMore(.myInfo)
            return true
        }
    }

    private func preloadCalendar() {
        guard configureUnopenedCalendar() else { return }
        Task { await calendarModel.preload() }
    }

    /// Uses the values the tab itself configures, so opening it keeps what was loaded ahead.
    /// Once opened, the tab configures the model on its own.
    private func configureUnopenedCalendar() -> Bool {
        guard !calendarModel.hasOpenedTab,
              session.availability == .online,
              let member = authenticatedMember
        else { return false }
        calendarModel.configure(
            accountID: member.id,
            isOffline: false,
            sessionGeneration: session.authenticationSessionGenerationForCurrentAccount
        )
        return true
    }

    private var authenticatedMemberID: MemberID? {
        authenticatedMember?.id
    }

    private var authenticatedMember: LoginMember? {
        guard case .authenticated(let member) = session.state else { return nil }
        return member
    }

    private func openScheduleCalendar(
        _ scheduleID: ScheduleID,
        route: NotificationRoute
    ) async -> Bool {
        guard let schedule: ScheduleBasicInfoDTO = try? await APIClient.shared.request(
            "schedules/\(scheduleID.uuidString)"
        ) else { return false }
        routeToCalendar(
            MemberCalendarRoute(
                memberID: RootNavigationPolicy.scheduleMemberID(
                    for: route,
                    authenticatedMemberID: authenticatedMemberID,
                    scheduleOwnerID: schedule.memberId
                ),
                date: DateOnly(rawValue: String(schedule.startDateTime.rawValue.prefix(10))),
                scheduleID: scheduleID
            )
        )
        return true
    }

    private func refreshConsentIfNeeded() {
        guard let memberID = authenticatedMemberID else { return }
        Task {
            await AIScheduleParsingConsentStore.shared.refreshIfStale(
                for: memberID,
                minimumInterval: 30
            )
        }
    }

    private func openPendingPushIfNeeded() async {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-authenticated") {
            return
        }
#endif
        await RootPendingPushAction.perform(
            isAuthenticated: authenticatedMemberID != nil,
            isOnline: session.availability == .online
                && offlineNetworkMonitor.status != .unsatisfied,
            isActive: scenePhase == .active,
            consume: pushCenter.consumePendingNotificationID,
            showNotificationCenter: openNotifications(targeting:)
        )
    }

    private func openPendingDestinationIfNeeded() {
        RootPendingDestinationAction.perform(
            consume: session.consumePendingDestination,
            open: open,
            showUnsupported: { showsUnsupportedLink = true }
        )
    }

    @discardableResult
    private func open(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "dutypark.o-r.kr"
        else { return false }

        let components = url.pathComponents.filter { $0 != "/" }
        if components.count == 2,
           components[0] == "duty",
           let memberID = MemberID(components[1]),
           memberID > 0 {
            routeToMemberCalendar(memberID)
            return true
        }
        if let destination = RootMoreDeepLinkPolicy.destination(from: url) {
            openMore(
                destination,
                settingsDestination: SettingsDeepLink.destination(from: url),
                supportTab: RootMoreDeepLinkPolicy.supportTab(from: url)
            )
            return true
        }

        switch components.first {
        case "todo":
            selectedTab = .todo
        case "team":
            selectedTab = .team
        case "friends":
            openFriends()
        case "notifications":
            openNotifications()
        case nil:
            openHome()
        default:
            return false
        }
        return true
    }
}

nonisolated enum RootNotificationDropdownPolicy {
    static func opensInFullList(_ notification: NotificationDTO) -> Bool {
        notification.type == .teamInviteReceived
    }
}

nonisolated enum RootNavigationPolicy {
    static func isFirstPartyWebURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https"
            && url.host?.lowercased() == "dutypark.o-r.kr"
    }

    // A programmatic route must keep the stack it just pushed.
    static func popsToRoot(origin: RootTabSelectionOrigin) -> Bool {
        origin == .tabBar
    }

    // Back returns to the tab that opened the calendar. The todo tab has no entry point,
    // so it falls back to the calendar tab's own stack.
    static func memberCalendarHost(for tab: AppTab) -> AppTab {
        switch tab {
        case .home, .calendar, .team, .more:
            tab
        case .todo:
            .calendar
        }
    }

    static func moreDestination(for item: MoreMenuItem) -> MoreDestination? {
        switch item {
        case .friends:
            .friends
        case .notifications:
            .notifications
        case .guide:
            .guide
        case .support:
            .support()
        case .settings:
            .settings
        case .logout:
            nil
        }
    }

    // Settings owns the policy pages, so only navigation that explicitly asks for one
    // may carry it; otherwise a stale request would be pushed again on the next visit.
    static func settingsDestination(
        for destination: MoreDestination,
        requested: SettingsDestination?
    ) -> SettingsDestination? {
        destination == .settings ? requested : nil
    }

    /// Support opens a history tab only when asked, so a stale request cannot follow the
    /// member, and gets a new presentation ID so reopening the same tab rebuilds the
    /// screen.
    static func moreStackEntry(
        for destination: MoreDestination,
        supportTab requested: SupportTab?,
        lastSupportPresentationID: Int
    ) -> MoreDestination {
        guard case .support = destination else { return destination }
        return .support(
            SupportRoute(
                tab: requested ?? .form,
                presentationID: lastSupportPresentationID &+ 1
            )
        )
    }

    static func scheduleMemberID(
        for route: NotificationRoute,
        authenticatedMemberID: MemberID?,
        scheduleOwnerID: MemberID
    ) -> MemberID? {
        switch route {
        case .schedule:
            scheduleOwnerID
        case .taggedSchedule:
            authenticatedMemberID ?? scheduleOwnerID
        default:
            nil
        }
    }
}

nonisolated enum RootChromeLocalization {
    static func localizable(_ key: String, locale: Locale? = nil) -> String {
        AppLocalization.string(key, table: "Localizable", locale: locale)
    }

    static func home(_ key: String, locale: Locale? = nil) -> String {
        AppLocalization.string(key, table: "Home", locale: locale)
    }

    static func notifications(_ key: String, locale: Locale? = nil) -> String {
        AppLocalization.string(key, table: "Notifications", locale: locale)
    }

    static func settings(_ key: String, locale: Locale? = nil) -> String {
        AppLocalization.string(key, table: "Settings", locale: locale)
    }

    static func social(_ key: String, locale: Locale? = nil) -> String {
        AppLocalization.string(key, table: "Social", locale: locale)
    }

    static func impersonationRemaining(_ duration: String, locale: Locale? = nil) -> String {
        let selectedLocale = locale ?? AppLocalization.locale
        return String(
            format: localizable("auth.impersonation.remaining", locale: selectedLocale),
            locale: selectedLocale,
            arguments: [duration]
        )
    }
}

nonisolated enum RootLogoutConfirmationPolicy {
    static func canSubmit(isLoggingOut: Bool) -> Bool {
        !isLoggingOut
    }

    static func canDismiss(isLoggingOut: Bool) -> Bool {
        !isLoggingOut
    }
}

/// Emitted only at user-action boundaries, so navigation driven by a deep link or push
/// notification does not buzz.
nonisolated enum RootHapticPolicy {
    static func tabSelectionFeedback(
        from current: AppTab,
        to destination: AppTab
    ) -> DPHapticKind? {
        current == destination ? nil : .selection
    }

    static func tabSelectionFeedback(origin: RootTabSelectionOrigin) -> DPHapticKind? {
        origin == .tabBar ? .selection : nil
    }

    static func moreMenuFeedback(for item: MoreMenuItem) -> DPHapticKind? {
        // The logout confirmation button owns the warning; the row must not warn as well.
        item == .logout ? nil : .routine
    }

    static let notificationDropdownFeedback = DPHapticKind.routine
    static let notificationNavigationFeedback = DPHapticKind.routine
}

nonisolated enum RootTabSelectionOrigin: Equatable, Sendable {
    case tabBar
    case explicitRoute
}

private enum RootOnlineRequiredFeature {
    case home
    case social
    case team
    case notifications

    var titleKey: String { "root.offline.onlineOnly.\(rawValue).title" }

    var rawValue: String {
        switch self {
        case .home: "home"
        case .social: "social"
        case .team: "team"
        case .notifications: "notifications"
        }
    }
}

private struct RootOnlineRequiredView: View {
    let feature: RootOnlineRequiredFeature

    var body: some View {
        ContentUnavailableView {
            Label(
                RootChromeLocalization.localizable(feature.titleKey),
                systemImage: "wifi.exclamationmark"
            )
        } description: {
            Text(RootChromeLocalization.localizable("root.offline.onlineOnly.message"))
        }
        .accessibilityIdentifier("offline.online-required.\(feature.rawValue)")
    }
}

private enum HomeDestination: Hashable {
    case friends
    case notifications
    case memberCalendar(MemberCalendarRoute)
}

nonisolated enum MoreDestination: Hashable, Sendable {
    case friends
    case notifications
    case guide
    case support(SupportRoute = SupportRoute())
    case myInfo
    case settings
    case memberCalendar(MemberCalendarRoute)
}

/// The destination reads its tab and identity from the stack entry, the one value
/// guaranteed to be current when the screen is pushed.
nonisolated struct SupportRoute: Hashable, Sendable {
    var tab: SupportTab = .form
    var presentationID = 0
}

/// Carries the deep-link details so a schedule notification can highlight its day.
nonisolated struct MemberCalendarRoute: Hashable, Sendable {
    var memberID: MemberID?
    var date: DateOnly?
    var scheduleID: ScheduleID?
    /// Tells apart two openings of the same date, so the later one opens it again.
    let presentationID = UUID()
}

/// The account sections live in `MyInfoView`, so a member link opens it, not settings.
nonisolated enum RootMoreDeepLinkPolicy {
    static func destination(
        from url: URL,
        allowedHost: String = "dutypark.o-r.kr"
    ) -> MoreDestination? {
        if let settingsDestination = SettingsDeepLink.destination(
            from: url,
            allowedHost: allowedHost
        ) {
            return destination(for: settingsDestination)
        }
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == allowedHost.lowercased()
        else { return nil }

        let components = url.pathComponents.filter { $0 != "/" }
        if components == ["support"] {
            return .support()
        }
        guard components.first == "member" else { return nil }
        return .myInfo
    }

    // The policy screens are rendered by the settings model, so they stay behind settings.
    static func destination(for settingsDestination: SettingsDestination) -> MoreDestination {
        settingsDestination == .guide ? .guide : .settings
    }

    /// The web carries the section in `?tab=`; the form is the default, so it needs none.
    static func supportTab(
        from url: URL,
        allowedHost: String = "dutypark.o-r.kr"
    ) -> SupportTab? {
        guard case .support = destination(from: url, allowedHost: allowedHost),
              let requested = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first(where: { $0.name == "tab" })?
                .value?
                .lowercased(),
              let tab = SupportTab(rawValue: requested),
              tab != .form
        else { return nil }
        return tab
    }
}

private struct ImpersonationBanner: View {
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle.badge.clock")
                VStack(alignment: .leading, spacing: 1) {
                    Text(RootChromeLocalization.localizable("auth.impersonation.active"))
                        .font(DPFont.bold(size: 12, relativeTo: .caption))
                        .lineLimit(2)
                    if let remaining = session.impersonationRemainingTime(at: context.date) {
                        Text(RootChromeLocalization.impersonationRemaining(Self.duration(remaining)))
                        .font(DPFont.light(size: 11, relativeTo: .caption2).monospacedDigit())
                    }
                }
                Spacer(minLength: 4)
                // The restore label must never be cut; the status text wraps instead.
                Button {
                    Task { await session.restoreOriginalAccount() }
                } label: {
                    Text(RootChromeLocalization.settings("settings.managed.restore"))
                        .font(DPTypography.label)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .fixedSize()
                .layoutPriority(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            // Opaque, and extended upwards so the status bar strip is not left unpainted.
            .background(DPColor.warningSoft.ignoresSafeArea(edges: .top))
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(DPColor.warningBorder)
                    .frame(height: 1)
            }
            .accessibilityIdentifier("impersonation.banner")
        }
    }

    private static func duration(_ interval: TimeInterval) -> String {
        let totalSeconds = max(0, Int(interval.rounded(.down)))
        return String(format: "%d:%02d", totalSeconds / 60, totalSeconds % 60)
    }
}

private struct NotificationDropdown: View {
    @ObservedObject var store: NotificationStore
    let onOpen: (NotificationDTO) async -> Void
    let onViewAll: () -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var panelDragOffset: CGFloat = 0

    private var displayedNotifications: [NotificationDTO] {
        Array(store.notifications.prefix(10))
    }

    private var canMarkAllAsRead: Bool {
        NotificationBulkActionPolicy.canMarkAllAsRead(
            unreadCount: store.unreadCount,
            hasLoadedUnread: store.notifications.contains { !$0.isRead }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DPSpacing.small) {
                Text(RootChromeLocalization.notifications("notifications.title"))
                    .font(DPFont.bold(size: 14, relativeTo: .subheadline))
                    .foregroundStyle(DPColor.textPrimary)

                Spacer(minLength: 0)

                NotificationHeaderActionButton(
                    title: RootChromeLocalization.notifications(
                        "notifications.list.markAllAsReadShort"
                    ),
                    systemImage: "checkmark.circle",
                    accessibilityIdentifier: "notifications.dropdown.markAllAsRead"
                ) {
                    Task { try? await store.markAllAsRead() }
                }
                .disabled(!canMarkAllAsRead)
            }
            .padding(.horizontal, DPSpacing.medium)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(DPColor.backgroundTertiary)
            // Keeps the dropdown-wide accessibility identifier from overwriting the
            // header button's own identifier.
            .accessibilityElement(children: .contain)

            Divider().overlay(DPColor.borderPrimary)

            Group {
                if store.isLoading && store.notifications.isEmpty {
                    ProgressView(
                        RootChromeLocalization.notifications("notifications.common.loading")
                    )
                        .font(DPTypography.label)
                        .foregroundStyle(DPColor.textMuted)
                        .frame(maxWidth: .infinity, minHeight: 96)
                } else if store.notifications.isEmpty {
                    Text(RootChromeLocalization.notifications("notifications.common.empty"))
                        .font(DPTypography.label)
                        .foregroundStyle(DPColor.textMuted)
                        .frame(maxWidth: .infinity, minHeight: 96)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(displayedNotifications, id: \.id) { notification in
                                NotificationDropdownRow(notification: notification) {
                                    Task { await onOpen(notification) }
                                }

                                if notification.id != displayedNotifications.last?.id {
                                    Divider().overlay(DPColor.borderPrimary)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 320)
                }
            }
            .background(DPColor.backgroundCard)

            Divider().overlay(DPColor.borderPrimary)

            Button(action: onViewAll) {
                HStack(spacing: DPSpacing.extraSmall) {
                    Text(
                        RootChromeLocalization.notifications("notifications.dropdown.viewAll")
                    )
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .font(DPTypography.label)
                .foregroundStyle(DPColor.textSecondary)
                .frame(maxWidth: .infinity, minHeight: DPSize.minimumTouchTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(DPColor.backgroundTertiary)
            .highPriorityGesture(dismissHandleGesture)
        }
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay(alignment: .bottom) {
            dismissHandle
        }
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(DPColor.borderSecondary, lineWidth: DPChrome.borderWidth)
        }
        .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
        .shadow(color: .black.opacity(0.15), radius: 6, y: 4)
        .offset(y: panelDragOffset)
        .accessibilityIdentifier("notifications.dropdown")
    }

    private var dismissHandle: some View {
        ZStack(alignment: .bottom) {
            Capsule()
                .fill(DPColor.textMuted)
                .frame(width: 30, height: 4)
                .padding(.bottom, DPSpacing.extraSmall)
        }
        .frame(
            width: DPSize.minimumTouchTarget,
            height: DPSize.minimumTouchTarget,
            alignment: .bottom
        )
        // The footer row underneath is the tap area; this overlay must not take its taps.
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            RootChromeLocalization.notifications("notifications.common.close")
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onDismiss() }
        .accessibilityIdentifier("notifications.dropdown.dismissHandle")
        .accessibilityHidden(true)
    }

    private var dismissHandleGesture: some Gesture {
        DragGesture(coordinateSpace: .global)
            .onChanged { value in
                panelDragOffset = RootNotificationDropdownSwipePolicy.followOffset(
                    translation: value.translation
                )
            }
            .onEnded { value in
                guard RootNotificationDropdownSwipePolicy.shouldDismiss(
                    translation: value.translation
                ) else {
                    let animation: Animation? = reduceMotion
                        ? nil
                        : .interactiveSpring(response: 0.25, dampingFraction: 0.82)
                    withAnimation(animation) {
                        panelDragOffset = 0
                    }
                    return
                }
                onDismiss()
            }
    }
}

private struct NotificationDropdownRow: View {
    let notification: NotificationDTO
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: DPSpacing.compact) {
                ZStack(alignment: .topTrailing) {
                    NotificationDropdownActorAvatar(notification: notification)

                    if !notification.isRead {
                        NotificationUnreadDot()
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    NotificationMessageText(notification: notification, ordinaryLineLimit: 1)

                    if let date = NotificationPresentation.date(from: notification.createdAt) {
                        NotificationRelativeTimeText(date: date)
                            .font(DPTypography.caption)
                            .foregroundStyle(DPColor.textMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DPColor.textMuted)
                    .frame(height: 36)
            }
            .padding(.horizontal, DPSpacing.medium)
            .padding(.vertical, DPSpacing.compact)
            .frame(minHeight: 60)
            .background { NotificationRowBackground(isRead: notification.isRead) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("notifications.dropdown.row.\(notification.id.uuidString)")
    }
}

nonisolated struct NotificationDropdownActorPhotoRequest {
    let actorID: MemberID
    let hasProfilePhoto: Bool?
    let profilePhotoVersion: Int64

    init?(notification: NotificationDTO) {
        guard let actorID = notification.actorId,
              notification.payload.actor?.hasProfilePhoto != false
        else { return nil }
        self.actorID = actorID
        hasProfilePhoto = notification.payload.actor?.hasProfilePhoto
        profilePhotoVersion = notification.payload.actor?.profilePhotoVersion ?? 0
    }

    var path: String {
        "members/\(actorID)/profile-photo"
    }

    var queryItems: [URLQueryItem] {
        [
            URLQueryItem(name: "thumbnail", value: "true"),
            URLQueryItem(name: "v", value: String(profilePhotoVersion)),
        ]
    }

    var cacheIdentity: String {
        "\(actorID)-\(profilePhotoVersion)"
    }
}

private struct NotificationDropdownActorAvatar: View {
    let notification: NotificationDTO
    @State private var image: UIImage?

    var body: some View {
        if let icon = NotificationPresentation.systemIcon(for: notification.type) {
            NotificationSystemIconView(icon: icon, size: 36)
        } else {
            actorAvatar
        }
    }

    private var actorAvatar: some View {
        Circle()
            .fill(DPColor.backgroundTertiary)
            .frame(width: 36, height: 36)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .clipShape(Circle())
                } else {
                    Image(DPProfileAvatarPresentation.defaultAssetName)
                        .resizable()
                        .scaledToFill()
                        .clipShape(Circle())
                }
            }
            .accessibilityElement()
            .accessibilityLabel(notification.payload.actor?.name ?? "")
            .accessibilityIdentifier(accessibilityIdentifier)
            .task(id: photoRequest?.cacheIdentity) {
                await loadPhoto()
            }
    }

    private var photoRequest: NotificationDropdownActorPhotoRequest? {
        NotificationDropdownActorPhotoRequest(notification: notification)
    }

    private var accessibilityIdentifier: String {
        let state = image == nil ? "fallback" : "photo"
        return "notifications.dropdown.row.\(notification.id.uuidString).avatar.\(state)"
    }

    private func loadPhoto() async {
        guard let photoRequest else {
            image = nil
            return
        }
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-notification-actor-avatar") {
            image = Self.uiTestingProfilePhoto()
            return
        }
#endif
        let data = try? await APIClient.shared.data(
            photoRequest.path,
            queryItems: photoRequest.queryItems
        )
        image = data.flatMap(UIImage.init(data:))
    }

#if DEBUG
    private static func uiTestingProfilePhoto() -> UIImage {
        let size = CGSize(width: 72, height: 72)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemIndigo.setFill()
            context.cgContext.fill(CGRect(origin: .zero, size: size))
            let symbol = UIImage(systemName: "person.crop.circle.fill")?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            symbol?.draw(in: CGRect(x: 10, y: 10, width: 52, height: 52))
        }
    }
#endif
}

private extension View {
    func primaryTabItem(_ tab: AppTab) -> some View {
        tabItem {
            Label {
                Text(tab.localizedTitle)
            } icon: {
                Image(systemName: tab.systemImage)
            }
            .accessibilityIdentifier(tab.accessibilityIdentifier)
        }
        .tag(tab)
    }
}

private struct RootTabViewPreview: PreviewProvider {
    static var previews: some View {
        RootTabView()
    }
}
