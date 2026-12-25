import Foundation

enum TopologyPortAvailabilityFilter: String, CaseIterable, Identifiable, Sendable {
    case all, available, unavailable
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum TopologyPortStateFilter: String, CaseIterable, Identifiable, Sendable {
    case all, free, occupied, reserved, planned, unavailable
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}
