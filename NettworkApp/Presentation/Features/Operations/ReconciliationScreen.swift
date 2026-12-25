import FeatureContracts
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

@MainActor
@Observable
final class ReconciliationViewModel {
    private(set) var comparisons: [ReconciliationComparison] = []
    private(set) var createdCorrectiveWorkOrderID: ObjectID?
    private(set) var errorMessage: String?
    private(set) var isCreating = false
    private(set) var isLoading = false
    private(set) var hasLoadFailed = false
    /// False where the runtime has no way to resolve a case.
    let offersCorrectiveWorkOrders: Bool
    private let service: any ReconciliationFeatureService
    private let onStagedWorkOrder: @MainActor (ObjectID) async -> Void

    init(
        service: any ReconciliationFeatureService,
        offersCorrectiveWorkOrders: Bool = true,
        onStagedWorkOrder: @escaping @MainActor (ObjectID) async -> Void = { _ in }
    ) {
        self.service = service
        self.offersCorrectiveWorkOrders = offersCorrectiveWorkOrders
        self.onStagedWorkOrder = onStagedWorkOrder
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            comparisons = try await service.unresolvedComparisons()
            hasLoadFailed = false
            errorMessage = nil
        } catch {
            hasLoadFailed = true
            errorMessage = error.localizedDescription
        }
    }

    func createCorrectiveWorkOrder(for comparison: ReconciliationComparison, authorization: OperationsAuthorization) async {
        guard !isCreating else { return }
        guard authorization.permitsPrivilegedAction else {
            errorMessage = "A fresh technician or administrator authorization is required."
            return
        }
        isCreating = true
        defer { isCreating = false }
        do {
            let id = try await service.createCorrectiveWorkOrder(
                for: comparison.id,
                authorization: authorization
            )
            createdCorrectiveWorkOrderID = id
            await onStagedWorkOrder(id)
            await refresh()
        } catch { errorMessage = error.localizedDescription }
    }

    func dismissError() {
        errorMessage = nil
    }
}

struct ReconciliationScreen: View {
    @State private var model: ReconciliationViewModel
    let authorization: OperationsAuthorization

    init(model: ReconciliationViewModel, authorization: OperationsAuthorization) {
        _model = State(initialValue: model)
        self.authorization = authorization
    }

    var body: some View {
        List {
            Section {
                NettworkPageHeader(
                    "Reconciliation",
                    subtitle: "Compare what was planned with what is stored now, then correct it through a work order.",
                    systemImage: "arrow.triangle.merge"
                )
            }
            .listRowInsets(EdgeInsets())

            if model.hasLoadFailed {
                Section {
                    NettworkNotice(
                        "Comparisons could not be loaded",
                        message: "There may be unresolved comparisons that are not shown. Refresh to try again.",
                        style: .warning
                    )
                }
            }
            if !model.comparisons.isEmpty {
                ForEach(model.comparisons, content: comparisonSection)
            } else if model.isLoading {
                Section { NettworkLoadingState("Loading comparisons") }
            } else if !model.hasLoadFailed {
                Section {
                    NettworkEmptyState(
                        "No unresolved comparisons",
                        systemImage: "arrow.triangle.merge",
                        message: "Refresh to check the current workspace for unresolved comparisons."
                    )
                }
            }
        }
        .navigationTitle("Reconciliation")
        .toolbar {
            Button {
                Task { await model.refresh() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(model.isLoading)
            .accessibilityIdentifier("reconciliation.refresh")
        }
        .refreshable { await model.refresh() }
        .task { await model.refresh() }
        .refreshesWithWorkspace { await model.refresh() }
        .errorAlert("Reconciliation unavailable", message: model.errorMessage) { model.dismissError() }
        .safeAreaInset(edge: .bottom) {
            if model.createdCorrectiveWorkOrderID != nil {
                Label("The corrective work order was added to Work Orders", systemImage: "checkmark.seal")
                    .font(.footnote)
                    .padding()
                    .background(.thinMaterial, in: Capsule())
            }
        }
    }

    private func comparisonSection(_ comparison: ReconciliationComparison) -> some View {
        Section {
            Text("Check the difference below before you add a corrective work order.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            LabeledContent("Base", value: comparison.baseSummary)
            LabeledContent("Intended", value: comparison.intendedSummary)
            LabeledContent("Current", value: comparison.currentSummary)
            if comparison.isSecurityEvent {
                NettworkNotice(
                    "Security-sensitive reconciliation",
                    message: "Check this comparison carefully before you add corrective work.",
                    style: .critical
                )
            }
            if model.offersCorrectiveWorkOrders {
                Button("Create corrective work order") {
                    Task { await model.createCorrectiveWorkOrder(for: comparison, authorization: authorization) }
                }
                .disabled(!authorization.permitsPrivilegedAction || model.isCreating)
                .accessibilityIdentifier("reconciliation.corrective-work-order.\(comparison.id)")
            } else {
                Text("Corrective work orders cannot be created in this local workspace.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                Text(comparison.title)
                Text(comparison.reason).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
