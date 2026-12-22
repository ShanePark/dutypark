import Foundation

/// Body of `POST /api/inquiries`. A guest must name an e-mail address for the answer; for
/// a member the field is left out and the server records the account e-mail, if there is
/// one.
nonisolated struct CreateInquiryRequest: Encodable, Equatable, Sendable {
    static let subjectMaximumLength = 100
    static let contentMaximumLength = 2000

    let email: String?
    let subject: String?
    let content: String
}

nonisolated enum InquiryStatus: String, Codable, Equatable, Sendable {
    case open = "OPEN"
    case closed = "CLOSED"
}

/// One row of `GET /api/inquiries/me`, which deliberately omits the administrator-only
/// fields (`adminMemo`, `ipAddress`, `answeredBy`).
nonisolated struct MyInquiryDTO: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    /// Null when a member sent the inquiry without an account e-mail to reply to.
    let email: String?
    let subject: String?
    let content: String
    let status: InquiryStatus
    let createdAt: LocalDateTimeValue
    let answer: String?
    let answeredAt: LocalDateTimeValue?

    /// A blank answer counts as no answer, so the row never promises a reply nobody can
    /// read.
    var answerText: String? {
        guard let trimmed = answer?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else { return nil }
        return trimmed
    }

    var hasAnswer: Bool {
        answerText != nil
    }
}
