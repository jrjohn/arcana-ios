//
//  PendingChangeDao.swift
//  arcana-ios
//

import Foundation

/// Queue of changes the server does not have yet.
///
/// `put` and `remove` take effect with the next save of the shared `ModelContext`, so a user
/// row and its queued change reach the disk together.
protocol PendingChangeDao {
    /// Oldest first
    func getAll() throws -> [PendingChange]
    /// Insert the change, or replace the one with the same id
    func put(_ change: PendingChange) throws
    func remove(id: String) throws
    func save() throws
    func rollback()
}
