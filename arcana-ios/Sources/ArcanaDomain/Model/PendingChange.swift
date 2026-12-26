//
//  PendingChange.swift
//  arcana-ios
//

import Foundation

/// A change made on this device that the server does not have yet
struct PendingChange: Identifiable {
    let id: String
    var userId: String
    let operation: PendingChangeOperation
    var user: User
    let timestamp: Date
    var retryCount: Int = 0
    var lastError: String?
    /// Why the server refused the change, e.g. "HTTP 422". A refused change is not sent
    /// again until the user resends or edits it.
    var refusal: String?

    var isRefused: Bool { refusal != nil }

    /// One change with the effect of this one followed by `newer`; `nil` when nothing is left
    /// to send, because the user was created and deleted before the server heard of it.
    func followed(by newer: PendingChange) -> PendingChange? {
        if operation == .create && newer.operation == .delete { return nil }
        return PendingChange(
            id: newer.id,
            userId: userId,
            operation: operation == .create ? .create : newer.operation,
            user: newer.user,
            timestamp: timestamp,
            retryCount: newer.retryCount,
            lastError: newer.lastError,
            refusal: newer.refusal
        )
    }
}

/// Operations that can be queued for offline sync
enum PendingChangeOperation: String, Codable {
    case create
    case update
    case delete
}
