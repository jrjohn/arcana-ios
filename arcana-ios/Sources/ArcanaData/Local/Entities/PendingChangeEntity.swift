//
//  PendingChangeEntity.swift
//  arcana-ios
//
//  Created by John on 2025/11/15.
//

import Foundation
import SwiftData

/// Tracks pending changes to be synced when network is available
///
/// Devices in the field hold rows of this entity. A new property must be optional or have a
/// default value: SwiftData then migrates the store by itself and the queue survives.
@Model
final class PendingChangeEntity {
    @Attribute(.unique) var id: String
    var userId: String
    var operation: String // "create", "update", "delete"
    var userDataJSON: String // Serialized User object
    var timestamp: Date
    var retryCount: Int
    var lastError: String?
    var refusal: String?

    init(change: PendingChange, userDataJSON: String) {
        self.id = change.id
        self.userId = change.userId
        self.operation = change.operation.rawValue
        self.userDataJSON = userDataJSON
        self.timestamp = change.timestamp
        self.retryCount = change.retryCount
        self.lastError = change.lastError
        self.refusal = change.refusal
    }

    func update(from change: PendingChange, userDataJSON: String) {
        userId = change.userId
        operation = change.operation.rawValue
        self.userDataJSON = userDataJSON
        timestamp = change.timestamp
        retryCount = change.retryCount
        lastError = change.lastError
        refusal = change.refusal
    }

    /// Convert to domain model
    func toPendingChange() -> PendingChange? {
        guard let user = try? JSONDecoder().decode(User.self, from: Data(userDataJSON.utf8)),
              let operation = PendingChangeOperation(rawValue: operation) else {
            return nil
        }

        return PendingChange(
            id: id,
            userId: userId,
            operation: operation,
            user: user,
            timestamp: timestamp,
            retryCount: retryCount,
            lastError: lastError,
            refusal: refusal
        )
    }
}
