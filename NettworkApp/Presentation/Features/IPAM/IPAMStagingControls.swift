import FeatureContracts
import SwiftUI

/// The ticket, the latest staging status and why the button below is disabled.
struct IPAMTicketAndStatus: View {
    @Bindable var model: IPAMWorkspaceModel
    let missing: String?

    var body: some View {
        TextField("Change ticket", text: $model.ticketID)
            .autocorrectionDisabled()
        if model.state != .empty {
            IPAMPresentationStateMessage(state: model.state)
        }
        if let missing {
            Text(missing).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

extension IPAMWorkspaceModel {
    /// What the work-order request itself still lacks.
    var missingRequestDetail: String? {
        if draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter a work-order title first." }
        if ticketID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Enter a change ticket first." }
        return nil
    }
}

enum IPAMAddressText {
    /// Assignments carry the record name "ip:<VRF>:<address>"; people read the address.
    static func address(inRecordName name: String) -> String {
        let parts = name.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        return parts.count == 3 && parts[0] == "ip" ? String(parts[2]) : name
    }
}
