import FeatureContracts
import NetworkModel
import SwiftUI

struct TopologyWorkOrderDraftScreen: View {
    @Bindable var model: TopologyWorkspaceModel

    var body: some View {
        Form {
            TopologySelectedSection(model: model)
            Section("Change") {
                Picker("Action", selection: $model.changeInput.mode) {
                    ForEach(TopologyEditorMode.allCases) { Text($0.title).tag($0) }
                }
                modeFields
                Button("Preview change", action: preview)
                    .accessibilityIdentifier("topology.prepareWorkOrder")
                TopologyProposal(model: model)
            }
            TopologyWorkOrderFields(model: model, stageIdentifier: "topology.stageWorkOrder")
        }
        .disabled(model.isStaging)
        .navigationTitle("Cabling or device change")
        .onAppear { model.discardProposal() }
    }

    @ViewBuilder
    private var modeFields: some View {
        switch model.changeInput.mode {
        case .connect: TopologyCableFields(input: $model.changeInput)
        case .disconnect, .move: EmptyView()
        case .removeDevice: TopologyDevicePicker(model: model, selectedDeviceID: $model.changeInput.deviceID)
        case .markUnavailable: TopologyAvailabilityPicker(model: model, input: $model.changeInput)
        }
    }

    private func preview() {
        switch model.changeInput.mode {
        case .connect: previewConnection()
        case .disconnect: model.prepareDisconnect()
        case .move: model.prepareMove()
        case .removeDevice: Task { await model.prepareRemoveDevice(deviceID: model.changeInput.deviceID) }
        case .markUnavailable: model.prepareMarkPortUnavailable(portID: model.changeInput.portID, isUnavailable: model.changeInput.isUnavailable)
        }
    }

    private func previewConnection() {
        let meters: Double?
        switch CableLength(model.changeInput.cableLength) {
        case .none: meters = nil
        case let .meters(value): meters = value
        case .invalid: return model.invalidateDraft("Enter the cable length as a positive number, or leave it empty.")
        }
        model.prepareConnect(
            assetCode: model.changeInput.cableAssetCode, kind: model.changeInput.cableKind, color: model.changeInput.cableColor, lengthMeters: meters)
    }
}

/// The previewed change, or why there is none.
struct TopologyProposal: View {
    let model: TopologyWorkspaceModel

    var body: some View {
        if let message = model.draftValidationMessage {
            Label(message, systemImage: NettworkStatusRole.conflict.symbolName)
                .foregroundStyle(Color.nettworkConflict)
        } else if let summary = model.proposalSummary {
            Label(summary, systemImage: "checkmark.circle")
        }
    }
}

/// Title, ticket and notes, and the button that adds the previewed change to Work Orders.
struct TopologyWorkOrderFields: View {
    @Bindable var model: TopologyWorkspaceModel
    let stageIdentifier: String

    var body: some View {
        Section {
            TextField("Title", text: $model.requestInput.title)
            TextField("Ticket", text: $model.requestInput.ticket)
            TextField("Notes (optional)", text: $model.requestInput.notes, axis: .vertical)
            Button("Add to work orders") {
                Task { await model.stage() }
            }
            .disabled(model.proposedAction == nil || model.isStaging || isBlank(model.requestInput.title) || isBlank(model.requestInput.ticket))
            .accessibilityIdentifier(stageIdentifier)
            TopologyStagingFeedback(model: model)
        } header: {
            Text("Work order")
        } footer: {
            Text("Preview the change and enter a title and ticket. Nothing changes until the work order is completed.")
        }
    }

    private func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private struct TopologySelectedSection: View {
    let model: TopologyWorkspaceModel

    var body: some View {
        Section {
            ForEach(model.selectedPorts) { port in
                LabeledContent(port.label, value: "\(port.deviceName), \(port.medium.rawValue) \(port.connector.rawValue.uppercased())")
            }
            if model.selectedPorts.isEmpty { Text("No ports selected").foregroundStyle(.secondary) }
            if !model.cables.isEmpty {
                NavigationLink {
                    TopologyCablePicker(model: model)
                } label: {
                    LabeledContent("Cable", value: selectedCable?.assetCode.value ?? "None")
                }
            }
        } header: {
            Text("Selection")
        } footer: {
            Text("Go back to select ports in the rack view.")
        }
    }

    private var selectedCable: TopologyCableSnapshot? { model.cables.first { $0.id == model.selectedCableID } }
}

/// A searchable list instead of a menu, because a workspace can hold thousands of cables.
private struct TopologyCablePicker: View {
    let model: TopologyWorkspaceModel
    @State private var search = ""

    var body: some View {
        TopologySearchableList(items: model.cables, search: $search, text: { "\($0.assetCode.value) \($0.summary)" }) { cable in
            TopologyPickerRow(title: cable.assetCode.value, detail: cable.summary, isSelected: cable.id == model.selectedCableID) {
                model.selectCable(cable.id == model.selectedCableID ? nil : cable.id)
            }
        }
        .navigationTitle("Cable")
    }
}

private struct TopologyCableFields: View {
    @Binding var input: TopologyChangeInput

    var body: some View {
        TextField("Cable asset code", text: $input.cableAssetCode)
        Picker("Cable kind", selection: $input.cableKind) {
            Text("Patch cord").tag(CableKind.patchCord)
            Text("Fixed cable").tag(CableKind.fixed)
            Text("Fibre link").tag(CableKind.fiberLink)
        }
        TextField("Color (optional)", text: $input.cableColor)
        TextField("Length in metres (optional)", text: $input.cableLength)
            #if os(iOS)
                .keyboardType(.decimalPad)
            #endif
    }
}

private struct TopologyDevicePicker: View {
    let model: TopologyWorkspaceModel
    @Binding var selectedDeviceID: ObjectID?
    @State private var search = ""

    var body: some View {
        NavigationLink {
            TopologySearchableList(items: model.hierarchyDevices, search: $search, text: { "\($0.name) \($0.detail)" }) { device in
                TopologyPickerRow(title: device.name, detail: device.detail, isSelected: device.id == selectedDeviceID) {
                    selectedDeviceID = device.id
                }
            }
            .navigationTitle("Device")
        } label: {
            LabeledContent("Device", value: model.hierarchyDevices.first { $0.id == selectedDeviceID }?.name ?? "None")
        }
        .accessibilityIdentifier("topology.deviceForRemoval")
        Text("Also removes its rack position, floor-plan markers, interfaces and addresses. Disconnect its cables first.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

private struct TopologyAvailabilityPicker: View {
    let model: TopologyWorkspaceModel
    @Binding var input: TopologyChangeInput
    @State private var search = ""

    var body: some View {
        NavigationLink {
            TopologySearchableList(items: model.ports, search: $search, text: { "\($0.deviceName) \($0.label)" }) { port in
                TopologyPickerRow(title: port.label, detail: port.deviceName, isSelected: port.id == input.portID) { input.portID = port.id }
            }
            .navigationTitle("Port")
        } label: {
            LabeledContent("Port", value: model.ports.first { $0.id == input.portID }.map { "\($0.deviceName) \($0.label)" } ?? "None")
        }
        .accessibilityIdentifier("topology.portAvailabilityTarget")
        Toggle("Block this port", isOn: $input.isUnavailable).accessibilityIdentifier("topology.markPortUnavailable")
    }
}
