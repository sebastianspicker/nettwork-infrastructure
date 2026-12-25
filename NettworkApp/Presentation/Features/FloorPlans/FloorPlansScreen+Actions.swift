import ContentSafety
import NetworkModel
import SwiftUI
import WorkspaceChangeControl

extension FloorPlansScreen {
    func requestAttachmentImport() {
        guard let context = attachmentAuthorization?() else { return }
        if let source = importSource?() {
            Task {
                await model.beginAttachmentImport(
                    source: source,
                    authorization: context,
                    previewAuthorization: { previewAuthorization?() }
                )
            }
        } else if pickedContent != nil {
            isAttachmentImporterPresented = true
        }
    }

    func selectAttachmentForImport(_ result: Result<[URL], Error>) {
        guard let context = attachmentAuthorization?(), let pickedContent else { return }
        Task {
            await model.importPickedAttachment(
                source: { try PickedContentSources.openSelection(result, open: pickedContent.file) },
                authorization: context,
                previewAuthorization: { previewAuthorization?() }
            )
        }
    }

    func requestSelectedPDFPageSanitization() {
        guard let context = attachmentAuthorization?() else { return }
        Task {
            await model.sanitizeSelectedPDFPage(
                authorization: context,
                previewAuthorization: { previewAuthorization?() }
            )
        }
    }

    func requestAttachmentCleanup() {
        guard let context = attachmentAuthorization?() else { return }
        Task {
            await model.cleanupAttachment(authorization: context)
            // The plan that was in use before the import is still the current one.
            if model.stagedDescriptor == nil, let context = previewAuthorization?() {
                await model.loadPersistedFloorPlan(authorization: context)
            }
        }
    }

    func requestAttachmentPreviewRetry() {
        guard let context = previewAuthorization?() else { return }
        Task { await model.retryAttachmentPreview(authorization: context) }
    }

    func requestAssetWorkOrder() {
        Task { await model.stageAssetWorkOrder(authorization: authorization) }
    }

    func requestAssetBinding() {
        guard let context = attachmentAuthorization?() else { return }
        Task { await model.bindAsset(authorization: context) }
    }

    func addAnchor() {
        guard let uuid = UUID(uuidString: newObjectID) else { return }
        newObjectID = ""
        Task { await model.addAnchor(for: ObjectID(uuid), authorization: authorization) }
    }

    func addSelectedAnchor() {
        guard let object = selectedAnchorObject else { return }
        selectedAnchorObject = nil
        Task { await model.addAnchor(for: object.id, authorization: authorization) }
    }

    func moveAnchor(_ move: FloorPlanPendingMove) {
        Task { await model.move(anchor: move.anchor, normalizedX: move.x, normalizedY: move.y, authorization: authorization) }
    }

    func removeAnchor(_ anchor: FloorPlanAnchor) {
        Task { await model.remove(anchor: anchor, authorization: authorization) }
    }

    func floorPlanAttachmentStatus(_ state: FloorPlanAttachmentState) -> String {
        switch state {
        case .idle: "No import in progress."
        case .inspectingPDF: "Reading the PDF pages."
        case .awaitingPDFPageSelection(let inspection): "Choose one of \(inspection.pageCount) PDF pages."
        case .sanitizing: "Checking and converting the file."
        case .staged: "The floor plan is ready to use."
        case .cleaningUp: "Discarding the imported file."
        case .failed(let message): message
        }
    }
}
