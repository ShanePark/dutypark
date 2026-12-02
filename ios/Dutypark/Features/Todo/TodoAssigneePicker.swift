import Combine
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
/// The owner assigns through the create and edit form; every participant can also change
/// the assignees from the detail, through `TodoAssigneeEditorView`.
nonisolated enum TodoAssigneeCandidates {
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

/// Toggleable pills, one per candidate, used by the create and edit form. The picker only
/// reports toggles; the form owns the selection and the haptics.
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

/// The detail editor's local selection (R7). Toggles change only this; Done saves it whole.
nonisolated struct TodoAssigneePickerSelection: Equatable, Sendable {
    private(set) var selectedIDs: Set<MemberID>

    init(todo: TodoDTO) {
        selectedIDs = Set(todo.assignees.compactMap(\.id))
    }

    /// Everyone the editor offers: the participants with a member to assign, author first.
    static func candidates(from participants: [TodoParticipant]) -> [TodoParticipant] {
        participants.filter { $0.memberID != nil }
    }

    mutating func toggle(_ id: MemberID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    func hasChanges(from todo: TodoDTO) -> Bool {
        selectedIDs != Set(todo.assignees.compactMap(\.id))
    }

    /// The selection in participant order, as Done sends it.
    func orderedIDs(in participants: [TodoParticipant]) -> [MemberID] {
        participants.compactMap(\.memberID).filter(selectedIDs.contains)
    }
}

/// Haptics for the detail's assignee editor. A toggle is a discrete value change; the save's
/// outcome comes from the view model, and Cancel stays silent.
nonisolated enum TodoAssigneePickerFeedback {
    static func toggle(isEnabled: Bool) -> DPHapticKind? {
        isEnabled ? .selection : nil
    }
}

/// The detail's in-place assignee editing (R7). It lives as long as the detail, so closing
/// the detail discards an unsaved selection.
@MainActor
final class TodoAssigneeEditor: ObservableObject {
    enum SaveOutcome: Equatable {
        case saved
        /// Done with the saved selection: edit mode ends without a request.
        case unchanged
        /// Edit mode stays, with the selection kept; the view model holds the error.
        case failed
        /// Not editing, or a save is already in flight.
        case ignored
    }

    @Published private(set) var selection: TodoAssigneePickerSelection?
    @Published private(set) var isSaving = false

    var isEditing: Bool { selection != nil }
    var selectedIDs: Set<MemberID> { selection?.selectedIDs ?? [] }

    nonisolated static func selectedCountText(_ count: Int, locale: Locale? = nil) -> String {
        AppLocalization.format(
            "todo.assigneePicker.selectedCount",
            table: "Todo",
            arguments: [Int64(count)],
            locale: locale
        )
    }

    /// Starts from the current assignees.
    func begin(todo: TodoDTO) {
        guard selection == nil else { return }
        selection = TodoAssigneePickerSelection(todo: todo)
    }

    func toggle(_ id: MemberID, model: TodoViewModel) {
        guard !isSaving, var current = selection else { return }
        current.toggle(id)
        selection = current
        if let kind = TodoAssigneePickerFeedback.toggle(isEnabled: true) {
            model.emitHaptic(kind)
        }
    }

    func cancel() {
        guard !isSaving else { return }
        selection = nil
    }

    /// Saves the whole selection in one request. The view model gives the outcome feedback.
    func save(todo: TodoDTO, participants: [TodoParticipant], model: TodoViewModel) async -> SaveOutcome {
        guard !isSaving, let current = selection else { return .ignored }
        guard current.hasChanges(from: todo) else {
            selection = nil
            return .unchanged
        }
        isSaving = true
        let saved = await model.replaceAssignees(todo: todo, ids: current.orderedIDs(in: participants))
        isSaving = false
        guard saved else { return .failed }
        selection = nil
        return .saved
    }
}

/// The expanded 담당자 row (R7): every participant with a checkbox, then the selected count,
/// Cancel and Done. Its buttons give no press feedback: toggles tick through the editor, a save
/// ends in the view model's outcome, and Cancel is silent.
struct TodoAssigneeEditorView: View {
    nonisolated static let avatarSize: CGFloat = 32

    @ObservedObject var editor: TodoAssigneeEditor
    let participants: [TodoParticipant]
    let isDisabled: Bool
    let onToggle: (MemberID) -> Void
    let onCancel: () -> Void
    let onDone: () -> Void

    private var isLocked: Bool { isDisabled || editor.isSaving }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                ForEach(TodoAssigneePickerSelection.candidates(from: participants)) { participant in
                    row(participant)
                }
            }

            Rectangle()
                .fill(DPColor.borderPrimary)
                .frame(height: DPChrome.borderWidth)
                .padding(.top, DPSpacing.small)

            HStack(spacing: DPSpacing.small) {
                Text(verbatim: TodoAssigneeEditor.selectedCountText(editor.selectedIDs.count))
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textMuted)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button(todoLocalized("common.cancel"), action: onCancel)
                    .buttonStyle(TodoAssigneeEditorCancelButtonStyle())
                    .accessibilityIdentifier("todo.detail.assigneeEditor.cancel")

                Button(todoLocalized("common.done"), action: onDone)
                    .buttonStyle(TodoAssigneeEditorDoneButtonStyle())
                    .accessibilityIdentifier("todo.detail.assigneeEditor.done")
            }
            .disabled(isLocked)
            .padding(.vertical, DPSpacing.small)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("todo.detail.assigneeEditor")
    }

    private func row(_ participant: TodoParticipant) -> some View {
        let id = participant.memberID ?? 0
        let isSelected = editor.selectedIDs.contains(id)
        return Button {
            onToggle(id)
        } label: {
            HStack(spacing: DPSpacing.compact) {
                DPProfileAvatar(
                    memberID: participant.memberID,
                    hasProfilePhoto: participant.hasProfilePhoto,
                    profilePhotoVersion: participant.profilePhotoVersion,
                    size: Self.avatarSize
                )
                .todoAuthorCrown(
                    participant.isAuthor,
                    avatarSize: Self.avatarSize,
                    ringColor: isSelected ? DPColor.accentSoft : DPColor.backgroundSecondary
                )
                .accessibilityHidden(true)
                Text(verbatim: participant.name)
                    .font(DPTypography.bodyMedium)
                    .foregroundStyle(DPColor.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                checkbox(isSelected: isSelected)
            }
            .padding(.horizontal, DPSpacing.small)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(
                isSelected ? DPColor.accentSoft : Color.clear,
                in: RoundedRectangle(cornerRadius: DPRadius.standard)
            )
            .contentShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .opacity(isLocked ? DPChrome.disabledOpacity : 1)
        // The checkbox carries the assignment, so only the author is named beside the name.
        .accessibilityLabel(Text(verbatim: TodoParticipantAccessibility.label(for: participant, includesAssignment: false)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func checkbox(isSelected: Bool) -> some View {
        RoundedRectangle(cornerRadius: DPRadius.compact)
            .fill(isSelected ? DPColor.accent : DPColor.backgroundCard)
            .overlay {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(DPColor.textOnDark)
                } else {
                    RoundedRectangle(cornerRadius: DPRadius.compact)
                        .strokeBorder(DPColor.borderInput, lineWidth: 1.5)
                }
            }
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
    }
}

/// The outline look without the outline style's press haptic: Cancel is silent.
private struct TodoAssigneeEditorCancelButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DPTypography.bodyMedium)
            .foregroundStyle(DPColor.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, DPSpacing.medium)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .fill(configuration.isPressed ? DPColor.backgroundHover : DPColor.backgroundCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .strokeBorder(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
            )
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
    }
}

/// The primary accent fill, without a press haptic of its own.
private struct TodoAssigneeEditorDoneButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DPFont.bold(size: 15, relativeTo: .body))
            .foregroundStyle(DPColor.textOnDark)
            .lineLimit(1)
            .padding(.horizontal, DPSpacing.medium)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .fill(configuration.isPressed ? DPColor.accentHover : DPColor.accent)
            )
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
    }
}
