import NetworkModel

/// The asset codes in a planned workspace, by kind of object.
///
/// Labels carry these codes, so two devices, racks or cables must not share one. Duplicates that already
/// exist, for example from an import, stay editable: only a code that a change introduces is refused.
struct PlannedAssetCodes {
    private var codes: [String: [ObjectID: AssetCode]] = [:]

    init(topology: PhysicalTopology, hierarchy: WorkspaceHierarchy) {
        codes["device"] = Self.index(topology.devices.map { ($0.id, $0.assetCode) })
        codes["cable"] = Self.index(topology.cables.map { ($0.id, $0.assetCode) })
        codes["rack"] = Self.index(hierarchy.racks.filter { $0.deletedAt == nil }.map { ($0.id, $0.assetCode) })
    }

    func firstNewDuplicate(since before: PlannedAssetCodes) -> AssetCode? {
        for (kind, current) in codes.sorted(by: { $0.key < $1.key }) {
            let introduced = Set(current.lazy.filter { before.codes[kind]?[$0.key] != $0.value }.map(\.value))
            guard !introduced.isEmpty else { continue }
            var seen = Set<AssetCode>()
            let repeated = current.values.filter { introduced.contains($0) && !seen.insert($0).inserted }
            if let code = repeated.min() { return code }
        }
        return nil
    }

    private static func index(_ pairs: [(ObjectID, AssetCode)]) -> [ObjectID: AssetCode] {
        Dictionary(pairs.filter { !$0.1.isEmpty }, uniquingKeysWith: { first, _ in first })
    }
}

extension Snapshot {
    var assetCodes: PlannedAssetCodes { PlannedAssetCodes(topology: topology, hierarchy: hierarchy) }
}
