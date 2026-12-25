import FeatureContracts
import NetworkModel

extension TopologyWorkspaceModel {
    var visibleRacks: [RackElevationSnapshot] {
        guard let focusedObject else { return racks }
        return racks.filter { rack in
            switch focusedObject.kind {
            case .rack:
                rack.rackID == focusedObject.id
            case .device:
                rack.entries.contains { $0.id == focusedObject.id }
                    || rack.ports.contains { $0.deviceID == focusedObject.id }
            case .port:
                rack.ports.contains { $0.id == focusedObject.id }
            case .cable:
                rack.ports.contains { $0.cable?.id == focusedObject.id }
            case .site, .room, .address, .interface:
                true
            }
        }
    }

    var selectedPorts: [TopologyPortSnapshot] {
        Self.sorted(selectedPortIDs.compactMap { portsByID[$0] })
    }

    var activePortFilterCount: Int {
        [availabilityFilter != .all, stateFilter != .all, mediumFilter != nil, connectorFilter != nil].filter { $0 }.count
    }

    static func sorted(_ ports: [TopologyPortSnapshot]) -> [TopologyPortSnapshot] {
        ports.sorted {
            let order = $0.label.localizedStandardCompare($1.label)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    static func withSortedPorts(_ rack: RackElevationSnapshot) -> RackElevationSnapshot {
        RackElevationSnapshot(
            id: rack.id, rackID: rack.rackID, assetCode: rack.assetCode, heightRU: rack.heightRU, faceName: rack.faceName,
            entries: rack.entries, ports: sorted(rack.ports), isUnracked: rack.isUnracked)
    }
}
