import SwiftUI

struct FriendSearchModalView: View {
    @ObservedObject var viewModel: SocialViewModel
    @State private var keyword = ""
    @FocusState private var focusedField: Field?

    let availableSize: CGSize
    /// The hosting screen confirms and sends the request.
    let onSelectCandidate: (MemberPreviewDTO) -> Void
    let onDismiss: () -> Void

    private enum Field { case keyword }

    var body: some View {
        DPModalPanel(
            maximumPanelHeight: min(availableSize.height, 620),
            scrollTarget: focusedField
        ) {
            modalHeader
        } content: {
            modalBody
        }
        .onDisappear { viewModel.clearSearch() }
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

    private var modalHeader: some View {
        DPModalHeader(Text(social("social.search.title")), onClose: onDismiss)
    }

    private var modalBody: some View {
        VStack(spacing: DPSpacing.medium) {
            searchBar

            if viewModel.isSearching {
                ProgressView(social("social.search.loading"))
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.accent)
                    .frame(maxWidth: .infinity, minHeight: 112)
            } else if viewModel.searchResults.isEmpty {
                VStack(spacing: DPSpacing.compact) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(DPColor.borderSecondary)
                    Text(social("social.search.empty"))
                        .font(DPTypography.supporting)
                        .foregroundStyle(DPColor.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 152)
            } else {
                searchResults
            }
        }
        .padding(DPSpacing.medium)
    }

    private var searchBar: some View {
        HStack(spacing: DPSpacing.small) {
            HStack(spacing: DPSpacing.small) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(DPColor.textMuted)
                TextField(social("social.search.prompt"), text: $keyword)
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($focusedField, equals: .keyword)
                    .onChange(of: keyword.trimmingCharacters(in: .whitespacesAndNewlines)) { _, _ in
                        viewModel.clearSearch()
                    }
                    .onSubmit { search() }
            }
            .padding(.horizontal, DPChrome.inputHorizontalPadding)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(DPColor.backgroundInput)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay {
                RoundedRectangle(cornerRadius: DPRadius.standard)
                    .stroke(DPColor.borderInput, lineWidth: DPChrome.borderWidth)
            }

            Button { search() } label: {
                Group {
                    if viewModel.isSearching {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "magnifyingglass")
                    }
                }
                .frame(width: DPSize.minimumTouchTarget, height: DPSize.minimumTouchTarget)
            }
            .buttonStyle(DPPrimaryButtonStyle())
            .disabled(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isSearching)
        }
        .id(Field.keyword)
    }

    private var searchResults: some View {
        VStack(spacing: DPSpacing.medium) {
            VStack(spacing: DPSpacing.small) {
                ForEach(viewModel.searchResults, id: \.id) { member in
                    HStack(spacing: DPSpacing.compact) {
                        SocialAvatar(member: member, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(member.name)
                                .font(DPFont.bold(size: 16, relativeTo: .body))
                                .foregroundStyle(DPColor.textPrimary)
                                .lineLimit(1)
                            if let team = member.team, !team.isEmpty {
                                Text(team)
                                    .font(DPTypography.supporting)
                                    .foregroundStyle(DPColor.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: DPSpacing.small)
                        Button {
                            DPHapticCenter.shared.emit(.selection)
                            onSelectCandidate(member)
                        } label: {
                            Text(social("social.action.sendRequest"))
                                .font(DPFont.light(size: 14, relativeTo: .subheadline))
                                .foregroundStyle(DPColor.textOnDark)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, DPSpacing.compact)
                                .frame(minHeight: DPSize.minimumTouchTarget)
                                .background(DPColor.success)
                                .clipShape(RoundedRectangle(cornerRadius: DPRadius.large, style: .continuous))
                        }
                        .buttonStyle(SocialCompactActionButtonStyle())
                    }
                    .padding(DPSpacing.medium)
                    .background(DPColor.backgroundSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: DPRadius.large, style: .continuous))
                }
            }

            if viewModel.searchTotalPages > 1 {
                HStack(spacing: DPSpacing.small) {
                    pageButton(systemImage: "chevron.left", disabled: viewModel.searchPage == 0) {
                        showPage(viewModel.searchPage - 1)
                    }
                    Text(
                        socialFormat(
                            "social.search.page",
                            String(viewModel.searchPage + 1),
                            String(viewModel.searchTotalPages)
                        )
                    )
                    .font(DPFont.light(size: 14, relativeTo: .subheadline))
                    .foregroundStyle(DPColor.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    pageButton(
                        systemImage: "chevron.right",
                        disabled: viewModel.searchPage + 1 >= viewModel.searchTotalPages
                    ) {
                        showPage(viewModel.searchPage + 1)
                    }
                }
            }

            Text(
                socialFormat(
                    "social.search.resultsSummary",
                    String(viewModel.searchPage + 1),
                    String(max(viewModel.searchTotalPages, 1)),
                    String(viewModel.searchTotalElements)
                )
            )
            .font(DPTypography.supporting)
            .foregroundStyle(DPColor.textSecondary)
        }
    }

    private func pageButton(
        systemImage: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DPColor.textPrimary)
                .frame(width: 40, height: 40)
                .background(DPColor.backgroundCard)
                .clipShape(RoundedRectangle(cornerRadius: DPRadius.large, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: DPRadius.large, style: .continuous)
                        .stroke(DPColor.borderPrimary, lineWidth: DPChrome.borderWidth)
                }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    /// The keyboard goes away with the search so it does not cover the results.
    private func search() {
        focusedField = nil
        Task { await viewModel.search(keyword: keyword) }
    }

    private func showPage(_ page: Int) {
        Task { await viewModel.showSearchPage(page) }
    }
}

struct SearchCandidate: Identifiable {
    let member: MemberPreviewDTO
    var id: MemberID { member.id ?? -1 }
}
