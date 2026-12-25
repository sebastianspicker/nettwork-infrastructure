import FeatureContracts
import Foundation
import NetworkModel
import SwiftUI

struct TemplateMigrationDecisionSheet: View {
    @Environment(\.dismiss) private var dismiss

    let template: DeviceType
    let plans: [DeviceTemplateMigrationPlan]
    @Bindable var model: TemplateCatalogModel
    @State private var title = "Migrate template version"
    @State private var ticketID = ""
    @State private var notes = ""
    @State private var isStaging = false

    private var selectedPlans: [DeviceTemplateMigrationPlan] {
        plans.filter { model.migrationSelection.contains($0.deviceID) }
    }

    private var requiresCableReview: Bool {
        selectedPlans.flatMap(\.portImpacts).contains(where: \.requiresCableReview)
    }

    private var isDirty: Bool {
        title != "Migrate template version" || !ticketID.isEmpty || !notes.isEmpty || model.migrationSelection != Set(plans.map(\.deviceID))
    }

    var body: some View {
        NavigationStack {
            Form {
                TemplateStagingNotice(model: model)
                TemplateChangeRequestSection(title: $title, ticketID: $ticketID, notes: $notes)
                Section("Affected devices") {
                    ForEach(Array(plans.enumerated()), id: \.element.deviceID) { index, plan in
                        Toggle(isOn: selectionBinding(for: plan.deviceID)) {
                            TemplateMigrationPlanLabel(
                                name: model.migrationDeviceNames[plan.deviceID] ?? "Device \(index + 1) (name not available)", plan: plan)
                        }
                    }
                }
                if requiresCableReview {
                    Section("Cable review") {
                        Toggle("I have reviewed the affected cable impacts", isOn: $model.isCableReviewAcknowledged)
                    }
                }
            }
            .navigationTitle("Migration decisions")
            .platformInlineNavigationTitle()
            .discardableSheet(isDirty: isDirty)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(isStaging ? "Staging…" : "Add to work orders") { stageDecisions() }
                        .disabled(
                            isStaging
                                || selectedPlans.isEmpty
                                || ticketID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || (requiresCableReview && !model.isCableReviewAcknowledged)
                        )
                }
            }
        }
        .task { await model.beginMigrationReview(of: plans) }
    }

    private func selectionBinding(for id: ObjectID) -> Binding<Bool> {
        Binding(
            get: { model.migrationSelection.contains(id) },
            set: { selected in
                if selected { model.migrationSelection.insert(id) } else { model.migrationSelection.remove(id) }
            }
        )
    }

    private func stageDecisions() {
        isStaging = true
        let request = TemplateChangeRequest(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            ticketID: ticketID.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            targetTemplate: template,
            requestKind: .migration(plans: selectedPlans)
        )
        Task {
            let stagedID = await model.stage(request)
            isStaging = false
            if stagedID != nil { dismiss() }
        }
    }
}

private struct TemplateMigrationPlanLabel: View {
    let name: String
    let plan: DeviceTemplateMigrationPlan

    var body: some View {
        VStack(alignment: .leading) {
            Text(name)
            let changes = plan.portImpacts.filter { $0.action != .retain || $0.requiresCableReview }
            if changes.isEmpty {
                Text("No port changes").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(changes, id: \.templatePortID) { impact in
                Text(Self.reason(impact)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private static func reason(_ impact: TemplatePortMigrationImpact) -> String {
        let port = impact.currentPort?.label ?? impact.desiredPort?.label ?? "Port"
        let change =
            switch impact.action {
            case .retain: "kept"
            case .add: "added"
            case .remove: "removed"
            case .reconfigure: "reconfigured"
            }
        let cables = impact.connectedCableIDs.count
        let effect = cables == 0 ? "" : ", disconnects \(cables) cable\(cables == 1 ? "" : "s")"
        let review = impact.requiresCableReview ? ". Cable review required" : ""
        return "\(port): \(change)\(effect)\(review)"
    }
}
