import FeatureContracts
import Foundation
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

extension IPAMWorkspaceScreen {
    var workflowLegend: some View {
        Section {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NettworkSpacing.standard) {
                    workflowLegendBadges
                }
                VStack(alignment: .leading, spacing: NettworkSpacing.xSmall) {
                    workflowLegendBadges
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("States: in use, reserved, planned, pending, and conflicting")
        } header: {
            Label("Record state", systemImage: "circle.lefthalf.filled")
        }
    }

    private var workflowLegendBadges: some View {
        ForEach(
            [
                IPAMWorkflowState.authoritative,
                .reserved,
                .planned,
                .pending,
                .conflicting,
            ], id: \.rawValue
        ) { state in
            IPAMWorkflowBadge(state: state)
        }
    }

    var prefixLayoutEditor: some View {
        PrefixLayoutEditorSection(model: model) { prefix in
            pendingPrefixRemoval = prefix
        }
        .accessibilityIdentifier("ipam.prefix-layout-editor")
    }

    @ViewBuilder var stagedWorkOrder: some View {
        if model.stagedWorkOrderID != nil {
            Section("Work order") {
                Label("Added to Work Orders. Nothing is changed until it is completed.", systemImage: IPAMWorkflowState.pending.symbolName)
                    .foregroundStyle(IPAMWorkflowState.pending.tint)
                    .accessibilityStatus(
                        "Work order added. Nothing is changed until it is completed.",
                        identifier: "ipam.staged-work-order-status"
                    )
            }
        }
    }

    var vrfHierarchy: some View {
        Section {
            // One list row per VRF and per prefix, so the list can load them lazily.
            ForEach(filteredVRFs) { vrf in
                let rows = prefixes(in: vrf)
                vrfRow(vrf, prefixCount: rows.count)
                ForEach(rows) { prefix in
                    prefixRow(prefix).padding(.leading, NettworkSpacing.standard)
                }
            }
        } header: {
            Label("VRF hierarchy", systemImage: "point.3.connected.trianglepath.dotted")
        } footer: {
            NettworkFooter("Select a VRF, then a prefix to see its addresses or change it.")
        }
    }

    private func vrfRow(_ vrf: VRFSnapshot, prefixCount: Int) -> some View {
        Button {
            model.selectVRF(vrf.id)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vrf.name).font(.headline)
                    Text("\(prefixCount) \(prefixCount == 1 ? "prefix" : "prefixes")")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                IPAMWorkflowBadge(state: vrf.workflowState)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(vrf.accessibilityDescription)
        .accessibilityAddTraits(model.selectedVRFID == vrf.id ? .isSelected : [])
    }

    private func prefixRow(_ prefix: IPAMPrefixSnapshot) -> some View {
        Button {
            Task { await model.selectPrefix(prefix.id) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(prefix.cidr).font(.subheadline.weight(.semibold))
                    ForEach(prefix.badges, id: \.rawValue) { IPAMWorkflowBadge(state: $0) }
                    Spacer()
                    Text("\(Int(prefix.utilization * 100))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                if !prefix.name.isEmpty {
                    Text(prefix.name).font(.footnote).foregroundStyle(.secondary)
                }
                ProgressView(value: min(max(prefix.utilization, 0), 1))
                    .accessibilityLabel("\(prefix.cidr) utilization")
                    .accessibilityValue("\(Int(prefix.utilization * 100)) percent")
                Text(prefix.reservedSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ipam.prefix.\(prefix.id.description)")
        .accessibilityLabel(prefix.accessibilityDescription)
    }

    @ViewBuilder var addressAssignment: some View {
        IPAMAddressAssignmentSection(
            model: model,
            addresses: filteredAddresses,
            interfaces: filteredInterfaces,
            selectedInterface: selectedAssignmentInterface,
            selectedAssignmentAddressID: selectedAssignmentAddressID,
            addressID: $assignmentAddressID,
            interfaceID: $assignmentInterfaceID,
            action: $assignmentAction,
            primaryAddressID: $assignmentPrimaryAddressID,
            stageAssignment: stageSelectedAddressAssignment
        )
    }

    var vlanAndInterfacePresentation: some View {
        Section {
            ForEach(groupedVLANs) { group in
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.name).font(.subheadline.weight(.semibold))
                    ForEach(group.vlans) { vlan in
                        HStack {
                            Text("\(vlan.number) \(vlan.name)")
                            Spacer()
                            IPAMWorkflowBadge(state: workflowState(vlan))
                        }
                    }
                }
                .accessibilityLabel("VLAN group \(group.name): \(group.vlans.map { "VLAN \($0.number) \($0.name)" }.joined(separator: ", "))")
            }
            ForEach(filteredInterfaces) { interface in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(interface.deviceName) · \(interface.name)").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(interface.mode.rawValue.capitalized).foregroundStyle(.secondary)
                        IPAMWorkflowBadge(state: workflowState(interface))
                    }
                    Text(interface.vlanSummary).font(.footnote).foregroundStyle(.secondary)
                    Label(interface.physicalPortLabel.map { "Physical port link: \($0)" } ?? "No physical port link", systemImage: "cable.connector")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("ipam.interface.\(interface.id.description)")
            }
        } header: {
            Label("VLAN groups and interfaces", systemImage: "cable.connector")
        }
    }
}

private struct PrefixLayoutEditorSection: View {
    @Bindable var model: IPAMWorkspaceModel
    let requestRemoval: (IPAMPrefixSnapshot) -> Void

    var body: some View {
        Section {
            editorContent
        } header: {
            Label("Prefix layout change", systemImage: "point.3.connected.trianglepath.dotted")
        } footer: {
            NettworkFooter("Nothing changes until the work order is completed.")
        }
    }

    @ViewBuilder
    private var editorContent: some View {
        if let vrf = model.selectedVRF {
            PrefixLayoutContext(vrf: vrf, beginNewPrefix: model.beginNewPrefix)
            if model.prefixEditorID != nil {
                PrefixLayoutFields(model: model, requestRemoval: requestRemoval)
            } else {
                Text("Select a prefix above to edit it, or start a new one.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let explanation = model.validationExplanation {
                Text(explanation).font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            Text("Select a VRF before editing its prefix layout.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct PrefixLayoutContext: View {
    let vrf: VRFSnapshot
    let beginNewPrefix: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NettworkSpacing.standard) {
                summary
                Spacer()
                newPrefixButton
            }
            VStack(alignment: .leading, spacing: NettworkSpacing.small) {
                summary
                newPrefixButton
            }
        }
    }

    private var summary: some View {
        Text("Prefixes in \(vrf.name)")
    }

    private var newPrefixButton: some View {
        Button("New prefix", action: beginNewPrefix)
            .buttonStyle(.bordered)
    }
}

private struct PrefixLayoutFields: View {
    @Bindable var model: IPAMWorkspaceModel
    let requestRemoval: (IPAMPrefixSnapshot) -> Void

    var body: some View {
        TextField("Canonical CIDR", text: $model.prefixCIDR)
            #if os(iOS)
                .textInputAutocapitalization(.never)
            #endif
            .autocorrectionDisabled()
        TextField("Prefix name", text: $model.prefixName)
        TextField("Reserved ranges: start-end, …", text: $model.reservedRanges)
            #if os(iOS)
                .textInputAutocapitalization(.never)
            #endif
            .autocorrectionDisabled()
        IPAMTicketAndStatus(model: model, missing: model.missingRequestDetail)
        HStack {
            Button("Add change to work orders") {
                Task { await model.stagePrefixLayout() }
            }
            .buttonStyle(.borderedProminent)
            Button("Add removal to work orders", role: .destructive) {
                if let prefix = model.selectedPrefix {
                    requestRemoval(prefix)
                }
            }
            .buttonStyle(.bordered)
            .disabled(model.selectedPrefix == nil)
            .accessibilityIdentifier("ipam.prefix-removal.initiate")
        }
        .disabled(model.missingRequestDetail != nil)
    }
}
