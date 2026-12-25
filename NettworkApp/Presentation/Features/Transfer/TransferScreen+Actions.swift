import FeatureContracts
import Foundation
import ImportExport
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

extension TransferScreen {
    func beginDryRun() {
        guard let context = importAuthorization?() else { return }
        if let document = importDocument?() {
            Task { await model.dryRunCSV(source: document, authorization: context) }
        } else if csvPackageSource != nil {
            importsCSVSelection = true
            isImporterPresented = true
        }
    }

    var canReviewCSVImport: Bool {
        (importDocument != nil || csvPackageSource != nil) && importAuthorization != nil && model.canBeginCSVDryRun
    }

    func completeImportSelection(_ result: Result<[URL], Error>) {
        if importsCSVSelection {
            selectCSVForDryRun(result)
        } else {
            selectArchiveForRestore(result)
        }
    }

    func selectCSVForDryRun(_ result: Result<[URL], Error>) {
        guard let context = importAuthorization?(), let csvPackageSource else { return }
        Task { await model.dryRunSelectedCSVPackage(result, open: csvPackageSource, authorization: context) }
    }

    func activateImport(_ plan: ImportPlan) {
        Task { await model.activateCSV(expectedPlan: plan) }
    }

    var pendingCSVActivationDialog: Binding<Bool> {
        Binding(
            get: { pendingCSVActivation != nil },
            set: { if !$0 { pendingCSVActivation = nil } }
        )
    }

    var pendingArchiveRestoreDialog: Binding<Bool> {
        Binding(
            get: { pendingArchiveRestore != nil },
            set: { if !$0 { pendingArchiveRestore = nil } }
        )
    }

    func beginCSVExport() {
        guard let context = csvExportAuthorization?() else { return }
        csvExportHandoffMessage = nil
        Task { await model.exportCSV(authorization: context) }
    }

    func beginCSVExportHandoff(to destination: any CSVWorkspaceExportDestination) {
        Task {
            do {
                try await model.handoffCSVExport(to: destination)
                csvExportHandoffMessage = "CSV files were handed to the configured export destination."
            } catch {
                csvExportHandoffMessage = error.localizedDescription
            }
        }
    }

    func beginDefaultCSVExportHandoff() {
        Task {
            do {
                let document = try await model.prepareCSVExportHandoff()
                csvWorkspaceExportDocument = try NettworkCSVWorkspaceDocument(exportDocument: document)
                isCSVWorkspaceExporterPresented = true
            } catch {
                csvExportHandoffMessage = error.localizedDescription
            }
        }
    }

    var csvWorkspaceExportFilename: String { "nettwork-workspace-csv" }

    func completeCSVWorkspaceExport(_ result: Result<URL, Error>) {
        switch result {
        case .success:
            Task {
                do {
                    try await model.validateCSVExportHandoff()
                    csvExportHandoffMessage = "CSV workspace saved to the selected location."
                } catch {
                    csvExportHandoffMessage = error.localizedDescription
                }
            }
        case .failure(let error):
            csvExportHandoffMessage = error.localizedDescription
        }
    }

    func beginExport() {
        guard let context = exportAuthorization?() else { return }
        model.archiveSaveMessage = nil
        Task { await model.exportArchive(authorization: context) }
    }

    func beginVerifyRestore() {
        guard restoreAuthorization != nil, model.canBeginArchiveVerification else { return }
        model.archiveSaveMessage = nil
        if let source = restoreSource?() {
            verifyRestore(source: source)
        } else {
            importsCSVSelection = false
            isImporterPresented = true
        }
    }

    func restoreArchive(_ pending: PendingArchiveRestore) {
        Task {
            await model.restoreArchive(
                expectedApproval: pending.approval,
                presentation: pending.presentation
            )
        }
    }

    var archiveFilename: String {
        guard case .exported(let document) = model.archiveState else { return "nettworkarchive" }
        return "nettwork-\(document.manifest.workspaceID).nettworkarchive"
    }

    func presentArchiveExporter(for _: ArchiveExportDocument) {
        Task {
            do {
                try await model.validateArchiveExportHandoff()
                archiveDocument = NettworkArchiveDocument()
                isArchiveExporterPresented = true
            } catch {
                model.archiveSaveMessage = error.localizedDescription
            }
        }
    }

    func completeArchiveExport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            Task {
                // The write can be up to the archive size limit; keep it off the main actor.
                await model.saveArchive(
                    publish: { document in try await Task.detached { try NettworkArchiveDocument.publish(document, to: url) }.value },
                    discardPlaceholder: { NettworkArchiveDocument.discardUnpublishedPlaceholder(at: url) })
            }
        case .failure(let error):
            model.archiveSaveMessage = error.localizedDescription
        }
    }

    func selectArchiveForRestore(_ result: Result<[URL], Error>) {
        guard let context = restoreAuthorization?() else { return }
        Task {
            do {
                let urls = try result.get()
                guard let url = urls.first, let archivePackageSource else {
                    throw TransferDocumentError.invalidPackage
                }
                // Indexing walks the whole package; keep it off the main actor.
                let source = try await Task.detached { try archivePackageSource(url) }.value
                verifyRestore(source: source, authorization: context)
            } catch {
                model.reportArchiveSelectionFailure(error)
            }
        }
    }

    func verifyRestore(source: any ArchiveEntrySource, authorization: AuthorizedOperationContext? = nil) {
        guard let context = authorization ?? restoreAuthorization?() else {
            (source as? any ArchiveEntrySourceAccessLifetime)?.close()
            return
        }
        Task { await model.verifyRestore(source: source, authorization: context) }
    }

    func csvStatus(_ state: CSVTransferState) -> String {
        switch state {
        case .idle: "CSV import is idle."
        case .dryRunning: "Validating CSV without changing the workspace."
        case .awaitingActivation(let plan): "CSV import validated for \(plan.totalRecordCount) records and awaiting activation."
        case .activating: "Activating the validated CSV import."
        case .activated: "CSV import activated by the authorized service."
        case .failed(let message): message
        }
    }

    func archiveStatus(_ state: ArchiveTransferState) -> String {
        switch state {
        case .idle: "Archive transfer is idle."
        case .exporting: "Creating the verified archive."
        case .exported: "Verified archive export is ready to save."
        case .verifyingRestore: "Verifying archive before any restore."
        case .readyToRestore: "Verified archive is ready for explicit restore confirmation."
        case .restoring: "Restoring the archive."
        case .restored: "Archive restore completed by the authorized service."
        case .failed(let message): message
        }
    }
}
