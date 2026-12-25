import FeatureContracts
import NetworkModel
import SwiftUI

/// The ports of a device as a grid of sockets. Selecting two ports prepares a connection.
struct PortGroupView: View {
    let group: PortGroup
    let selectedIDs: Set<ObjectID>
    let onToggle: (TopologyPortSnapshot) -> Void

    private let columns = [GridItem(.adaptive(minimum: max(NettworkSpacing.minimumControlSize, 36)), spacing: 2)]

    var body: some View {
        VStack(alignment: .leading, spacing: NettworkSpacing.small) {
            Text(group.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 2) {
                ForEach(Array(zip(group.ports, group.shortLabels)), id: \.0.id) { port, shortLabel in
                    PortCell(port: port, shortLabel: shortLabel, isSelected: selectedIDs.contains(port.id)) { onToggle(port) }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), alignment: .leading)], alignment: .leading, spacing: NettworkSpacing.xSmall) {
                ForEach(group.counts, id: \.state) { entry in
                    HStack(spacing: 6) {
                        PortGlyph(state: entry.state, connector: group.ports.first?.connector ?? .rj45)
                        Text("\(entry.count) \(entry.state.rawValue)")
                    }
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, NettworkSpacing.xSmall)
    }
}

private struct PortCell: View {
    let port: TopologyPortSnapshot
    let shortLabel: String
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 2) {
                PortGlyph(state: port.state, connector: port.connector, hasConflict: port.hasConflict, isMonochrome: isSelected)
                Text(shortLabel)
                    .font(.caption2.monospaced())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: max(NettworkSpacing.minimumControlSize, 40))
            .foregroundStyle(isSelected ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .background(isSelected ? Color.nettworkAccent : .clear, in: RoundedRectangle(cornerRadius: NettworkRadius.tag))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(port.label)
        .accessibilityLabel(PortWording.accessibilityLabel(for: port))
        .accessibilityValue(port.cableSummary ?? "No cable")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
