import Foundation
import ImportExport

/// What the two confirmation dialogs say: what gets added, and to what.
enum TransferWording {
    private static let acronyms = ["ip": "IP", "vlan": "VLAN", "vlans": "VLANs", "vrf": "VRF", "vrfs": "VRFs"]

    static func csvActivation(_ plan: ImportPlan) -> String {
        "Adds \(plan.totalRecordCount) records\(breakdown(plan.recordCounts)) to this workspace. The workspace must still be empty."
    }

    static func restore(_ approval: ArchiveRestoreApprovalPresentation) -> String {
        let source = approval.sourceWorkspaceID == approval.targetWorkspaceID ? "this workspace" : "another workspace"
        return "Adds \(approval.recordCount) records and \(approval.assetCount) attachments from a backup of \(source), "
            + "made \(approval.createdAt.formatted()), to this workspace. The workspace must be empty."
    }

    /// " (Devices: 2, Racks: 1)", or nothing without any records.
    static func breakdown(_ counts: [String: Int]) -> String {
        let parts = counts.filter { $0.value > 0 }.map { "\(name($0.key)): \($0.value)" }.sorted()
        return parts.isEmpty ? "" : " (\(parts.joined(separator: ", ")))"
    }

    /// Turns a table name such as "device_types" into "Device types".
    private static func name(_ key: String) -> String {
        let words = key.split(separator: "_").map { acronyms[String($0)] ?? String($0) }.joined(separator: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
