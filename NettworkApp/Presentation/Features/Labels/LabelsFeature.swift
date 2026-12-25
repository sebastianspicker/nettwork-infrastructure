import FeatureContracts
import Foundation
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

enum LabelSheetPreset: String, CaseIterable, Identifiable, Sendable {
    case compact
    case standard
    case large
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: "Compact"
        case .standard: "Standard"
        case .large: "Large"
        case .custom: "Custom"
        }
    }

    var configuration: LabelSheetConfiguration? {
        switch self {
        case .compact:
            LabelSheetConfiguration(columns: 5, rows: 12, marginMillimeters: 4, labelWidthMillimeters: 38, labelHeightMillimeters: 20)
        case .standard:
            LabelSheetConfiguration()
        case .large:
            LabelSheetConfiguration(columns: 2, rows: 5, marginMillimeters: 8, labelWidthMillimeters: 90, labelHeightMillimeters: 50)
        case .custom:
            nil
        }
    }

    static func matching(_ configuration: LabelSheetConfiguration) -> Self {
        allCases.first(where: { $0.configuration == configuration }) ?? .custom
    }
}

@MainActor
@Observable
final class LabelSheetModel {
    private var loadGeneration: UInt64 = 0
    private var documentGeneration: UInt64 = 0
    private let account: AccountContext
    private let source: any PrivacySafeLabelSourcing
    private let generator: any LabelPDFGenerating
    private let exporter: any LabelPDFExporting
    private let printer: any LabelPrinting

    var configuration = LabelSheetConfiguration() {
        didSet {
            selectedPreset = LabelSheetPreset.matching(configuration)
            invalidateDocument()
        }
    }
    var selectedPreset: LabelSheetPreset = .standard
    /// The objects shown for the current search, at most one PDF's worth.
    private(set) var labels: [PrivacySafeLabel] = []
    private(set) var hasMoreMatches = false
    var searchText = ""
    /// Kept by value so selected objects stay selected while the search hides them.
    private var selection: [ObjectID: PrivacySafeLabel] = [:]
    private(set) var state: InventoryPresentationState = .loading
    private(set) var document: LabelPDFDocument?

    init(
        account: AccountContext,
        source: any PrivacySafeLabelSourcing,
        generator: any LabelPDFGenerating,
        exporter: any LabelPDFExporting,
        printer: any LabelPrinting
    ) {
        self.account = account
        self.source = source
        self.generator = generator
        self.exporter = exporter
        self.printer = printer
    }

    var selectedObjectIDs: Set<ObjectID> { Set(selection.keys) }

    var selectedLabels: [PrivacySafeLabel] {
        selection.values.sorted { ($0.assetCode, $0.objectID) < ($1.assetCode, $1.objectID) }
    }

    func load() async {
        guard !Task.isCancelled else { return }
        invalidateDocument()
        labels = []
        selection = [:]
        hasMoreMatches = false
        state = .loading
        guard let loaded = await fetch() else { return }
        select(loaded)
    }

    func search() async {
        _ = await fetch()
    }

    /// Replaces the shown list; nil when the request failed or a newer one took over.
    private func fetch() async -> [PrivacySafeLabel]? {
        loadGeneration &+= 1
        let generation = loadGeneration
        let requestedText = searchText
        do {
            let page = try await source.labels(
                in: account.namespace, matching: requestedText, limit: PrivacySafeLabelValidator.maximumLabels)
            let loaded = try PrivacySafeLabelValidator.validated(page.labels)
            guard generation == loadGeneration, !Task.isCancelled else { return nil }
            labels = loaded
            hasMoreMatches = page.hasMore
            state = loaded.isEmpty && requestedText.isEmpty ? .empty : .ready
            return loaded
        } catch is CancellationError {
            return nil
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return nil }
            labels = []
            selection = [:]
            hasMoreMatches = false
            state =
                error is PrivacySafeLabelValidationError
                ? .quarantined("The label source returned a payload outside the privacy-safe label contract.")
                : .offline("The labels could not be loaded. Sync and try again.")
            return nil
        }
    }

    func applyPreset(_ preset: LabelSheetPreset) {
        guard let configuration = preset.configuration else { return }
        self.configuration = configuration
        selectedPreset = preset
    }

    func toggleSelection(for label: PrivacySafeLabel) {
        if selection.removeValue(forKey: label.objectID) == nil {
            selection[label.objectID] = label
        }
        invalidateDocument()
    }

    func selectAll() {
        select(labels)
        invalidateDocument()
    }

    func clearSelection() {
        selection = [:]
        invalidateDocument()
    }

    private func select(_ added: [PrivacySafeLabel]) {
        for label in added { selection[label.objectID] = label }
    }

    private func invalidateDocument() {
        documentGeneration &+= 1
        document = nil
    }

    func generate() async {
        guard !Task.isCancelled else { return }
        invalidateDocument()
        let generation = documentGeneration
        let requestedLabels = selectedLabels
        let requestedConfiguration = configuration
        guard !requestedLabels.isEmpty else {
            state = .unavailable("Select at least one privacy-safe label before generating a PDF.")
            return
        }
        guard requestedLabels.count <= PrivacySafeLabelValidator.maximumLabels else {
            state = .unavailable(
                "One PDF holds up to \(PrivacySafeLabelValidator.maximumLabels) labels. Clear some of the selection.")
            return
        }
        do {
            let generated = try await generator.makePDF(labels: requestedLabels, configuration: requestedConfiguration)
            guard generation == documentGeneration, !Task.isCancelled else { return }
            document = generated
            state = .ready
        } catch is CancellationError {
            return
        } catch {
            guard generation == documentGeneration, !Task.isCancelled else { return }
            state = .quarantined(error.localizedDescription)
        }
    }

    func export() async {
        guard let document else {
            state = .unavailable("Generate a PDF before exporting it.")
            return
        }
        do {
            try await exporter.export(document)
        } catch is CancellationError {
            return
        } catch {
            state = .offline("PDF export is unavailable on this device.")
        }
    }

    func printLabels() async {
        guard let document else {
            state = .unavailable("Generate a PDF before printing it.")
            return
        }
        do {
            try await printer.print(document)
        } catch is CancellationError {
            return
        } catch {
            state = .permissionDenied("Printing is unavailable or was not authorized.")
        }
    }
}
