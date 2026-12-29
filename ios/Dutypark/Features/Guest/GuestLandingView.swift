import SwiftUI

nonisolated enum GuestFeature: String, CaseIterable, Identifiable {
    case calendar, team, social, todo, dday, home

    var id: String { rawValue }
    var stop: Int { Self.allCases.firstIndex(of: self)! + 1 }

    var icon: String {
        switch self {
        case .calendar: "calendar"
        case .team: "person.2"
        case .social: "person.crop.square"
        case .todo: "checklist"
        case .dday: "flag"
        case .home: "house"
        }
    }

    var hue: Double {
        switch self {
        case .calendar: 212
        case .team: 167
        case .social: 256
        case .todo: 190
        case .dday: 348
        case .home: 227
        }
    }

    @MainActor var label: String { GuestLocalization.text("guest.feature.\(rawValue).label") }
}

// The web reel travels 4.4 viewports over six features and holds the last one for 0.4 steps.
nonisolated struct GuestTour {
    static let travel: CGFloat = 4.4
    static let duration = CGFloat(GuestFeature.allCases.count) + 0.4
    let position: CGFloat

    var isIntro: Bool { position < 0.5 }
    var active: GuestFeature {
        let index = Int(min(Self.duration, max(1, position)).rounded()) - 1
        return GuestFeature.allCases[index]
    }
    var closeUp: CGFloat {
        let phase = min(1, max(0, (position - 0.1) / 0.8))
        return phase * phase * (3 - 2 * phase)
    }

    func slot(_ feature: GuestFeature) -> Int {
        let count = GuestFeature.allCases.count
        let half = count / 2
        return (feature.stop - active.stop + half + count) % count - half
    }

    static func linear(size: CGSize, reduceMotion: Bool, voiceOver: Bool, type: DynamicTypeSize) -> Bool {
        reduceMotion || voiceOver || type > .large || size.width < 360 || size.height <= 600
    }

    static func feedback(from current: Int, to target: Int) -> DPHapticKind? {
        guard current != target else { return nil }
        return target == 0 ? .routine : .selection
    }
}

struct GuestLandingView: View {
    @AppStorage(SettingsPreference.themeKey) private var themeCode = SettingsPreference.defaultTheme
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var type
    @State private var enlarged: GuestFeature?
    @State private var currentStop = 0
    @AccessibilityFocusState private var focusedStop: Int?

    private var dark: Bool { scheme == .dark }
    private var paper: Color { dark ? DPColor.backgroundSecondary : Color(red: 0.965, green: 0.98, blue: 0.988) }
    private var ink: Color { dark ? DPColor.textPrimary : Color(red: 0.063, green: 0.106, blue: 0.18) }
    private var muted: Color { dark ? DPColor.textSecondary : Color(red: 0.212, green: 0.286, blue: 0.4) }
    private var accent: Color { dark ? Color(red: 0.376, green: 0.647, blue: 0.98) : Color(red: 0.031, green: 0.365, blue: 0.8) }
    private var glass: Color { dark ? DPColor.backgroundPrimary : .white.opacity(0.7) }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let height = size.height + geometry.safeAreaInsets.top + geometry.safeAreaInsets.bottom
            let linear = GuestTour.linear(size: size, reduceMotion: reduceMotion, voiceOver: voiceOver, type: type)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if linear {
                            articles(size: size, proxy: proxy)
                        } else {
                            reel(size: size, height: height, proxy: proxy)
                        }
                        finish(size: size, height: height)
                            .onGeometryChange(for: Bool.self) { frame in
                                frame.frame(in: .named("guest-tour")).minY <= 80
                            } action: { visible in
                                if linear && visible { currentStop = GuestFeature.allCases.count + 1 }
                            }
                            .id(GuestFeature.allCases.count + 1)
                    }
                }
                .scrollIndicators(.hidden)
                .coordinateSpace(name: "guest-tour")
                .overlay(alignment: .top) { header(width: size.width, proxy: proxy) }
                .onChange(of: size) {
                    proxy.scrollTo(enlarged?.stop ?? currentStop, anchor: .top)
                }
            }
        }
        .foregroundStyle(ink)
        .buttonStyle(.plain)
        .background(paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityIdentifier("screen.guest")
        .fullScreenCover(item: $enlarged) { feature in
            viewer(feature)
        }
    }

    private func jump(_ stop: Int, using proxy: ScrollViewProxy) {
        if let feedback = GuestTour.feedback(from: currentStop, to: stop) {
            DPHapticCenter.shared.emit(feedback)
        }
        withAnimation(reduceMotion || voiceOver ? nil : .easeInOut(duration: 0.45)) {
            proxy.scrollTo(stop, anchor: .top)
        }
        if voiceOver { focusedStop = stop }
    }

    private func header(width: CGFloat, proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 2) {
            Button { jump(0, using: proxy) } label: {
                HStack(spacing: 9) {
                    Image("DutyparkLogo")
                        .resizable()
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
                    Text("guest.brand", tableName: "Guest")
                        .font(DPFont.bold(size: 21, relativeTo: .headline))
                        .tracking(-0.8)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                .frame(minHeight: 44)
            }
            .accessibilityLabel(GuestLocalization.text("guest.hero.top"))
            Spacer(minLength: 0)
            Button {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                openURL(url)
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: AppLanguage.current.rawValue.uppercased())
                        .font(DPFont.bold(size: 11, relativeTo: .caption))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(SettingsLocalization.string("settings.language"))
            .accessibilityValue(AppLanguage.current.nativeName)
            .accessibilityHint(SettingsLocalization.string("settings.language.systemHint"))
            Menu {
                Picker(SettingsLocalization.string("settings.theme"), selection: $themeCode) {
                    ForEach(AppTheme.allCases) { theme in
                        SettingsLocalization.text(theme.titleKey).tag(theme.rawValue)
                    }
                }
            } label: {
                Image(systemName: dark ? "sun.max" : "moon")
                    .font(.system(size: 17))
                    .foregroundStyle(dark ? Color.orange : ink)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(SettingsLocalization.string("settings.theme"))
            .accessibilityValue(SettingsLocalization.string((AppTheme(rawValue: themeCode) ?? .system).titleKey))
            .onChange(of: themeCode) { DPHapticCenter.shared.emit(.selection) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, max(16, width * 0.035))
        .frame(height: width > 940 ? 72 : 60)
        .background(LinearGradient(colors: [paper, paper, paper.opacity(0)], startPoint: .top, endPoint: .bottom))
    }

    private func reel(size: CGSize, height: CGFloat, proxy: ScrollViewProxy) -> some View {
        let travel = GuestTour.travel * size.height
        let step = max(1, travel / GuestTour.duration)
        return VStack(spacing: 0) {
            // Scroll targets stay in the document while the preview follows the viewport.
            ForEach(0...GuestFeature.allCases.count, id: \.self) { stop in
                Color.clear.frame(height: step).id(stop)
            }
        }
        .frame(height: size.height + travel, alignment: .top)
        .overlay {
            GeometryReader { frame in
                let distance = max(0, -frame.frame(in: .named("guest-tour")).minY)
                let offset = min(travel, distance)
                let tour = GuestTour(position: offset / step)
                let stop = distance > travel + size.height / 2 ? GuestFeature.allCases.count + 1
                    : (tour.isIntro ? 0 : tour.active.stop)
                stage(tour, size: size, height: height, proxy: proxy)
                    .frame(width: size.width, height: size.height)
                    .offset(y: offset)
                    .onChange(of: stop) { _, value in currentStop = value }
            }
        }
    }

    private func stage(_ tour: GuestTour, size: CGSize, height: CGFloat, proxy: ScrollViewProxy) -> some View {
        let wide = size.width > 760 && size.width > 0.8 * height
        let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return VStack(spacing: 0) {
            layout {
                copy(tour.isIntro ? nil : tour.active, size: size, height: height, wide: wide, proxy: proxy)
                    .frame(width: wide ? size.width * 0.42 : size.width)
                    .id(tour.isIntro ? nil : tour.active)
                    .transition(.opacity.combined(with: .offset(y: 16)))
                GeometryReader { bounds in
                    let width = min(size.width * (wide ? 0.26 : 0.53), bounds.size.height * 0.44, 420)
                    previews(tour, width: width, wide: wide, proxy: proxy)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .animation(.easeOut(duration: 0.38), value: tour.isIntro ? 0 : tour.active.stop)
            navigation(active: tour.active, width: size.width, proxy: proxy)
        }
        .padding(.top, wide ? 78 : min(128, max(78, height * 0.12)))
        .padding(.bottom, max(0, 16 - (height - size.height)))
        .background {
            if !dark {
                EllipticalGradient(
                    colors: [Color(hue: tour.active.hue / 360, saturation: 0.66, brightness: 0.98).opacity(0.25), .clear],
                    center: .center,
                    endRadiusFraction: 0.5
                )
                .scaleEffect(x: wide ? 0.96 : 1.7, y: wide ? 0.88 : 0.66)
                .offset(x: wide ? size.width * 0.26 : 0, y: size.height * (wide ? 0.02 : 0.15))
                .animation(.easeInOut(duration: 0.4), value: tour.active)
            }
        }
        .clipped()
    }

    private func navigation(active: GuestFeature, width: CGFloat, proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 2) {
            ForEach(GuestFeature.allCases) { feature in
                let selected = feature == active
                let showLabel = width > 1000 || (selected && width > 440)
                Button { jump(feature.stop, using: proxy) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: feature.icon).font(.system(size: 16))
                        if showLabel {
                            Text(verbatim: feature.label)
                                .font(DPFont.bold(size: 14, relativeTo: .subheadline))
                        }
                    }
                    .padding(.horizontal, showLabel ? 14 : 0)
                    .frame(minWidth: 44, minHeight: 44)
                    .foregroundStyle(selected ? (dark ? accent : paper) : muted)
                    .background(selected ? (dark ? DPColor.accentSoft : ink) : Color.clear, in: Capsule())
                }
                .accessibilityLabel(feature.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(6)
        .background(glass, in: Capsule())
        .overlay(Capsule().strokeBorder(dark ? DPColor.borderPrimary : .white.opacity(0.32)))
        .animation(.easeInOut(duration: 0.25), value: active)
    }

    private func copy(
        _ feature: GuestFeature?, size: CGSize, height: CGFloat, wide: Bool = false, proxy: ScrollViewProxy
    ) -> some View {
        let english = AppLanguage.current == .english
        let titleSize = wide
            ? min(size.width * (english ? 0.044 : 0.052), height * 0.09, 90)
            : min(size.width * (english ? 0.1025 : 0.115), height * (english ? 0.06 : 0.0625))
        let bodySize = min(16.8, max(14, size.width * 0.036))
        let alignment: HorizontalAlignment = wide ? .leading : .center
        return VStack(alignment: alignment, spacing: 0) {
            if let feature {
                HStack(spacing: 11) {
                    Text(verbatim: String(format: "%02d", feature.stop))
                    Rectangle().frame(width: 37, height: 1)
                    Text(verbatim: feature.label)
                }
                .font(DPFont.bold(size: 13.6, relativeTo: .subheadline))
                .foregroundStyle(accent)
                .padding(.vertical, 12)
            }
            VStack(alignment: alignment, spacing: 0) {
                if let feature {
                    Text(verbatim: GuestLocalization.text("guest.feature.\(feature.rawValue).title"))
                } else {
                    Text("guest.hero.title", tableName: "Guest")
                    Text("guest.hero.accent", tableName: "Guest")
                        .foregroundStyle(LinearGradient(
                            colors: [accent, dark ? Color(red: 0.62, green: 0.79, blue: 0.99)
                                : Color(red: 0.027, green: 0.522, blue: 0.588)],
                            startPoint: .leading, endPoint: .trailing
                        ))
                }
            }
            .font(DPFont.bold(size: titleSize, relativeTo: .largeTitle))
            .tracking(-0.036 * titleSize)
            .minimumScaleFactor(0.85)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($focusedStop, equals: feature?.stop ?? 0)

            Text(verbatim: GuestLocalization.text(
                feature.map { "guest.feature.\($0.rawValue).description" } ?? "guest.hero.description"
            ))
            .font(DPFont.light(size: bodySize, relativeTo: .body))
            .foregroundStyle(muted)
            .lineSpacing(bodySize * 0.29)
            .frame(maxWidth: 22 * bodySize, alignment: wide ? .leading : .center)
            .padding(.top, 14)

            if feature == nil {
                let actions = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: size.width < 389 ? 12 : 17))
                actions {
                    loginLink(final: false)
                    Button { jump(GuestFeature.calendar.stop, using: proxy) } label: {
                        HStack(spacing: 8) {
                            Text("guest.hero.tour", tableName: "Guest")
                            Image(systemName: "arrow.down")
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                }
                .font(DPFont.bold(size: size.width < 389 ? 13.6 : 14.4, relativeTo: .subheadline))
                .padding(.top, 18)
            }
        }
        .multilineTextAlignment(wide ? .leading : .center)
        .padding(.horizontal, wide ? 32 : 16)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func previews(_ tour: GuestTour, width: CGFloat, wide: Bool, proxy: ScrollViewProxy) -> some View {
        ZStack {
            ForEach(GuestFeature.allCases) { feature in
                let slot = tour.slot(feature)
                let center = slot == 0
                let close = tour.closeUp
                let distance = CGFloat(max(-1, min(slot, 1)))
                let scale = center ? 0.79 + 0.21 * close : (wide ? 0.69 : 0.57) - 0.12 * close
                let reach = wide ? 0.60 : 0.47 + close * 0.08
                preview(feature, width: width, center: center, proxy: proxy)
                    .scaleEffect(scale)
                    .rotationEffect(.degrees(center ? -5 + 5 * close : distance * (12 - close * 10)))
                    .rotation3DEffect(
                        .degrees(center ? -13 + 13 * close : distance * (22 + close * 16)),
                        axis: (x: 0, y: 1, z: 0), perspective: 0.18
                    )
                    .offset(x: distance * width * reach, y: center ? 0 : width * 0.126 * (1 - close))
                    .opacity(center ? 1 : abs(slot) == 1 ? 1 - close * 0.62 : 0)
                    .allowsHitTesting(abs(slot) <= 1)
                    .accessibilityHidden(abs(slot) > 1)
                    .zIndex(center ? 2 : abs(slot) == 1 ? 1 : 0)
            }
        }
        .animation(.timingCurve(0.2, 0.8, 0.24, 1, duration: 0.66), value: tour.active)
    }

    private func preview(
        _ feature: GuestFeature, width: CGFloat, center: Bool, proxy: ScrollViewProxy
    ) -> some View {
        Button {
            if center {
                enlarged = feature
                DPHapticCenter.shared.emit(.routine)
            } else {
                jump(feature.stop, using: proxy)
            }
        } label: {
            GuestPhone(feature: feature, width: width)
                .overlay(alignment: .bottomTrailing) {
                    if center {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 44, height: 44)
                            .background(glass, in: Circle())
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                            .offset(x: width * 0.08, y: -width * 0.19)
                    }
                }
        }
        .accessibilityLabel(GuestLocalization.format(
            center ? "guest.hero.zoom" : "guest.hero.featureAriaLabel", feature.label
        ))
    }

    private func articles(size: CGSize, proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            copy(nil, size: size, height: max(size.height, 550), proxy: proxy)
                .padding(.top, 78)
                .onGeometryChange(for: Bool.self) { frame in
                    frame.frame(in: .named("guest-tour")).maxY > 80
                } action: { visible in
                    if visible { currentStop = 0 }
                }
                .id(0)
            ForEach(GuestFeature.allCases) { feature in
                VStack(spacing: 20) {
                    copy(feature, size: size, height: max(size.height, 550), proxy: proxy)
                    preview(feature, width: min(300, size.width * 0.68), center: true, proxy: proxy)
                }
                .padding(.top, 74)
                .onGeometryChange(for: Bool.self) { frame in
                    let bounds = frame.frame(in: .named("guest-tour"))
                    return bounds.minY <= 80 && bounds.maxY > 80
                } action: { visible in
                    if visible { currentStop = feature.stop }
                }
                .id(feature.stop)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func loginLink(final: Bool) -> some View {
        NavigationLink(value: GuestRoute.login) {
            HStack(spacing: 8) {
                Text(verbatim: GuestLocalization.text(final ? "guest.login" : "guest.start"))
                Image(systemName: "arrow.up.right")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: final ? .infinity : nil, minHeight: final ? 56 : 44)
            .foregroundStyle(paper)
            .background(ink, in: Capsule())
            .shadow(color: ink.opacity(0.14), radius: 9, y: 8)
        }
        .simultaneousGesture(TapGesture().onEnded { DPHapticCenter.shared.emit(.routine) })
        .accessibilityIdentifier(final ? "guest.login.cta" : "guest.login")
    }

    private func finish(size: CGSize, height: CGFloat) -> some View {
        let wide = size.width >= 640 && !type.isAccessibilitySize
        let layout = wide ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
        let fanHeight = height * (height <= 680 ? 0.3 : 0.39)
        return VStack(spacing: 0) {
            Spacer(minLength: 78)
            Text("guest.cta.title", tableName: "Guest")
                .font(DPFont.bold(size: max(28, min(68, size.width * 0.10, height * 0.06)), relativeTo: .largeTitle))
                .tracking(-1)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 16)
            Text("guest.cta.description", tableName: "Guest")
                .font(DPFont.light(size: 15.2, relativeTo: .body))
                .foregroundStyle(muted)
                .lineSpacing(6)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 26)
            layout {
                loginLink(final: true)
                NavigationLink(value: GuestRoute.guide) {
                    Label(GuestLocalization.text("guest.guide.short"), systemImage: "book")
                        .padding(8)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(glass, in: Capsule())
                        .overlay(Capsule().strokeBorder(ink.opacity(0.28)))
                }
                .simultaneousGesture(TapGesture().onEnded { DPHapticCenter.shared.emit(.routine) })
                .accessibilityIdentifier("guest.guide")
            }
            .font(DPFont.bold(size: 16, relativeTo: .headline))
            .frame(maxWidth: wide ? 464 : 272)
            .padding(.horizontal, 16)

            // App Review 1.2 requires a contact route before sign-in.
            NavigationLink(value: GuestRoute.support) {
                Label(SupportLocalization.text("support.guest.entry"), systemImage: "questionmark.circle")
                    .font(DPFont.light(size: 14, relativeTo: .subheadline))
                    .foregroundStyle(muted)
                    .frame(minHeight: 44)
            }
            .simultaneousGesture(TapGesture().onEnded { DPHapticCenter.shared.emit(.routine) })
            .accessibilityIdentifier("guest.support")
            GeometryReader { frame in
                let top = frame.frame(in: .named("guest-tour")).minY
                let passage = (size.height - top + fanHeight * 0.5) / max(1, size.height)
                fan(width: min(size.width * 0.54, height * 0.36, 420),
                    open: reduceMotion ? 1 : min(1, max(0, passage * 2)))
                    .frame(maxWidth: .infinity)
            }
            .frame(height: fanHeight)
        }
        .multilineTextAlignment(.center)
        .frame(minHeight: size.height)
        .background {
            if !dark {
                EllipticalGradient(colors: [.cyan.opacity(0.26), .clear], center: .bottomLeading)
                EllipticalGradient(colors: [.blue.opacity(0.55), .clear], center: .bottomTrailing)
            }
        }
        .clipped()
    }

    private func fan(width: CGFloat, open: CGFloat) -> some View {
        let screens: [GuestFeature] = [.team, .home, .calendar, .social, .todo]
        return ZStack {
            ForEach(Array(screens.enumerated()), id: \.element) { index, feature in
                let offset = CGFloat(index - 2)
                GuestPhone(feature: feature, width: width)
                    .rotationEffect(.degrees(offset * open * 9))
                    .offset(x: offset * open * width * 0.82,
                            y: width * 2.1 * (abs(offset) * 0.1 + (1 - open) * 0.35))
                    .zIndex(2 - abs(offset))
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func closeViewer() {
        guard enlarged != nil else { return }
        enlarged = nil
        DPHapticCenter.shared.emit(.routine)
    }

    private func viewer(_ feature: GuestFeature) -> some View {
        GeometryReader { bounds in
            ScrollView {
                GuestPhone(feature: feature, width: min(600, max(1, bounds.size.width - 40)))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(feature.label)
                    .frame(maxWidth: .infinity, minHeight: bounds.size.height)
                    .background { Color.clear.contentShape(Rectangle()).onTapGesture { closeViewer() } }
            }
            .overlay(alignment: .topTrailing) {
                Button(action: closeViewer) {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ink)
                        .frame(width: 44, height: 44)
                        .background(glass, in: Circle())
                }
                .accessibilityLabel(GuestLocalization.text("guest.close"))
                .padding(.trailing, 20)
            }
        }
        .background(Color.black.opacity(0.68).ignoresSafeArea())
        .presentationBackground(.ultraThinMaterial)
        .accessibilityAction(.escape) { closeViewer() }
    }
}

private struct GuestPhone: View {
    let feature: GuestFeature
    let width: CGFloat
    @Environment(\.colorScheme) private var scheme
    private static let images = NSCache<NSString, UIImage>()

    private var capture: UIImage? {
        let name = feature.rawValue + (scheme == .dark ? "-dark" : "")
        let directory = "art/\(AppLanguage.current.rawValue)"
        let key = "\(directory)/\(name)" as NSString
        if let cached = Self.images.object(forKey: key) { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: directory),
              let image = UIImage(contentsOfFile: url.path) else { return nil }
        Self.images.setObject(image, forKey: key)
        return image
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let capture {
                Image(uiImage: capture)
                    .resizable()
                    .frame(width: width * 0.94, height: width * 0.94 * 1912 / 880)
                    .clipShape(RoundedRectangle(cornerRadius: width * 0.12))
            }
            Capsule()
                .fill(.black)
                .frame(width: width * 0.2692, height: width * 0.079)
                .padding(.top, width * 0.0235)
        }
        .padding(width * 0.03)
        .background(Color(red: 0.063, green: 0.063, blue: 0.075), in: RoundedRectangle(cornerRadius: width * 0.15))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 10)
    }
}
