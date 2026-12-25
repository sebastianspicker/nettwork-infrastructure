import FeatureContracts
import NetworkModel
import SwiftUI

struct TraceInspectionScreen: View {
    @Bindable var model: TraceInspectionModel
    let startPortID: ObjectID
    let onOpenObject: ((ObjectID) -> Void)?
    let statusAnnouncer: any AccessibilityStatusAnnouncing
    @State private var segmentToStage: TraceSegmentSnapshot?

    init(
        model: TraceInspectionModel,
        startPortID: ObjectID,
        onOpenObject: ((ObjectID) -> Void)? = nil,
        statusAnnouncer: any AccessibilityStatusAnnouncing = AccessibilityStatusAnnouncer()
    ) {
        self.model = model
        self.startPortID = startPortID
        self.onOpenObject = onOpenObject
        self.statusAnnouncer = statusAnnouncer
    }

    var body: some View {
        List {
            Section {
                Picker("Direction", selection: $model.direction) {
                    Text("From this port").tag(TraceDirection.forward)
                    Text("To this port").tag(TraceDirection.reverse)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("trace.direction")
                status
            }
            if let inspection = model.inspection, inspection.startPortID == startPortID {
                ForEach(inspection.branches) { branch in
                    Section(inspection.branches.count == 1 ? "Path" : "Path, \(branch.farEnd(from: startPortID)?.deviceName ?? "open end")") {
                        TraceCablePath(branch: branch, startPortID: startPortID, model: model, onOpenObject: onOpenObject) { segmentToStage = $0 }
                        ForEach(branch.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle") }
                    }
                }
                if !inspection.globalWarnings.isEmpty {
                    Section("Notes") { ForEach(inspection.globalWarnings, id: \.self) { Text($0) } }
                }
            }
        }
        .navigationTitle("Trace")
        .task(id: model.direction) { await model.load(startPortID: startPortID) }
        .refreshesWithWorkspace {
            // A screen further back loads its own path when it is shown again.
            if model.startPortID == startPortID { await model.load(startPortID: startPortID) }
        }
        .alert("Plan disconnect", isPresented: isConfirming, presenting: segmentToStage) { segment in
            TextField("Ticket", text: $model.draftTicket)
            TextField("Title (optional)", text: $model.draftTitle)
            TextField("Notes (optional)", text: $model.draftNotes)
            Button("Add to work orders") { Task { await model.stageWork(from: segment) } }
            Button("Cancel", role: .cancel) {}
        } message: { segment in
            Text("Adds a work order that disconnects cable \(segment.label). Nothing changes until it is completed. A ticket is required.")
        }
        .onChange(of: model.state) { statusAnnouncer.announce(statusDescription) }
        .onChange(of: model.actionFeedback) {
            if let message = model.actionFeedback?.message { statusAnnouncer.announce(message) }
        }
        .onChange(of: model.copiedIdentifier) { _, identifier in
            if identifier != nil { statusAnnouncer.announce("Identifier copied.") }
        }
    }

    private var isConfirming: Binding<Bool> {
        Binding(get: { segmentToStage != nil }, set: { if !$0 { segmentToStage = nil } })
    }

    @ViewBuilder
    private var status: some View {
        if model.state == .loading {
            NettworkLoadingState("Following the cable")
        } else {
            Label(statusDescription, systemImage: statusRole.symbolName)
                .foregroundStyle(statusRole.color)
                .accessibilityIdentifier("trace.status")
        }
        if let feedback = model.actionFeedback, let message = feedback.message {
            let role: NettworkStatusRole = if case .pending = feedback { .pending } else { .conflict }
            Label(message, systemImage: role.symbolName)
                .foregroundStyle(role.color)
                .accessibilityIdentifier("trace.action-feedback")
        }
    }

    private var statusRole: NettworkStatusRole {
        switch model.state {
        case .loading, .pending: .pending
        case .ready: .ready
        case .empty: .information
        case .conflict, .quarantined, .permissionDenied, .unavailable: .conflict
        case .offline: .offline
        }
    }

    private var statusDescription: String {
        switch model.state {
        case .loading: "Following the cable."
        case .ready: "No conflicts on this path."
        case .empty: "No path loaded."
        default: model.state.message ?? ""
        }
    }
}
