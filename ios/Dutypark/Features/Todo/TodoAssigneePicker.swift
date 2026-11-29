import SwiftUI

/// Someone a to-do can be assigned to.
nonisolated struct TodoAssigneeCandidate: Identifiable, Equatable, Sendable {
    let id: MemberID
    let name: String
    let hasProfilePhoto: Bool
    let profilePhotoVersion: Int64

    init(id: MemberID, name: String, hasProfilePhoto: Bool = false, profilePhotoVersion: Int64 = 0) {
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
    static func participants(of todo: TodoDTO, accountID: MemberID?) -> [TodoAssigneeCandidate] {
        var candidates: [TodoAssigneeCandidate] = []
        if todo.isTagged {
            if let owner = todo.taggedByMember.flatMap(TodoAssigneeCandidate.init) {
                candidates.append(owner)
            }
        } else if let accountID {
            candidates.append(TodoAssigneeCandidate(id: accountID, name: ""))
        }
        for tag in todo.tags {
            guard let candidate = TodoAssigneeCandidate(tag),
                  !candidates.contains(where: { $0.id == candidate.id })
            else { continue }
            candidates.append(candidate)
        }
        return candidates
    }

    /// The form's candidates: the account, every friend in friend order, then members
    /// already assigned who are no longer friends, so saving keeps them.
    static func form(
        accountID: MemberID?,
        friends: [FriendDTO],
        preservedAssignees: [MemberPreviewDTO]
    ) -> [TodoAssigneeCandidate] {
        var candidates: [TodoAssigneeCandidate] = []
        if let accountID {
            candidates.append(TodoAssigneeCandidate(id: accountID, name: ""))
        }
        let friendsByID = Dictionary(friends.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = DPFriendTagSelectionLogic.mergedItems(
            items: friends.map(TodoFriendTagAdapter.item),
            preservedItems: [],
            selection: []
        )
        for item in ordered {
            guard item.id != accountID, let friend = friendsByID[item.id] else { continue }
            candidates.append(TodoAssigneeCandidate(friend))
        }
        for member in preservedAssignees {
            guard let candidate = TodoAssigneeCandidate(member),
                  !candidates.contains(where: { $0.id == candidate.id })
            else { continue }
            candidates.append(candidate)
        }
        return candidates
    }
}

/// Haptics for the form's assignee picker.
nonisolated enum TodoAssigneeFeedback {
    /// Assigning a tagged friend also drops their tag. While the tag selector is on
    /// screen it reports that change itself, so the picker stays silent to keep one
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

    var body: some View {
        DPMemberTagFlow(spacing: DPSpacing.small) {
            ForEach(candidates) { candidate in
                pill(for: candidate)
            }
        }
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
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DPColor.accent)
                        .accessibilityHidden(true)
                }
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
