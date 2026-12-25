import FeatureContracts
import Foundation
import ImportExport
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

@MainActor
@Observable
final class TemplateCatalogModel {
    private var loadGeneration: UInt64 = 0
    private var detailGeneration: UInt64 = 0
    private let query: any TemplateCatalogQuerying
    private let requests: any TemplateChangeRequesting
    private let account: AccountContext
    private let onStagedWorkOrder: (@MainActor (ObjectID) async -> Void)?

    let policy: TemplateAdministrationPolicy
    private(set) var state: InventoryPresentationState = .loading
    private(set) var items: [TemplateCatalogItem] = []
    private(set) var impacts: [TemplateMigrationImpactSnapshot] = []
    private(set) var selectedTemplate: DeviceType?
    private(set) var migrationPlans: [DeviceTemplateMigrationPlan] = []
    private(set) var moduleTemplates: [ModuleTemplate] = []
    private(set) var detailMessage: String?
    private(set) var lastStagedWorkOrderID: ObjectID?
    private(set) var impactPhase: TemplateImpactPhase = .loading
    /// Why the last request from an open sheet was not staged.
    private(set) var stagingFailure: InventoryPresentationState?
    var migrationSelection: Set<ObjectID> = [] {
        didSet {
            if migrationSelection != oldValue { isCableReviewAcknowledged = false }
        }
    }
    var isCableReviewAcknowledged = false
    private(set) var migrationDeviceNames: [ObjectID: String] = [:]
    private let deviceNames: @Sendable ([ObjectID]) async -> [ObjectID: String]

    init(
        account: AccountContext,
        policy: TemplateAdministrationPolicy,
        query: any TemplateCatalogQuerying,
        requests: any TemplateChangeRequesting,
        onStagedWorkOrder: (@MainActor (ObjectID) async -> Void)? = nil,
        deviceNames: @escaping @Sendable ([ObjectID]) async -> [ObjectID: String] = { _ in [:] }
    ) {
        self.account = account
        self.policy = policy
        self.query = query
        self.requests = requests
        self.onStagedWorkOrder = onStagedWorkOrder
        self.deviceNames = deviceNames
    }

    func beginMigrationReview(of plans: [DeviceTemplateMigrationPlan]) async {
        let ids = plans.map(\.deviceID)
        migrationSelection = Set(ids)
        isCableReviewAcknowledged = false
        migrationDeviceNames = await deviceNames(ids)
    }

    func resetStagingFailure() {
        guard let failure = stagingFailure else { return }
        stagingFailure = nil
        if state == failure { state = items.isEmpty ? .empty : .ready }
    }

    var canRequestChanges: Bool {
        if case .allowed = policy { return true }
        return false
    }

    var permissionMessage: String {
        switch policy {
        case .allowed: "You can plan template changes."
        case .readOnly: "Only administrators can change templates."
        case .denied(let reason): reason
        }
    }

    func load() async {
        guard !Task.isCancelled else { return }
        loadGeneration &+= 1
        let generation = loadGeneration
        do {
            async let catalog = query.catalog(in: account.namespace)
            async let modules = query.moduleTemplates(in: account.namespace)
            let loaded = try await (catalog, modules)
            guard generation == loadGeneration, !Task.isCancelled else { return }
            items = loaded.0
            moduleTemplates = loaded.1
            state = items.isEmpty ? .empty : .ready
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return }
            state = .offline("Template catalog is unavailable offline.")
        }
    }

    func loadDetails(for id: ObjectID) async {
        guard !Task.isCancelled else { return }
        detailGeneration &+= 1
        let generation = detailGeneration
        selectedTemplate = nil
        impacts = []
        impactPhase = .loading
        migrationPlans = []
        detailMessage = nil

        let query = self.query
        let namespace = account.namespace
        async let templateResult = Self.readDetail { try await query.template(id: id, in: namespace) }
        async let impactResult = Self.readDetail { try await query.migrationImpact(templateID: id, in: namespace) }
        async let planResult = Self.readDetail { try await query.migrationPlans(templateID: id, in: namespace) }

        guard publishDetail(await templateResult, generation: generation, message: { $0.localizedDescription }, update: { selectedTemplate = $0 }) else {
            return
        }
        let loadedImpacts = await impactResult
        guard publishDetail(loadedImpacts, generation: generation, message: { _ in "Migration impact could not be loaded." }, update: { impacts = $0 })
        else {
            return
        }
        if case .success = loadedImpacts { impactPhase = .loaded } else { impactPhase = .failed }
        _ = publishDetail(await planResult, generation: generation, message: { $0.localizedDescription }, update: { migrationPlans = $0 })
    }

    nonisolated private static func readDetail<Value: Sendable>(
        _ operation: @Sendable () async throws -> Value
    ) async -> Result<Value, any Error> {
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }

    private func publishDetail<Value>(
        _ result: Result<Value, any Error>, generation: UInt64,
        message: (any Error) -> String, update: (Value) -> Void
    ) -> Bool {
        guard generation == detailGeneration, !Task.isCancelled else { return false }
        switch result {
        case .success(let value):
            update(value)
        case .failure(let error):
            guard !(error is CancellationError) else { return false }
            detailMessage = detailMessage ?? message(error)
        }
        return true
    }

    @discardableResult
    func stage(_ request: TemplateChangeRequest) async -> ObjectID? {
        await stage(
            pending: "Added to Work Orders. The template does not change until it is completed.",
            conflict: "The template request conflicts with the current catalog version."
        ) { try await self.requests.stage(request, in: self.account.namespace) }
    }

    @discardableResult
    func stage(_ request: ModuleTemplateChangeRequest) async -> ObjectID? {
        await stage(
            pending: "Added to Work Orders. The module does not change until it is completed.",
            conflict: "The module template request conflicts with the current catalog version."
        ) { try await self.requests.stage(request, in: self.account.namespace) }
    }

    private func stage(pending: String, conflict: String, _ send: () async throws -> ObjectID) async -> ObjectID? {
        stagingFailure = nil
        guard canRequestChanges else {
            fail(.permissionDenied(permissionMessage))
            return nil
        }
        do {
            let workOrderID = try await send()
            lastStagedWorkOrderID = workOrderID
            state = .pending(pending)
            await onStagedWorkOrder?(workOrderID)
            return workOrderID
        } catch is CancellationError {
            return nil
        } catch {
            fail(StagingFailurePresentation.state(for: error, conflictMessage: conflict))
            return nil
        }
    }

    private func fail(_ failure: InventoryPresentationState) {
        state = failure
        stagingFailure = failure
    }
}

enum TemplateImpactPhase: Equatable {
    case loading
    case loaded
    case failed
}
