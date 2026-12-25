import FeatureContracts
import Foundation
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

@MainActor
@Observable
final class TopologyWorkspaceModel {
    private let browser: any TopologyBrowsing
    private let drafts: any TopologyWorkOrderDrafting
    private let account: AccountContext
    private var loadGeneration: UInt64 = 0
    /// Counts discarded previews, so a slow one cannot come back after an edit.
    private var proposalGeneration: UInt64 = 0
    private(set) var state: InventoryPresentationState = .loading
    private(set) var hierarchy: [TopologyHierarchyNode] = []
    private(set) var hierarchyIndex = TopologyHierarchyIndex()
    private(set) var racks: [RackElevationSnapshot] = []
    /// Every port and cable once, in label order. Built with the racks because sorting them per access is slow.
    private(set) var ports: [TopologyPortSnapshot] = []
    private(set) var cables: [TopologyCableSnapshot] = []
    private(set) var portsByID: [ObjectID: TopologyPortSnapshot] = [:]
    var selectedFace = "front"
    var portFilter = ""
    var availabilityFilter: TopologyPortAvailabilityFilter = .all
    var mediumFilter: PortMedium?
    var connectorFilter: Connector?
    var stateFilter: TopologyPortStateFilter = .all
    private(set) var selectedPortIDs: Set<ObjectID> = []
    private(set) var selectedCableID: ObjectID?
    private(set) var focusedObject: InventorySearchResult?
    var proposedAction: TopologyDraftAction?
    /// What the editors hold. Kept here so that rotating the device or going back does not lose it.
    var changeInput = TopologyChangeInput() { didSet { if changeInput != oldValue { discardProposal() } } }
    var hierarchyInput = HierarchyChangeInput() { didSet { if hierarchyInput != oldValue { discardProposal() } } }
    var requestInput = TopologyRequestInput()
    private(set) var draftValidationMessage: String?
    private(set) var stagedWorkOrderID: ObjectID?
    private(set) var isStaging = false
    private(set) var stagingFeedback: InventoryPresentationState?

    init(account: AccountContext, browser: any TopologyBrowsing, drafts: any TopologyWorkOrderDrafting) {
        self.account = account
        self.browser = browser
        self.drafts = drafts
    }

    @discardableResult
    func load() async -> Bool {
        guard !Task.isCancelled else { return false }
        loadGeneration &+= 1
        let generation = loadGeneration
        state = .loading
        do {
            async let hierarchy = browser.hierarchy(in: account.namespace)
            async let racks = browser.racks(in: account.namespace)
            let (loadedHierarchy, loadedRacks) = try await (hierarchy, racks)
            guard generation == loadGeneration, !Task.isCancelled else { return false }
            let loadedHierarchyIndex = TopologyHierarchyIndex(nodes: loadedHierarchy)
            self.hierarchy = loadedHierarchy
            self.hierarchyIndex = loadedHierarchyIndex
            adopt(loadedRacks)
            updateDrafts()
            state = loadedRacks.isEmpty ? .empty : .ready
            return true
        } catch {
            guard generation == loadGeneration, !Task.isCancelled else { return false }
            state = .offline("Racks and ports could not be loaded. Sync and try again.")
            return true
        }
    }

    private func adopt(_ loadedRacks: [RackElevationSnapshot]) {
        racks = loadedRacks.map(Self.withSortedPorts)
        portsByID = Dictionary(racks.flatMap(\.ports).map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        ports = Self.sorted(Array(portsByID.values))
        cables = Dictionary(ports.compactMap(\.cable).map { ($0.id, $0) }, uniquingKeysWith: { $1 }).values
            .sorted { $0.assetCode < $1.assetCode }
    }

    /// Brings half-entered changes in line with newly loaded data, so none of them undoes what changed elsewhere.
    private func updateDrafts() {
        let hadProposal = proposedAction != nil
        selectedPortIDs.formIntersection(portsByID.keys)
        if let selectedCableID, !cables.contains(where: { $0.id == selectedCableID }) { self.selectedCableID = nil }
        let wasDeleted = !rebaseHierarchyInput()
        if wasDeleted {
            invalidateDraft("The location or rack you were editing was deleted. Choose another one.")
        } else if hadProposal {
            invalidateDraft("The data was loaded again. Preview the change once more.")
        }
    }

    func ports(in rack: RackElevationSnapshot) -> [TopologyPortSnapshot] {
        rack.ports.filter(matches)
    }

    func toggleSelection(for port: TopologyPortSnapshot) {
        if selectedPortIDs.contains(port.id) { selectedPortIDs.remove(port.id) } else { selectedPortIDs.insert(port.id) }
        discardProposal()
    }

    func selectCable(_ cableID: ObjectID?) {
        guard cableID != selectedCableID else { return }
        selectedCableID = cableID
        discardProposal()
    }

    /// Follows the object chosen elsewhere. Returning to the same object keeps the ports selected so far.
    func focus(on object: InventorySearchResult?) {
        guard object?.id != focusedObject?.id else { return }
        focusedObject = object
        selectedPortIDs = []
        selectedCableID = nil
        discardProposal()
        guard let object else { return }
        if !visibleRacks.contains(where: { $0.faceName == selectedFace }), let face = visibleRacks.first?.faceName { selectedFace = face }
        if object.kind == .port, ports.contains(where: { $0.id == object.id }) {
            selectedPortIDs = [object.id]
        } else if object.kind == .cable, cables.contains(where: { $0.id == object.id }) {
            selectedCableID = object.id
        }
    }

    func prepareConnect(assetCode: String, kind: CableKind, color: String, lengthMeters: Double?) {
        guard selectedPorts.count == 2 else {
            invalidateDraft("Select exactly two ports to connect.")
            return
        }
        let endpoints = selectedPorts.sorted { $0.id < $1.id }
        guard endpoints[0].medium == endpoints[1].medium else {
            invalidateDraft("These ports use different media, so one cable cannot connect them.")
            return
        }
        guard Self.isCompatible(kind: kind, medium: endpoints[0].medium, connectorA: endpoints[0].connector, connectorB: endpoints[1].connector) else {
            invalidateDraft("This kind of cable does not fit the selected ports.")
            return
        }
        guard !AssetCode(assetCode).isEmpty else {
            invalidateDraft("Enter the asset code of the cable.")
            return
        }
        guard lengthMeters.map({ $0 > 0 && $0.isFinite }) ?? true else {
            invalidateDraft("Enter the cable length as a positive number, or leave it empty.")
            return
        }
        let cable = Cable(
            assetCode: AssetCode(assetCode),
            endpointA: endpoints[0].id,
            connectorA: endpoints[0].connector,
            endpointB: endpoints[1].id,
            connectorB: endpoints[1].connector,
            medium: endpoints[0].medium,
            kind: kind,
            status: .planned,
            color: color.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : color,
            lengthMeters: lengthMeters
        )
        propose(.connect(ConnectTopologyCommand(cable: cable)))
    }

    func prepareDisconnect() {
        guard let cableID = selectedCableID, cables.contains(where: { $0.id == cableID }) else {
            invalidateDraft("Select the cable to disconnect.")
            return
        }
        propose(.disconnect(DisconnectTopologyCommand(cableID: cableID, deletedAt: .now)))
    }

    func prepareMove() {
        guard let cable = cables.first(where: { $0.id == selectedCableID }) else {
            invalidateDraft("Select the cable to move.")
            return
        }
        guard selectedPorts.count == 2 else {
            invalidateDraft("Select exactly two ports as the new ends of the cable.")
            return
        }
        guard let endpoints = Self.endpoints(selectedPorts, matching: cable) else {
            invalidateDraft("Cable \(cable.assetCode.value) does not fit these two ports. Check medium and connectors.")
            return
        }
        propose(
            .move(
                MoveTopologyCommand(
                    cableID: cable.id,
                    endpointA: endpoints[0].id,
                    connectorA: endpoints[0].connector,
                    endpointB: endpoints[1].id,
                    connectorB: endpoints[1].connector
                )))
    }

    func prepareRemoveDevice(deviceID: ObjectID?) async {
        guard let deviceID, hierarchyDevices.contains(where: { $0.id == deviceID }) else {
            invalidateDraft("Select the device to remove.")
            return
        }
        guard deviceIsDisconnected(deviceID) else {
            invalidateDraft("Disconnect every cable from this device first.")
            return
        }
        discardProposal()
        let generation = proposalGeneration
        let snapshot = try? await browser.deviceDecommissionSnapshot(for: deviceID, in: account.namespace)
        guard generation == proposalGeneration else { return }
        guard let snapshot else {
            invalidateDraft("What depends on this device could not be loaded. Sync and try again.")
            return
        }
        guard snapshot.device.id == deviceID else {
            invalidateDraft("The device changed in the meantime. Select it again.")
            return
        }
        propose(.deviceDecommission(decommissionPlan(for: snapshot, deviceID: deviceID)))
    }

    func prepareMarkPortUnavailable(portID: ObjectID?, isUnavailable: Bool) {
        guard let portID, ports.contains(where: { $0.id == portID }) else {
            invalidateDraft("Select a port.")
            return
        }
        propose(.markUnavailable(MarkPortUnavailableTopologyCommand(portID: portID, isUnavailable: isUnavailable)))
    }

    func stage() async {
        guard !isStaging else { return }
        let input = requestInput
        guard let action = proposedAction else {
            stagingFeedback = .unavailable("Preview the change first.")
            return
        }
        guard let keys = resourceKeys(for: action) else {
            stagingFeedback = .unavailable(draftValidationMessage ?? "The change is incomplete. Preview it again.")
            return
        }
        isStaging = true
        defer { isStaging = false }
        do {
            let request = TopologyWorkOrderRequest(
                title: input.title, ticket: input.ticket, notes: input.notes, action: action, resourceKeys: keys)
            let workOrderID = try await drafts.stage(request, in: account.namespace)
            stagedWorkOrderID = workOrderID
            changeInput = TopologyChangeInput()
            hierarchyInput = HierarchyChangeInput()
            requestInput = TopologyRequestInput()
            proposedAction = nil
            stagingFeedback = .pending("Added to Work Orders as “\(input.title)”. Nothing is changed until the work order is completed.")
        } catch {
            stagingFeedback = StagingFailurePresentation.state(
                for: error, conflictMessage: "Another work order already uses one of these objects.")
        }
    }

    private func matches(_ port: TopologyPortSnapshot) -> Bool {
        let needle = portFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.isEmpty || [port.label, port.deviceName, port.moduleSlot ?? ""].contains(where: { $0.localizedCaseInsensitiveContains(needle) }) else {
            return false
        }
        return matchesAvailability(port) && matchesMedium(port) && matchesConnector(port) && matchesState(port)
    }

    private func matchesAvailability(_ port: TopologyPortSnapshot) -> Bool {
        availabilityFilter == .all || port.availability.rawValue == availabilityFilter.rawValue
    }

    private func matchesMedium(_ port: TopologyPortSnapshot) -> Bool {
        mediumFilter == nil || port.medium == mediumFilter
    }

    private func matchesConnector(_ port: TopologyPortSnapshot) -> Bool {
        connectorFilter == nil || port.connector == connectorFilter
    }

    private func matchesState(_ port: TopologyPortSnapshot) -> Bool {
        stateFilter == .all || port.state.rawValue == stateFilter.rawValue
    }

    /// Forgets a previewed change, so an edit or another screen can never stage an outdated one.
    func discardProposal() {
        proposalGeneration &+= 1
        proposedAction = nil
        draftValidationMessage = nil
        stagingFeedback = nil
    }

    func propose(_ action: TopologyDraftAction) {
        proposedAction = action
        draftValidationMessage = nil
        stagingFeedback = nil
    }

    func invalidateDraft(_ message: String) {
        proposedAction = nil
        draftValidationMessage = message
    }

    private func portResourceKeys(_ port: TopologyPortSnapshot) -> Set<ResourceKey> {
        var keys: Set<ResourceKey> = [.object(port.id), .object(port.deviceID)]
        if let moduleID = port.moduleID { keys.insert(.object(moduleID)) }
        return keys
    }

    private func resourceKeys(for action: TopologyDraftAction) -> Set<ResourceKey>? {
        switch action {
        case let .connect(command): return [.object(command.cable.id), .object(command.cable.endpointA), .object(command.cable.endpointB)]
        case let .disconnect(command):
            let endpoints = cables.first(where: { $0.id == command.cableID }).map { [$0.endpointA, $0.endpointB] } ?? []
            return Set([.object(command.cableID)] + endpoints.map(ResourceKey.object))
        case let .move(command): return [.object(command.cableID), .object(command.endpointA), .object(command.endpointB)]
        case .remove:
            invalidateDraft("Preview the removal again.")
            return nil
        case let .deviceDecommission(decommission): return decommission.resourceKeys
        case let .markUnavailable(command):
            guard let port = ports.first(where: { $0.id == command.portID }) else {
                invalidateDraft("The selected port no longer exists. Select another one.")
                return nil
            }
            return portResourceKeys(port)
        case let .hierarchy(operation): return operation.resourceKeys
        }
    }

    private func deviceIsDisconnected(_ deviceID: ObjectID) -> Bool {
        let devicePortIDs = Set(ports.lazy.filter { $0.deviceID == deviceID }.map(\.id))
        return !cables.contains { devicePortIDs.contains($0.endpointA) || devicePortIDs.contains($0.endpointB) }
    }

    private func decommissionPlan(for snapshot: DeviceDecommissionSnapshot, deviceID: ObjectID) -> PlannedDeviceDecommission {
        PlannedDeviceDecommission(
            removal: RemoveTopologyCommand(deviceID: deviceID, deletedAt: .now),
            device: snapshot.device,
            modules: snapshot.modules,
            ports: snapshot.ports,
            rackPlacements: snapshot.rackPlacements,
            floorPlanAnchors: snapshot.floorPlanAnchors,
            interfaces: snapshot.interfaces,
            addressAssignments: snapshot.addressAssignments,
            vlanMemberships: snapshot.vlanMemberships,
            addresses: snapshot.addresses
        )
    }
}
