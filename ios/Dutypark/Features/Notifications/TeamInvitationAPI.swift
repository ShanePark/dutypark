import Foundation

nonisolated enum TeamInvitationDecision: Equatable, Sendable {
    case accept
    case reject

    var pathComponent: String {
        switch self {
        case .accept: "accept"
        case .reject: "reject"
        }
    }
}

nonisolated enum TeamInvitationCopy {
    /// Team-table key for the notice shown after a decision completes.
    static func resultKey(for decision: TeamInvitationDecision) -> String {
        switch decision {
        case .accept: "team.invite.joined"
        case .reject: "team.invite.rejected"
        }
    }

    /// A translated server reason, such as an expired invitation, beats the generic failure.
    static func failureMessage(for error: Error, locale: Locale? = nil) -> String {
        if let apiError = error as? APIError {
            switch apiError {
            case .server(_, let code?), .serverWithDetails(_, let code?, _):
                let message = APIErrorLocalization.message(code: code)
                if message != APIErrorLocalization.message(code: nil) {
                    return message
                }
            default:
                break
            }
        }
        return AppLocalization.string("team.invite.failed", table: "Team", locale: locale)
    }
}

/// The invitation token is the invitee's own `TEAM_INVITE_RECEIVED` notification id.
nonisolated protocol TeamInvitationAPIProtocol: Sendable {
    func decide(notificationID: NotificationID, decision: TeamInvitationDecision) async throws
}

nonisolated struct TeamInvitationAPI: TeamInvitationAPIProtocol {
    private let client: APIClient

    init(client: APIClient = .shared) {
        self.client = client
    }

    func decide(notificationID: NotificationID, decision: TeamInvitationDecision) async throws {
        _ = try await client.data(
            "teams/invitations/\(notificationID.uuidString)/\(decision.pathComponent)",
            method: .post
        )
    }
}
