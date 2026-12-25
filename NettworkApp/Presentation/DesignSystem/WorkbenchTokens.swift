import SwiftUI

/// Shared layout and typography values for the infrastructure workbench.
///
/// These values intentionally mirror the compact operational layout without
/// fixing text to a point size. Native text styles continue to respond to the
/// user's Dynamic Type setting.
enum NettworkSpacing {
    static let xSmall: CGFloat = 4
    static let small: CGFloat = 8
    static let standard: CGFloat = 12
    static let medium: CGFloat = 16
    static let large: CGFloat = 24
    static let xLarge: CGFloat = 32

    #if os(macOS)
        static let minimumControlSize: CGFloat = 28
    #else
        static let minimumControlSize: CGFloat = 44
    #endif
}

enum NettworkRadius {
    /// Label tags and other small marks.
    static let tag: CGFloat = 4
    /// Drawn hardware such as racks.
    static let hardware: CGFloat = 4
    /// Notices, sections and canvases.
    static let panel: CGFloat = 12
}

enum NettworkTypography {
    static let identifier = Font.system(.body, design: .monospaced)
    static let compactIdentifier = Font.system(.footnote, design: .monospaced)
    static let inspectorLabel = Font.caption.weight(.medium)
}

extension View {
    /// Keeps custom control labels comfortably tappable without changing their
    /// visual alignment inside a larger control.
    func nettworkMinimumControlTarget() -> some View {
        frame(minWidth: NettworkSpacing.minimumControlSize, minHeight: NettworkSpacing.minimumControlSize)
    }
}
