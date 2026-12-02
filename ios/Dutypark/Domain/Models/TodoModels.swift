import Foundation

nonisolated enum TodoStatus: Codable, Hashable, Sendable {
    case todo
    case inProgress
    case done
    case unknown(String)

    var rawValue: String {
        switch self {
        case .todo: "TODO"
        case .inProgress: "IN_PROGRESS"
        case .done: "DONE"
        case .unknown(let value): value
        }
    }

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = switch value {
        case "TODO": .todo
        case "IN_PROGRESS": .inProgress
        case "DONE": .done
        default: .unknown(value)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

nonisolated struct TodoDTO: Codable, Equatable, Sendable {
    let id: String
    let title: String
    let content: String
    let position: Int?
    let status: TodoStatus
    let createdDate: LocalDateTimeValue
    let completedDate: LocalDateTimeValue?
    let dueDate: DateOnly?
    let isOverdue: Bool
    let isTagged: Bool
    let owner: String
    let taggedByMember: MemberPreviewDTO?
    let tags: [MemberPreviewDTO]
    let assignees: [MemberPreviewDTO]
    let isAssignedToMe: Bool
    let hasAttachments: Bool

    init(
        id: String,
        title: String,
        content: String,
        position: Int?,
        status: TodoStatus,
        createdDate: LocalDateTimeValue,
        completedDate: LocalDateTimeValue?,
        dueDate: DateOnly?,
        isOverdue: Bool,
        isTagged: Bool,
        owner: String,
        taggedByMember: MemberPreviewDTO?,
        tags: [MemberPreviewDTO],
        hasAttachments: Bool,
        assignees: [MemberPreviewDTO] = [],
        isAssignedToMe: Bool = false
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.position = position
        self.status = status
        self.createdDate = createdDate
        self.completedDate = completedDate
        self.dueDate = dueDate
        self.isOverdue = isOverdue
        self.isTagged = isTagged
        self.owner = owner
        self.taggedByMember = taggedByMember
        self.tags = tags
        self.assignees = assignees
        self.isAssignedToMe = isAssignedToMe
        self.hasAttachments = hasAttachments
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, content, position, status, createdDate, completedDate, dueDate
        case isOverdue, isTagged, owner, taggedByMember, tags, assignees, isAssignedToMe
        case hasAttachments
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        content = try container.decode(String.self, forKey: .content)
        position = try container.decodeIfPresent(Int.self, forKey: .position)
        status = try container.decode(TodoStatus.self, forKey: .status)
        createdDate = try container.decode(LocalDateTimeValue.self, forKey: .createdDate)
        completedDate = try container.decodeIfPresent(LocalDateTimeValue.self, forKey: .completedDate)
        dueDate = try container.decodeIfPresent(DateOnly.self, forKey: .dueDate)
        isOverdue = try container.decode(Bool.self, forKey: .isOverdue)
        isTagged = try container.decode(Bool.self, forKey: .isTagged)
        owner = try container.decode(String.self, forKey: .owner)
        taggedByMember = try container.decodeIfPresent(MemberPreviewDTO.self, forKey: .taggedByMember)
        tags = try container.decode([MemberPreviewDTO].self, forKey: .tags)
        // Boards cached before assignees existed have neither field.
        assignees = try container.decodeIfPresent([MemberPreviewDTO].self, forKey: .assignees) ?? []
        isAssignedToMe = try container.decodeIfPresent(Bool.self, forKey: .isAssignedToMe) ?? false
        hasAttachments = try container.decode(Bool.self, forKey: .hasAttachments)
    }
}

nonisolated struct TodoCountsDTO: Codable, Equatable, Sendable {
    let todo: Int
    let inProgress: Int
    let done: Int
    let total: Int
}

nonisolated struct TodoBoardDTO: Codable, Equatable, Sendable {
    let todo: [TodoDTO]
    let inProgress: [TodoDTO]
    let done: [TodoDTO]
    let counts: TodoCountsDTO
}

nonisolated struct TodoRequest: Codable, Equatable, Sendable {
    let title: String
    let content: String
    let status: TodoStatus?
    let dueDate: DateOnly?
    let tagFriendIds: [MemberID]?
    let assigneeIds: [MemberID]?
    let attachmentSessionId: UUID?
    let orderedAttachmentIds: [AttachmentID]

    init(
        title: String,
        content: String,
        status: TodoStatus?,
        dueDate: DateOnly?,
        tagFriendIds: [MemberID]?,
        assigneeIds: [MemberID]? = nil,
        attachmentSessionId: UUID?,
        orderedAttachmentIds: [AttachmentID]
    ) {
        self.title = title
        self.content = content
        self.status = status
        self.dueDate = dueDate
        self.tagFriendIds = tagFriendIds
        self.assigneeIds = assigneeIds
        self.attachmentSessionId = attachmentSessionId
        self.orderedAttachmentIds = orderedAttachmentIds
    }
}

nonisolated struct TodoStatusChangeRequest: Codable, Equatable, Sendable {
    let status: TodoStatus
    let orderedIds: [TodoID]
}

nonisolated struct TodoPositionUpdateRequest: Codable, Equatable, Sendable {
    let status: TodoStatus
    let orderedIds: [TodoID]
}

/// Replaces the whole assignee list in one request; every id must be a participant.
nonisolated struct TodoAssigneesRequest: Codable, Equatable, Sendable {
    let assigneeIds: [MemberID]
}

nonisolated struct TodoCompletedCleanupRequest: Codable, Equatable, Sendable {
    let todoIds: [TodoID]
}

nonisolated struct TodoCompletedCleanupResponse: Codable, Equatable, Sendable {
    let deletedCount: Int
    let untaggedCount: Int

    private enum CodingKeys: String, CodingKey {
        case deletedCount
        case untaggedCount
        // Keep decoding the pre-count-split response while older servers are
        // being rolled out. New clients always send and consume both counts.
        case count
    }

    init(deletedCount: Int, untaggedCount: Int) {
        self.deletedCount = deletedCount
        self.untaggedCount = untaggedCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deletedCount = try container.decodeIfPresent(Int.self, forKey: .deletedCount)
            ?? container.decodeIfPresent(Int.self, forKey: .count)
            ?? 0
        untaggedCount = try container.decodeIfPresent(Int.self, forKey: .untaggedCount) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(deletedCount, forKey: .deletedCount)
        try container.encode(untaggedCount, forKey: .untaggedCount)
    }
}
