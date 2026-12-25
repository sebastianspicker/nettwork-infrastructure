import Foundation
import NetworkModel
import SwiftData
import WorkspaceChangeControl

extension SwiftDataPersistenceStore {
    public func reconcileAttachmentEvidenceFromMirror(
        candidates: Set<ResourceKey> = [],
        namespace: PersistenceNamespace
    ) throws {
        try transaction {
            try validateActiveLease(for: namespace)
            guard !candidates.isEmpty else { return }
            // V9 repair callers supply only owner-index-derived binding keys.
            // This exact receipt projection supports prior-batch receipts and
            // deliberately avoids the legacy namespace mirror reconstruction.
            let exactRecords = try candidates.compactMap { try storedLocalMirror(for: $0, in: namespace) }
            try projectAttachmentEvidenceFromMirrorBatch(exactRecords, in: namespace)
        }
    }

    /// Runs inside `applyVerifiedMirrorBatch` after mirror/index replacement.
    /// Every receipt is an exact key lookup, so an evidence binding can refer
    /// to a prior batch without scanning the mirror. Any failure rolls back
    /// the mirror transaction rather than surfacing after Cloud acceptance.
    func projectAttachmentEvidenceFromMirrorBatch(
        _ records: [LocalMirrorRecord],
        in namespace: PersistenceNamespace
    ) throws {
        for record in records { try projectAttachmentEvidence(record, in: namespace) }
    }

    func projectAttachmentEvidence(_ record: LocalMirrorRecord, in namespace: PersistenceNamespace) throws {
        guard !record.isTombstone, record.recordType == WorkspaceRecordType.attachmentEvidenceBinding else { return }
        let binding = try attachmentEvidenceBinding(record)
        let receipt = try attachmentEvidenceReceipt(for: binding, in: namespace)
        try validateAttachment(for: binding, in: namespace)
        let metadata = try attachmentEvidenceMetadata(binding: binding, receipt: receipt, namespace: namespace)
        try storeAttachmentEvidence(metadata, attachmentID: binding.attachmentID, in: namespace)
        try removeAttachmentEvidenceReservation(binding.attachmentID, in: namespace)
    }

    func attachmentEvidenceBinding(_ record: LocalMirrorRecord) throws -> AttachmentEvidenceBindingRecord {
        guard let payload = record.payload else { throw PersistenceStoreError.invalidMirrorRecord(record.resourceKey) }
        let binding = try CanonicalJSONCoding.decode(AttachmentEvidenceBindingRecord.self, from: payload)
        guard binding.resourceKey == record.resourceKey else { throw PersistenceStoreError.invalidMirrorRecord(record.resourceKey) }
        return binding
    }

    func attachmentEvidenceReceipt(for binding: AttachmentEvidenceBindingRecord, in namespace: PersistenceNamespace) throws -> OperationReceipt {
        let key = ResourceKey.operationReceipt(operationID: binding.operationID)
        guard let record = try storedLocalMirror(for: key, in: namespace), !record.isTombstone, record.recordType == WorkspaceRecordType.operationReceipt,
            let payload = record.payload
        else { throw PersistenceStoreError.invalidReceipt(binding.operationID) }
        let receipt = try CanonicalJSONCoding.decode(OperationReceipt.self, from: payload)
        guard receipt.operationID == binding.operationID, receipt.intentDigest == binding.intentDigest, receipt.auditEventID == binding.auditEventID else {
            throw PersistenceStoreError.invalidReceipt(binding.operationID)
        }
        return receipt
    }

    func validateAttachment(for binding: AttachmentEvidenceBindingRecord, in namespace: PersistenceNamespace) throws {
        let key = PersistenceNamespaceKey.storageKey(namespace: namespace, identity: "attachment:\(binding.attachmentID.description)")
        guard let attachment = try attachmentModel(matching: key), attachment.contentType == binding.provenance.contentType,
            attachment.byteCount == binding.provenance.byteCount
        else { throw PersistenceStoreError.missingAttachment(binding.attachmentID) }
    }

    func attachmentEvidenceMetadata(binding: AttachmentEvidenceBindingRecord, receipt: OperationReceipt, namespace: PersistenceNamespace) throws
        -> AttachmentEvidenceMetadata
    {
        let provenance = try SanitizedAttachmentProvenance(
            domainSeparatedSHA256: binding.provenance.domainSeparatedSHA256, purpose: binding.provenance.purpose, contentType: binding.provenance.contentType,
            byteCount: binding.provenance.byteCount)
        return try AttachmentEvidenceMetadata(
            namespace: namespace, workOrderID: binding.workOrderID, attachmentID: binding.attachmentID, reservationID: binding.reservationID,
            provenance: provenance,
            evidence: binding.evidence, receipt: receipt, boundAt: binding.boundAt)
    }

    func storeAttachmentEvidence(_ metadata: AttachmentEvidenceMetadata, attachmentID: ObjectID, in namespace: PersistenceNamespace) throws {
        let key = attachmentEvidenceStorageKey(attachmentID: attachmentID, namespace: namespace)
        guard let existing = try attachmentEvidenceModel(matching: key) else {
            modelContext.insert(try LocalAttachmentEvidenceModel(metadata: metadata))
            return
        }
        guard try decodeAttachmentEvidence(existing, namespace: namespace) == metadata else {
            throw AttachmentEvidencePersistenceError.attachmentAlreadyBound(attachmentID)
        }
    }

    func removeAttachmentEvidenceReservation(_ attachmentID: ObjectID, in namespace: PersistenceNamespace) throws {
        let key = attachmentEvidenceReservationStorageKey(attachmentID: attachmentID, namespace: namespace)
        if let reservation = try attachmentEvidenceReservationModel(matching: key) { modelContext.delete(reservation) }
    }

    public func releaseAttachmentEvidenceReservation(id: ObjectID, namespace: PersistenceNamespace) throws {
        try transaction {
            try validateActiveLease(for: namespace)
            let models = try attachmentEvidenceReservationModels(namespaceKey: PersistenceNamespaceKey.value(for: namespace))
            guard let model = models.first(where: { $0.reservationID == id.description }) else { return }
            modelContext.delete(model)
        }
    }

    public func store(_ data: Data, contentType: String, namespace: PersistenceNamespace) async throws -> ObjectID {
        try validateActiveLease(for: namespace)
        let normalizedType = contentType.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedType.isEmpty else { throw PersistenceStoreError.invalidNamespace }
        let id = ObjectID()
        let relativePath = try await attachmentFiles.write(data, id: id, namespace: namespace)
        do {
            try transaction {
                try validateActiveLease(for: namespace)
                modelContext.insert(
                    LocalAttachmentModel(
                        id: id, namespace: namespace, contentType: normalizedType, relativePath: relativePath, byteCount: data.count, createdAt: .now))
            }
            return id
        } catch {
            try? await attachmentFiles.remove(relativePath: relativePath, id: id)
            throw error
        }
    }

    public func data(for id: ObjectID, namespace: PersistenceNamespace) async throws -> Data {
        try validateActiveLease(for: namespace)
        if try !isAttachmentVisible(id, in: namespace) { throw PersistenceStoreError.missingAttachment(id) }
        return try await readAttachmentFile(id: id, namespace: namespace)
    }

    /// An attachment that belongs to a mirror record is as visible as that record; any other attachment is visible.
    /// The owner index answers this without decoding the mirror. Only when it has no matching row are all records read.
    private func isAttachmentVisible(_ id: ObjectID, in namespace: PersistenceNamespace) throws -> Bool {
        if let owner = try mirrorAssetOwnerModel(assetID: id, namespace: namespace),
            let key = try? PersistenceCoding.decode(ResourceKey.self, from: owner.ownerKeyData),
            let record = try storedLocalMirror(for: key, in: namespace), record.recordAssetMetadata?.id == id
        {
            return try isVisibleToFeatureProjection(record, in: namespace)
        }
        let associatedRecords = try mirrorModels(namespaceKey: PersistenceNamespaceKey.value(for: namespace))
            .map { try decodeMirror($0, namespace: namespace) }
            .filter { $0.recordAssetMetadata?.id == id }
        return try associatedRecords.isEmpty || associatedRecords.contains { try isVisibleToFeatureProjection($0, in: namespace) }
    }

    /// Reads an attachment through the mirror record that references it, so the
    /// caller does not pay for a decode of the whole mirror to prove visibility.
    public func data(for id: ObjectID, referencedBy record: LocalMirrorRecord, namespace: PersistenceNamespace) async throws -> Data {
        try validateActiveLease(for: namespace)
        // The record must be the stored row, not a caller-built one, before it can prove visibility.
        guard record.namespace == namespace, record.recordAssetMetadata?.id == id, !record.isTombstone,
            let stored = try storedLocalMirror(for: record.resourceKey, in: namespace), stored.visibility == record.visibility,
            stored.isTombstone == record.isTombstone, stored.recordAssetMetadata == record.recordAssetMetadata,
            try isVisibleToFeatureProjection(record, in: namespace)
        else {
            throw PersistenceStoreError.missingAttachment(id)
        }
        return try await readAttachmentFile(id: id, namespace: namespace)
    }

    private func readAttachmentFile(id: ObjectID, namespace: PersistenceNamespace) async throws -> Data {
        let key = PersistenceNamespaceKey.storageKey(namespace: namespace, identity: "attachment:\(id.description)")
        guard let model = try attachmentModel(matching: key) else { throw PersistenceStoreError.missingAttachment(id) }
        let data = try await attachmentFiles.read(relativePath: model.relativePath, id: id, expectedByteCount: model.byteCount)
        try validateActiveLease(for: namespace)
        return data
    }

    public func remove(id: ObjectID, namespace: PersistenceNamespace) async throws {
        try validateActiveLease(for: namespace)
        let key = PersistenceNamespaceKey.storageKey(namespace: namespace, identity: "attachment:\(id.description)")
        guard let model = try attachmentModel(matching: key) else { throw PersistenceStoreError.missingAttachment(id) }
        let relativePath = model.relativePath
        try transaction {
            try validateActiveLease(for: namespace)
            modelContext.delete(model)
        }
        try await attachmentFiles.remove(relativePath: relativePath, id: id)
    }

    // MARK: MutationOutbox
}
