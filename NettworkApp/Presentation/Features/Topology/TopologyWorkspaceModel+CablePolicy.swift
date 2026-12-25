import FeatureContracts
import NetworkModel

extension TopologyWorkspaceModel {
    static func isCompatible(kind: CableKind, medium: PortMedium, connectorA: Connector, connectorB: Connector) -> Bool {
        compatibleKind(kind, medium: medium)
            && compatibleConnectors(medium: medium, connectorA: connectorA, connectorB: connectorB)
    }

    /// The two ports as ends A and B of the cable, or `nil` when the cable does not fit them.
    static func endpoints(_ ports: [TopologyPortSnapshot], matching cable: TopologyCableSnapshot) -> [TopologyPortSnapshot]? {
        let candidates = [ports, ports.reversed()]
        return candidates.first { ends in
            ends.count == 2 && ends.allSatisfy { $0.medium == cable.medium }
                && ends[0].connector == cable.connectorA && ends[1].connector == cable.connectorB
        }
    }

    private static func compatibleKind(_ kind: CableKind, medium: PortMedium) -> Bool {
        switch medium {
        case .fiber:
            kind == .fiberLink
        case .copper, .power, .other:
            [.fixed, .patchCord].contains(kind)
        }
    }

    private static func compatibleConnectors(medium: PortMedium, connectorA: Connector, connectorB: Connector) -> Bool {
        switch medium {
        case .copper:
            connectorA == .rj45 && connectorB == .rj45
        case .fiber:
            connectorA == connectorB && [.lc, .sc, .mpo].contains(connectorA)
        case .power:
            Set([connectorA, connectorB]) == Set([.c13, .c14])
        case .other:
            connectorA == .other && connectorB == .other
        }
    }
}
