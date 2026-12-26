//
//  RefusedChangesTests.swift
//  arcana-iosTests
//
//  README "Offline changes": a change the server refuses is kept until the user decides.
//

import Testing
import Foundation
import SwiftUI
import SwiftData
import Dependencies
@testable import arcana_ios

@Suite("Refused changes are kept for the user")
@MainActor
struct RefusedChangesTests {

    private let server = FakeUserServer()
    private let app: OfflineApp

    init() throws {
        app = try OfflineApp(api: server.apiService)
    }

    private func refuseEdit(status: Int = 422) async throws {
        server.writeFailure = .status(status)
        await #expect(throws: AppError.self) { _ = try await app.service.updateUser(OfflineApp.editedAda) }
    }

    @Test("a refusal is reported, kept and not sent again", arguments: [400, 401, 403, 404, 409, 422])
    func refusalIsKept(status: Int) async throws {
        try await refuseEdit(status: status)
        for _ in 0..<3 { _ = await app.service.syncOfflineChanges() }

        #expect(server.writes.count == 1)
        #expect(app.waiting == 0)
        let refused = try #require(app.service.refusedChanges().first)
        #expect(refused.refusal == "HTTP \(status)")
        #expect(refused.user.email == "ada@new.test")

        let restarted = try OfflineApp(api: server.apiService, container: app.container)
        #expect(restarted.service.refusedChanges().map(\.id) == [refused.id])
        #expect(try await restarted.list().contains { $0.email == "ada@new.test" })
        #expect(server.writes.count == 1)
    }

    @Test("a refused change does not hold up the others")
    func othersAreSent() async throws {
        try await refuseEdit()
        server.writeFailure = nil
        try await app.service.deleteUser(User(id: "2", email: "bob@server.test", firstName: "Bob", lastName: "Test"))
        #expect(server.emails == ["ada@server.test"])
        #expect(app.service.refusedChanges().count == 1)
    }

    @Test("resend sends the same change again")
    func resend() async throws {
        try await refuseEdit()
        server.writeFailure = nil
        await app.service.resendRefusedChanges()
        #expect(server.user("1") == OfflineApp.editedFields)
        #expect(app.service.refusedChanges().isEmpty)
    }

    @Test("a corrected edit replaces the refused one")
    func correctedEdit() async throws {
        try await refuseEdit()
        server.writeFailure = nil
        _ = try await app.service.updateUser(User(id: "1", email: "ok@new.test", firstName: "Ada", lastName: "Test"))
        #expect(server.user("1")?["email"] == "ok@new.test")
        #expect(app.service.refusedChanges().isEmpty)
    }

    @Test("a refused creation can be corrected and is then created")
    func correctedCreation() async throws {
        let user = User(email: "grace@new.test", firstName: "Grace", lastName: "Hopper")
        server.writeFailure = .status(422)
        await #expect(throws: AppError.self) { _ = try await app.service.createUser(user) }
        server.writeFailure = nil
        // The form keeps its user id when it is submitted again
        let created = try await app.service.createUser(User(id: user.id, email: "ok@new.test", firstName: "Grace", lastName: "Hopper"))
        #expect(created.id == "100")
        #expect(server.writes == ["POST /users", "POST /users"])
        #expect(server.user("100")?["email"] == "ok@new.test")
    }

    @Test("discard brings the server's version back")
    func discard() async throws {
        _ = try await app.list()
        try await refuseEdit()
        let grace = User(email: "grace@new.test", firstName: "Grace", lastName: "Hopper")
        await #expect(throws: AppError.self) { _ = try await app.service.createUser(grace) }
        await #expect(throws: AppError.self) {
            try await app.service.deleteUser(User(id: "2", email: "bob@server.test", firstName: "Bob", lastName: "Test"))
        }
        #expect(app.service.refusedChanges().count == 3)

        await app.service.discardRefusedChanges()
        #expect(app.service.refusedChanges().isEmpty)
        #expect(try await app.localUsers.getUsers().map(\.email).sorted() == ["ada@server.test", "bob@server.test"])
        #expect(try await app.service.getUser(id: "1").email == "ada@server.test")
        #expect(server.writes.count == 3)
    }

    @Test("a discarded edit of a user the server no longer has disappears")
    func discardMissingUser() async throws {
        await #expect(throws: AppError.self) {
            _ = try await app.service.updateUser(User(id: "77", email: "gone@new.test", firstName: "Gone", lastName: "User"))
        }
        await app.service.discardRefusedChanges()
        #expect(try await app.localUsers.getUsers().isEmpty)
    }

    /// The server may have handled the request, so it is not repeated without the user
    @Test("an answer that cannot be read stops the change")
    func unreadableAnswer() async throws {
        server.writeFailure = .unreadableAnswer
        await #expect(throws: AppError.self) {
            _ = try await app.service.createUser(User(email: "grace@new.test", firstName: "Grace", lastName: "Hopper"))
        }
        _ = await app.service.syncOfflineChanges()
        #expect(server.writes.count == 1)
        #expect(app.service.refusedChanges().first?.refusal == "E9004")
    }

    @Test("a failed change is sent again on a timer")
    func retryTimer() async throws {
        let analytics = MockAnalyticsTracker()
        let repository = OfflineFirstUserRepositoryImpl(
            localDataSource: app.localUsers,
            remoteDataSource: UserRemoteDaoImpl(apiService: server.apiService, analyticsTracker: analytics),
            analyticsTracker: analytics,
            pendingChanges: PendingChangeDaoImpl(modelContext: app.container.mainContext),
            firstRetryDelay: 0.05
        )
        server.writeFailure = .status(503)
        _ = try await repository.updateUser(OfflineApp.editedAda)
        try await waitUntil { server.writes.count >= 3 }
        server.writeFailure = nil
        try await waitUntil { repository.getPendingChangesCount() == 0 }
        #expect(server.user("1") == OfflineApp.editedFields)
    }

    @Test("the list screen shows refused changes and settles them")
    func listScreen() async throws {
        try await refuseEdit()
        await withDependencies {
            $0.userService = app.service
            $0.analyticsTracker = MockAnalyticsTracker()
        } operation: {
            let viewModel = UserListViewModel()
            _ = await viewModel.input(.updatePendingChangesCount(0))
            #expect(viewModel.output.refusedChanges.count == 1)

            _ = await viewModel.input(.resendRefusedChanges)
            #expect(viewModel.output.refusedChanges.count == 1)

            _ = await viewModel.input(.discardRefusedChanges)
            #expect(viewModel.output.refusedChanges.isEmpty)
            #expect(viewModel.output.users.map(\.email) == ["ada@server.test", "bob@server.test"])
        }
    }

    @Test("the card names the operation, the user and the reason")
    func card() async throws {
        try await refuseEdit()
        let change = try #require(app.service.refusedChanges().first)
        let texts = [PendingChangeOperation.create, .update, .delete].map { operation in
            RefusedChangesCard.text(for: PendingChange(
                id: "x", userId: "1", operation: operation, user: change.user, timestamp: Date(), refusal: "HTTP 422"
            ))
        }
        #expect(Set(texts).count == 3)
        #expect(texts.allSatisfy { $0.contains("Augusta King") && $0.contains("HTTP 422") })

        let view = RefusedChangesCard(changes: [change], onResend: {}, onDiscard: {}).frame(width: 320)
        #expect((ImageRenderer(content: view).uiImage?.size.height ?? 0) > 80)
    }
}

// MARK: - Upgrade from an earlier app version

/// The queue entity as versions up to 1.4.0 stored it
private enum Version1_4 {
    @Model
    final class PendingChangeEntity {
        @Attribute(.unique) var id: String
        var userId: String
        var operation: String
        var userDataJSON: String
        var timestamp: Date
        var retryCount: Int
        var lastError: String?

        init(id: String, user: User, operation: String, timestamp: Date) throws {
            self.id = id
            self.userId = user.id
            self.operation = operation
            self.userDataJSON = String(decoding: try JSONEncoder().encode(user), as: UTF8.self)
            self.timestamp = timestamp
            self.retryCount = 2
        }
    }
}

@Suite("Queue of an earlier app version")
@MainActor
struct PendingChangeUpgradeTests {

    @Test("queued changes survive the update and are sent")
    func queueSurvives() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "default.store")

        try autoreleasepool {
            let schema = Schema([UserEntity.self, AnalyticsEventEntity.self, Version1_4.PendingChangeEntity.self])
            let old = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            var first = OfflineApp.editedAda
            first.email = "first@new.test"
            old.mainContext.insert(try Version1_4.PendingChangeEntity(id: "a", user: first, operation: "update", timestamp: Date(timeIntervalSince1970: 1)))
            old.mainContext.insert(try Version1_4.PendingChangeEntity(id: "b", user: OfflineApp.editedAda, operation: "update", timestamp: Date(timeIntervalSince1970: 2)))
            try old.mainContext.save()
        }

        let server = FakeUserServer()
        let app = try OfflineApp(api: server.apiService, container: AppDependencies.createModelContainer(url: url))
        #expect(app.waiting == 1)
        _ = await app.service.syncOfflineChanges()
        #expect(server.writes == ["PUT /users/1"])
        #expect(server.user("1") == OfflineApp.editedFields)
    }
}
