import Foundation
import NetworkModel
import WorkspaceChangeControl

#if canImport(CloudKit)
    @preconcurrency import CloudKit
#endif

/// Reads the fields of a fetched CloudKit record.
enum CloudKitFetchedRecordDecoding {
    /// Records written before the field existed are live. A field that cannot be read is an error, because a
    /// staged import must never show up as finished data.
    static func visibility(_ field: Any?) -> WorkspaceRecordVisibility? {
        guard let field else { return .live }
        guard let data = field as? Data else { return nil }
        return try? CloudDeterministicCoding.decode(WorkspaceRecordVisibility.self, from: data)
    }
}

#if canImport(CloudKit)
    extension CloudKitFetchedRecordDecoding {
        /// The metadata field is a compact record-bound capability, not an
        /// independently fetched object. Its bounded CKAsset bytes are converted
        /// to immutable transport data only after the declared SHA-256 matches.
        struct AssetSource {
            let metadata: CloudRecordAssetMetadata
            let url: URL
        }

        static func assetSource(from record: CKRecord, resourceKey: ResourceKey, isDeleted: Bool) throws -> AssetSource? {
            let encodedMetadata = record[CloudKitProductionBoundary.assetMetadataFieldName] as? Data
            guard let encodedMetadata else { return nil }
            guard !isDeleted,
                let metadata = try? CloudDeterministicCoding.decode(CloudRecordAssetMetadata.self, from: encodedMetadata),
                let asset = record[metadata.fieldName] as? CKAsset, let url = asset.fileURL
            else {
                throw CloudKitSyncEngineBatchSourceError.invalidRemoteAsset(resourceKey)
            }
            return AssetSource(metadata: metadata, url: url)
        }

        static func assetDescriptor(from source: AssetSource) throws -> CloudRecordAssetDescriptor {
            let durable = try CloudRecordAssetDescriptor(metadata: source.metadata, storage: .durableFile(source.url))
            let bytes = try durable.validatedBytes()
            return try CloudRecordAssetDescriptor(metadata: source.metadata, storage: .inline(bytes))
        }
    }
#endif
