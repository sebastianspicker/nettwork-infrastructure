import FeatureContracts
import NetworkModel

/// One band of a rack elevation, counted from its highest rack unit.
struct RackElevationRow: Identifiable, Equatable {
    let topRU: Int
    let heightRU: Int
    /// The equipment or reservation in this band; `nil` for free units.
    let entryID: ObjectID?
    /// The entry shares units with the one above it or reaches beyond the rack.
    let isMisplaced: Bool

    var id: String { "\(topRU)-\(entryID?.description ?? "free")" }
    var bottomRU: Int { topRU - heightRU + 1 }
}

enum RackElevationLayout {
    /// Bands from the top of the rack to unit 1, with free space between the entries.
    static func rows(heightRU: Int, entries: [RackElevationEntrySnapshot]) -> [RackElevationRow] {
        var rows: [RackElevationRow] = []
        var nextUnit = heightRU
        for entry in entries.sorted(by: isAbove) {
            if entry.endRU < nextUnit { rows.append(free(from: nextUnit, downTo: entry.endRU + 1)) }
            rows.append(
                RackElevationRow(
                    topRU: entry.endRU, heightRU: max(entry.heightRU, 1), entryID: entry.id,
                    isMisplaced: entry.endRU > nextUnit || entry.startRU < 1))
            nextUnit = min(nextUnit, entry.startRU - 1)
        }
        if nextUnit >= 1 { rows.append(free(from: nextUnit, downTo: 1)) }
        return rows
    }

    private static func free(from top: Int, downTo bottom: Int) -> RackElevationRow {
        RackElevationRow(topRU: top, heightRU: top - bottom + 1, entryID: nil, isMisplaced: false)
    }

    private static func isAbove(_ lhs: RackElevationEntrySnapshot, _ rhs: RackElevationEntrySnapshot) -> Bool {
        if lhs.endRU != rhs.endRU { return lhs.endRU > rhs.endRU }
        if lhs.startRU != rhs.startRU { return lhs.startRU > rhs.startRU }
        return lhs.id < rhs.id
    }
}
