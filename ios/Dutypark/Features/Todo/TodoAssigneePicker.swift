import SwiftUI

/// Someone a to-do can be assigned to.
nonisolated struct TodoAssigneeCandidate: Identifiable, Equatable, Sendable {
    let id: MemberID
    let name: String
    /// `nil` when unknown, so the avatar still asks for a photo.
    let hasProfilePhoto: Bool?
    let profilePhotoVersion: Int64

    init(id: MemberID, name: String, hasProfilePhoto: Bool? = false, profilePhotoVersion: Int64 = 0) {
        self.id = id
        self.name = name
        self.hasProfilePhoto = hasProfilePhoto
        self.profilePhotoVersion = profilePhotoVersion
    }

    init?(_ member: MemberPreviewDTO) {
        guard let id = member.id else { return nil }
        self.init(
            id: id,
            name: member.name,
            hasProfilePhoto: member.hasProfilePhoto,
            profilePhotoVersion: member.profilePhotoVersion
        )
    }

    init(_ friend: FriendDTO) {
        self.init(
            id: friend.id,
            name: friend.name,
            hasProfilePhoto: friend.hasProfilePhoto,
            profilePhotoVersion: friend.profilePhotoVersion
        )
    }
}

/// Only the to-do's participants — its owner and its tagged members — can be assigned.
nonisolated enum TodoAssigneeCandidates {
    /// The detail view's candidates: the owner first, then the tagged members in tag order.
    /// The account stands for the owner of its own to-do; its name is replaced by "me".
    static func participants(
        of todo: TodoDTO,
        accountID: MemberID?,
        accountPhoto: DPAccountProfilePhoto? = nil
    ) -> [TodoAssigneeCandidate] {
        var candidates: [TodoAssigneeCandidate] = []
        if todo.isTagged {
            if let owner = todo.taggedByMember.flatMap(TodoAssigneeCandidate.init) {
                candidates.append(owner)
            }
        } else if let accountID {
            candidates.append(account(accountID, photo: accountPhoto, records: todo.assignees + todo.tags))
        }
        for tag in todo.tags {
            guard let candidate = TodoAssigneeCandidate(tag),
                  !candidates.contains(where: { $0.id == candidate.id })
            else { continue }
            candidates.append(candidate)
        }
        return candidates
    }

    /// The form's candidates. Friends are tagged first, so only the account and the tagged
    /// members are offered, in tag order: the to-do's own tags as it lists them, then newly
    /// tagged friends in friend order.
    static func form(
        accountID: MemberID?,
        accountPhoto: DPAccountProfilePhoto? = nil,
        taggedIDs: Set<MemberID>,
        friends: [FriendDTO],
        preservedTags: [MemberPreviewDTO],
        preservedAssignees: [MemberPreviewDTO]
    ) -> [TodoAssigneeCandidate] {
        var candidates: [TodoAssigneeCandidate] = []
        if let accountID {
            candidates.append(account(accountID, photo: accountPhoto, records: preservedAssignees))
        }
        let friendsByID = Dictionary(friends.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func append(_ candidate: TodoAssigneeCandidate) {
            guard candidate.id != accountID,
                  taggedIDs.contains(candidate.id),
                  !candidates.contains(where: { $0.id == candidate.id })
            else { return }
            candidates.append(candidate)
        }
        for tag in preservedTags {
            guard let id = tag.id else { continue }
            if let friend = friendsByID[id] {
                append(TodoAssigneeCandidate(friend))
            } else if let candidate = TodoAssigneeCandidate(tag) {
                append(candidate)
            }
        }
        let ordered = DPFriendTagSelectionLogic.mergedItems(
            items: friends.map(TodoFriendTagAdapter.item),
            preservedItems: [],
            selection: []
        )
        for item in ordered {
            guard let friend = friendsByID[item.id] else { continue }
            append(TodoAssigneeCandidate(friend))
        }
        return candidates
    }

    /// The account's own pill, named "me" by the picker. The login carries no photo, so it
    /// takes the account's profile, else the to-do's own record of the account; when
    /// neither is known the photo stays unknown, so the avatar still asks for one.
    private static func account(
        _ accountID: MemberID,
        photo: DPAccountProfilePhoto?,
        records: [MemberPreviewDTO]
    ) -> TodoAssigneeCandidate {
        if let photo {
            return TodoAssigneeCandidate(
                id: accountID,
                name: "",
                hasProfilePhoto: photo.hasProfilePhoto,
                profilePhotoVersion: photo.profilePhotoVersion
            )
        }
        if let record = records.first(where: { $0.id == accountID }) {
            return TodoAssigneeCandidate(
                id: accountID,
                name: "",
                hasProfilePhoto: record.hasProfilePhoto,
                profilePhotoVersion: record.profilePhotoVersion
            )
        }
        return TodoAssigneeCandidate(id: accountID, name: "", hasProfilePhoto: nil)
    }
}

/// Haptics for the form's assignee picker.
nonisolated enum TodoAssigneeFeedback {
    /// Untagging an assigned friend also drops their assignment. While the tag selector
    /// is on screen it reports that change itself, so the picker stays silent to keep one
    /// event per toggle.
    static func feedback(
        isEnabled: Bool,
        previous: TodoAssigneeFeedbackState,
        current: TodoAssigneeFeedbackState
    ) -> SensoryFeedback? {
        if previous.taggedFriendIDs != current.taggedFriendIDs, current.showsTagSelector {
            return nil
        }
        return DPFriendTagFeedback.feedback(
            isEnabled: isEnabled,
            previous: previous.assigneeIDs,
            current: current.assigneeIDs
        )
    }
}

nonisolated struct TodoAssigneeFeedbackState: Equatable, Sendable {
    let assigneeIDs: Set<MemberID>
    let taggedFriendIDs: Set<MemberID>
    let showsTagSelector: Bool
}

/// Toggleable pills, one per candidate. The picker only reports toggles; the caller
/// owns the state and the haptics, since the form and the detail complete at different
/// times.
struct TodoAssigneePicker: View {
    let candidates: [TodoAssigneeCandidate]
    let selectedIDs: Set<MemberID>
    let accountID: MemberID?
    let disabled: Bool
    let onToggle: (MemberID, Bool) -> Void

    /// Half the gap between two pills. Each pill pads its 44pt touch target by this much,
    /// so the flow itself adds no spacing: pills sit `2 × pillInset` apart side by side,
    /// and wrapped rows only the target's slack above the 32pt capsule.
    private static let pillInset: CGFloat = DPSpacing.extraSmall

    var body: some View {
        DPMemberTagFlow(spacing: 0) {
            ForEach(candidates) { candidate in
                pill(for: candidate)
                    .padding(.horizontal, Self.pillInset)
            }
        }
        // The outer insets line the first and last pills up with the section title.
        .padding(.horizontal, -Self.pillInset)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(for candidate: TodoAssigneeCandidate) -> String {
        candidate.id == accountID ? todoLocalized("todo.field.me") : candidate.name
    }

    private func pill(for candidate: TodoAssigneeCandidate) -> some View {
        let isSelected = selectedIDs.contains(candidate.id)
        let name = label(for: candidate)
        return Button {
            onToggle(candidate.id, !isSelected)
        } label: {
            HStack(spacing: 6) {
                DPProfileAvatar(
                    memberID: candidate.id,
                    hasProfilePhoto: candidate.hasProfilePhoto,
                    profilePhotoVersion: candidate.profilePhotoVersion,
                    size: 24
                )
                .accessibilityHidden(true)
                Text(name)
                    .font(DPFont.bold(size: 12, relativeTo: .caption))
                    .foregroundStyle(isSelected ? DPColor.textPrimary : DPColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 140, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                // Always laid out so selecting a pill does not widen it and re-flow the rows.
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DPColor.accent)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .padding(.vertical, 4)
            .background(isSelected ? DPColor.accentSoft : DPColor.backgroundCard, in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    isSelected ? DPColor.accentBorder : DPColor.borderPrimary,
                    lineWidth: DPChrome.borderWidth
                )
            }
            .frame(minHeight: DPSize.minimumTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.6 : 1)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
