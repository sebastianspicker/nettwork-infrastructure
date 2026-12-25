import Foundation

extension KeyedEncodingContainer {
    /// Encodes a set as the same JSON array shape as synthesized `Codable`,
    /// but in sorted order so canonical bytes do not depend on hash iteration.
    mutating func encodeSorted<Element: Encodable & Comparable>(_ set: Set<Element>, forKey key: Key) throws {
        try encode(set.sorted(), forKey: key)
    }
}
