import Foundation

nonisolated enum ReportTargetType: String, Codable, Equatable, Sendable {
    case member = "MEMBER"
    case schedule = "SCHEDULE"
    case todo = "TODO"

    /// Printf label naming what is being reported, for example `일정: {제목}`.
    var labelKey: String {
        switch self {
        case .member: "report.target.member"
        case .schedule: "report.target.schedule"
        case .todo: "report.target.todo"
        }
    }
}

nonisolated enum ReportReason: String, Codable, Equatable, Sendable, CaseIterable, Identifiable {
    case spam = "SPAM"
    case harassment = "HARASSMENT"
    case inappropriateContent = "INAPPROPRIATE_CONTENT"
    case impersonation = "IMPERSONATION"
    case other = "OTHER"

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .spam: "report.reason.spam"
        case .harassment: "report.reason.harassment"
        case .inappropriateContent: "report.reason.inappropriateContent"
        case .impersonation: "report.reason.impersonation"
        case .other: "report.reason.other"
        }
    }
}

/// What a report sheet was opened for: the API target plus the name shown in the form.
nonisolated struct ReportTarget: Identifiable, Equatable, Sendable {
    let type: ReportTargetType
    let targetID: String
    let name: String
    var scheduleVersion: Int64? = nil
    var canBlockWithReport: Bool = true

    var id: String { "\(type.rawValue)-\(targetID)" }
}

nonisolated struct CreateReportRequest: Codable, Equatable, Sendable {
    let targetType: ReportTargetType
    let targetId: String
    let reason: ReportReason
    let detail: String?
    let alsoBlock: Bool
    var scheduleVersion: Int64? = nil
}

/// `canceled` is not an administrator's outcome: the reporter took their own open report
/// back. The row is kept in that state as evidence and only leaves the administrator's
/// queue.
nonisolated enum ReportStatus: String, Codable, Equatable, Sendable {
    case open = "OPEN"
    case resolved = "RESOLVED"
    case dismissed = "DISMISSED"
    case canceled = "CANCELED"
}

/// One row of `GET /api/reports/me`, which deliberately omits the administrator-only
/// fields (`adminMemo`, `resolvedBy`, `contentSnapshot`) and the target identifier. The
/// reported name is a snapshot, so it survives the member being deleted.
nonisolated struct MyReportDTO: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let targetType: ReportTargetType
    let reportedMemberName: String
    let reason: ReportReason
    let detail: String?
    let status: ReportStatus
    let createdAt: LocalDateTimeValue
    let resolvedAt: LocalDateTimeValue?
}
