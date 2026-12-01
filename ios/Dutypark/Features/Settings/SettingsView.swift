import SwiftUI
import UIKit
import UserNotifications

nonisolated enum SettingsDestination: Hashable, Sendable {
    case guide
    case terms
    case privacy
}

nonisolated enum SettingsDeepLink {
    static func destination(from url: URL, allowedHost: String = "dutypark.o-r.kr") -> SettingsDestination? {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == allowedHost.lowercased()
        else { return nil }

        switch url.pathComponents.filter({ $0 != "/" }) {
        case ["guide"]: return SettingsDestination.guide
        case ["terms"]: return SettingsDestination.terms
        case ["privacy"]: return SettingsDestination.privacy
        default: return nil
        }
    }
}

/// App preferences that are not tied to the account identity. The account sections
/// live in `MyInfoView`.
struct SettingsView: View {
    @StateObject private var model = SettingsViewModel()
    @StateObject private var push = APNsRegistrationManager.shared
    @AppStorage(SettingsPreference.themeKey) private var themeCode = SettingsPreference.defaultTheme
    @Environment(\.openURL) private var openURL
    @Binding private var destination: SettingsDestination?

    init(destination: Binding<SettingsDestination?> = .constant(nil)) {
        _destination = destination
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: DPSpacing.medium) {
                appearanceSection
                pushSection
                languageSection
            }
            .padding(.horizontal, DPSpacing.medium)
            .padding(.top, DPSpacing.large)
            .padding(.bottom, DPSpacing.extraLarge)
        }
        .background(DPColor.backgroundSecondary)
        .accessibilityIdentifier("screen.settings")
        .task {
            await model.load(.settings)
#if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-ui-testing-long-form-policy-terms") {
                destination = .terms
            } else if arguments.contains("-ui-testing-long-form-policy-privacy") {
                destination = .privacy
            }
#endif
        }
        .task { await push.resumeRegistration() }
        .navigationDestination(item: $destination) { destination in
            switch destination {
            case .guide:
                PublicGuideView()
            case .terms:
                DeepLinkedPolicyView(type: .terms, model: model)
            case .privacy:
                DeepLinkedPolicyView(type: .privacy, model: model)
            }
        }
    }

    private var appearanceSection: some View {
        SettingsCard(title: "settings.appearance.title", icon: "sun.max") {
            Picker(
                SettingsLocalization.string("settings.theme"),
                selection: themeSelection
            ) {
                ForEach(AppTheme.allCases) { theme in
                    SettingsLocalization.text(theme.titleKey)
                        .tag(theme)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel(SettingsLocalization.string("settings.theme"))
            .accessibilityValue(SettingsLocalization.string(selectedTheme.currentDescriptionKey))

            SettingsLocalization.text(selectedTheme.currentDescriptionKey)
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textMuted)
        }
    }

    private var selectedTheme: AppTheme {
        AppTheme(rawValue: themeCode) ?? .system
    }

    private var themeSelection: Binding<AppTheme> {
        Binding(
            get: { selectedTheme },
            set: {
                guard selectedTheme != $0 else { return }
                themeCode = $0.rawValue
                DPHapticCenter.shared.emit(.selection)
            }
        )
    }

    private var pushSection: some View {
        SettingsCard(title: "settings.push.title", icon: "bell") {
            Button {
                DPHapticCenter.shared.emit(.selection)
                pushBinding.wrappedValue.toggle()
            } label: {
                HStack(spacing: DPSpacing.medium) {
                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        SettingsLocalization.text("settings.push.toggle")
                            .font(DPTypography.bodyMedium)
                            .foregroundStyle(DPColor.textPrimary)
                        SettingsLocalization.text("settings.push.description")
                            .font(DPTypography.supporting)
                            .foregroundStyle(DPColor.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: DPSpacing.small)
                    SettingsSwitch(isOn: push.isToggleOn)
                }
                // Same insets as the language row.
                .frame(minHeight: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(push.authorizationStatus == .denied)
            .accessibilityValue(SettingsLocalization.string(push.isToggleOn ? "settings.accessibility.on" : "settings.accessibility.off"))
            .accessibilityAddTraits(.isButton)
            if push.authorizationStatus == .denied {
                Label(SettingsLocalization.string("settings.push.denied"), systemImage: "info.circle")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.warning)
            } else if push.registrationState == .unsupported {
                Label(SettingsLocalization.string("settings.push.unavailable"), systemImage: "iphone.slash")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.warning)
            } else if push.registrationState == .failed {
                Label(SettingsLocalization.string("settings.push.failed"), systemImage: "exclamationmark.triangle")
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.danger)
            }
        }
    }

    private var languageSection: some View {
        SettingsCard(title: "settings.language.title", icon: "globe") {
            languageRow
        }
    }

    private var pushBinding: Binding<Bool> {
        Binding(
            // Use the persisted preference for tap intent. `isToggleOn` is the
            // effective display state and is off after a registration failure;
            // using it here would make the first tap retry instead of disabling
            // the failed setting.
            get: { push.isUserPreferenceOn },
            set: { enabled in
                if enabled {
                    push.requestPermission()
                } else {
                    push.setEnabled(false)
                    Task { await push.unregister() }
                }
            }
        )
    }

    /// iOS owns the per-app language, so this row mirrors the resolved language and
    /// hands the change off to Settings instead of keeping a second source of truth.
    private var languageRow: some View {
        Button {
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            openURL(url)
        } label: {
            HStack(spacing: DPSpacing.medium) {
                VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                    SettingsLocalization.text("settings.language")
                        .font(DPTypography.bodyMedium)
                        .foregroundStyle(DPColor.textPrimary)
                    SettingsLocalization.text("settings.language.systemHint")
                        .font(DPTypography.supporting)
                        .foregroundStyle(DPColor.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: DPSpacing.small)
                Text(verbatim: AppLanguage.current.nativeName)
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textSecondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DPColor.textMuted)
            }
            .frame(minHeight: DPSize.minimumTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded {
            DPHapticCenter.shared.emit(.routine)
        })
        .accessibilityIdentifier("settings.language")
    }
}

nonisolated struct SettingsDestructiveActionGate: Equatable, Sendable {
    private(set) var isWorking = false

    mutating func start() -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        return true
    }

    mutating func finish() {
        isWorking = false
    }
}

nonisolated enum SettingsSocialUnlinkPolicy {
    static func canUnlink(connectedProviderCount: Int) -> Bool {
        connectedProviderCount >= 2
    }

    static func managementDescription(for provider: OAuthProvider, locale: Locale? = nil) -> String {
        switch provider {
        case .apple:
            SettingsLocalization.string("settings.social.unlinkAppleDescription", locale: locale)
        case .kakao, .naver:
            localOnlyMessage(for: provider, locale: locale)
        }
    }

    static func confirmationMessage(for provider: OAuthProvider, locale: Locale? = nil) -> String {
        if provider == .apple {
            return SettingsLocalization.string(
                "settings.social.unlinkAppleConfirmMessage",
                locale: locale
            )
        }
        return localOnlyMessage(for: provider, locale: locale)
    }

    private static func localOnlyMessage(for provider: OAuthProvider, locale: Locale?) -> String {
        SettingsLocalization.string("settings.social.unlinkConfirmMessage", locale: locale)
            .replacingOccurrences(of: "{provider}", with: providerName(provider, locale: locale))
    }

    static func noticeKey(for error: Error) -> String {
        let status: Int?
        let code: String?
        switch error {
        case APIError.server(let value, let errorCode):
            status = value
            code = errorCode
        case APIError.serverWithDetails(let value, let errorCode, _):
            status = value
            code = errorCode
        default:
            status = nil
            code = nil
        }

        if code == "member.social.unlink.lastAuthenticationMethod" {
            return "settings.social.unlinkLastAuthenticationMethod"
        }
        if status == 403 {
            return "settings.social.unlinkImpersonationForbidden"
        }
        return "settings.social.unlinkFailed"
    }

    private static func providerName(_ provider: OAuthProvider, locale: Locale?) -> String {
        switch provider {
        case .kakao: "Kakao"
        case .naver: "Naver"
        case .apple: SettingsLocalization.string("settings.social.apple", locale: locale)
        }
    }
}

/// Session lists can hold hundreds of rows, so every formatter is created once and reused.
/// Foundation's date formatters are thread-safe while they are not mutated, and none of these
/// are mutated after creation; the display formatters are cached per app locale.
nonisolated enum SettingsSessionFormatter {
    static func sorted(_ sessions: [SettingsRefreshToken]) -> [SettingsRefreshToken] {
        sessions
            .map { (token: $0, lastUsed: date(from: $0.lastUsed) ?? .distantPast) }
            .sorted { lhs, rhs in
                let lhsIsCurrent = lhs.token.isCurrentLogin == true
                let rhsIsCurrent = rhs.token.isCurrentLogin == true
                if lhsIsCurrent != rhsIsCurrent { return lhsIsCurrent }
                if lhs.lastUsed != rhs.lastUsed { return lhs.lastUsed > rhs.lastUsed }
                return lhs.token.id < rhs.token.id
            }
            .map(\.token)
    }

    static func relativeTime(_ value: String?, now: Date = Date()) -> String {
        guard let date = date(from: value) else { return "-" }
        let elapsed = now.timeIntervalSince(date)
        if elapsed >= 0, elapsed < 60 {
            return SettingsLocalization.string("settings.sessions.justNow")
        }

        let formatter = DisplayFormatters.current.relative

        if abs(elapsed) < 3_600 {
            let minutes = signedUnit(elapsed, divisor: 60)
            return formatter.localizedString(from: DateComponents(minute: minutes))
        }
        if abs(elapsed) < 86_400 {
            let hours = signedUnit(elapsed, divisor: 3_600)
            return formatter.localizedString(from: DateComponents(hour: hours))
        }
        if abs(elapsed) < 604_800 {
            let days = signedUnit(elapsed, divisor: 86_400)
            return formatter.localizedString(from: DateComponents(day: days))
        }
        return dateText(value)
    }

    static func dateText(_ value: String?) -> String {
        guard let date = date(from: value) else { return "-" }
        return DPDisplayDateFormat.date(date)
    }

    static func date(from value: String?) -> Date? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        if let date = fractionalISO.date(from: value) { return date }
        if let date = standardISO.date(from: value) { return date }
        for formatter in localFormatters {
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }

    private static func signedUnit(_ elapsed: TimeInterval, divisor: TimeInterval) -> Int {
        let magnitude = max(1, Int(floor(abs(elapsed) / divisor)))
        return elapsed >= 0 ? -magnitude : magnitude
    }

    private nonisolated(unsafe) static let fractionalISO: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private nonisolated(unsafe) static let standardISO: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    /// Server timestamps without a zone are device-local; `autoupdatingCurrent` keeps following
    /// the device time zone like the per-call `.current` formatters did.
    private static let localFormatters: [DateFormatter] = [
        "yyyy-MM-dd'T'HH:mm:ss.SSSSSSSSS",
        "yyyy-MM-dd'T'HH:mm:ss.SSS",
        "yyyy-MM-dd'T'HH:mm:ss",
        "yyyy-MM-dd",
    ].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = format
        return formatter
    }

    private struct DisplayFormatters: @unchecked Sendable {
        let relative: RelativeDateTimeFormatter

        private static let lock = NSLock()
        private nonisolated(unsafe) static var cache: [String: DisplayFormatters] = [:]

        static var current: DisplayFormatters {
            let locale = AppLocalization.locale
            lock.lock()
            defer { lock.unlock() }
            if let cached = cache[locale.identifier] { return cached }

            let relative = RelativeDateTimeFormatter()
            relative.locale = locale
            relative.unitsStyle = .full
            relative.dateTimeStyle = .numeric
            let formatters = DisplayFormatters(relative: relative)
            cache[locale.identifier] = formatters
            return formatters
        }
    }
}

enum SettingsConfirmation: Identifiable {
    case deleteProfilePhoto
    case removeManager(id: MemberID, name: String)
    case switchManagedAccount(id: MemberID, name: String)
    case session(SettingsSessionConfirmation)

    var id: String {
        switch self {
        case .deleteProfilePhoto: "delete-profile-photo"
        case .removeManager(let id, _): "remove-manager-\(id)"
        case .switchManagedAccount(let id, _): "switch-managed-account-\(id)"
        case .session(let confirmation): confirmation.id
        }
    }

    var titleKey: String {
        switch self {
        case .deleteProfilePhoto: "settings.photo.deleteConfirmTitle"
        case .removeManager: "settings.manager.removeTitle"
        case .switchManagedAccount: "settings.managed.switchTitle"
        case .session(let confirmation): confirmation.titleKey
        }
    }

    var confirmTitleKey: String {
        switch self {
        case .deleteProfilePhoto: "settings.photo.deleteConfirmAction"
        case .removeManager: "settings.manager.remove"
        case .switchManagedAccount: "settings.managed.switchAction"
        case .session(.session): "settings.sessions.revokeConfirmAction"
        case .session(.otherSessions): "settings.sessions.revokeOthersConfirmAction"
        }
    }

    var message: String {
        switch self {
        case .deleteProfilePhoto:
            SettingsLocalization.string("settings.photo.deleteConfirm")
        case .removeManager(_, let name):
            SettingsLocalization.string("settings.manager.removeMessage")
                .replacingOccurrences(of: "{name}", with: name)
        case .switchManagedAccount(_, let name):
            SettingsLocalization.string("settings.managed.switchMessage")
                .replacingOccurrences(of: "{name}", with: name)
        case .session(let confirmation):
            confirmation.message
        }
    }

    var isDestructive: Bool {
        switch self {
        case .switchManagedAccount: false
        case .deleteProfilePhoto, .removeManager, .session: true
        }
    }

    var requiresWarning: Bool {
        false
    }
}

enum SettingsSessionConfirmation: Identifiable {
    case session(SettingsRefreshToken)
    case otherSessions(count: Int)

    var id: String {
        switch self {
        case .session(let token): "session-\(token.id)"
        case .otherSessions(let count): "others-\(count)"
        }
    }

    var titleKey: String {
        switch self {
        case .session: "settings.sessions.revokeConfirmTitle"
        case .otherSessions: "settings.sessions.revokeOthersTitle"
        }
    }

    var message: String {
        switch self {
        case .session(let token):
            SettingsLocalization.string("settings.sessions.revokeMessage")
                .replacingOccurrences(of: "{device}", with: token.userAgent?.device ?? "-")
                .replacingOccurrences(
                    of: "{browser}",
                    with: SettingsSessionClientPresentation(token: token).clientValue
                )
                .replacingOccurrences(of: "{ip}", with: SettingsSessionAddressPresentation.display(token.remoteAddr))
        case .otherSessions(let count):
            SettingsLocalization.string("settings.sessions.revokeOthersMessage")
                .replacingOccurrences(of: "{count}", with: "\(count)")
        }
    }
}

/// My info lists the current device plus the most recently used others; the rest are on the full list.
nonisolated enum SettingsSessionListPolicy {
    static let recentOtherLimit = 5

    /// Expects `SettingsSessionFormatter.sorted` order, so the kept sessions are the most recent ones.
    static func preview(_ sessions: [SettingsRefreshToken]) -> [SettingsRefreshToken] {
        var keptOthers = 0
        return sessions.filter { token in
            guard SettingsSessionPolicy.canRevoke(token) else { return true }
            keptOthers += 1
            return keptOthers <= recentOtherLimit
        }
    }

    static func showsViewAll(_ sessions: [SettingsRefreshToken]) -> Bool {
        preview(sessions).count < sessions.count
    }

    static func viewAllTitle(totalCount: Int, locale: Locale? = nil) -> String {
        SettingsLocalization.string("settings.sessions.viewAll", locale: locale)
            .replacingOccurrences(of: "{count}", with: "\(totalCount)")
    }
}

/// The server reports addresses as the servlet saw them, so IPv6 arrives uncompressed
/// (`0:0:0:0:0:0:0:1`) and local development sessions show a loopback address.
nonisolated enum SettingsSessionAddressPresentation {
    static func display(_ value: String?, locale: Locale? = nil) -> String {
        let address = SettingsSessionClientPresentation.nonempty(value)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard address != "-" else { return address }

        var ipv4 = in_addr()
        if inet_pton(AF_INET, address, &ipv4) == 1 {
            let isLoopback = UInt32(bigEndian: ipv4.s_addr) >> 24 == 127
            return isLoopback ? localTitle(locale: locale) : address
        }

        var ipv6 = in6_addr()
        guard inet_pton(AF_INET6, address, &ipv6) == 1 else { return address }
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &ipv6, &buffer, socklen_t(buffer.count)) != nil else { return address }
        let compressed = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        if compressed == "::1" || compressed.hasPrefix("::ffff:127.") {
            return localTitle(locale: locale)
        }
        return compressed
    }

    private static func localTitle(locale: Locale?) -> String {
        SettingsLocalization.string("settings.sessions.ipLocal", locale: locale)
    }
}

/// Native app sessions must not read as a browser named "Dutypark", so they replace the browser row
/// with an app row instead of only swapping its value.
nonisolated struct SettingsSessionClientPresentation: Equatable, Sendable {
    let deviceIcon: String
    let clientLabelKey: String
    let clientIcon: String
    let clientValue: String

    init(token: SettingsRefreshToken) {
        if token.resolvedClientType == .iosApp {
            deviceIcon = "iphone"
            clientLabelKey = "settings.sessions.appLabel"
            clientIcon = "apps.iphone"
            clientValue = SettingsLocalization.string("settings.sessions.client.iosApp")
        } else {
            let device = token.userAgent?.device.lowercased() ?? ""
            let desktopTerms = ["other", "desktop", "mac", "windows", "linux"]
            deviceIcon = desktopTerms.contains(where: device.contains) ? "desktopcomputer" : "iphone"
            clientLabelKey = "settings.sessions.browserLabel"
            clientIcon = "globe"
            clientValue = Self.nonempty(token.userAgent?.browser)
        }
    }

    static func nonempty(_ value: String?) -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "-"
        }
        return value
    }
}

struct SettingsCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DPSpacing.medium) {
            Label(SettingsLocalization.string(title), systemImage: icon)
                .font(DPTypography.heading)
                .foregroundStyle(DPColor.textPrimary)
                .symbolRenderingMode(.monochrome)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dpCard(padding: DPSpacing.large)
    }
}

struct SettingsSwitch: View {
    let isOn: Bool

    var body: some View {
        // Drawn at the system switch's size so it matches the accent-tinted `Toggle`s
        // used elsewhere in Settings and My info.
        Capsule()
            .fill(isOn ? DPColor.accent : DPColor.borderSecondary)
            .frame(width: 51, height: 31)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(DPColor.textOnDark)
                    .frame(width: 27, height: 27)
                    .padding(2)
                    .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
            }
            .animation(.easeOut(duration: 0.2), value: isOn)
            .accessibilityHidden(true)
    }
}

struct AccentSoftButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DPTypography.supporting)
            .foregroundStyle(DPColor.accent)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, DPSpacing.compact)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(configuration.isPressed ? DPColor.accentSoftHover : DPColor.accentSoft)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
    }
}

struct DangerSoftButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(DPTypography.supporting)
            .foregroundStyle(DPColor.danger)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, DPSpacing.compact)
            .frame(minHeight: DPSize.minimumTouchTarget)
            .background(configuration.isPressed ? DPColor.dangerSoftHover : DPColor.dangerSoft)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .opacity(isEnabled ? 1 : DPChrome.disabledOpacity)
    }
}

struct SettingsModalHeader: View {
    let titleKey: String
    var closeDisabled = false
    let close: () -> Void

    var body: some View {
        DPModalHeader(
            SettingsLocalization.text(titleKey),
            isCloseDisabled: closeDisabled,
            onClose: close
        )
    }
}

/// Footer row for `DPModalPanel`. The panel draws the separating divider and
/// `DPModalOverlay` paints the modal background behind it.
struct SettingsModalActions<Content: View>: View {
    let errorMessage: String?
    @ViewBuilder let content: Content
    init(errorMessage: String? = nil, @ViewBuilder content: () -> Content) {
        self.errorMessage = errorMessage
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DPSpacing.small) {
            if let errorMessage {
                DPInlineErrorMessage(errorMessage)
            }
            HStack(spacing: DPSpacing.small) { content }
        }
        .padding(DPSpacing.compact)
    }
}

struct VisibilitySettingsModal: View {
    @ObservedObject var model: SettingsViewModel
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    private let options: [Visibility] = [.publicAccess, .friends, .family, .privateAccess]

    var body: some View {
        DPModalPanel(maximumPanelHeight: maximumHeight) {
            SettingsModalHeader(
                titleKey: "settings.visibility.modalTitle",
                closeDisabled: model.isWorking,
                close: dismiss
            )
        } content: {
            bodyContent
        }
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: DPSpacing.compact) {
            SettingsLocalization.text("settings.visibility.modalDescription")
                .font(DPTypography.body)
                .foregroundStyle(DPColor.textSecondary)
            SettingsLocalization.text("settings.visibility.modalHint")
                .font(DPTypography.supporting)
                .foregroundStyle(DPColor.textMuted)
            ForEach(options, id: \.rawValue) { option in
                visibilityOption(option)
            }
        }
        .padding(DPSpacing.large)
    }

    private func visibilityOption(_ option: Visibility) -> some View {
        let selected = model.member?.calendarVisibility == option
        let audience = option == .friends ? model.friends : option == .family ? model.friends.filter(\.isFamily) : []
        // Friends load independently; an empty audience warning would be misleading until they arrive.
        let showsAudience = (option == .friends || option == .family)
            && !(model.loadingSections.contains(.friends) && !model.loadedSections.contains(.friends))
        return Button {
            if model.member?.calendarVisibility != option {
                DPHapticCenter.shared.emit(.selection)
            }
            Task {
                await model.updateVisibility(option)
                if model.member?.calendarVisibility == option { dismiss() }
            }
        } label: {
            VStack(alignment: .leading, spacing: DPSpacing.small) {
                HStack(spacing: DPSpacing.compact) {
                    Circle().fill(optionColor(option)).frame(width: 12, height: 12)
                    SettingsLocalization.text(optionLabel(option))
                        .font(DPTypography.bodyMedium)
                        .foregroundStyle(DPColor.textPrimary)
                    Spacer()
                    if selected { Image(systemName: "checkmark").foregroundStyle(DPColor.accent) }
                }
                SettingsLocalization.text(optionDescription(option))
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.textSecondary)
                    .padding(.leading, DPSpacing.large)
                if showsAudience {
                    Text(audience.isEmpty
                         ? SettingsLocalization.string(option == .friends ? "settings.visibility.emptyFriends" : "settings.visibility.emptyFamily")
                         : audience.prefix(3).map(\.name).joined(separator: ", ") + (audience.count > 3 ? " +\(audience.count - 3)" : ""))
                        .font(DPTypography.caption)
                        .foregroundStyle(audience.isEmpty ? DPColor.warning : DPColor.textMuted)
                        .padding(.leading, DPSpacing.large)
                        .lineLimit(1)
                }
            }
            .padding(DPSpacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? DPColor.accentSoft : DPColor.backgroundSecondary)
            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))
            .overlay(RoundedRectangle(cornerRadius: DPRadius.standard).stroke(selected ? DPColor.accent : DPColor.borderPrimary, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .disabled(model.isWorking)
    }
}

private struct PolicyView: View {
    let titleKey: String
    let policy: PolicyDTO?

    var body: some View {
        ScrollView {
            if let policy {
                VStack(alignment: .leading, spacing: 16) {
                    DPLongFormDocument(content: policy.content)
                    Divider()
                    Text(verbatim: SettingsLocalization.format("settings.policy.meta", policy.version, policy.effectiveDate.rawValue))
                        .font(DPTypography.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, DPLongFormDocumentLayout.horizontalPadding)
                .padding(.vertical, DPLongFormDocumentLayout.verticalPadding)
            } else {
                ContentUnavailableView {
                    Label {
                        Text(SettingsLocalization.string("settings.policy.unavailable"))
                            .font(DPTypography.heading)
                    } icon: {
                        Image(systemName: "doc.text")
                    }
                }
            }
        }
        .navigationTitle(SettingsLocalization.string(titleKey))
        .navigationBarTitleDisplayMode(.inline)
    }
}

nonisolated enum AIScheduleConsentSettingsActivationDecision: Equatable, Sendable {
    case showAgreement
    case grant(policyVersion: String)
    case unavailable
}

nonisolated enum AIScheduleConsentSettingsActivationPolicy {
    static func decision(
        response: AIScheduleParsingConsentResponse?
    ) -> AIScheduleConsentSettingsActivationDecision {
        guard let response else { return .unavailable }

        let currentVersion = response.currentPolicyVersion
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let policyVersion = response.policy.version
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard response.policy.policyType == .aiScheduleParsing,
              !currentVersion.isEmpty,
              currentVersion == response.currentPolicyVersion,
              currentVersion == policyVersion,
              policyVersion == response.policy.version,
              !response.policy.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return .unavailable }

        return response.previouslyConsentedToCurrentPolicy
            ? .grant(policyVersion: currentVersion)
            : .showAgreement
    }
}

nonisolated enum AIScheduleConsentActivationPolicy {
    static func canSubmit(
        hasConfirmedTerms: Bool,
        hasPolicy: Bool,
        policyVersion: String?,
        isUpdating: Bool
    ) -> Bool {
        hasConfirmedTerms
            && hasPolicy
            && policyVersion?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && !isUpdating
    }
}

struct AIScheduleConsentActivationModal: View {
    @ObservedObject var store: AIScheduleParsingConsentStore
    let memberID: Int64
    let maximumHeight: CGFloat
    let dismiss: () -> Void
    @State private var hasConfirmedTerms = false

    var body: some View {
        DPModalPanel(maximumPanelHeight: maximumHeight) {
            SettingsModalHeader(
                titleKey: "settings.aiConsent.confirmTitle",
                closeDisabled: store.isUpdating,
                close: dismiss
            )
        } content: {
            VStack(alignment: .leading, spacing: DPSpacing.medium) {
                SettingsLocalization.text("settings.aiConsent.dataFlow")
                    .font(DPTypography.body)
                    .foregroundStyle(DPColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(DPSpacing.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DPColor.accentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))

                if let policy = store.response?.policy {
                    DPLongFormDocument(content: policy.content)

                    Divider()

                    VStack(alignment: .leading, spacing: DPSpacing.extraSmall) {
                        Text(verbatim: "\(SettingsLocalization.string("settings.aiConsent.policyVersion")) \(policy.version)")
                        Text(verbatim: "\(SettingsLocalization.string("settings.aiConsent.effectiveDate")) \(policy.effectiveDate.rawValue)")
                    }
                    .font(DPTypography.caption)
                    .foregroundStyle(DPColor.textMuted)
                } else {
                    Label(
                        SettingsLocalization.string("settings.aiConsent.loadFailed"),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(DPTypography.supporting)
                    .foregroundStyle(DPColor.danger)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Toggle(isOn: $hasConfirmedTerms) {
                    SettingsLocalization.text("settings.aiConsent.confirmAcknowledgement")
                        .font(DPTypography.bodyMedium)
                        .foregroundStyle(DPColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .tint(DPColor.accent)
                .frame(minHeight: DPSize.minimumTouchTarget)
                .disabled(store.isUpdating || store.response?.policy == nil)
                .onChange(of: hasConfirmedTerms) { _, _ in
                    guard !store.isUpdating, store.response?.policy != nil else { return }
                    DPHapticCenter.shared.emit(.selection)
                }
                .accessibilityLabel(SettingsLocalization.string("settings.aiConsent.confirmAcknowledgement"))
                .accessibilityValue(SettingsLocalization.string(
                    hasConfirmedTerms ? "settings.accessibility.on" : "settings.accessibility.off"
                ))
                .accessibilityHint(SettingsLocalization.string("settings.aiConsent.confirmAcknowledgementHint"))
                .accessibilityIdentifier("settings.aiConsent.confirmAcknowledgement")
            }
            .padding(DPSpacing.large)
        } footer: {
            SettingsModalActions(errorMessage: store.errorKey.map { SettingsLocalization.string($0) }) {
                Button(action: dismiss) {
                    SettingsLocalization.text("settings.action.cancel")
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPOutlineButtonStyle())
                .disabled(store.isUpdating)

                Button(action: enable) {
                    Group {
                        if store.isUpdating {
                            ProgressView()
                                .accessibilityLabel(SettingsLocalization.string("settings.aiConsent.updating"))
                        } else {
                            SettingsLocalization.text("settings.aiConsent.confirmEnable")
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(DPPrimaryButtonStyle())
                .disabled(!canSubmit)
                .accessibilityHint(SettingsLocalization.string("settings.aiConsent.confirmEnableHint"))
                .accessibilityIdentifier("settings.aiConsent.confirmEnable")
            }
        }
    }

    private var canSubmit: Bool {
        AIScheduleConsentActivationPolicy.canSubmit(
            hasConfirmedTerms: hasConfirmedTerms,
            hasPolicy: store.response?.policy != nil,
            policyVersion: store.response?.currentPolicyVersion,
            isUpdating: store.isUpdating
        )
    }

    private func enable() {
        guard canSubmit,
              let policyVersion = store.response?.currentPolicyVersion
        else { return }

        Task {
            if await store.grant(for: memberID, policyVersion: policyVersion) {
                dismiss()
            }
        }
    }
}

struct AIScheduleConsentPolicyView: View {
    @ObservedObject var store: AIScheduleParsingConsentStore
    let memberID: Int64?

    var body: some View {
        Group {
            if let policy = displayedPolicy {
                ScrollView {
                    VStack(alignment: .leading, spacing: DPSpacing.medium) {
                        SettingsLocalization.text("settings.aiConsent.dataFlow")
                            .font(DPTypography.body)
                            .foregroundStyle(DPColor.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(DPSpacing.medium)
                            .background(DPColor.accentSoft)
                            .clipShape(RoundedRectangle(cornerRadius: DPRadius.standard))

                        DPLongFormDocument(content: policy.content)

                        Divider()
                        Text(verbatim: SettingsLocalization.format("settings.policy.meta", policy.version, policy.effectiveDate.rawValue))
                            .font(DPTypography.caption)
                            .foregroundStyle(DPColor.textMuted)
                    }
                    .padding(.horizontal, DPLongFormDocumentLayout.horizontalPadding)
                    .padding(.vertical, DPLongFormDocumentLayout.verticalPadding)
                }
            } else if store.isLoading {
                ProgressView(SettingsLocalization.string("settings.loading"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                DPErrorState(
                    title: SettingsLocalization.string("settings.aiConsent.loadFailed"),
                    retryTitle: memberID == nil
                        ? nil
                        : SettingsLocalization.string("settings.action.retry"),
                    retryAction: memberID.map { memberID in
                        { Task { await store.load(for: memberID, force: true) } }
                    }
                )
            }
        }
        .navigationTitle(SettingsLocalization.string("settings.aiConsent.policy"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var displayedPolicy: PolicyDTO? {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-long-form-policies") {
            return SettingsLongFormPolicyFixture.ai
        }
#endif
        return store.response?.policy
    }
}

struct DeepLinkedPolicyView: View {
    let type: PolicyType
    @ObservedObject var model: SettingsViewModel

    var body: some View {
        if model.loadedSections.contains(.policies) {
            PolicyView(titleKey: titleKey, policy: policy)
        } else if model.policyLoadFailed {
            DPErrorState(
                title: SettingsLocalization.string("settings.policy.loadError"),
                retryTitle: SettingsLocalization.string("settings.action.retry"),
                retryAction: { Task { await model.reloadPolicies() } }
            )
            .navigationTitle(SettingsLocalization.string(titleKey))
        } else {
            ProgressView(SettingsLocalization.string("settings.loading"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(SettingsLocalization.string(titleKey))
        }
    }

    private var titleKey: String {
        type == .terms ? "settings.policy.terms" : "settings.policy.privacy"
    }

    private var policy: PolicyDTO? {
        type == .terms ? model.policies?.terms : model.policies?.privacy
    }
}

private func optionLabel(_ option: Visibility) -> String {
    switch option {
    case .publicAccess: "settings.visibility.public"
    case .friends: "settings.visibility.friends"
    case .family: "settings.visibility.family"
    case .privateAccess: "settings.visibility.private"
    case .unknown: "settings.visibility.friends"
    }
}

private func optionDescription(_ option: Visibility) -> String {
    switch option {
    case .publicAccess: "settings.visibility.public.description"
    case .friends: "settings.visibility.friends.description"
    case .family: "settings.visibility.family.description"
    case .privateAccess: "settings.visibility.private.description"
    case .unknown: "settings.visibility.friends.description"
    }
}

private func optionColor(_ option: Visibility) -> Color {
    switch option {
    case .publicAccess: DPColor.success
    case .friends: DPColor.accent
    case .family: DPColor.warning
    case .privateAccess: DPColor.danger
    case .unknown: DPColor.accent
    }
}
