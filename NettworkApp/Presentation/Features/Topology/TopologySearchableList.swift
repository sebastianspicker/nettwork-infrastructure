import SwiftUI

/// A list that filters as you type and draws at most 200 rows, so it stays fast in a large workspace.
struct TopologySearchableList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @Binding var search: String
    let text: (Item) -> String
    @ViewBuilder let row: (Item) -> Row

    private static var limit: Int { 200 }

    var body: some View {
        let matches = matchingItems
        List {
            ForEach(matches.prefix(Self.limit)) { row($0) }
            if matches.count > Self.limit {
                Text("\(matches.count - Self.limit) more. Keep typing to narrow the list.").foregroundStyle(.secondary)
            } else if matches.isEmpty {
                Text("Nothing matches.").foregroundStyle(.secondary)
            }
        }
        .searchable(text: $search)
    }

    private var matchingItems: [Item] {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return needle.isEmpty ? items : items.filter { text($0).localizedCaseInsensitiveContains(needle) }
    }
}

struct TopologyPickerRow: View {
    let title: String
    let detail: String
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack {
                VStack(alignment: .leading) {
                    Text(title)
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                if isSelected { Image(systemName: "checkmark").foregroundStyle(Color.nettworkAccent).accessibilityHidden(true) }
            }
            .frame(minHeight: NettworkSpacing.minimumControlSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
