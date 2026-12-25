import FeatureContracts
import NetworkModel
import SwiftUI

/// The plan image with its markers. It can be zoomed and panned but never leaves its frame.
struct FloorPlanCanvas: View {
    let previewState: FloorPlanPreviewState
    let anchors: [FloorPlanAnchor]
    let label: (FloorPlanAnchor) -> String
    @Binding var pendingMove: FloorPlanPendingMove?
    let isBusy: Bool
    let requestRemoval: (FloorPlanAnchor) -> Void

    @State private var zoom = 1.0
    @State private var offset = CGSize.zero
    @State private var canvasSize = CGSize.zero
    @GestureState private var liveMagnification = 1.0
    @GestureState private var panTranslation = CGSize.zero

    var body: some View {
        GeometryReader { proxy in
            let plan = FloorPlanCanvasLayout.imageRect(imageSize: imageSize, in: proxy.size)
            let scale = FloorPlanCanvasLayout.clampedZoom(zoom * liveMagnification)
            ZStack {
                preview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                ForEach(anchors) { marker($0, in: plan) }
            }
            .coordinateSpace(name: "floorPlanCanvas")
            .scaleEffect(scale)
            .offset(FloorPlanCanvasLayout.clampedOffset(offset + panTranslation, zoom: scale, in: proxy.size))
            .gesture(pan, including: zoom > 1 ? .all : .subviews)
            .simultaneousGesture(magnification)
        }
        .onGeometryChange(for: CGSize.self, of: \.size) { canvasSize = $0 }
        .background(.quaternary.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: NettworkRadius.panel))
        .contentShape(RoundedRectangle(cornerRadius: NettworkRadius.panel))
        .overlay(alignment: .bottomTrailing) { zoomControls }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Floor plan")
        .accessibilityHint("The anchor list has the same markers as text.")
    }

    private var zoomControls: some View {
        HStack(spacing: 0) {
            zoomButton("Zoom out", systemImage: "minus.magnifyingglass", isDisabled: zoom <= 1) { setZoom(zoom / 1.5) }
            zoomButton("Zoom in", systemImage: "plus.magnifyingglass", isDisabled: zoom >= FloorPlanCanvasLayout.maximumZoom) { setZoom(zoom * 1.5) }
            zoomButton("Reset view", systemImage: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", isDisabled: zoom == 1) { setZoom(1) }
                .accessibilityIdentifier("floor-plan.reset-view")
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: NettworkRadius.panel))
        .padding(NettworkSpacing.small)
    }

    private func zoomButton(_ title: String, systemImage: String, isDisabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .nettworkMinimumControlTarget()
        }
        .buttonStyle(.borderless)
        .disabled(isDisabled)
        .help(title)
    }

    private func setZoom(_ value: Double) {
        zoom = FloorPlanCanvasLayout.clampedZoom(value)
        offset = zoom == 1 ? .zero : FloorPlanCanvasLayout.clampedOffset(offset, zoom: zoom, in: canvasSize)
    }

    private func marker(_ anchor: FloorPlanAnchor, in plan: CGRect) -> some View {
        let move = pendingMove.flatMap { $0.id == anchor.id ? $0 : nil }
        let name = label(anchor)
        return NavigationLink(value: AppRoute.object(anchor.objectID.rawValue)) {
            Label(name, systemImage: move == nil ? "mappin.circle.fill" : "mappin.and.ellipse.circle.fill")
                .labelStyle(.iconOnly)
                .font(.title2)
                .nettworkMinimumControlTarget()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.nettworkAccent)
        .help(name)
        .position(x: plan.minX + (move?.x ?? anchor.x) * plan.width, y: plan.minY + (move?.y ?? anchor.y) * plan.height)
        .accessibilityLabel("\(name), \(Int(anchor.x * 100)) percent across, \(Int(anchor.y * 100)) percent down")
        .accessibilityIdentifier("floor-plan.anchor.\(anchor.id)")
        .gesture(
            DragGesture(coordinateSpace: .named("floorPlanCanvas")).onEnded { value in
                guard !isBusy, plan.width > 0, plan.height > 0 else { return }
                pendingMove = FloorPlanPendingMove(
                    anchor: anchor,
                    x: min(max((value.location.x - plan.minX) / plan.width, 0), 1),
                    y: min(max((value.location.y - plan.minY) / plan.height, 0), 1))
            }
        )
        .contextMenu {
            Button("Remove anchor", role: .destructive) { requestRemoval(anchor) }
                .disabled(isBusy)
                .accessibilityIdentifier("floor-plan.remove-anchor.\(anchor.id)")
        }
    }

    private var imageSize: CGSize? {
        guard case .rendered(let preview) = previewState else { return nil }
        return CGSize(width: preview.image.width, height: preview.image.height)
    }

    @ViewBuilder
    private var preview: some View {
        switch previewState {
        case .idle:
            placeholder("No floor plan yet", systemImage: "map", description: "Import an image or a PDF page to see it here.")
        case .loading:
            ProgressView("Drawing the floor plan")
        case .rendered(let preview):
            Image(decorative: preview.image, scale: 1, orientation: .up)
                .resizable()
                .scaledToFit()
                .accessibilityLabel(preview.accessibilityDescription)
        case .cancelled:
            placeholder("Import cancelled", systemImage: "xmark.circle", description: "Import the file again to see it here.")
        case .failed(let reason):
            placeholder(
                "The floor plan cannot be shown", systemImage: "exclamationmark.triangle",
                description: "\(reason) The markers are still in the anchor list.")
        }
    }

    private func placeholder(_ title: String, systemImage: String, description: String) -> some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(description))
    }

    private var pan: some Gesture {
        DragGesture()
            .updating($panTranslation) { value, state, _ in state = value.translation }
            .onEnded { value in offset = FloorPlanCanvasLayout.clampedOffset(offset + value.translation, zoom: zoom, in: canvasSize) }
    }

    private var magnification: some Gesture {
        MagnifyGesture()
            .updating($liveMagnification) { value, state, _ in state = Double(value.magnification) }
            .onEnded { value in setZoom(zoom * Double(value.magnification)) }
    }
}

private func + (lhs: CGSize, rhs: CGSize) -> CGSize {
    CGSize(width: lhs.width + rhs.width, height: lhs.height + rhs.height)
}
