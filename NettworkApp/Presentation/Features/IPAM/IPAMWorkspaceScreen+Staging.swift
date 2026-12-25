import FeatureContracts
import Foundation
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

extension IPAMWorkspaceScreen {
    func stageSelectedAddressAssignment() {
        guard let address = filteredAddresses.first(where: { $0.id == assignmentAddressID }),
            let interface = selectedAssignmentInterface
        else { return }
        Task {
            await model.stageAddressAssignment(
                address: address,
                interface: interface,
                action: assignmentAction,
                primaryAddressID: assignmentPrimaryAddressID
            )
        }
    }

    var workOrderDetails: some View {
        Section {
            if let vrf = model.selectedVRF {
                LabeledContent("VRF scope", value: "\(vrf.name)")
                Text("The changes below apply to this VRF.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Select a VRF first.").foregroundStyle(.secondary)
            }
            TextField("Work-order title", text: $model.draftTitle)
            TextField("Notes", text: $model.draftNotes, axis: .vertical)
                .lineLimit(2...4)
        } header: {
            Label("Work-order request", systemImage: "doc.text")
        } footer: {
            NettworkFooter("A title and a ticket are required. Each change has its own ticket field.")
        }
    }

    var membershipStaging: some View {
        Section {
            Picker("Interface", selection: $membershipInterfaceID) {
                Text("Select an interface").tag(ObjectID?.none)
                ForEach(filteredInterfaces) { interface in
                    Text("\(interface.deviceName) · \(interface.name) (\(interface.mode.rawValue))")
                        .tag(interface.id as ObjectID?)
                }
            }
            Picker("VLAN", selection: $membershipVLANID) {
                Text("Select a VLAN").tag(ObjectID?.none)
                ForEach(filteredVLANs) { vlan in
                    Text("\(vlan.groupName) · \(vlan.number) \(vlan.name)").tag(vlan.id as ObjectID?)
                }
            }
            if let interface = selectedMembershipInterface {
                membershipModeExplanation(interface)
            }
            Picker("VLAN action", selection: $membershipAction) {
                ForEach(VLANMembershipStagingAction.allCases) { action in
                    Text(action.rawValue).tag(action)
                }
            }
            IPAMTicketAndStatus(model: model, missing: missingMembershipDetail)
            Button("Add to work orders") {
                guard let interface = selectedMembershipInterface,
                    let vlan = filteredVLANs.first(where: { $0.id == membershipVLANID })
                else { return }
                Task { await model.stageVLANMembership(interface: interface, vlan: vlan, action: membershipAction) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(missingMembershipDetail != nil)
            .accessibilityHint("Nothing changes until the work order is completed.")
        } header: {
            Label("VLAN membership change", systemImage: "arrow.triangle.branch")
        } footer: {
            NettworkFooter("Nothing changes until the work order is completed.")
        }
    }

    private var missingMembershipDetail: String? {
        if model.selectedVRF == nil { return "Select a VRF first." }
        guard let interface = selectedMembershipInterface else { return "Select an interface first." }
        if interface.mode == .routed { return "A routed interface has no VLAN membership." }
        if membershipVLANID == nil { return "Select a VLAN first." }
        return model.missingRequestDetail
    }

    @ViewBuilder fileprivate func membershipModeExplanation(_ interface: LogicalInterfaceSnapshot) -> some View {
        switch interface.mode {
        case .access:
            Label(
                "Access interface: add or replace its one native VLAN membership. "
                    + "The interface mode does not change.",
                systemImage: "arrow.down.to.line"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        case .trunk:
            Label(
                "Trunk interface: add or remove a VLAN, or switch its one native VLAN. "
                    + "The other VLANs of this interface stay as they are.",
                systemImage: "arrow.triangle.branch"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        case .routed:
            Label("A routed interface has no access, trunk or native VLANs.", systemImage: "nosign")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    var filteredVRFs: [VRFSnapshot] {
        model.vrfs.filter { matches($0.name) || prefixes(in: $0).contains { matches($0.cidr, $0.name) } }
    }

    var filteredAddresses: [IPAMAddressSnapshot] {
        model.addresses.filter { matches($0.address, $0.interfaceName ?? "", $0.vlanName ?? "") }
    }

    var filteredVLANs: [VLANSnapshot] {
        model.vlans.filter { matches($0.groupName, $0.name, String($0.number)) }
    }

    var filteredInterfaces: [LogicalInterfaceSnapshot] {
        model.interfaces.filter { matches($0.deviceName, $0.name, $0.mode.rawValue, $0.vlanSummary, $0.physicalPortLabel ?? "") }
    }

    fileprivate var selectedMembershipInterface: LogicalInterfaceSnapshot? {
        filteredInterfaces.first { $0.id == membershipInterfaceID }
    }

    var selectedAssignmentInterface: LogicalInterfaceSnapshot? {
        filteredInterfaces.first { $0.id == assignmentInterfaceID }
    }

    var selectedAssignmentAddressID: String? {
        guard let address = filteredAddresses.first(where: { $0.id == assignmentAddressID }),
            case let .string(addressID) = address.resourceKey
        else { return nil }
        return addressID
    }

    func stagePrefixRemoval(_ prefix: IPAMPrefixSnapshot) {
        Task { await model.stagePrefixRemoval(prefix) }
    }

    var pendingPrefixRemovalDialog: Binding<Bool> {
        Binding(
            get: { pendingPrefixRemoval != nil },
            set: { if !$0 { pendingPrefixRemoval = nil } }
        )
    }

    func ipamStateStatus(_ state: InventoryPresentationState) -> String {
        switch state {
        case .loading: "Loading IPAM workspace state."
        case .ready: "IPAM workspace state is ready."
        case .empty: "No IPAM records are available. Create a VRF to start."
        case .offline(let message), .pending(let message), .conflict(let message),
            .quarantined(let message), .permissionDenied(let message), .unavailable(let message):
            message
        }
    }

    var groupedVLANs: [VLANGroupPresentation] {
        Dictionary(grouping: filteredVLANs, by: \.groupName)
            .map { VLANGroupPresentation(name: $0.key, vlans: $0.value.sorted { $0.number < $1.number }) }
            .sorted { $0.name < $1.name }
    }

    func prefixes(in vrf: VRFSnapshot) -> [IPAMPrefixSnapshot] {
        (model.prefixesByVRF[vrf.id] ?? []).filter { matches($0.cidr, $0.name, $0.reservedSummary) }
    }

    fileprivate func matches(_ values: String...) -> Bool {
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || values.contains { $0.localizedCaseInsensitiveContains(query) }
    }

    fileprivate func addressWorkflowState(_ address: IPAMAddressSnapshot) -> IPAMWorkflowState {
        if address.isConflicted { return .conflicting }
        if address.isPending { return .pending }
        if address.isPlanned { return .planned }
        return .authoritative
    }

    func workflowState(_ vlan: VLANSnapshot) -> IPAMWorkflowState {
        if vlan.isConflicted { return .conflicting }
        if vlan.isPending { return .pending }
        if vlan.isPlanned { return .planned }
        return .authoritative
    }

    func workflowState(_ interface: LogicalInterfaceSnapshot) -> IPAMWorkflowState {
        if interface.isConflicted { return .conflicting }
        if interface.isPending { return .pending }
        if interface.isPlanned { return .planned }
        return .authoritative
    }
}

struct IPAMWorkflowBadge: View {
    let state: IPAMWorkflowState

    var body: some View {
        Label(state.rawValue, systemImage: state.symbolName)
            .font(.caption2)
            .foregroundStyle(state.tint)
            .accessibilityLabel(state.rawValue)
    }
}

@ViewBuilder
func IPAMPresentationStateMessage(state: InventoryPresentationState) -> some View {
    switch state {
    case .loading, .ready:
        EmptyView()
    case .empty:
        ContentUnavailableView(
            "No IPAM records", systemImage: "network",
            description: Text(
                "No VRFs or prefixes are available in this workspace. "
                    + "Use New VRF to create the first one, then add prefixes, addresses and VLANs.")
        )
    case .pending(let message):
        Label(message, systemImage: IPAMWorkflowState.pending.symbolName)
            .foregroundStyle(IPAMWorkflowState.pending.tint)
    case .conflict(let message):
        Label(message, systemImage: IPAMWorkflowState.conflicting.symbolName)
            .foregroundStyle(IPAMWorkflowState.conflicting.tint)
    case .offline(let message), .unavailable(let message), .quarantined(let message), .permissionDenied(let message):
        Label(message, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.secondary)
    }
}
