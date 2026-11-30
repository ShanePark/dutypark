import Foundation
import XCTest
@testable import Dutypark

final class APNsRegistrationAPITests: XCTestCase {
    private let baseURL = URL(string: "https://apns-registration.test/api/")!

    override func tearDown() {
        APNsRegistrationURLProtocolStub.handler = nil
        super.tearDown()
    }

    /// The backend picks the APNs topic from `bundleId`, so the development app's
    /// tokens must not be sent to the release topic.
    func testRegisterSendsTheRunningBundleIdentifier() async throws {
        let recorder = APNsRegistrationRequestRecorder()
        APNsRegistrationURLProtocolStub.handler = { request in
            recorder.append(request)
            guard let url = request.url,
                  let response = HTTPURLResponse(
                      url: url,
                      statusCode: 200,
                      httpVersion: nil,
                      headerFields: ["Content-Type": "application/json"]
                  )
            else { throw URLError(.badURL) }
            return (response, Data(#"{"success":true}"#.utf8))
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [APNsRegistrationURLProtocolStub.self]
        let api = APNsRegistrationAPI(
            client: APIClient(baseURL: baseURL, session: URLSession(configuration: configuration))
        )

        try await api.register(deviceToken: "007fa4ff")

        let request = try XCTUnwrap(recorder.requests.first)
        XCTAssertEqual(request.url?.path, "/api/auth/push/apns/register")
        let body = try XCTUnwrap(Self.jsonBody(request))
        XCTAssertEqual(body["deviceToken"] as? String, "007fa4ff")
        XCTAssertEqual(body["bundleId"] as? String, Bundle.main.bundleIdentifier)
        XCTAssertEqual(body["bundleId"] as? String, "io.github.shanepark.dutypark.dev")
    }

    private static func jsonBody(_ request: URLRequest) -> [String: Any]? {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var collected = Data()
            var buffer = [UInt8](repeating: 0, count: 1_024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { break }
                collected.append(buffer, count: count)
            }
            data = collected
        }
        guard let data else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

private final class APNsRegistrationRequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storedRequests: [URLRequest] = []

    func append(_ request: URLRequest) {
        lock.lock()
        storedRequests.append(request)
        lock.unlock()
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return storedRequests
    }
}

private final class APNsRegistrationURLProtocolStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler:
        (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "apns-registration.test"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        do {
            guard let handler = Self.handler else { throw URLError(.unknown) }
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
