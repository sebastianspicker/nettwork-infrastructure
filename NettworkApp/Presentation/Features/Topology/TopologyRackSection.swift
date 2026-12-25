import FeatureContracts
import NetworkModel
import SwiftUI

/// One rack: its elevation and the ports of the devices in it.
struct TopologyRackSection: View {
    @Bindable var model: TopologyWorkspaceModel
    let rack: RackElevationSnapshot
    let isAlwaysOpen: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isExpanded = false

    var body: some View {
        Section {
            header
            if isAlwaysOpen || isExpanded { content }
        }
    }

    @ViewBuilder
    private var header: some View {
        if isAlwaysOpen {
            title
        } else {
            Button {
                isExpanded.toggle()
            } label: {
                HStack {
                    title
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: NettworkSpacing.minimumControlSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        }
    }

    private var title: some View {
        HStack(spacing: NettworkSpacing.small) {
            if rack.isUnracked {
                Text("Devices and outlets without a rack").font(.headline)
            } else {
                IdentifierTag(rack.assetCode.value)
                Text("\(rack.heightRU) units, \(rack.faceName)").foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var content: some View {
        let ports = model.ports(in: rack)
        if dynamicTypeSize.isAccessibilitySize {
            // Large text needs the full row width, so the drawings give way to plain rows.
            let misplaced = Set(RackElevationLayout.rows(heightRU: rack.heightRU, entries: rack.entries).filter(\.isMisplaced).compactMap(\.entryID))
            ForEach(rack.entries) { TopologyRackEntryRow(entry: $0, isMisplaced: !rack.isUnracked && misplaced.contains($0.id)) }
            ForEach(ports) { TopologyPortRow(model: model, port: $0) }
        } else {
            if !rack.isUnracked, !rack.entries.isEmpty || rack.ports.isEmpty {
                RackElevationDrawing(rack: rack, highlightedIDs: highlightedDeviceIDs)
                    .listRowSeparator(.hidden)
            }
            ForEach(PortGrouping.groups(ports)) { group in
                PortGroupView(group: group, selectedIDs: model.selectedPortIDs, onToggle: model.toggleSelection)
                ForEach(group.ports.filter { model.selectedPortIDs.contains($0.id) }) { port in
                    TopologyPortRow(model: model, port: port)
                }
            }
        }
        if hasDevicesOnOtherSide {
            Text("Some of these ports belong to devices that are mounted on the other side.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if ports.isEmpty {
            Text(rack.ports.isEmpty ? "No ports on this side." : "No port matches the filter.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// A device is drawn on the side it is mounted on, but it can also have ports on the other one.
    private var hasDevicesOnOtherSide: Bool {
        guard !rack.isUnracked else { return false }
        let mounted = Set(rack.entries.map(\.id))
        return rack.ports.contains { !mounted.contains($0.deviceID) }
    }

    private var highlightedDeviceIDs: Set<ObjectID> {
        var devices = Set(rack.ports.lazy.filter { model.selectedPortIDs.contains($0.id) }.map(\.deviceID))
        if let focused = model.focusedObject, focused.kind == .device { devices.insert(focused.id) }
        return devices
    }
}

private struct TopologyRackEntryRow: View {
    let entry: RackElevationEntrySnapshot
    let isMisplaced: Bool

    var body: some View {
        Label {
            VStack(alignment: .leading) {
                Text(entry.name)
                Text(RackElevationWording.range(entry.startRU, entry.endRU)).font(.footnote).foregroundStyle(.secondary)
                if isMisplaced {
                    Text("Conflicts with the rack or another device").font(.footnote).foregroundStyle(Color.nettworkConflict)
                }
            }
        } icon: {
            Image(systemName: symbolName)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RackElevationWording.label(for: entry, isMisplaced: isMisplaced))
    }

    private var symbolName: String {
        if isMisplaced { return NettworkStatusRole.conflict.symbolName }
        return entry.isReservation ? NettworkStatusRole.reserved.symbolName : "server.rack"
    }
}

/// A port with its cable, reservation and warnings in words.
private struct TopologyPortRow: View {
    @Bindable var model: TopologyWorkspaceModel
    let port: TopologyPortSnapshot

    private var isSelected: Bool { model.selectedPortIDs.contains(port.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: NettworkSpacing.small) {
            Button {
                model.toggleSelection(for: port)
            } label: {
                HStack(alignment: .top, spacing: NettworkSpacing.standard) {
                    PortGlyph(state: port.state, connector: port.connector, hasConflict: port.hasConflict)
                    VStack(alignment: .leading) {
                        Text(port.label).font(.body.weight(.medium))
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.nettworkAccent : .secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PortWording.accessibilityLabel(for: port))
            .accessibilityValue(port.cableSummary ?? "No cable")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            if let cable = port.cable { cableButton(cable) }
            if let reservationOwner = port.reservationOwner {
                Label(reservationOwner, systemImage: NettworkStatusRole.reserved.symbolName)
                    .foregroundStyle(Color.nettworkReserved)
            }
            ForEach(port.warnings, id: \.self) { warning in
                Label(warning, systemImage: NettworkStatusRole.conflict.symbolName)
                    .foregroundStyle(Color.nettworkConflict)
            }
        }
        .font(.footnote)
    }

    private func cableButton(_ cable: TopologyCableSnapshot) -> some View {
        let isCableSelected = model.selectedCableID == cable.id
        return Button {
            model.selectCable(isCableSelected ? nil : cable.id)
        } label: {
            HStack(spacing: NettworkSpacing.small) {
                Image(systemName: isCableSelected ? "checkmark.circle.fill" : "cable.connector")
                IdentifierTag(cable.assetCode.value)
                Text(cable.summary).foregroundStyle(.secondary)
            }
            .frame(minHeight: NettworkSpacing.minimumControlSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Cable \(cable.assetCode.value), \(cable.summary)")
        .accessibilityHint("Selects this cable for a disconnect or move.")
        .accessibilityAddTraits(isCableSelected ? .isSelected : [])
    }

    private var detail: String {
        [port.deviceName, port.moduleSlot, port.state.rawValue, "\(port.medium.rawValue) \(port.connector.rawValue.uppercased())"]
            .compactMap { $0 }
            .joined(separator: ", ")
    }
}
