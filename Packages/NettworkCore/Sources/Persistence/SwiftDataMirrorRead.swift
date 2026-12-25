import Foundation
import NetworkModel
import SwiftData
import WorkspaceChangeControl

extension SwiftDataPersistenceStore {
    public func inventorySearchRecords(
        in namespace: PersistenceNamespace, kinds: Set<String>,
        siteID: ObjectID?, text: String, limit: Int
    ) throws -> [LocalInventorySearchRecord] {
        guard (1...50).contains(limit) else { throw PersistenceStoreError.invalidReadLimit }
        try validateActiveLease(for: namespace)
        let namespaceKey = PersistenceNamespaceKey.value(for: namespace)
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard needle.lengthOfBytes(using: .utf8) <= 1_024 else { throw PersistenceStoreError.invalidReadLimit }
        let requestedKinds =
            kinds.isEmpty
            ? ["site", "room", "rack", "device", "port", "cable", "address", "interface"]
            : kinds.sorted()
        let siteToken = siteID.map(LocalInventorySearchIndexModel.siteMembershipToken(for:))
        let records = try fetchInventorySearchRecords(
            kinds: requestedKinds, siteToken: siteToken, needle: needle, limit: limit, namespaceKey: namespaceKey, namespace: namespace)
        return records.sorted(by: inventorySearchRecordOrder).prefix(limit).map { $0 }
    }

    func fetchInventorySearchRecords(
        kinds: [String], siteToken: String?, needle: String, limit: Int,
        namespaceKey: String, namespace: PersistenceNamespace
    ) throws -> [LocalInventorySearchRecord] {
        var records: [LocalInventorySearchRecord] = []
        records.reserveCapacity(kinds.count * limit)
        for kind in kinds {
            let descriptor = inventorySearchDescriptor(kind: kind, siteToken: siteToken, needle: needle, namespaceKey: namespaceKey)
            var bounded = descriptor
            bounded.fetchLimit = limit
            records.append(contentsOf: try modelContext.fetch(bounded).map { try decodeInventorySearchRecord($0, namespace: namespace) })
        }
        return records
    }

    func inventorySearchDescriptor(kind: String, siteToken: String?, needle: String, namespaceKey: String) -> FetchDescriptor<LocalInventorySearchIndexModel> {
        switch (siteToken, needle.isEmpty) {
        case let (.some(token), false): return inventorySearchDescriptor(kind: kind, token: token, needle: needle, namespaceKey: namespaceKey)
        case let (.some(token), true): return inventorySearchDescriptor(kind: kind, token: token, namespaceKey: namespaceKey)
        case (.none, false): return inventorySearchDescriptor(kind: kind, needle: needle, namespaceKey: namespaceKey)
        case (.none, true): return inventorySearchDescriptor(kind: kind, namespaceKey: namespaceKey)
        }
    }

    func inventorySearchDescriptor(kind: String, token: String, needle: String, namespaceKey: String) -> FetchDescriptor<LocalInventorySearchIndexModel> {
        FetchDescriptor(
            predicate: #Predicate {
                $0.namespaceKey == namespaceKey && $0.kind == kind && $0.siteMembershipTokens.contains(token) && $0.searchText.contains(needle)
            },
            sortBy: [
                SortDescriptor(\.title),
                SortDescriptor(\.objectIDValue),
            ])
    }

    func inventorySearchDescriptor(kind: String, token: String, namespaceKey: String) -> FetchDescriptor<LocalInventorySearchIndexModel> {
        FetchDescriptor(
            predicate: #Predicate { $0.namespaceKey == namespaceKey && $0.kind == kind && $0.siteMembershipTokens.contains(token) },
            sortBy: [SortDescriptor(\.title), SortDescriptor(\.objectIDValue)])
    }

    func inventorySearchDescriptor(kind: String, needle: String, namespaceKey: String) -> FetchDescriptor<LocalInventorySearchIndexModel> {
        FetchDescriptor(
            predicate: #Predicate { $0.namespaceKey == namespaceKey && $0.kind == kind && $0.searchText.contains(needle) },
            sortBy: [SortDescriptor(\.title), SortDescriptor(\.objectIDValue)])
    }

    func inventorySearchDescriptor(kind: String, namespaceKey: String) -> FetchDescriptor<LocalInventorySearchIndexModel> {
        FetchDescriptor(
            predicate: #Predicate { $0.namespaceKey == namespaceKey && $0.kind == kind }, sortBy: [SortDescriptor(\.title), SortDescriptor(\.objectIDValue)])
    }

    func inventorySearchRecordOrder(_ lhs: LocalInventorySearchRecord, _ rhs: LocalInventorySearchRecord) -> Bool {
        let titleOrder = lhs.title.localizedStandardCompare(rhs.title)
        return titleOrder == .orderedSame ? lhs.objectID < rhs.objectID : titleOrder == .orderedAscending
    }

    /// Backfills a newly opened or migrated namespace from its already-
    /// verified mirror. The V8 node/edge/index/state replacement is one
    /// transaction, so no partial materialization is ever marked complete.
    public func materializeInventorySearchProjection(in namespace: PersistenceNamespace) throws {
        try transaction {
            try validateActiveLease(for: namespace)
            if try inventoryProjectionNeedsRepair(in: namespace) {
                try rebuildInventorySearchIndexLocked(in: namespace)
            }
        }
    }

    public func workspaceVisibilityState(in namespace: PersistenceNamespace) throws -> LocalWorkspaceVisibilityState {
        try persistedWorkspaceVisibilityState(in: namespace) ?? LocalWorkspaceVisibilityState(namespace: namespace, lifecycle: .empty(epoch: 0))
    }

    /// `nil` when no mirror batch has stored a visibility state yet.
    public func persistedWorkspaceVisibilityState(in namespace: PersistenceNamespace) throws -> LocalWorkspaceVisibilityState? {
        try validateActiveLease(for: namespace)
        let key = PersistenceNamespaceKey.value(for: namespace)
        guard let model = try workspaceVisibilityStateModel(matching: key) else { return nil }
        let state = try PersistenceCoding.decode(LocalWorkspaceVisibilityState.self, from: model.stateData)
        guard state.namespace == namespace else { throw PersistenceStoreError.malformedStoredValue("workspace visibility namespace") }
        return state
    }

    public func syncState(in namespace: PersistenceNamespace) throws -> LocalSyncState? {
        try validateActiveLease(for: namespace)
        let key = PersistenceNamespaceKey.value(for: namespace)
        guard let model = try syncStateModel(matching: key) else { return nil }
        let state = try PersistenceCoding.decode(LocalSyncState.self, from: model.stateData)
        guard state.namespace == namespace else { throw PersistenceStoreError.malformedStoredValue("sync state namespace") }
        return state
    }

    /// Idempotent per rejected record: a batch that is fetched again after a
    /// discarded sync attempt does not add a second copy of the same evidence.
    public func quarantine(_ record: LocalQuarantineRecord) throws {
        try transaction {
            try validateActiveLease(for: record.namespace)
            let model = try LocalQuarantineModel(record: record)
            if let existing = try quarantineModel(matching: model.storageKey) {
                // The evidence stays as first captured; the row only becomes open again.
                existing.capturedAt = max(existing.capturedAt, model.capturedAt)
            } else {
                modelContext.insert(model)
            }
        }
    }

    public func quarantinedRecords(in namespace: PersistenceNamespace) throws -> [LocalQuarantineRecord] {
        try validateActiveLease(for: namespace)
        let key = PersistenceNamespaceKey.value(for: namespace)
        return try quarantineModels(namespaceKey: key)
            .map { try PersistenceCoding.decode(LocalQuarantineRecord.self, from: $0.recordData) }
            .filter { $0.namespace == namespace }.sorted { $0.capturedAt < $1.capturedAt }
    }

    public func quarantinedRecords(in namespace: PersistenceNamespace, limit: Int) throws -> [LocalQuarantineRecord] {
        guard (1...10_000).contains(limit) else { throw PersistenceStoreError.invalidReadLimit }
        try validateActiveLease(for: namespace)
        let key = PersistenceNamespaceKey.value(for: namespace)
        var descriptor = FetchDescriptor<LocalQuarantineModel>(predicate: #Predicate { $0.namespaceKey == key })
        descriptor.fetchLimit = limit
        return try modelContext.fetch(descriptor)
            .map { try PersistenceCoding.decode(LocalQuarantineRecord.self, from: $0.recordData) }
            .filter { $0.namespace == namespace }.sorted { $0.capturedAt < $1.capturedAt }
    }

    /// Records rejected since the last batch that was applied. A batch is applied as a whole and the next fetch
    /// starts where the last applied one ended, so an applied batch settles every earlier rejection. The rows stay as evidence.
    public func openQuarantineCount(in namespace: PersistenceNamespace) throws -> Int {
        let appliedAt = try syncState(in: namespace)?.lastSuccessfulServerContact ?? .distantPast
        let key = PersistenceNamespaceKey.value(for: namespace)
        return try modelContext.fetchCount(
            FetchDescriptor<LocalQuarantineModel>(predicate: #Predicate { $0.namespaceKey == key && $0.capturedAt > appliedAt }))
    }

    // MARK: Read repositories
}
