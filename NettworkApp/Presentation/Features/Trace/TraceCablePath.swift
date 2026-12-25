import FeatureContracts
import NetworkModel
import SwiftUI

/// One branch of a trace as a continuous cable from port to port, read from top to bottom.
struct TraceCablePath: View {
    let branch: TraceBranchSnapshot
    let startPortID: ObjectID
    let model: TraceInspectionModel
    let onOpenObject: ((ObjectID) -> Void)?
    let onStage: (TraceSegmentSnapshot) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if branch.leads(to: startPortID) { termination.padding(.bottom, NettworkSpacing.standard) }
            ForEach(Array(branch.nodes.enumerated()), id: \.offset) { index, node in
                TracePortStop(
                    node: node, nextKind: index < branch.segments.count ? branch.segments[index].kind : nil,
                    isConnected: branch.hasCable(at: index), isSelected: node.id == model.selectedNodeID, model: model, onOpenObject: onOpenObject)
                if index < branch.segments.count {
                    TraceCableRun(
                        segment: branch.segments[index],
                        isStaged: model.stagedSegmentIDs.contains(branch.segments[index].id),
                        isBusy: model.isStaging, onStage: onStage)
                }
            }
            if !branch.leads(to: startPortID) { termination.padding(.top, NettworkSpacing.standard) }
        }
        // Without a style of their own, a tap anywhere in a list row would press all of its buttons.
        .buttonStyle(.borderless)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cable path in order")
    }

    /// Stands at the far end of the path, which comes first when the path is read towards the start port.
    private var termination: some View {
        Label(branch.termination, systemImage: "flag.checkered")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

extension TraceBranchSnapshot {
    /// Whether the path is listed from its far end to the start port.
    func leads(to startPortID: ObjectID) -> Bool {
        nodes.count > 1 && nodes.last?.id == startPortID && nodes.first?.id != startPortID
    }

    func farEnd(from startPortID: ObjectID) -> TraceNodeSnapshot? {
        leads(to: startPortID) ? nodes.first : nodes.last
    }

    /// Whether a cable is plugged into the port at this position of the path.
    func hasCable(at index: Int) -> Bool {
        [index - 1, index].contains { segments.indices.contains($0) && segments[$0].kind == .cable }
    }
}

private enum TraceLayout {
    static let railWidth: CGFloat = 28
}

/// The line that joins two ports. Cables are solid; connections inside a device or panel are dashed.
private struct TraceRail: View {
    let kind: FeatureContracts.TraceSegmentKind

    var body: some View {
        GeometryReader { geometry in
            Path { path in
                path.move(to: CGPoint(x: geometry.size.width / 2, y: 0))
                path.addLine(to: CGPoint(x: geometry.size.width / 2, y: geometry.size.height))
            }
            .stroke(
                kind == .cable ? AnyShapeStyle(Color.nettworkAccent) : AnyShapeStyle(.secondary),
                style: StrokeStyle(lineWidth: kind == .cable ? 5 : 2, dash: kind == .cable ? [] : [4, 4]))
        }
        .frame(width: TraceLayout.railWidth)
        .accessibilityHidden(true)
    }
}

private struct TracePortStop: View {
    let node: TraceNodeSnapshot
    /// What leaves this port towards the next one, or `nil` at the end of the path.
    let nextKind: FeatureContracts.TraceSegmentKind?
    let isConnected: Bool
    let isSelected: Bool
    let model: TraceInspectionModel
    let onOpenObject: ((ObjectID) -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: NettworkSpacing.standard) {
            PortGlyph(state: isConnected ? .occupied : .free, connector: node.connector, isMonochrome: isSelected)
                .foregroundStyle(isSelected ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                .frame(width: TraceLayout.railWidth, height: TraceLayout.railWidth)
                .background(isSelected ? Color.nettworkAccent : .clear, in: RoundedRectangle(cornerRadius: NettworkRadius.tag))
            Button {
                model.select(node)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(node.deviceName) \(node.portLabel)").font(.body.weight(.semibold))
                    Text("\(node.roomRack), \(node.faceName)").font(.footnote).foregroundStyle(.secondary)
                    if !node.logicalContext.isEmpty {
                        Text(node.logicalContext.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: NettworkSpacing.minimumControlSize, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier("trace.node.\(node.id.description)")
            Menu {
                if let onOpenObject {
                    Button("Open details", systemImage: "info.circle") { onOpenObject(node.id) }
                } else {
                    NavigationLink(value: AppRoute.object(node.id.rawValue)) { Label("Open details", systemImage: "info.circle") }
                }
                Button("Copy identifier", systemImage: "doc.on.doc") {
                    Task { await model.copyIdentifier(node.id.description) }
                }
            } label: {
                Label("Actions for \(node.deviceName) \(node.portLabel)", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
                    .nettworkMinimumControlTarget()
            }
            .fixedSize()
        }
        .background(alignment: .topLeading) {
            if let nextKind { TraceRail(kind: nextKind).padding(.top, TraceLayout.railWidth) }
        }
    }
}

private struct TraceCableRun: View {
    let segment: TraceSegmentSnapshot
    let isStaged: Bool
    let isBusy: Bool
    let onStage: (TraceSegmentSnapshot) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NettworkSpacing.xSmall) {
            if segment.kind == .cable {
                IdentifierTag(segment.label).accessibilityLabel("Cable \(segment.label)")
            } else {
                Text(segment.label).font(.footnote.weight(.medium))
            }
            if let detail = segment.detail {
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            if segment.workOrderRequest != nil {
                let isPlanned = isStaged || segment.isPlanned
                Button {
                    onStage(segment)
                } label: {
                    Text(isPlanned ? "Work planned" : "Plan disconnect").frame(minHeight: NettworkSpacing.minimumControlSize - 14)
                }
                .buttonStyle(.bordered)
                .disabled(isPlanned || isBusy)
                .accessibilityLabel(isPlanned ? "Work on \(segment.label) is planned" : "Plan disconnect of \(segment.label)")
                .accessibilityIdentifier("trace.segment.\(segment.id).stage")
            }
        }
        .padding(.vertical, NettworkSpacing.standard)
        .padding(.leading, TraceLayout.railWidth + NettworkSpacing.standard)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Drawn behind the row, so the line always reaches the next port.
        .background(alignment: .leading) { TraceRail(kind: segment.kind) }
    }
}
