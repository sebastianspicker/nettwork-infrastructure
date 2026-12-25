import CoreGraphics
import CoreText
import Foundation

/// Where the parts of one label go. Arithmetic only, in page coordinates with y pointing down.
struct PlatformLabelContentLayout: Equatable {
    struct TextLine: Equatable {
        let text: String
        let size: CGFloat
        let rect: CGRect

        var baseline: CGPoint { CGPoint(x: rect.minX, y: rect.minY + size) }
    }

    /// Module count of the generated code including its quiet zone, at one point per module.
    static let minimumQRSide: CGFloat = 35
    static let padding: CGFloat = 6
    static let minimumTextSize: CGFloat = 6
    private static let lineHeightFactor: CGFloat = 1.25

    let qrRect: CGRect
    let lines: [TextLine]

    static func qrSide(for labelSize: CGSize) -> CGFloat {
        min(labelSize.height - padding * 2, labelSize.width * 0.47)
    }

    init(rect: CGRect, assetCode: String, checkText: String, route: String) throws {
        let side = Self.qrSide(for: rect.size)
        qrRect = CGRect(x: rect.minX + Self.padding, y: rect.minY + Self.padding, width: side, height: side)
        let textX = qrRect.maxX + Self.padding
        let width = rect.maxX - textX - Self.padding
        let available = rect.height - Self.padding * 2

        var texts = try Self.assetCodeTexts(assetCode, width: width)
        guard let checkSize = Self.fittingSize(for: checkText, from: 8, width: width) else {
            throw PlatformLabelPDFError.textDoesNotFit(assetCode: assetCode)
        }
        texts.append((checkText, checkSize))
        guard Self.height(of: texts) <= available else {
            throw PlatformLabelPDFError.textDoesNotFit(assetCode: assetCode)
        }
        // The QR code carries the route, so the printed copy is left out unless it is complete.
        let withRoute = texts + [(route, CGFloat(5.5))]
        if Self.textWidth(route, size: 5.5) <= width, Self.height(of: withRoute) <= available {
            texts = withRoute
        }
        let gap = min((available - Self.height(of: texts)) / CGFloat(texts.count), 6)
        var top = rect.minY + Self.padding
        lines = texts.map { text, size in
            let line = TextLine(text: text, size: size, rect: CGRect(x: textX, y: top, width: width, height: size * Self.lineHeightFactor))
            top += line.rect.height + gap
            return line
        }
    }

    static func font(size: CGFloat) -> CTFont {
        CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    static func textWidth(_ text: String, size: CGFloat) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font(size: size)]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// The largest size from `size` down to the minimum at which the text fits on one line.
    private static func fittingSize(for text: String, from size: CGFloat, width: CGFloat) -> CGFloat? {
        stride(from: size, through: minimumTextSize, by: -0.5).first { textWidth(text, size: $0) <= width }
    }

    private static func assetCodeTexts(_ code: String, width: CGFloat) throws -> [(String, CGFloat)] {
        if let size = fittingSize(for: code, from: 10, width: width) { return [(code, size)] }
        let size = minimumTextSize
        let fits = { (text: Substring) in textWidth(String(text), size: size) <= width }
        let splits = code.indices.dropFirst().filter { fits(code[..<$0]) && fits(code[$0...]) }
        // Break after a separator where possible; otherwise fill the first line.
        guard let split = splits.last(where: { "-_".contains(code[code.index(before: $0)]) }) ?? splits.last else {
            throw PlatformLabelPDFError.textDoesNotFit(assetCode: code)
        }
        return [(String(code[..<split]), size), (String(code[split...]), size)]
    }

    private static func height(of texts: [(String, CGFloat)]) -> CGFloat {
        texts.reduce(0) { $0 + $1.1 * lineHeightFactor }
    }
}
