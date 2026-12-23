import Foundation
import OSLog

nonisolated enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

nonisolated enum APIError: Error, Equatable, Sendable {
    case invalidURL
    case invalidResponse
    case transport
    case server(status: Int, code: String?)
    case serverWithDetails(status: Int, code: String?, details: APIErrorDetails)
    case decoding
}

nonisolated enum AuthenticationFailureHandling: Sendable {
    case awaitCompletion
    case deferred
}

/// A failure from a request that outlives an account switch must not be applied to
/// the replacement session.
nonisolated struct AuthenticationSessionContext: Equatable, Sendable {
    let memberID: MemberID
    let generation: UInt64
}

nonisolated struct AuthenticationCookieSnapshot: Equatable, Sendable {
    let name: String
    let value: String
    let domain: String
    let path: String
    let isSecure: Bool
    let expiresDate: Date?
}

nonisolated struct AuthenticationRequestSnapshot: Sendable {
    let session: AuthenticationSessionContext?
    let epoch: UInt64
    let cookies: [AuthenticationCookieSnapshot]
    let isSwitchingAccount: Bool
}

nonisolated struct APIErrorDetails: Decodable, Equatable, Sendable {
    let remainingAttempts: Int?
}

nonisolated private struct ErrorResponse: Decodable {
    let code: String
    let details: APIErrorDetails?
}

private extension APIError {
    var isUnauthorized: Bool {
        switch self {
        case .server(status: 401, _), .serverWithDetails(status: 401, _, _):
            true
        default:
            false
        }
    }
}

actor RefreshGate {
    private var task: Task<Void, Error>?
    private(set) var generation = 0

    func run(
        ifGenerationIs observedGeneration: Int,
        _ operation: @escaping @Sendable () async throws -> Void
    ) async throws {
        guard generation == observedGeneration else { return }

        if let task {
            return try await task.value
        }

        let task = Task {
            try await operation()
        }
        self.task = task

        do {
            try await task.value
            generation &+= 1
            self.task = nil
        } catch {
            self.task = nil
            throw error
        }
    }

    func reset() {
        task?.cancel()
        task = nil
        generation &+= 1
    }
}

private actor AuthenticationMode {
    private let cookieStorage: HTTPCookieStorage?
    private var isImpersonating = false
    private var isCookieExpiryUnreliable = false
    private var authenticationFailureHandler: (@Sendable () async -> Void)?
    private var contextualAuthenticationFailureHandler:
        (@Sendable (AuthenticationSessionContext?) async -> Void)?
    private var authenticationSessionContext: AuthenticationSessionContext?
    private var authenticationEpoch: UInt64 = 0
    /// The cookies already belong to the next account, but its session has not started yet.
    private(set) var isSwitchingAccount = false

    init(cookieStorage: HTTPCookieStorage?) {
        self.cookieStorage = cookieStorage
    }

    func setImpersonating(_ value: Bool) {
        isImpersonating = value
    }

    var allowsRefresh: Bool {
        !isImpersonating
    }

    var allowsProactiveRefresh: Bool {
        allowsRefresh && !isCookieExpiryUnreliable
    }

    func markCookieExpiryUnreliable() {
        isCookieExpiryUnreliable = true
    }

    func setAuthenticationFailureHandler(
        _ handler: (@Sendable () async -> Void)?
    ) {
        authenticationFailureHandler = handler
        contextualAuthenticationFailureHandler = nil
    }

    func setContextualAuthenticationFailureHandler(
        _ handler: (@Sendable (AuthenticationSessionContext?) async -> Void)?
    ) {
        contextualAuthenticationFailureHandler = handler
        if handler != nil {
            authenticationFailureHandler = nil
        }
    }

    func setAuthenticationSessionContext(_ context: AuthenticationSessionContext?) {
        authenticationSessionContext = context
        authenticationEpoch &+= 1
        isSwitchingAccount = false
    }

    func invalidateAuthenticationSession() {
        authenticationSessionContext = nil
        authenticationEpoch &+= 1
        isSwitchingAccount = false
    }

    func invalidateAuthenticationSessionAndDeleteCookies() {
        invalidateAuthenticationSession()
        for cookie in cookieStorage?.cookies ?? []
        where cookie.name == "access_token" || cookie.name == "refresh_token" {
            cookieStorage?.deleteCookie(cookie)
        }
    }

    var requestSnapshot: AuthenticationRequestSnapshot {
        makeRequestSnapshot()
    }

    func requestSnapshot(
        ifEpochIs expectedEpoch: UInt64
    ) -> AuthenticationRequestSnapshot? {
        guard authenticationEpoch == expectedEpoch else { return nil }
        return makeRequestSnapshot()
    }

    private func makeRequestSnapshot() -> AuthenticationRequestSnapshot {
        AuthenticationRequestSnapshot(
            session: authenticationSessionContext,
            epoch: authenticationEpoch,
            cookies: (cookieStorage?.cookies ?? []).map {
                AuthenticationCookieSnapshot(
                    name: $0.name,
                    value: $0.value,
                    domain: $0.domain,
                    path: $0.path,
                    isSecure: $0.isSecure,
                    expiresDate: $0.expiresDate
                )
            },
            isSwitchingAccount: isSwitchingAccount
        )
    }

    /// - Parameter switchesAccount: Starts a new epoch together with the new cookies, so a request of
    ///   the previous account that is still in flight can neither replace nor use them.
    /// - Returns: Whether the response belongs to the current epoch.
    func storeCookies(
        from response: HTTPURLResponse,
        ifEpochIs expectedEpoch: UInt64,
        switchesAccount: Bool
    ) -> Bool {
        // Leave the stored cookies alone when an older epoch answers late: a refresh response repeats
        // the refresh token it was sent, so the current session may still use the same value.
        guard authenticationEpoch == expectedEpoch else { return false }
        if let cookieStorage, let url = response.url, let cookies = cookies(from: response) {
            cookieStorage.setCookies(cookies, for: url, mainDocumentURL: nil)
        }
        if switchesAccount {
            authenticationEpoch &+= 1
            isSwitchingAccount = true
        }
        return true
    }

    private func cookies(from response: HTTPURLResponse) -> [HTTPCookie]? {
        guard let url = response.url,
              let headerFields = response.allHeaderFields as? [String: String]
        else {
            return nil
        }
        return HTTPCookie.cookies(
            withResponseHeaderFields: headerFields,
            for: url
        )
    }

    func handleAuthenticationFailure(
        for context: AuthenticationSessionContext?
    ) async {
        if let contextualAuthenticationFailureHandler {
            await contextualAuthenticationFailureHandler(context)
        } else {
            await authenticationFailureHandler?()
        }
    }
}

nonisolated final class APIClient: Sendable {
    static let shared = APIClient()
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "io.github.shanepark.dutypark",
        category: "APIClient"
    )
    private static let accessTokenRefreshMargin: TimeInterval = 60

    let baseURL: URL
    private let session: URLSession
    private let cookieStorage: HTTPCookieStorage?
    private let refreshGate = RefreshGate()
    private let authenticationMode: AuthenticationMode

    init(
        baseURL: URL = AppConfiguration.apiBaseURL,
        session: URLSession? = nil
    ) {
        self.baseURL = baseURL
        let resolvedSession: URLSession
        let resolvedCookieStorage: HTTPCookieStorage?
        if let session {
            resolvedSession = session
            resolvedCookieStorage = session.configuration.httpCookieStorage
        } else {
            let configuration = URLSessionConfiguration.default
            configuration.httpCookieStorage = .shared
            // AuthenticationMode stores cookies by request epoch, so a late response
            // from a previous account cannot replace the new account's credentials.
            configuration.httpShouldSetCookies = false
            configuration.timeoutIntervalForRequest = 30
            resolvedSession = URLSession(configuration: configuration)
            resolvedCookieStorage = .shared
        }
        self.session = resolvedSession
        self.cookieStorage = resolvedCookieStorage
        self.authenticationMode = AuthenticationMode(cookieStorage: resolvedCookieStorage)
    }

    func request<Response: Decodable & Sendable>(
        _ path: String,
        method: HTTPMethod = .get,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        authenticationFailureHandling: AuthenticationFailureHandling = .awaitCompletion
    ) async throws -> Response {
        let data = try await data(
            path,
            method: method,
            queryItems: queryItems,
            headers: headers,
            authenticationFailureHandling: authenticationFailureHandling
        )
        do {
            return try decode(Response.self, from: data)
        } catch {
            Self.logDecodeFailure(method: method, path: path, response: Response.self)
            throw error
        }
    }

    func request<Response: Decodable & Sendable, Body: Encodable & Sendable>(
        _ path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem] = [],
        body: Body,
        headers: [String: String] = [:],
        retryingAfterUnauthorized: Bool = true,
        preservingSessionOnUnauthorizedCodes: Set<String> = [],
        authenticationFailureHandling: AuthenticationFailureHandling = .awaitCompletion
    ) async throws -> Response {
        let bodyData: Data
        do {
            bodyData = try JSONEncoder().encode(body)
        } catch {
            throw APIError.decoding
        }
        let data = try await data(
            path,
            method: method,
            queryItems: queryItems,
            body: bodyData,
            headers: headers,
            retryingAfterUnauthorized: retryingAfterUnauthorized,
            preservingSessionOnUnauthorizedCodes: preservingSessionOnUnauthorizedCodes,
            authenticationFailureHandling: authenticationFailureHandling
        )
        do {
            return try decode(Response.self, from: data)
        } catch {
            Self.logDecodeFailure(method: method, path: path, response: Response.self)
            throw error
        }
    }

    func optional<Response: Decodable & Sendable>(
        _ path: String,
        method: HTTPMethod = .get,
        retryingAfterUnauthorized: Bool = true
    ) async throws -> Response? {
        let data = try await data(
            path,
            method: method,
            retryingAfterUnauthorized: retryingAfterUnauthorized
        )
        guard !data.isEmpty else {
            return nil
        }
        do {
            return try decode(Response.self, from: data)
        } catch {
            Self.logDecodeFailure(method: method, path: path, response: Response.self)
            throw error
        }
    }

    @discardableResult
    func data(
        _ path: String,
        method: HTTPMethod = .get,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        headers: [String: String] = [:],
        retryingAfterUnauthorized: Bool = true,
        preservingSessionOnUnauthorizedCodes: Set<String> = [],
        authenticationFailureHandling: AuthenticationFailureHandling = .awaitCompletion
    ) async throws -> Data {
        let authenticationSnapshot = try await requestSnapshotRefreshingExpiringToken(
            for: path,
            endsSessionOnRejection: retryingAfterUnauthorized,
            authenticationFailureHandling: authenticationFailureHandling
        )
        let observedRefreshGeneration = await refreshGate.generation
        let (data, response) = try await perform(
            path,
            method: method,
            queryItems: queryItems,
            body: body,
            headers: headers,
            authenticationEpoch: authenticationSnapshot.epoch,
            authenticationSession: authenticationSnapshot.session,
            authenticationCookies: authenticationSnapshot.cookies
        )

        if response.statusCode == 401, retryingAfterUnauthorized,
           !preservesSession(response, data: data, codes: preservingSessionOnUnauthorizedCodes) {
            if await authenticationMode.allowsRefresh {
                do {
                    try await refreshSession(
                        using: authenticationSnapshot,
                        ifGenerationIs: observedRefreshGeneration
                    )
                } catch let error as APIError {
                    if error.isUnauthorized {
                        await handleAuthenticationFailure(
                            authenticationFailureHandling,
                            context: authenticationSnapshot.session
                        )
                    }
                    throw error
                }
                guard let retrySnapshot = await authenticationMode.requestSnapshot(
                    ifEpochIs: authenticationSnapshot.epoch
                ) else {
                    // The account changed while refresh was in flight. Do
                    // not retry with the replacement account's cookies.
                    throw CancellationError()
                }
                let (retryData, retryResponse) = try await perform(
                    path,
                    method: method,
                    queryItems: queryItems,
                    body: body,
                    headers: headers,
                    authenticationEpoch: retrySnapshot.epoch,
                    authenticationSession: retrySnapshot.session,
                    authenticationCookies: retrySnapshot.cookies
                )
                if retryResponse.statusCode == 401,
                   !preservesSession(retryResponse, data: retryData, codes: preservingSessionOnUnauthorizedCodes) {
                    await handleAuthenticationFailure(
                        authenticationFailureHandling,
                        context: authenticationSnapshot.session
                    )
                }
                try validate(retryResponse, data: retryData)
                return retryData
            }

            await handleAuthenticationFailure(
                authenticationFailureHandling,
                context: authenticationSnapshot.session
            )
        }

        try validate(response, data: data)
        return data
    }

    /// Endpoints that also serve guests answer an expired token with guest data instead of a
    /// 401, so waiting for a 401 would never recover the session there.
    private func requestSnapshotRefreshingExpiringToken(
        for path: String,
        endsSessionOnRejection: Bool,
        authenticationFailureHandling: AuthenticationFailureHandling
    ) async throws -> AuthenticationRequestSnapshot {
        // Read before the cookies: a refresh finishing in between then skips this one.
        let observedRefreshGeneration = await refreshGate.generation
        let snapshot = await authenticationMode.requestSnapshot
        guard !Self.isSessionEndpoint(path) else { return snapshot }
        if snapshot.isSwitchingAccount {
            try await cancelAfterAccountSwitch()
        }
        guard needsRefresh(snapshot.cookies),
              await authenticationMode.allowsProactiveRefresh
        else {
            return snapshot
        }

        var didRefresh = false
        do {
            try await refreshSession(
                using: snapshot,
                ifGenerationIs: observedRefreshGeneration
            )
            didRefresh = true
        } catch let error as APIError {
            if error.isUnauthorized, endsSessionOnRejection {
                await handleAuthenticationFailure(
                    authenticationFailureHandling,
                    context: snapshot.session
                )
                throw error
            }
            // Otherwise the request itself decides: the access token may still be valid.
        }
        guard let refreshedSnapshot = await authenticationMode.requestSnapshot(
            ifEpochIs: snapshot.epoch
        ) else {
            throw CancellationError()
        }
        if didRefresh, needsRefresh(refreshedSnapshot.cookies) {
            // A wrong device clock would otherwise refresh before every request.
            await authenticationMode.markCookieExpiryUnreliable()
        }
        return refreshedSnapshot
    }

    /// Ends a request of the previous account, which must not load or change the next one. It waits
    /// because the previous account stays on screen until then and would show an error.
    private func cancelAfterAccountSwitch() async throws -> Never {
        while await authenticationMode.isSwitchingAccount {
            try await Task.sleep(for: .milliseconds(100))
        }
        throw CancellationError()
    }

    private func refreshSession(
        using snapshot: AuthenticationRequestSnapshot,
        ifGenerationIs observedGeneration: Int
    ) async throws {
        try await refreshGate.run(ifGenerationIs: observedGeneration) { [self] in
            let (data, response) = try await perform(
                "auth/refresh",
                method: .post,
                authenticationEpoch: snapshot.epoch,
                authenticationSession: snapshot.session,
                authenticationCookies: snapshot.cookies
            )
            try validate(response, data: data)
        }
    }

    func hasStoredRefreshToken() async -> Bool {
        let snapshot = await authenticationMode.requestSnapshot
        return sessionCookie(named: "refresh_token", in: snapshot.cookies) != nil
    }

    private func needsRefresh(_ cookies: [AuthenticationCookieSnapshot]) -> Bool {
        guard sessionCookie(named: "refresh_token", in: cookies) != nil else { return false }
        // Cookie storage drops expired cookies, so a missing access token is the usual sign.
        guard let accessToken = sessionCookie(named: "access_token", in: cookies) else {
            return true
        }
        guard let expiresDate = accessToken.expiresDate else { return false }
        return expiresDate.timeIntervalSinceNow <= Self.accessTokenRefreshMargin
    }

    private func sessionCookie(
        named name: String,
        in cookies: [AuthenticationCookieSnapshot]
    ) -> AuthenticationCookieSnapshot? {
        Self.matchingCookies(for: baseURL.appending(path: "auth/refresh"), in: cookies)
            .first { $0.name == name }
    }

    private static func isSessionEndpoint(_ path: String) -> Bool {
        let components = path.split(separator: "/").map(String.init)
        guard components.count > 1, components[0] == "auth" else { return false }
        return ["token", "status", "refresh", "logout", "restore", "impersonate"]
            .contains(components[1])
    }

    /// The refresh token always belongs to the original account, so refreshing while signed in to a
    /// managed account returns to the original one.
    private static func switchesAccount(_ path: String, fromManagedAccount: Bool) -> Bool {
        path.hasPrefix("auth/impersonate/")
            || path == "auth/restore"
            || (path == "auth/refresh" && fromManagedAccount)
    }

    func setImpersonating(_ value: Bool) async {
        await authenticationMode.setImpersonating(value)
    }

    func setAuthenticationFailureHandler(
        _ handler: (@Sendable () async -> Void)?
    ) async {
        await authenticationMode.setAuthenticationFailureHandler(handler)
    }

    func setContextualAuthenticationFailureHandler(
        _ handler: (@Sendable (AuthenticationSessionContext?) async -> Void)?
    ) async {
        await authenticationMode.setContextualAuthenticationFailureHandler(handler)
    }

    func setAuthenticationSessionContext(
        _ context: AuthenticationSessionContext?
    ) async {
        await authenticationMode.setAuthenticationSessionContext(context)
    }

    func invalidateAuthenticationSession() async {
        await authenticationMode.invalidateAuthenticationSession()
        await refreshGate.reset()
    }

    func clearLocalAuthentication() async {
        // Must be one actor operation, or an old response could re-install a cookie
        // between the epoch invalidation and the credential deletion.
        await authenticationMode.invalidateAuthenticationSessionAndDeleteCookies()
        await refreshGate.reset()
        URLCache.shared.removeAllCachedResponses()
        await authenticationMode.setImpersonating(false)
        await authenticationMode.setAuthenticationFailureHandler(nil)
    }

    private func handleAuthenticationFailure(
        _ handling: AuthenticationFailureHandling,
        context: AuthenticationSessionContext?
    ) async {
        switch handling {
        case .awaitCompletion:
            await authenticationMode.handleAuthenticationFailure(for: context)
        case .deferred:
            Task { [authenticationMode] in
                await authenticationMode.handleAuthenticationFailure(for: context)
            }
        }
    }

    private func perform(
        _ path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        headers: [String: String] = [:],
        authenticationEpoch: UInt64,
        authenticationSession: AuthenticationSessionContext?,
        authenticationCookies: [AuthenticationCookieSnapshot]
    ) async throws -> (Data, HTTPURLResponse) {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-authenticated") {
            fatalError("Authenticated UI testing attempted a live API request: \(method.rawValue) \(path)")
        }
#endif
        let normalizedPath = path.drop(while: { $0 == "/" })
        guard !normalizedPath.split(separator: "/", omittingEmptySubsequences: false)
            .contains("..")
        else {
            throw APIError.invalidURL
        }
        guard var components = URLComponents(
            url: baseURL.appending(path: String(normalizedPath)),
            resolvingAgainstBaseURL: false
        ) else {
            throw APIError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw APIError.invalidURL
        }

        var request = URLRequest(url: url)
        // Disable URLSession's cookie handling for caller-provided sessions too:
        // AuthenticationMode owns cookies.
        request.httpShouldHandleCookies = false
        request.httpMethod = method.rawValue
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if request.value(forHTTPHeaderField: "Cookie") == nil,
           let cookieHeader = Self.cookieHeader(
               for: url,
               cookies: authenticationCookies
           ) {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw APIError.transport
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        let isManagedAccount = await !authenticationMode.allowsRefresh
        let isCurrentEpoch = await authenticationMode.storeCookies(
            from: httpResponse,
            ifEpochIs: authenticationEpoch,
            switchesAccount: httpResponse.statusCode == 200
                && Self.switchesAccount(String(normalizedPath), fromManagedAccount: isManagedAccount)
        )
        let carriesAuthenticationCookie = authenticationCookies.contains {
            $0.name == "access_token" || $0.name == "refresh_token"
        }
        if (authenticationSession != nil || carriesAuthenticationCookie),
           !isCurrentEpoch {
            // An authenticated response must not cross an account boundary.
            // Public/guest requests without a session or auth cookie may complete
            // during a login transition.
            guard !Self.isSessionEndpoint(path) else { throw CancellationError() }
            try await cancelAfterAccountSwitch()
        }
        return (data, httpResponse)
    }

    private func validate(_ response: HTTPURLResponse, data: Data) throws {
        guard (200..<300).contains(response.statusCode) else {
            let responseBody = try? JSONDecoder().decode(ErrorResponse.self, from: data)
            if let details = responseBody?.details {
                throw APIError.serverWithDetails(
                    status: response.statusCode,
                    code: responseBody?.code,
                    details: details
                )
            }
            throw APIError.server(status: response.statusCode, code: responseBody?.code)
        }
    }

    private func preservesSession(_ response: HTTPURLResponse, data: Data, codes: Set<String>) -> Bool {
        guard response.statusCode == 401, !codes.isEmpty,
              let rejection = try? JSONDecoder().decode(ErrorResponse.self, from: data)
        else { return false }
        // A failed secondary credential must not invalidate the signed-in account.
        return codes.contains(rejection.code)
    }

    private func decode<Response: Decodable>(
        _ type: Response.Type,
        from data: Data
    ) throws -> Response {
        guard !data.isEmpty else {
            throw APIError.decoding
        }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw APIError.decoding
        }
    }

    private static func cookieHeader(
        for url: URL,
        cookies: [AuthenticationCookieSnapshot]
    ) -> String? {
        let sentCookies = matchingCookies(for: url, in: cookies)
        guard !sentCookies.isEmpty else { return nil }
        return sentCookies
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
    }

    private static func matchingCookies(
        for url: URL,
        in cookies: [AuthenticationCookieSnapshot]
    ) -> [AuthenticationCookieSnapshot] {
        guard let host = url.host?.lowercased() else { return [] }
        let requestPath = url.path.isEmpty ? "/" : url.path
        let isHTTPS = url.scheme?.lowercased() == "https"
        return cookies
            .filter { cookie in
                guard !cookie.isSecure || isHTTPS else { return false }
                let domain = cookie.domain
                    .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    .lowercased()
                guard host == domain || host.hasSuffix("." + domain) else {
                    return false
                }
                let path = cookie.path.isEmpty ? "/" : cookie.path
                return requestPath == path
                    || requestPath.hasPrefix(
                        path.hasSuffix("/") ? path : path + "/"
                    )
            }
            .sorted { lhs, rhs in
                if lhs.path.count != rhs.path.count {
                    return lhs.path.count > rhs.path.count
                }
                return lhs.name < rhs.name
            }
    }

    private static func logDecodeFailure<Response>(
        method: HTTPMethod,
        path: String,
        response: Response.Type
    ) {
        #if DEBUG
        logger.error(
            "Decode failed: \(method.rawValue, privacy: .public) \(path, privacy: .public) as \(String(describing: response), privacy: .public)"
        )
        #endif
    }
}
