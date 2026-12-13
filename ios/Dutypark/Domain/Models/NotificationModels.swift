import Foundation

nonisolated enum NotificationType: Codable, Hashable, Sendable {
    case friendRequestReceived
    case friendRequestAccepted
    case familyRequestReceived
    case familyRequestAccepted
    case scheduleTagged
    case scheduleUpdated
    case todoTagged
    case todoAssigned
    case todoStatusTodo
    case todoStatusInProgress
    case todoStatusDone
    case inquiryAnswered
    case reportReviewed
    case profileNameReset
    case teamInviteReceived
    case unknown(String)

    var rawValue: String {
        switch self {
        case .friendRequestReceived: "FRIEND_REQUEST_RECEIVED"
        case .friendRequestAccepted: "FRIEND_REQUEST_ACCEPTED"
        case .familyRequestReceived: "FAMILY_REQUEST_RECEIVED"
        case .familyRequestAccepted: "FAMILY_REQUEST_ACCEPTED"
        case .scheduleTagged: "SCHEDULE_TAGGED"
        case .scheduleUpdated: "SCHEDULE_UPDATED"
        case .todoTagged: "TODO_TAGGED"
        case .todoAssigned: "TODO_ASSIGNED"
        case .todoStatusTodo: "TODO_STATUS_TODO"
        case .todoStatusInProgress: "TODO_STATUS_IN_PROGRESS"
        case .todoStatusDone: "TODO_STATUS_DONE"
        case .inquiryAnswered: "INQUIRY_ANSWERED"
        case .reportReviewed: "REPORT_REVIEWED"
        case .profileNameReset: "PROFILE_NAME_RESET"
        case .teamInviteReceived: "TEAM_INVITE_RECEIVED"
        case .unknown(let value): value
        }
    }

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = switch value {
        case "FRIEND_REQUEST_RECEIVED": .friendRequestReceived
        case "FRIEND_REQUEST_ACCEPTED": .friendRequestAccepted
        case "FAMILY_REQUEST_RECEIVED": .familyRequestReceived
        case "FAMILY_REQUEST_ACCEPTED": .familyRequestAccepted
        case "SCHEDULE_TAGGED": .scheduleTagged
        case "SCHEDULE_UPDATED": .scheduleUpdated
        case "TODO_TAGGED": .todoTagged
        case "TODO_ASSIGNED": .todoAssigned
        case "TODO_STATUS_TODO": .todoStatusTodo
        case "TODO_STATUS_IN_PROGRESS": .todoStatusInProgress
        case "TODO_STATUS_DONE": .todoStatusDone
        case "INQUIRY_ANSWERED": .inquiryAnswered
        case "REPORT_REVIEWED": .reportReviewed
        case "PROFILE_NAME_RESET": .profileNameReset
        case "TEAM_INVITE_RECEIVED": .teamInviteReceived
        default: .unknown(value)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

nonisolated enum NotificationReferenceType: Codable, Hashable, Sendable {
    case friendRequest
    case schedule
    case todo
    case member
    case inquiry
    case report
    case profile
    case team
    case unknown(String)

    var rawValue: String {
        switch self {
        case .friendRequest: "FRIEND_REQUEST"
        case .schedule: "SCHEDULE"
        case .todo: "TODO"
        case .member: "MEMBER"
        case .inquiry: "INQUIRY"
        case .report: "REPORT"
        case .profile: "PROFILE"
        case .team: "TEAM"
        case .unknown(let value): value
        }
    }

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = switch value {
        case "FRIEND_REQUEST": .friendRequest
        case "SCHEDULE": .schedule
        case "TODO": .todo
        case "MEMBER": .member
        case "INQUIRY": .inquiry
        case "REPORT": .report
        case "PROFILE": .profile
        case "TEAM": .team
        default: .unknown(value)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

nonisolated struct NotificationActorDTO: Codable, Equatable, Sendable {
    let name: String?
    let hasProfilePhoto: Bool
    let profilePhotoVersion: Int64
}

nonisolated struct NotificationPayloadDTO: Codable, Equatable, Sendable {
    let version: Int
    let actor: NotificationActorDTO?
    let scheduleTitle: String?
    let todoTitle: String?
    let subject: String?
    let scheduleVersion: Int64?
    let changedFields: [String]
    /// `REPORT_REVIEWED` only: `RESOLVED` or `DISMISSED`, kept raw so a new outcome still decodes.
    let outcome: String?
    /// `TEAM_INVITE_RECEIVED` only: the team's name when the invitation was sent.
    let teamName: String?

    private enum CodingKeys: String, CodingKey {
        case version, actor, scheduleTitle, todoTitle, subject, scheduleVersion, changedFields, outcome, teamName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 0
        actor = try container.decodeIfPresent(NotificationActorDTO.self, forKey: .actor)
        scheduleTitle = try container.decodeIfPresent(String.self, forKey: .scheduleTitle)
        todoTitle = try container.decodeIfPresent(String.self, forKey: .todoTitle)
        subject = try container.decodeIfPresent(String.self, forKey: .subject)
        scheduleVersion = try container.decodeIfPresent(Int64.self, forKey: .scheduleVersion)
        changedFields = try container.decodeIfPresent([String].self, forKey: .changedFields) ?? []
        outcome = try container.decodeIfPresent(String.self, forKey: .outcome)
        teamName = try container.decodeIfPresent(String.self, forKey: .teamName)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encodeIfPresent(actor, forKey: .actor)
        try container.encodeIfPresent(scheduleTitle, forKey: .scheduleTitle)
        try container.encodeIfPresent(todoTitle, forKey: .todoTitle)
        try container.encodeIfPresent(subject, forKey: .subject)
        try container.encodeIfPresent(scheduleVersion, forKey: .scheduleVersion)
        if !changedFields.isEmpty { try container.encode(changedFields, forKey: .changedFields) }
        try container.encodeIfPresent(outcome, forKey: .outcome)
        try container.encodeIfPresent(teamName, forKey: .teamName)
    }
}

nonisolated struct NotificationDTO: Codable, Equatable, Sendable {
    let id: NotificationID
    let type: NotificationType
    let referenceType: NotificationReferenceType?
    let referenceId: String?
    let actorId: MemberID?
    let payload: NotificationPayloadDTO
    let isRead: Bool
    let createdAt: LocalDateTimeValue
    let scheduleChanges: ScheduleNotificationChangesDTO?

    init(
        id: NotificationID, type: NotificationType, referenceType: NotificationReferenceType?,
        referenceId: String?, actorId: MemberID?, payload: NotificationPayloadDTO,
        isRead: Bool, createdAt: LocalDateTimeValue,
        scheduleChanges: ScheduleNotificationChangesDTO? = nil
    ) {
        self.id = id
        self.type = type
        self.referenceType = referenceType
        self.referenceId = referenceId
        self.actorId = actorId
        self.payload = payload
        self.isRead = isRead
        self.createdAt = createdAt
        self.scheduleChanges = scheduleChanges
    }
}

nonisolated extension NotificationDTO {
    /// Deleting read notifications keeps pending team invitations, which exist only as their notification.
    var isDeletedWithRead: Bool {
        isRead && type != .teamInviteReceived
    }
}

nonisolated struct NotificationCountDTO: Codable, Equatable, Sendable {
    let unreadCount: Int
    let totalCount: Int
}
