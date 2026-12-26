//
//  PendingChangeDaoImpl.swift
//  arcana-ios
//

import Foundation
import SwiftData

/// SwiftData implementation of PendingChangeDao
final class PendingChangeDaoImpl: PendingChangeDao {

    private let modelContext: ModelContext

    /// - Parameter modelContext: the context `UserLocalDaoImpl` writes through (the main context)
    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func getAll() throws -> [PendingChange] {
        let descriptor = FetchDescriptor<PendingChangeEntity>(sortBy: [SortDescriptor(\.timestamp)])
        return try modelContext.fetch(descriptor).compactMap { $0.toPendingChange() }
    }

    func put(_ change: PendingChange) throws {
        let json = String(decoding: try JSONEncoder().encode(change.user), as: UTF8.self)
        if let entity = try entity(id: change.id) {
            entity.update(from: change, userDataJSON: json)
        } else {
            modelContext.insert(PendingChangeEntity(change: change, userDataJSON: json))
        }
    }

    func remove(id: String) throws {
        if let entity = try entity(id: id) {
            modelContext.delete(entity)
        }
    }

    func save() throws {
        try modelContext.save()
    }

    func rollback() {
        modelContext.rollback()
    }

    private func entity(id: String) throws -> PendingChangeEntity? {
        try modelContext.fetch(FetchDescriptor<PendingChangeEntity>(predicate: #Predicate { $0.id == id })).first
    }
}
