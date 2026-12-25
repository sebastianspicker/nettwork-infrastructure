import ContentSafety
import FeatureContracts
import NetworkModel
import SwiftUI
import WorkspaceChangeControl

struct WorkOrderDraftSelectionSection: View {
    @Bindable var model: OperationsFeatureViewModel
    @State private var pendingDeletion: ObjectID?

    var body: some View {
        if !model.stagedDrafts.isEmpty {
            Section("Planned changes") {
                ForEach(model.stagedDrafts, content: row)
            }
        }
    }

    /// Two buttons share the row, so both are borderless; otherwise a tap anywhere would trigger both.
    private func row(_ staged: WorkOrderDraft) -> some View {
        HStack {
            Button {
                model.selectStagedDraft(staged.id)
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(staged.title)
                        Text(staged.ticket.isEmpty ? "No ticket yet" : staged.ticket).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if staged.id == model.draft.id { Image(systemName: "checkmark.circle.fill") }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!model.canSelectStagedDraft)
            .accessibilityIdentifier("work-order.select-staged-draft")
            Button(role: .destructive) {
                pendingDeletion = staged.id
            } label: {
                Label("Delete \(staged.title)", systemImage: "trash").labelStyle(.iconOnly)
                    .frame(minWidth: NettworkSpacing.minimumControlSize, minHeight: NettworkSpacing.minimumControlSize)
            }
            .buttonStyle(.borderless)
            .disabled(!model.canDiscardStagedDraft(staged.id))
            .accessibilityIdentifier("work-order.delete-staged-draft")
            .confirmationDialog(
                "Delete this planned change?",
                isPresented: Binding(get: { pendingDeletion == staged.id }, set: { if !$0 { pendingDeletion = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete planned change", role: .destructive) { Task { await model.discardStagedDraft(staged.id) } }
                    .accessibilityIdentifier("work-order.delete-staged-draft.confirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("“\(staged.title)” is removed from this device. The documented network does not change.")
            }
        }
    }
}

struct WorkOrderDraftFieldsSection: View {
    @Bindable var model: OperationsFeatureViewModel

    var body: some View {
        Section("Draft") {
            Text("Describe the planned change and how to reverse it before validating the work order.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            if model.isBlankDraft {
                Text("Nothing is planned yet. Plan a change in Racks, IPAM or Templates, then select it here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            TextField("Work order title", text: $model.draft.title).accessibilityIdentifier("work-order.title")
            Picker("Change type", selection: $model.draft.kind) {
                Text("Connect").tag(WorkOrderKind.connect)
                Text("Disconnect").tag(WorkOrderKind.disconnect)
                Text("Move").tag(WorkOrderKind.move)
                Text("Device").tag(WorkOrderKind.device)
                Text("Hierarchy").tag(WorkOrderKind.hierarchy)
                Text("IPAM").tag(WorkOrderKind.ipam)
                Text("VLAN").tag(WorkOrderKind.vlan)
                Text("Floor plan").tag(WorkOrderKind.floorPlan)
            }
            TextField("Ticket", text: $model.draft.ticket).accessibilityIdentifier("work-order.ticket")
            TextField("Planned work and rollback notes", text: $model.draft.notes, axis: .vertical).lineLimit(3...8).accessibilityIdentifier("work-order.notes")
            LabeledContent("Affected resources", value: "\(model.draft.resourceKeys.count)")
            LabeledContent("Evidence items", value: "\(model.draft.evidence.count)")
        }
        .disabled(!model.canEditDraft || model.isBlankDraft)
    }
}

struct WorkOrderEvidenceSection: View {
    @Bindable var model: OperationsFeatureViewModel
    let prepareEvidence: () -> Void
    let evidenceAuthorization: () -> AuthorizedOperationContext?
    @Binding var pendingDiscard: WorkOrderEvidenceItem?

    var body: some View {
        Section("Evidence") {
            Button("Prepare evidence", action: prepareEvidence).disabled(!model.canPrepareEvidence || model.isLoadingPickedEvidence)
                .accessibilityIdentifier("work-order.prepare-evidence")
            if model.isLoadingPickedEvidence {
                ProgressView("Loading the chosen file")
            }
            Text("Evidence is checked and prepared before it is attached to this work order.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            ForEach(model.evidenceItems) { item in
                WorkOrderEvidenceRow(
                    model: model,
                    item: item,
                    evidenceAuthorization: evidenceAuthorization,
                    pendingDiscard: $pendingDiscard
                )
            }
        }
    }
}

private struct WorkOrderEvidenceRow: View {
    @Bindable var model: OperationsFeatureViewModel
    let item: WorkOrderEvidenceItem
    let evidenceAuthorization: () -> AuthorizedOperationContext?
    @Binding var pendingDiscard: WorkOrderEvidenceItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let evidence = item.prepared?.evidence {
                LabeledContent("Evidence hash", value: evidence.digest.hexadecimalString)
                    .font(.footnote.monospaced())
                    .accessibilityLabel("Evidence hash \(evidence.digest.hexadecimalString)")
                    .accessibilityIdentifier("work-order.evidence-hash")
            }
            WorkOrderEvidenceStatus(state: item.state)
            if item.prepared == nil, item.state != .preparing {
                Button("Dismiss") { model.dismissUnpreparedEvidence(itemID: item.id) }
                    .accessibilityIdentifier("work-order.dismiss-evidence")
            }
            if item.state.allowsEvidenceCleanup, model.reservation == nil, item.prepared != nil {
                Button("Discard evidence", role: .destructive) { pendingDiscard = item }.accessibilityIdentifier("work-order.cleanup-evidence")
            }
            if item.state.allowsEvidenceCleanup, model.reservation?.isConfirmedAndFresh == true, item.prepared != nil {
                Button("Retry evidence binding") {
                    Task { await model.bindPreparedEvidenceIfPossible(using: evidenceAuthorization) }
                }
                .accessibilityIdentifier("work-order.retry-evidence-binding")
            }
        }
    }
}

private struct WorkOrderEvidenceStatus: View {
    let state: WorkOrderEvidenceState

    var body: some View {
        Label(state.displayName, systemImage: state.symbolName)
            .foregroundStyle(state.tint)
            .accessibilityLabel("Evidence status: \(state.displayName)")
            .accessibilityIdentifier("work-order.evidence-status")
            .accessibilityValue(state.displayName)
    }
}

struct WorkOrderValidationSection: View {
    @Bindable var model: OperationsFeatureViewModel
    let authorization: OperationsAuthorization
    let evidenceAuthorization: () -> AuthorizedOperationContext?

    var body: some View {
        Section("Validation and reservation") {
            Text(
                "Synchronize first, validate the exact intent, then reserve the affected resources. Approval and execution remain locked until those checks finish."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            Button("Synchronize foreground") {
                Task { await model.synchronizeForeground(using: authorization) }
            }
            .keyboardShortcut("r", modifiers: [.command])
            .disabled(!model.canSynchronize)
            .accessibilityIdentifier("work-order.sync-foreground")
            WorkOrderSyncReceipt(receipt: model.syncReceipt)
            Button("Validate exact intent") {
                Task { await model.validate(using: authorization) }
            }
            .disabled(!model.canValidate)
            .accessibilityIdentifier("work-order.validate")
            WorkOrderValidationSummary(validation: model.validation)
            Button("Reserve resources") {
                Task { await model.reserve(using: authorization, evidenceAuthorization: evidenceAuthorization) }
            }
            .disabled(!model.canReserve || !authorization.permitsPrivilegedAction)
            .accessibilityIdentifier("work-order.reserve")
            WorkOrderReservationSummary(reservation: model.reservation, hasStarted: model.phase == .executing)
            if model.reservation?.isConfirmedAndFresh == false {
                Button("Refresh reservation confirmation") {
                    Task { await model.refreshReservation(using: authorization, evidenceAuthorization: evidenceAuthorization) }
                }
                .accessibilityIdentifier("work-order.refresh-reservation")
            }
        }
        WorkOrderReservationRecoverySection(model: model)
    }
}

private struct WorkOrderSyncReceipt: View {
    let receipt: SyncReceipt?
    var body: some View {
        if let receipt {
            LabeledContent("Sync queue", value: "\(receipt.queueDepth)")
            if let failure = receipt.failures.first {
                Label("\(failure.category.rawValue): \(failure.message)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(NettworkStatusRole.conflict.color)
            }
        }
    }
}

private struct WorkOrderValidationSummary: View {
    let validation: WorkOrderValidation
    var body: some View {
        if let digest = validation.exactIntentDigest {
            LabeledContent("Exact digest", value: String(digest.hexadecimalString.prefix(16)) + "…")
                .font(.footnote.monospaced())
                .accessibilityLabel("Exact intent digest \(digest.hexadecimalString)")
        }
        ForEach(validation.issues, id: \.self) {
            Label($0, systemImage: validation.isValid ? "checkmark.circle" : "exclamationmark.triangle")
                .foregroundStyle(
                    validation.isValid ? NettworkStatusRole.ready.color : NettworkStatusRole.conflict.color
                )
        }
    }
}

private struct WorkOrderReservationSummary: View {
    let reservation: WorkOrderReservationPresentation?
    /// Started work keeps its locks, so running out of time only matters before the start.
    let hasStarted: Bool
    var body: some View {
        if let reservation {
            // Redraws once when the reservation runs out.
            TimelineView(.explicit([.now, reservation.expiresAt])) { _ in
                status(reservation)
            }
        }
    }

    @ViewBuilder private func status(_ reservation: WorkOrderReservationPresentation) -> some View {
        switch reservation.confirmation {
        case .pending:
            Label("Reservation not confirmed yet", systemImage: "clock.badge.exclamationmark")
                .foregroundStyle(NettworkStatusRole.pending.color)
        case .confirmed where reservation.isConfirmedAndFresh:
            Label("Reservation confirmed until \(reservation.expiresAt.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.seal")
                .foregroundStyle(NettworkStatusRole.reserved.color)
        case .confirmed where hasStarted, .expired where hasStarted:
            Label("Reserved time is over. The resources stay locked for this order.", systemImage: "clock.badge.exclamationmark")
                .foregroundStyle(NettworkStatusRole.pending.color)
        case .confirmed, .expired:
            Label("Reservation expired. Release it, then reserve a fresh copy.", systemImage: "clock.badge.xmark")
                .foregroundStyle(NettworkStatusRole.conflict.color)
        case .rejected(let reason):
            Label(reason, systemImage: "xmark.octagon")
                .foregroundStyle(NettworkStatusRole.conflict.color)
        }
    }
}

private extension WorkOrderEvidenceState {
    var allowsEvidenceCleanup: Bool { self == .prepared || self == .awaitingAuthorization || failedMessage != nil }
    var failedMessage: String? { if case let .failed(message) = self { message } else { nil } }
    var displayName: String {
        switch self {
        case .preparing: "Preparing"
        case .prepared: "Prepared, attached when you reserve"
        case .awaitingAuthorization: "A current evidence authorization is required"
        case .binding: "Binding to the confirmed work order"
        case .bound: "Attached to the work order"
        case .cleaningUp: "Removing evidence"
        case .cancelled: "Preparation cancelled"
        case .failed(let message): message
        }
    }
    var symbolName: String {
        switch self {
        case .prepared, .awaitingAuthorization: "clock.badge.exclamationmark"
        case .binding, .cleaningUp, .preparing: "progress.indicator"
        case .bound: "checkmark.seal"
        case .cancelled: "xmark.circle"
        case .failed: "exclamationmark.triangle"
        }
    }
    var tint: Color {
        statusRole?.color ?? .secondary
    }

    var statusRole: NettworkStatusRole? {
        switch self {
        case .bound: .ready
        case .failed: .conflict
        case .cancelled: nil
        default: .pending
        }
    }
}
