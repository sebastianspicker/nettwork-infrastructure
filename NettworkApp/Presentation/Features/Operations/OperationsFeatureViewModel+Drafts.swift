import FeatureContracts
import Foundation
import NetworkModel

struct DraftEdit: Equatable {
    var title: String
    var ticket: String
    var notes: String
}

@MainActor
extension OperationsFeatureViewModel {
    /// A draft without planned changes can never pass validation.
    var isBlankDraft: Bool { draft.operations.isEmpty && draft.resourceKeys.isEmpty }

    var openWorkOrderRows: [OperationsWorkOrderRow] { workOrderRows.filter { !$0.isFinished } }

    func finishedWorkOrderRows(matching query: String = "") -> [OperationsWorkOrderRow] {
        let finished = workOrderRows.filter(\.isFinished)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return finished }
        return finished.filter { row in
            row.title.localizedStandardContains(needle) || row.ticket?.localizedStandardContains(needle) == true
        }
    }

    /// The open draft can go only while nothing is reserved or prepared for it.
    func canDiscardStagedDraft(_ id: ObjectID) -> Bool {
        lifecycleOperation == nil && (id != draft.id || (!isWorkOrderFinished && canSelectStagedDraft))
    }

    func discardStagedDraft(_ id: ObjectID) async {
        guard canDiscardStagedDraft(id) else {
            fail("Discard the prepared evidence or cancel the reservation before you delete this planned change.")
            return
        }
        guard let operation = beginLifecycleOperation() else { return }
        defer { finishLifecycleOperation(operation) }
        do {
            try await service.discardStagedDraft(id: id)
        } catch {
            fail(error)
            return
        }
        discardedDraftIDs.insert(id)
        draftEdits[id] = nil
        stagedDrafts.removeAll { $0.id == id }
        lastError = nil
        guard draft.id == id else { return }
        evidenceItems = []
        draft = WorkOrderDraft()
        validation = .unvalidated
        validatedDraft = nil
        phase = .editing
        phaseBeforeFailure = nil
    }

    func rememberDraftEdits() {
        guard let staged = stagedDrafts.first(where: { $0.id == draft.id }) else { return }
        let edit = DraftEdit(title: draft.title, ticket: draft.ticket, notes: draft.notes)
        let original = DraftEdit(title: staged.title, ticket: staged.ticket, notes: staged.notes)
        draftEdits[draft.id] = edit == original ? nil : edit
    }

    func restoringEdits(to staged: WorkOrderDraft) -> WorkOrderDraft {
        guard let edit = draftEdits[staged.id] else { return staged }
        var restored = staged
        restored.title = edit.title
        restored.ticket = edit.ticket
        restored.notes = edit.notes
        return restored
    }
}

extension OperationsWorkOrderRow {
    var isFinished: Bool { status == .completed || status == .cancelled }
}
