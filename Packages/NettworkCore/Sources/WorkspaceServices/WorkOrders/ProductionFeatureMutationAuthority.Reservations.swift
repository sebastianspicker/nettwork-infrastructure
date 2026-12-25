import CloudSync
import CryptoKit
import FeatureContracts
import Foundation
import NetworkModel
import WorkspaceChangeControl

extension ProductionFeatureMutationAuthority {
    public func reserve(
        _ draft: WorkOrderDraft, authorization: OperationsAuthorization, in namespace: PersistenceNamespace
    ) async throws -> WorkOrderReservationPresentation {
        let trusted = try await sessionAuthorizer.authorizeMutation(
            namespace: namespace, presentation: authorization, requiresAdministrator: draft.operations.contains(where: \.requiresAdministrator))
        let issues = structuralIssues(for: draft) + (try await semanticValidator.issues(for: draft, in: namespace))
        guard issues.isEmpty else { throw ProductionFeatureMutationAuthorityError.invalidDraft(issues) }
        let material = try reservationMaterial(for: draft, trusted: trusted)
        if let resumed = try await resumedReservation(material, authorization: authorization, namespace: namespace) { return resumed }
        try await commitReservation(material, trusted: trusted, namespace: namespace)
        return try await acknowledgeReservation(material, authorization: authorization, namespace: namespace)
    }

    public func refreshReservation(
        _ reservation: WorkOrderReservationPresentation, authorization: OperationsAuthorization, in namespace: PersistenceNamespace
    ) async throws -> WorkOrderReservationPresentation {
        let trusted = try await authorize(authorization, namespace: namespace)
        let (workOrder, _) = try await exactWorkOrder(id: reservation.workOrderID, in: namespace)
        guard workOrder.reservation?.id == reservation.id,
            workOrder.intentDigest == reservation.exactIntentDigest,
            workOrder.reservation?.ownerID == trusted.actor.cloudKitUserRecordName,
            workOrder.reservation?.resourceKeys == reservation.resourceKeys
        else {
            throw ProductionFeatureMutationAuthorityError.invalidReservation
        }
        let confirmation: WorkOrderReservationPresentation.Confirmation
        if let acknowledgement = workOrder.reservation?.acknowledgedByCloudKit {
            guard acknowledgement.workspaceZone == namespace.workspaceZone,
                acknowledgement.cloudKitAccountRecordName == trusted.account.namespace.cloudKitAccountRecordName,
                acknowledgement.sessionGeneration == trusted.actor.sessionGeneration,
                acknowledgement.reservationID == reservation.id,
                acknowledgement.workOrderID == reservation.workOrderID,
                acknowledgement.ownerID == trusted.actor.cloudKitUserRecordName,
                acknowledgement.resourceKeys == reservation.resourceKeys,
                acknowledgement.intentDigest == reservation.exactIntentDigest,
                acknowledgement.expiresAt == reservation.expiresAt,
                !acknowledgement.systemFields.isEmpty,
                !acknowledgement.changeTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                acknowledgement.acknowledgedAt <= Date.now,
                acknowledgement.acknowledgedAt <= acknowledgement.expiresAt
            else {
                throw ProductionFeatureMutationAuthorityError.invalidReservation
            }
            try await sessionAuthorizer.revalidate(trusted)
            confirmation = Date.now < acknowledgement.expiresAt ? .confirmed : .expired
        } else {
            try await sessionAuthorizer.revalidate(trusted)
            confirmation = .pending
        }
        return presentation(for: workOrder, confirmation: confirmation)
    }

    public func requestApproval(for workOrderID: ObjectID, authorization: OperationsAuthorization, in namespace: PersistenceNamespace) async throws {
        let trusted = try await authorize(authorization, namespace: namespace)
        _ = try await commitTransition(
            workOrderID: workOrderID,
            namespace: namespace,
            trusted: trusted,
            phase: "approve",
            material: .init()
        ) { current, commitTrusted in
            try requireRole(for: current, commitTrusted)
            return try WorkOrderStateMachine.transition(
                current,
                to: .approved,
                context: .init(actorID: commitTrusted.actor.cloudKitUserRecordName, at: commitTrusted.actorSnapshot.capturedAt)
            )
        }
    }

    public func beginExecution(
        workOrderID: ObjectID, reservationID: ObjectID, intentDigest: IntentDigest, authorization: OperationsAuthorization, in namespace: PersistenceNamespace
    ) async throws {
        let trusted = try await authorize(authorization, namespace: namespace)
        _ = try await commitTransition(
            workOrderID: workOrderID,
            namespace: namespace,
            trusted: trusted,
            phase: "begin-execution",
            material: .init()
        ) { current, commitTrusted in
            try requireRole(for: current, commitTrusted)
            guard current.reservation?.id == reservationID,
                current.intentDigest == intentDigest,
                current.reservation?.acknowledgedByCloudKit != nil
            else {
                throw ProductionFeatureMutationAuthorityError.reservationNotAcknowledged
            }
            return try WorkOrderStateMachine.transition(
                current,
                to: .executing,
                context: .init(actorID: commitTrusted.actor.cloudKitUserRecordName, at: commitTrusted.actorSnapshot.capturedAt)
            )
        }
    }

    public func complete(workOrderID: ObjectID, evidence: [EvidenceHash], authorization: OperationsAuthorization, in namespace: PersistenceNamespace)
        async throws
    {
        let trusted = try await authorize(authorization, namespace: namespace)
        let (current, _) = try await exactWorkOrder(id: workOrderID, in: namespace)
        try validateCompletionEvidence(evidence, current: current)
        let material = try await completionTransitionMaterial(current: current, trusted: trusted, namespace: namespace)
        _ = try await commitTransition(
            workOrderID: workOrderID, namespace: namespace, trusted: trusted, phase: "complete", material: material
        ) { authoritative, commitTrusted in
            try requireRole(for: authoritative, commitTrusted)
            guard authoritative == current else {
                throw ProductionFeatureMutationAuthorityError.invalidReservation
            }
            return try WorkOrderStateMachine.transition(
                authoritative,
                to: .completed,
                context: .init(actorID: commitTrusted.actor.cloudKitUserRecordName, at: commitTrusted.actorSnapshot.capturedAt)
            )
        }
    }

    public func requestCancellation(
        workOrderID: ObjectID, reason: String, physicalStatus: CancellationPhysicalStatus, authorization: OperationsAuthorization,
        in namespace: PersistenceNamespace
    ) async throws -> WorkOrderReservationPresentation {
        let trusted = try await authorize(authorization, namespace: namespace)
        let (_, updated) = try await commitTransition(
            workOrderID: workOrderID,
            namespace: namespace,
            trusted: trusted,
            phase: "request-cancellation-\(digestString(reason))",
            material: .init()
        ) { current, commitTrusted in
            guard [.reserved, .approved, .executing].contains(current.status) else {
                throw ProductionFeatureMutationAuthorityError.invalidCancellationRequestState
            }
            // If the owner is away, an administrator can start the release. Nothing is released before it is resolved.
            guard let ownerID = current.reservation?.ownerID,
                ownerID == commitTrusted.actor.cloudKitUserRecordName || commitTrusted.actor.role == .administrator
            else {
                throw ProductionFeatureMutationAuthorityError.cancellationNotRequested
            }
            return try WorkOrderStateMachine.requestCancellation(
                current, reason: reason, by: commitTrusted.actor.cloudKitUserRecordName,
                physicalStatus: physicalStatus, at: commitTrusted.actorSnapshot.capturedAt
            )
        }
        guard updated.status == .cancellationRequested,
            updated.cancellationHistory.last?.id != nil
        else {
            throw ProductionFeatureMutationAuthorityError.cancellationNotRequested
        }
        return presentation(for: updated, confirmation: reservationConfirmation(of: updated))
    }

    public func resolveCancellation(
        workOrderID: ObjectID, reason: String, releaseAuthorization: CancellationReleaseAuthorization,
        authorization: OperationsAuthorization, in namespace: PersistenceNamespace
    ) async throws {
        let trusted = try await authorize(authorization, namespace: namespace)
        let (current, _) = try await exactWorkOrder(id: workOrderID, in: namespace)
        guard current.status == .cancellationRequested,
            current.cancellationHistory.last?.releaseAuthorization == nil
        else {
            throw ProductionFeatureMutationAuthorityError.cancellationNotRequested
        }
        try validateCancellationReleaseAuthorization(releaseAuthorization, workOrder: current, namespace: namespace, trusted: trusted)

        let lockTombstones = try ResourceReservationLockFactory.tombstones(for: current, deletedAt: trusted.actorSnapshot.capturedAt)
        var lockPreconditions: [ResourceKey: MutationPrecondition] = [:]
        for tombstone in lockTombstones {
            lockPreconditions[tombstone.resourceKey] = try await materializationPrecondition(for: tombstone.resourceKey, in: namespace)
        }

        _ = try await commitTransition(
            workOrderID: workOrderID,
            namespace: namespace,
            trusted: trusted,
            phase: "resolve-cancellation-\(digestString(reason))",
            material: .init(tombstones: lockTombstones, touchedPreconditions: lockPreconditions)
        ) { authoritative, commitTrusted in
            guard authoritative == current,
                authoritative.status == .cancellationRequested,
                authoritative.cancellationHistory.last?.releaseAuthorization == nil
            else {
                throw ProductionFeatureMutationAuthorityError.cancellationNotRequested
            }
            try validateCancellationReleaseAuthorization(
                releaseAuthorization,
                workOrder: authoritative,
                namespace: namespace,
                trusted: commitTrusted
            )
            return try WorkOrderStateMachine.resolveCancellation(
                authoritative, reason: reason,
                authorization: releaseAuthorization,
                at: commitTrusted.actorSnapshot.capturedAt
            )
        }
    }

    public func createCorrectiveWorkOrder(
        for reconciliationID: ObjectID, authorization: OperationsAuthorization, in namespace: PersistenceNamespace
    ) async throws -> ObjectID {
        let trusted = try await authorize(authorization, namespace: namespace)
        let draft = try await correctiveBuilder.correctiveDraft(for: reconciliationID, actorID: trusted.actor.cloudKitUserRecordName, in: namespace)
        try requireStructurallyValid(draft)
        try await sessionAuthorizer.revalidate(trusted)
        try await draftStore.store(draft, in: namespace)
        return draft.id
    }
}
