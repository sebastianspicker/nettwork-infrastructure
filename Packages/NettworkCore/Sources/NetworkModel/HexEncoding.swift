extension Sequence where Element == UInt8 {
    /// Lowercase hexadecimal text of the bytes. Record names are hashed for every record on
    /// every save, so this avoids one formatted string per byte.
    public var lowercaseHexadecimal: String {
        let digits = Array("0123456789abcdef".utf8)
        var text: [UInt8] = []
        text.reserveCapacity(underestimatedCount * 2)
        for byte in self {
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: text, as: UTF8.self)
    }
}
