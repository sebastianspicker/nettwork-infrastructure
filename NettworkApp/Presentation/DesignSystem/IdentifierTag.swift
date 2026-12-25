import SwiftUI

/// An identifier the way it is printed on the object: a cable label, rack or device code.
struct IdentifierTag: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(NettworkTypography.compactIdentifier.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.nettworkSurface, in: RoundedRectangle(cornerRadius: NettworkRadius.tag))
            .overlay {
                RoundedRectangle(cornerRadius: NettworkRadius.tag).strokeBorder(.secondary, lineWidth: 1)
            }
    }
}

#if canImport(PreviewsMacros)
    #Preview("Identifier") {
        IdentifierTag("HORIZ-4B-017").padding()
    }
#endif
