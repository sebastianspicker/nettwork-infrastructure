import FeatureContracts
import NetworkModel
import WorkspaceChangeControl

extension TopologyWorkspaceModel {
    /// The previewed change in words, with the names that are printed on the hardware.
    var proposalSummary: String? {
        guard let proposedAction else { return nil }
        switch proposedAction {
        case let .connect(command):
            let length = command.cable.lengthMeters.map { ", \($0.formatted()) m" } ?? ""
            return "Connect \(portName(command.cable.endpointA)) to \(portName(command.cable.endpointB)) "
                + "with cable \(command.cable.assetCode.value)\(length)."
        case let .disconnect(command): return "Disconnect \(cableName(command.cableID))."
        case let .move(command):
            return "Move \(cableName(command.cableID)) to \(portName(command.endpointA)) and \(portName(command.endpointB))."
        case let .remove(command): return "Remove \(hierarchyName(command.deviceID))."
        case let .deviceDecommission(decommission):
            return "Remove \(decommission.device.name) with its \(decommission.ports.count) ports, rack position and addresses."
        case let .markUnavailable(command):
            return "\(command.isUnavailable ? "Block" : "Free") port \(portName(command.portID))."
        case let .hierarchy(operation): return hierarchySummary(operation)
        }
    }

    private func hierarchySummary(_ operation: PlannedHierarchyOperation) -> String {
        switch operation {
        case let .upsertLocation(location):
            let place = location.parentID.map { " in \(hierarchyName($0))" } ?? ""
            return "Save \(location.kind.rawValue) \(location.name)\(place)."
        case let .removeLocation(location): return "Remove \(location.name)."
        case let .upsertRack(rack): return "Save rack \(rack.assetCode.value), \(rack.heightRU) units, in \(hierarchyName(rack.locationID))."
        case let .removeRack(rack): return "Remove rack \(rack.assetCode.value)."
        }
    }

    private func portName(_ id: ObjectID) -> String {
        portsByID[id].map { "\($0.deviceName) \($0.label)" } ?? "an unknown port"
    }

    private func cableName(_ id: ObjectID) -> String {
        guard let cable = cables.first(where: { $0.id == id }) else { return "an unknown cable" }
        return "cable \(cable.assetCode.value) between \(portName(cable.endpointA)) and \(portName(cable.endpointB))"
    }

    private func hierarchyName(_ id: ObjectID) -> String {
        hierarchy.first { $0.id == id }?.name ?? "an unknown object"
    }
}
