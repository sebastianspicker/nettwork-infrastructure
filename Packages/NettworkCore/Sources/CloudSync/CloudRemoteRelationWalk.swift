import NetworkModel

struct RelationEdges {
    let forward: Set<ResourceKey>
    /// What a lock names: its order and its resource.
    let lockTargets: Set<ResourceKey>
    let logicalDeletionTargets: Set<ResourceKey>
    let reverseAnchors: Set<ResourceKey>
}

struct RelationExpansion {
    let followed: Set<ResourceKey>
    let edges: Set<ResourceKey>
    /// Reached through a resource or a lock; see `RelationWalk.follows`.
    let resourceEdges: Set<ResourceKey>
    let edgeVisits: Int
}

struct RelationWalk {
    let roots: Set<ResourceKey>
    private(set) var frontier: Set<ResourceKey>
    private var followed = Set<ResourceKey>()
    private var throughResource = Set<ResourceKey>()

    init(roots: Set<ResourceKey>) {
        self.roots = roots
        frontier = roots
    }

    /// History that hangs on a resource, and the locks of other records, end the walk.
    func follows(_ key: ResourceKey, recordType: String) -> Bool {
        if roots.contains(key) { return true }
        switch recordType {
        case CloudRecordNaming.reservationLockRecordType: return false
        case CloudRecordNaming.workOrderRecordType, CloudRecordNaming.auditRecordType: return !throughResource.contains(key)
        default: return true
        }
    }

    /// A record that was only loaded so far is followed once a direct relation reaches it.
    mutating func advance(by expansion: RelationExpansion, closure: inout Set<ResourceKey>) {
        followed.formUnion(expansion.followed)
        throughResource = expansion.resourceEdges.subtracting(expansion.edges).subtracting(closure)
        frontier = expansion.edges.subtracting(followed).union(throughResource)
        closure.formUnion(frontier)
    }
}
