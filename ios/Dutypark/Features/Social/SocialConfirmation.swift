import Foundation

enum SocialConfirmation: Identifiable {
    case reject(FriendRequestDTO)
    case cancel(FriendRequestDTO)
    case removeFamily(DashboardFriendDetailDTO)
    case removeFriend(DashboardFriendDetailDTO)
    case block(DashboardFriendDetailDTO)
    case unblock(BlockedMemberDTO)
    case sendFamily(DashboardFriendDetailDTO)

    var id: String {
        switch self {
        case .reject(let request): "reject-\(request.id)"
        case .cancel(let request): "cancel-\(request.id)"
        case .removeFamily(let friend): "family-\(friend.member.id ?? -1)"
        case .removeFriend(let friend): "friend-\(friend.member.id ?? -1)"
        case .block(let friend): "block-\(friend.member.id ?? -1)"
        case .unblock(let member): "unblock-\(member.id)"
        case .sendFamily(let friend): "sendFamily-\(friend.member.id ?? -1)"
        }
    }

    var memberName: String {
        switch self {
        case .reject(let request): request.fromMember.name
        case .cancel(let request): request.toMember.name
        case .removeFamily(let friend), .removeFriend(let friend), .block(let friend),
            .sendFamily(let friend): friend.member.name
        case .unblock(let member): member.name
        }
    }

    var titleKey: String {
        switch self {
        case .reject: "social.confirm.reject.title"
        case .cancel: "social.confirm.cancel.title"
        case .removeFamily: "social.confirm.removeFamily.title"
        case .removeFriend: "social.confirm.removeFriend.title"
        case .block: "social.confirm.block.title"
        case .unblock: "social.confirm.unblock.title"
        case .sendFamily: "social.confirm.sendFamily.title"
        }
    }

    var messageKey: String {
        switch self {
        case .reject: "social.confirm.reject.message"
        case .cancel: "social.confirm.cancel.message"
        case .removeFamily: "social.confirm.removeFamily.message"
        case .removeFriend: "social.confirm.removeFriend.message"
        case .block: "social.confirm.block.message"
        case .unblock: "social.confirm.unblock.message"
        case .sendFamily: "social.confirm.sendFamily.message"
        }
    }

    var confirmKey: String {
        switch self {
        case .reject: "social.confirm.reject.action"
        case .cancel: "social.confirm.cancel.action"
        case .removeFamily: "social.confirm.removeFamily.action"
        case .removeFriend: "social.confirm.removeFriend.action"
        case .block: "social.confirm.block.action"
        case .unblock: "social.confirm.unblock.action"
        case .sendFamily: "social.confirm.sendFamily.action"
        }
    }

    /// Undoing a block and sending a family request both need a confirmation, but neither
    /// takes anything away, so only the removing actions get the destructive styling.
    /// Removing a family tag keeps the friendship; its trigger is the amber caution action,
    /// not a red one, so the confirmation is not styled as destructive either (web parity).
    var isDestructive: Bool {
        switch self {
        case .reject, .cancel, .removeFriend, .block: true
        case .removeFamily, .unblock, .sendFamily: false
        }
    }
}
