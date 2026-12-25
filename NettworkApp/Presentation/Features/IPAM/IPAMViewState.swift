import FeatureContracts
import Foundation
import NetworkModel
import Observation
import SwiftUI
import WorkspaceChangeControl

enum AddressAssignmentStagingAction: String, CaseIterable, Identifiable {
    case addSecondary = "Add secondary"
    case makePrimary = "Make primary"
    case unassign = "Unassign"

    var id: String { rawValue }
}

enum VLANMembershipStagingAction: String, CaseIterable, Identifiable {
    case add = "Add VLAN"
    case remove = "Remove VLAN"
    case makeNative = "Make native"

    var id: String { rawValue }
}

enum IPAMWorkflowState: String {
    case authoritative = "In use"
    case reserved = "Reserved"
    case planned = "Planned"
    case pending = "Pending"
    case conflicting = "Conflicting"

    var symbolName: String {
        switch self {
        case .authoritative: "checkmark.seal.fill"
        case .reserved: "lock.fill"
        case .planned: "calendar.badge.clock"
        case .pending: "clock.badge.checkmark"
        case .conflicting: "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        statusRole.color
    }

    var statusRole: NettworkStatusRole {
        switch self {
        case .authoritative: .ready
        case .reserved: .reserved
        case .planned: .information
        case .pending: .pending
        case .conflicting: .conflict
        }
    }
}

extension VRFSnapshot {
    var workflowState: IPAMWorkflowState {
        if isConflicted { return .conflicting }
        if isPending { return .pending }
        return isPlanned ? .planned : .authoritative
    }

    var accessibilityDescription: String {
        "VRF \(name), revision \(revision), \(workflowState.rawValue.lowercased())"
    }
}

extension IPAMPrefixSnapshot {
    var workflowState: IPAMWorkflowState {
        if isConflicted { return .conflicting }
        if isPending { return .pending }
        return isPlanned ? .planned : .authoritative
    }

    /// The badges the row shows: reserved ranges, and any state other than current.
    var badges: [IPAMWorkflowState] {
        (hasReservedRanges ? [.reserved] : []) + (workflowState == .authoritative ? [] : [workflowState])
    }

    var accessibilityDescription: String {
        let states = badges.map { $0.rawValue.lowercased() }
        return (["Prefix \(cidr)", name, "\(Int(utilization * 100)) percent utilized", reservedSummary] + states)
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

struct VLANGroupPresentation: Identifiable {
    let name: String
    let vlans: [VLANSnapshot]

    var id: String { name }
}
