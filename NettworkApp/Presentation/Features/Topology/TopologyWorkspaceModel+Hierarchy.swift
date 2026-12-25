import FeatureContracts
import Foundation
import NetworkModel
import WorkspaceChangeControl

extension TopologyWorkspaceModel {
    var hierarchyLocations: [TopologyHierarchyNode] {
        hierarchy.compactMap { $0.location == nil ? nil : $0 }
    }

    var hierarchyRacks: [TopologyHierarchyNode] {
        hierarchy.compactMap { $0.rack == nil ? nil : $0 }
    }

    var hierarchyDevices: [TopologyHierarchyNode] {
        hierarchy.filter {
            if case .device = $0.kind { return true }
            return false
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Takes over what changed elsewhere in the object being edited and keeps what was typed here.
    /// Returns `false` when that object no longer exists.
    func rebaseHierarchyInput() -> Bool {
        guard let id = hierarchyInput.existingID else { return true }
        let node = hierarchy.first { $0.id == id }
        let current = node?.location.map(HierarchyChangeInput.editing) ?? node?.rack.map(HierarchyChangeInput.editing)
        guard let current else {
            hierarchyInput = HierarchyChangeInput(target: hierarchyInput.target, isRemoval: hierarchyInput.isRemoval)
            return false
        }
        hierarchyInput = hierarchyInput.rebased(on: current)
        return true
    }

    func prepareLocationRemoval(id: ObjectID?) {
        guard let location = hierarchy.first(where: { $0.id == id })?.location else {
            return invalidateDraft("Select the location to remove.")
        }
        propose(.hierarchy(.removeLocation(location)))
    }

    func prepareLocation(existingID: ObjectID?, name: String, kind: LocationKind, parentID: ObjectID?) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return invalidateDraft("Enter a name for the location.") }
        guard kind == .workspace || parentID != nil else { return invalidateDraft("Select where the location belongs.") }
        propose(.hierarchy(.upsertLocation(Location(id: existingID ?? ObjectID(), name: name, kind: kind, parentID: parentID))))
    }

    func prepareRackRemoval(id: ObjectID?) {
        guard let rack = hierarchy.first(where: { $0.id == id })?.rack else {
            return invalidateDraft("Select the rack to remove.")
        }
        propose(.hierarchy(.removeRack(rack)))
    }

    func prepareRack(existingID: ObjectID?, assetCode: String, locationID: ObjectID?, heightRU: Int?) {
        guard let locationID else { return invalidateDraft("Select a room for the rack.") }
        guard !AssetCode(assetCode).isEmpty else { return invalidateDraft("Enter the asset code of the rack.") }
        guard let heightRU, heightRU > 0 else { return invalidateDraft("Enter the rack height as a whole number of units.") }
        let rack = Rack(id: existingID ?? ObjectID(), assetCode: AssetCode(assetCode), locationID: locationID, heightRU: heightRU)
        propose(.hierarchy(.upsertRack(rack)))
    }
}
