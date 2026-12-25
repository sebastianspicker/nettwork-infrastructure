import ContentSafety
import Foundation
import OSLog

extension ProductionRuntimeAssembly {
    /// Removes staging that an earlier app kill left behind. Only marked,
    /// expired items below the three roots are selected (see `StagingSweep`);
    /// archive restore operation directories hold a durable retry sidecar and
    /// are never swept. Failures are logged and never block launch.
    /// The first sweep of this process; later assemblies (account switches) only
    /// remove staging that already existed then, never this process's own work.
    private static let stagingSweepEpoch = Date()

    static func sweepStaleStaging(_ input: OrganizationInput, now: Date = Date()) {
        let storage = input.workspaceStorage
        // Evidence may wait a day for its reservation. Archive and audit leftovers are larger and nobody comes back for them.
        let transientLifetime = min(storage.attachmentStagingLifetime, 15 * 60)
        let roots: [(URL, StagingSweep.Layout, TimeInterval)] = [
            (storage.attachmentStagingDirectory, .filesInNamespaceDirectories, storage.attachmentStagingLifetime),
            (storage.archiveRestoreStagingDirectory.appendingPathComponent(".verification", isDirectory: true), .unitDirectories, transientLifetime),
            // Prepared-but-unpublished audit exports.
            (storage.auditPrivateDirectory, .unitDirectories, transientLifetime),
        ]
        let logger = Logger(subsystem: input.cloudWorkspace.telemetrySubsystem, category: "staging.sweep")
        for (root, layout, lifetime) in roots {
            let failures = StagingSweep.sweep(
                root: root, layout: layout, now: min(now, stagingSweepEpoch.addingTimeInterval(lifetime)), lifetime: lifetime,
                remove: { try FileManager.default.removeItem(at: $0) })
            for failure in failures {
                logger.error("Staging sweep could not remove an expired item: \(String(describing: failure), privacy: .public)")
            }
        }
    }
}
