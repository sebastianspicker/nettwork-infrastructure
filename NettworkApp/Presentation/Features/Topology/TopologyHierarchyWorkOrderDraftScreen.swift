import FeatureContracts
import NetworkModel
import SwiftUI

struct TopologyHierarchyWorkOrderDraftScreen: View {
    @Bindable var model: TopologyWorkspaceModel

    private var input: HierarchyChangeInput {
        get { model.hierarchyInput }
        nonmutating set { model.hierarchyInput = newValue }
    }

    var body: some View {
        Form {
            Section("Change") {
                Picker("Object", selection: targetBinding) {
                    ForEach(HierarchyChangeInput.Target.allCases) { Text($0.title).tag($0) }
                }
                Picker("Action", selection: $model.hierarchyInput.isRemoval) {
                    Text("Add or edit").tag(false)
                    Text("Remove").tag(true)
                }
                .pickerStyle(.segmented)
                switch input.target {
                case .location: locationFields
                case .rack: rackFields
                }
                Button("Preview change", action: preview)
                    .accessibilityIdentifier("topology.prepareHierarchyWorkOrder")
                TopologyProposal(model: model)
            }
            TopologyWorkOrderFields(model: model, stageIdentifier: "topology.stageHierarchyWorkOrder")
        }
        .disabled(model.isStaging)
        .navigationTitle("Location or rack change")
        .onAppear { model.discardProposal() }
        .onChange(of: input.locationKind) {
            if !permittedParents.contains(where: { $0.id == input.parentID }) { input.parentID = nil }
        }
    }

    /// Switching between location and rack starts over, so no hidden value of the other kind is kept.
    private var targetBinding: Binding<HierarchyChangeInput.Target> {
        Binding(
            get: { input.target },
            set: { input = HierarchyChangeInput(target: $0, isRemoval: input.isRemoval) })
    }

    private func existingBinding(edit: @escaping (TopologyHierarchyNode) -> HierarchyChangeInput?) -> Binding<ObjectID?> {
        Binding(
            get: { input.existingID },
            set: { id in
                let node = model.hierarchy.first { $0.id == id }
                var next = node.flatMap(edit) ?? HierarchyChangeInput(target: input.target)
                next.isRemoval = input.isRemoval
                input = next
            })
    }

    @ViewBuilder
    private var locationFields: some View {
        Picker("Location", selection: existingBinding { $0.location.map(HierarchyChangeInput.editing) }) {
            Text(input.isRemoval ? "Select a location" : "New location").tag(ObjectID?.none)
            ForEach(model.hierarchyLocations) { Text("\($0.name), \($0.kind.title)").tag(Optional($0.id)) }
        }
        if !input.isRemoval {
            TextField("Name", text: $model.hierarchyInput.locationName)
            Picker("Kind", selection: $model.hierarchyInput.locationKind) {
                ForEach(LocationKind.allCases, id: \.self) { kind in
                    Text(kind == .unrackedArea ? "Area without racks" : kind.rawValue.capitalized).tag(kind)
                }
            }
            if input.locationKind != .workspace {
                Picker("Inside", selection: $model.hierarchyInput.parentID) {
                    Text("Select").tag(ObjectID?.none)
                    ForEach(permittedParents) { Text($0.name).tag(Optional($0.id)) }
                }
            }
        }
    }

    @ViewBuilder
    private var rackFields: some View {
        Picker("Rack", selection: existingBinding { $0.rack.map(HierarchyChangeInput.editing) }) {
            Text(input.isRemoval ? "Select a rack" : "New rack").tag(ObjectID?.none)
            ForEach(model.hierarchyRacks) { Text("\($0.name), \($0.detail)").tag(Optional($0.id)) }
        }
        if !input.isRemoval {
            TextField("Asset code", text: $model.hierarchyInput.rackAssetCode)
            TextField("Height in rack units", text: $model.hierarchyInput.rackHeightRU)
                #if os(iOS)
                    .keyboardType(.numberPad)
                #endif
            Picker("Room", selection: $model.hierarchyInput.parentID) {
                Text("Select a room").tag(ObjectID?.none)
                ForEach(model.hierarchyLocations.filter { $0.location?.kind == .room }) { Text($0.name).tag(Optional($0.id)) }
            }
        }
    }

    private func preview() {
        switch (input.target, input.isRemoval) {
        case (.location, true): model.prepareLocationRemoval(id: input.existingID)
        case (.location, false):
            model.prepareLocation(existingID: input.existingID, name: input.locationName, kind: input.locationKind, parentID: input.parentID)
        case (.rack, true): model.prepareRackRemoval(id: input.existingID)
        case (.rack, false):
            model.prepareRack(
                existingID: input.existingID, assetCode: input.rackAssetCode, locationID: input.parentID, heightRU: Int(input.rackHeightRU))
        }
    }

    private var permittedParents: [TopologyHierarchyNode] {
        model.hierarchyLocations.filter { $0.location?.kind == input.parentKind }
    }
}
