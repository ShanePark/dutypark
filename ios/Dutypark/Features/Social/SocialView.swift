import SwiftUI

struct SocialView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var viewModel: SocialViewModel
    @State private var isSearchPresented = false
    @State private var isHelpPresented = false
    @State private var candidate: SearchCandidate?
    @State private var confirmedCandidate: SearchCandidate?
    @State private var confirmation: SocialConfirmation?
    @State private var isPerformingConfirmation = false
    @State private var actionCandidate: ActionCandidate?
    @State private var pendingFriendAction: SocialConfirmation?
    /// The overlay calls `onDismiss` for every dismissal source, so this flag keeps
    /// an explicit close from producing two routine ticks.
    @State private var modalDismissHapticSent = false
    @State private var inlineFriendOrder: [MemberID]?
    @State private var draggedFriendID: MemberID?
    /// The card under the finger, read only by the press progress ring.
    @State private var pressedFriendID: MemberID?
    @State private var friendDragLocation: CGPoint?
    @State private var friendDragPreviewSize: CGSize?
    @State private var friendDragGrabOffset: CGSize?
    @State private var friendDropTargets: [DPFriendDropTarget] = []
    @State private var friendDragReferenceTargets: [DPFriendDropTarget] = []
    @State private var friendDragOriginalOrder: [MemberID] = []
    @State private var isEditingOrder = false
    @State private var isSavingFriendOrder = false

    private let onOpenCalendar: (MemberID) -> Void

    init(
        repository: any SocialRepository = LiveSocialRepository(),
        onMutation: @escaping @MainActor (Bool) async -> Void = { _ in },
        onOpenCalendar: @escaping (MemberID) -> Void
    ) {
        _viewModel = StateObject(
            wrappedValue: SocialViewModel(repository: repository, onMutation: onMutation)
        )
        self.onOpenCalendar = onOpenCalendar
    }

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.friends.isEmpty && !viewModel.hasPendingRequests {
                ProgressView(social("social.loading"))
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("social.loading")
            } else {
                friendContent
            }
        }
        .background(DPColor.backgroundSecondary.ignoresSafeArea())
        .dpCenteredNavigationTitle(social("social.title"))
        .toolbar { headerActions }
        .task { await viewModel.load() }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            pressedFriendID = nil
            if let draggedFriendID { cancelFriendDrag(draggedFriendID) }
        }
        .onChange(of: viewModel.friends.count) { _, count in
            guard isEditingOrder else { return }
            if let draggedFriendID { cancelFriendDrag(draggedFriendID) }
            if count < 2 { isEditingOrder = false }
        }
        .refreshable { await viewModel.refresh() }
        .overlay {
            ZStack(alignment: .topLeading) {
                if let draggedFriendID,
                   let friendDragLocation,
                   let friendDragPreviewSize,
                   let friendDragGrabOffset,
                   let friend = displayedFriends.first(where: { $0.member.id == draggedFriendID }) {
                    friendCard(friend, isDragPreview: true)
                        .frame(width: friendDragPreviewSize.width, height: friendDragPreviewSize.height)
                        .dpDragLift(tint: DPColor.accent, cornerRadius: DPRadius.large)
                        .position(
                            x: friendDragLocation.x - friendDragGrabOffset.width,
                            y: friendDragLocation.y - friendDragGrabOffset.height
                        )
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
#if DEBUG
                if isSocialReorderUITesting {
                    uiTestingProbes
                }
#endif
            }
        }
        .sheet(item: $actionCandidate, onDismiss: finishFriendActionSheetDismissal) { candidate in
            FriendActionSheet(
                friend: candidate.friend,
                close: closeFriendActionSheet,
                addFamily: { queueFriendAction(.sendFamily(candidate.friend)) },
                removeFamily: { queueFriendAction(.removeFamily(candidate.friend)) },
                removeFriend: { queueFriendAction(.removeFriend(candidate.friend)) },
                onBlock: { queueFriendAction(.block(candidate.friend)) }
            )
            .presentationDetents([
                .height(FriendActionSheetLayout.defaultHeight)
            ])
            .presentationDragIndicator(.hidden)
            .presentationCornerRadius(DPRadius.extraLarge)
            .presentationBackground(DPColor.backgroundCard)
        }
        .fullScreenCover(isPresented: $isHelpPresented) {
            DPModalOverlay(
                onDismiss: { finishModalDismissal { isHelpPresented = false } },
                dismissHaptic: nil
            ) { availableSize, dismiss in
                SocialHelpModal(
                    maximumHeight: availableSize.height,
                    dismiss: { dismissModalWithHaptic(dismiss) }
                )
            }
        }
        .fullScreenCover(isPresented: $isSearchPresented) {
            DPModalOverlay(
                onDismiss: { finishModalDismissal { isSearchPresented = false } },
                dismissHaptic: nil
            ) { availableSize, dismiss in
                FriendSearchModalView(
                    viewModel: viewModel,
                    availableSize: availableSize,
                    onSelectCandidate: { candidate = SearchCandidate(member: $0) },
                    onDismiss: { dismissModalWithHaptic(dismiss) }
                )
                .dpConfirmation(
                    item: $candidate,
                    copy: { candidate in
                        DPConfirmationCopy(
                            title: social("social.confirm.sendFriend.title"),
                            message: socialFormat("social.confirm.sendFriend.message", candidate.member.name),
                            confirmTitle: social("social.confirm.sendFriend.action"),
                            cancelTitle: social("social.action.cancelDialog")
                        )
                    },
                    finishDismissal: {
                        let confirmed = confirmedCandidate
                        confirmedCandidate = nil
                        candidate = nil
                        // Sent only once the panel is gone, so a failure alert can be
                        // presented by the search modal underneath it.
                        guard let confirmed else { return }
                        Task {
                            await viewModel.sendFriendRequest(to: confirmed.member)
                            if viewModel.errorKey == nil {
                                dismissModalAfterOutcome(dismiss)
                            }
                        }
                    },
                    confirm: { candidate, confirmationDismiss in
                        confirmedCandidate = candidate
                        confirmationDismiss()
                    }
                )
            }
        }
        .fullScreenCover(item: $confirmation) { confirmation in
            DPModalOverlay(
                maximumContentWidth: DPConfirmationPanel.maximumWidth,
                onDismiss: { self.confirmation = nil },
                canDismiss: !isPerformingConfirmation,
                dismissHaptic: nil
            ) { availableSize, dismiss in
                DPConfirmationPanel(
                    title: social(confirmation.titleKey),
                    message: socialFormat(confirmation.messageKey, confirmation.memberName),
                    confirmTitle: social(confirmation.confirmKey),
                    cancelTitle: social("social.action.cancelDialog"),
                    isDestructive: confirmation.isDestructive,
                    isWorking: isPerformingConfirmation,
                    maximumHeight: availableSize.height,
                    cancel: dismiss,
                    confirm: {
                        perform(confirmation, dismiss: dismiss)
                    }
                )
            }
            .interactiveDismissDisabled(isPerformingConfirmation)
        }
        .alert(
            social("social.error.title"),
            isPresented: Binding(
                get: { viewModel.errorKey != nil },
                set: { if !$0 { viewModel.dismissError() } }
            )
        ) {
            Button(social("social.action.ok")) { viewModel.dismissError() }
        } message: {
            Text(social(viewModel.errorKey ?? "social.error.generic"))
        }
    }

    /// Applied to the mutating controls only. Disabling the whole screen would
    /// also tear down the friend reorder gesture while a save is in flight.
    private var isMutationInFlight: Bool {
        viewModel.isPerformingAction || isSavingFriendOrder
    }

    private var friendContent: some View {
        ScrollView {
            // The outer stack must stay eager: a lazy one made the content height
            // unstable, and the friend drop-target geometry re-published forever.
            // The friend panel's own `LazyVStack` keeps the rows lazy.
            VStack(spacing: DPSpacing.large) {
                if viewModel.hasPendingRequests {
                    requestsPanel
                }

                friendsPanel

                BlockedMembersPanel(
                    members: viewModel.blockedMembers,
                    isDisabled: isMutationInFlight,
                    unblock: { member in
                        presentConfirmation(.unblock(member))
                    }
                )
            }
            .padding(.horizontal, DPSpacing.medium)
            .padding(.top, DPSpacing.small)
            .padding(.bottom, DPSpacing.large)
        }
        .coordinateSpace(name: SocialFriendDragCoordinateSpace.name)
        .onPreferenceChange(DPFriendDropTargetPreferenceKey.self) {
            friendDropTargets = $0
        }
        .scrollDisabled(draggedFriendID != nil)
        .dpDragFeedback(dragID: draggedFriendID)
        .dpDragRetargetFeedback(target: friendDragRetargetSlot)
        .accessibilityIdentifier("social.list")
    }

    @ToolbarContentBuilder
    private var headerActions: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            DPHelpButton(label: social("social.help.open"), inNavigationBar: true) {
                withoutPresentationAnimation { isHelpPresented = true }
            }
            .accessibilityIdentifier("social.help")

            Button {
                DPHapticCenter.shared.emit(.routine)
                withoutPresentationAnimation { isSearchPresented = true }
            } label: {
                Image(systemName: "person.badge.plus")
            }
            .accessibilityLabel(social("social.action.addFriend"))
            .accessibilityIdentifier("social.addFriend")
            .disabled(isMutationInFlight)
        }
    }

    private var requestsPanel: some View {
        VStack(spacing: 0) {
            SocialPanelHeader(
                title: social("social.section.requests"),
                count: viewModel.receivedRequests.count + viewModel.sentRequests.count,
                systemImage: "person.crop.circle.badge.checkmark",
                colors: [DPColor.warning, DPColor.warningHover]
            )

            LazyVStack(spacing: DPSpacing.compact) {
                ForEach(viewModel.receivedRequests, id: \.id) { request in
                    receivedRequestCard(request)
                }
                ForEach(viewModel.sentRequests, id: \.id) { request in
                    sentRequestCard(request)
                }
            }
            .padding(DPSpacing.medium)
            .disabled(isMutationInFlight)
        }
        .background(DPColor.backgroundCard)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.extraLarge, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.extraLarge, style: .continuous)
                .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
        }
        .shadow(color: Color.black.opacity(0.05), radius: 2, y: 1)
    }

    private var friendsPanel: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            HStack(spacing: DPSpacing.small) {
                HStack(spacing: DPSpacing.small) {
                    Text(social("social.section.friends"))
                        .font(DPFont.bold(size: 16, relativeTo: .body))
                        .foregroundStyle(DPColor.textPrimary)
                    Text(String(viewModel.friends.count))
                        .font(DPTypography.caption)
                        .foregroundStyle(DPColor.textMuted)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if viewModel.friends.count >= 2 {
                    orderToggle
                }
            }
            .padding(.horizontal, DPSpacing.compact)

            if isEditingOrder {
                Label(social("social.reorder.hint"), systemImage: "arrow.up.arrow.down")
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textSecondary)
                    .padding(.horizontal, DPSpacing.compact)
            }

            LazyVStack(spacing: 0) {
                if displayedFriends.isEmpty {
                    emptyFriends
                } else {
                    ForEach(Array(displayedFriends.enumerated()), id: \.element.member.id) { index, friend in
                        if index > 0 {
                            friendRowSeparator
                        }
                        friendCard(friend)
                    }
                    if !isEditingOrder {
                        friendRowSeparator
                        addFriendCard
                    }
                }
            }
            .padding(.horizontal, SocialFriendCardLayout.panelInset)
            .background(DPColor.backgroundCard)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.extraLarge, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.extraLarge, style: .continuous)
                    .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
            }
        }
    }

    private var orderToggle: some View {
        Button {
            isEditingOrder.toggle()
            DPHapticCenter.shared.emit(.selection)
        } label: {
            Label(
                isEditingOrder ? social("social.action.done") : social("social.action.reorder"),
                systemImage: isEditingOrder ? "checkmark" : "arrow.up.arrow.down"
            )
            .font(DPTypography.label)
            .foregroundStyle(isEditingOrder ? DPColor.textOnDark : DPColor.textPrimary)
            .padding(.horizontal, DPSpacing.compact)
            .frame(minHeight: 36)
            .background(isEditingOrder ? DPColor.accent : DPColor.backgroundCard)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(isEditingOrder ? DPColor.accent : DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
            }
            .frame(minHeight: DPSize.minimumTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(SocialCompactActionButtonStyle())
        .accessibilityIdentifier("social.reorder.toggle")
        .disabled(isMutationInFlight || draggedFriendID != nil)
    }

    private var friendRowSeparator: some View {
        Rectangle()
            .fill(DPColor.borderPrimary)
            .frame(height: DPChrome.borderWidth)
            .accessibilityHidden(true)
    }

    private func receivedRequestCard(_ request: FriendRequestDTO) -> some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            requestIdentity(
                member: request.fromMember,
                type: request.requestType,
                subtitle: requestTypeLabel(request.requestType)
            )

            HStack(spacing: DPSpacing.small) {
                Spacer(minLength: 0)

                compactActionButton(
                    social("social.action.accept"),
                    foreground: DPColor.textOnDark,
                    background: DPColor.success,
                    border: nil
                ) {
                    Task { await viewModel.accept(request) }
                }

                compactActionButton(
                    social("social.action.reject"),
                    foreground: DPColor.danger,
                    background: DPColor.backgroundCard,
                    border: DPColor.dangerBorder
                ) {
                    presentConfirmation(.reject(request))
                }
            }
        }
        .padding(DPSpacing.medium)
        .background(DPColor.accentSoft)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.large, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.large, style: .continuous)
                .stroke(DPColor.accentBorder, lineWidth: DPChrome.borderWidth)
        }
    }

    private func sentRequestCard(_ request: FriendRequestDTO) -> some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            requestIdentity(
                member: request.toMember,
                type: request.requestType,
                subtitle: socialFormat("social.request.sent", requestTypeLabel(request.requestType))
            )

            HStack {
                Spacer(minLength: 0)
                compactActionButton(
                    social("social.action.cancel"),
                    foreground: DPColor.warningHover,
                    background: DPColor.backgroundCard,
                    border: DPColor.warningBorder
                ) {
                    presentConfirmation(.cancel(request))
                }
            }
        }
        .padding(DPSpacing.medium)
        .background(DPColor.warningSoft)
        .clipShape(RoundedRectangle(cornerRadius: DPRadius.large, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DPRadius.large, style: .continuous)
                .stroke(DPColor.warningBorder, lineWidth: DPChrome.borderWidth)
        }
    }

    private func requestIdentity(
        member: MemberPreviewDTO,
        type: FriendRequestType,
        subtitle: String
    ) -> some View {
        HStack(spacing: DPSpacing.compact) {
            RequestAvatar(member: member, type: type)

            VStack(alignment: .leading, spacing: 2) {
                Text(member.name)
                    .font(DPFont.bold(size: 16, relativeTo: .body))
                    .foregroundStyle(DPColor.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func compactActionButton(
        _ title: String,
        foreground: Color,
        background: Color,
        border: Color?,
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
        }
        .buttonStyle(SocialCompactActionButtonStyle())
    }

    private var displayedFriends: [DashboardFriendDetailDTO] {
        let friends = viewModel.orderedFriends
        guard let inlineFriendOrder else { return friends }
        let positions = Dictionary(
            uniqueKeysWithValues: inlineFriendOrder.enumerated().map { ($1, $0) }
        )
        return friends.sorted {
            positions[$0.member.id ?? -1, default: .max]
                < positions[$1.member.id ?? -1, default: .max]
        }
    }

    private func friendCard(
        _ friend: DashboardFriendDetailDTO,
        isDragPreview: Bool = false
    ) -> some View {
        HStack(alignment: .center, spacing: 0) {
            if isEditingOrder {
                friendIdentity(friend)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("social.friend.\(friend.member.id ?? -1)")
                    .accessibilityHint(social("social.hint.friendOrder"))
                    .accessibilityActions {
                        ForEach(accessibleFriendMoves(friend), id: \.offset) { move in
                            Button(social(move.key)) {
                                guard let memberID = friend.member.id else { return }
                                moveFriend(memberID: memberID, to: move.destinationIndex)
                            }
                        }
                    }
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DPColor.textSecondary)
                    .frame(width: SocialFriendCardLayout.managementWidth, height: DPSize.minimumTouchTarget)
                    .background(DPColor.backgroundTertiary, in: RoundedRectangle(cornerRadius: DPRadius.standard))
                    .accessibilityHidden(true)
            } else {
                Button {
                    guard let id = friend.member.id else { return }
                    DPHapticCenter.shared.emit(.routine)
                    onOpenCalendar(id)
                } label: {
                    friendIdentity(friend)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("social.friend.\(friend.member.id ?? -1)")
                .accessibilityHint(social("social.action.openCalendar"))

                friendManagementButton(friend)
            }
        }
        .frame(maxWidth: .infinity, minHeight: SocialFriendCardLayout.rowHeight)
        .contentShape(Rectangle())
        .modifier(friendReorderGesture(friend, isDragPreview: isDragPreview))
        .background {
            if isDragPreview {
                RoundedRectangle(cornerRadius: DPRadius.large, style: .continuous)
                    .fill(DPColor.backgroundCard)
            }
        }
        .dpDragSourceSlot(
            isLifted: draggedFriendID == friend.member.id && !isDragPreview,
            tint: DPColor.accent,
            cornerRadius: 0
        )
        .background {
            if !isDragPreview, let memberID = friend.member.id {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: DPFriendDropTargetPreferenceKey.self,
                        value: [DPFriendDropTarget(
                            memberID: memberID,
                            frame: proxy.frame(in: .named(SocialFriendDragCoordinateSpace.name))
                        )]
                    )
                }
            }
        }
        .dpPressProgress(
            isPressing: pressedFriendID == friend.member.id,
            isDragging: draggedFriendID == friend.member.id,
            tint: DPColor.accent
        )
    }

    private func friendIdentity(_ friend: DashboardFriendDetailDTO) -> some View {
        HStack(spacing: SocialFriendCardLayout.contentSpacing) {
            SocialAvatar(member: friend.member, size: SocialFriendCardLayout.avatarSize)
            HStack(spacing: 6) {
                Text(friend.member.name)
                    .font(DPFont.bold(size: 15, relativeTo: .subheadline))
                    .foregroundStyle(DPColor.textPrimary)
                    .lineLimit(1)
                if friend.isFamily {
                    Image(systemName: "house.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(DPColor.warning)
                        .accessibilityLabel(social("social.label.family"))
                }
                if !isEditingOrder {
                    Image(systemName: "calendar")
                        .font(.system(size: 14))
                        .foregroundStyle(DPColor.accent)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: SocialFriendCardLayout.rowHeight, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func friendManagementButton(_ friend: DashboardFriendDetailDTO) -> some View {
        Button {
            DPHapticCenter.shared.emit(.selection)
            actionCandidate = ActionCandidate(friend: friend)
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(DPColor.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(social("social.action.manage"))
        .accessibilityIdentifier("social.friend.\(friend.member.id ?? -1).more")
        .frame(
            minWidth: SocialFriendCardLayout.managementWidth,
            maxWidth: SocialFriendCardLayout.managementWidth,
            minHeight: SocialFriendCardLayout.rowHeight
        )
        .disabled(isMutationInFlight)
    }

    private func isFriendReorderEnabled(
        _ friend: DashboardFriendDetailDTO,
        isDragPreview: Bool
    ) -> Bool {
        isEditingOrder && !isDragPreview && friend.member.id != nil && viewModel.friends.count >= 2
    }

    /// The final drag location the iOS 17 fallback reports is unused: the last
    /// `onChanged` already applied it.
    private func friendReorderGesture(
        _ friend: DashboardFriendDetailDTO,
        isDragPreview: Bool
    ) -> DPFriendReorderGesture {
        DPFriendReorderGesture(
            isEnabled: isFriendReorderEnabled(friend, isDragPreview: isDragPreview),
            coordinateSpaceName: SocialFriendDragCoordinateSpace.name,
            onPressBegan: {
                guard let memberID = friend.member.id else { return }
                pressedFriendID = memberID
            },
            onPressEnded: {
                // A late ending from a card released moments ago must not empty
                // a ring that has since started filling on another card.
                guard pressedFriendID == friend.member.id else { return }
                pressedFriendID = nil
            },
            onBegan: { location in
                guard let memberID = friend.member.id else { return }
                updateFriendDrag(memberID: memberID, location: location)
            },
            onChanged: { location in
                guard let memberID = friend.member.id else { return }
                updateFriendDrag(memberID: memberID, location: location)
            },
            onEnded: { _ in finishFriendDrag(friend.member.id) },
            onCancelled: {
                guard let memberID = friend.member.id else { return }
                cancelFriendDrag(memberID)
            }
        )
    }

    private func accessibleFriendMoves(
        _ friend: DashboardFriendDetailDTO
    ) -> [FriendAccessibleMove] {
        guard viewModel.orderedFriends.count >= 2,
              let memberID = friend.member.id else { return [] }
        let friendIDs = displayedFriends.compactMap(\.member.id)
        guard let index = friendIDs.firstIndex(of: memberID) else { return [] }

        var moves: [FriendAccessibleMove] = []
        if index > 0 {
            moves.append(.init(offset: -1, destinationIndex: index - 1, key: "social.action.moveUp"))
        }
        if index < friendIDs.count - 1 {
            moves.append(.init(offset: 1, destinationIndex: index + 1, key: "social.action.moveDown"))
        }
        return moves
    }

    /// The slot the held card occupies. Nil without a drag, so accessibility moves and
    /// the order reset after a save do not tick.
    private var friendDragRetargetSlot: Int? {
        guard let draggedFriendID, let inlineFriendOrder else { return nil }
        return inlineFriendOrder.firstIndex(of: draggedFriendID)
    }

    private func cancelFriendDrag(_ memberID: MemberID) {
        guard DPFriendLiveOrder.cancel(memberID, draggedID: draggedFriendID, inlineOrder: &inlineFriendOrder) else { return }
        clearFriendDrag()
    }

    private func updateFriendDrag(memberID: MemberID, location: CGPoint) {
        guard isEditingOrder, !isMutationInFlight, !viewModel.isReordering else { return }
        if draggedFriendID != memberID {
            let ids = displayedFriends.compactMap(\.member.id)
            inlineFriendOrder = ids
            draggedFriendID = memberID
            friendDragOriginalOrder = ids
            friendDragReferenceTargets = friendDropTargets.sorted { $0.frame.minY < $1.frame.minY }
            if let frame = friendDropTargets.last(where: { $0.memberID == memberID })?.frame {
                friendDragPreviewSize = frame.size
                friendDragGrabOffset = CGSize(
                    width: location.x - frame.midX,
                    height: location.y - frame.midY
                )
            }
        }
        guard let previewSize = friendDragPreviewSize,
              let grabOffset = friendDragGrabOffset,
              !friendDragOriginalOrder.isEmpty else { return }

        friendDragLocation = location
        let previewFrame = CGRect(
            x: location.x - grabOffset.width - previewSize.width / 2,
            y: location.y - grabOffset.height - previewSize.height / 2,
            width: previewSize.width,
            height: previewSize.height
        )
        let nextOrder = DPFriendLiveOrder.reordered(
            friendDragOriginalOrder,
            draggedID: memberID,
            previewFrame: previewFrame,
            targets: friendDragReferenceTargets
        )
        guard nextOrder != inlineFriendOrder else { return }
        withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
            inlineFriendOrder = nextOrder
        }
    }

    private func finishFriendDrag(_ memberID: MemberID?) {
        guard scenePhase == .active, let memberID, draggedFriendID == memberID else { return }
        let finalOrder = inlineFriendOrder
        clearFriendDrag()
        guard let finalOrder,
              finalOrder != viewModel.orderedFriends.compactMap(\.member.id) else {
            inlineFriendOrder = nil
            return
        }
        saveFriendOrder(finalOrder)
    }

    private func moveFriend(memberID: MemberID, to destinationIndex: Int) {
        guard isEditingOrder, !isMutationInFlight, !viewModel.isReordering else { return }
        var ids = displayedFriends.compactMap(\.member.id)
        guard let sourceIndex = ids.firstIndex(of: memberID), sourceIndex != destinationIndex else { return }
        ids.remove(at: sourceIndex)
        ids.insert(memberID, at: min(max(0, destinationIndex), ids.count))
        withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
            inlineFriendOrder = ids
        }
        saveFriendOrder(ids)
    }

    private func saveFriendOrder(_ ids: [MemberID]) {
        guard !isSavingFriendOrder else { return }
        isSavingFriendOrder = true
        Task {
            let didSave = await viewModel.saveFriendOrder(ids)
            isSavingFriendOrder = false
            withAnimation(.snappy(duration: 0.16, extraBounce: 0)) {
                // On failure the model has already restored its previous order
                // and shows the reorder error.
                inlineFriendOrder = nil
            }
            if !didSave {
                clearFriendDrag()
            }
        }
    }

    private func clearFriendDrag() {
        draggedFriendID = nil
        friendDragLocation = nil
        friendDragPreviewSize = nil
        friendDragGrabOffset = nil
        friendDragReferenceTargets = []
        friendDragOriginalOrder = []
    }

    private func queueFriendAction(_ action: SocialConfirmation) {
        DPHapticCenter.shared.emit(.selection)
        pendingFriendAction = action
        actionCandidate = nil
    }

    private func closeFriendActionSheet() {
        DPHapticCenter.shared.emit(.routine)
        actionCandidate = nil
    }

    private func finishFriendActionSheetDismissal() {
        // Also runs for passive teardown, and an explicit close already gave its
        // haptic, so nothing is emitted here.
        if let pendingFriendAction {
            self.pendingFriendAction = nil
            presentConfirmation(pendingFriendAction)
        }
    }

#if DEBUG
    private var isSocialReorderUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("-ui-testing-social-reorder")
            || ProcessInfo.processInfo.arguments.contains("-ui-testing-social-reorder-overflow")
    }

    private var uiTestingProbes: some View {
        VStack(spacing: 0) {
            uiTestingProbe(
                String(viewModel.uiTestingFriendOrderSaveCount),
                identifier: "social.reorder.saveCount"
            )
            uiTestingProbe(
                uiTestingPersistedFriendOrder,
                identifier: "social.reorder.persistedOrder"
            )
            uiTestingProbe(
                String(uiTestingPublishedDropTargetCount),
                identifier: "social.reorder.dropTargetCount"
            )
        }
    }

    private var uiTestingPersistedFriendOrder: String {
        let ids: [MemberID] = viewModel.orderedFriends.compactMap { $0.member.id }
        let labels: [String] = ids.map { String($0) }
        return labels.joined(separator: ",")
    }

    private var uiTestingPublishedDropTargetCount: Int {
        var seen = Set<MemberID>()
        for target in friendDropTargets {
            seen.insert(target.memberID)
        }
        return seen.count
    }

    private func uiTestingProbe(_ value: String, identifier: String) -> some View {
        Text(value)
            .font(.system(size: 1))
            .foregroundStyle(Color.clear)
            .frame(width: 1, height: 1)
            .accessibilityIdentifier(identifier)
    }
#endif

    private var emptyFriends: some View {
        VStack(spacing: DPSpacing.compact) {
            Image(systemName: "person.2")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(DPColor.textMuted)
            Text(social("social.empty.friends"))
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textSecondary)
            Button(social("social.action.addFriend")) {
                DPHapticCenter.shared.emit(.routine)
                withoutPresentationAnimation { isSearchPresented = true }
            }
            .font(DPTypography.supporting)
            .foregroundStyle(DPColor.textOnDark)
            .padding(.horizontal, DPSpacing.medium)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(DPColor.accent)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard, style: .continuous))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DPSpacing.small)
        .disabled(isMutationInFlight)
    }

    private var addFriendCard: some View {
        Button {
            DPHapticCenter.shared.emit(.routine)
            withoutPresentationAnimation { isSearchPresented = true }
        } label: {
            HStack(spacing: SocialFriendCardLayout.contentSpacing) {
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(DPColor.textSecondary)
                    .frame(width: SocialFriendCardLayout.avatarSize)
                Text(social("social.action.addFriend"))
                    .font(DPFont.bold(size: 14, relativeTo: .subheadline))
                    .foregroundStyle(DPColor.textSecondary)
                Spacer(minLength: 0)
            }
            .frame(
                maxWidth: .infinity,
                minHeight: SocialFriendCardLayout.rowHeight,
                alignment: .leading
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isMutationInFlight)
    }

    private func perform(
        _ confirmation: SocialConfirmation,
        dismiss: @escaping () -> Void
    ) {
        guard SocialConfirmationActionPolicy.canBegin(
            isPerformingConfirmation: isPerformingConfirmation,
            isPerformingAction: viewModel.isPerformingAction
        ) else { return }
        isPerformingConfirmation = true
        Task {
            await perform(confirmation)
            isPerformingConfirmation = false
            dismiss()
        }
    }

    private func presentConfirmation(_ confirmation: SocialConfirmation) {
        self.confirmation = confirmation
    }

    private func dismissModalWithHaptic(_ dismiss: @escaping () -> Void) {
        modalDismissHapticSent = true
        DPHapticCenter.shared.emit(.routine)
        dismiss()
    }

    private func dismissModalAfterOutcome(_ dismiss: @escaping () -> Void) {
        // The view model already emitted the success event, so skip the routine
        // close tick.
        modalDismissHapticSent = true
        dismiss()
    }

    private func finishModalDismissal(_ update: () -> Void) {
        if !modalDismissHapticSent {
            DPHapticCenter.shared.emit(.routine)
        }
        modalDismissHapticSent = false
        update()
    }

    private func perform(_ confirmation: SocialConfirmation) async {
        switch confirmation {
        case .reject(let request): await viewModel.reject(request)
        case .cancel(let request): await viewModel.cancel(request)
        case .removeFamily(let friend): await viewModel.removeFromFamily(friend)
        case .removeFriend(let friend): await viewModel.removeFriend(friend)
        case .block(let friend): await viewModel.block(friend)
        case .unblock(let member): await viewModel.unblock(member)
        case .sendFamily(let friend): await viewModel.sendFamilyRequest(to: friend)
        }
    }
}

struct SocialPanelHeader: View {
    let title: String
    let count: Int
    let systemImage: String
    let colors: [Color]

    init(
        title: String,
        count: Int,
        systemImage: String,
        colors: [Color]
    ) {
        self.title = title
        self.count = count
        self.systemImage = systemImage
        self.colors = colors
    }

    var body: some View {
        HStack(spacing: DPSpacing.small) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
            Text(title)
                .font(DPFont.bold(size: 16, relativeTo: .body))
            if count > 0 {
                Text(String(count))
                    .font(DPTypography.caption)
                    .padding(.horizontal, DPSpacing.small)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.20))
                    .clipShape(Capsule())
            }
            Spacer()
        }
        .foregroundStyle(DPColor.textOnDark)
        .padding(.horizontal, count > 0 ? 20 : DPSpacing.large)
        .frame(minHeight: DPSize.minimumTouchTarget)
        .background {
            LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
        }
    }
}

private struct RequestAvatar: View {
    let member: MemberPreviewDTO
    let type: FriendRequestType

    var body: some View {
        SocialAvatar(member: member, size: 36)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: type == .family ? "house.fill" : "person.badge.plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(DPColor.textOnDark)
                    .frame(width: 20, height: 20)
                    .background(type == .family ? DPColor.warning : DPColor.accent)
                    .clipShape(Circle())
                    .overlay { Circle().stroke(Color.white, lineWidth: 2) }
                    .offset(x: 3, y: 3)
            }
    }
}

private struct ActionCandidate: Identifiable {
    let friend: DashboardFriendDetailDTO
    var id: MemberID { friend.member.id ?? -1 }
}

struct SocialAvatar: View {
    let member: MemberPreviewDTO
    let size: CGFloat

    var body: some View {
        DPProfileAvatar(
            memberID: member.id,
            hasProfilePhoto: member.hasProfilePhoto,
            profilePhotoVersion: member.profilePhotoVersion,
            size: size
        )
        .overlay { Circle().stroke(DPColor.borderPrimary, lineWidth: 2) }
        .accessibilityHidden(true)
    }
}

enum SocialFriendCardLayout {
    static let panelInset: CGFloat = 14
    static let avatarSize: CGFloat = 44
    static let contentSpacing: CGFloat = 12
    static let managementWidth: CGFloat = 44
    static let rowHeight: CGFloat = 72
}

private struct FriendAccessibleMove {
    let offset: Int
    let destinationIndex: Int
    let key: String
}

private enum SocialFriendDragCoordinateSpace {
    static let name = "social-friend-drag"
}

nonisolated enum SocialConfirmationActionPolicy {
    static func canBegin(
        isPerformingConfirmation: Bool,
        isPerformingAction: Bool
    ) -> Bool {
        !isPerformingConfirmation && !isPerformingAction
    }
}

private func requestTypeLabel(_ type: FriendRequestType) -> String {
    social(type == .family ? "social.request.family" : "social.request.friend")
}

func social(_ key: String) -> String {
    AppLocalization.string(key, table: "Social")
}

func socialFormat(_ key: String, _ arguments: CVarArg...) -> String {
    AppLocalization.format(key, table: "Social", arguments: arguments)
}

/// Adds the shared pressed and disabled dimming that `.plain` lacks.
struct SocialCompactActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
    }
}
