import SwiftUI

nonisolated func notificationLocalized(_ key: String, locale: Locale? = nil) -> String {
    AppLocalization.string(key, table: "Notifications", locale: locale)
}

nonisolated enum NotificationDeletionConfirmation: Equatable, Identifiable, Sendable {
    enum ID: Equatable, Hashable, Sendable {
        case notification(NotificationID)
        case allRead
    }

    case notification(NotificationDTO)
    case allRead

    var id: ID {
        switch self {
        case let .notification(notification): .notification(notification.id)
        case .allRead: .allRead
        }
    }

    var titleKey: String {
        switch self {
        case .notification: "notifications.list.deleteConfirmTitle"
        case .allRead: "notifications.list.deleteAllReadTitle"
        }
    }

    var messageKey: String {
        switch self {
        case .notification: "notifications.list.deleteConfirmMessage"
        case .allRead: "notifications.list.deleteAllReadConfirm"
        }
    }

    var confirmTitleKey: String {
        "notifications.common.delete"
    }
}

struct NotificationCenterView: View {
    @ObservedObject var store: NotificationStore
    @Binding private var targetNotificationID: NotificationID?
    var onOpen: (NotificationRoute) async -> Bool
    var onTeamInvitationAccepted: () async -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var deletionConfirmation: NotificationDeletionConfirmation?
    @State private var alertTitle: String?
    @State private var alertMessage: String?
    @State private var highlightedNotificationID: NotificationID?
    @State private var openedScheduleNotificationID: NotificationID?

    init(
        store: NotificationStore,
        targetNotificationID: Binding<NotificationID?> = .constant(nil),
        onOpen: @escaping (NotificationRoute) async -> Bool = { _ in true },
        onTeamInvitationAccepted: @escaping () async -> Void = {}
    ) {
        self.store = store
        _targetNotificationID = targetNotificationID
        self.onOpen = onOpen
        self.onTeamInvitationAccepted = onTeamInvitationAccepted
        _highlightedNotificationID = State(initialValue: targetNotificationID.wrappedValue)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    bulkActionBar
                        .padding(.bottom, DPSpacing.medium)

                    notificationCard
                }
                .frame(maxWidth: 672)
                .padding(.horizontal, DPSpacing.medium)
                .padding(.vertical, DPSpacing.large)
                .frame(maxWidth: .infinity)
            }
            .task {
                store.startPolling()
                if NotificationCenterLoadPolicy.shouldRefresh(
                    targetID: targetNotificationID,
                    notificationsAreEmpty: store.notifications.isEmpty
                ) {
                    await store.refresh()
                }
                await locateTarget(using: proxy)
            }
            .onChange(of: targetNotificationID) { _, _ in
                highlightedNotificationID = nil
                openedScheduleNotificationID = nil
                Task {
                    if targetNotificationID != nil {
                        await store.refresh()
                    }
                    await locateTarget(using: proxy)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                Task { await store.setForeground(phase == .active) }
            }
            .onDisappear {
                highlightedNotificationID = nil
                targetNotificationID = nil
            }
            .background(DPColor.backgroundSecondary)
            .accessibilityIdentifier("screen.notifications")
            // Pushed like every other menu screen, so it leaves through the navigation bar
            // instead of a sheet-only swipe down.
            .navigationTitle(notificationLocalized("notifications.title"))
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await store.refresh()
                await locateTarget(using: proxy)
            }
            .dpConfirmation(
                item: $deletionConfirmation,
                copy: { confirmation in
                    DPConfirmationCopy(
                        title: notificationLocalized(confirmation.titleKey),
                        message: notificationLocalized(confirmation.messageKey),
                        confirmTitle: notificationLocalized(confirmation.confirmTitleKey),
                        cancelTitle: notificationLocalized("notifications.common.cancel"),
                        isDestructive: true
                    )
                },
                confirm: { confirmation, dismiss in
                    dismiss()
                    Task { await delete(confirmation) }
                }
            )
            .alert(
                alertTitle ?? notificationLocalized("notifications.common.error"),
                isPresented: Binding(
                    get: { alertMessage != nil },
                    set: {
                        if !$0 {
                            alertTitle = nil
                            alertMessage = nil
                        }
                    }
                )
            ) {
                Button(notificationLocalized("notifications.common.ok")) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }

    private func locateTarget(using proxy: ScrollViewProxy) async {
        guard let targetNotificationID else {
            highlightedNotificationID = nil
            return
        }

        while !Task.isCancelled {
            switch NotificationCenterTargetLocator.nextAction(
                targetID: targetNotificationID,
                loadedNotificationIDs: store.notifications.map(\.id),
                hasMore: store.hasMore
            ) {
            case .highlight:
                highlightedNotificationID = targetNotificationID
                await Task.yield()
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo(targetNotificationID, anchor: .center)
                }
                if openedScheduleNotificationID != targetNotificationID,
                   let target = store.notifications.first(where: { $0.id == targetNotificationID }),
                   target.type == .scheduleUpdated,
                   let route = await store.open(target) {
                    openedScheduleNotificationID = targetNotificationID
                    _ = await onOpen(route)
                }
                return
            case .loadMore:
                guard await store.loadMore(emitsHaptic: false) else { return }
            case .finished:
                return
            }
        }
    }

    // The retention notice never filled its row and the bulk actions read as two
    // unlabelled glyphs in the navigation bar, so they share the row instead: named
    // buttons at its trailing end, where there is width to spare.
    private var bulkActionBar: some View {
        HStack(alignment: .center, spacing: DPSpacing.compact) {
            Text(notificationLocalized("notifications.list.retentionNotice"))
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: DPSpacing.small) {
                NotificationHeaderActionButton(
                    title: notificationLocalized("notifications.list.markAllAsReadShort"),
                    systemImage: "checkmark.circle",
                    accessibilityIdentifier: "notifications.markAllAsRead"
                ) {
                    Task { await markAllAsRead() }
                }
                .disabled(!canMarkAllAsRead)

                NotificationHeaderActionButton(
                    title: notificationLocalized("notifications.list.deleteReadShort"),
                    systemImage: "trash",
                    isDestructive: true,
                    accessibilityIdentifier: "notifications.deleteRead"
                ) {
                    if canDeleteRead {
                        requestDelete(.allRead)
                    } else {
                        showInformation("notifications.list.noReadNotifications")
                    }
                }
                .disabled(!canDeleteRead)
            }
            .layoutPriority(1)
        }
        .frame(minHeight: DPSize.minimumTouchTarget)
    }

    @ViewBuilder
    private var notificationCard: some View {
        LazyVStack(spacing: 0) {
            if store.isLoading && store.notifications.isEmpty {
                Text(notificationLocalized("notifications.common.loading"))
                    .font(DPTypography.label)
                    .foregroundStyle(DPColor.textMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DPSpacing.extraLarge)
            } else if store.loadFailed && store.notifications.isEmpty {
                DPErrorState(
                    title: notificationLocalized("notifications.messages.loadFailed"),
                    retryTitle: notificationLocalized("notifications.common.retry"),
                    retryAction: { Task { await store.refresh() } }
                )
                .padding(.vertical, DPSpacing.medium)
            } else if store.notifications.isEmpty {
                VStack(spacing: DPSpacing.medium) {
                    Image(systemName: "bell")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(DPColor.textMuted.opacity(0.5))

                    Text(notificationLocalized("notifications.common.empty"))
                        .font(DPTypography.label)
                        .foregroundStyle(DPColor.textMuted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
            } else {
                ForEach(Array(store.notifications.enumerated()), id: \.element.id) { index, notification in
                    NotificationRow(
                        notification: notification,
                        isHighlighted: highlightedNotificationID == notification.id,
                        isDecidingTeamInvitation: store.decidingTeamInvitationIDs.contains(notification.id),
                        onOpen: { Task { await open(notification) } },
                        onDelete: { requestDelete(.notification(notification)) },
                        onDecideTeamInvitation: { decision in
                            Task { await decideTeamInvitation(notification, decision: decision) }
                        }
                    )
                    .id(notification.id)

                    if index < store.notifications.count - 1 || store.hasMore {
                        Divider()
                            .overlay(DPColor.borderPrimary)
                    }
                }

                if store.hasMore {
                    Button {
                        Task { await store.loadMore() }
                    } label: {
                        Group {
                            if store.isLoadingMore {
                                ProgressView()
                                    .tint(DPColor.textSecondary)
                            } else {
                                Text(notificationLocalized("notifications.list.loadMore"))
                                    .font(DPTypography.label)
                                    .foregroundStyle(DPColor.textSecondary)
                            }
                        }
                        .padding(.horizontal, DPSpacing.large)
                        .frame(minHeight: DPSize.minimumTouchTarget)
                        .background(DPColor.backgroundTertiary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isLoadingMore)
                    .frame(maxWidth: .infinity)
                    .padding(DPSpacing.medium)
                }
            }
        }
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.standard)
                .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
        }
        .shadow(color: .black.opacity(0.05), radius: 1, x: 0, y: 1)
    }

    // Every route either switches tabs or replaces the stack this screen sits on, so
    // opening a notification needs no dismissal of its own.
    private func open(_ notification: NotificationDTO) async {
        highlightedNotificationID = nil
        guard let route = await store.open(notification) else { return }
        _ = await onOpen(route)
    }

    private var canMarkAllAsRead: Bool {
        NotificationBulkActionPolicy.canMarkAllAsRead(
            unreadCount: store.unreadCount,
            hasLoadedUnread: store.notifications.contains { !$0.isRead }
        )
    }

    private var canDeleteRead: Bool {
        NotificationBulkActionPolicy.canDeleteRead(
            hasLoadedRead: store.notifications.contains(where: \.isDeletedWithRead),
            hasMore: store.hasMore
        )
    }

    private func markAllAsRead() async {
        guard canMarkAllAsRead else {
            showInformation("notifications.list.noUnreadNotifications")
            return
        }

        do {
            try await store.markAllAsRead()
        } catch {
            alertTitle = notificationLocalized("notifications.common.error")
            alertMessage = notificationLocalized("notifications.messages.markAllAsReadFailed")
        }
    }

    private func delete(_ confirmation: NotificationDeletionConfirmation) async {
        do {
            switch confirmation {
            case let .notification(notification):
                try await store.delete(notification)
            case .allRead:
                try await store.deleteAllRead()
            }
        } catch {
            alertTitle = notificationLocalized("notifications.common.error")
            alertMessage = notificationLocalized("notifications.messages.deleteFailed")
        }
    }

    private func decideTeamInvitation(
        _ notification: NotificationDTO,
        decision: TeamInvitationDecision
    ) async {
        let decided: Bool
        do {
            decided = try await store.decideTeamInvitation(notification, decision: decision)
        } catch {
            alertTitle = notificationLocalized("notifications.common.error")
            alertMessage = TeamInvitationCopy.failureMessage(for: error)
            return
        }
        guard decided else { return }
        if highlightedNotificationID == notification.id {
            highlightedNotificationID = nil
        }
        alertTitle = notificationLocalized("notifications.title")
        alertMessage = teamLocalized(
            TeamInvitationCopy.resultKey(for: decision)
        )
        if decision == .accept {
            await onTeamInvitationAccepted()
        }
    }

    private func showInformation(_ key: String) {
        alertTitle = notificationLocalized("notifications.title")
        alertMessage = notificationLocalized(key)
    }

    private func requestDelete(_ confirmation: NotificationDeletionConfirmation) {
        deletionConfirmation = confirmation
    }
}

private struct NotificationRow: View {
    let notification: NotificationDTO
    let isHighlighted: Bool
    var isDecidingTeamInvitation = false
    let onOpen: () -> Void
    let onDelete: () -> Void
    var onDecideTeamInvitation: (TeamInvitationDecision) -> Void = { _ in }
    @Environment(\.locale) private var locale

    var body: some View {
        NotificationRowSwipe(
            deleteLabel: notificationLocalized("notifications.common.delete"),
            deleteIdentifier: "notifications.row.\(notification.id.uuidString).delete",
            onDelete: onDelete
        ) {
            VStack(alignment: .leading, spacing: DPSpacing.small) {
                openButton
                if notification.type == .teamInviteReceived {
                    TeamInvitationActions(
                        notificationID: notification.id,
                        isWorking: isDecidingTeamInvitation,
                        decide: onDecideTeamInvitation
                    )
                    // Lines up with the message text beside the 40pt avatar.
                    .padding(.leading, 40 + DPSpacing.compact)
                }
            }
            .padding(.horizontal, DPSpacing.medium)
            .padding(.vertical, DPSpacing.compact)
            .background {
                NotificationRowBackground(isRead: notification.isRead)
            }
            .overlay {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: DPRadius.standard)
                        .stroke(DPColor.accent, lineWidth: DPChrome.focusRingWidth)
                }
            }
            .contentShape(Rectangle())
        }
    }

    private var openButton: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: DPSpacing.compact) {
                ZStack(alignment: .topTrailing) {
                    NotificationActorAvatar(notification: notification)
                    if !notification.isRead {
                        NotificationUnreadDot()
                    }
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    NotificationMessageText(notification: notification, ordinaryLineLimit: 2)

                    if let date = NotificationPresentation.date(from: notification.createdAt) {
                        HStack {
                            NotificationRelativeTimeText(date: date)
                            Spacer(minLength: DPSpacing.small)
                            Text(NotificationPresentation.absoluteDate(date, locale: locale))
                                .opacity(0.7)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("notifications.row.\(notification.id.uuidString).open")
    }
}

/// Accept and reject stay on the row after it is read: the invitation is only
/// consumed by a decision, never by opening the notification.
private struct TeamInvitationActions: View {
    let notificationID: NotificationID
    let isWorking: Bool
    let decide: (TeamInvitationDecision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            Text(teamLocalized("team.invite.disclosure"))
                .font(DPTypography.caption)
                .foregroundStyle(DPColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: DPSpacing.small) {
                actionButton(
                    teamLocalized("team.invite.accept"),
                    foreground: DPColor.textOnDark,
                    background: DPColor.success,
                    border: nil,
                    identifier: "accept"
                ) { decide(.accept) }

                actionButton(
                    teamLocalized("team.invite.reject"),
                    foreground: DPColor.danger,
                    background: DPColor.backgroundCard,
                    border: DPColor.dangerBorder,
                    identifier: "reject"
                ) { decide(.reject) }

                if isWorking {
                    ProgressView()
                        .tint(DPColor.textSecondary)
                }
            }
            .disabled(isWorking)
        }
    }

    private func actionButton(
        _ title: String,
        foreground: Color,
        background: Color,
        border: Color?,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(DPFont.light(size: 14, relativeTo: .subheadline))
                .foregroundStyle(foreground)
                .padding(.horizontal, DPSpacing.compact)
                .frame(minHeight: DPSize.minimumTouchTarget)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard, style: .continuous))
                .overlay {
                    if let border {
                        RoundedRectangle(cornerRadius: DPRadius.standard, style: .continuous)
                            .stroke(border, lineWidth: DPChrome.borderWidth)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .opacity(isWorking ? DPChrome.disabledOpacity : 1)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("notifications.row.\(notificationID.uuidString).teamInvite.\(identifier)")
    }
}

nonisolated enum NotificationCenterTargetLocator {
    nonisolated enum Action: Equatable {
        case highlight
        case loadMore
        case finished
    }

    static func nextAction(
        targetID: NotificationID,
        loadedNotificationIDs: [NotificationID],
        hasMore: Bool
    ) -> Action {
        if loadedNotificationIDs.contains(targetID) {
            return .highlight
        }
        return hasMore ? .loadMore : .finished
    }
}

nonisolated enum NotificationCenterLoadPolicy {
    static func shouldRefresh(
        targetID: NotificationID?,
        notificationsAreEmpty: Bool
    ) -> Bool {
        targetID != nil || notificationsAreEmpty
    }
}

/// Reveals a delete button when the row is swiped left.
///
/// The rows sit in a lazy stack rather than a `List`, so `swipeActions` is not
/// available and a `DragGesture` of the row's own would compete with the vertical
/// scroll view it lives in. A nested horizontal scroll view carries the swipe
/// instead: perpendicular axes coexist, so scrolling the list from a row still works.
private struct NotificationRowSwipe<Content: View>: View {
    let deleteLabel: String
    let deleteIdentifier: String
    let onDelete: () -> Void
    @ViewBuilder let content: Content

    @State private var isDeleteActionRevealed = false

    private static var actionWidth: CGFloat { 84 }
    private var coordinateSpaceName: String { "notification-row-swipe-(deleteIdentifier)" }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                content
                    .containerRelativeFrame(.horizontal)

                Button(action: onDelete) {
                    VStack(spacing: DPSpacing.extraSmall) {
                        Image(systemName: "trash")
                            .font(.system(size: 18, weight: .regular))
                        Text(deleteLabel)
                            .font(DPFont.light(size: 12, relativeTo: .caption))
                            .lineLimit(1)
                    }
                    .foregroundStyle(DPColor.textOnDark)
                    .frame(width: Self.actionWidth)
                    .frame(maxHeight: .infinity)
                    .background(DPColor.danger)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(deleteIdentifier)
            }
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .preference(
                            key: NotificationRowSwipeOffsetKey.self,
                            value: proxy.frame(in: .named(coordinateSpaceName)).minX
                        )
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(NotificationRowSwipeSnap(actionWidth: Self.actionWidth))
        .coordinateSpace(name: coordinateSpaceName)
        .onPreferenceChange(NotificationRowSwipeOffsetKey.self) { offset in
            let revealed = offset <= -Self.actionWidth / 2
            guard revealed != isDeleteActionRevealed else { return }
            isDeleteActionRevealed = revealed
            guard revealed else { return }
            DPHapticCenter.shared.emit(.selection)
        }
    }
}

private struct NotificationRowSwipeOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Settles a swiped row either closed or fully open, never part-way.
private struct NotificationRowSwipeSnap: ScrollTargetBehavior {
    let actionWidth: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.x = target.rect.minX > actionWidth / 2 ? actionWidth : 0
    }
}

/// Bulk actions stay disabled while there is nothing for them to change. Read rows past the
/// loaded pages still count, because the server deletes every read notification.
nonisolated enum NotificationBulkActionPolicy {
    static func canMarkAllAsRead(unreadCount: Int, hasLoadedUnread: Bool) -> Bool {
        unreadCount > 0 || hasLoadedUnread
    }

    static func canDeleteRead(hasLoadedRead: Bool, hasMore: Bool) -> Bool {
        hasLoadedRead || hasMore
    }
}

/// The notification list and the Home dropdown mark unread rows the same way.
struct NotificationUnreadDot: View {
    var body: some View {
        Circle()
            .fill(DPColor.accent)
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(DPColor.backgroundCard, lineWidth: DPChrome.focusRingWidth))
            .offset(x: 2, y: -2)
    }
}

struct NotificationRowBackground: View {
    let isRead: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            DPColor.backgroundCard
            if !isRead {
                DPColor.accentSoft.opacity(0.45)
                Rectangle()
                    .fill(DPColor.accent)
                    .frame(width: 4)
            }
        }
    }
}

struct NotificationHeaderActionButton: View {
    let title: String
    let systemImage: String
    var isDestructive = false
    let accessibilityIdentifier: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .regular))
                Text(title)
                    .font(DPFont.light(size: 12, relativeTo: .caption))
                    .lineLimit(1)
            }
            .foregroundStyle(isDestructive ? DPColor.textMuted : DPColor.textSecondary)
            .padding(.horizontal, 10)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(DPColor.backgroundTertiary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

private struct NotificationActorAvatar: View {
    let notification: NotificationDTO

    var body: some View {
        if let icon = NotificationPresentation.systemIcon(for: notification.type) {
            NotificationSystemIconView(icon: icon, size: 40)
        } else {
            DPProfileAvatar(
                memberID: notification.actorId,
                hasProfilePhoto: notification.payload.actor?.hasProfilePhoto,
                profilePhotoVersion: notification.payload.actor?.profilePhotoVersion ?? 0,
                size: 40
            )
        }
    }
}

struct NotificationBellButton: View {
    @ObservedObject var store: NotificationStore
    @Binding var isPresented: Bool

    var body: some View {
        Button {
            present()
        } label: {
            Image(systemName: store.unreadCount > 0 ? "bell.badge.fill" : "bell")
                .symbolRenderingMode(.hierarchical)
                .overlay(alignment: .topTrailing) {
                    if store.unreadCount > 0 {
                        Text(store.unreadCountLabel)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 3)
                            .frame(minWidth: 14, minHeight: 14)
                            .background(DPColor.danger, in: Capsule())
                            .offset(x: 8, y: -8)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if store.hasFriendRequests {
                        HStack(spacing: 1) {
                            Image(systemName: "person.fill")
                                .font(.system(size: 7, weight: .bold))
                            Text(store.friendRequestCountLabel)
                                .font(.system(size: 8, weight: .bold))
                        }
                        .foregroundStyle(DPColor.textOnDark)
                        .padding(.horizontal, 3)
                        .frame(minHeight: 14)
                        .background(DPColor.warning, in: Capsule())
                        .offset(x: -6, y: 8)
                        .accessibilityHidden(true)
                    }
                }
                .frame(minWidth: DPSize.minimumTouchTarget, minHeight: DPSize.minimumTouchTarget)
                .contentShape(Rectangle())
        }
        .accessibilityRepresentation {
            Button {
                present()
            } label: {
                Color.clear
                    .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(notificationLocalized("notifications.title"))
            .accessibilityValue(accessibilityValue)
            .accessibilityIdentifier("notifications.bell")
        }
    }

    private func present() {
        guard !isPresented else { return }
        isPresented = true
    }

    private var accessibilityValue: String {
        [
            store.unreadCount > 0
                ? AppLocalization.format(
                    "notifications.bell.unread",
                    table: "Notifications",
                    arguments: [store.unreadCountLabel]
                )
                : nil,
            store.hasFriendRequests
                ? AppLocalization.format(
                    "notifications.bell.friendRequests",
                    table: "Notifications",
                    arguments: [store.friendRequestCountLabel]
                )
                : nil,
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }
}
