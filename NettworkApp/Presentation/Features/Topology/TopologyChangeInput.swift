import Foundation
import NetworkModel

enum TopologyEditorMode: String, CaseIterable, Identifiable {
    case connect, disconnect, move, removeDevice, markUnavailable
    var id: String { rawValue }
    var title: String {
        switch self {
        case .connect: "Connect"
        case .disconnect: "Disconnect"
        case .move: "Move cable"
        case .removeDevice: "Remove device"
        case .markUnavailable: "Block or free a port"
        }
    }
}

/// Everything the change editor collects. Any edit makes an earlier preview outdated.
struct TopologyChangeInput: Equatable {
    var mode: TopologyEditorMode = .connect
    var cableAssetCode = ""
    var cableKind: CableKind = .patchCord
    var cableColor = ""
    var cableLength = ""
    var deviceID: ObjectID?
    var portID: ObjectID?
    var isUnavailable = true
}

/// Title, ticket and notes of the work order that carries the change.
struct TopologyRequestInput: Equatable {
    var title = ""
    var ticket = ""
    var notes = ""
}

/// What the editor collects for a location or rack.
struct HierarchyChangeInput: Equatable {
    enum Target: String, CaseIterable, Identifiable {
        case location, rack
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    var target: Target = .location
    var isRemoval = false
    /// The object to change, or `nil` for a new one.
    var existingID: ObjectID?
    var parentID: ObjectID?
    var locationName = ""
    var locationKind: LocationKind = .room
    var rackAssetCode = ""
    var rackHeightRU = "42"
    /// The stored object the edit started from.
    private(set) var originalLocation: Location?
    private(set) var originalRack: Rack?

    /// Starts from the current values, so saving an edit changes only what was typed.
    static func editing(_ location: Location) -> HierarchyChangeInput {
        HierarchyChangeInput(
            target: .location, existingID: location.id, parentID: location.parentID, locationName: location.name, locationKind: location.kind,
            originalLocation: location)
    }

    static func editing(_ rack: Rack) -> HierarchyChangeInput {
        HierarchyChangeInput(
            target: .rack, existingID: rack.id, parentID: rack.locationID, rackAssetCode: rack.assetCode.value,
            rackHeightRU: String(rack.heightRU), originalRack: rack)
    }

    /// The same edit on top of newer stored values: fields that were not touched follow the stored object.
    func rebased(on current: HierarchyChangeInput) -> HierarchyChangeInput {
        guard let base = originalLocation.map(Self.editing) ?? originalRack.map(Self.editing) else { return self }
        var result = current
        result.isRemoval = isRemoval
        if parentID != base.parentID { result.parentID = parentID }
        if locationName != base.locationName { result.locationName = locationName }
        if locationKind != base.locationKind { result.locationKind = locationKind }
        if rackAssetCode != base.rackAssetCode { result.rackAssetCode = rackAssetCode }
        if rackHeightRU != base.rackHeightRU { result.rackHeightRU = rackHeightRU }
        return result
    }

    var parentKind: LocationKind? {
        switch locationKind {
        case .workspace: nil
        case .site: .workspace
        case .building: .site
        case .floor: .building
        case .room: .floor
        case .unrackedArea: .room
        }
    }
}

enum CableLength: Equatable {
    case none
    case meters(Double)
    case invalid

    /// Accepts a decimal point or comma, because the keyboard follows the region of the device.
    init(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            self = .none
            return
        }
        guard let meters = Double(text.replacingOccurrences(of: ",", with: ".")), meters.isFinite, meters > 0 else {
            self = .invalid
            return
        }
        self = .meters(meters)
    }
}
