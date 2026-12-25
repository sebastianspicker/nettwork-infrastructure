import FeatureContracts
import SwiftUI

struct WorkOrderExecutionSection: View {
    @Bindable var model: OperationsFeatureViewModel
    let authorization: OperationsAuthorization
    @State private var isConfirmingCompletion = false

    var body: some View {
        Section("Approval and execution") {
            Text(
                "Request approval after reservation and start work while the reservation is current. "
                    + "Work that started in time can be completed later, with its evidence attached."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            Button("Request approval") {
                Task { await model.requestApproval(using: authorization) }
            }
            .disabled(!model.canRequestApproval || !authorization.permitsPrivilegedAction)
            .accessibilityIdentifier("work-order.request-approval")
            Button("Begin confirmed execution") {
                Task { await model.beginExecution(using: authorization) }
            }
            .keyboardShortcut(.return, modifiers: [.command])
            .disabled(!model.canExecute || !authorization.permitsPrivilegedAction)
            .accessibilityIdentifier("work-order.begin-execution")
            Button("Complete with evidence") { isConfirmingCompletion = true }
                .disabled(!model.canComplete || !authorization.permitsPrivilegedAction)
                .accessibilityIdentifier("work-order.complete")
                .confirmationDialog("Complete this work order?", isPresented: $isConfirmingCompletion, titleVisibility: .visible) {
                    Button("Complete work order") {
                        Task { await model.complete(using: authorization) }
                    }
                    .accessibilityIdentifier("work-order.complete.confirm")
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(completionSummary)
                }
            if model.hasUnboundPreparedEvidence {
                Label("Attach the prepared evidence before you start the work.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(NettworkStatusRole.pending.color)
                    .accessibilityIdentifier("work-order.evidence-unbound")
            }
        }
    }

    private var completionSummary: String {
        let ticket = model.draft.ticket.isEmpty ? "no ticket" : "ticket \(model.draft.ticket)"
        return "“\(model.draft.title)”, \(ticket), evidence files: \(model.draft.evidence.count). "
            + "Completing changes the documented connections."
    }
}

struct WorkOrderSafetySection: View {
    @Bindable var model: OperationsFeatureViewModel
    let authorization: OperationsAuthorization
    @Binding var showCancellation: Bool
    @Binding var showCancellationResolution: Bool
    var body: some View {
        Section("Safety") {
            Button("Request cancellation", role: .destructive) {
                showCancellation = true
            }
            .disabled(!model.canRequestCancellation || !authorization.permitsPrivilegedAction)
            .accessibilityIdentifier("work-order.request-cancellation")
            if model.canResolveCancellation {
                Button("Resolve cancellation", role: .destructive) {
                    showCancellationResolution = true
                }
                .disabled(!authorization.permitsPrivilegedAction)
                .accessibilityIdentifier("work-order.resolve-cancellation")
            }
            Text("Cancellation releases require separate authorized resolution. Pending work stays visibly pending until the service confirms it.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
