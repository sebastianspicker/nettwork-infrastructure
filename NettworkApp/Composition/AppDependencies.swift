import Foundation
import NetworkModel
import Observation
import WorkspaceChangeControl

/// Owns bootstrap and synchronization for one composed app runtime. The shell
/// only sees the Presentation-owned `shell` state injected into its environment.
@MainActor
@Observable
final class AppDependencies {
    let shell: WorkspaceShellState
    private(set) var lastSyncReceipt: SyncReceipt?
    private let bootstrapService: any AppBootstrapServing
    private var hasBootstrapped = false
    private var isSynchronizing = false

    var syncStatus: WorkspaceShellState.SyncStatus { shell.syncStatus }

    init(
        syncStatus: WorkspaceShellState.SyncStatus = .loading,
        features: AppFeatureRegistry,
        bootstrapService: any AppBootstrapServing,
        offersStartupRetry: Bool = false
    ) {
        shell = WorkspaceShellState(syncStatus: syncStatus, features: features, offersStartupRetry: offersStartupRetry)
        self.bootstrapService = bootstrapService
        shell.onSynchronizeRequest = { [weak self] in
            await self?.synchronizeForeground()
        }
    }

    convenience init(
        syncStatus: WorkspaceShellState.SyncStatus = .loading,
        bootstrapService: any AppBootstrapServing,
        offersStartupRetry: Bool = false
    ) {
        self.init(
            syncStatus: syncStatus, features: .unconfigured, bootstrapService: bootstrapService,
            offersStartupRetry: offersStartupRetry)
    }

    convenience init(syncStatus: WorkspaceShellState.SyncStatus = .loading) {
        self.init(
            syncStatus: syncStatus,
            features: .unconfigured,
            bootstrapService: UnconfiguredAppBootstrapService()
        )
    }

    func bootstrap() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        shell.syncStatus = .loading
        apply(await bootstrapService.start())
    }

    /// Manual and scene-activation requests share one in-flight sync; a request
    /// that arrives while one runs is dropped rather than queued.
    func synchronizeForeground() async {
        guard !isSynchronizing else { return }
        isSynchronizing = true
        defer { isSynchronizing = false }
        shell.syncStatus = .syncing
        apply(await bootstrapService.synchronizeForeground())
    }

    func shutdown() async {
        await bootstrapService.stop()
        hasBootstrapped = false
        lastSyncReceipt = nil
        shell.syncStatus = .offline(reason: "The account-scoped workspace is closed.")
    }

    private func apply(_ outcome: AppBootstrapOutcome) {
        switch outcome {
        case .ready(let receipt):
            adopt(receipt)
            shell.syncStatus = .ready
        case .attention(let receipt):
            adopt(receipt)
            shell.syncStatus = .attention(reason: receipt.failures.map(\.message).joined(separator: " "))
        case .offline(let reason):
            lastSyncReceipt = nil
            shell.syncStatus = .offline(reason: reason)
        }
    }

    private func adopt(_ receipt: SyncReceipt) {
        lastSyncReceipt = receipt
        if receipt.downloadedRecordCount > 0 { shell.workspaceDataChanged() }
    }
}
