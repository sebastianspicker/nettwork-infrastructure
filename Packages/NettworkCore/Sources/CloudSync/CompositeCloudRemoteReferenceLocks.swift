import Foundation
import NetworkModel
import Persistence
import WorkspaceChangeControl

extension CompositeCloudRemoteReferenceValidator {
    /// An open work order holds its own locks, and a lock changes hands only after its order is finished.
    /// Deleting a lock is then safe to judge by the one order it names.
    func validateLockHolders(_ records: [VerifiedCloudRecord], state: CandidatePostState, snapshot: CloudRemoteMirrorSnapshot) throws {
        var current = snapshot.recordEnvelopesByResourceKey
        for verified in records { current[verified.envelope.resourceKey] = verified.envelope }
        let invalid = try records.map(\.envelope).filter { envelope in
            guard state.live.contains(envelope.resourceKey) else { return false }
            switch envelope.recordType {
            case CloudRecordNaming.workOrderRecordType: return try !holdsItsLocks(envelope, in: current)
            case CloudRecordNaming.reservationLockRecordType:
                return try takesLock(envelope, from: snapshot.recordEnvelopesByResourceKey[envelope.resourceKey], in: current)
            default: return false
            }
        }
        guard invalid.isEmpty else {
            throw CloudRemoteReferenceValidationError.invalidRecords(
                resourceKeys: Set(invalid.map(\.resourceKey)), reason: "an open work order does not hold its reservation locks")
        }
    }

    /// A finished order needs no lock.
    private func holdsItsLocks(_ order: CloudRecordEnvelope, in current: [ResourceKey: CloudRecordEnvelope]) throws -> Bool {
        try references(for: order).requiredLiveReferences.allSatisfy { key in
            try current[key].map { try lockHolder($0) == order.resourceKey } ?? false
        }
    }

    private func takesLock(_ lock: CloudRecordEnvelope, from stored: CloudRecordEnvelope?, in current: [ResourceKey: CloudRecordEnvelope]) throws -> Bool {
        guard let stored, !stored.isDeleted, let previous = try lockHolder(stored), try previous != lockHolder(lock), let order = current[previous] else {
            return false
        }
        return try !references(for: order).requiredLiveReferences.isEmpty
    }

    private func lockHolder(_ envelope: CloudRecordEnvelope) throws -> ResourceKey? {
        guard envelope.recordType == CloudRecordNaming.reservationLockRecordType else { return nil }
        return .object(try CloudDeterministicCoding.decode(ResourceReservationLock.self, from: envelope.payload).workOrderID)
    }
}
