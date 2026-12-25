import Foundation
import NetworkModel
import WorkspaceChangeControl

/// Plain words for one side of a reconciliation case: what kind of record each
/// snapshot holds, and its name where the record carries one.
enum ReconciliationDescription {
    private static let shownRecords = 5

    static func title(_ reason: ReconciliationReason) -> String {
        switch reason {
        case .serverRecordChanged: "The server copy changed"
        case .receiptDigestMismatch: "The saved result does not match the request"
        case .reservationInvalid: "The reservation is no longer valid"
        case .permissionRevoked: "Permission was withdrawn"
        case .malformedPeerState: "Another device sent unreadable data"
        case .unknown: "The change could not be confirmed"
        }
    }

    static func summary(_ values: [ResourceKey: ReconciliationSnapshot]) -> String {
        guard !values.isEmpty else { return "None" }
        let described = values.values.map(describe).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let shown = described.prefix(shownRecords).joined(separator: ", ")
        let hidden = described.count - shownRecords
        return hidden > 0 ? "\(shown) and \(hidden) more" : shown
    }

    private static func describe(_ snapshot: ReconciliationSnapshot) -> String {
        let fields = snapshot.encodedRecord.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let name = ["name", "title", "label", "address", "cidr"].lazy.compactMap { fields?[$0] as? String }.first { !$0.isEmpty }
        let described = [kind(snapshot.recordType), name].compactMap { $0 }.joined(separator: " ")
        return snapshot.isTombstone ? "\(described) (removed)" : described
    }

    private static func kind(_ recordType: String) -> String {
        kinds[recordType] ?? "Record"
    }

    private static let kinds = [
        WorkspaceRecordType.cable: "Cable", WorkspaceRecordType.device: "Device", WorkspaceRecordType.deviceType: "Device type",
        WorkspaceRecordType.floorPlanAnchor: "Floor plan anchor", WorkspaceRecordType.interface: "Interface",
        WorkspaceRecordType.interfaceVLANMembership: "VLAN membership", WorkspaceRecordType.internalLink: "Internal link",
        WorkspaceRecordType.ipAddressAssignment: "Address assignment", WorkspaceRecordType.ipAddressRecord: "IP address",
        WorkspaceRecordType.location: "Location", WorkspaceRecordType.module: "Module",
        WorkspaceRecordType.moduleTemplate: "Module template", WorkspaceRecordType.port: "Port",
        WorkspaceRecordType.portTemplate: "Port template", WorkspaceRecordType.prefix: "Prefix", WorkspaceRecordType.rack: "Rack",
        WorkspaceRecordType.rackPlacement: "Rack placement", WorkspaceRecordType.vlan: "VLAN",
        WorkspaceRecordType.vlanGroup: "VLAN group", WorkspaceRecordType.vrf: "VRF", WorkspaceRecordType.workOrder: "Work order",
    ]
}
