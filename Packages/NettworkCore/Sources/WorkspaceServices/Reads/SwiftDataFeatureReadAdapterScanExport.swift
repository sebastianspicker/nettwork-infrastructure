import CloudSync
import ContentSafety
import CryptoKit
import FeatureContracts
import Foundation
import ImportExport
import NetworkModel
import OSLog
import Persistence
import WorkspaceChangeControl

extension SwiftDataFeatureReadAdapter {
    public func labels(in namespace: PersistenceNamespace, matching searchText: String, limit: Int) async throws -> PrivacySafeLabelPage {
        let projection = try await readProjection(in: namespace)
        let boundedLimit = min(max(limit, 1), PrivacySafeLabelValidator.maximumLabels)
        let search = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches =
            Self.labelCandidates(in: projection)
            .filter { !projection.hasPendingWork(for: .object($0.0)) && !projection.hasConflict(for: .object($0.0)) }
            .compactMap { objectID, assetCode -> PrivacySafeLabel? in
                let checkText = String(objectID.description.replacingOccurrences(of: "-", with: "").prefix(8)).uppercased()
                let label = PrivacySafeLabel(objectID: objectID, assetCode: assetCode, checkText: checkText)
                guard (try? PrivacySafeLabelValidator.validate(label)) != nil else { return nil }
                return label
            }
            .filter {
                search.isEmpty || $0.assetCode.value.localizedCaseInsensitiveContains(search)
                    || $0.checkText.localizedCaseInsensitiveContains(search)
            }
            .sorted {
                if $0.assetCode != $1.assetCode { return $0.assetCode < $1.assetCode }
                return $0.objectID < $1.objectID
            }
        return PrivacySafeLabelPage(labels: Array(matches.prefix(boundedLimit)), hasMore: matches.count > boundedLimit)
    }

    private static func labelCandidates(in projection: MirrorProjection) -> [(ObjectID, AssetCode)] {
        let topologyTombstones = Set(projection.topology.tombstones.map(\.id))
        let hierarchyTombstones = Set(projection.hierarchy.tombstones.map(\.id))
        return
            projection.topology.devices
            .filter { !topologyTombstones.contains($0.id) }
            .map { ($0.id, $0.assetCode) }
            + projection.topology.cables
            .filter { !topologyTombstones.contains($0.id) && $0.status != .planned }
            .map { ($0.id, $0.assetCode) }
            + projection.hierarchy.racks
            .filter { $0.deletedAt == nil && !hierarchyTombstones.contains($0.id) }
            .map { ($0.id, $0.assetCode) }
    }

    public func exportCSV(authorization: AuthorizedOperationContext) async throws -> CSVWorkspaceExportDocument {
        try await operationBoundary.perform(.workspaceExport, outputRecordCount: { $0.files.count }) {
            try await self.performCSVExport(authorization: authorization)
        }
    }

    private func performCSVExport(authorization: AuthorizedOperationContext) async throws -> CSVWorkspaceExportDocument {
        try await validateCSVExportAuthorization(authorization)
        let projection = try await completeCSVExportProjection()
        try Task.checkCancellation()
        let document = try CSVWorkspaceExporter.export(projection.csvWorkspaceExportProjection)
        try await validateCSVExportAuthorization(authorization)
        return document
    }

    public func validateCSVExportAuthorization(_ authorization: AuthorizedOperationContext) async throws {
        guard authorization.action == .exportCSV,
            authorization.actor.role == .administrator,
            authorization.account.sharePermission == .owner || authorization.account.sharePermission == .readWrite,
            authorization.validateCurrent(account: account),
            await currentAuthorizationContext.validateCurrent(authorization)
        else {
            throw ProductionAdapterError.invalidExportAuthorization
        }
    }

    func readProjection(in namespace: PersistenceNamespace) async throws -> MirrorProjection {
        guard namespace == account.namespace else { throw ProductionAdapterError.namespaceMismatch }
        let inputs = try await MirrorProjectionInputs(persistence: persistence, namespace: namespace)
        if let cached = projectionCache.reusable(for: inputs) { return cached }
        let records = try await boundedFeatureRecords(in: namespace)
        let projection = try MirrorProjection.quarantining(
            records: records, conflicts: inputs.conflicts, conflictResourceKeys: inputs.conflictResourceKeys, conflictCount: inputs.conflictCount,
            syncState: inputs.syncState
        )
        if projection.quarantinedRecordCount > 0 {
            Self.quarantineLog.warning("Skipped \(projection.quarantinedRecordCount, privacy: .public) unreadable mirror record(s) in a read projection.")
        }
        projectionCache = CachedMirrorProjection(inputs: inputs, projection: projection)
        return projection
    }

    private func boundedFeatureRecords(in namespace: PersistenceNamespace) async throws -> [LocalMirrorRecord] {
        do {
            return try await reader.records(in: namespace, recordTypes: MirrorProjection.featureRecordTypes, limitPerType: recordLimitPerType)
        } catch PersistenceStoreError.invalidReadLimit {
            throw ProductionAdapterError.mirrorRecordLimitExceeded(recordLimitPerType)
        }
    }

    private func completeCSVExportProjection() async throws -> MirrorProjection {
        // The typed SwiftData reader probes `limit + 1` and throws rather than
        // truncating, so this exact published table limit fails closed.
        let limitPerType = CSVImportLimits.maximumRowsPerTable
        let records = try await reader.records(in: account.namespace, recordTypes: MirrorProjection.csvExportRecordTypes, limitPerType: limitPerType)
        return try MirrorProjection(records: records, conflicts: [], conflictResourceKeys: [], conflictCount: 0, syncState: nil)
    }
}
