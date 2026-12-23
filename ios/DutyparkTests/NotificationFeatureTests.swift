import Foundation
import Testing
import UserNotifications
@testable import Dutypark

@MainActor
struct NotificationFeatureTests {
    @Test
    func deletionConfirmationKeepsTheSelectedScopeAndLocalizationKeys() throws {
        let page: PageResponse<NotificationDTO> = try decodeNotificationFixture()
        let notification = try #require(page.content.first)

        let single = NotificationDeletionConfirmation.notification(notification)
        #expect(single.id == .notification(notification.id))
        #expect(single.titleKey == "notifications.list.deleteConfirmTitle")
        #expect(single.messageKey == "notifications.list.deleteConfirmMessage")
        #expect(single.confirmTitleKey == "notifications.common.delete")
        guard case let .notification(selectedNotification) = single else {
            Issue.record("Expected a single-notification confirmation")
            return
        }
        #expect(selectedNotification == notification)

        let allRead = NotificationDeletionConfirmation.allRead
        #expect(allRead.id == .allRead)
        #expect(allRead.titleKey == "notifications.list.deleteAllReadTitle")
        #expect(allRead.messageKey == "notifications.list.deleteAllReadConfirm")
        #expect(allRead.confirmTitleKey == "notifications.common.delete")
    }

    @Test
    func mapsNotificationReferencesToNativeRoutes() throws {
        let page: PageResponse<NotificationDTO> = try decodeNotificationFixture()
        let notification = try #require(page.content.first)

        #expect(NotificationRoute(notification: notification) == .taggedSchedule(
            UUID(uuidString: "9a53c095-c8b0-4de7-91be-b2fef4134e2a")!
        ))
    }

    @Test
    func distinguishesTaggedScheduleFromOrdinaryScheduleRoute() throws {
        let scheduleID = UUID(uuidString: "9a53c095-c8b0-4de7-91be-b2fef4134e2a")!
        let notification = try decodeNotification(
            type: "SCHEDULE_TAGGED",
            referenceType: "SCHEDULE",
            referenceID: scheduleID.uuidString
        )

        #expect(NotificationRoute(notification: notification) == .taggedSchedule(scheduleID))
    }

    @Test
    func scheduleNotificationRoutesChooseTheMatchingCalendarOwner() {
        let scheduleID = UUID(uuidString: "9a53c095-c8b0-4de7-91be-b2fef4134e2a")!

        #expect(RootNavigationPolicy.scheduleMemberID(
            for: .schedule(scheduleID),
            authenticatedMemberID: 1,
            scheduleOwnerID: 9
        ) == 9)
        #expect(RootNavigationPolicy.scheduleMemberID(
            for: .taggedSchedule(scheduleID),
            authenticatedMemberID: 1,
            scheduleOwnerID: 9
        ) == 1)
    }

    @Test
    func preservesTodoReferenceIdentifierForDetailRouting() throws {
        let todoID = UUID(uuidString: "60fd4faf-ecda-48d4-a128-362791a599e7")!
        let notification = try decodeNotification(
            type: "TODO_TAGGED",
            referenceType: "TODO",
            referenceID: todoID.uuidString
        )

        #expect(NotificationRoute(notification: notification) == .todo(todoID))
    }

    @Test
    func todoAssignedUsesAssignedTemplate() throws {
        let todoID = UUID(uuidString: "60fd4faf-ecda-48d4-a128-362791a599e7")!
        let notification = try decodeTodoAssignedNotification(
            actor: #"{"name": "김하나", "hasProfilePhoto": true, "profilePhotoVersion": 3}"#,
            referenceID: todoID.uuidString
        )

        #expect(notification.type == .todoAssigned)
        #expect(notification.type.rawValue == "TODO_ASSIGNED")
        #expect(NotificationRoute(notification: notification) == .todo(todoID))
        #expect(
            NotificationPresentation.message(for: notification, locale: Locale(identifier: "ko"))
                == "김하나님이 회원님을 \"Task\" 할 일의 담당자로 지정했습니다."
        )
        #expect(
            NotificationPresentation.message(for: notification, locale: Locale(identifier: "en"))
                == "김하나 assigned you to the to-do \"Task\"."
        )
    }

    @Test
    func todoAssignedWithoutAnActorUsesFallbackTemplate() throws {
        let notification = try decodeTodoAssignedNotification(
            actor: "null",
            referenceID: "60fd4faf-ecda-48d4-a128-362791a599e7"
        )

        #expect(
            NotificationPresentation.message(for: notification, locale: Locale(identifier: "ko"))
                == "회원님이 \"Task\" 할 일의 담당자로 지정되었습니다."
        )
        #expect(
            NotificationPresentation.message(for: notification, locale: Locale(identifier: "en"))
                == "You were assigned to the to-do \"Task\"."
        )
    }

    @Test
    func keepsTodoRouteAvailableWhenLegacyReferenceIsMissing() throws {
        let notification = try decodeNotification(
            type: "TODO_STATUS_DONE",
            referenceType: "TODO",
            referenceID: nil
        )

        #expect(NotificationRoute(notification: notification) == .todo(nil))
    }

    @Test
    func inquiryAnswersDecodeAndRouteToTheSupportHistory() throws {
        let notification = try decodeInquiryNotification(subject: "Reporting a user")

        #expect(notification.type == .inquiryAnswered)
        #expect(notification.type.rawValue == "INQUIRY_ANSWERED")
        #expect(notification.referenceType == .inquiry)
        #expect(notification.referenceType?.rawValue == "INQUIRY")
        // The answering administrator stays anonymous, so the row has no actor to show.
        #expect(notification.actorId == nil)
        #expect(notification.payload.subject == "Reporting a user")
        #expect(NotificationRoute(notification: notification) == .support(.history))
    }

    @Test
    func unknownServerEnumsKeepFallingBackAfterTheInquiryTypeIsAdded() throws {
        let notification = try decodeNotification(
            type: "SOMETHING_NEW",
            referenceType: "SOMETHING_ELSE",
            referenceID: nil
        )

        #expect(notification.type == .unknown("SOMETHING_NEW"))
        #expect(notification.referenceType == .unknown("SOMETHING_ELSE"))
        #expect(NotificationRoute(notification: notification) == nil)
    }

    @Test
    func inquiryAnsweredMessagesFallBackWhenTheInquiryHasNoSubject() throws {
        let titled = try decodeInquiryNotification(subject: "Reporting a user")
        let blank = try decodeInquiryNotification(subject: "   ")
        let missing = try decodeInquiryNotification(subject: nil)

        #expect(
            NotificationPresentation.message(for: titled, locale: Locale(identifier: "ko"))
                == "문의 \"Reporting a user\"에 답변이 등록되었습니다."
        )
        #expect(
            NotificationPresentation.message(for: titled, locale: Locale(identifier: "en"))
                == "Your inquiry \"Reporting a user\" has been answered."
        )
        for withoutSubject in [blank, missing] {
            #expect(
                NotificationPresentation.message(for: withoutSubject, locale: Locale(identifier: "ko"))
                    == "문의에 답변이 등록되었습니다."
            )
            #expect(
                NotificationPresentation.message(for: withoutSubject, locale: Locale(identifier: "en"))
                    == "Your inquiry has been answered."
            )
        }
    }

    /// APNs resolves `loc-key` against `Localizable.strings`, so the alert copy has to
    /// exist there as well as in the in-app `Notifications` table the list renders from.
    @Test
    func inquiryPushAlertKeysResolveInEveryLocale() throws {
        for locale in ["en", "ko"] {
            let url = try #require(Bundle.main.url(forResource: locale, withExtension: "lproj"))
            let bundle = try #require(Bundle(url: url))
            for key in [
                "notifications.items.inquiryAnswered",
                "notifications.items.inquiryAnsweredFallback"
            ] {
                for table in ["Localizable", "Notifications"] {
                    #expect(
                        bundle.localizedString(forKey: key, value: key, table: table) != key,
                        "Missing \(key) in \(table) for \(locale)"
                    )
                }
            }
        }
    }

    @Test
    func reportReviewsDecodeAndRouteToTheReporterReportList() throws {
        let notification = try decodeAdminNotification(
            type: "REPORT_REVIEWED", referenceType: "REPORT",
            referenceID: "0190f3c2-4b1e-7c3a-9d2f-1a2b3c4d5e6f", payload: #"{"version": 1, "outcome": "RESOLVED"}"#
        )

        #expect(notification.type == .reportReviewed)
        #expect(notification.type.rawValue == "REPORT_REVIEWED")
        #expect(notification.referenceType == .report)
        #expect(notification.referenceType?.rawValue == "REPORT")
        #expect(notification.actorId == nil)
        #expect(notification.payload.outcome == "RESOLVED")
        #expect(NotificationRoute(notification: notification) == .support(.reports))
    }

    /// The reporter learns only whether anything was done, never which action was taken.
    @Test
    func reportReviewedMessagesFollowTheOutcomeWithoutNamingTheAction() throws {
        let expectations: [(String, String, String)] = [
            (#""outcome": "RESOLVED""#, "신고하신 내용을 검토해 조치했습니다.", "We reviewed your report and took action."),
            (#""outcome": "DISMISSED""#, "검토했지만 조치할 사항을 찾지 못했습니다.", "We reviewed your report but found nothing to act on."),
            (#""outcome": "SOMETHING_NEW""#, "신고하신 내용을 검토했습니다.", "We reviewed your report."),
            (#""outcome": null"#, "신고하신 내용을 검토했습니다.", "We reviewed your report.")
        ]
        for (outcome, korean, english) in expectations {
            let notification = try decodeAdminNotification(
                type: "REPORT_REVIEWED", referenceType: "REPORT",
                referenceID: "0190f3c2-4b1e-7c3a-9d2f-1a2b3c4d5e6f", payload: "{\"version\": 1, \(outcome)}"
            )
            #expect(NotificationPresentation.message(for: notification, locale: Locale(identifier: "ko")) == korean)
            #expect(NotificationPresentation.message(for: notification, locale: Locale(identifier: "en")) == english)
        }
    }

    @Test
    func profileNameResetDecodesAndRoutesToMyInfo() throws {
        let notification = try decodeAdminNotification(
            type: "PROFILE_NAME_RESET", referenceType: "PROFILE", referenceID: "42", payload: #"{"version": 1}"#
        )

        #expect(notification.type == .profileNameReset)
        #expect(notification.type.rawValue == "PROFILE_NAME_RESET")
        #expect(notification.referenceType == .profile)
        #expect(notification.referenceType?.rawValue == "PROFILE")
        #expect(NotificationRoute(notification: notification) == .myInfo)
        #expect(
            NotificationPresentation.message(for: notification, locale: Locale(identifier: "ko"))
                == "운영 정책에 따라 이름이 초기화되었습니다. 새 이름을 설정해 주세요."
        )
        #expect(
            NotificationPresentation.message(for: notification, locale: Locale(identifier: "en"))
                == "Your name was reset under our community policy. Please set a new name."
        )
    }

    /// APNs resolves these `loc-key`s against `Localizable.strings`; the list renders from
    /// `Notifications`, so both tables carry the same copy.
    @Test
    func moderationPushAlertKeysResolveInEveryLocale() throws {
        for locale in ["en", "ko"] {
            let url = try #require(Bundle.main.url(forResource: locale, withExtension: "lproj"))
            let bundle = try #require(Bundle(url: url))
            for key in [
                "notifications.items.reportReviewedResolved",
                "notifications.items.reportReviewedDismissed",
                "notifications.items.reportReviewedFallback",
                "notifications.items.profileNameReset",
                "notifications.items.todoAssigned",
                "notifications.items.todoAssignedFallback"
            ] {
                let values = ["Localizable", "Notifications"].map {
                    bundle.localizedString(forKey: key, value: key, table: $0)
                }
                #expect(values[0] != key, "Missing \(key) in Localizable for \(locale)")
                #expect(values[0] == values[1], "\(key) differs between tables for \(locale)")
            }
        }
    }

    @Test
    func onlyAnExplicitSupportRequestOpensTheHistoryTab() {
        #expect(
            RootNavigationPolicy.moreStackEntry(
                for: .support(),
                supportTab: .history,
                lastSupportPresentationID: 0
            ) == .support(SupportRoute(tab: .history, presentationID: 1))
        )
        #expect(
            RootNavigationPolicy.moreStackEntry(
                for: .support(),
                supportTab: nil,
                lastSupportPresentationID: 0
            ) == .support(SupportRoute(tab: .form, presentationID: 1))
        )
        // A route already carried by the destination is replaced, never reused.
        #expect(
            RootNavigationPolicy.moreStackEntry(
                for: .support(SupportRoute(tab: .history, presentationID: 9)),
                supportTab: nil,
                lastSupportPresentationID: 2
            ) == .support(SupportRoute(tab: .form, presentationID: 3))
        )
        // A stale history request must not follow the member into an unrelated screen.
        #expect(
            RootNavigationPolicy.moreStackEntry(
                for: .settings,
                supportTab: .history,
                lastSupportPresentationID: 0
            ) == .settings
        )
    }

    /// A `navigationDestination` closure can run with root state from before the route
    /// was written, so the pushed screen used to start from a stale presentation ID and
    /// was rebuilt, back on the form, by the next unrelated re-render of the root. The
    /// stack entry is the only value the destination is guaranteed to see current.
    @Test
    func supportScreenTakesItsTabAndIdentityFromItsStackEntry() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/App/RootTabView.swift"),
            encoding: .utf8
        )
        let destinationStart = try #require(
            source.range(of: "private func moreDestinationView(_ destination: MoreDestination)")
        )
        let destinationEnd = try #require(
            source.range(of: "case .myInfo:", range: destinationStart.upperBound..<source.endIndex)
        )
        let destination = String(source[destinationStart.upperBound..<destinationEnd.lowerBound])

        #expect(destination.contains("case .support(let route):"))
        #expect(destination.contains("initialTab: route.tab"))
        #expect(destination.contains(".id(route)"))
        #expect(!destination.contains("supportPresentationID"))
        #expect(!source.contains("@State private var supportTab"))
    }

    /// A calendar opened from a notification can still be on the stack when the next one is
    /// tapped. SwiftUI kept its screen and model, so the date of the later one never opened.
    @Test
    func everyCalendarRouteOpensItsOwnScreen() throws {
        let date = DateOnly(rawValue: "2026-11-28")
        let scheduleID = UUID()
        #expect(
            MemberCalendarRoute(memberID: 1, date: date, scheduleID: scheduleID)
                != MemberCalendarRoute(memberID: 1, date: date, scheduleID: scheduleID)
        )

        let source = try String(
            contentsOf: URL(filePath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appending(path: "Dutypark/App/RootTabView.swift"),
            encoding: .utf8
        )
        let start = try #require(source.range(of: "private func memberCalendar(_ route: MemberCalendarRoute)"))
        let end = try #require(
            source.range(of: "private var notificationBell", range: start.upperBound..<source.endIndex)
        )
        #expect(source[start.lowerBound..<end.lowerBound].contains(".id(route)"))
    }

    /// Report and moderation notices are whole sentences with nothing to tap through to
    /// for the rest, so they wrap to three lines in the dropdown and the full list alike,
    /// like the web list on phones. Schedule changes keep their own unlimited layout.
    @Test
    func reportAndModerationNoticesWrapToThreeLines() {
        for ordinary in [1, 2] {
            #expect(NotificationPresentation.messageLineLimit(for: .reportReviewed, ordinaryLineLimit: ordinary) == 3)
            #expect(NotificationPresentation.messageLineLimit(for: .profileNameReset, ordinaryLineLimit: ordinary) == 3)
            #expect(NotificationPresentation.messageLineLimit(for: .friendRequestReceived, ordinaryLineLimit: ordinary) == ordinary)
            #expect(NotificationPresentation.messageLineLimit(for: .inquiryAnswered, ordinaryLineLimit: ordinary) == ordinary)
            #expect(NotificationPresentation.messageLineLimit(for: .scheduleUpdated, ordinaryLineLimit: ordinary) == nil)
        }
    }

    /// Notices with no member behind them show a type icon instead of the default
    /// profile silhouette, so they never read as if a member had sent them.
    @Test
    func actorlessNoticesUseATypeSpecificSystemIcon() {
        #expect(NotificationPresentation.systemIcon(for: .reportReviewed)
            == NotificationSystemIcon(systemName: "checkmark.shield.fill", tint: .success))
        #expect(NotificationPresentation.systemIcon(for: .profileNameReset)
            == NotificationSystemIcon(systemName: "person.text.rectangle.fill", tint: .warning))
        #expect(NotificationPresentation.systemIcon(for: .inquiryAnswered)
            == NotificationSystemIcon(systemName: "bubble.left.fill", tint: .accent))
    }

    @Test(arguments: [
        NotificationType.friendRequestReceived, .friendRequestAccepted, .familyRequestReceived,
        .familyRequestAccepted, .scheduleTagged, .scheduleUpdated, .todoTagged, .todoAssigned, .todoStatusTodo,
        .todoStatusInProgress, .todoStatusDone, .unknown("FUTURE_TYPE"),
    ])
    func memberNoticesKeepTheirProfileAvatar(type: NotificationType) {
        #expect(NotificationPresentation.systemIcon(for: type) == nil)
    }

    @Test
    func notificationMessageTextTakesItsLineLimitFromThePresentationRule() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/Features/Notifications/NotificationPresentation.swift"),
            encoding: .utf8
        )
        let start = try #require(source.range(of: "struct NotificationMessageText: View"))
        let view = String(source[start.lowerBound...])
        #expect(view.contains(".lineLimit(NotificationPresentation.messageLineLimit(for: notification.type, ordinaryLineLimit: ordinaryLineLimit))"))
    }

    /// At 375pt the English restore button used to be truncated to "Return to my acc…".
    /// The button keeps its full label and the status text gives way instead.
    @Test
    func impersonationBannerNeverTruncatesTheRestoreButton() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(
            contentsOf: root.appending(path: "Dutypark/App/RootTabView.swift"),
            encoding: .utf8
        )
        let start = try #require(source.range(of: "private struct ImpersonationBanner: View"))
        let end = try #require(source.range(of: "private static func duration", range: start.upperBound..<source.endIndex))
        let banner = String(source[start.lowerBound..<end.lowerBound])
        let button = try #require(banner.range(of: #"RootChromeLocalization.settings("settings.managed.restore")"#))
        let afterButton = String(banner[button.upperBound...])
        // A compact label leaves the status text room to stay whole beside it.
        #expect(afterButton.contains(".font(DPTypography.label)"))
        #expect(afterButton.contains(".fixedSize()"))
        #expect(afterButton.contains(".layoutPriority(1)"))
        #expect(!afterButton.contains(".lineLimit(1)"))
        #expect(banner.contains(".lineLimit(2)"))
    }

    @Test
    func supportHistoryUniversalLinkPreservesItsRequestedTab() {
        #expect(
            RootMoreDeepLinkPolicy.supportTab(
                from: URL(string: "https://dutypark.o-r.kr/support?tab=history")!
            ) == .history
        )
        #expect(
            RootMoreDeepLinkPolicy.supportTab(
                from: URL(string: "https://dutypark.o-r.kr/support")!
            ) == nil
        )
        #expect(
            RootMoreDeepLinkPolicy.supportTab(
                from: URL(string: "https://dutypark.o-r.kr/support?tab=reports")!
            ) == .reports
        )
        #expect(
            RootMoreDeepLinkPolicy.supportTab(
                from: URL(string: "https://dutypark.o-r.kr/support?tab=unknown")!
            ) == nil
        )
        // The form is where support opens anyway, so it never has to travel in the link.
        #expect(
            RootMoreDeepLinkPolicy.supportTab(
                from: URL(string: "https://dutypark.o-r.kr/support?tab=form")!
            ) == nil
        )
    }

    @Test
    func reopeningSupportAdvancesThePresentationIDEvenWhenTheRequestedTabIsUnchanged() {
        let firstOpen = RootNavigationPolicy.moreStackEntry(
            for: .support(),
            supportTab: .reports,
            lastSupportPresentationID: 0
        )
        let secondOpen = RootNavigationPolicy.moreStackEntry(
            for: .support(),
            supportTab: .reports,
            lastSupportPresentationID: 1
        )

        #expect(firstOpen == .support(SupportRoute(tab: .reports, presentationID: 1)))
        #expect(secondOpen == .support(SupportRoute(tab: .reports, presentationID: 2)))
        // Distinct entries give the pushed screen distinct identities.
        #expect(firstOpen != secondOpen)
    }

    @Test
    func sceneResumeRefreshesListAndBothCounts() async throws {
        let page: PageResponse<NotificationDTO> = try decodeNotificationFixture()
        let api = NotificationAPIMock(page: page)
        let store = NotificationStore(api: api)

        await store.setForeground(false)
        #expect(await api.callCounts() == .zero)

        await store.setForeground(true)

        #expect(await api.callCounts() == NotificationAPICallCounts(list: 1, count: 1, friendCount: 1))
        #expect(store.notifications.map(\.id) == page.content.map(\.id))
        #expect(store.unreadCount == 1)
        #expect(store.friendRequestCount == 2)
        #expect(store.hasFriendRequests)
        #expect(store.friendRequestCountLabel == "2")
    }

    @Test
    func notificationMutationsEmitTheirCompletedOutcomeOnce() async throws {
        let page: PageResponse<NotificationDTO> = try decodeNotificationFixture()
        let notification = try #require(page.content.first)
        let haptics = DPHapticCenter()
        let store = NotificationStore(
            api: NotificationAPIMock(page: page),
            haptics: haptics
        )
        await store.refresh()

        _ = await store.open(notification)
        #expect(haptics.event == nil)

        try await store.markAllAsRead()
        #expect(haptics.event?.kind == .success)
        #expect(haptics.event?.id == 1)

        try await store.delete(notification)
        #expect(haptics.event?.kind == .success)
        #expect(haptics.event?.id == 2)
    }

    @Test
    func passiveNotificationRefreshDoesNotEmitHaptics() async throws {
        let page: PageResponse<NotificationDTO> = try decodeNotificationFixture()
        let haptics = DPHapticCenter()
        let store = NotificationStore(
            api: NotificationAPIMock(page: page),
            haptics: haptics
        )

        await store.refresh()
        #expect(haptics.event == nil)
    }

    @Test
    func passivePendingPushOpenFailureDoesNotEmitHaptics() async {
        let haptics = DPHapticCenter()
        let store = NotificationStore(
            api: NotificationOpenFailureAPI(),
            haptics: haptics
        )

        await #expect(throws: APIError.invalidResponse) {
            try await store.open(id: UUID(), emitsHaptic: false)
        }

        #expect(haptics.event == nil)
    }

    @Test
    func freshCachedSnapshotSkipsARepeatedFullRefresh() async throws {
        let page: PageResponse<NotificationDTO> = try decodeNotificationFixture()
        let api = NotificationAPIMock(page: page)
        var now = Date(timeIntervalSince1970: 1_000)
        let store = NotificationStore(api: api, now: { now })

        await store.refresh()
        #expect(await api.callCounts() == NotificationAPICallCounts(list: 1, count: 1, friendCount: 1))

        let usedFreshCache = await store.refreshIfStale(minimumInterval: 30)

        #expect(usedFreshCache)
        #expect(await api.callCounts() == NotificationAPICallCounts(list: 1, count: 1, friendCount: 1))

        now = now.addingTimeInterval(31)
        let refreshedStaleCache = await store.refreshIfStale(minimumInterval: 30)

        #expect(refreshedStaleCache)
        #expect(await api.callCounts() == NotificationAPICallCounts(list: 2, count: 2, friendCount: 2))

        await store.refresh()

        #expect(await api.callCounts() == NotificationAPICallCounts(list: 3, count: 3, friendCount: 3))
    }

    @Test
    func staleRefreshJoinsAnInFlightFullRefresh() async throws {
        let page: PageResponse<NotificationDTO> = try decodeNotificationFixture()
        let api = NotificationRefreshGateAPIMock(page: page)
        let store = NotificationStore(api: api)

        let explicitRefresh = Task { await store.refresh() }
        await api.waitUntilAllRequestsStart()
        let staleRefresh = Task { await store.refreshIfStale(minimumInterval: 0) }

        #expect(await api.callCounts() == NotificationAPICallCounts(list: 1, count: 1, friendCount: 1))

        await api.releaseList()
        await explicitRefresh.value
        #expect(await staleRefresh.value)
        #expect(await api.callCounts() == NotificationAPICallCounts(list: 1, count: 1, friendCount: 1))
    }

    @Test
    func friendRequestCountRefreshDoesNotReloadOrEnterLoadingState() async throws {
        let page: PageResponse<NotificationDTO> = try decodeNotificationFixture()
        let api = NotificationAPIMock(page: page)
        let store = NotificationStore(api: api)
        await store.refresh()
        let cachedNotifications = store.notifications
        let cachedUnreadCount = store.unreadCount

        let refreshed = await store.refreshFriendRequestCount()

        #expect(refreshed)
        #expect(await api.callCounts() == NotificationAPICallCounts(list: 1, count: 1, friendCount: 2))
        #expect(store.notifications == cachedNotifications)
        #expect(store.unreadCount == cachedUnreadCount)
        #expect(!store.isLoading)
    }

    @Test
    func pollingBackoffMatchesWebLimits() {
        #expect(NotificationStore.pollingInterval(afterFailures: 0) == 10)
        #expect(NotificationStore.pollingInterval(afterFailures: 1) == 20)
        #expect(NotificationStore.pollingInterval(afterFailures: 10) == 300)
    }

    @Test
    func versionMismatchUsesTheSelectedAppLocaleForGenericText() throws {
        let notification = try decodeNotification(
            type: "FRIEND_REQUEST_RECEIVED",
            referenceType: "FRIEND_REQUEST",
            referenceID: nil,
            payloadVersion: 2
        )

        #expect(
            NotificationPresentation.message(for: notification, locale: Locale(identifier: "ko"))
                == "새 알림이 도착했습니다."
        )
        #expect(
            NotificationPresentation.message(for: notification, locale: Locale(identifier: "en"))
                == "You have a new notification."
        )
    }

    @Test
    func parsesOffsetlessCreatedAtAsSeoulWallTimeRegardlessOfDeviceTimeZone() throws {
        let seconds = try #require(NotificationPresentation.date(from: LocalDateTimeValue(rawValue: "2026-08-15T08:30:00")))
        let fraction = try #require(NotificationPresentation.date(from: LocalDateTimeValue(rawValue: "2026-08-15T08:30:00.250000")))
        let expected = try #require(ISO8601DateFormatter().date(from: "2026-08-14T23:30:00Z"))

        #expect(seconds == expected)
        #expect(fraction == expected.addingTimeInterval(0.25))
    }

    @Test
    func formatsAbsoluteNotificationDatesInSupportedLocalesAndFallsBackToEnglish() throws {
        let date = try #require(ISO8601DateFormatter().date(from: "2026-08-12T09:51:00Z"))
        let utc = try #require(TimeZone(secondsFromGMT: 0))

        #expect(NotificationPresentation.absoluteDate(date, locale: Locale(identifier: "en"), timeZone: utc) == "2026.08.12 (Wed) 09:51")
        #expect(NotificationPresentation.absoluteDate(date, locale: Locale(identifier: "ko"), timeZone: utc) == "2026.08.12 (수) 09:51")
        #expect(NotificationPresentation.absoluteDate(date, locale: Locale(identifier: "fr-FR"), timeZone: utc) == "2026.08.12 (Wed) 09:51")
    }

    @Test
    func bulkActionsAreDisabledWhenThereIsNothingToChange() {
        #expect(!NotificationBulkActionPolicy.canMarkAllAsRead(unreadCount: 0, hasLoadedUnread: false))
        #expect(NotificationBulkActionPolicy.canMarkAllAsRead(unreadCount: 3, hasLoadedUnread: false))
        #expect(NotificationBulkActionPolicy.canMarkAllAsRead(unreadCount: 0, hasLoadedUnread: true))

        #expect(!NotificationBulkActionPolicy.canDeleteRead(hasLoadedRead: false, hasMore: false))
        #expect(NotificationBulkActionPolicy.canDeleteRead(hasLoadedRead: true, hasMore: false))
        #expect(NotificationBulkActionPolicy.canDeleteRead(hasLoadedRead: false, hasMore: true))
    }

    @Test
    func listAndHomeDropdownShareTheUnreadIndicatorAndBulkPolicy() throws {
        let iosDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let listSource = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/Features/Notifications/NotificationCenterView.swift"),
            encoding: .utf8
        )
        let rootSource = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/App/RootTabView.swift"),
            encoding: .utf8
        )
        let rowStart = try #require(listSource.range(of: "private struct NotificationRow: View"))
        let listRow = String(listSource[rowStart.lowerBound...])
            .components(separatedBy: "nonisolated enum NotificationCenterTargetLocator").first ?? ""
        let dropdownStart = try #require(rootSource.range(of: "private struct NotificationDropdownRow"))
        let dropdownRow = String(rootSource[dropdownStart.lowerBound...])
            .components(separatedBy: "nonisolated struct NotificationDropdownActorPhotoRequest").first ?? ""

        for row in [listRow, dropdownRow] {
            #expect(row.contains("NotificationUnreadDot()"))
            #expect(row.contains("NotificationRowBackground(isRead: notification.isRead)"))
            #expect(!row.contains("Circle()"))
        }
        #expect(listSource.contains(".disabled(!canMarkAllAsRead)"))
        #expect(listSource.contains(".disabled(!canDeleteRead)"))
        #expect(rootSource.contains(".disabled(!canMarkAllAsRead)"))
        #expect(rootSource.contains("NotificationBulkActionPolicy.canMarkAllAsRead("))
    }

    @Test
    func notificationRelativeDatesUseOneLocalizedUnitAndPastOrFutureSuffix() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-08-12T09:51:00Z"))
        let dayAndHours = 16 * 24 * 60 * 60 + 5 * 60 * 60

        #expect(NotificationPresentation.relativeTime(
            now,
            now: now,
            locale: Locale(identifier: "ko")
        ) == "1초 전")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(TimeInterval(-dayAndHours)),
            now: now,
            locale: Locale(identifier: "ko")
        ) == "16일 전")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(TimeInterval(-dayAndHours)),
            now: now,
            locale: Locale(identifier: "en")
        ) == "16 days ago")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(-16 * 60),
            now: now,
            locale: Locale(identifier: "ko")
        ) == "16분 전")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(-89),
            now: now,
            locale: Locale(identifier: "ko")
        ) == "1분 전")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(-90),
            now: now,
            locale: Locale(identifier: "ko")
        ) == "2분 전")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(-5 * 60 * 60),
            now: now,
            locale: Locale(identifier: "en")
        ) == "5 hours ago")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(-21 * 60 * 60),
            now: now,
            locale: Locale(identifier: "en")
        ) == "21 hours ago")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(-22 * 60 * 60),
            now: now,
            locale: Locale(identifier: "ko")
        ) == "1일 전")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(-36 * 60 * 60),
            now: now,
            locale: Locale(identifier: "ko")
        ) == "2일 전")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(TimeInterval(dayAndHours)),
            now: now,
            locale: Locale(identifier: "ko")
        ) == "16일 후")
        #expect(NotificationPresentation.relativeTime(
            now.addingTimeInterval(TimeInterval(dayAndHours)),
            now: now,
            locale: Locale(identifier: "en")
        ) == "in 16 days")
    }

    @Test
    func convertsAPNsDeviceTokenToLowercaseHex() {
        #expect(APNsRegistrationManager.hexString(for: Data([0x00, 0x7F, 0xA4, 0xFF])) == "007fa4ff")
    }

    @Test
    func derivesAPNsEnvironmentFromSignedEntitlement() throws {
        #expect(try APNsEnvironment.usesSandbox(
            profileState: .loaded(apnsProfile(environment: "development")),
            fallback: false
        ))
        #expect(try !APNsEnvironment.usesSandbox(
            profileState: .loaded(apnsProfile(environment: "production")),
            fallback: true
        ))
    }

    @Test
    func readsAPNsEnvironmentFromEmbeddedProvisioningProfile() {
        let profile = apnsProfile(environment: "development")

        #expect(APNsEnvironment.entitlementValue(profileData: profile) == "development")
    }

    @Test
    func missingEmbeddedProvisioningProfileUsesCompileConfigurationFallback() throws {
        #expect(try APNsEnvironment.usesSandbox(profileState: .absent, fallback: true))
        #expect(try !APNsEnvironment.usesSandbox(profileState: .absent, fallback: false))
    }

    @Test
    func existingButUnusableEmbeddedProvisioningProfileFailsResolution() {
        #expect(throws: APNsEnvironmentResolutionError.invalidEmbeddedProvisioningProfile) {
            try APNsEnvironment.usesSandbox(profileState: .unreadable, fallback: false)
        }
        #expect(throws: APNsEnvironmentResolutionError.invalidEmbeddedProvisioningProfile) {
            try APNsEnvironment.usesSandbox(
                profileState: .loaded(Data("malformed".utf8)),
                fallback: false
            )
        }
        #expect(throws: APNsEnvironmentResolutionError.invalidEmbeddedProvisioningProfile) {
            try APNsEnvironment.usesSandbox(
                profileState: .loaded(apnsProfile(environment: "unknown")),
                fallback: false
            )
        }
    }

    @Test
    func unregisterStillSendsWhenEmbeddedProvisioningProfileIsUnusable() async throws {
        #expect(throws: APNsEnvironmentResolutionError.invalidEmbeddedProvisioningProfile) {
            try APNsEnvironment.usesSandbox(profileState: .unreadable, fallback: false)
        }
        #expect(throws: APNsEnvironmentResolutionError.invalidEmbeddedProvisioningProfile) {
            try APNsEnvironment.usesSandbox(
                profileState: .loaded(Data("malformed".utf8)),
                fallback: false
            )
        }

        let recorder = APNsUnregistrationRequestRecorder()
        let host = "apns-\(UUID().uuidString).example.com"
        APNsUnregistrationURLProtocolStub.recorders.register(recorder, for: host)
        defer { APNsUnregistrationURLProtocolStub.recorders.unregister(host: host) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [APNsUnregistrationURLProtocolStub.self]
        let client = APIClient(
            baseURL: URL(string: "https://\(host)/api/")!,
            session: URLSession(configuration: configuration)
        )

        try await APNsRegistrationAPI(client: client).unregister(deviceToken: "abc123")

        let request = try #require(recorder.request)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/api/auth/push/apns/unregister")
        let body = try #require(recorder.body)
        let json = try #require(
            JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        #expect(json["deviceToken"] as? String == "abc123")
        #expect(json["sandbox"] == nil)
    }

    @Test
    func foregroundNotificationsArePresentedInNotificationCenter() {
        #expect(NotificationAppDelegate.foregroundPresentationOptions.contains(.banner))
        #expect(NotificationAppDelegate.foregroundPresentationOptions.contains(.list))
        #expect(NotificationAppDelegate.foregroundPresentationOptions.contains(.sound))
        #expect(NotificationAppDelegate.foregroundPresentationOptions.contains(.badge))
    }

    @Test
    func persistsExplicitPushPreferenceAndDefaultsToEnabled() throws {
        let suiteName = "NotificationFeatureTests.pushPreference.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = APNsRegistrationManager(defaults: defaults)
        #expect(manager.isEnabled)

        manager.setEnabled(false)
        let restoredManager = APNsRegistrationManager(defaults: defaults)
        #expect(!restoredManager.isEnabled)

        restoredManager.setEnabled(true)
        #expect(APNsRegistrationManager(defaults: defaults).isEnabled)
    }

    @Test
    func freshInstallationPresentsPushToggleOffAndFirstEnableOpensPermissionPreprompt() async throws {
        let suiteName = "NotificationFeatureTests.freshPushInstallation.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let center = NotificationAuthorizationCenterMock(status: .notDetermined)
        let manager = APNsRegistrationManager(notificationCenter: center, defaults: defaults)
        await manager.refreshAuthorizationStatus()

        #expect(defaults.object(forKey: "dp-push-enabled") == nil)
        #expect(manager.isEnabled)
        #expect(!manager.isToggleOn)
        #expect(!manager.showsPermissionPreprompt)

        manager.requestPermission()

        #expect(manager.showsPermissionPreprompt)
    }

    @Test
    func authenticatedActivationShowsPrepromptForUndeterminedPermission() async throws {
        let suiteName = "NotificationFeatureTests.automaticPrompt.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let center = NotificationAuthorizationCenterMock(status: .notDetermined)
        let manager = APNsRegistrationManager(notificationCenter: center, defaults: defaults)

        await manager.activateForAuthenticatedSession()

        #expect(center.requestCount == 0)
        #expect(manager.authorizationStatus == .notDetermined)
        #expect(manager.registrationState == .idle)
        #expect(manager.showsPermissionPreprompt)
    }

    @Test
    func authenticatedActivationShowsAutomaticPrepromptOnlyOnce() async throws {
        let suiteName = "NotificationFeatureTests.automaticPromptOnce.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let center = NotificationAuthorizationCenterMock(status: .notDetermined)
        let manager = APNsRegistrationManager(notificationCenter: center, defaults: defaults)

        await manager.activateForAuthenticatedSession()
        #expect(manager.showsPermissionPreprompt)
        manager.showsPermissionPreprompt = false

        let restoredManager = APNsRegistrationManager(
            notificationCenter: center,
            defaults: defaults
        )
        await restoredManager.activateForAuthenticatedSession()

        #expect(!restoredManager.showsPermissionPreprompt)
        #expect(defaults.bool(forKey: "dp-push-permission-preprompt-shown"))
    }

    @Test(arguments: [UNAuthorizationStatus.authorized, .provisional, .denied])
    func authenticatedActivationDoesNotShowAutomaticPrepromptForResolvedPermission(
        status: UNAuthorizationStatus
    ) async throws {
        let suiteName = "NotificationFeatureTests.resolvedPermission.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let center = NotificationAuthorizationCenterMock(status: status)
        let manager = APNsRegistrationManager(notificationCenter: center, defaults: defaults)

        await manager.activateForAuthenticatedSession()

        #expect(!manager.showsPermissionPreprompt)
    }

    @Test
    func disabledPreferenceStaysDisabledDuringAuthenticatedActivation() async throws {
        let suiteName = "NotificationFeatureTests.disabledActivation.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "dp-push-enabled")
        let center = NotificationAuthorizationCenterMock(status: .notDetermined)
        let manager = APNsRegistrationManager(notificationCenter: center, defaults: defaults)

        await manager.activateForAuthenticatedSession()

        #expect(!manager.isEnabled)
        #expect(center.requestCount == 0)
        #expect(!manager.showsPermissionPreprompt)
    }

    @Test
    func reenablingPushRequestsRemoteRegistrationAgain() async throws {
        let suiteName = "NotificationFeatureTests.reenablePush.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let api = APNsRegistrationAPIMock()
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            api: api,
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )

        await manager.resumeRegistration()
        manager.setEnabled(false)
        manager.setEnabled(true)
        await manager.resumeRegistration()
        await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xAA]))

        #expect(registrar.registrationRequestCount == 2)
        #expect(await api.calls().registeredTokens == ["aa"])
        #expect(defaults.string(forKey: "dutypark.apns.device-token") == "aa")
        #expect(manager.registrationState == .registered)
    }

    @Test
    func lateSystemRegistrationCallbackAfterLogoutIsIgnored() async throws {
        let suiteName = "NotificationFeatureTests.lateSystemCallbackAfterLogout.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("aa", forKey: "dutypark.apns.device-token")
        let api = APNsRegistrationAPIMock(initialBoundToken: "aa")
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            api: api,
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )

        await manager.activateForAuthenticatedSession()
        await manager.unregister()
        manager.didFailToRegisterForRemoteNotifications()
        await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xBB]))

        #expect(registrar.registrationRequestCount == 1)
        #expect(await api.calls() == APNsRegistrationAPICalls(
            registeredTokens: [],
            unregisteredTokens: ["aa"]
        ))
        #expect(await api.boundToken() == nil)
        #expect(defaults.string(forKey: "dutypark.apns.device-token") == nil)
        #expect(manager.registrationState == .idle)
    }

    @Test
    func failedServerRegistrationCanRetryOnForegroundResume() async throws {
        let suiteName = "NotificationFeatureTests.failedServerRegistrationRetry.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let api = APNsRegistrationAPIMock(registerFailureCount: 1)
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            api: api,
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )

        await manager.resumeRegistration()
        await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xAA]))
        await manager.resumeRegistration()
        await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xAA]))

        #expect(registrar.registrationRequestCount == 2)
        #expect(await api.calls().registeredTokens == ["aa", "aa"])
        #expect(defaults.string(forKey: "dutypark.apns.device-token") == "aa")
        #expect(manager.registrationState == .registered)
    }

    @Test
    func failedSystemRegistrationCanRetryOnForegroundResume() async throws {
        let suiteName = "NotificationFeatureTests.failedSystemRegistrationRetry.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let api = APNsRegistrationAPIMock()
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            api: api,
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )

        await manager.resumeRegistration()
        manager.didFailToRegisterForRemoteNotifications()
        await manager.resumeRegistration()
        await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xAA]))

        #expect(registrar.registrationRequestCount == 2)
        #expect(await api.calls().registeredTokens == ["aa"])
        #expect(defaults.string(forKey: "dutypark.apns.device-token") == "aa")
        #expect(manager.registrationState == .registered)
    }

    @Test
    func failedRegistrationIsNotReportedAsEnabled() async throws {
        let suiteName = "NotificationFeatureTests.failedRegistrationToggleState.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )

        await manager.resumeRegistration()
        manager.didFailToRegisterForRemoteNotifications()

        #expect(
            manager.registrationState == .failed
                || manager.registrationState == .unsupported
        )
        #expect(!manager.isToggleOn)
    }

    @Test
    func failedRegistrationCanStillTurnUserPreferenceOff() async throws {
        let suiteName = "NotificationFeatureTests.failedRegistrationCanDisablePreference.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )

        await manager.resumeRegistration()
        manager.didFailToRegisterForRemoteNotifications()

        #expect(!manager.isToggleOn)
        #expect(manager.isUserPreferenceOn)

        // This mirrors the Settings binding's off branch after the failed
        // registration is displayed as off.
        manager.setEnabled(!manager.isUserPreferenceOn)
        await manager.unregister()

        #expect(!manager.isUserPreferenceOn)
        #expect(!manager.isEnabled)
    }

    @Test
    func systemRegistrationFailureExplainsSimulatorLimitation() async throws {
        let suiteName = "NotificationFeatureTests.simulatorRegistrationUnsupported.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )

        await manager.resumeRegistration()
        manager.didFailToRegisterForRemoteNotifications()

#if targetEnvironment(simulator)
        #expect(manager.registrationState == .unsupported)
#else
        #expect(manager.registrationState == .failed)
#endif
        #expect(!manager.isToggleOn)
    }

    @Test
    func newAccountRequestsRegistrationAfterPreviousAccountUnregisters() async throws {
        let suiteName = "NotificationFeatureTests.accountTransition.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let api = APNsRegistrationAPIMock()
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            api: api,
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )

        await manager.activateForAuthenticatedSession()
        await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xAA]))
        await manager.unregister()
        await manager.activateForAuthenticatedSession()
        await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xBB]))

        #expect(registrar.registrationRequestCount == 2)
        #expect(await api.calls() == APNsRegistrationAPICalls(
            registeredTokens: ["aa", "bb"],
            unregisteredTokens: ["aa"]
        ))
        #expect(await api.boundToken() == "bb")
        #expect(await api.events() == [
            .registered("aa"),
            .unregisterStarted("aa"),
            .unregisterFinished("aa"),
            .registered("bb")
        ])
        #expect(defaults.string(forKey: "dutypark.apns.device-token") == "bb")
        #expect(manager.registrationState == .registered)
    }

    @Test
    func lateUnregisterCannotRemoveAReenabledPushRegistration() async throws {
        let suiteName = "NotificationFeatureTests.lateUnregister.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("aa", forKey: "dutypark.apns.device-token")
        let api = APNsRegistrationAPIMock(
            initialBoundToken: "aa",
            delaysUnregister: true
        )
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            api: api,
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )

        manager.setEnabled(false)
        let unregisterTask = Task { await manager.unregister() }
        #expect(await api.waitUntilUnregisterStarts())

        manager.setEnabled(true)
        await manager.resumeRegistration()
        let registerTask = Task {
            await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xAA]))
        }
        for _ in 0..<100 {
            guard manager.registrationState == .idle else { break }
            await Task.yield()
        }
        for _ in 0..<100 {
            guard manager.registrationState == .registering else { break }
            await Task.yield()
        }

        #expect(await api.calls().registeredTokens.isEmpty)
        await api.releaseUnregister()
        await unregisterTask.value
        await registerTask.value

        #expect(registrar.registrationRequestCount == 1)
        #expect(await api.events() == [
            .unregisterStarted("aa"),
            .unregisterFinished("aa"),
            .registered("aa")
        ])
        #expect(await api.boundToken() == "aa")
        #expect(defaults.string(forKey: "dutypark.apns.device-token") == "aa")
        #expect(manager.registrationState == .registered)
    }

    @Test
    func logoutUnregistersAnInFlightFirstDeviceToken() async throws {
        let suiteName = "NotificationFeatureTests.inFlightFirstRegistrationLogout.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let api = APNsRegistrationAPIMock(delaysRegister: true)
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            api: api,
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )
        await manager.resumeRegistration()
        let registerTask = Task {
            await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xBB]))
        }
        #expect(await api.waitUntilRegisterStarts())
        var didLogout = false
        let logoutTask = Task {
            await manager.unregister()
            didLogout = true
        }
        for _ in 0..<100 { await Task.yield() }

        await api.releaseRegister()
        await registerTask.value
        await logoutTask.value

        #expect(didLogout)
        #expect(await api.events() == [
            .registered("bb"),
            .unregisterStarted("bb"),
            .unregisterFinished("bb")
        ])
        #expect(await api.boundToken() == nil)
        #expect(defaults.string(forKey: "dutypark.apns.device-token") == nil)
        #expect(manager.registrationState == .idle)
    }

    @Test
    func logoutUnregistersStoredAndInFlightReplacementTokens() async throws {
        let suiteName = "NotificationFeatureTests.inFlightReplacementLogout.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("aa", forKey: "dutypark.apns.device-token")
        let api = APNsRegistrationAPIMock(
            initialBoundToken: "aa",
            delaysRegister: true
        )
        let center = NotificationAuthorizationCenterMock(status: .authorized)
        let registrar = RemoteNotificationRegistrarMock()
        let manager = APNsRegistrationManager(
            api: api,
            notificationCenter: center,
            remoteNotificationRegistrar: registrar,
            defaults: defaults
        )
        await manager.resumeRegistration()
        let registerTask = Task {
            await manager.didRegisterForRemoteNotifications(deviceToken: Data([0xBB]))
        }
        #expect(await api.waitUntilRegisterStarts())
        var didLogout = false
        let logoutTask = Task {
            await manager.unregister()
            didLogout = true
        }
        for _ in 0..<100 { await Task.yield() }

        await api.releaseRegister()
        await registerTask.value
        await logoutTask.value

        #expect(didLogout)
        #expect(await api.events() == [
            .registered("bb"),
            .unregisterStarted("aa"),
            .unregisterFinished("aa"),
            .unregisterStarted("bb"),
            .unregisterFinished("bb")
        ])
        #expect(await api.boundToken() == nil)
        #expect(defaults.string(forKey: "dutypark.apns.device-token") == nil)
        #expect(manager.registrationState == .idle)
    }

    @Test
    func unregisterCompletesBeforeSessionCleanupContinues() async throws {
        let suiteName = "NotificationFeatureTests.rootLogout.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("abc123", forKey: "dutypark.apns.device-token")
        let api = APNsRegistrationAPIMock()
        let manager = APNsRegistrationManager(api: api, defaults: defaults)
        var logoutObservedPushUnregistration = false

        await manager.unregister()
        logoutObservedPushUnregistration = await api.calls().unregisteredTokens == ["abc123"]

        #expect(logoutObservedPushUnregistration)
    }

    @Test
    func unregisterWithoutPushTokenReturnsCleanly() async throws {
        let suiteName = "NotificationFeatureTests.rootLogoutWithoutToken.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let api = APNsRegistrationAPIMock()
        let manager = APNsRegistrationManager(api: api, defaults: defaults)
        var didLogout = false

        await manager.unregister()
        didLogout = true

        #expect(didLogout)
        #expect(await api.calls().unregisteredTokens.isEmpty)
        #expect(manager.registrationState == .idle)
    }

    @Test
    func unregisterFailureReturnsSoSessionCleanupCanContinue() async throws {
        let suiteName = "NotificationFeatureTests.rootLogoutUnregisterFailure.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("abc123", forKey: "dutypark.apns.device-token")
        let api = APNsRegistrationAPIMock(failsUnregister: true)
        let manager = APNsRegistrationManager(api: api, defaults: defaults)
        var didLogout = false

        await manager.unregister()
        didLogout = true

        #expect(didLogout)
        #expect(await api.calls().unregisteredTokens == ["abc123"])
        #expect(manager.registrationState == .failed)
    }

    @Test
    func acceptedAccountDeletionClearsStoredPushStateLocally() async throws {
        let suiteName = "NotificationFeatureTests.deletionCleanup.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("abc123", forKey: "dutypark.apns.device-token")
        let manager = APNsRegistrationManager(defaults: defaults)

        await manager.completeAccountDeletionCleanup()
        #expect(defaults.string(forKey: "dutypark.apns.device-token") == nil)
        #expect(manager.registrationState == .idle)
    }

    @Test
    func readsNotificationIdentifierFromSupportedAPNsPayloadShapes() {
        let id = UUID(uuidString: "ae71ee7d-3af9-4936-a6e8-75b9c0d37822")!

        #expect(NotificationPushCenter.notificationID(from: ["notificationId": id.uuidString]) == id)
        #expect(NotificationPushCenter.notificationID(from: [
            "data": ["notificationId": id.uuidString]
        ]) == id)
        #expect(NotificationPushCenter.notificationID(from: ["notificationId": "invalid"]) == nil)
    }

    private func decodeNotificationFixture() throws -> PageResponse<NotificationDTO> {
        let bundle = Bundle(for: NotificationFixtureBundleToken.self)
        let url = try #require(
            bundle.url(forResource: "notification-page", withExtension: "json", subdirectory: "Fixtures")
                ?? bundle.url(forResource: "notification-page", withExtension: "json")
        )
        return try JSONDecoder().decode(PageResponse<NotificationDTO>.self, from: Data(contentsOf: url))
    }

    private func apnsProfile(environment: String) -> Data {
        Data("""
            CMS prefix
            <?xml version="1.0" encoding="UTF-8"?>
            <plist version="1.0">
            <dict>
                <key>Entitlements</key>
                <dict><key>aps-environment</key><string>\(environment)</string></dict>
            </dict>
            </plist>
            CMS suffix
            """.utf8)
    }

    private func decodeInquiryNotification(subject: String?) throws -> NotificationDTO {
        let subjectJSON = subject.map { #""subject": "\#($0)""# } ?? #""subject": null"#
        return try JSONDecoder().decode(
            NotificationDTO.self,
            from: Data("""
                {
                  "id": "ae71ee7d-3af9-4936-a6e8-75b9c0d37822",
                  "type": "INQUIRY_ANSWERED",
                  "referenceType": "INQUIRY",
                  "referenceId": "6d2a4c86-1d8b-4c6f-9c1f-6a3a5b2f9c11",
                  "actorId": null,
                  "payload": {"version": 1, \(subjectJSON)},
                  "isRead": false,
                  "createdAt": "2026-08-12T09:51:51.163702"
                }
                """.utf8)
        )
    }

    private func decodeTodoAssignedNotification(actor: String, referenceID: String) throws -> NotificationDTO {
        try JSONDecoder().decode(
            NotificationDTO.self,
            from: Data("""
                {
                  "id": "ae71ee7d-3af9-4936-a6e8-75b9c0d37822",
                  "type": "TODO_ASSIGNED",
                  "referenceType": "TODO",
                  "referenceId": "\(referenceID)",
                  "actorId": 11,
                  "payload": {"version": 1, "actor": \(actor), "todoTitle": "Task"},
                  "isRead": false,
                  "createdAt": "2026-11-29T09:51:51.163702"
                }
                """.utf8)
        )
    }

    private func decodeAdminNotification(
        type: String, referenceType: String, referenceID: String, payload: String
    ) throws -> NotificationDTO {
        try JSONDecoder().decode(
            NotificationDTO.self,
            from: Data("""
                {
                  "id": "ae71ee7d-3af9-4936-a6e8-75b9c0d37822",
                  "type": "\(type)",
                  "referenceType": "\(referenceType)",
                  "referenceId": "\(referenceID)",
                  "actorId": null,
                  "payload": \(payload),
                  "isRead": false,
                  "createdAt": "2026-11-29T09:51:51.163702"
                }
                """.utf8)
        )
    }

    private func decodeNotification(
        type: String,
        referenceType: String,
        referenceID: String?,
        payloadVersion: Int = 1
    ) throws -> NotificationDTO {
        let referenceJSON = referenceID.map { #", "referenceId": "\#($0)""# } ?? ""
        return try JSONDecoder().decode(
            NotificationDTO.self,
            from: Data("""
                {
                  "id": "ae71ee7d-3af9-4936-a6e8-75b9c0d37822",
                  "type": "\(type)",
                  "referenceType": "\(referenceType)"\(referenceJSON),
                  "actorId": 11,
                  "payload": {"version": \(payloadVersion), "actor": null, "todoTitle": "Task"},
                  "isRead": false,
                  "createdAt": "2026-08-12T09:51:51.163702"
                }
                """.utf8)
        )
    }
}

private final class NotificationFixtureBundleToken {}

private struct NotificationOpenFailureAPI: NotificationAPIProtocol {
    func notifications(page: Int, size: Int) async throws -> PageResponse<NotificationDTO> {
        throw APIError.invalidResponse
    }

    func unreadNotifications() async throws -> [NotificationDTO] {
        throw APIError.invalidResponse
    }

    func count() async throws -> NotificationCountDTO {
        throw APIError.invalidResponse
    }

    func friendRequestCount() async throws -> Int {
        throw APIError.invalidResponse
    }

    func markAsRead(id: NotificationID) async throws -> NotificationDTO {
        throw APIError.invalidResponse
    }

    func markAllAsRead() async throws -> Int {
        throw APIError.invalidResponse
    }

    func delete(id: NotificationID) async throws {
        throw APIError.invalidResponse
    }

    func deleteAllRead() async throws -> Int {
        throw APIError.invalidResponse
    }
}

private final class APNsUnregistrationRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storedRequest: URLRequest?
    private var storedBody: Data?

    var request: URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return storedRequest
    }

    var body: Data? {
        lock.lock()
        defer { lock.unlock() }
        return storedBody
    }

    func record(_ request: URLRequest) {
        let body = request.httpBody ?? request.httpBodyStream.flatMap(Self.readBody)
        lock.lock()
        storedRequest = request
        storedBody = body
        lock.unlock()
    }

    private static func readBody(from stream: InputStream) -> Data? {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count < 0 { return nil }
            if count == 0 { return data }
            data.append(contentsOf: buffer.prefix(count))
        }
    }
}

private final class APNsUnregistrationRecorderStore: @unchecked Sendable {
    private let lock = NSLock()
    private var recorders: [String: APNsUnregistrationRequestRecorder] = [:]

    func register(_ recorder: APNsUnregistrationRequestRecorder, for host: String) {
        lock.lock()
        recorders[host] = recorder
        lock.unlock()
    }

    func unregister(host: String) {
        lock.lock()
        recorders[host] = nil
        lock.unlock()
    }

    func recorder(for host: String) -> APNsUnregistrationRequestRecorder? {
        lock.lock()
        defer { lock.unlock() }
        return recorders[host]
    }
}

private final class APNsUnregistrationURLProtocolStub: URLProtocol, @unchecked Sendable {
    static let recorders = APNsUnregistrationRecorderStore()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let host = url.host,
              let recorder = Self.recorders.recorder(for: host)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        recorder.record(request)
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        let data = Data(#"{"success":true}"#.utf8)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
private final class NotificationAuthorizationCenterMock: NotificationAuthorizationCenter {
    private let status: UNAuthorizationStatus
    private(set) var requestCount = 0

    init(status: UNAuthorizationStatus) {
        self.status = status
    }

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        requestCount += 1
        return true
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        status
    }
}

@MainActor
private final class RemoteNotificationRegistrarMock: RemoteNotificationRegistrar {
    private(set) var registrationRequestCount = 0

    func registerForRemoteNotifications() {
        registrationRequestCount += 1
    }
}

private struct APNsRegistrationAPICalls: Equatable, Sendable {
    let registeredTokens: [String]
    let unregisteredTokens: [String]
}

private enum APNsRegistrationAPIEvent: Equatable, Sendable {
    case registerFailed(String)
    case registered(String)
    case unregisterStarted(String)
    case unregisterFinished(String)
    case unregisterFailed(String)
}

private enum APNsRegistrationAPIMockError: Error {
    case registerFailed
    case unregisterFailed
}

private actor APNsRegistrationAPIMock: APNsRegistrationAPIProtocol {
    private var registeredTokens: [String] = []
    private var unregisteredTokens: [String] = []
    private var recordedEvents: [APNsRegistrationAPIEvent] = []
    private var currentBoundToken: String?
    private let delaysRegister: Bool
    private let delaysUnregister: Bool
    private var registerFailuresRemaining: Int
    private let failsUnregister: Bool
    private var registerStarted = false
    private var registerStartWaiters: [CheckedContinuation<Bool, Never>] = []
    private var registerReleaseRequested = false
    private var registerReleaseContinuation: CheckedContinuation<Void, Never>?
    private var unregisterStarted = false
    private var unregisterStartWaiters: [CheckedContinuation<Bool, Never>] = []
    private var unregisterReleaseRequested = false
    private var unregisterReleaseContinuation: CheckedContinuation<Void, Never>?

    init(
        initialBoundToken: String? = nil,
        delaysRegister: Bool = false,
        delaysUnregister: Bool = false,
        registerFailureCount: Int = 0,
        failsUnregister: Bool = false
    ) {
        currentBoundToken = initialBoundToken
        self.delaysRegister = delaysRegister
        self.delaysUnregister = delaysUnregister
        registerFailuresRemaining = registerFailureCount
        self.failsUnregister = failsUnregister
    }

    func register(deviceToken: String) async throws {
        registeredTokens.append(deviceToken)
        registerStarted = true
        let startWaiters = registerStartWaiters
        registerStartWaiters.removeAll()
        for waiter in startWaiters {
            waiter.resume(returning: true)
        }
        if delaysRegister, !registerReleaseRequested {
            await withCheckedContinuation { continuation in
                registerReleaseContinuation = continuation
            }
        }
        if registerFailuresRemaining > 0 {
            registerFailuresRemaining -= 1
            recordedEvents.append(.registerFailed(deviceToken))
            throw APNsRegistrationAPIMockError.registerFailed
        }
        recordedEvents.append(.registered(deviceToken))
        currentBoundToken = deviceToken
    }

    func unregister(deviceToken: String) async throws {
        unregisteredTokens.append(deviceToken)
        recordedEvents.append(.unregisterStarted(deviceToken))
        unregisterStarted = true
        let startWaiters = unregisterStartWaiters
        unregisterStartWaiters.removeAll()
        for waiter in startWaiters {
            waiter.resume(returning: true)
        }
        if delaysUnregister, !unregisterReleaseRequested {
            await withCheckedContinuation { continuation in
                unregisterReleaseContinuation = continuation
            }
        }
        if failsUnregister {
            recordedEvents.append(.unregisterFailed(deviceToken))
            throw APNsRegistrationAPIMockError.unregisterFailed
        }
        if currentBoundToken == deviceToken {
            currentBoundToken = nil
        }
        recordedEvents.append(.unregisterFinished(deviceToken))
    }

    func calls() -> APNsRegistrationAPICalls {
        APNsRegistrationAPICalls(
            registeredTokens: registeredTokens,
            unregisteredTokens: unregisteredTokens
        )
    }

    func events() -> [APNsRegistrationAPIEvent] {
        recordedEvents
    }

    func boundToken() -> String? {
        currentBoundToken
    }

    func waitUntilRegisterStarts() async -> Bool {
        if registerStarted {
            return true
        }
        return await withCheckedContinuation { continuation in
            registerStartWaiters.append(continuation)
        }
    }

    func releaseRegister() {
        registerReleaseRequested = true
        registerReleaseContinuation?.resume()
        registerReleaseContinuation = nil
    }

    func waitUntilUnregisterStarts() async -> Bool {
        if unregisterStarted {
            return true
        }
        return await withCheckedContinuation { continuation in
            unregisterStartWaiters.append(continuation)
        }
    }

    func releaseUnregister() {
        unregisterReleaseRequested = true
        unregisterReleaseContinuation?.resume()
        unregisterReleaseContinuation = nil
    }
}

private struct NotificationAPICallCounts: Equatable, Sendable {
    let list: Int
    let count: Int
    let friendCount: Int

    static let zero = NotificationAPICallCounts(list: 0, count: 0, friendCount: 0)
}

private actor NotificationAPIMock: NotificationAPIProtocol {
    private let page: PageResponse<NotificationDTO>
    private var listCalls = 0
    private var countCalls = 0
    private var friendCountCalls = 0

    init(page: PageResponse<NotificationDTO>) {
        self.page = page
    }

    func notifications(page: Int, size: Int) async throws -> PageResponse<NotificationDTO> {
        listCalls += 1
        return self.page
    }

    func unreadNotifications() async throws -> [NotificationDTO] {
        self.page.content.filter { !$0.isRead }
    }

    func count() async throws -> NotificationCountDTO {
        countCalls += 1
        return NotificationCountDTO(unreadCount: 1, totalCount: 1)
    }

    func friendRequestCount() async throws -> Int {
        friendCountCalls += 1
        return 2
    }

    func markAsRead(id: NotificationID) async throws -> NotificationDTO {
        try #require(page.content.first)
    }

    func markAllAsRead() async throws -> Int { 0 }

    func delete(id: NotificationID) async throws {}

    func deleteAllRead() async throws -> Int { 0 }

    func callCounts() -> NotificationAPICallCounts {
        NotificationAPICallCounts(
            list: listCalls,
            count: countCalls,
            friendCount: friendCountCalls
        )
    }
}

private actor NotificationRefreshGateAPIMock: NotificationAPIProtocol {
    private let page: PageResponse<NotificationDTO>
    private var listCalls = 0
    private var countCalls = 0
    private var friendCountCalls = 0
    private var requestStartWaiters: [CheckedContinuation<Void, Never>] = []
    private var listReleaseRequested = false
    private var listReleaseContinuation: CheckedContinuation<Void, Never>?

    init(page: PageResponse<NotificationDTO>) {
        self.page = page
    }

    func notifications(page: Int, size: Int) async throws -> PageResponse<NotificationDTO> {
        listCalls += 1
        resumeRequestStartWaitersIfNeeded()
        if !listReleaseRequested {
            await withCheckedContinuation { continuation in
                listReleaseContinuation = continuation
            }
        }
        return self.page
    }

    func unreadNotifications() async throws -> [NotificationDTO] { [] }

    func count() async throws -> NotificationCountDTO {
        countCalls += 1
        resumeRequestStartWaitersIfNeeded()
        return NotificationCountDTO(unreadCount: 1, totalCount: 1)
    }

    func friendRequestCount() async throws -> Int {
        friendCountCalls += 1
        resumeRequestStartWaitersIfNeeded()
        return 2
    }

    func markAsRead(id: NotificationID) async throws -> NotificationDTO {
        try #require(page.content.first)
    }

    func markAllAsRead() async throws -> Int { 0 }
    func delete(id: NotificationID) async throws {}
    func deleteAllRead() async throws -> Int { 0 }

    func waitUntilAllRequestsStart() async {
        guard !allRequestsStarted else { return }
        await withCheckedContinuation { continuation in
            requestStartWaiters.append(continuation)
        }
    }

    func releaseList() {
        listReleaseRequested = true
        listReleaseContinuation?.resume()
        listReleaseContinuation = nil
    }

    func callCounts() -> NotificationAPICallCounts {
        NotificationAPICallCounts(
            list: listCalls,
            count: countCalls,
            friendCount: friendCountCalls
        )
    }

    private var allRequestsStarted: Bool {
        listCalls > 0 && countCalls > 0 && friendCountCalls > 0
    }

    private func resumeRequestStartWaitersIfNeeded() {
        guard allRequestsStarted else { return }
        let waiters = requestStartWaiters
        requestStartWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}
