import CloudSync
import Foundation

/// Reports how much of its size limit the on-device record store uses, so a workspace that is
/// running out of room is visible before a save fails.
public struct LocalWorkspaceStorageSignals: PrivacySafeSyncTelemetryExternalSignalProviding {
    private let snapshot: URL

    public init(serverDirectory: URL) {
        snapshot = serverDirectory.appendingPathComponent(LocalWorkspaceRecordStoreFiles.snapshotFileName, isDirectory: false)
    }

    public func currentSignals() async -> PrivacySafeSyncTelemetryExternalSignals {
        // URL caches file sizes, so ask the file system.
        let attributes = try? FileManager.default.attributesOfItem(atPath: snapshot.path)
        guard let used = attributes?[.size] as? Int else { return .unavailable }
        let limit = LocalWorkspaceRecordStoreFiles.maximumSnapshotByteCount
        return PrivacySafeSyncTelemetryExternalSignals(quota: .reported(usedBytes: min(used, limit), limitBytes: limit))
    }
}
