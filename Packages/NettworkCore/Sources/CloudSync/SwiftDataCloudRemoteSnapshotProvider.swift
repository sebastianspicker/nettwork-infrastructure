import Foundation
import NetworkModel
import Persistence
import WorkspaceChangeControl

/// Builds a candidate-scoped view from V9 indexes. A generic protocol caller
/// receives an intentionally incomplete empty snapshot; production calls the
/// overload below with the actual candidate and therefore never enumerates a
/// mirror namespace during ordinary validation.
public struct SwiftDataCloudRemoteSnapshotProvider: CloudRemoteSnapshotProvider {
    /// Budgets for what a batch pulls in from the mirror. The batch itself is
    /// bounded by its transport, so its own records are not charged, and a
    /// large batch may reach as many stored records as it carries.
    private static func maximumRelationClosureKeys(for candidateCount: Int) -> Int { max(4_096, candidateCount) }
    private static func maximumRelationClosureEdges(for candidateCount: Int) -> Int { max(8_192, candidateCount * 4) }
    private let persistence: SwiftDataPersistenceStore
    private let extractor: CompositeCloudRemoteReferenceValidator

    public init(persistence: SwiftDataPersistenceStore, extractor: CompositeCloudRemoteReferenceValidator = .init()) {
        self.persistence = persistence
        self.extractor = extractor
    }

    public func snapshot(in namespace: PersistenceNamespace) async throws -> CloudRemoteMirrorSnapshot {
        _ = try await persistence.mirrorMaintenanceNeedsRepair(in: namespace)
        return CloudRemoteMirrorSnapshot(
            existingResourceKeys: [],
            tombstonedResourceKeys: [],
            hasCompleteReferenceIndex: false
        )
    }

    public func snapshot(
        candidate: [VerifiedCloudRecord], in namespace: PersistenceNamespace
    ) async throws -> CloudRemoteMirrorSnapshot {
        guard !(try await persistence.mirrorMaintenanceNeedsRepair(in: namespace)) else {
            return CloudRemoteMirrorSnapshot(
                existingResourceKeys: [],
                tombstonedResourceKeys: [],
                hasCompleteReferenceIndex: false
            )
        }
        var transferIDs = Set<ObjectID>()
        let required = try await closureKeys(candidate, namespace: namespace, transferIDs: &transferIDs)
        var records = try await persistence.storedLocalMirrors(for: required, in: namespace)
        let preverified = try await preverifiedActiveTransferIDs(candidate, stored: records, namespace: namespace)
        let verifying = activationTransferIDs(candidate, stored: records).subtracting(preverified)
        try await appendTransferMembers(verifying, to: &records, namespace: namespace)
        return try mirrorSnapshot(records, namespace: namespace, preverified: preverified)
    }

    /// Staged members stay hidden until activation, so a staging batch fetches
    /// only the sessions of the transfers its closure reached, never all members.
    private func closureKeys(_ candidate: [VerifiedCloudRecord], namespace: PersistenceNamespace, transferIDs: inout Set<ObjectID>) async throws -> Set<
        ResourceKey
    > {
        var keys = try await boundedRelationClosure(candidate: candidate, namespace: namespace, transferIDs: &transferIDs)
        keys.insert(AuthoritativeActivationMutation.bootstrapSentinelResourceKey(for: namespace.workspaceID))
        keys.formUnion(transferIDs.map(Self.sessionKey))
        guard keys.subtracting(candidate.map(\.envelope.resourceKey)).count <= Self.maximumRelationClosureKeys(for: candidate.count) else {
            throw CloudRemoteReferenceValidationError.invalidRecords(
                resourceKeys: Set(candidate.map(\.envelope.resourceKey)), reason: "candidate relation closure exceeds key limit")
        }
        return keys
    }

    private static func sessionKey(_ transferID: ObjectID) -> ResourceKey { .string("workspace-transfer-session:\(transferID.description)") }

    /// The stored active transfer whose digest mirror apply already verified
    /// (persisted `.active` for the stored sentinel's commit), unless this
    /// candidate rewrites the workspace record away from that commit.
    private func preverifiedActiveTransferIDs(
        _ candidate: [VerifiedCloudRecord], stored: [LocalMirrorRecord], namespace: PersistenceNamespace
    ) async throws -> Set<ObjectID> {
        let key = AuthoritativeActivationMutation.bootstrapSentinelResourceKey(for: namespace.workspaceID)
        guard let sentinel = stored.first(where: { $0.resourceKey == key }), !sentinel.isTombstone, let commit = sentinel.payload.flatMap(activeCommit),
            try await persistence.persistedWorkspaceVisibilityState(in: namespace)?.lifecycle == .active(commit: commit)
        else { return [] }
        let storedEnvelopes = Dictionary(stored.map { ($0.resourceKey, mirroredEnvelope($0, namespace: namespace)) }, uniquingKeysWith: { first, _ in first })
        let changed = CompositeCloudRemoteReferenceValidator.candidate(candidate.map(\.envelope), changesActivation: commit, stored: storedEnvelopes)
        return changed ? [] : [commit.transferID]
    }

    /// Every transfer an `.active` workspace record names, before or after the
    /// candidate: in practice the stored and the incoming activation.
    private func activationTransferIDs(_ candidate: [VerifiedCloudRecord], stored: [LocalMirrorRecord]) -> Set<ObjectID> {
        let incoming = candidate.map(\.envelope).filter { !$0.isDeleted && $0.recordType == CloudRecordNaming.workspaceRecordType }.map(\.payload)
        let persisted = stored.filter { !$0.isTombstone && $0.recordType == CloudRecordNaming.workspaceRecordType }.compactMap(\.payload)
        return Set((incoming + persisted).compactMap(activeCommit).map(\.transferID))
    }

    /// Activation needs the exact member set. Each transfer is bounded by
    /// `LocalMirrorMaintenanceLimits.maximumTransferMembersTotal`
    /// (`mirrorTransferMembers` throws above it), not by the closure budget.
    private func appendTransferMembers(_ transferIDs: Set<ObjectID>, to records: inout [LocalMirrorRecord], namespace: PersistenceNamespace) async throws {
        var keys = Set<ResourceKey>()
        for transferID in transferIDs {
            keys.insert(Self.sessionKey(transferID))
            keys.formUnion(try await persistence.mirrorTransferMembers(transferID: transferID, in: namespace).map(\.resourceKey))
        }
        keys.subtract(records.map(\.resourceKey))
        records.append(contentsOf: try await persistence.storedLocalMirrors(for: keys, in: namespace))
    }

    private func activeCommit(_ payload: Data) -> WorkspaceActivationCommit? {
        guard let workspace = try? CloudDeterministicCoding.decode(CloudWorkspaceRecord.self, from: payload), case let .active(commit) = workspace.lifecycle
        else { return nil }
        return commit
    }

    private func mirrorSnapshot(_ records: [LocalMirrorRecord], namespace: PersistenceNamespace, preverified: Set<ObjectID>) throws
        -> CloudRemoteMirrorSnapshot
    {
        var existing = Set<ResourceKey>()
        var tombstoned = Set<ResourceKey>()
        var references = [ResourceKey: Set<ResourceKey>]()
        var envelopes = [ResourceKey: CloudRecordEnvelope]()
        for record in records {
            existing.insert(record.resourceKey)
            let envelope = mirroredEnvelope(record, namespace: namespace)
            envelopes[record.resourceKey] = envelope
            if record.isTombstone {
                tombstoned.insert(record.resourceKey)
            } else {
                references[record.resourceKey] = try extractor.referencedResourceKeys(in: envelope)
            }
        }
        return CloudRemoteMirrorSnapshot(
            existingResourceKeys: existing, tombstonedResourceKeys: tombstoned, referencesByResourceKey: references, recordEnvelopesByResourceKey: envelopes,
            hasCompleteReferenceIndex: true, preverifiedActiveTransferIDs: preverified)
    }

    private func mirroredEnvelope(_ record: LocalMirrorRecord, namespace: PersistenceNamespace) -> CloudRecordEnvelope {
        CloudRecordEnvelope(
            recordName: CloudRecordNaming.recordName(for: record.resourceKey, workspaceID: namespace.workspaceID), resourceKey: record.resourceKey,
            workspaceID: namespace.workspaceID,
            recordType: cloudRecordType(for: record.recordType), schemaVersion: record.schemaVersion, payload: record.payload ?? Data(),
            visibility: record.visibility, systemFields: record.systemFields ?? Data(),
            changeTag: record.changeTag ?? "", isDeleted: record.isTombstone)
    }

    /// Bounded bidirectional closure for relationship validators. Every
    /// expansion is either an exact stored-row fetch, a forward extractor
    /// edge, or a V9 reverse-edge query. If we cannot prove closure within the
    /// budget, the snapshot stays unavailable and validation fails closed.
    ///
    /// Work orders come back to the same resources again and again. Orders and
    /// audit events that are only reached through a resource or its lock are
    /// loaded, because deletion checks look at them, but not followed further:
    /// otherwise every batch would walk through the whole history.
    private func boundedRelationClosure(
        candidate: [VerifiedCloudRecord], namespace: PersistenceNamespace,
        transferIDs: inout Set<ObjectID>
    ) async throws -> Set<ResourceKey> {
        let candidateEnvelopes = Dictionary(uniqueKeysWithValues: candidate.map { ($0.envelope.resourceKey, $0.envelope) })
        let hidden = try await hiddenStagedKeys(candidate, namespace: namespace)
        try await checkHiddenStaged(hidden, candidateEnvelopes: candidateEnvelopes, namespace: namespace, transferIDs: &transferIDs)
        let roots = Set(candidateEnvelopes.keys).subtracting(hidden)
        if roots.isEmpty { return hidden }
        var closure = roots.union(hidden)
        var walk = RelationWalk(roots: roots)
        var edgeVisits = 0
        while !walk.frontier.isEmpty {
            guard closure.subtracting(candidateEnvelopes.keys).count <= Self.maximumRelationClosureKeys(for: candidate.count) else {
                throw CloudRemoteReferenceValidationError.invalidRecords(resourceKeys: roots, reason: "candidate relation closure exceeds key limit")
            }
            let expansion = try await relationExpansion(
                walk: walk, candidateEnvelopes: candidateEnvelopes, namespace: namespace, edgeVisits: edgeVisits, transferIDs: &transferIDs)
            edgeVisits = expansion.edgeVisits
            walk.advance(by: expansion, closure: &closure)
        }
        return closure
    }

    /// Topology, hierarchy, IPAM and template records take part only in reference
    /// existence and deletion checks; the attachment, floor-plan and historical
    /// validators never trigger on them (floors bound by a floor-plan binding are
    /// the one structural case they need, see `reverseAnchors`).
    private static let structuralRecordTypes: Set<String> = [
        WorkspaceRecordType.location, WorkspaceRecordType.rack, WorkspaceRecordType.device, WorkspaceRecordType.deviceType,
        WorkspaceRecordType.module, WorkspaceRecordType.moduleTemplate, WorkspaceRecordType.port, WorkspaceRecordType.portTemplate,
        WorkspaceRecordType.cable, WorkspaceRecordType.internalLink, WorkspaceRecordType.topologyTombstone, WorkspaceRecordType.hierarchyTombstone,
        WorkspaceRecordType.workspaceHierarchy, WorkspaceRecordType.templatePlacementState, WorkspaceRecordType.rackPlacement,
        WorkspaceRecordType.floorPlanAnchor, WorkspaceRecordType.physicalTopology, WorkspaceRecordType.inventoryPortStateFact,
        WorkspaceRecordType.vrf, WorkspaceRecordType.prefix, WorkspaceRecordType.ipAddressRecord, WorkspaceRecordType.vlanGroup,
        WorkspaceRecordType.vlan, WorkspaceRecordType.interface, WorkspaceRecordType.ipAddressAssignment, WorkspaceRecordType.interfaceVLANMembership,
    ]

    /// Validation ignores candidates staged under a transfer that is neither
    /// active nor activated by this batch (`effectiveCandidate` filters them out).
    private func hiddenStagedKeys(_ candidate: [VerifiedCloudRecord], namespace: PersistenceNamespace) async throws -> Set<ResourceKey> {
        let sentinelKey = AuthoritativeActivationMutation.bootstrapSentinelResourceKey(for: namespace.workspaceID)
        var active = Set(
            candidate.map(\.envelope).filter { !$0.isDeleted && $0.recordType == CloudRecordNaming.workspaceRecordType }
                .compactMap { activeCommit($0.payload)?.transferID })
        if let sentinel = try await persistence.storedLocalMirrors(for: [sentinelKey], in: namespace).first, !sentinel.isTombstone,
            let commit = sentinel.payload.flatMap(activeCommit)
        {
            active.insert(commit.transferID)
        }
        let persisted = try await persistence.persistedWorkspaceVisibilityState(in: namespace)
        if case let .active(commit)? = persisted?.lifecycle { active.insert(commit.transferID) }
        return Set(
            candidate.compactMap { verified in
                guard case let .staged(transferID) = verified.envelope.visibility, !active.contains(transferID) else { return nil }
                return verified.envelope.resourceKey
            })
    }

    /// Hidden candidates are fetched, not expanded: they keep the immutable-evidence
    /// check and contribute their transfer session.
    private func checkHiddenStaged(
        _ hidden: Set<ResourceKey>, candidateEnvelopes: [ResourceKey: CloudRecordEnvelope], namespace: PersistenceNamespace,
        transferIDs: inout Set<ObjectID>
    ) async throws {
        guard !hidden.isEmpty else { return }
        let stored = try await persistence.storedLocalMirrors(for: hidden, in: namespace)
        let storedEnvelopes = Dictionary(uniqueKeysWithValues: stored.map { ($0.resourceKey, mirroredEnvelope($0, namespace: namespace)) })
        let merged = try mergedEnvelopes(storedEnvelopes, candidate: candidateEnvelopes, frontier: hidden)
        for key in hidden { if let envelope = merged[key] { collectTransferID(from: envelope, into: &transferIDs) } }
    }

    private func relationExpansion(
        walk: RelationWalk, candidateEnvelopes: [ResourceKey: CloudRecordEnvelope], namespace: PersistenceNamespace, edgeVisits: Int,
        transferIDs: inout Set<ObjectID>
    ) async throws -> RelationExpansion {
        let roots = walk.roots
        let stored = try await persistence.storedLocalMirrors(for: walk.frontier, in: namespace)
        let storedEnvelopes = Dictionary(uniqueKeysWithValues: stored.map { ($0.resourceKey, mirroredEnvelope($0, namespace: namespace)) })
        let envelopes = try mergedEnvelopes(storedEnvelopes, candidate: candidateEnvelopes, frontier: walk.frontier)
        let frontier = walk.frontier.filter { key in envelopes[key].map { walk.follows(key, recordType: $0.recordType) } ?? true }
        let relations = try relationEdges(frontier: frontier, stored: storedEnvelopes, merged: envelopes, transferIDs: &transferIDs)
        let maximumEdges = Self.maximumRelationClosureEdges(for: candidateEnvelopes.count)
        let remainingEdgeBudget = maximumEdges - edgeVisits - relations.forward.count
        guard remainingEdgeBudget > 0 else {
            throw CloudRemoteReferenceValidationError.invalidRecords(resourceKeys: roots, reason: "candidate relation closure exceeds edge limit")
        }
        let targets = reverseExpansionTargets(frontier: frontier, merged: envelopes)
        let resources = targets.filter { envelopes[$0].map { Self.structuralRecordTypes.contains($0.recordType) } ?? false }
            .union(relations.logicalDeletionTargets).union(relations.reverseAnchors)
        let related = try await persistence.mirrorReferenceSources(
            targeting: targets.subtracting(resources), remainingBudget: remainingEdgeBudget, in: namespace)
        let visited = edgeVisits + relations.forward.count + related.count
        let users = try await resourceUsers(resources, remainingBudget: maximumEdges - visited, roots: roots, namespace: namespace)
        let nextEdgeVisits = visited + users.count
        guard nextEdgeVisits <= maximumEdges else {
            throw CloudRemoteReferenceValidationError.invalidRecords(resourceKeys: roots, reason: "candidate relation closure exceeds edge limit")
        }
        return RelationExpansion(
            followed: frontier, edges: relations.forward.union(related), resourceEdges: users.union(relations.lockTargets), edgeVisits: nextEdgeVisits)
    }

    private func resourceUsers(
        _ resources: Set<ResourceKey>, remainingBudget: Int, roots: Set<ResourceKey>, namespace: PersistenceNamespace
    ) async throws -> Set<ResourceKey> {
        guard !resources.isEmpty else { return [] }
        guard remainingBudget > 0 else {
            throw CloudRemoteReferenceValidationError.invalidRecords(resourceKeys: roots, reason: "candidate relation closure exceeds edge limit")
        }
        return try await persistence.mirrorReferenceSources(targeting: resources, remainingBudget: remainingBudget, in: namespace)
    }

    private func mergedEnvelopes(_ stored: [ResourceKey: CloudRecordEnvelope], candidate: [ResourceKey: CloudRecordEnvelope], frontier: Set<ResourceKey>) throws
        -> [ResourceKey: CloudRecordEnvelope]
    {
        var merged = stored
        for (key, envelope) in candidate where frontier.contains(key) {
            if let old = stored[key] { try validateImmutableEvidence(old: old, replacement: envelope, key: key) }
            merged[key] = envelope
        }
        return merged
    }

    private func validateImmutableEvidence(old: CloudRecordEnvelope, replacement: CloudRecordEnvelope, key: ResourceKey) throws {
        let protectedTypes: Set<String> = [
            CloudRecordNaming.attachmentEvidenceBindingRecordType, CloudRecordNaming.attachmentEvidenceReservationReleaseRecordType,
        ]
        guard protectedTypes.contains(old.recordType) || protectedTypes.contains(replacement.recordType) else { return }
        let matches = [
            old.recordType == replacement.recordType, old.payload == replacement.payload, old.visibility == replacement.visibility,
            old.isDeleted == replacement.isDeleted,
        ]
        guard !matches.contains(false) else {
            throw CloudRemoteReferenceValidationError.invalidRecords(resourceKeys: [key], reason: "immutable attachment evidence record changed")
        }
    }

    /// Reverse edges are followed from every frontier record except a structural
    /// one that stays live: who references a site, rack or device type matters
    /// to no validator unless that record is deleted (deletions), and following
    /// them would pull in every sibling under a shared parent. Floors referenced
    /// by a floor-plan binding arrive as `reverseAnchors` (one binding per floor).
    /// Nobody but its own order needs a lock, and that one is named in the lock.
    private func reverseExpansionTargets(frontier: Set<ResourceKey>, merged: [ResourceKey: CloudRecordEnvelope]) -> Set<ResourceKey> {
        frontier.filter { key in
            guard let envelope = merged[key] else { return true }
            guard envelope.recordType != CloudRecordNaming.reservationLockRecordType else { return false }
            return envelope.isDeleted || !Self.structuralRecordTypes.contains(envelope.recordType)
        }
    }

    private func relationEdges(
        frontier: Set<ResourceKey>, stored: [ResourceKey: CloudRecordEnvelope], merged: [ResourceKey: CloudRecordEnvelope], transferIDs: inout Set<ObjectID>
    ) throws -> RelationEdges {
        var forward = Set<ResourceKey>()
        var lockTargets = Set<ResourceKey>()
        var logicalDeletionTargets = Set<ResourceKey>()
        var reverseAnchors = Set<ResourceKey>()
        for key in frontier {
            let versions = [stored[key], merged[key]].compactMap { $0 }
            for envelope in versions {
                let targets = try extractor.referencedResourceKeys(in: envelope)
                if envelope.recordType == CloudRecordNaming.reservationLockRecordType {
                    lockTargets.formUnion(targets)
                    continue
                }
                forward.formUnion(targets)
                if envelope.recordType == CloudRecordNaming.floorPlanAssetBindingRecordType { reverseAnchors.formUnion(targets) }
                logicalDeletionTargets.formUnion(try extractor.deletedResourceKeys(in: envelope))
                collectTransferID(from: envelope, into: &transferIDs)
            }
        }
        return RelationEdges(
            forward: forward, lockTargets: lockTargets, logicalDeletionTargets: logicalDeletionTargets, reverseAnchors: reverseAnchors)
    }

    private func collectTransferID(from envelope: CloudRecordEnvelope, into transferIDs: inout Set<ObjectID>) {
        if case let .staged(transferID) = envelope.visibility { transferIDs.insert(transferID) }
        guard envelope.recordType == CloudRecordNaming.workspaceRecordType, let commit = activeCommit(envelope.payload) else { return }
        transferIDs.insert(commit.transferID)
    }

    private func cloudRecordType(for persistedType: String) -> String {
        switch persistedType {
        case LocalRecordKind.physicalTopology: WorkspaceRecordType.physicalTopology
        case LocalRecordKind.workOrder: CloudRecordNaming.workOrderRecordType
        case LocalRecordKind.auditEvent: CloudRecordNaming.auditRecordType
        case LocalRecordKind.prefix: WorkspaceRecordType.prefix
        default: persistedType
        }
    }
}
