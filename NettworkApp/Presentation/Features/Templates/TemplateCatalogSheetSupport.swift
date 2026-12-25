import FeatureContracts
import Foundation
import NetworkModel
import SwiftUI

/// The reason the open sheet's request was not staged.
struct TemplateStagingNotice: View {
    let model: TemplateCatalogModel

    var body: some View {
        if let message = model.stagingFailure?.failureMessage {
            Section {
                NettworkNotice("The work order was not added", message: message, style: .critical)
                    .accessibilityIdentifier("templates.sheet.staging-error")
            }
        }
    }
}

private extension InventoryPresentationState {
    var failureMessage: String? {
        switch self {
        case .loading, .ready, .empty: nil
        case .offline(let message), .pending(let message), .conflict(let message),
            .quarantined(let message), .permissionDenied(let message), .unavailable(let message):
            message
        }
    }
}

/// Cancel button and swipe guard that ask before throwing away a filled form.
private struct DiscardableSheet: ViewModifier {
    let isDirty: Bool
    @State private var isConfirming = false
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if isDirty { isConfirming = true } else { dismiss() }
                    }
                }
            }
            .interactiveDismissDisabled(isDirty)
            .confirmationDialog("Discard changes?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
    }
}

extension View {
    func discardableSheet(isDirty: Bool) -> some View {
        modifier(DiscardableSheet(isDirty: isDirty))
    }
}

/// A list row with a visible Remove button; the Mac has no swipe to delete.
struct RemovableRow<Content: View>: View {
    let name: String
    let remove: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            content
            Button(role: .destructive, action: remove) {
                Label("Remove \(name)", systemImage: "trash")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
        }
    }
}

enum TemplateKeys {
    /// The first number from 1 for which `prefix` plus the number is not taken.
    static func unusedSuffix(prefix: String, existing: [String]) -> Int {
        let taken = Set(existing)
        var suffix = 1
        while taken.contains("\(prefix)\(suffix)") { suffix += 1 }
        return suffix
    }
}

extension CustomFieldValue.Value {
    /// Stored payloads are compared after decoding, so a date has to survive the
    /// millisecond codec unchanged.
    static func storedDate(_ date: Date) -> Self {
        .date(date.canonicalPayloadTimestamp)
    }
}
