//
//  ApiServiceTests.swift
//  arcana-iosTests
//
//  README: "RESTful API - Alamofire + async/await". Runs the real ApiService (Alamofire
//  Session, interceptor, validation, Codable decoding) against a stub URLProtocol.
//

import Testing
import Foundation
@testable import arcana_ios

/// Answers every request with a canned response and records what was sent.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, Data))?
    nonisolated(unsafe) static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        let (status, body) = Self.handler?(request) ?? (500, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("ApiService - Alamofire + async/await", .serialized)
struct ApiServiceTests {

    private func makeService() -> ApiService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return ApiService(baseURL: "https://stub.test/api", sessionConfiguration: configuration)
    }

    @Test("getUsers sends page params and API headers, decodes the list")
    func getUsersDecodes() async throws {
        StubURLProtocol.handler = { _ in
            (200, Data(#"""
            {"page":2,"per_page":6,"total":12,"total_pages":2,
             "data":[{"id":7,"email":"a@b.c","first_name":"Ada","last_name":"Lovelace","avatar":"https://x/7.png"}]}
            """#.utf8))
        }
        let result = try await makeService().getUsers(page: 2, perPage: 6)

        #expect(result.page == 2)
        #expect(result.totalPages == 2)
        #expect(result.data.first?.firstName == "Ada")
        let sent = try #require(StubURLProtocol.lastRequest)
        let query = sent.url?.query ?? ""
        #expect(query.contains("page=2"))
        #expect(query.contains("per_page=6"))
        #expect(sent.value(forHTTPHeaderField: "x-api-key") != nil)
        #expect(sent.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test("HTTP errors are surfaced as thrown errors")
    func httpErrorThrows() async {
        StubURLProtocol.handler = { _ in (404, Data("{}".utf8)) }
        await #expect(throws: (any Error).self) {
            _ = try await makeService().getUser(id: "999")
        }
    }

    @Test("deleteUser accepts 204 No Content")
    func deleteAccepts204() async throws {
        StubURLProtocol.handler = { req in
            #expect(req.httpMethod == "DELETE")
            return (204, Data())
        }
        try await makeService().deleteUser(id: "7")
    }
    @Test("requests and responses reach the network log, without the API key")
    @MainActor
    func trafficIsLogged() async throws {
        // The test host is a Debug build: Config-Development.plist turns logging on
        #expect(AppConfiguration.shared.logging.enabled)
        let log = LogRecorder()
        StubURLProtocol.handler = { _ in (404, Data(#"{"reason":"no such user"}"#.utf8)) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let service = ApiService(
            baseURL: "https://stub.test/api", sessionConfiguration: configuration, writeLog: { entry, _ in log.add(entry) }
        )
        _ = try? await service.getUser(id: "999")
        try await waitUntil { log.entries.count == 2 }

        let entries = log.entries
        try #require(entries.count == 2)
        #expect(entries[0].contains("REQUEST"))
        #expect(entries[0].contains("https://stub.test/api/users/999"))
        #expect(entries[1].contains("RESPONSE"))
        #expect(entries[1].contains("Status Code: 404"))
        #expect(entries[1].contains("no such user"))
        let key = try #require(StubURLProtocol.lastRequest?.value(forHTTPHeaderField: "x-api-key"))
        #expect(!entries.joined().contains(key))
    }
}

private nonisolated final class LogRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    var entries: [String] { lock.withLock { recorded } }
    func add(_ entry: String) { lock.withLock { recorded.append(entry) } }
}
