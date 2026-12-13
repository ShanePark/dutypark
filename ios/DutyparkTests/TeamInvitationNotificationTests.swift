import Foundation
import Testing
@testable import Dutypark

@MainActor
@Suite(.serialized)
struct TeamInvitationNotificationTests {
    private static let invitationID = UUID(uuidString: "5d8e6f0a-1b2c-4d3e-8f90-a1b2c3d4e5f6")!

    @Test
    func decodesTheTeamInvitationContract() throws {
        let notification = try Self.invitation()

        #expect(notification.type == .teamInviteReceived)
        #expect(notification.type.rawValue == "TEAM_INVITE_RECEIVED")
        #expect(notification.referenceType == .team)
        #expect(notification.referenceType?.rawValue == "TEAM")
        #expect(notification.referenceId == "7")
        #expect(notification.actorId == 11)
        #expect(notification.payload.teamName == "Night shift")
        #expect(notification.payload.actor?.name == "Minji")
    }

    @Test
    func invitationIsAnsweredOnItsRowInsteadOfOpeningAScreen() throws {
        let notification = try Self.invitation()

        #expect(NotificationRoute(notification: notification) == nil)
        #expect(RootNotificationDropdownPolicy.opensInFullList(notification))
        #expect(RootNotificationDropdownPolicy.opensInFullList(
            try Self.invitation(type: "FRIEND_REQUEST_RECEIVED", referenceType: "FRIEND_REQUEST")
        ) == false)
    }

    @Test
    func messageNamesTheInviterAndTheTeam() throws {
        for locale in [Locale(identifier: "ko"), Locale(identifier: "en")] {
            let message = NotificationPresentation.message(for: try Self.invitation(), locale: locale)
            let expected = String(
                format: AppLocalization.string(
                    "notifications.items.teamInviteReceived",
                    table: "Notifications",
                    locale: locale
                ),
                locale: locale,
                "Minji",
                "Night shift"
            )

            #expect(message == expected)
            #expect(message.contains("Minji"))
            #expect(message.contains("Night shift"))
        }
    }

    @Test
    func messageWithoutTheInviterStillNamesTheTeam() throws {
        let data = Data("""
            {
              "id": "\(Self.invitationID.uuidString)",
              "type": "TEAM_INVITE_RECEIVED",
              "referenceType": "TEAM",
              "referenceId": "7",
              "actorId": null,
              "payload": {"version": 1, "actor": null, "teamName": "Night shift"},
              "isRead": true,
              "createdAt": "2026-12-13T09:30:00"
            }
            """.utf8)
        let notification = try JSONDecoder().decode(NotificationDTO.self, from: data)

        for locale in [Locale(identifier: "ko"), Locale(identifier: "en")] {
            let expected = String(
                format: AppLocalization.string(
                    "notifications.items.teamInviteReceivedFallback",
                    table: "Notifications",
                    locale: locale
                ),
                locale: locale,
                "Night shift"
            )
            #expect(NotificationPresentation.message(for: notification, locale: locale) == expected)
        }
    }

    @Test
    func decisionNoticesUseTheSharedTeamKeys() {
        #expect(TeamInvitationCopy.resultKey(for: .accept) == "team.invite.joined")
        #expect(TeamInvitationCopy.resultKey(for: .reject) == "team.invite.rejected")
    }

    @Test
    func failedDecisionShowsATranslatedServerReasonOrTheGenericFailure() {
        let generic = AppLocalization.string("team.invite.failed", table: "Team")

        #expect(TeamInvitationCopy.failureMessage(
            for: APIError.server(status: 410, code: "team.invite.expired")
        ) == APIErrorLocalization.message(code: "team.invite.expired"))
        #expect(TeamInvitationCopy.failureMessage(
            for: APIError.server(status: 410, code: "team.invite.expired")
        ) != generic)
        #expect(TeamInvitationCopy.failureMessage(
            for: APIError.server(status: 500, code: "unknown.code")
        ) == generic)
        #expect(TeamInvitationCopy.failureMessage(for: APIError.server(status: 500, code: nil)) == generic)
        #expect(TeamInvitationCopy.failureMessage(for: APIError.transport) == generic)
    }

    @Test
    func decisionsPostToTheInvitationEndpointWithoutABody() async throws {
        let host = "team-invitation-\(UUID().uuidString.lowercased()).test"
        let recorder = TeamInvitationRequestRecorder()
        TeamInvitationURLProtocolStub.recorders.register(recorder, for: host)
        defer { TeamInvitationURLProtocolStub.recorders.unregister(host: host) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TeamInvitationURLProtocolStub.self]
        let api = TeamInvitationAPI(client: APIClient(
            baseURL: URL(string: "https://\(host)/api/")!,
            session: URLSession(configuration: configuration)
        ))

        try await api.decide(notificationID: Self.invitationID, decision: .accept)
        try await api.decide(notificationID: Self.invitationID, decision: .reject)

        let requests = recorder.requests
        #expect(requests.map(\.httpMethod) == ["POST", "POST"])
        #expect(requests.map { $0.url?.path.lowercased() } == [
            "/api/teams/invitations/\(Self.invitationID.uuidString.lowercased())/accept",
            "/api/teams/invitations/\(Self.invitationID.uuidString.lowercased())/reject",
        ])
        #expect(requests.allSatisfy { $0.httpBody == nil && $0.httpBodyStream == nil })
    }

    @Test
    func acceptingRemovesTheInvitationReloadsAndEmitsOneSuccess() async throws {
        let invitation = try Self.invitation(isRead: true)
        let api = TeamInvitationNotificationAPIMock(content: [invitation], unreadCount: 3)
        let decisions = TeamInvitationAPIMock()
        let haptics = DPHapticCenter()
        let store = NotificationStore(api: api, teamInvitations: decisions, haptics: haptics)
        await store.refresh()
        #expect(store.notifications.map(\.id) == [invitation.id])
        #expect(haptics.event == nil)
        await api.setContent([], unreadCount: 2)

        let decided = try await store.decideTeamInvitation(invitation, decision: .accept)

        #expect(decided)
        #expect(await decisions.calls() == [TeamInvitationAPIMock.Call(id: invitation.id, decision: .accept)])
        #expect(store.notifications.isEmpty)
        #expect(store.unreadCount == 2)
        #expect(await api.listCalls() == 2)
        #expect(haptics.event?.kind == .success)
        #expect(haptics.event?.id == 1)
        #expect(store.decidingTeamInvitationIDs.isEmpty)
    }

    @Test
    func rejectingAnUnreadInvitationLowersTheUnreadCountEvenBeforeTheReload() async throws {
        let invitation = try Self.invitation(isRead: false)
        let api = TeamInvitationNotificationAPIMock(content: [invitation], unreadCount: 1, failsReload: true)
        let decisions = TeamInvitationAPIMock()
        let haptics = DPHapticCenter()
        let store = NotificationStore(api: api, teamInvitations: decisions, haptics: haptics)
        await store.refresh()

        let decided = try await store.decideTeamInvitation(invitation, decision: .reject)

        #expect(decided)
        #expect(await decisions.calls() == [TeamInvitationAPIMock.Call(id: invitation.id, decision: .reject)])
        #expect(store.notifications.isEmpty)
        #expect(store.unreadCount == 0)
        #expect(haptics.event?.kind == .success)
        #expect(haptics.event?.id == 1)
    }

    @Test
    func failedDecisionKeepsTheInvitationAndEmitsOneError() async throws {
        let invitation = try Self.invitation()
        let api = TeamInvitationNotificationAPIMock(content: [invitation], unreadCount: 1)
        let decisions = TeamInvitationAPIMock(fails: true)
        let haptics = DPHapticCenter()
        let store = NotificationStore(api: api, teamInvitations: decisions, haptics: haptics)
        await store.refresh()

        await #expect(throws: APIError.invalidResponse) {
            try await store.decideTeamInvitation(invitation, decision: .accept)
        }

        #expect(store.notifications.map(\.id) == [invitation.id])
        #expect(store.unreadCount == 1)
        #expect(await api.listCalls() == 1)
        #expect(haptics.event?.kind == .error)
        #expect(haptics.event?.id == 1)
        #expect(store.decidingTeamInvitationIDs.isEmpty)
    }

    @Test
    func repeatedOrNonInvitationDecisionsSendNothingAndStaySilent() async throws {
        let invitation = try Self.invitation()
        let api = TeamInvitationNotificationAPIMock(content: [invitation], unreadCount: 1)
        let decisions = TeamInvitationAPIMock(holdsFirstCall: true)
        let haptics = DPHapticCenter()
        let store = NotificationStore(api: api, teamInvitations: decisions, haptics: haptics)
        await store.refresh()

        let first = Task { try await store.decideTeamInvitation(invitation, decision: .accept) }
        await decisions.waitUntilFirstCallStarts()
        #expect(store.decidingTeamInvitationIDs == [invitation.id])

        let duplicate = try await store.decideTeamInvitation(invitation, decision: .reject)
        let friendRequest = try Self.invitation(type: "FRIEND_REQUEST_RECEIVED", referenceType: "FRIEND_REQUEST")
        let wrongType = try await store.decideTeamInvitation(friendRequest, decision: .accept)

        #expect(duplicate == false)
        #expect(wrongType == false)
        #expect(haptics.event == nil)

        await decisions.releaseFirstCall()
        #expect(try await first.value)
        #expect(await decisions.calls().count == 1)
        #expect(haptics.event?.kind == .success)
        #expect(haptics.event?.id == 1)
    }

    @Test
    func deletingReadNotificationsKeepsReadInvitationsThatAreStillPending() async throws {
        let invitation = try Self.invitation(isRead: true)
        let readNotice = try Self.invitation(
            id: UUID(uuidString: "6e9f7a1b-2c3d-4e4f-9a01-b2c3d4e5f6a7")!,
            type: "FRIEND_REQUEST_ACCEPTED",
            referenceType: "MEMBER",
            isRead: true
        )
        let api = TeamInvitationNotificationAPIMock(content: [invitation, readNotice], unreadCount: 0)
        let store = NotificationStore(api: api, teamInvitations: TeamInvitationAPIMock(), haptics: DPHapticCenter())
        await store.refresh()

        try await store.deleteAllRead()

        // The server keeps a pending invitation, so the list must not hide it until the next reload.
        #expect(store.notifications.map(\.id) == [invitation.id])
    }

    @Test
    func acceptedInvitationRefreshesMembershipAndTheTeamTab() throws {
        let iosDirectory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let root = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/App/RootTabView.swift"),
            encoding: .utf8
        )
        let center = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/Features/Notifications/NotificationCenterView.swift"),
            encoding: .utf8
        )
        let team = try String(
            contentsOf: iosDirectory.appending(path: "Dutypark/Features/Team/TeamView.swift"),
            encoding: .utf8
        )

        #expect(root.contains("onTeamInvitationAccepted: teamMembershipDidChange"))
        #expect(root.contains("_ = await session.refreshCurrentMember()\n        teamRefreshRequestID &+= 1"))
        #expect(root.contains("refreshRequestID: teamRefreshRequestID"))
        #expect(team.contains(".onChange(of: refreshRequestID)"))
        #expect(center.contains("if decision == .accept {\n            await onTeamInvitationAccepted()"))
        #expect(center.contains("alertMessage = TeamInvitationCopy.failureMessage(for: error)"))
        // The store owns the outcome haptics; the view must not add a second one.
        let decide = try #require(
            center.components(separatedBy: "private func decideTeamInvitation(").last?
                .components(separatedBy: "private func showInformation").first
        )
        #expect(decide.contains("DPHapticCenter") == false)
    }

    private static func invitation(
        id: UUID = invitationID,
        type: String = "TEAM_INVITE_RECEIVED",
        referenceType: String = "TEAM",
        isRead: Bool = false
    ) throws -> NotificationDTO {
        try JSONDecoder().decode(
            NotificationDTO.self,
            from: Data("""
                {
                  "id": "\(id.uuidString)",
                  "type": "\(type)",
                  "referenceType": "\(referenceType)",
                  "referenceId": "7",
                  "actorId": 11,
                  "payload": {
                    "version": 1,
                    "actor": {"name": "Minji", "hasProfilePhoto": false, "profilePhotoVersion": 0},
                    "teamName": "Night shift"
                  },
                  "isRead": \(isRead),
                  "createdAt": "2026-12-13T09:30:00"
                }
                """.utf8)
        )
    }
}

private actor TeamInvitationNotificationAPIMock: NotificationAPIProtocol {
    private var content: [NotificationDTO]
    private var unreadCount: Int
    private let failsReload: Bool
    private var listCallCount = 0

    init(content: [NotificationDTO], unreadCount: Int, failsReload: Bool = false) {
        self.content = content
        self.unreadCount = unreadCount
        self.failsReload = failsReload
    }

    func setContent(_ content: [NotificationDTO], unreadCount: Int) {
        self.content = content
        self.unreadCount = unreadCount
    }

    func listCalls() -> Int { listCallCount }

    func notifications(page: Int, size: Int) async throws -> PageResponse<NotificationDTO> {
        listCallCount += 1
        if failsReload, listCallCount > 1 { throw APIError.invalidResponse }
        return PageResponse(
            content: content,
            totalPages: 1,
            totalElements: Int64(content.count),
            last: true,
            first: true,
            size: size,
            number: 0,
            numberOfElements: content.count,
            empty: content.isEmpty
        )
    }

    func unreadNotifications() async throws -> [NotificationDTO] { content.filter { !$0.isRead } }

    func count() async throws -> NotificationCountDTO {
        NotificationCountDTO(unreadCount: unreadCount, totalCount: content.count)
    }

    func friendRequestCount() async throws -> Int { 0 }

    func markAsRead(id: NotificationID) async throws -> NotificationDTO {
        throw APIError.invalidResponse
    }

    func markAllAsRead() async throws -> Int { 0 }
    func delete(id: NotificationID) async throws {}
    func deleteAllRead() async throws -> Int { 0 }
}

private actor TeamInvitationAPIMock: TeamInvitationAPIProtocol {
    struct Call: Equatable, Sendable {
        let id: NotificationID
        let decision: TeamInvitationDecision
    }

    private let fails: Bool
    private let holdsFirstCall: Bool
    private var recordedCalls: [Call] = []
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseRequested = false
    private var releaseContinuation: CheckedContinuation<Void, Never>?

    init(fails: Bool = false, holdsFirstCall: Bool = false) {
        self.fails = fails
        self.holdsFirstCall = holdsFirstCall
    }

    func decide(notificationID: NotificationID, decision: TeamInvitationDecision) async throws {
        recordedCalls.append(Call(id: notificationID, decision: decision))
        let waiters = startWaiters
        startWaiters.removeAll()
        waiters.forEach { $0.resume() }
        if holdsFirstCall, recordedCalls.count == 1, !releaseRequested {
            await withCheckedContinuation { releaseContinuation = $0 }
        }
        if fails { throw APIError.invalidResponse }
    }

    func calls() -> [Call] { recordedCalls }

    func waitUntilFirstCallStarts() async {
        guard recordedCalls.isEmpty else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func releaseFirstCall() {
        releaseRequested = true
        releaseContinuation?.resume()
        releaseContinuation = nil
    }
}

private final class TeamInvitationRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storedRequests: [URLRequest] = []

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return storedRequests
    }

    func record(_ request: URLRequest) {
        lock.lock()
        storedRequests.append(request)
        lock.unlock()
    }
}

private final class TeamInvitationRecorderStore: @unchecked Sendable {
    private let lock = NSLock()
    private var recorders: [String: TeamInvitationRequestRecorder] = [:]

    func register(_ recorder: TeamInvitationRequestRecorder, for host: String) {
        lock.lock()
        recorders[host] = recorder
        lock.unlock()
    }

    func unregister(host: String) {
        lock.lock()
        recorders[host] = nil
        lock.unlock()
    }

    func recorder(for host: String) -> TeamInvitationRequestRecorder? {
        lock.lock()
        defer { lock.unlock() }
        return recorders[host]
    }
}

private final class TeamInvitationURLProtocolStub: URLProtocol, @unchecked Sendable {
    static let recorders = TeamInvitationRecorderStore()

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
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
