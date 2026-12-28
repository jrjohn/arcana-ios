//
//  FakeUserServer.swift
//  arcana-iosTests
//
//  A reqres.in-like server behind the real URLSession, Alamofire, DAO, repository and service.
//

import Combine
import Foundation
import SwiftData
@testable import arcana_ios

/// Stores users and answers like the API. Only the transport is fake: a failure reaches
/// Alamofire as the `URLError` or HTTP status that URLSession would deliver.
nonisolated final class FakeUserServer: @unchecked Sendable {
    enum Failure {
        case connection(URLError.Code)
        case status(Int)
        /// The server handles the request, but the answer is lost
        case answerLost
        case unreadableAnswer
    }

    let host = "\(UUID().uuidString.lowercased()).test"
    private let lock = NSLock()
    private var _users: [[String: Any]] = []
    private var _writes: [String] = []
    private var _writeFailure: Failure?
    private var _readFailure: Failure?
    private var _heldWrites: [() -> Void]?
    private var nextId = 100

    /// Applies to POST, PUT and DELETE
    var writeFailure: Failure? {
        get { lock.withLock { _writeFailure } }
        set { lock.withLock { _writeFailure = newValue } }
    }
    /// Applies to GET
    var readFailure: Failure? {
        get { lock.withLock { _readFailure } }
        set { lock.withLock { _readFailure = newValue } }
    }
    /// "METHOD path" of every write that arrived at the transport
    var writes: [String] { lock.withLock { _writes } }
    var heldWriteCount: Int { lock.withLock { _heldWrites?.count ?? 0 } }

    init() {
        add(id: "1", email: "ada@server.test", firstName: "Ada")
        add(id: "2", email: "bob@server.test", firstName: "Bob")
        FakeServerProtocol.register(self)
    }

    func add(id: String, email: String, firstName: String) {
        lock.withLock {
            _users.append(["id": Int(id)!, "email": email, "first_name": firstName, "last_name": "Test", "avatar": ""])
        }
    }

    func setOffline(_ offline: Bool, code: URLError.Code = .notConnectedToInternet) {
        writeFailure = offline ? .connection(code) : nil
        readFailure = offline ? .connection(code) : nil
    }

    func user(_ id: String) -> [String: String]? {
        lock.withLock { _users.first { "\($0["id"]!)" == id }?.mapValues { "\($0)" } }
    }
    var emails: [String] { lock.withLock { _users.map { $0["email"] as! String } } }

    func holdWrites() { lock.withLock { _heldWrites = [] } }
    func releaseWrites() {
        let held = lock.withLock { defer { _heldWrites = nil }; return _heldWrites ?? [] }
        held.forEach { $0() }
    }

    fileprivate func handle(_ request: URLRequest, answer: @escaping (Result<(Int, Data), URLError>) -> Void) {
        let isWrite = request.httpMethod != "GET"
        let path = request.url!.path.replacingOccurrences(of: "/api", with: "")
        lock.lock()
        if isWrite { _writes.append("\(request.httpMethod!) \(path)") }
        if isWrite, _heldWrites != nil {
            _heldWrites!.append { [self] in lock.lock(); respond(request, path, isWrite, answer) }
            lock.unlock()
        } else {
            respond(request, path, isWrite, answer)
        }
    }

    /// Called with the lock held; releases it before answering
    private func respond(_ request: URLRequest, _ path: String, _ isWrite: Bool, _ answer: (Result<(Int, Data), URLError>) -> Void) {
        let result: Result<(Int, Data), URLError>
        switch isWrite ? _writeFailure : _readFailure {
        case .connection(let code): result = .failure(URLError(code))
        case .status(let status): result = .success((status, Data("{}".utf8)))
        case .answerLost:
            _ = perform(request, path)
            result = .failure(URLError(.networkConnectionLost))
        case .unreadableAnswer:
            _ = perform(request, path)
            result = .success((200, Data("<html>".utf8)))
        case nil:
            let (status, json) = perform(request, path)
            result = .success((status, json.map { try! JSONSerialization.data(withJSONObject: $0) } ?? Data()))
        }
        lock.unlock()
        answer(result)
    }

    private func perform(_ request: URLRequest, _ path: String) -> (Int, [String: Any]?) {
        let id = path.split(separator: "/").dropFirst().first.map(String.init)
        let index = _users.firstIndex { "\($0["id"]!)" == id }
        switch request.httpMethod {
        case "GET" where id == nil:
            return (200, ["page": 1, "per_page": 6, "total": _users.count, "total_pages": 1, "data": _users])
        case "GET":
            return index.map { (200, ["data": _users[$0]]) } ?? (404, [:])
        case "POST":
            var user = request.json
            user["id"] = nextId
            nextId += 1
            _users.append(user)
            var body = user
            body["id"] = "\(user["id"]!)"
            body["createdAt"] = "2026-12-26T00:00:00Z"
            return (201, body)
        case "PUT":
            guard let index else { return (404, [:]) }
            _users[index].merge(request.json) { $1 }
            return (200, request.json.merging(["updatedAt": "2026-12-26T00:00:00Z"]) { $1 })
        default:
            guard let index else { return (404, [:]) }
            _users.remove(at: index)
            return (204, nil)
        }
    }

    var apiService: ApiService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServerProtocol.self]
        return ApiService(baseURL: "https://\(host)/api", sessionConfiguration: configuration)
    }
}

nonisolated final class FakeServerProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var servers: [String: FakeUserServer] = [:]

    static func register(_ server: FakeUserServer) {
        lock.withLock { servers[server.host] = server }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let server = Self.lock.withLock { Self.servers[request.url!.host!]! }
        server.handle(request) { [self] result in
            switch result {
            case .failure(let error):
                client?.urlProtocol(self, didFailWithError: error)
            case .success(let (status, body)):
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: body)
                client?.urlProtocolDidFinishLoading(self)
            }
        }
    }

    override func stopLoading() {}
}

private nonisolated extension URLRequest {
    /// URLSession hands the body to a URLProtocol as a stream
    var json: [String: Any] {
        guard let stream = httpBodyStream else { return [:] }
        stream.open()
        defer { stream.close() }
        return (try? JSONSerialization.jsonObject(with: stream)) as? [String: Any] ?? [:]
    }
}

/// The app's data path from the service down, on one database. A second instance on the same
/// container is the app after a restart.
@MainActor
struct OfflineApp {
    /// A ModelContext does not keep its container alive, see OfflineFirstUserRepositoryTests
    private static var containers: [ModelContainer] = []

    let container: ModelContainer
    let repository: OfflineFirstUserRepositoryImpl
    let service: UserServiceImpl
    let localUsers: UserLocalDaoImpl

    init(api: ApiService, container: ModelContainer? = nil, connection: AnyPublisher<Bool, Never>? = nil) throws {
        let schema = Schema([UserEntity.self, AnalyticsEventEntity.self, PendingChangeEntity.self])
        let container = try container ?? ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        Self.containers.append(container)
        let analytics = MockAnalyticsTracker()
        self.container = container
        localUsers = UserLocalDaoImpl(modelContainer: container, analyticsTracker: analytics)
        repository = OfflineFirstUserRepositoryImpl(
            localDataSource: localUsers,
            remoteDataSource: UserRemoteDaoImpl(apiService: api, analyticsTracker: analytics),
            analyticsTracker: analytics,
            pendingChanges: PendingChangeDaoImpl(modelContext: container.mainContext),
            connection: connection
        )
        service = UserServiceImpl(repository: repository, analyticsTracker: analytics)
    }

    var waiting: Int? { service.pendingChangesCount() }

    func list() async throws -> [User] {
        try await service.getUsers(page: 1, perPage: 10).items
    }

    /// Ada as the user edits her: every field of the form is new
    static var editedAda: User {
        User(id: "1", email: "ada@new.test", firstName: "Augusta", lastName: "King", avatar: "https://new.test/ada.png")
    }
    static let editedFields = [
        "id": "1", "email": "ada@new.test", "first_name": "Augusta", "last_name": "King", "avatar": "https://new.test/ada.png"
    ]
}

@MainActor
func waitUntil(_ condition: () -> Bool) async throws {
    for _ in 0..<500 where !condition() {
        try await Task.sleep(for: .milliseconds(10))
    }
}
