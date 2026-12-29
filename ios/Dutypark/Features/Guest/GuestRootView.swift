import SwiftUI

struct GuestRootView: View {
    @EnvironmentObject private var session: SessionStore
    @State private var path: [GuestRoute]
    @State private var showsUnsupportedLink = false

    init(initialRoute: GuestRoute? = nil) {
        var resolvedRoute = initialRoute
#if DEBUG
        if resolvedRoute == nil,
           ProcessInfo.processInfo.arguments.contains("-ui-testing-guest-calendar") {
            resolvedRoute = .publicCalendar(42)
        }
#endif
        _path = State(initialValue: resolvedRoute.map { [$0] } ?? [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            GuestLandingView()
                .navigationDestination(for: GuestRoute.self) { route in
                    destination(for: route)
                }
        }
        .task {
            guard let url = session.pendingDestination,
                  GuestPendingDestinationPolicy.shouldConsume(url)
            else { return }
            _ = session.consumePendingDestination()
            open(url)
        }
        .onOpenURL { url in
            open(url)
        }
        .alert("link.unsupported.title", isPresented: $showsUnsupportedLink) {
            Button("link.unsupported.ok", role: .cancel) {}
        } message: {
            Text("link.unsupported.message")
        }
    }

    private func open(_ url: URL) {
        if let route = GuestDeepLink.route(from: url) {
            path = [route]
        } else if GuestPendingDestinationPolicy.shouldShowUnsupported(url) {
            showsUnsupportedLink = true
        }
    }

    @ViewBuilder
    private func destination(for route: GuestRoute) -> some View {
        switch route {
        case .login:
            LoginView(wrapsInNavigationStack: false)
        case .guide:
            PublicGuideView()
        case .support:
            SupportView()
        case .terms:
            GuestPolicyView(type: .terms)
        case .privacy:
            GuestPolicyView(type: .privacy)
        case .publicCalendar(let memberID):
            GuestPublicCalendarView(memberID: memberID)
        }
    }
}

enum GuestPendingDestinationPolicy {
    static func shouldConsume(_ destination: URL) -> Bool {
        GuestDeepLink.route(from: destination) != nil
    }

    static func shouldShowUnsupported(_ destination: URL) -> Bool {
        RootNavigationPolicy.isFirstPartyWebURL(destination)
            && !AppRootDeepLinkPolicy.requiresAuthentication(destination)
    }
}

enum GuestLocalization {
    static func text(_ key: String, locale: Locale? = nil) -> String {
        AppLocalization.string(key, table: "Guest", locale: locale)
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        AppLocalization.format(key, table: "Guest", arguments: arguments)
    }
}
