import ContentSafety
import FeatureContracts
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

struct FloorPlansScreen: View {
    @State var model: FloorPlanViewModel
    let authorization: OperationsAuthorization
    /// The app integration owns file importer presentation and supplies only an
    /// already-authorized opaque source here, never a feature-controlled URL.
    let importSource: (() -> (any OpaqueContentSource)?)?
    /// Platform factories for a file the user picks in-app when the organization
    /// supplies no `importSource`.
    let pickedContent: PickedContentSources?
    let attachmentAuthorization: (() -> AuthorizedOperationContext?)?
    /// Must mint a current `.readAttachment` context after sanitization; the
    /// import context is intentionally `.createAttachment` and cannot be reused.
    let previewAuthorization: (() -> AuthorizedOperationContext?)?
    let objectDestination: (@MainActor (ObjectID) -> AnyView)?
    let inventory: InventoryExploreModel?
    let statusAnnouncer: any AccessibilityStatusAnnouncing
    @State private var showAccessibleList = false
    @State var newObjectID = ""
    @State var isAttachmentImporterPresented = false
    @State var selectedAnchorObject: InventorySearchResult?
    @State private var showObjectPicker = false
    @State private var pendingAnchorRemoval: FloorPlanAnchor?
    @State private var pendingAnchorMove: FloorPlanPendingMove?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @MainActor init(
        model: FloorPlanViewModel,
        authorization: OperationsAuthorization,
        importSource: (() -> (any OpaqueContentSource)?)? = nil,
        pickedContent: PickedContentSources? = nil,
        attachmentAuthorization: (() -> AuthorizedOperationContext?)? = nil,
        previewAuthorization: (() -> AuthorizedOperationContext?)? = nil,
        objectDestination: (@MainActor (ObjectID) -> AnyView)? = nil,
        inventory: InventoryExploreModel? = nil,
        statusAnnouncer: any AccessibilityStatusAnnouncing = AccessibilityStatusAnnouncer()
    ) {
        _model = State(initialValue: model)
        self.authorization = authorization
        self.importSource = importSource
        self.pickedContent = pickedContent
        self.attachmentAuthorization = attachmentAuthorization
        self.previewAuthorization = previewAuthorization
        self.objectDestination = objectDestination
        self.inventory = inventory
        self.statusAnnouncer = statusAnnouncer
    }

    var body: some View {
        @Bindable var model = model
        planAndControls(model: $model)
            .navigationTitle("Floor Plans")
            .task {
                guard let context = previewAuthorization?() else { return }
                await model.loadPersistedFloorPlan(authorization: context)
            }
            .refreshesWithWorkspace {
                // A plan being imported or a marker being moved is unsaved work; the next visit loads the rest.
                guard model.canBeginAttachmentImport, pendingAnchorMove == nil, let context = previewAuthorization?() else { return }
                await model.loadPersistedFloorPlan(authorization: context)
            }
            .sheet(isPresented: $showAccessibleList) {
                FloorPlanAnchorList(
                    model: model,
                    authorization: authorization,
                    objectDestination: objectDestination,
                    onDone: { showAccessibleList = false },
                    remove: removeAnchor
                )
            }
            .sheet(isPresented: $showObjectPicker) {
                if let inventory {
                    FloorPlanObjectPicker(model: inventory) { result in
                        selectedAnchorObject = result
                        showObjectPicker = false
                    }
                }
            }
            .floorPlanAnchorRemovalDialog(
                anchor: $pendingAnchorRemoval,
                label: model.label,
                remove: removeAnchor
            )
            .confirmationDialog("Move this anchor?", isPresented: isConfirmingMove, titleVisibility: .visible, presenting: pendingAnchorMove) { move in
                Button("Plan move") { moveAnchor(move) }
            } message: { move in
                Text("Adds a work order that moves the marker for \(model.label(for: move.anchor)). The plan changes when it is completed.")
            }
            .fileImporter(
                isPresented: $isAttachmentImporterPresented,
                allowedContentTypes: PickedContentSources.pickerTypes(for: .floorPlan),
                allowsMultipleSelection: false,
                onCompletion: selectAttachmentForImport
            )
            .onChange(of: model.attachmentState) { _, state in
                statusAnnouncer.announce(floorPlanAttachmentStatus(state))
            }
            .onChange(of: model.assetActionError) { _, error in
                if let error { statusAnnouncer.announce(error) }
            }
            .onChange(of: model.anchorActionError) { _, error in
                if let error { statusAnnouncer.announce(error) }
            }
    }

    private func planAndControls(model: Bindable<FloorPlanViewModel>) -> some View {
        let plan = model.wrappedValue
        return ScrollView {
            VStack(spacing: NettworkSpacing.standard) {
                NettworkPageHeader("Floor plans", subtitle: "See where devices and outlets are on this floor.", systemImage: "map")
                    .padding(.horizontal, NettworkSpacing.medium)
                FloorPlanCanvas(
                    previewState: plan.previewState, anchors: plan.filteredAnchors, label: plan.label,
                    pendingMove: $pendingAnchorMove, isBusy: plan.isAnchorActionInFlight
                ) { pendingAnchorRemoval = $0 }
                // The plan keeps most of the window; the controls below it scroll into view.
                .containerRelativeFrame(.vertical) { height, _ in max(320, height * 0.62) }
                .padding(.horizontal)
                controls(model: model)
            }
            .padding(.bottom)
        }
    }

    private var isConfirmingMove: Binding<Bool> {
        Binding(get: { pendingAnchorMove != nil }, set: { if !$0 { pendingAnchorMove = nil } })
    }

    @ViewBuilder private func controls(model: Bindable<FloorPlanViewModel>) -> some View {
        VStack(spacing: 8) {
            adaptiveControlLayout {
                TextField("Search anchors", text: model.searchText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("floor-plan.search")
                Button {
                    showAccessibleList = true
                } label: {
                    Label("Anchor list", systemImage: "list.bullet")
                }
                .buttonStyle(.bordered)
                .keyboardShortcut("l", modifiers: [.command])
                .accessibilityIdentifier("floor-plan.accessible-list")
                Button {
                    requestAttachmentImport()
                } label: {
                    Label("Import floor plan", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .disabled(
                    (importSource == nil && pickedContent == nil)
                        || attachmentAuthorization == nil
                        || previewAuthorization == nil
                        || !model.wrappedValue.canBeginAttachmentImport
                )
                .accessibilityIdentifier("floor-plan.import")
            }
            .padding([.horizontal, .top])
            anchorControls(model: model)
            attachmentStatus
            if let error = model.wrappedValue.anchorActionError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(NettworkStatusRole.conflict.color)
                    .padding(.horizontal)
                    .accessibilityStatus(error, identifier: "floor-plan.anchor-action-error")
            }
            if !model.wrappedValue.pendingAnchorWorkOrderIDs.isEmpty {
                Label(
                    "Changes waiting in Work Orders: \(model.wrappedValue.pendingAnchorWorkOrderIDs.count). The plan updates when they are completed.",
                    systemImage: "clock.badge.exclamationmark"
                )
                .font(.footnote)
                .foregroundStyle(NettworkStatusRole.pending.color)
                .padding(.horizontal)
                .accessibilityStatus(
                    "\(model.wrappedValue.pendingAnchorWorkOrderIDs.count) marker changes are waiting in Work Orders.",
                    identifier: "floor-plan.pending-anchor-work"
                )
            }
        }
    }

    private func anchorControls(model: Bindable<FloorPlanViewModel>) -> some View {
        FloorPlanAnchorControls(
            selectedObject: $selectedAnchorObject,
            rawObjectID: $newObjectID,
            canChooseObject: inventory != nil,
            permitsPrivilegedAction: authorization.permitsPrivilegedAction,
            isActionInFlight: model.wrappedValue.isAnchorActionInFlight,
            chooseObject: { showObjectPicker = true },
            addSelected: addSelectedAnchor,
            addByIdentifier: addAnchor
        )
    }

    private var attachmentStatus: some View {
        FloorPlanAttachmentStatusView(
            model: model,
            permitsPrivilegedAction: authorization.permitsPrivilegedAction,
            hasAttachmentAuthorization: attachmentAuthorization != nil,
            hasPreviewAuthorization: previewAuthorization != nil,
            sanitizeSelectedPage: requestSelectedPDFPageSanitization,
            cleanup: requestAttachmentCleanup,
            retryPreview: requestAttachmentPreviewRetry,
            stageWorkOrder: requestAssetWorkOrder,
            bindAsset: requestAssetBinding
        )
    }

    private var adaptiveControlLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize || horizontalSizeClass == .compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NettworkSpacing.small))
            : AnyLayout(HStackLayout(spacing: NettworkSpacing.small))
    }
}
