import NetworkModel
import SwiftUI

/// The opening of a port: a stepped socket for RJ45 and a plain slot for every other connector.
private struct PortOutline: Shape {
    let connector: Connector

    func path(in rect: CGRect) -> Path {
        guard connector == .rj45 else {
            return Path(roundedRect: rect.insetBy(dx: rect.width * 0.08, dy: rect.height * 0.25), cornerRadius: 2)
        }
        let corners: [(CGFloat, CGFloat)] = [
            (0.08, 0.92), (0.08, 0.34), (0.28, 0.34), (0.28, 0.1), (0.72, 0.1), (0.72, 0.34), (0.92, 0.34), (0.92, 0.92),
        ]
        var path = Path()
        path.addLines(corners.map { CGPoint(x: rect.minX + $0.0 * rect.width, y: rect.minY + $0.1 * rect.height) })
        path.closeSubpath()
        return path
    }
}

/// A port state as a shape, so it can be read without color. Green is reserved for a connected port.
struct PortGlyph: View {
    let state: PortState
    let connector: Connector
    var hasConflict = false
    /// Draws every part in the surrounding text color, for use on a filled background.
    var isMonochrome = false

    var body: some View {
        PortOutline(connector: connector)
            .stroke(style: StrokeStyle(lineWidth: 1.5, lineJoin: .round, dash: state == .planned ? [3, 2] : []))
            .overlay { content }
            .overlay(alignment: .topTrailing) {
                if hasConflict {
                    Image(systemName: NettworkStatusRole.conflict.symbolName)
                        .font(.system(size: 9))
                        .foregroundStyle(isMonochrome ? AnyShapeStyle(.foreground) : AnyShapeStyle(Color.nettworkConflict))
                        .offset(x: 5, y: -3)
                }
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .free:
            EmptyView()
        case .occupied:
            PortOutline(connector: connector)
                .fill(isMonochrome ? AnyShapeStyle(.foreground) : AnyShapeStyle(Color.nettworkReady))
                .padding(3.5)
        case .reserved:
            Path { path in
                for start in stride(from: CGFloat(-14), through: 14, by: 5) {
                    path.move(to: CGPoint(x: start, y: 20))
                    path.addLine(to: CGPoint(x: start + 20, y: 0))
                }
            }
            .stroke(lineWidth: 1.2)
            .clipShape(PortOutline(connector: connector))
        case .planned:
            Circle().frame(width: 5, height: 5).offset(y: 2)
        case .unavailable:
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).offset(y: 2)
        }
    }
}

#if canImport(PreviewsMacros)
    #Preview("Port states") {
        HStack {
            ForEach(PortState.allCases, id: \.self) { state in
                VStack {
                    PortGlyph(state: state, connector: .rj45)
                    PortGlyph(state: state, connector: .lc)
                }
            }
        }
        .padding()
    }
#endif
