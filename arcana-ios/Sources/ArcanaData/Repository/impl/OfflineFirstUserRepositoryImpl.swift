//
//  OfflineFirstUserRepository.swift
//  arcana-ios
//
//  Created by John on 2025/11/15.
//

import Foundation
import LRUCache
import Combine

/// Offline-first repository implementation with caching and sync
///
/// Every write is stored together with a queued change and then sent from the queue, online or
/// offline. Users with an unsent change keep the local version until the server has it.
final class OfflineFirstUserRepositoryImpl: UserRepository {

    // MARK: - Dependencies
    private let localDataSource: UserLocalDao
    private let remoteDataSource: UserRemoteDao
    private let cache: LRUCache<String, User>
    private let analyticsTracker: AnalyticsTracker
    private let pendingChanges: PendingChangeDao

    // MARK: - Constants
    private let cacheCapacity = 100

    // MARK: - Offline Queue
    private var networkCancellable: AnyCancellable?
    private var sendTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private let firstRetryDelay: TimeInterval
    private var retryDelay: TimeInterval
    private var changeBeingSent: String?
    /// Server ids of users created on this device; screens may still hold the first id
    private var serverIds: [String: String] = [:]
    /// Errors of refused changes, for the caller that made the change
    private var refusalErrors: [String: AppError] = [:]
    private var isPagingLocally = false

    /// - Parameter connection: reports whether the device is online; the app uses `NetworkMonitor`
    init(
        localDataSource: UserLocalDao,
        remoteDataSource: UserRemoteDao,
        analyticsTracker: AnalyticsTracker,
        pendingChanges: PendingChangeDao,
        firstRetryDelay: TimeInterval = 30,
        connection: AnyPublisher<Bool, Never>? = nil
    ) {
        self.localDataSource = localDataSource
        self.remoteDataSource = remoteDataSource
        self.cache = LRUCache()
        self.cache.countLimit = cacheCapacity
        self.analyticsTracker = analyticsTracker
        self.pendingChanges = pendingChanges
        self.firstRetryDelay = firstRetryDelay
        self.retryDelay = firstRetryDelay

        // Start monitoring network connectivity
        setupNetworkMonitoring(connection)
    }
    
    // MARK: - UserRepository Implementation
    
    func getUsers() async throws -> [User] {
        // 1. Try cache first
        let cachedUsers = Array(cache.values)
        if !cachedUsers.isEmpty {
            analyticsTracker.trackEvent(.cacheHit, params: [
                "operation": "getUsers",
                "count": cachedUsers.count
            ])

            // Sync in background
            Task.detached { [weak self] in
                try? await self?.syncUsersInBackground()
            }

            return cachedUsers
        }

        analyticsTracker.trackEvent(.cacheMiss, params: ["operation": "getUsers"])

        // 2. Try local database
        do {
            let localUsers = try await localDataSource.getUsers()
            if !localUsers.isEmpty {
                // Update cache
                for user in localUsers {
                    cache.setValue(user, forKey: user.id)
                }

                // Sync in background
                Task.detached { [weak self] in
                    try? await self?.syncUsersInBackground()
                }

                return localUsers
            }
        } catch {
            // Log but don't fail - we'll try remote
            analyticsTracker.trackError(error, context: [
                "operation": "getUsers",
                "source": "local"
            ])
        }

        // 3. Fetch from remote
        return try await fetchUsersFromRemote()
    }

    func getUsers(page: Int, perPage: Int) async throws -> PaginatedResult<User> {
        if page == 1 {
            await processOfflineChanges()
        } else if isPagingLocally {
            return try await getLocalUsers(page: page, perPage: perPage)
        }

        // Fetch paginated data from remote
        do {
            let result = try await remoteDataSource.getUsers(page: page, perPage: perPage)
            isPagingLocally = false

            let items: [User]
            if page == 1 {
                // First page - replace all
                items = try await store(result.items)
            } else {
                // Subsequent pages - append
                items = withUnsentChanges(result.items)
                for user in items {
                    try? await localDataSource.updateUser(user)
                    cache.setValue(user, forKey: user.id)
                }
            }

            analyticsTracker.trackEvent(.pageLoaded, params: [
                "page": page,
                "per_page": perPage,
                "total_pages": result.totalPages
            ])

            return PaginatedResult(
                items: items,
                currentPage: result.currentPage,
                totalPages: result.totalPages,
                hasMore: result.hasMore
            )
        } catch {
            let appError = AppError.from(error)

            // Without a connection, show what this device has
            if case .networkError = appError, page == 1 {
                analyticsTracker.trackEvent(.offlineModeEnabled)
                isPagingLocally = true
                return try await getLocalUsers(page: page, perPage: perPage)
            }

            throw appError
        }
    }

    private func getLocalUsers(page: Int, perPage: Int) async throws -> PaginatedResult<User> {
        let localUsers = try await localDataSource.getUsers()
        return PaginatedResult(
            items: Array(localUsers.dropFirst((page - 1) * perPage).prefix(perPage)),
            currentPage: page,
            totalPages: (localUsers.count + perPage - 1) / perPage,
            hasMore: localUsers.count > page * perPage
        )
    }
    
    func getUser(id: String) async throws -> User {
        let id = serverIds[id] ?? id

        if unsentChanges().contains(where: { $0.userId == id && $0.operation == .delete }) {
            throw AppError.serverError(.E3002_NOT_FOUND, statusCode: 404, message: "User was deleted on this device")
        }

        // 1. Try cache first
        if let cachedUser = cache.value(forKey: id) {
            analyticsTracker.trackEvent(.cacheHit, params: [
                "operation": "getUser",
                "userId": id
            ])
            return cachedUser
        }

        analyticsTracker.trackEvent(.cacheMiss, params: [
            "operation": "getUser",
            "userId": id
        ])

        // 2. Try local database
        do {
            let localUser = try await localDataSource.getUser(id: id)
            cache.setValue(localUser, forKey: id)
            return localUser
        } catch {
            // If not found locally, try remote
            analyticsTracker.trackError(error, context: [
                "operation": "getUser",
                "source": "local",
                "userId": id
            ])
        }

        // 3. Fetch from remote
        let remoteUser = try await remoteDataSource.getUser(id: id)

        // Save to local and cache
        try await localDataSource.updateUser(remoteUser)
        cache.setValue(remoteUser, forKey: id)

        return remoteUser
    }
    
    func createUser(_ user: User) async throws -> User {
        try await write(.create, user)
    }
    
    func updateUser(_ user: User) async throws -> User {
        try await write(.update, user)
    }
    
    func deleteUser(_ user: User) async throws {
        _ = try await write(.delete, user)
    }
    
    func searchUsers(query: String) async throws -> [User] {
        // Search locally first
        let localResults = try await localDataSource.searchUsers(query: query)
        
        // Update cache
        for user in localResults {
            cache.setValue(user, forKey: user.id)
        }
        
        return localResults
    }
    
    func refreshUsers() async throws -> [User] {
        analyticsTracker.trackEvent(.syncStarted)
        
        // Clear cache
        cache.removeAll()
        analyticsTracker.trackEvent(.cacheCleared)
        
        // Fetch from remote
        await processOfflineChanges()
        return try await fetchUsersFromRemote()
    }
    
    // MARK: - Private Methods
    
    private func fetchUsersFromRemote() async throws -> [User] {
        do {
            let remoteUsers = try await remoteDataSource.getUsers()
            
            return try await store(remoteUsers)
        } catch {
            let appError = AppError.from(error)
            
            // If offline, try to use stale local data
            if case .networkError = appError {
                analyticsTracker.trackEvent(.offlineModeEnabled)
                
                let localUsers = try await localDataSource.getUsers()
                for user in localUsers {
                    cache.setValue(user, forKey: user.id)
                }
                return localUsers
            }
            
            throw appError
        }
    }
    
    private func syncUsersInBackground() async throws {
        do {
            await processOfflineChanges()
            let remoteUsers = try await store(remoteDataSource.getUsers())

            analyticsTracker.trackEvent(.backgroundSyncCompleted, params: [
                "count": remoteUsers.count
            ])
        } catch {
            analyticsTracker.trackError(error, context: ["operation": "backgroundSync"])
        }
    }

    // MARK: - Unsent Changes over Server Data

    /// What is left to send, one change per user
    private func unsentChanges() -> [PendingChange] {
        Self.merged((try? pendingChanges.getAll()) ?? [], except: nil).changes
    }

    /// Replace the local users by the server's, except those with unsent changes
    /// - Returns: `users` with the unsent changes and the users created on this device
    private func store(_ users: [User]) async throws -> [User] {
        let changes = unsentChanges()
        let listed = Set(users.map(\.id))
        let created = changes.filter { $0.operation == .create && !listed.contains($0.userId) }.map(\.user)
        let editedElsewhere = changes.filter { $0.operation == .update && !listed.contains($0.userId) }.map(\.user)
        let result = created + withUnsentChanges(users)

        try await localDataSource.saveUsers(result + editedElsewhere)
        for change in changes where change.operation == .delete {
            cache.removeValue(forKey: change.userId)
        }
        for user in result {
            cache.setValue(user, forKey: user.id)
        }
        return result
    }

    private func withUnsentChanges(_ users: [User]) -> [User] {
        let changes = Dictionary(unsentChanges().map { ($0.userId, $0) }, uniquingKeysWith: { $1 })
        return users.compactMap { user in
            guard let change = changes[user.id] else { return user }
            return change.operation == .delete ? nil : change.user
        }
    }

    // MARK: - Offline Queue Management

    /// Store the change on this device, then send it.
    /// - Throws: the server's refusal; the change is kept nevertheless.
    private func write(_ operation: PendingChangeOperation, _ user: User) async throws -> User {
        let user = user.withId(serverIds[user.id] ?? user.id)
        let change = PendingChange(
            id: UUID().uuidString,
            userId: user.id,
            operation: operation,
            user: user,
            timestamp: Date()
        )

        do {
            // The DAOs share one context: saving the user saves the queued change too
            try pendingChanges.put(change)
            switch operation {
            case .create: try await localDataSource.createUser(user)
            case .update: try await localDataSource.updateUser(user)
            case .delete: try await localDataSource.deleteUser(user)
            }
            try pendingChanges.save()
        } catch {
            pendingChanges.rollback()
            throw AppError.from(error)
        }
        if operation == .delete {
            cache.removeValue(forKey: user.id)
        } else {
            cache.setValue(user, forKey: user.id)
        }

        await processOfflineChanges()

        if let refusal = refusalErrors.removeValue(forKey: change.id) {
            throw refusal
        }
        if unsentChanges().contains(where: { $0.id == change.id }) {
            let params = ["operation": operation.rawValue, "userId": user.id]
            analyticsTracker.trackEvent(.offlineDataAccessed, params: params)
            analyticsTracker.trackEvent(.pendingChangesQueued, params: params)
        }
        return cache.value(forKey: serverIds[user.id] ?? user.id) ?? user
    }

    /// Setup network monitoring to auto-sync when connection is restored
    private func setupNetworkMonitoring(_ connection: AnyPublisher<Bool, Never>?) {
        Task { @MainActor in
            networkCancellable = (connection ?? NetworkMonitor.shared.$isConnected.eraseToAnyPublisher())
                .removeDuplicates()
                .sink { [weak self] isConnected in
                    if isConnected {
                        Task {
                            await self?.processOfflineChanges()
                        }
                    }
                }
        }
    }

    /// Send all pending offline changes. A call during a running pass waits for that pass,
    /// which also sends what was queued meanwhile.
    @MainActor
    @discardableResult
    func processOfflineChanges() async -> Bool {
        let task = sendTask ?? Task { await sendPendingChanges() }
        sendTask = task
        await task.value
        return true
    }

    private func sendPendingChanges() async {
        var failedUsers = Set<String>()
        var attempted = Set<String>()
        var isConnected = true

        while isConnected, let change = nextChange(except: failedUsers, attempted) {
            attempted.insert(change.id)
            changeBeingSent = change.id
            do {
                try await send(change)
                analyticsTracker.trackEvent(.syncCompleted, params: [
                    "operation": change.operation.rawValue,
                    "userId": change.userId
                ])
            } catch {
                let appError = AppError.from(error)
                keep(change, after: appError)
                if appError.isTemporary {
                    failedUsers.insert(change.userId)
                }
                if case .networkError = appError {
                    isConnected = false
                }
            }
            changeBeingSent = nil
        }

        mergePendingChanges()
        sendTask = nil
        scheduleRetry()
    }

    private func nextChange(except failedUsers: Set<String>, _ attempted: Set<String>) -> PendingChange? {
        mergePendingChanges()
        return unsentChanges().first {
            !$0.isRefused && !failedUsers.contains($0.userId) && !attempted.contains($0.id)
        }
    }

    private func send(_ change: PendingChange) async throws {
        switch change.operation {
        case .create:
            let createdUser = try await remoteDataSource.createUser(change.user)
            try await finish(change, with: createdUser)
        case .update:
            let updatedUser = try await remoteDataSource.updateUser(change.user)
            try await finish(change, with: updatedUser)
        case .delete:
            do {
                try await remoteDataSource.deleteUser(change.user)
            } catch let error where [404, 410].contains(AppError.from(error).statusCode) {
                // Already gone: that is what the user wanted
            }
            try await finish(change, with: nil)
        }
    }

    /// Take a delivered change off the queue and store the server's answer, unless the user has
    /// changed the same user again meanwhile
    private func finish(_ change: PendingChange, with answer: User?) async throws {
        try pendingChanges.remove(id: change.id)
        let newerChanges = try pendingChanges.getAll().filter { $0.userId == change.userId && $0.id != change.id }
        var localUser = newerChanges.isEmpty ? answer : nil

        if let answer, answer.id != change.userId {
            serverIds[change.userId] = answer.id
            for var newer in newerChanges {
                newer.userId = answer.id
                newer.user = newer.user.withId(answer.id)
                try pendingChanges.put(newer)
            }
            if let newest = newerChanges.last, newest.operation != .delete {
                localUser = newest.user.withId(answer.id)
            }
        }
        // Without this save a change that was sent would be sent again after a restart
        try pendingChanges.save()

        if let localUser {
            try await localDataSource.updateUser(localUser)
            cache.setValue(localUser, forKey: localUser.id)
        }
        if let answer, answer.id != change.userId {
            try await localDataSource.deleteUser(change.user)
            cache.removeValue(forKey: change.userId)
        }
    }

    /// Keep a change that was not delivered: for the next pass, or as refused for the user
    private func keep(_ change: PendingChange, after error: AppError) {
        var change = change
        change.retryCount += 1
        change.lastError = error.message
        if !error.isTemporary {
            change.refusal = error.statusCode.map { "HTTP \($0)" } ?? error.errorCode.code
            refusalErrors[change.id] = error
        }
        try? pendingChanges.put(change)
        try? pendingChanges.save()

        analyticsTracker.trackEvent(.syncFailed, params: [
            "operation": change.operation.rawValue,
            "userId": change.userId,
            "retry_count": change.retryCount,
            "error": error.errorCode.code
        ])
    }

    /// Replace several changes of one user by one with the same effect
    private func mergePendingChanges() {
        guard let all = try? pendingChanges.getAll() else { return }
        let (changes, obsolete) = Self.merged(all, except: changeBeingSent)
        guard !obsolete.isEmpty else { return }
        obsolete.forEach { try? pendingChanges.remove(id: $0) }
        changes.forEach { try? pendingChanges.put($0) }
        try? pendingChanges.save()
    }

    private static func merged(_ all: [PendingChange], except fixedId: String?) -> (changes: [PendingChange], obsolete: [String]) {
        var changes: [PendingChange] = []
        for change in all {
            if let index = changes.firstIndex(where: { $0.userId == change.userId && $0.id != fixedId }) {
                let merged = changes.remove(at: index).followed(by: change)
                if let merged { changes.insert(merged, at: index) }
            } else {
                changes.append(change)
            }
        }
        let kept = Set(changes.map(\.id))
        return (changes, all.map(\.id).filter { !kept.contains($0) })
    }

    /// A server that was down does not cause a "connected" event, so try again on a timer
    private func scheduleRetry() {
        retryTask?.cancel()
        guard unsentChanges().contains(where: { !$0.isRefused }) else {
            retryDelay = firstRetryDelay
            return
        }
        let delay = retryDelay
        retryDelay = min(delay * 2, firstRetryDelay * 10)
        retryTask = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(delay))) != nil else { return }
            // In a task of its own, so that scheduling the next retry does not cancel the request
            Task { await self?.processOfflineChanges() }
        }
    }

    /// Get count of pending changes
    @MainActor
    func getPendingChangesCount() -> Int? {
        unsentChanges().filter { !$0.isRefused }.count
    }

    @MainActor
    func getRefusedChanges() -> [PendingChange] {
        unsentChanges().filter(\.isRefused)
    }

    @MainActor
    func resendRefusedChanges() async {
        for var change in getRefusedChanges() {
            change.refusal = nil
            try? pendingChanges.put(change)
        }
        try? pendingChanges.save()
        await processOfflineChanges()
    }

    @MainActor
    func discardRefusedChanges() async {
        for change in getRefusedChanges() {
            try? pendingChanges.remove(id: change.id)
            try? pendingChanges.save()
            cache.removeValue(forKey: change.userId)

            var isGone = change.operation == .create
            if !isGone {
                do {
                    let user = try await remoteDataSource.getUser(id: change.userId)
                    try await localDataSource.updateUser(user)
                } catch {
                    // Otherwise the next list sync brings the server's version back
                    isGone = AppError.from(error).statusCode == 404
                }
            }
            if isGone {
                try? await localDataSource.deleteUser(change.user)
            }
        }
    }
}
