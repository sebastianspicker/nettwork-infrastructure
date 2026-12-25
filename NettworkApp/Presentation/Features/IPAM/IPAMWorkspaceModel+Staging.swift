import FeatureContracts
import Foundation
import NetworkModel
import WorkspaceChangeControl

@MainActor
extension IPAMWorkspaceModel {
    @discardableResult
    func stage(_ request: IPAMWorkOrderRequest) async -> Bool {
        guard !isStaging else { return false }
        guard !request.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !request.ticketID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            state = .unavailable("Enter a title and a ticket first.")
            return false
        }
        isStaging = true
        defer { isStaging = false }
        do {
            let id = try await drafts.stage(request, in: account.namespace)
            stagedWorkOrderID = id
            await onStagedWorkOrder?(id)
            state = .pending("Added to Work Orders. Nothing is changed until the work order is completed.")
            return true
        } catch {
            state = StagingFailurePresentation.state(
                for: error,
                conflictMessage: "The VRF was changed in the meantime, or another work order uses the same records. Check the change and try again.")
            return false
        }
    }
}
