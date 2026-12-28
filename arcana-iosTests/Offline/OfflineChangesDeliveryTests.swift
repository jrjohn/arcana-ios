//
//  OfflineChangesDeliveryTests.swift
//  arcana-iosTests
//
//  README "Offline changes": a change made without a working connection reaches the server later.
//

import Combine
import Testing
import Foundation
@testable import arcana_ios

@Suite("Offline changes reach the server")
@MainActor
struct OfflineChangesDeliveryTests {

    private let server = FakeUserServer()
    private let app: OfflineApp

    init() throws {
        app = try OfflineApp(api: server.apiService)
    }

    @Test("an edit without a connection is kept and sent later with every field", arguments: [
        URLError.Code.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost
    ])
    func editIsSentLater(code: URLError.Code) async throws {
        server.setOffline(true, code: code)
        let saved = try await app.service.updateUser(OfflineApp.editedAda)
        #expect(saved.email == "ada@new.test")
        #expect(app.waiting == 1)
        #expect(server.user("1")?["email"] == "ada@server.test")

        server.setOffline(false)
        _ = await app.service.syncOfflineChanges()
        #expect(server.user("1") == OfflineApp.editedFields)
        #expect(app.waiting == 0)
    }

    /// No fake transport: nothing listens on this port
    @Test("a connection that is really refused queues the change")
    func realConnectionFailure() async throws {
        let app = try OfflineApp(api: ApiService(baseURL: "https://127.0.0.1:1/api"))
        _ = try await app.service.updateUser(OfflineApp.editedAda)
        #expect(app.waiting == 1)
    }

    @Test("a user created offline arrives with every field and is listed once")
    func createIsSentLater() async throws {
        server.setOffline(true)
        let created = try await app.service.createUser(User(
            email: "grace@new.test", firstName: "Grace", lastName: "Hopper", avatar: "https://new.test/grace.png"
        ))
        #expect(try await app.service.getUser(id: created.id).email == "grace@new.test")

        server.setOffline(false)
        let emails = try await app.list().map(\.email)
        #expect(server.user("100") == [
            "id": "100", "email": "grace@new.test", "first_name": "Grace", "last_name": "Hopper", "avatar": "https://new.test/grace.png"
        ])
        #expect(emails.sorted() == ["ada@server.test", "bob@server.test", "grace@new.test"])
        #expect(try await app.localUsers.getUsers().filter { $0.email == "grace@new.test" }.map(\.id) == ["100"])
    }

    @Test("a deletion without a connection is sent later")
    func deleteIsSentLater() async throws {
        server.setOffline(true)
        try await app.service.deleteUser(OfflineApp.editedAda)
        server.setOffline(false)
        _ = await app.service.syncOfflineChanges()
        #expect(server.emails == ["bob@server.test"])
    }

    @Test("a temporary failure never uses the change up", arguments: [408, 425, 429, 500, 503])
    func temporaryFailure(status: Int) async throws {
        server.writeFailure = .status(status)
        _ = try await app.service.updateUser(OfflineApp.editedAda)
        for _ in 0..<5 { _ = await app.service.syncOfflineChanges() }
        #expect(app.waiting == 1)

        server.writeFailure = nil
        _ = await app.service.syncOfflineChanges()
        #expect(server.user("1") == OfflineApp.editedFields)
    }

    @Test("server data does not overwrite an unsent change")
    func unsentChangesWin() async throws {
        server.writeFailure = .status(503)
        _ = try await app.service.updateUser(OfflineApp.editedAda)
        try await app.service.deleteUser(User(id: "2", email: "bob@server.test", firstName: "Bob", lastName: "Test"))
        _ = try await app.service.createUser(User(email: "grace@new.test", firstName: "Grace", lastName: "Hopper"))

        let expected = ["ada@new.test", "grace@new.test"]
        #expect(try await app.list().map(\.email).sorted() == expected)
        #expect(try await app.service.refreshUsers().map(\.email).sorted() == expected)
        #expect(try await app.localUsers.getUsers().map(\.email).sorted() == expected)
        await #expect(throws: AppError.self) { _ = try await app.service.getUser(id: "2") }
    }

    @Test("an unsent edit of a user on another page stays on this device")
    func editOnAnotherPage() async throws {
        server.writeFailure = .status(503)
        _ = try await app.service.updateUser(User(id: "77", email: "far@new.test", firstName: "Far", lastName: "Away"))
        #expect(try await app.list().contains { $0.id == "77" } == false)
        #expect(try await app.localUsers.getUser(id: "77").email == "far@new.test")
    }

    @Test("the list is there without a connection, page by page")
    func offlineList() async throws {
        _ = try await app.list()
        server.setOffline(true)
        let restarted = try OfflineApp(api: server.apiService, container: app.container)
        let first = try await restarted.service.getUsers(page: 1, perPage: 1)
        let second = try await restarted.service.getUsers(page: 2, perPage: 1)
        #expect(first.hasMore)
        #expect(!second.hasMore)
        #expect((first.items + second.items).map(\.id).sorted() == ["1", "2"])
    }

    @Test("editing a user created offline changes what is created")
    func editBeforeCreateIsSent() async throws {
        server.setOffline(true)
        let created = try await app.service.createUser(User(email: "grace@new.test", firstName: "Grace", lastName: "Hopper"))
        _ = try await app.service.updateUser(User(id: created.id, email: "hopper@new.test", firstName: "Grace", lastName: "Hopper"))
        #expect(app.waiting == 1)

        server.setOffline(false)
        let before = server.writes.count
        _ = await app.service.syncOfflineChanges()
        #expect(Array(server.writes.dropFirst(before)) == ["POST /users"])
        #expect(server.user("100")?["email"] == "hopper@new.test")
    }

    @Test("a user created and deleted offline is not sent")
    func createAndDeleteOffline() async throws {
        server.setOffline(true)
        let created = try await app.service.createUser(User(email: "grace@new.test", firstName: "Grace", lastName: "Hopper"))
        try await app.service.deleteUser(created)
        #expect(app.waiting == 0)
        server.setOffline(false)
        #expect(try await app.list().count == 2)
    }

    @Test("changes made while the creation is being sent follow the user to the server's id")
    func editWhileCreating() async throws {
        server.holdWrites()
        let user = User(email: "grace@new.test", firstName: "Grace", lastName: "Hopper")
        let creation = Task { try await app.service.createUser(user) }
        try await waitUntil { server.heldWriteCount == 1 }
        let edit = Task { try await app.service.updateUser(User(id: user.id, email: "hopper@new.test", firstName: "Grace", lastName: "Hopper")) }
        try await waitUntil { app.repository.getPendingChangesCount() == 1 }
        try await Task.sleep(for: .milliseconds(100))
        server.releaseWrites()

        #expect(try await creation.value.id == "100")
        #expect(try await edit.value.id == "100")
        #expect(server.writes == ["POST /users", "PUT /users/100"])
        #expect(server.user("100")?["email"] == "hopper@new.test")
        #expect(try await app.localUsers.getUsers().map(\.id) == ["100"])

        // A screen that still shows the first id
        try await app.service.deleteUser(user)
        #expect(server.writes.last == "DELETE /users/100")
        #expect(app.waiting == 0)
    }

    @Test("online writes are sent exactly once and answered with the server's user")
    func onlineWrites() async throws {
        let created = try await app.service.createUser(User(email: "grace@new.test", firstName: "Grace", lastName: "Hopper"))
        #expect(created.id == "100")
        _ = try await app.service.updateUser(OfflineApp.editedAda)
        try await app.service.deleteUser(created)
        #expect(server.writes == ["POST /users", "PUT /users/1", "DELETE /users/100"])
        #expect(server.user("1") == OfflineApp.editedFields)
    }

    @Test("a deletion of a user the server no longer has is done")
    func deleteOfMissingUser() async throws {
        try await app.service.deleteUser(User(id: "77", email: "gone@server.test", firstName: "Gone", lastName: "User"))
        #expect(app.waiting == 0)
    }

    /// The documented limit: without an idempotency key the server creates the user twice
    @Test("a creation whose answer was lost is sent again by the queue, not by the transport")
    func lostAnswer() async throws {
        server.writeFailure = .answerLost
        _ = try await app.service.createUser(User(email: "grace@new.test", firstName: "Grace", lastName: "Hopper"))
        #expect(server.writes == ["POST /users"])
        server.writeFailure = nil
        _ = await app.service.syncOfflineChanges()
        #expect(server.emails.filter { $0 == "grace@new.test" }.count == 2)
    }

    /// `NetworkMonitor` reports "connected" at the start and after a lost connection
    @Test("changes are sent when the network monitor reports a connection, also after a restart")
    func sentWhenConnected() async throws {
        server.setOffline(true)
        _ = try await app.service.updateUser(OfflineApp.editedAda)
        server.setOffline(false)

        let restarted = try OfflineApp(api: server.apiService, container: app.container)
        try await waitUntil { server.user("1") == OfflineApp.editedFields }
        #expect(server.user("1") == OfflineApp.editedFields)
        withExtendedLifetime(restarted) {}
    }
    @Test("every reconnection sends what was changed while the device was offline")
    func sentOnEveryReconnection() async throws {
        let connection = CurrentValueSubject<Bool, Never>(false)
        let app = try OfflineApp(api: server.apiService, connection: connection.eraseToAnyPublisher())

        for email in ["first@new.test", "second@new.test"] {
            connection.send(false)
            server.setOffline(true)
            _ = try await app.service.updateUser(User(id: "1", email: email, firstName: "Ada", lastName: "Test"))
            server.setOffline(false)
            try await Task.sleep(for: .milliseconds(100))
            #expect(app.waiting == 1, "nothing but the reconnection may send the change here")

            connection.send(true)
            try await waitUntil { app.waiting == 0 }
            #expect(server.user("1")?["email"] == email)
        }
    }
}
