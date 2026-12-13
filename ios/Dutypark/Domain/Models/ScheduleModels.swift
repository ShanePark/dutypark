import Foundation

nonisolated struct ScheduleDTO: Codable, Equatable, Sendable {
    let id: ScheduleID
    let content: String
    let description: String
    let position: Int
    let year: Int
    let month: Int
    let dayOfMonth: Int
    let startDateTime: LocalDateTimeValue
    let endDateTime: LocalDateTimeValue
    let isTagged: Bool
    let owner: String
    let taggedByMember: MemberPreviewDTO?
    let tags: [MemberDTO]
    let visibility: Visibility?
    let dateToCompare: DateOnly
    let attachments: [AttachmentDTO]
    let startDate: DateOnly
    let daysFromStart: Int
    let endDate: DateOnly
    let curDate: DateOnly
    let totalDays: Int
    var ownerMemberId: MemberID? = nil
    var canEdit: Bool? = nil
    var canReport: Bool? = nil
    var canBlockWithReport: Bool? = nil
    var version: Int64? = nil
    var createdBy: MemberPreviewDTO? = nil
    var lastEditedBy: MemberPreviewDTO? = nil
    var lastEditedAt: LocalDateTimeValue? = nil

    var distinctLastEditor: MemberPreviewDTO? {
        guard let editor = lastEditedBy else { return nil }
        let authorID = createdBy?.id ?? ownerMemberId ?? taggedByMember?.id
        return editor.id == authorID ? nil : editor
    }
}

nonisolated struct ScheduleSaveDTO: Codable, Equatable, Sendable {
    let id: ScheduleID?
    let memberId: MemberID
    let content: String
    let description: String
    let visibility: Visibility
    let startDateTime: LocalDateTimeValue
    let endDateTime: LocalDateTimeValue
    let tagFriendIds: [MemberID]?
    let attachmentSessionId: UUID?
    let orderedAttachmentIds: [AttachmentID]
    let aiTimeParsingRequested: Bool
    let expectedVersion: Int64?

    init(
        id: ScheduleID?,
        memberId: MemberID,
        content: String,
        description: String,
        visibility: Visibility,
        startDateTime: LocalDateTimeValue,
        endDateTime: LocalDateTimeValue,
        tagFriendIds: [MemberID]?,
        attachmentSessionId: UUID?,
        orderedAttachmentIds: [AttachmentID],
        aiTimeParsingRequested: Bool,
        expectedVersion: Int64? = nil
    ) {
        self.id = id
        self.memberId = memberId
        self.content = content
        self.description = description
        self.visibility = visibility
        self.startDateTime = startDateTime
        self.endDateTime = endDateTime
        self.tagFriendIds = tagFriendIds
        self.attachmentSessionId = attachmentSessionId
        self.orderedAttachmentIds = orderedAttachmentIds
        self.aiTimeParsingRequested = aiTimeParsingRequested
        self.expectedVersion = expectedVersion
    }
}

nonisolated struct ScheduleSaveResponse: Codable, Equatable, Sendable {
    let id: ScheduleID
    let created: Bool

    init(id: ScheduleID, created: Bool = true) {
        self.id = id
        self.created = created
    }

    private enum CodingKeys: String, CodingKey {
        case id, created
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(ScheduleID.self, forKey: .id)
        // Older servers returned only the saved ID.
        created = try container.decodeIfPresent(Bool.self, forKey: .created) ?? true
    }
}

nonisolated struct ScheduleBasicInfoDTO: Codable, Equatable, Sendable {
    let id: ScheduleID
    let memberId: MemberID
    let memberName: String
    let startDateTime: LocalDateTimeValue
    let content: String
}

nonisolated struct ScheduleSearchResultDTO: Codable, Equatable, Sendable {
    let content: String
    let startDateTime: LocalDateTimeValue
    let endDateTime: LocalDateTimeValue
    let visibility: Visibility
    let isTagged: Bool
    let author: String
}

nonisolated struct TeamScheduleDTO: Codable, Equatable, Sendable {
    let id: ScheduleID
    let teamId: TeamID
    let content: String
    let description: String
    let position: Int
    let year: Int
    let month: Int
    let dayOfMonth: Int
    let daysFromStart: Int?
    let totalDays: Int?
    let startDateTime: LocalDateTimeValue
    let endDateTime: LocalDateTimeValue
    let createMember: String
    let updateMember: String
    let curDate: DateOnly
}

nonisolated struct TeamScheduleSaveDTO: Codable, Equatable, Sendable {
    let id: ScheduleID?
    let teamId: TeamID
    let content: String
    let description: String
    let startDateTime: LocalDateTimeValue
    let endDateTime: LocalDateTimeValue
}

/// Personal and team schedule descriptions share the server's limit, which counts
/// UTF-16 code units (Java `String.length`), not characters.
nonisolated enum ScheduleDescriptionPolicy {
    static let maximumLength = 5_000
    static let lengthErrorKey = "schedule.description.length"

    static func isWithinLimit(_ description: String) -> Bool {
        description.utf16.count <= maximumLength
    }

    static func lengthErrorMessage() -> String {
        AppLocalization.string("schedule.description.length", table: "Errors")
    }
}
