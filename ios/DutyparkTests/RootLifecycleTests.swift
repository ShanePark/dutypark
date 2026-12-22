import Foundation
import Testing
@testable import Dutypark

@MainActor
struct RootLifecycleTests {
    @Test(arguments: [
        (1, false),
        (2, true),
        (4, true),
    ])
    func interactivePopOnlyBeginsForPushedScreens(
        navigationDepth: Int,
        expected: Bool
    ) {
        #expect(
            DPInteractivePopGesturePolicy.shouldBegin(navigationDepth: navigationDepth) == expected
        )
    }

    @Test
    func pushedScreensThatHideTheSystemBackAffordanceRestoreInteractivePop() throws {
        let iosDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let loginSource = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/Features/Auth/LoginView.swift"),
            encoding: .utf8
        )

        #expect(loginSource.contains(".toolbar(.hidden, for: .navigationBar)"))
        #expect(loginSource.contains(".dpInteractivePopGestureEnabled()"))
    }

    @Test
    func authenticationTransitionFailuresUseASeparateGlobalAlert() throws {
        let iosDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let rootSource = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/Features/Auth/AppRootView.swift"),
            encoding: .utf8
        )
        let sessionSource = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/Core/Auth/SessionStore.swift"),
            encoding: .utf8
        )

        #expect(rootSource.contains("authenticationTransitionFailure"))
        #expect(rootSource.contains("auth.transition.failure.title"))
        #expect(rootSource.contains("auth.transition.failure.message"))
        #expect(rootSource.contains("dismissAuthenticationTransitionFailure()"))
        #expect(sessionSource.contains("case impersonationFailed"))
        #expect(sessionSource.contains("authenticationTransitionFailure = .impersonationFailed"))
    }

    @Test
    func bannedWordsLoadOnlyAfterTheSessionIsRestored() throws {
        let rootSource = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/Features/Auth/AppRootView.swift"),
            encoding: .utf8
        )

        let restore = try #require(rootSource.range(of: "await session.restore()"))
        let load = try #require(rootSource.range(of: "ContentFilterStore.shared.load()"))
        #expect(restore.upperBound <= load.lowerBound)
    }

    @Test
    func automaticHomeRefreshCoalescesImmediateSceneAndTabTriggers() {
        var policy = RootHomeRefreshPolicy()
        let now = Date(timeIntervalSince1970: 1_000)

        let firstTrigger = policy.shouldRefreshAutomatically(at: now)
        let immediateDuplicate = policy.shouldRefreshAutomatically(at: now.addingTimeInterval(1))
        let triggerAfterInterval = policy.shouldRefreshAutomatically(
            at: now.addingTimeInterval(RootHomeRefreshPolicy.minimumAutomaticInterval)
        )

        #expect(firstTrigger)
        #expect(!immediateDuplicate)
        #expect(triggerAfterInterval)
    }

    @Test
    func notificationDropdownArmsReadOnCloseOnlyAfterVisibleSuccessfulUnreadLoad() {
        var policy = RootNotificationDropdownReadPolicy()

        policy.prepareForOpen()
        policy.finishLoading(didLoad: true, isPresented: true, hasUnread: true)

        let shouldMarkAllAsRead = policy.consumeClose(isActingAsManagedAccount: false)
        #expect(shouldMarkAllAsRead)
    }

    @Test(arguments: [
        (didLoad: false, isPresented: true, hasUnread: true),
        (didLoad: true, isPresented: false, hasUnread: true),
        (didLoad: true, isPresented: true, hasUnread: false),
    ])
    func notificationDropdownDoesNotArmReadOnCloseWithoutVisibleSuccessfulUnreadLoad(
        input: (didLoad: Bool, isPresented: Bool, hasUnread: Bool)
    ) {
        var policy = RootNotificationDropdownReadPolicy()

        policy.prepareForOpen()
        policy.finishLoading(
            didLoad: input.didLoad,
            isPresented: input.isPresented,
            hasUnread: input.hasUnread
        )

        let shouldMarkAllAsRead = policy.consumeClose(isActingAsManagedAccount: false)
        #expect(!shouldMarkAllAsRead)
    }

    @Test
    func notificationDropdownConsumesReadOnCloseOnlyOnceAndResetsOnReopen() {
        var policy = RootNotificationDropdownReadPolicy()
        policy.prepareForOpen()
        policy.finishLoading(didLoad: true, isPresented: true, hasUnread: true)

        let firstCloseShouldMarkAllAsRead = policy.consumeClose(isActingAsManagedAccount: false)
        let repeatedCloseShouldMarkAllAsRead = policy.consumeClose(isActingAsManagedAccount: false)
        #expect(firstCloseShouldMarkAllAsRead)
        #expect(!repeatedCloseShouldMarkAllAsRead)

        policy.prepareForOpen()
        let reopenedCloseShouldMarkAllAsRead = policy.consumeClose(isActingAsManagedAccount: false)
        #expect(!reopenedCloseShouldMarkAllAsRead)
    }

    /// While an admin acts as a managed account, merely closing the dropdown must not
    /// clear that member's unread notifications; the flag is still consumed.
    @Test
    func notificationDropdownDoesNotMarkAllReadOnCloseWhileActingAsAManagedAccount() {
        var policy = RootNotificationDropdownReadPolicy()
        policy.prepareForOpen()
        policy.finishLoading(didLoad: true, isPresented: true, hasUnread: true)

        let actingAsCloseShouldMarkAllAsRead = policy.consumeClose(isActingAsManagedAccount: true)
        let laterOwnSessionCloseShouldMarkAllAsRead = policy.consumeClose(isActingAsManagedAccount: false)
        #expect(!actingAsCloseShouldMarkAllAsRead)
        #expect(!laterOwnSessionCloseShouldMarkAllAsRead)
    }

    @Test
    func notificationDropdownSwipePolicyTracksOnlyUpwardVerticalOffset() {
        #expect(
            RootNotificationDropdownSwipePolicy.followOffset(
                translation: CGSize(width: 0, height: -80)
            ) == -80
        )
        #expect(
            RootNotificationDropdownSwipePolicy.followOffset(
                translation: CGSize(width: 24, height: -40)
            ) == -40
        )
        #expect(
            RootNotificationDropdownSwipePolicy.followOffset(
                translation: CGSize(width: 40, height: -24)
            ) == -24
        )
        #expect(
            RootNotificationDropdownSwipePolicy.followOffset(
                translation: CGSize(width: 0, height: 40)
            ) == 0
        )
    }

    @Test
    func notificationDropdownSwipePolicyDismissesOnlyAfterMoreThan60PointUpwardVerticalSwipe() {
        #expect(
            !RootNotificationDropdownSwipePolicy.shouldDismiss(
                translation: CGSize(width: 0, height: -59)
            )
        )
        #expect(
            !RootNotificationDropdownSwipePolicy.shouldDismiss(
                translation: CGSize(width: 40, height: -60)
            )
        )
        #expect(
            RootNotificationDropdownSwipePolicy.shouldDismiss(
                translation: CGSize(width: 0, height: -61)
            )
        )
        #expect(
            !RootNotificationDropdownSwipePolicy.shouldDismiss(
                translation: CGSize(width: 100, height: -80)
            )
        )
        #expect(
            !RootNotificationDropdownSwipePolicy.shouldDismiss(
                translation: CGSize(width: 0, height: 60)
            )
        )
    }

    @Test
    func notificationDropdownDismissHandleUsesGlobalDragCoordinates() throws {
        let iosDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let rootSource = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/App/RootTabView.swift"),
            encoding: .utf8
        )
        let dropdownStart = try #require(rootSource.range(of: "private struct NotificationDropdown"))
        let rowStart = try #require(rootSource.range(of: "private struct NotificationDropdownRow"))
        let dropdownSource = String(rootSource[dropdownStart.lowerBound..<rowStart.lowerBound])
        let handleStart = try #require(rootSource.range(of: "private var dismissHandle"))
        let handleSource = String(rootSource[handleStart.lowerBound...])

        #expect(dropdownSource.contains(".overlay(alignment: .bottom)"))
        #expect(
            !dropdownSource.contains(
                "\n\n            dismissHandle\n        }\n        .background(DPColor.backgroundCard)"
            )
        )
        #expect(
            handleSource.contains(
                ".frame(\n            width: DPSize.minimumTouchTarget,\n            height: DPSize.minimumTouchTarget,\n            alignment: .bottom\n        )"
            )
        )
        #expect(dropdownSource.contains(".highPriorityGesture(dismissHandleGesture)"))
        #expect(!dropdownSource.contains(".simultaneousGesture(dismissHandleGesture)"))
        #expect(dropdownSource.contains("DragGesture(coordinateSpace: .global)"))
        #expect(handleSource.contains(".accessibilityHidden(true)"))
        #expect(rootSource.contains(".accessibilityAction(.escape)"))
        #expect(rootSource.contains("notifications.dropdown.closeBackground"))
        #expect(rootSource.contains(".accessibilityAction { closeNotificationDropdown() }"))
    }

    @Test
    func notificationDropdownVisualAuditLaunchArgumentIsDebugOnlyAndFixtureBacked() throws {
        let iosDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let rootSource = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/App/RootTabView.swift"),
            encoding: .utf8
        )

        #expect(
            rootSource.contains(
                "#if DEBUG\n            if ProcessInfo.processInfo.arguments.contains(\"-ui-testing-show-notifications\"),"
            )
        )
        #expect(
            rootSource.contains(
                "ProcessInfo.processInfo.arguments.contains(\"-ui-testing-notification-fixture\")"
            )
        )
        #expect(rootSource.contains("showsNotifications = true"))
    }

    @Test
    func authenticatedStartupRunsRequiredWorkInOrder() async {
        var events: [String] = []

        await RootAuthenticatedStartupAction.perform(
            startPolling: { events.append("polling") },
            refreshNotifications: { events.append("refresh") },
            activatePush: { events.append("activate-push") },
            consumePendingPush: { events.append("push") },
            consumePendingDestination: { events.append("destination") }
        )

        #expect(events == [
            "polling",
            "refresh",
            "activate-push",
            "push",
            "destination"
        ])
    }

    @Test
    func inactiveSceneOnlyUpdatesNotificationForegroundState() async {
        var events: [String] = []

        await RootSceneLifecycleAction.perform(
            isActive: false,
            setNotificationForeground: { events.append("foreground-\($0)") },
            refreshHome: { events.append("home") },
            refreshConsent: { events.append("consent-scheduled") },
            resumePush: { events.append("push") },
            consumePendingPush: { events.append("pending-push") }
        )

        #expect(events == ["foreground-false"])
    }

    @Test
    func activeSceneRefreshesRootAndSchedulesConsentBeforePushWork() async {
        var events: [String] = []

        await RootSceneLifecycleAction.perform(
            isActive: true,
            setNotificationForeground: { events.append("foreground-\($0)") },
            refreshHome: { events.append("home") },
            refreshConsent: { events.append("consent-scheduled") },
            resumePush: { events.append("push") },
            consumePendingPush: { events.append("pending-push") }
        )

        #expect(events == [
            "foreground-true",
            "home",
            "consent-scheduled",
            "push",
            "pending-push"
        ])
    }

    @Test
    func offlineStartupSkipsNotificationAndPushNetworkWork() async {
        var events: [String] = []

        await RootAuthenticatedStartupAction.perform(
            isOffline: true,
            startPolling: { events.append("polling") },
            refreshNotifications: { events.append("refresh") },
            activatePush: { events.append("activate-push") },
            consumePendingPush: { events.append("push") },
            consumePendingDestination: { events.append("destination") }
        )

        #expect(events.isEmpty)
    }

    @Test
    func offlineSceneDoesNotSetNotificationForegroundOrRunNetworkWork() async {
        var events: [String] = []

        await RootSceneLifecycleAction.perform(
            isActive: true,
            isNetworkAvailable: false,
            setNotificationForeground: { events.append("foreground-\($0)") },
            refreshHome: { events.append("home") },
            refreshConsent: { events.append("consent") },
            resumePush: { events.append("push") },
            consumePendingPush: { events.append("pending-push") }
        )

        #expect(events == ["foreground-false"])
    }

    @Test
    func connectivityRecoveryRevalidatesOnlyOnSatisfiedPathAndStartsWorkAfterOnline() async {
        var availability = SessionAvailability.offline
        var events: [String] = []

        await RootConnectivityRecoveryAction.perform(
            networkStatus: .satisfied,
            availability: { availability },
            revalidate: {
                events.append("revalidate")
                availability = .online
            },
            startOnlineWork: { events.append("online-work") }
        )

        #expect(events == ["revalidate", "online-work"])
    }

    @Test
    func offlineAuthenticatedLaunchSelectsCalendarOnce() {
        #expect(
            RootOfflineDefaultTabPolicy.selectedTab(
                availability: .offline,
                current: .home,
                hasApplied: false
            ) == .calendar
        )
        #expect(
            RootOfflineDefaultTabPolicy.selectedTab(
                availability: .offline,
                current: .todo,
                hasApplied: true
            ) == .todo
        )
        #expect(
            RootOfflineDefaultTabPolicy.selectedTab(
                availability: .online,
                current: .home,
                hasApplied: false
            ) == .home
        )
    }

    @Test
    func pendingPushPresentsTheIdentifierProvidedByTheConsumer() async {
        let notificationID = UUID()
        var presentedIDs: [UUID] = []

        await RootPendingPushAction.perform(
            isAuthenticated: true,
            isOnline: true,
            isActive: true,
            consume: { notificationID },
            showNotificationCenter: { presentedIDs.append($0) }
        )

        #expect(presentedIDs == [notificationID])
    }

    @Test
    func pendingPushDoesNothingWhenTheConsumerProvidesNoIdentifier() async {
        var presentedIDs: [NotificationID] = []

        await RootPendingPushAction.perform(
            isAuthenticated: true,
            isOnline: true,
            isActive: true,
            consume: { nil },
            showNotificationCenter: { presentedIDs.append($0) }
        )

        #expect(presentedIDs.isEmpty)
    }

    @Test(arguments: [
        (isAuthenticated: false, isOnline: true, isActive: true),
        (isAuthenticated: true, isOnline: false, isActive: true),
        (isAuthenticated: true, isOnline: true, isActive: false),
    ])
    func pendingPushRemainsPendingUntilTheRootIsReady(
        readiness: (isAuthenticated: Bool, isOnline: Bool, isActive: Bool)
    ) async {
        let notificationID = UUID()
        var consumeCount = 0
        var presentedIDs: [UUID] = []

        await RootPendingPushAction.perform(
            isAuthenticated: readiness.isAuthenticated,
            isOnline: readiness.isOnline,
            isActive: readiness.isActive,
            consume: {
                consumeCount += 1
                return notificationID
            },
            showNotificationCenter: { presentedIDs.append($0) }
        )

        #expect(consumeCount == 0)
        #expect(presentedIDs.isEmpty)
    }

    @Test
    func pendingDestinationIsConsumedOnceAndOpened() {
        let destination = URL(string: "https://dutypark.o-r.kr/todo")!
        var pendingDestination: URL? = destination
        var opened: [URL] = []
        var unsupportedCount = 0

        RootPendingDestinationAction.perform(
            consume: {
                defer { pendingDestination = nil }
                return pendingDestination
            },
            open: {
                opened.append($0)
                return true
            },
            showUnsupported: { unsupportedCount += 1 }
        )
        RootPendingDestinationAction.perform(
            consume: {
                defer { pendingDestination = nil }
                return pendingDestination
            },
            open: {
                opened.append($0)
                return true
            },
            showUnsupported: { unsupportedCount += 1 }
        )

        #expect(opened == [destination])
        #expect(unsupportedCount == 0)
    }

    @Test
    func unsupportedFirstPartyPendingDestinationShowsFeedback() {
        let destination = URL(string: "https://dutypark.o-r.kr/not-supported")!
        var unsupportedCount = 0

        RootPendingDestinationAction.perform(
            consume: { destination },
            open: { _ in false },
            showUnsupported: { unsupportedCount += 1 }
        )

        #expect(unsupportedCount == 1)
    }

    @Test
    func rejectedForeignPendingDestinationDoesNotShowFirstPartyFeedback() {
        let destination = URL(string: "https://example.com/todo")!
        var unsupportedCount = 0

        RootPendingDestinationAction.perform(
            consume: { destination },
            open: { _ in false },
            showUnsupported: { unsupportedCount += 1 }
        )

        #expect(unsupportedCount == 0)
    }

    @Test
    func launchArgumentsSelectOnlyExplicitUITestSessionOverrides() {
        #expect(DutyparkLaunchPolicy.initialSessionState(arguments: []) == .restoring)
        #expect(
            DutyparkLaunchPolicy.initialSessionState(arguments: ["-ui-testing-guest"])
                == .guest
        )
        guard case .authenticated(let member) = DutyparkLaunchPolicy.initialSessionState(
            arguments: ["-ui-testing-authenticated"]
        ) else {
            Issue.record("Expected authenticated UI-test state")
            return
        }
        #expect(member.id == 1)
        #expect(member.email == "test@duty.park")
        #expect(!member.isAdmin)

        guard case .authenticated(let siteAdmin) = DutyparkLaunchPolicy.initialSessionState(
            arguments: ["-ui-testing-authenticated", "-ui-testing-site-admin"]
        ) else {
            Issue.record("Expected authenticated UI-test state")
            return
        }
        #expect(siteAdmin.id == 1)
        #expect(siteAdmin.isAdmin)
    }

    @Test
    func launchArgumentsProvideDeterministicImpersonationFixture() {
        let arguments = ["-ui-testing-authenticated", "-ui-testing-impersonating"]
        guard case .authenticated(let member) = DutyparkLaunchPolicy.initialSessionState(
            arguments: arguments
        ) else {
            Issue.record("Expected authenticated UI-test state")
            return
        }
        #expect(member.isImpersonating)
        #expect(member.originalMemberId == 1)
        #expect(member.id == 2)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(
            DutyparkLaunchPolicy.initialImpersonationExpiration(arguments: arguments, now: now)
                == now.addingTimeInterval(600)
        )
        #expect(
            DutyparkLaunchPolicy.initialImpersonationExpiration(
                arguments: ["-ui-testing-authenticated"],
                now: now
            ) == nil
        )
    }
}

private enum StubError: Error {
    case failed
}
