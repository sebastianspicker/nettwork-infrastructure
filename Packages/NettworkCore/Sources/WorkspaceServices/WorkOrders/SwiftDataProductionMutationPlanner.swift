import CloudSync
import FeatureContracts
import Foundation
import NetworkModel
import Persistence
import WorkspaceChangeControl

enum ProductionMutationPlannerError: Error, Equatable, Sendable {
    case namespaceMismatch
    case malformedMirrorRecord(ResourceKey)
    case missingTopologyObject(ResourceKey)
    case missingHierarchyObject(ResourceKey)
    case missingIPAMObject(ResourceKey)
    case staleIPAMRelationshipSet(ResourceKey)
    case invalidIPAMRelationshipSet(ResourceKey)
    case ipamRecordAlreadyExists(ResourceKey)
    case invalidIPAMCreation(ResourceKey)
    case missingFloorPlanAnchor(ResourceKey)
    case staleDeviceDecommission(ResourceKey)
    case legacyIntentRequiresReconciliation
    case invalidHierarchyOperation
    case unsupportedGenericDeviceOperation
    case duplicateMutation(ResourceKey)
    case missingMirrorPrecondition(ResourceKey)
    case duplicateAssetCode(AssetCode)
    case staleTemplate(ResourceKey)
}

/// Uses the lease-gated, verified mirror as the complete candidate snapshot.
/// The returned saves are still committed with exact CloudKit preconditions by
/// `ProductionFeatureMutationAuthority`; this planner is never an authority by
/// itself.
actor SwiftDataProductionMutationPlanner: ProductionDraftSemanticValidating, ProductionCompletionMaterializing {
    private let persistence: SwiftDataPersistenceStore
    private let account: AccountContext

    init(persistence: SwiftDataPersistenceStore, account: AccountContext) {
        self.persistence = persistence
        self.account = account
    }

    func issues(for draft: WorkOrderDraft, in namespace: PersistenceNamespace) async throws -> [String] {
        do {
            let material = try await plan(operations: draft.operations, workOrderID: draft.id, refusesDuplicateCodes: true, in: namespace)
            return completionRecordCount(material, draft: draft) <= AtomicCloudMutation.maximumBusinessRecordsPerOperation
                ? [] : ["This change is too large to complete in one step. Split it into smaller work orders."]
        } catch {
            return [(error as? any LocalizedError)?.errorDescription ?? "The planned change does not fit the current data. Sync and check it again."]
        }
    }

    func materializeCompletion(of workOrder: WorkOrder, at occurredAt: Date, in namespace: PersistenceNamespace) async throws -> ProductionMutationMaterial {
        try await plan(operations: workOrder.plannedOperations, workOrderID: workOrder.id, occurredAt: occurredAt, in: namespace)
    }

    /// What completion will write, counted the way completion counts it, so the limit shows before the physical work.
    private func completionRecordCount(_ material: ProductionMutationMaterial, draft: WorkOrderDraft) -> Int {
        let releasedLocks = draft.resourceKeys.count
        let dependencies = material.readOnlyDependencies.count { $0.resourceKey != sentinelKey }
        return material.saves.count + material.tombstones.count + releasedLocks + dependencies + draft.evidence.count + 4
    }

    private var sentinelKey: ResourceKey {
        AuthoritativeActivationMutation.bootstrapSentinelResourceKey(for: account.namespace.workspaceID)
    }

    /// Duplicate asset codes are refused only before reserving. At completion the hardware is already in place,
    /// and an order that cannot be completed would leave the records wrong.
    private func plan(
        operations: [PlannedWorkOperation], workOrderID: ObjectID, occurredAt: Date = .distantPast, refusesDuplicateCodes: Bool = false,
        in namespace: PersistenceNamespace
    ) async throws -> ProductionMutationMaterial {
        guard namespace == account.namespace else {
            throw ProductionMutationPlannerError.namespaceMismatch
        }
        let records = try await persistence.authoritativePlanningRecords(in: namespace)
        let inputs = try materializationInputs(from: records)
        var snapshot = try Snapshot(records: inputs.records)
        let assetCodesBefore = snapshot.assetCodes
        var changes = ChangeAccumulator(deletedAt: occurredAt, sourcePreconditions: inputs.preconditions, sourceAssertions: inputs.assertions)

        for (index, operation) in operations.enumerated() {
            try apply(operation, operationIndex: index, workOrderID: workOrderID, snapshot: &snapshot, changes: &changes)
        }
        try validate(snapshot)
        if refusesDuplicateCodes, let code = snapshot.assetCodes.firstNewDuplicate(since: assetCodesBefore) {
            throw ProductionMutationPlannerError.duplicateAssetCode(code)
        }
        return try changes.material()
    }
}
