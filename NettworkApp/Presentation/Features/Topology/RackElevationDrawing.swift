import FeatureContracts
import NetworkModel
import SwiftUI

/// A rack face drawn to scale: every rack unit has the same height and the highest unit is on top.
struct RackElevationDrawing: View {
    let rack: RackElevationSnapshot
    /// Devices to emphasize, for example those with a selected port.
    let highlightedIDs: Set<ObjectID>

    @ScaledMetric(relativeTo: .footnote) private var unitHeight: CGFloat = 22

    var body: some View {
        let entries = Dictionary(rack.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ports = Dictionary(grouping: rack.ports, by: \.deviceID)
        VStack(spacing: 0) {
            ForEach(RackElevationLayout.rows(heightRU: rack.heightRU, entries: rack.entries)) { row in
                HStack(alignment: .top, spacing: NettworkSpacing.small) {
                    Text(row.topRU.formatted())
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: unitHeight, alignment: .trailing)
                        .accessibilityHidden(true)
                    unit(row, entry: row.entryID.flatMap { entries[$0] }, ports: row.entryID.flatMap { ports[$0] } ?? [])
                        .frame(height: unitHeight * CGFloat(row.heightRU))
                        .padding(.horizontal, 5)
                        .background { rails }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rack \(rack.assetCode.value), \(rack.faceName), \(rack.heightRU) units, from top to bottom")
    }

    private var rails: some View {
        HStack {
            Rectangle().frame(width: 5)
            Spacer(minLength: 0)
            Rectangle().frame(width: 5)
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func unit(_ row: RackElevationRow, entry: RackElevationEntrySnapshot?, ports: [TopologyPortSnapshot]) -> some View {
        if let entry, entry.isReservation {
            RackReservationUnit(entry: entry, isMisplaced: row.isMisplaced)
        } else if let entry {
            RackEquipmentUnit(entry: entry, ports: ports, isHighlighted: highlightedIDs.contains(entry.id), isMisplaced: row.isMisplaced)
        } else {
            RackFreeUnits(row: row, unitHeight: unitHeight)
        }
    }
}

private struct RackEquipmentUnit: View {
    let entry: RackElevationEntrySnapshot
    let ports: [TopologyPortSnapshot]
    let isHighlighted: Bool
    let isMisplaced: Bool

    var body: some View {
        HStack(spacing: NettworkSpacing.small) {
            if isMisplaced { Image(systemName: NettworkStatusRole.conflict.symbolName) }
            Text(entry.name)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            RackPortStrip(ports: ports)
        }
        .padding(.horizontal, NettworkSpacing.small)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(isHighlighted ? AnyShapeStyle(.background) : AnyShapeStyle(.white))
        .background(isHighlighted ? Color.nettworkAccent : Color.nettworkNavy)
        .overlay { Rectangle().strokeBorder(.primary.opacity(0.35), lineWidth: 0.5) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RackElevationWording.label(for: entry, isMisplaced: isMisplaced))
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}

private struct RackReservationUnit: View {
    let entry: RackElevationEntrySnapshot
    let isMisplaced: Bool

    var body: some View {
        Label(entry.name, systemImage: isMisplaced ? NettworkStatusRole.conflict.symbolName : NettworkStatusRole.reserved.symbolName)
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(isMisplaced ? Color.nettworkConflict : Color.nettworkReserved)
            .padding(.horizontal, NettworkSpacing.small)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay { Rectangle().strokeBorder(Color.nettworkReserved, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(RackElevationWording.label(for: entry, isMisplaced: isMisplaced))
    }
}

private struct RackFreeUnits: View {
    let row: RackElevationRow
    let unitHeight: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<row.heightRU, id: \.self) { _ in
                Rectangle()
                    .fill(.quaternary.opacity(0.4))
                    .frame(height: unitHeight)
                    .overlay(alignment: .bottom) { Rectangle().fill(.quaternary).frame(height: 0.5) }
            }
        }
        .overlay(alignment: .topLeading) {
            Text(RackElevationWording.freeUnits(row.heightRU))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, NettworkSpacing.small)
                .frame(height: unitHeight)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(RackElevationWording.freeUnits(row.heightRU)), \(RackElevationWording.range(row.bottomRU, row.topRU))")
    }
}

/// The ports of a device as two rows of small squares; green means connected.
private struct RackPortStrip: View {
    let ports: [TopologyPortSnapshot]

    var body: some View {
        if !ports.isEmpty {
            let shown = Array(ports.prefix(96))
            let columns = (shown.count + 1) / 2
            let cell = min(6, 110 / CGFloat(columns))
            Canvas { context, _ in
                for (index, port) in shown.enumerated() {
                    let square = CGRect(x: CGFloat(index / 2) * cell, y: CGFloat(index % 2) * 6, width: cell - 1, height: 5)
                    context.fill(Path(square), with: .color(port.state == .occupied ? .nettworkReady : .black.opacity(0.65)))
                }
            }
            .frame(width: CGFloat(columns) * cell, height: 11)
            // The strip always sits on dark hardware, so it needs the brighter green.
            .environment(\.colorScheme, .dark)
            .accessibilityHidden(true)
        }
    }
}

enum RackElevationWording {
    static func label(for entry: RackElevationEntrySnapshot, isMisplaced: Bool) -> String {
        let kind = entry.isReservation ? "Reserved, " : ""
        let warning = isMisplaced ? ", position conflicts with the rack or another device" : ""
        return "\(kind)\(entry.name), \(range(entry.startRU, entry.endRU))\(warning)"
    }

    static func range(_ bottom: Int, _ top: Int) -> String {
        bottom == top ? "rack unit \(top)" : "rack units \(bottom) to \(top)"
    }

    static func freeUnits(_ count: Int) -> String {
        count == 1 ? "1 unit free" : "\(count) units free"
    }
}
