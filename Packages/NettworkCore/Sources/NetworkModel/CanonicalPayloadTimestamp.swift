import Foundation

extension Date {
    /// The value this date decodes to after one round trip through the
    /// millisecond payload codecs. Immutable payloads are validated by
    /// decode-equality, so every timestamp stored in them must already be a
    /// fixed point of `.millisecondsSince1970`. The wire format is unchanged.
    public var canonicalPayloadTimestamp: Date {
        Date(timeIntervalSince1970: (1_000.0 * timeIntervalSince1970) / 1_000.0)
    }

    /// The current time, already representable by the payload codecs.
    public static var canonicalNow: Date { Date.now.canonicalPayloadTimestamp }
}
