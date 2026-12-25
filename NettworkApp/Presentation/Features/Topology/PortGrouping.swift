import FeatureContracts
import Foundation
import NetworkModel

/// The ports of one device, or of one module in it, in label order.
struct PortGroup: Identifiable {
    let id: String
    let deviceName: String
    let moduleSlot: String?
    let ports: [TopologyPortSnapshot]
    /// Short names for the grid, in the order of `ports`.
    let shortLabels: [String]

    var title: String { [deviceName, moduleSlot].compactMap { $0 }.joined(separator: ", ") }

    /// How many ports are in each state, in the order of `PortState`.
    var counts: [(state: PortState, count: Int)] {
        let byState = Dictionary(grouping: ports, by: \.state)
        return PortState.allCases.compactMap { state in byState[state].map { (state, $0.count) } }
    }
}

enum PortGrouping {
    /// Groups ports that are already in label order; the groups are ordered by device and module.
    static func groups(_ ports: [TopologyPortSnapshot]) -> [PortGroup] {
        Dictionary(grouping: ports) { "\($0.deviceID.description)/\($0.moduleID?.description ?? "")" }
            .compactMap { id, members in
                members.first.map { first in
                    PortGroup(
                        id: id, deviceName: first.deviceName, moduleSlot: first.moduleSlot, ports: members,
                        shortLabels: shortLabels(members.map(\.label)))
                }
            }
            .sorted {
                let order = $0.title.localizedStandardCompare($1.title)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
    }

    /// The shortest ending of labels such as `Gi1/0/17` that still tells all of them apart: `17`, or `0/17` next to `1/17`.
    static func shortLabels(_ labels: [String]) -> [String] {
        let parts = labels.map { label in
            label.indices.filter { "/: ".contains(label[$0]) }.map(label.index(after:)).filter { $0 < label.endIndex }
        }
        for depth in 1...max(1, parts.map(\.count).max() ?? 1) {
            let short = zip(labels, parts).map { label, starts in starts.count < depth ? label : String(label[starts[starts.count - depth]...]) }
            if Set(short).count == labels.count { return short }
        }
        return labels
    }
}

enum PortWording {
    static func accessibilityLabel(for port: TopologyPortSnapshot) -> String {
        var parts = ["Port \(port.label)", port.deviceName]
        if let slot = port.moduleSlot { parts.append(slot) }
        parts.append(port.state.rawValue)
        if port.hasConflict { parts.append("conflict") }
        parts.append("\(port.medium.rawValue) \(port.connector.rawValue.uppercased())")
        return parts.joined(separator: ", ")
    }
}
