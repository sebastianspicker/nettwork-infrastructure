import NetworkModel
import Observation
import SwiftUI

/// Builds the screens behind each shell route. Composition supplies the
/// implementation; the shell only asks for destinations.
@MainActor
protocol AppDestinationProviding: AnyObject {
    func destination(for section: AppSection) -> AnyView
    func destination(for objectID: ObjectID) -> AnyView
    func trace(from portID: ObjectID) -> AnyView
    func rack(containing objectID: ObjectID) -> AnyView
    func workbench(router: AppRouter) -> AnyView
}

/// View-facing workspace state that the shell reads from the environment.
/// Composition creates it, owns bootstrap, and publishes the sync status here;
/// the shell only displays that status and requests foreground synchronization.
@MainActor
@Observable
final class WorkspaceShellState {
    enum SyncStatus: Equatable {
        case loading
        case syncing
        case ready
        case attention(reason: String)
        case offline(reason: String)

        var title: String {
            switch self {
            case .loading:
                "Preparing workspace"
            case .syncing:
                "Synchronizing changes"
            case .ready:
                "Up to date"
            case .attention:
                "Sync needs attention"
            case .offline:
                "Offline workspace"
            }
        }

        var detail: String {
            switch self {
            case .loading:
                "Loading the workspace on this device."
            case .syncing:
                "Changes are being exchanged with the workspace."
            case .ready:
                "This device has the latest data."
            case .attention(let reason):
                reason
            case .offline(let reason):
                reason
            }
        }
    }

    var syncStatus: SyncStatus
    /// Changes whenever the data on this device changed, so open screens can load it again.
    private(set) var dataRevision = 0
    let features: any AppDestinationProviding
    /// True after a failed startup, when a foreground sync starts the workspace again.
    let offersStartupRetry: Bool
    @ObservationIgnored var onSynchronizeRequest: (@MainActor () async -> Void)?

    init(syncStatus: SyncStatus, features: any AppDestinationProviding, offersStartupRetry: Bool = false) {
        self.syncStatus = syncStatus
        self.features = features
        self.offersStartupRetry = offersStartupRetry
    }

    func workspaceDataChanged() { dataRevision += 1 }

    func synchronizeForeground() async {
        await onSynchronizeRequest?()
    }
}
