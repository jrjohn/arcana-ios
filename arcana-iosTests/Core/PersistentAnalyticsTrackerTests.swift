//
//  PersistentAnalyticsTrackerTests.swift
//  arcana-iosTests
//
//  The README claims analytics events are persisted with SwiftData. These tests run the
//  real PersistentAnalyticsTracker (the one AppDependencies wires) against an in-memory
//  SwiftData store instead of the MockAnalyticsTracker used elsewhere.
//

import Testing
import Foundation
import SwiftData
@testable import arcana_ios

/// Containers must outlive the tracker's async main-actor writes (see OfflineFirstUserRepositoryTests).
@MainActor private var analyticsTestContainers: [ModelContainer] = []

@MainActor
private func makeTracker() throws -> PersistentAnalyticsTracker {
    let schema = Schema([AnalyticsEventEntity.self])
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: schema, configurations: [config])
    analyticsTestContainers.append(container)
    return PersistentAnalyticsTracker(modelContainer: container)
}

/// trackEvent/trackAppError save from a detached main-actor Task; poll until they land.
@MainActor
private func waitForCount(_ tracker: PersistentAnalyticsTracker, atLeast n: Int) async throws -> Int {
    for _ in 0..<100 {
        let count = try await tracker.getEventsCount()
        if count >= n { return count }
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    return try await tracker.getEventsCount()
}

@Suite("PersistentAnalyticsTracker - SwiftData persistence")
@MainActor
struct PersistentAnalyticsTrackerTests {

    @Test("tracked event is persisted with its session, category and params")
    func trackedEventIsPersisted() async throws {
        let tracker = try makeTracker()
        tracker.trackEvent(.userCreateClicked, params: ["source": "form"])

        #expect(try await waitForCount(tracker, atLeast: 1) == 1)
        let event = try #require(try await tracker.getAllEvents().first)
        #expect(event.eventName == AnalyticsEvent.userCreateClicked.rawValue)
        #expect(event.category == AnalyticsEvent.userCreateClicked.category)
        #expect(event.sessionId == tracker.sessionId)
        #expect(event.parameters["source"] == "form")
        #expect(event.isSynced == false)
    }

    @Test("trackScreen maps the screen name to a screen event")
    func trackScreenMapsToScreenEvent() async throws {
        let tracker = try makeTracker()
        tracker.trackScreen("UserListView")

        _ = try await waitForCount(tracker, atLeast: 1)
        let event = try #require(try await tracker.getAllEvents().first)
        #expect(event.eventName == AnalyticsEvent.screenUserListViewed.rawValue)
        #expect(event.parameters["screen_name"] == "UserListView")
    }

    @Test("errors are persisted as Error events with the error code")
    func errorsArePersisted() async throws {
        let tracker = try makeTracker()
        tracker.trackError(URLError(.notConnectedToInternet), context: ["screen": "list"])

        _ = try await waitForCount(tracker, atLeast: 1)
        let errors = try await tracker.getErrorEvents()
        #expect(errors.count == 1)
        #expect(errors.first?.category == "Error")
        #expect(errors.first?.parameters["error_code"] != nil)
        #expect(errors.first?.parameters["screen"] == "list")
    }

    @Test("markEventsSynced and clearAllEvents change the stored rows")
    func syncAndClear() async throws {
        let tracker = try makeTracker()
        tracker.trackEvent(.userCreateClicked)
        tracker.trackEvent(.userCreateSuccess)
        #expect(try await waitForCount(tracker, atLeast: 2) == 2)

        let ids = try await tracker.getAllEvents().map(\.id)
        try await tracker.markEventsSynced([ids[0]])
        let synced = try await tracker.getAllEvents().filter(\.isSynced)
        #expect(synced.map(\.id) == [ids[0]])

        try await tracker.clearAllEvents()
        #expect(try await tracker.getEventsCount() == 0)
    }

    @Test("a new session gets a new session id")
    func newSessionId() throws {
        let tracker = try makeTracker()
        let first = tracker.sessionId
        tracker.startNewSession()
        #expect(tracker.sessionId != first)
    }
}
