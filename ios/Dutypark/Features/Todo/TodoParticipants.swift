import SwiftUI

/// Someone involved in a to-do: its author or a tagged member (R4).
nonisolated struct TodoParticipant: Identifiable, Equatable, Sendable {
    /// `nil` only for an author an older shared to-do remembers by name alone.
    let memberID: MemberID?
    /// The account is already named "me" here.
    let name: String
    /// `nil` when unknown, so the avatar still asks for a photo.
    let hasProfilePhoto: Bool?
    let profilePhotoVersion: Int64
    let isAuthor: Bool
    let isAssigned: Bool

    init(
        memberID: MemberID?,
        name: String,
        hasProfilePhoto: Bool? = false,
        profilePhotoVersion: Int64 = 0,
        isAuthor: Bool = false,
        isAssigned: Bool = false
    ) {
        self.memberID = memberID
        self.name = name
        self.hasProfilePhoto = hasProfilePhoto
        self.profilePhotoVersion = profilePhotoVersion
        self.isAuthor = isAuthor
        self.isAssigned = isAssigned
    }

    var id: String {
        memberID.map { "member-\($0)" } ?? "author-\(name)"
    }
}

/// The phone's collapsed participants row (R5).
nonisolated enum TodoParticipantSummary {
    static let maximumAvatars = 4

    /// `{author} 외 {n}명` / `{author} and {n} others`; just the name when the author is alone.
    static func text(for participants: [TodoParticipant], locale: Locale? = nil) -> String {
        guard let first = participants.first else { return "" }
        let others = participants.count - 1
        guard others > 0 else { return first.name }
        let othersText = AppLocalization.format(
            "todo.detail.participantsSummaryOthers",
            table: "Todo",
            arguments: [Int64(others)],
            locale: locale
        )
        return AppLocalization.format(
            "todo.detail.participantsSummary",
            table: "Todo",
            arguments: [first.name, othersText],
            locale: locale
        )
    }

    static func sheetTitle(count: Int, locale: Locale? = nil) -> String {
        AppLocalization.format(
            "todo.detail.participantsCount",
            table: "Todo",
            arguments: [Int64(count)],
            locale: locale
        )
    }
}

/// The detail's bottom sheets size to their content.
nonisolated enum TodoSheetSizing {
    /// A detent that fits the measured content, capped at `maximumHeight`; taller content can
    /// still be pulled to `.large`. Before the first measurement it falls back to `.medium`.
    static func detents(idealHeight: CGFloat, maximumHeight: CGFloat) -> Set<PresentationDetent> {
        guard idealHeight > 0 else { return [.medium] }
        let height = idealHeight.rounded(.up)
        guard height > maximumHeight else { return [.height(height)] }
        return [.height(maximumHeight), .large]
    }
}

extension View {
    func todoSheetFitsContent(idealHeight: CGFloat, maximumHeight: CGFloat) -> some View {
        presentationDetents(TodoSheetSizing.detents(idealHeight: idealHeight, maximumHeight: maximumHeight))
    }

    /// Reports this view's laid-out height.
    func todoMeasuredHeight(_ height: Binding<CGFloat>) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height.wrappedValue = $0 }
    }
}

/// A small pill after a participant's name: accent for an assignee, neutral otherwise.
struct TodoParticipantPill: View {
    let title: String
    var isAccent = false

    var body: some View {
        Text(verbatim: title)
            .font(DPFont.bold(size: 11, relativeTo: .caption2))
            .foregroundStyle(isAccent ? DPColor.accent : DPColor.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                isAccent ? DPColor.accentSoft : DPColor.backgroundHover,
                in: RoundedRectangle(cornerRadius: DPRadius.small)
            )
            .fixedSize()
    }
}

/// Marks the author's avatar: a gold crown in a small circle on its top-right edge, ringed in
/// the surface colour so it reads on light and dark backgrounds. Decorative; each row says
/// "author" through `TodoParticipantAccessibility` instead.
struct TodoAuthorCrownBadge: View {
    let avatarSize: CGFloat
    var ringColor: Color = DPColor.backgroundCard

    nonisolated static func diameter(avatarSize: CGFloat) -> CGFloat {
        max(12, (avatarSize * 0.42).rounded())
    }

    /// Puts the badge's centre on the avatar's circle at 45°, its top-right point.
    nonisolated static func offset(avatarSize: CGFloat) -> CGSize {
        let radius = avatarSize / 2
        let edge = radius * (1 - 1 / 2.squareRoot())
        let half = diameter(avatarSize: avatarSize) / 2
        return CGSize(width: avatarSize - edge - half, height: edge - half)
    }

    var body: some View {
        let diameter = Self.diameter(avatarSize: avatarSize)
        Image(systemName: "crown.fill")
            .font(.system(size: diameter * 0.55, weight: .bold))
            .foregroundStyle(DPColor.textOnDark)
            .frame(width: diameter, height: diameter)
            .background(Circle().fill(DPColor.warning))
            .background(Circle().fill(ringColor).padding(-max(1.5, diameter * 0.12)))
            .offset(Self.offset(avatarSize: avatarSize))
            .accessibilityHidden(true)
    }
}

extension View {
    /// Overlays the author crown on an avatar of `avatarSize`.
    func todoAuthorCrown(_ isAuthor: Bool, avatarSize: CGFloat, ringColor: Color = DPColor.backgroundCard) -> some View {
        overlay(alignment: .topLeading) {
            if isAuthor {
                TodoAuthorCrownBadge(avatarSize: avatarSize, ringColor: ringColor)
            }
        }
    }
}

/// What VoiceOver reads for a participant row: the crown is decorative, so the author is
/// named in words, as is an assignee where the row does not show that otherwise.
nonisolated enum TodoParticipantAccessibility {
    static func label(for participant: TodoParticipant, includesAssignment: Bool = true, locale: Locale? = nil) -> String {
        var parts = [participant.name]
        if participant.isAuthor {
            parts.append(todoLocalized("todo.detail.authorBadge", locale: locale))
        }
        if includesAssignment && participant.isAssigned {
            parts.append(todoLocalized("todo.detail.assignedBadge", locale: locale))
        }
        return parts.joined(separator: ", ")
    }
}

/// Overlapping avatars, each ringed in the surface colour so the overlap reads cleanly.
/// The ring is drawn outside the avatar's frame, so it takes no width from the summary beside it.
struct TodoParticipantAvatarStack: View {
    nonisolated static let avatarSize: CGFloat = 24
    nonisolated static let ringWidth: CGFloat = 1.5
    nonisolated static let overlap: CGFloat = 10

    let participants: [TodoParticipant]
    var ringColor: Color = DPColor.backgroundSecondary

    /// The stack's laid-out width for `count` participants, capped at the stack's maximum.
    nonisolated static func width(count: Int) -> CGFloat {
        let shown = CGFloat(min(max(count, 0), TodoParticipantSummary.maximumAvatars))
        guard shown > 0 else { return 0 }
        return shown * avatarSize - (shown - 1) * overlap
    }

    private var shown: [TodoParticipant] {
        Array(participants.prefix(TodoParticipantSummary.maximumAvatars))
    }

    var body: some View {
        HStack(spacing: -Self.overlap) {
            ForEach(shown) { participant in
                DPProfileAvatar(
                    memberID: participant.memberID,
                    hasProfilePhoto: participant.hasProfilePhoto,
                    profilePhotoVersion: participant.profilePhotoVersion,
                    size: Self.avatarSize
                )
                .background(Circle().fill(ringColor).padding(-Self.ringWidth))
            }
        }
        // Over the whole stack, so the next avatar's overlap does not cover the crown.
        .overlay(alignment: .topLeading) {
            if let index = shown.firstIndex(where: \.isAuthor) {
                TodoAuthorCrownBadge(avatarSize: Self.avatarSize, ringColor: ringColor)
                    .offset(x: CGFloat(index) * (Self.avatarSize - Self.overlap))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Every participant with their avatar (crowned for the author), name and assigned pill (R5).
struct TodoParticipantsSheet: View {
    nonisolated static let avatarSize: CGFloat = 40

    let participants: [TodoParticipant]
    let maximumHeight: CGFloat
    let dismiss: () -> Void

    @State private var headerHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            DPModalHeader(
                Text(verbatim: TodoParticipantSummary.sheetTitle(count: participants.count)),
                onClose: dismiss
            ) {
                EmptyView()
            }
            .todoMeasuredHeight($headerHeight)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(participants.enumerated()), id: \.element.id) { index, participant in
                        if index > 0 {
                            Divider().overlay(DPColor.borderPrimary)
                        }
                        row(participant)
                    }
                }
                .padding(.horizontal, DPSpacing.medium)
                .padding(.bottom, DPSpacing.small)
                .todoMeasuredHeight($listHeight)
            }
        }
        .background(DPColor.backgroundCard)
        .todoSheetFitsContent(idealHeight: idealSheetHeight, maximumHeight: maximumHeight)
        .accessibilityIdentifier("todo.detail.participantsSheet")
    }

    /// Zero until the list is measured, so the sheet opens at `.medium` rather than collapsed.
    private var idealSheetHeight: CGFloat {
        listHeight > 0 ? headerHeight + listHeight : 0
    }

    private func row(_ participant: TodoParticipant) -> some View {
        HStack(spacing: DPSpacing.compact) {
            DPProfileAvatar(
                memberID: participant.memberID,
                hasProfilePhoto: participant.hasProfilePhoto,
                profilePhotoVersion: participant.profilePhotoVersion,
                size: Self.avatarSize
            )
            .todoAuthorCrown(participant.isAuthor, avatarSize: Self.avatarSize)
            .accessibilityHidden(true)
            Text(verbatim: participant.name)
                .font(DPTypography.bodyMedium)
                .foregroundStyle(DPColor.textPrimary)
                .lineLimit(1)
            Spacer(minLength: DPSpacing.small)
            if participant.isAssigned {
                TodoParticipantPill(title: todoLocalized("todo.detail.assignedBadge"), isAccent: true)
            }
        }
        .frame(minHeight: 60)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: TodoParticipantAccessibility.label(for: participant)))
    }
}
