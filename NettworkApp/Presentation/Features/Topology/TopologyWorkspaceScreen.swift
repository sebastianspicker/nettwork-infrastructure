import FeatureContracts
import Foundation
import NetworkModel
import SwiftUI

struct TopologyWorkspaceScreen: View {
    @Bindable var model: TopologyWorkspaceModel
    let focusedObject: InventorySearchResult?
    let showsPageHeader: Bool

    init(
        model: TopologyWorkspaceModel,
        focusedObject: InventorySearchResult? = nil,
        showsPageHeader: Bool = true
    ) {
        self.model = model
        self.focusedObject = focusedObject
        self.showsPageHeader = showsPageHeader
    }

    var body: some View {
        List {
            topologyListContent
        }
        .navigationTitle("Racks and Ports")
        .searchable(text: $model.portFilter, prompt: "Filter ports, devices, modules")
        .task(id: focusedObject?.id) {
            guard await model.load(), !Task.isCancelled else { return }
            model.focus(on: focusedObject)
        }
        .refreshesWithWorkspace {
            // Also here, because this load can replace the first one before it has moved to the chosen object.
            if await model.load() { model.focus(on: focusedObject) }
        }
    }

    @ViewBuilder
    private var topologyListContent: some View {
        topologyPageHeader
        Section { TopologyRackFilters(model: model) }
        changePlanningSection
        rackResults
        hierarchySection
    }

    @ViewBuilder
    private var topologyPageHeader: some View {
        if showsPageHeader {
            Section {
                NettworkPageHeader(
                    "Racks and ports",
                    subtitle: "See what is mounted where and which ports are in use.",
                    systemImage: "server.rack"
                )
            }
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var hierarchySection: some View {
        if !model.hierarchyIndex.isEmpty {
            Section("Locations") {
                TopologyHierarchyOutline(index: model.hierarchyIndex)
            }
        }
    }

    private var changePlanningSection: some View {
        Section {
            NavigationLink {
                TopologyWorkOrderDraftScreen(model: model)
            } label: {
                Label("Plan a cabling or device change", systemImage: "cable.connector")
            }
            .accessibilityIdentifier("topology.openWorkOrder")
            NavigationLink {
                TopologyHierarchyWorkOrderDraftScreen(model: model)
            } label: {
                Label("Plan a location or rack change", systemImage: "building.2")
            }
            .accessibilityIdentifier("topology.openHierarchyWorkOrder")
        } header: {
            Text("Plan changes")
        } footer: {
            NettworkFooter(selectionHint)
        }
    }

    private var selectionHint: String {
        switch model.selectedPortIDs.count {
        case 0: "Select two ports below to connect them. Nothing changes until the work order is completed."
        case 1: "1 port selected. Select a second one to connect them."
        case 2: "2 ports selected, ready to connect."
        default: "\(model.selectedPortIDs.count) ports selected. A connection needs exactly two."
        }
    }

    @ViewBuilder
    private var rackResults: some View {
        if displayedRacks.isEmpty {
            Section("Racks") {
                rackStateView
            }
        } else {
            ForEach(displayedRacks) { rack in
                TopologyRackSection(
                    model: model, rack: rack,
                    isAlwaysOpen: displayedRacks.count == 1 || !model.portFilter.isEmpty)
            }
        }
    }

    @ViewBuilder
    private var rackStateView: some View {
        switch model.state {
        case .loading:
            NettworkLoadingState("Loading racks")
        case .offline(let message), .permissionDenied(let message), .unavailable(let message), .quarantined(let message):
            NettworkNotice("Racks unavailable", message: message, style: .warning)
        case .empty, .ready, .pending(_), .conflict(_):
            NettworkEmptyState(
                focusedObject == nil ? "No racks yet" : "This object is not in a rack",
                systemImage: "server.rack",
                message: rackEmptyMessage
            )
        }
    }

    private var displayedRacks: [RackElevationSnapshot] {
        model.visibleRacks.filter { $0.faceName == model.selectedFace }
    }

    private var rackEmptyMessage: String {
        if model.visibleRacks.isEmpty {
            return "Add a rack with a location or rack change, or browse the locations below."
        }
        return "Nothing is recorded for this side. Choose the other side."
    }
}

private struct TopologyRackFilters: View {
    @Bindable var model: TopologyWorkspaceModel

    var body: some View {
        Picker("Side", selection: $model.selectedFace) {
            Text("Front").tag("front")
            Text("Rear").tag("rear")
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("topology.rack.face")
        DisclosureGroup {
            Picker("Availability", selection: $model.availabilityFilter) {
                ForEach(TopologyPortAvailabilityFilter.allCases) { Text($0.title).tag($0) }
            }
            Picker("State", selection: $model.stateFilter) {
                ForEach(TopologyPortStateFilter.allCases) { Text($0.title).tag($0) }
            }
            Picker("Medium", selection: $model.mediumFilter) {
                Text("All media").tag(PortMedium?.none)
                ForEach(PortMedium.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(Optional($0)) }
            }
            Picker("Connector", selection: $model.connectorFilter) {
                Text("All connectors").tag(Connector?.none)
                ForEach(Connector.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag(Optional($0)) }
            }
        } label: {
            Label(
                model.activePortFilterCount == 0 ? "Filter ports" : "Filter ports (\(model.activePortFilterCount) active)",
                systemImage: "line.3.horizontal.decrease")
        }
    }
}

private struct TopologyHierarchyOutline: View {
    let index: TopologyHierarchyIndex
    var parentID: ObjectID?

    private var children: [TopologyHierarchyNode] {
        parentID.map(index.children) ?? index.roots
    }

    var body: some View {
        ForEach(children) { node in
            TopologyHierarchyRow(node: node, index: index)
        }
    }
}

private struct TopologyHierarchyRow: View {
    let node: TopologyHierarchyNode
    let index: TopologyHierarchyIndex
    @State private var isExpanded = false

    private var hasChildren: Bool { !index.children(of: node.id).isEmpty }

    var body: some View {
        if hasChildren {
            DisclosureGroup(isExpanded: $isExpanded) {
                TopologyHierarchyOutline(index: index, parentID: node.id)
            } label: {
                label
            }
        } else {
            label
        }
    }

    private var label: some View {
        Label {
            VStack(alignment: .leading, spacing: NettworkSpacing.xSmall) {
                Text(node.name)
                Text(node.detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: node.kind.symbolName)
        }
        .accessibilityLabel("\(node.kind.title) \(node.name), \(node.childCount) contained items")
    }
}
