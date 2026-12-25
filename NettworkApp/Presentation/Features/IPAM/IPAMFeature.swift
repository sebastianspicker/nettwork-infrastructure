import FeatureContracts
import Foundation
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

struct IPAMWorkspaceScreen: View {
    @Bindable var model: IPAMWorkspaceModel
    let focusedObject: InventorySearchResult?
    let showsPageHeader: Bool

    @State var assignmentAddressID: ObjectID?
    @State var assignmentInterfaceID: ObjectID?
    @State var assignmentAction: AddressAssignmentStagingAction = .makePrimary
    @State var assignmentPrimaryAddressID: String?
    @State var membershipInterfaceID: ObjectID?
    @State var membershipVLANID: ObjectID?
    @State var membershipAction: VLANMembershipStagingAction = .add
    @State var pendingPrefixRemoval: IPAMPrefixSnapshot?
    @State var creationSheet: IPAMRecordCreationKind?
    let statusAnnouncer: any AccessibilityStatusAnnouncing

    @MainActor init(
        model: IPAMWorkspaceModel,
        focusedObject: InventorySearchResult? = nil,
        showsPageHeader: Bool = true,
        statusAnnouncer: any AccessibilityStatusAnnouncing = AccessibilityStatusAnnouncer()
    ) {
        self.model = model
        self.focusedObject = focusedObject
        self.showsPageHeader = showsPageHeader
        self.statusAnnouncer = statusAnnouncer
    }

    var body: some View {
        List {
            if showsPageHeader {
                Section {
                    NettworkPageHeader(
                        "IP address management",
                        subtitle: "See prefixes, addresses and VLANs, and plan changes to them.",
                        systemImage: "point.3.connected.trianglepath.dotted"
                    )
                }
                .listRowSeparator(.hidden)
            }
            workflowLegend
            IPAMPresentationStateMessage(state: model.state)
            stagedWorkOrder
            IPAMRecordCreationSection(model: model, presented: $creationSheet)
            vrfHierarchy
            prefixLayoutEditor
            addressAssignment
            vlanAndInterfacePresentation
            workOrderDetails
            membershipStaging
        }
        .navigationTitle("IPAM")
        .searchable(text: $model.searchText, prompt: "Prefix, address, VRF, VLAN, or interface")
        .task(id: focusedObject?.id) {
            guard await model.load(), !Task.isCancelled else { return }
            model.focus(on: focusedObject)
        }
        .refreshesWithWorkspace { await model.load() }
        .sheet(item: $creationSheet) { kind in
            IPAMRecordCreationSheet(model: model, kind: kind)
        }
        .confirmationDialog(
            "Remove this prefix?",
            isPresented: pendingPrefixRemovalDialog,
            titleVisibility: .visible,
            presenting: pendingPrefixRemoval
        ) { prefix in
            Button("Add removal to work orders", role: .destructive) {
                stagePrefixRemoval(prefix)
            }
            .accessibilityIdentifier("ipam.prefix-removal.confirm")
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("ipam.prefix-removal.cancel")
        } message: { prefix in
            Text("Adds a work order that removes \(prefix.cidr). Nothing changes until it is completed.")
        }
        .onChange(of: model.state) { _, state in
            statusAnnouncer.announce(ipamStateStatus(state))
        }
    }
}
