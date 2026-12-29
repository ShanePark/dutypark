import Foundation
import XCTest
@testable import Dutypark

@MainActor
final class HomeDashboardTests: XCTestCase {
    func testHomeFoundationStringsFollowTheSelectedLocale() {
        XCTAssertEqual(homeLocalized("home.offDuty", locale: Locale(identifier: "ko")), "휴무")
        XCTAssertEqual(homeLocalized("home.offDuty", locale: Locale(identifier: "en")), "Off")
    }

    /// The home grid and friend management list share the same deliberate hold
    /// before a friend becomes draggable.
    func testFriendLongPressUsesDeliberateActivationDelay() {
        XCTAssertEqual(DPFriendDragLayout.minimumPressDuration, 0.35)
        XCTAssertEqual(DPFriendDragLayout.maximumPressDistance, 10)
        XCTAssertEqual(DPFriendDragLayout.activationDistance, 4)
    }

    func testFriendDragMovesCardAfterItOverlapsTheNextCard() {
        let targets = [
            DPFriendDropTarget(memberID: 2, frame: CGRect(x: 0, y: 0, width: 300, height: 88)),
            DPFriendDropTarget(memberID: 3, frame: CGRect(x: 0, y: 96, width: 300, height: 88)),
            DPFriendDropTarget(memberID: 4, frame: CGRect(x: 0, y: 192, width: 300, height: 88))
        ]

        let reordered = DPFriendLiveOrder.reordered(
            [2, 3, 4],
            draggedID: 2,
            previewFrame: CGRect(x: 0, y: 20, width: 300, height: 88),
            targets: targets
        )

        XCTAssertEqual(reordered, [3, 2, 4])
    }

    func testFriendDragKeepsOrderBeforeCardsOverlap() {
        let targets = [
            DPFriendDropTarget(memberID: 2, frame: CGRect(x: 0, y: 0, width: 300, height: 88)),
            DPFriendDropTarget(memberID: 3, frame: CGRect(x: 0, y: 96, width: 300, height: 88))
        ]

        let reordered = DPFriendLiveOrder.reordered(
            [2, 3],
            draggedID: 2,
            previewFrame: CGRect(x: 0, y: 4, width: 300, height: 88),
            targets: targets
        )

        XCTAssertEqual(reordered, [2, 3])
    }

    func testFriendDragMovesCardAfterItOverlapsNextCardHorizontally() {
        let targets = [
            DPFriendDropTarget(memberID: 2, frame: CGRect(x: 0, y: 0, width: 88, height: 200)),
            DPFriendDropTarget(memberID: 3, frame: CGRect(x: 96, y: 0, width: 88, height: 200)),
            DPFriendDropTarget(memberID: 4, frame: CGRect(x: 192, y: 0, width: 88, height: 200))
        ]

        let reordered = FriendReorder.reordered(
            [2, 3, 4],
            draggedID: 2,
            previewFrame: CGRect(x: 20, y: 0, width: 88, height: 200),
            axis: .horizontal,
            framesByID: FriendReorder.framesByID(
                targets,
                memberID: \.memberID,
                frame: \.frame
            )
        )

        XCTAssertEqual(reordered, [3, 2, 4])
    }

    func testFriendDragReordersWithOnlyVisibleLazyStackTargets() {
        let targets = [
            DPFriendDropTarget(memberID: 21, frame: CGRect(x: 0, y: 0, width: 300, height: 88)),
            DPFriendDropTarget(memberID: 22, frame: CGRect(x: 0, y: 96, width: 300, height: 88)),
            DPFriendDropTarget(memberID: 23, frame: CGRect(x: 0, y: 192, width: 300, height: 88)),
            DPFriendDropTarget(memberID: 24, frame: CGRect(x: 0, y: 288, width: 300, height: 88))
        ]

        let reordered = DPFriendLiveOrder.reordered(
            [21, 22, 23, 24, 25, 26],
            draggedID: 21,
            previewFrame: CGRect(x: 0, y: 20, width: 300, height: 88),
            targets: targets
        )

        XCTAssertEqual(reordered, [22, 21, 23, 24, 25, 26])
    }

    func testLoadsBothDashboardSectionsAndKeepsFriendOrder() async throws {
        let myDashboard = try Self.decodeMyDashboard()
        let friendsDashboard = try Self.decodeFriendsDashboard()
        let viewModel = HomeViewModel(
            service: HomeServiceStub(my: myDashboard, friends: friendsDashboard)
        )

        await viewModel.refresh()

        XCTAssertEqual(viewModel.myDashboard?.member.name, "Shane")
        XCTAssertEqual(viewModel.receivedRequestCount, 2)
        XCTAssertEqual(viewModel.sentRequestCount, 1)
        XCTAssertEqual(viewModel.sortedFriends.map(\.member.id), [2, 3, 4])
    }

    func testOneFailedSectionDoesNotHideTheOtherSection() async throws {
        let friendsDashboard = try Self.decodeFriendsDashboard()
        let viewModel = HomeViewModel(
            service: PartialFailureHomeService(friends: friendsDashboard)
        )

        await viewModel.refresh()

        if case .failed = viewModel.myState {
            // Expected.
        } else {
            XCTFail("My dashboard should expose its error state")
        }
        XCTAssertEqual(viewModel.friendsDashboard?.friends.count, 3)
    }

    func testRetryingMyDashboardRecoversOnlyThatSection() async throws {
        let recoveredDashboard = try Self.decodeMyDashboard(named: "Recovered")
        let friendsDashboard = try Self.decodeFriendsDashboard()
        let service = RetryHomeService(
            myResults: [.failure(HomeServiceStubError.failed), .success(recoveredDashboard)],
            friends: friendsDashboard
        )
        let viewModel = HomeViewModel(service: service)

        await viewModel.refresh()
        await viewModel.retryMyDashboard()

        XCTAssertEqual(viewModel.myDashboard?.member.name, "Recovered")
        XCTAssertEqual(viewModel.friendsDashboard?.friends.count, 3)
        let counts = await service.requestCounts
        XCTAssertEqual(counts.my, 2)
        XCTAssertEqual(counts.friends, 1)
    }

    func testLoadIfNeededDoesNotReloadAnAlreadyLoadedDashboard() async throws {
        let service = CountingHomeService(
            my: try Self.decodeMyDashboard(),
            friends: try Self.decodeFriendsDashboard()
        )
        let viewModel = HomeViewModel(service: service)

        await viewModel.loadIfNeeded()
        await viewModel.loadIfNeeded()

        let counts = await service.requestCounts
        XCTAssertEqual(counts.my, 1)
        XCTAssertEqual(counts.friends, 1)
    }

    func testOverlappingRefreshesKeepTheNewestResponse() async throws {
        let service = ControlledHomeService()
        let viewModel = HomeViewModel(service: service)
        let staleDashboard = try Self.decodeMyDashboard(named: "Stale")
        let newestDashboard = try Self.decodeMyDashboard(named: "Newest")
        let staleFriendsDashboard = try Self.decodeFriendsDashboard(friendNamed: "Stale Friend")
        let newestFriendsDashboard = try Self.decodeFriendsDashboard(friendNamed: "Newest Friend")
        let firstRequests = HomeRequestCountSignal(description: "First refresh started both requests")
        await service.notifyWhenRequestCountsReach(my: 1, friends: 1, signal: firstRequests)

        let staleRefresh = Task { await viewModel.refresh() }
        await fulfillment(of: [firstRequests.expectation], timeout: 1)

        let secondRequests = HomeRequestCountSignal(description: "Second refresh started both requests")
        await service.notifyWhenRequestCountsReach(my: 2, friends: 2, signal: secondRequests)

        let newestRefresh = Task { await viewModel.refresh() }
        await fulfillment(of: [secondRequests.expectation], timeout: 1)

        await service.resolveMyRequest(at: 1, with: newestDashboard)
        await service.resolveFriendsRequest(at: 1, with: newestFriendsDashboard)
        await newestRefresh.value

        await service.resolveMyRequest(at: 0, with: staleDashboard)
        await service.resolveFriendsRequest(at: 0, with: staleFriendsDashboard)
        await staleRefresh.value

        XCTAssertEqual(viewModel.myDashboard?.member.name, "Newest")
        XCTAssertEqual(viewModel.sortedFriends.first?.member.name, "Newest Friend")
    }

    func testRefreshKeepsLoadedDashboardVisibleWhileRequestsAreInFlight() async throws {
        let service = ControlledHomeService()
        let viewModel = HomeViewModel(service: service)
        let initialMy = try Self.decodeMyDashboard()
        let initialFriends = try Self.decodeFriendsDashboard()
        let initialRequests = HomeRequestCountSignal(description: "Initial requests started")
        await service.notifyWhenRequestCountsReach(my: 1, friends: 1, signal: initialRequests)

        let initialLoad = Task { await viewModel.refresh() }
        await fulfillment(of: [initialRequests.expectation], timeout: 1)
        await service.resolveMyRequest(at: 0, with: initialMy)
        await service.resolveFriendsRequest(at: 0, with: initialFriends)
        await initialLoad.value

        let refreshRequests = HomeRequestCountSignal(description: "Refresh requests started")
        await service.notifyWhenRequestCountsReach(my: 2, friends: 2, signal: refreshRequests)
        let refresh = Task { await viewModel.refresh() }
        await fulfillment(of: [refreshRequests.expectation], timeout: 1)

        XCTAssertEqual(viewModel.myDashboard?.member.name, "Shane")
        XCTAssertEqual(viewModel.sortedFriends.map(\.member.id), [2, 3, 4])

        await service.resolveMyRequest(at: 1, with: initialMy)
        await service.resolveFriendsRequest(at: 1, with: initialFriends)
        await refresh.value
    }

    func testFriendsRetryKeepsLoadedFriendsVisibleWhileRequestIsInFlight() async throws {
        let service = ControlledHomeService()
        let viewModel = HomeViewModel(service: service)
        let my = try Self.decodeMyDashboard()
        let friends = try Self.decodeFriendsDashboard()
        let initialRequests = HomeRequestCountSignal(description: "Initial requests started")
        await service.notifyWhenRequestCountsReach(my: 1, friends: 1, signal: initialRequests)

        let initialLoad = Task { await viewModel.refresh() }
        await fulfillment(of: [initialRequests.expectation], timeout: 1)
        await service.resolveMyRequest(at: 0, with: my)
        await service.resolveFriendsRequest(at: 0, with: friends)
        await initialLoad.value

        let retryRequest = HomeRequestCountSignal(description: "Friends retry started")
        await service.notifyWhenRequestCountsReach(my: 1, friends: 2, signal: retryRequest)
        let retry = Task { await viewModel.retryFriendsDashboard() }
        await fulfillment(of: [retryRequest.expectation], timeout: 1)

        XCTAssertEqual(viewModel.sortedFriends.map(\.member.id), [2, 3, 4])

        await service.resolveFriendsRequest(at: 1, with: friends)
        await retry.value
    }

    func testOptimisticFriendOrderKeepsFriendContent() throws {
        let friends = try Self.decodeFriendsDashboard()
        let viewModel = HomeViewModel(
            service: HomeServiceStub(my: try Self.decodeMyDashboard(), friends: friends)
        )
        viewModel.replaceFriendsDashboardForMutation(friends)

        let snapshot = viewModel.friendsDashboard
        viewModel.setFriendOrder([4, 3, 2])

        XCTAssertEqual(viewModel.sortedFriends.map(\.member.id), [4, 3, 2])
        XCTAssertEqual(viewModel.sortedFriends.map(\.displayOrder), [0, 1, 2])
        XCTAssertEqual(viewModel.sortedFriends.first?.member.name, "Third")

        viewModel.replaceFriendsDashboardForMutation(snapshot)
        XCTAssertEqual(viewModel.friendsDashboard, snapshot)
    }

    func testFriendOrderUpdatesEveryFriend() throws {
        let friends = try Self.decodeFriendsDashboard()
        let viewModel = HomeViewModel(
            service: HomeServiceStub(my: try Self.decodeMyDashboard(), friends: friends)
        )
        viewModel.replaceFriendsDashboardForMutation(friends)

        viewModel.setFriendOrder([3, 2, 4])

        XCTAssertEqual(viewModel.sortedFriends.map(\.member.id), [3, 2, 4])
        XCTAssertEqual(viewModel.sortedFriends.map(\.displayOrder), [0, 1, 2])
    }

    func testHomeFriendGridAndNavigationLabels() throws {
        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")
        XCTAssertTrue(source.contains("LazyVGrid(columns: friendColumns"))
        XCTAssertTrue(source.contains("dynamicTypeSize.isAccessibilitySize ? 1 : 2"))
        XCTAssertFalse(source.contains("ScrollView(.horizontal"))
        XCTAssertTrue(source.contains("home.action.myCalendar"))
        XCTAssertTrue(source.contains("home.action.manageFriends"))
    }

    /// A friend without a team, or without a duty, must not shrink its card: both
    /// lines always render text, which is what keeps every card the same height.
    func testFriendCardAlwaysReservesTheTeamAndDutyLines() {
        XCTAssertEqual(HomeFriendCardLayout.teamLine(for: "간호1팀"), "간호1팀")
        XCTAssertFalse(HomeFriendCardLayout.teamLine(for: nil).isEmpty)
        XCTAssertFalse(HomeFriendCardLayout.teamLine(for: "").isEmpty)
        XCTAssertFalse(HomeFriendCardLayout.teamLine(for: "   ").isEmpty)
    }

    /// The round photo spans the text rows, including the duty, and stops growing on narrow
    /// cards so the name and duty stay readable.
    func testFriendCardPhotoSpansTheTextRowsAndLeavesRoomForThem() throws {
        XCTAssertEqual(HomeFriendCardLayout.photoDiameter(contentWidth: 140, textHeight: 80), 63, accuracy: 0.001)
        XCTAssertEqual(HomeFriendCardLayout.photoDiameter(contentWidth: 300, textHeight: 80), 80, accuracy: 0.001)

        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")
        let card = try XCTUnwrap(source.components(separatedBy: "private struct HomeFriendCard: View {").last)
        let columns = try XCTUnwrap(card.components(separatedBy: "HomeFriendCardColumns(spacing: DPSpacing.small) {").dropFirst().first)
        let photo = try XCTUnwrap(columns.range(of: "size: proxy.size"))
        let badge = try XCTUnwrap(columns.range(of: "HomeFriendDutyBadge(duty: friend.duty)"))
        XCTAssertLessThan(photo.lowerBound, badge.lowerBound)
        XCTAssertFalse(columns.contains("shape: .roundedRectangle"))
    }

    /// The badges draw white text, which `textMuted` is too light to carry in dark mode.
    func testDutyBadgesWithoutAColorUseTheDutyFallback() throws {
        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")
        XCTAssertEqual(source.components(separatedBy: "parsedColor?.color ?? DPColor.dutyFallback").count, 3)
        XCTAssertFalse(source.contains("?? DPColor.textMuted"))
    }

    func testFriendCardDutyLineDistinguishesMissingInformationFromOffDuty() {
        let korean = Locale(identifier: "ko")
        XCTAssertEqual(
            HomeFriendCardLayout.dutyLine(for: Self.duty(type: "주간"), locale: korean),
            "주간"
        )
        XCTAssertEqual(
            HomeFriendCardLayout.dutyLine(for: Self.duty(type: nil), locale: korean),
            "휴무"
        )
        XCTAssertEqual(
            HomeFriendCardLayout.dutyLine(for: Self.duty(type: "  "), locale: korean),
            "휴무"
        )
        XCTAssertEqual(HomeFriendCardLayout.dutyLine(for: Self.duty(type: "OFF"), locale: korean), "OFF")
        XCTAssertEqual(HomeFriendCardLayout.dutyLine(for: nil, locale: korean), "정보 없음")
        XCTAssertEqual(HomeFriendCardLayout.dutyLine(for: nil, locale: Locale(identifier: "en")), "No info")
    }

    func testHomeFriendGridUsesSharedReorderGestureAndGridDropTargets() throws {
        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")

        for expected in [
            "DPFriendReorderGesture",
            "DPFriendDropTargetPreferenceKey",
            "DPFriendLiveOrder",
            "dpDragFeedback",
            "dpDragSourceSlot",
            "dpPressProgress",
            "consumeDragSuppression",
            "saveFriendOrder",
            "setFriendOrder(memberIDs)",
            "home.action.moveUp",
            "home.action.moveDown"
        ] {
            XCTAssertTrue(source.contains(expected), "HomeView should reference \(expected)")
        }
        XCTAssertTrue(source.contains("HomeFriendGridDragPolicy.reordered("))
    }

    func testHomeNavigationAndFriendOrderMutationsUseSemanticHaptics() throws {
        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")

        XCTAssertTrue(source.contains("DPHapticCenter.shared.emit(.routine)"))
        XCTAssertTrue(source.contains("DPHapticCenter.shared.emit(.success)"))
        XCTAssertTrue(source.contains("DPHapticCenter.shared.emit(.error)"))
    }

    func testHomeFriendGridLocksPageScrollDuringDragButKeepsVerticalAutoScroll() throws {
        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")
        XCTAssertTrue(source.contains(".scrollDisabled(draggedFriendID != nil)"))
        XCTAssertTrue(source.contains("direction == .forward ? .bottom : .top"))
    }

    /// A loading spinner shorter than the loaded section makes the friends panel
    /// jump down when the dashboard arrives. Each loading branch lays out the
    /// loaded section, hidden, so the panel already has its loaded height.
    func testLoadingPanelsReserveTheLoadedSectionHeight() throws {
        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")
        let loadingBranches = source.components(separatedBy: "case .idle, .loading:").dropFirst()
            .map { $0.components(separatedBy: "case .failed:")[0] }
        XCTAssertEqual(loadingBranches.count, 2)

        let myLoading = try XCTUnwrap(loadingBranches.first)
        XCTAssertTrue(myLoading.contains("myDashboardContent(HomeLoadingPlaceholder.myDashboard)"))
        XCTAssertTrue(myLoading.contains(".hidden()"))
        XCTAssertTrue(myLoading.contains("loadingState"))

        let friendsLoading = try XCTUnwrap(loadingBranches.last)
        XCTAssertTrue(friendsLoading.contains("friend: HomeLoadingPlaceholder.friend"))
        XCTAssertTrue(friendsLoading.contains("LazyVGrid(columns: friendColumns"))
        XCTAssertTrue(friendsLoading.contains(".hidden()"))
        XCTAssertTrue(friendsLoading.contains("loadingState"))
    }

    func testLoadingPlaceholdersMatchTheCommonLoadedLayout() {
        XCTAssertTrue(HomeLoadingPlaceholder.myDashboard.schedules.isEmpty)
        XCTAssertNotNil(HomeLoadingPlaceholder.myDashboard.duty)
        XCTAssertNotNil(HomeLoadingPlaceholder.friend.duty)
    }

    func testHomeFriendCardLinesNeverShrinkTheirFont() throws {
        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")

        XCTAssertFalse(
            source.contains(".minimumScaleFactor("),
            "A shrinking line breaks the grid's uniform card height"
        )
    }

    func testHomeMultiDayScheduleCounterMatchesTheDayDetailFormat() throws {
        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")

        XCTAssertTrue(source.contains("text += \" (\\(daysFromStart)/\\(totalDays))\""))
        XCTAssertFalse(
            source.contains("[\\(daysFromStart)/\\(totalDays)]"),
            "Home must not use the bracketed day counter"
        )
    }

    /// Today's date on the dashboard uses the shared display format, "2026.11.29 (일)".
    func testHomeTodayDateUsesTheSharedDisplayFormat() throws {
        let source = try Self.projectSource(at: "Dutypark/Features/Home/HomeView.swift")

        XCTAssertTrue(source.contains("Text(verbatim: DPDisplayDateFormat.date(Date.now))"))
        XCTAssertFalse(source.contains(".month(.wide).day().weekday(.wide)"))
    }

    private nonisolated static func duty(type: String?) -> DutyDTO {
        DutyDTO(
            year: 2026,
            month: 8,
            day: 20,
            dutyType: type,
            dutyColor: type == nil ? nil : "#2563EB",
            isOff: type == nil,
            dutyTypeId: nil,
            source: .pattern
        )
    }

    private nonisolated static func projectSource(at path: String) throws -> String {
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: path)
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }

    func testSectionRetryWinsAgainstAnOlderFullRefreshForThatSection() async throws {
        let service = ControlledHomeService()
        let viewModel = HomeViewModel(service: service)
        let staleDashboard = try Self.decodeMyDashboard(named: "Stale")
        let retriedDashboard = try Self.decodeMyDashboard(named: "Retried")
        let friendsDashboard = try Self.decodeFriendsDashboard()
        let refreshRequests = HomeRequestCountSignal(description: "Full refresh started")
        await service.notifyWhenRequestCountsReach(my: 1, friends: 1, signal: refreshRequests)

        let fullRefresh = Task { await viewModel.refresh() }
        await fulfillment(of: [refreshRequests.expectation], timeout: 1)

        let retryRequest = HomeRequestCountSignal(description: "My dashboard retry started")
        await service.notifyWhenRequestCountsReach(my: 2, friends: 1, signal: retryRequest)

        let retry = Task { await viewModel.retryMyDashboard() }
        await fulfillment(of: [retryRequest.expectation], timeout: 1)

        await service.resolveMyRequest(at: 1, with: retriedDashboard)
        await retry.value
        await service.resolveMyRequest(at: 0, with: staleDashboard)
        await service.resolveFriendsRequest(at: 0, with: friendsDashboard)
        await fullRefresh.value

        XCTAssertEqual(viewModel.myDashboard?.member.name, "Retried")
        XCTAssertEqual(viewModel.friendsDashboard?.friends.count, 3)
    }

    func testServiceUsesTheExistingWebDashboardEndpoints() async throws {
        let recorder = HomeRequestRecorder()
        HomeURLProtocolStub.handler = { request in
            recorder.append(request.url?.path ?? "")
            let body: String
            switch request.url?.path {
            case "/api/dashboard/my":
                body = Self.myDashboardJSON
            case "/api/dashboard/friends":
                body = Self.friendsDashboardJSON
            default:
                return Self.response(request, status: 404, body: "")
            }
            return Self.response(request, status: 200, body: body)
        }
        defer { HomeURLProtocolStub.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HomeURLProtocolStub.self]
        let client = APIClient(
            baseURL: URL(string: "https://dutypark.test/api/")!,
            session: URLSession(configuration: configuration)
        )
        let service = HomeDashboardService(client: client)

        _ = try await service.loadMyDashboard()
        _ = try await service.loadFriendsDashboard()

        XCTAssertEqual(recorder.paths, ["/api/dashboard/my", "/api/dashboard/friends"])
    }

    private nonisolated static func decodeMyDashboard() throws -> DashboardMyDetailDTO {
        try JSONDecoder().decode(DashboardMyDetailDTO.self, from: Data(myDashboardJSON.utf8))
    }

    private nonisolated static func decodeMyDashboard(named name: String) throws -> DashboardMyDetailDTO {
        let json = myDashboardJSON.replacingOccurrences(of: "\"name\": \"Shane\"", with: "\"name\": \"\(name)\"")
        return try JSONDecoder().decode(DashboardMyDetailDTO.self, from: Data(json.utf8))
    }

    private nonisolated static func decodeFriendsDashboard() throws -> DashboardFriendInfoDTO {
        try JSONDecoder().decode(DashboardFriendInfoDTO.self, from: Data(friendsDashboardJSON.utf8))
    }

    private nonisolated static func decodeFriendsDashboard(
        friendNamed name: String
    ) throws -> DashboardFriendInfoDTO {
        let json = friendsDashboardJSON.replacingOccurrences(
            of: "\"name\":\"First\"",
            with: "\"name\":\"\(name)\""
        )
        return try JSONDecoder().decode(DashboardFriendInfoDTO.self, from: Data(json.utf8))
    }

    private nonisolated static func response(
        _ request: URLRequest,
        status: Int,
        body: String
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

    private nonisolated static let myDashboardJSON = """
        {
          "member": {
            "id": 1,
            "name": "Shane",
            "email": "test@duty.park",
            "teamId": 7,
            "team": "Dutypark",
            "calendarVisibility": "FRIENDS",
            "kakaoId": null,
            "naverId": null,
            "hasPassword": true,
            "hasProfilePhoto": false,
            "profilePhotoVersion": 0
          },
          "duty": {
            "year": 2026,
            "month": 8,
            "day": 12,
            "dutyType": "Day",
            "dutyColor": "#FACC15",
            "isOff": false,
            "dutyTypeId": 11,
            "source": "PATTERN"
          },
          "schedules": []
        }
        """

    private nonisolated static let friendsDashboardJSON = """
        {
          "friends": [
            {
              "member": {"id":4,"name":"Third","teamId":7,"team":"Dutypark","hasProfilePhoto":false,"profilePhotoVersion":0},
              "duty": null,
              "schedules": [],
              "isFamily": false,
              "displayOrder": 2
            },
            {
              "member": {"id":3,"name":"Second","teamId":7,"team":"Dutypark","hasProfilePhoto":false,"profilePhotoVersion":0},
              "duty": null,
              "schedules": [],
              "isFamily": false,
              "displayOrder": 1
            },
            {
              "member": {"id":2,"name":"First","teamId":7,"team":"Dutypark","hasProfilePhoto":false,"profilePhotoVersion":0},
              "duty": null,
              "schedules": [],
              "isFamily": true,
              "displayOrder": 0
            }
          ],
          "pendingRequestsTo": [
            {
              "id": 10,
              "fromMember": {"id":5,"name":"Received One","teamId":null,"team":null,"hasProfilePhoto":false,"profilePhotoVersion":0},
              "toMember": {"id":1,"name":"Shane","teamId":7,"team":"Dutypark","hasProfilePhoto":false,"profilePhotoVersion":0},
              "status": "PENDING",
              "createdAt": null,
              "requestType": "FRIEND_REQUEST"
            },
            {
              "id": 12,
              "fromMember": {"id":7,"name":"Received Two","teamId":null,"team":null,"hasProfilePhoto":false,"profilePhotoVersion":0},
              "toMember": {"id":1,"name":"Shane","teamId":7,"team":"Dutypark","hasProfilePhoto":false,"profilePhotoVersion":0},
              "status": "PENDING",
              "createdAt": null,
              "requestType": "FRIEND_REQUEST"
            }
          ],
          "pendingRequestsFrom": [
            {
              "id": 11,
              "fromMember": {"id":1,"name":"Shane","teamId":7,"team":"Dutypark","hasProfilePhoto":false,"profilePhotoVersion":0},
              "toMember": {"id":6,"name":"Sent","teamId":null,"team":null,"hasProfilePhoto":false,"profilePhotoVersion":0},
              "status": "PENDING",
              "createdAt": null,
              "requestType": "FRIEND_REQUEST"
            }
          ]
        }
        """
}

private nonisolated struct HomeServiceStub: HomeDashboardServing {
    let my: DashboardMyDetailDTO
    let friends: DashboardFriendInfoDTO

    func loadMyDashboard() async throws -> DashboardMyDetailDTO { my }
    func loadFriendsDashboard() async throws -> DashboardFriendInfoDTO { friends }
}

private nonisolated struct PartialFailureHomeService: HomeDashboardServing {
    let friends: DashboardFriendInfoDTO

    func loadMyDashboard() async throws -> DashboardMyDetailDTO {
        throw HomeServiceStubError.failed
    }

    func loadFriendsDashboard() async throws -> DashboardFriendInfoDTO { friends }
}

private nonisolated enum HomeServiceStubError: Error {
    case failed
}

private actor CountingHomeService: HomeDashboardServing {
    let my: DashboardMyDetailDTO
    let friends: DashboardFriendInfoDTO
    private var myRequestCount = 0
    private var friendsRequestCount = 0

    init(my: DashboardMyDetailDTO, friends: DashboardFriendInfoDTO) {
        self.my = my
        self.friends = friends
    }

    var requestCounts: (my: Int, friends: Int) {
        (myRequestCount, friendsRequestCount)
    }

    func loadMyDashboard() async throws -> DashboardMyDetailDTO {
        myRequestCount += 1
        return my
    }

    func loadFriendsDashboard() async throws -> DashboardFriendInfoDTO {
        friendsRequestCount += 1
        return friends
    }
}

private actor RetryHomeService: HomeDashboardServing {
    private var myResults: [Result<DashboardMyDetailDTO, Error>]
    let friends: DashboardFriendInfoDTO
    private var myRequestCount = 0
    private var friendsRequestCount = 0

    init(
        myResults: [Result<DashboardMyDetailDTO, Error>],
        friends: DashboardFriendInfoDTO
    ) {
        self.myResults = myResults
        self.friends = friends
    }

    var requestCounts: (my: Int, friends: Int) {
        (myRequestCount, friendsRequestCount)
    }

    func loadMyDashboard() async throws -> DashboardMyDetailDTO {
        let result = myResults[myRequestCount]
        myRequestCount += 1
        return try result.get()
    }

    func loadFriendsDashboard() async throws -> DashboardFriendInfoDTO {
        friendsRequestCount += 1
        return friends
    }
}

private actor ControlledHomeService: HomeDashboardServing {
    private struct RequestCountObserver: Sendable {
        let my: Int
        let friends: Int
        let signal: HomeRequestCountSignal
    }

    private var myContinuations: [CheckedContinuation<DashboardMyDetailDTO, Error>] = []
    private var friendsContinuations: [CheckedContinuation<DashboardFriendInfoDTO, Error>] = []
    private var requestCountObservers: [RequestCountObserver] = []

    func loadMyDashboard() async throws -> DashboardMyDetailDTO {
        try await withCheckedThrowingContinuation { continuation in
            myContinuations.append(continuation)
            notifyRequestCountObservers()
        }
    }

    func loadFriendsDashboard() async throws -> DashboardFriendInfoDTO {
        try await withCheckedThrowingContinuation { continuation in
            friendsContinuations.append(continuation)
            notifyRequestCountObservers()
        }
    }

    func notifyWhenRequestCountsReach(
        my: Int,
        friends: Int,
        signal: HomeRequestCountSignal
    ) {
        if myContinuations.count >= my, friendsContinuations.count >= friends {
            signal.fulfill()
        } else {
            requestCountObservers.append(RequestCountObserver(my: my, friends: friends, signal: signal))
        }
    }

    func resolveMyRequest(at index: Int, with dashboard: DashboardMyDetailDTO) {
        myContinuations[index].resume(returning: dashboard)
    }

    func resolveFriendsRequest(at index: Int, with dashboard: DashboardFriendInfoDTO) {
        friendsContinuations[index].resume(returning: dashboard)
    }

    private func notifyRequestCountObservers() {
        requestCountObservers.removeAll { observer in
            guard myContinuations.count >= observer.my,
                  friendsContinuations.count >= observer.friends else {
                return false
            }
            observer.signal.fulfill()
            return true
        }
    }
}

private final class HomeRequestCountSignal: @unchecked Sendable {
    let expectation: XCTestExpectation

    init(description: String) {
        expectation = XCTestExpectation(description: description)
    }

    func fulfill() {
        expectation.fulfill()
    }
}

private final class HomeRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storedPaths: [String] = []

    var paths: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storedPaths
    }

    func append(_ path: String) {
        lock.lock()
        storedPaths.append(path)
        lock.unlock()
    }
}

private final class HomeURLProtocolStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            fatalError("HomeURLProtocolStub.handler is not set")
        }
        let (response, data) = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
