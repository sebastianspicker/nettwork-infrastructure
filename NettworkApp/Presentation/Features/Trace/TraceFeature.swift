import FeatureContracts
import Foundation
import NetworkModel
import Observation
import WorkspaceChangeControl

@MainActor
@Observable
final class TraceInspectionModel {
    private let service: any TraceInspecting
    private let account: AccountContext
    private let identifierCopier: (any TraceIdentifierCopying)?
    private let drafts: (any TopologyWorkOrderDrafting)?
    private let onStagedWorkOrder: ((ObjectID) async -> Void)?
    private var loadGeneration: UInt64 = 0
    var direction: TraceDirection = .forward
    private(set) var state: InventoryPresentationState = .empty
    private(set) var inspection: TraceInspectionSnapshot?
    private(set) var selectedNodeID: ObjectID?
    private(set) var copiedIdentifier: String?
    private(set) var stagedWorkOrderID: ObjectID?
    private(set) var stagedSegmentIDs: Set<String> = []
    /// The result of copying or planning. It never replaces the state of the trace itself.
    private(set) var actionFeedback: InventoryPresentationState?
    /// The port whose path is loaded. Several trace screens can be open at once and share this model.
    private(set) var startPortID: ObjectID?
    private(set) var isStaging = false
    var draftTitle = ""
    var draftTicket = ""
    var draftNotes = ""

    init(
        account: AccountContext,
        service: any TraceInspecting,
        identifierCopier: (any TraceIdentifierCopying)? = nil,
        drafts: (any TopologyWorkOrderDrafting)? = nil,
        onStagedWorkOrder: ((ObjectID) async -> Void)? = nil
    ) {
        self.account = account
        self.service = service
        self.identifierCopier = identifierCopier
        self.drafts = drafts
        self.onStagedWorkOrder = onStagedWorkOrder
    }
    func load(startPortID: ObjectID) async {
        guard !Task.isCancelled else { return }
        loadGeneration &+= 1
        let generation = loadGeneration
        let requestedDirection = direction
        if self.startPortID != startPortID { resetInput(for: startPortID) }
        state = .loading
        inspection = nil
        do {
            let result = try await service.inspect(
                startingAt: startPortID,
                direction: requestedDirection,
                in: account.namespace
            )
            guard generation == loadGeneration, !Task.isCancelled else { return }
            inspection = result
            // From here on the loaded segments say themselves whether work is planned on them.
            stagedSegmentIDs = []
            state = Self.state(of: result)
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            inspection = nil
            state = .offline("The path could not be loaded. Sync and try again.")
        }
    }

    private static func state(of result: TraceInspectionSnapshot) -> InventoryPresentationState {
        if result.hasConflict { return .conflict("This path has a conflict. Resolve it in Reconciliation.") }
        if result.hasPendingWork { return .pending("Work is planned on this path.") }
        if result.isStale { return .offline("This device has not synced yet, so the path may be out of date.") }
        return .ready
    }

    /// A ticket or note typed for one port must not end up on the work order of another.
    private func resetInput(for startPortID: ObjectID) {
        self.startPortID = startPortID
        draftTitle = ""
        draftTicket = ""
        draftNotes = ""
        selectedNodeID = nil
        copiedIdentifier = nil
        stagedSegmentIDs = []
        actionFeedback = nil
    }

    func select(_ node: TraceNodeSnapshot) {
        selectedNodeID = node.id
    }

    func copyIdentifier(_ identifier: String) async {
        guard let identifierCopier else {
            actionFeedback = .unavailable("Copying is not available here.")
            return
        }
        await identifierCopier.copy(identifier: identifier)
        copiedIdentifier = identifier
    }

    func stageWork(from segment: TraceSegmentSnapshot) async {
        guard !isStaging else { return }
        guard let seed = segment.workOrderRequest else {
            actionFeedback = .unavailable("This connection cannot be changed from here.")
            return
        }
        let title = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let ticket = draftTicket.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = draftNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ticket.isEmpty else {
            actionFeedback = .unavailable("Enter a ticket first.")
            return
        }
        guard let drafts else {
            actionFeedback = .unavailable("Work orders are not available here.")
            return
        }
        isStaging = true
        defer { isStaging = false }
        do {
            let request = TopologyWorkOrderRequest(
                title: title.isEmpty ? seed.title : title,
                ticket: ticket,
                notes: notes.isEmpty ? seed.notes : notes,
                action: seed.action,
                resourceKeys: seed.resourceKeys
            )
            let workOrderID = try await drafts.stage(request, in: account.namespace)
            stagedWorkOrderID = workOrderID
            stagedSegmentIDs.insert(segment.id)
            await onStagedWorkOrder?(workOrderID)
            actionFeedback = .pending("“\(request.title)” was added to Work Orders. Nothing is changed until it is completed.")
        } catch {
            actionFeedback = StagingFailurePresentation.state(
                for: error, conflictMessage: "Another work order already uses this cable or its ports.")
        }
    }
}
