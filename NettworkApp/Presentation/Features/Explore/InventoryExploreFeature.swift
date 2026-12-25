import FeatureContracts
import Foundation
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

enum InventoryPresentationState: Equatable {
    case loading
    case ready
    case empty
    case offline(String)
    case pending(String)
    case conflict(String)
    case quarantined(String)
    case permissionDenied(String)
    case unavailable(String)

    /// The text to show, for the states that carry one.
    var message: String? {
        switch self {
        case .loading, .ready, .empty: nil
        case .offline(let message), .pending(let message), .conflict(let message),
            .quarantined(let message), .permissionDenied(let message), .unavailable(let message):
            message
        }
    }
}

@MainActor
@Observable
final class InventoryExploreModel {
    private let queryService: any InventoryQuerying
    private let historyStore: any InventoryHistoryStoring
    private var searchGeneration: UInt64 = 0
    private var selectionGeneration: UInt64 = 0
    private var historyGeneration: UInt64 = 0
    let account: AccountContext
    /// The state of the search. Opening an object never changes it.
    private(set) var state: InventoryPresentationState = .loading
    /// The state of the opened object. A search never changes it.
    private(set) var selectionState: InventoryPresentationState = .empty
    var query = InventorySearchQuery()
    private(set) var results: [InventorySearchResult] = []
    private(set) var siteOptions: [InventorySiteOption] = []
    private(set) var selectedDetails: InventoryObjectDetails?
    private(set) var favorites = Set<ObjectID>()
    private(set) var recents: [ObjectID] = []
    private(set) var favoriteResults: [InventorySearchResult] = []
    private(set) var recentResults: [InventorySearchResult] = []

    init(account: AccountContext, queryService: any InventoryQuerying, historyStore: any InventoryHistoryStoring) {
        self.account = account
        self.queryService = queryService
        self.historyStore = historyStore
    }

    func loadHistory() async {
        let scope = InventoryAccountScope(account: account)
        historyGeneration &+= 1
        let generation = historyGeneration
        async let storedRecents = historyStore.recent(in: scope)
        async let storedFavorites = historyStore.favorites(in: scope)
        let (loadedRecents, loadedFavorites) = await (storedRecents, storedFavorites)
        guard isCurrentHistory(generation, scope: scope) else { return }
        recents = loadedRecents
        favorites = loadedFavorites
        await refreshHistoryResults(in: scope, generation: generation)
    }

    func loadSiteOptions() async {
        let scope = InventoryAccountScope(account: account)
        do {
            let options = try await queryService.siteOptions(in: account.namespace)
            guard scope == InventoryAccountScope(account: account) else { return }
            siteOptions = options.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        } catch {
            guard scope == InventoryAccountScope(account: account) else { return }
            siteOptions = []
        }
    }

    func search(keepingResults: Bool = false) async {
        let scope = InventoryAccountScope(account: account)
        searchGeneration &+= 1
        let generation = searchGeneration
        if !keepingResults {
            state = .loading
            results = []
        }
        do {
            var bounded = query
            bounded.maximumResults = min(max(query.maximumResults, 1), 50)
            let found = try await queryService.search(bounded, in: account.namespace)
            try Task.checkCancellation()
            guard isCurrentSearch(generation, scope: scope) else { return }
            results = found.prefix(bounded.maximumResults).map { $0 }
            state = results.isEmpty ? .empty : .ready
        } catch is CancellationError {
            guard isCurrentSearch(generation, scope: scope) else { return }
            state = .empty
        } catch {
            guard isCurrentSearch(generation, scope: scope) else { return }
            state = .offline("The search failed. \(error.localizedDescription)")
        }
    }

    /// More objects may match than a search returns.
    var hasReachedResultLimit: Bool { results.count >= min(max(query.maximumResults, 1), 50) }

    /// Loads the results and the open object again without clearing them first.
    func refresh() async {
        await search(keepingResults: true)
        await refreshSelection()
        await loadHistory()
    }

    private func refreshSelection() async {
        guard let id = selectedDetails?.result.id else { return }
        let generation = selectionGeneration
        // After a failed read the object stays as it was; a successful read without a result means it was deleted.
        guard let details = try? await queryService.details(for: id, in: account.namespace) as InventoryObjectDetails?? else { return }
        guard isCurrentSelection(generation, scope: InventoryAccountScope(account: account)) else { return }
        if let details { applySelection(details) } else { showDeletedSelection() }
    }

    private func showDeletedSelection() {
        selectedDetails = nil
        selectionState = .unavailable("This object was deleted, or it belongs to another workspace.")
    }

    func select(_ id: ObjectID) async {
        selectionGeneration &+= 1
        let generation = selectionGeneration
        let scope = InventoryAccountScope(account: account)
        selectedDetails = nil
        selectionState = .loading
        do {
            guard let details = try await queryService.details(for: id, in: account.namespace) else {
                guard isCurrentSelection(generation, scope: scope) else { return }
                showDeletedSelection()
                return
            }
            guard isCurrentSelection(generation, scope: scope) else { return }
            applySelection(details)
            await historyStore.recordRecent(id, in: scope)
            guard isCurrentSelection(generation, scope: scope) else { return }
            historyGeneration &+= 1
            let currentHistoryGeneration = historyGeneration
            let latestRecents = await historyStore.recent(in: scope)
            guard isCurrentSelection(generation, scope: scope), isCurrentHistory(currentHistoryGeneration, scope: scope) else { return }
            recents = latestRecents
            await refreshHistoryResults(in: scope, generation: currentHistoryGeneration)
        } catch {
            guard isCurrentSelection(generation, scope: scope) else { return }
            selectionState = .offline("The object could not be loaded. Sync and try again.")
        }
    }

    func toggleFavorite(_ id: ObjectID) async {
        let scope = InventoryAccountScope(account: account)
        historyGeneration &+= 1
        let generation = historyGeneration
        let updatedFavorites = await historyStore.toggleFavorite(id, in: scope)
        guard isCurrentHistory(generation, scope: scope) else { return }
        favorites = updatedFavorites
        await refreshHistoryResults(in: scope, generation: generation)
    }

    /// A model over the same account and query service whose query, results,
    /// selection and history are independent of this one, so a secondary
    /// picker (such as Trace) cannot change Explore's filters or recents.
    func isolatedSearchModel() -> InventoryExploreModel {
        InventoryExploreModel(account: account, queryService: queryService, historyStore: DiscardingInventoryHistoryStore())
    }

    private func isCurrentSearch(_ generation: UInt64, scope: InventoryAccountScope) -> Bool {
        generation == searchGeneration && scope == InventoryAccountScope(account: account)
    }

    private func isCurrentSelection(_ generation: UInt64, scope: InventoryAccountScope) -> Bool {
        generation == selectionGeneration && scope == InventoryAccountScope(account: account)
    }

    private func isCurrentHistory(_ generation: UInt64, scope: InventoryAccountScope) -> Bool {
        generation == historyGeneration && scope == InventoryAccountScope(account: account)
    }

    private func applySelection(_ details: InventoryObjectDetails) {
        selectedDetails = details
        if details.result.isConflicted {
            selectionState = .conflict("This object has a conflict. Resolve it in Reconciliation.")
        } else if details.result.isPending {
            selectionState = .pending("Work is planned on this object.")
        } else {
            selectionState = .ready
        }
    }

    private func refreshHistoryResults(in scope: InventoryAccountScope, generation: UInt64) async {
        guard isCurrentHistory(generation, scope: scope) else { return }
        let favoriteIDs = favorites.sorted()
        let recentIDs = uniqueIDs(recents)
        let requestedIDs = uniqueIDs(favoriteIDs + recentIDs)
        let resolved = (try? await queryService.results(for: requestedIDs, in: account.namespace)) ?? []
        guard isCurrentHistory(generation, scope: scope) else { return }
        let rowsByID = Dictionary(resolved.filter { !$0.isTombstoned }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        favoriteResults = favoriteIDs.compactMap { rowsByID[$0] }
        recentResults = recentIDs.compactMap { rowsByID[$0] }
    }

    private func uniqueIDs(_ ids: [ObjectID]) -> [ObjectID] {
        var seen = Set<ObjectID>()
        return ids.filter { seen.insert($0).inserted }
    }
}

/// History sink for isolated pickers: selections are neither remembered nor
/// favourited, so they never leak into the shared Explore history.
private struct DiscardingInventoryHistoryStore: InventoryHistoryStoring {
    func recent(in scope: InventoryAccountScope) async -> [ObjectID] { [] }
    func favorites(in scope: InventoryAccountScope) async -> Set<ObjectID> { [] }
    func recordRecent(_ id: ObjectID, in scope: InventoryAccountScope) async {}
    func toggleFavorite(_ id: ObjectID, in scope: InventoryAccountScope) async -> Set<ObjectID> { [] }
}
