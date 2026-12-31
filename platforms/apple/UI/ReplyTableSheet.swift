// SPDX-License-Identifier: MIT
import SwiftUI

/// Index the displayed labels only after a tap. Leave the original grid,
/// its link destinations and its reading order alone.
struct ReplyTableButton: View {
    let cells: [[AttributedString]]
    private struct Selection: Identifiable {
        let id = UUID()
        let index: ReplyTableIndex
    }
    @State private var selection: Selection?

    var body: some View {
        if cells.count > 2 {
            Button(L("View table"), systemImage: "tablecells") {
                let labels = cells.map { row in row.map { String($0.characters) } }
                guard let index = ReplyTableIndex(header: labels[0], rows: Array(labels.dropFirst())) else { return }
                selection = Selection(index: index)
            }
            .accessibilityIdentifier("view-reply-table")
            .sheet(item: $selection) { selection in ReplyTableSheet(table: selection.index) }
        }
    }
}

private struct ReplyTableSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 16
    @State private var query = ""
    @State private var column = -1
    @State private var descending = false
    let table: ReplyTableIndex

    private func name(_ i: Int) -> String {
        let label = table.header[i]
        return label.isEmpty ? L("Column {n}").replacingOccurrences(of: "{n}", with: String(i+1)) : label
    }

    private var kind: String {
        guard column >= 0 else { return "" }
        switch table.kinds[column] {
        case .date: return L("Date order")
        case .number: return L("Numeric order")
        case .text: return L("Text order")
        }
    }

    var body: some View {
        let visible = table.indices(matching: query, sortedBy: column, descending: descending)
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L("Filter rows"), text: $query)
                        .textFieldStyle(.plain).autocorrectionDisabled()
                        .accessibilityIdentifier("reply-table-filter")
                    if !query.isEmpty {
                        Button(L("Clear"), systemImage: "xmark.circle.fill") { query = "" }
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                .padding(11)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
                controls
                HStack {
                    let count = "\(visible.count) / \(table.rows.count)"
                    Text(L("{rows} rows").replacingOccurrences(of: "{rows}", with: count) +
                         (column < 0 ? "" : " · " + kind))
                        .monospacedDigit().foregroundStyle(.secondary)
                        .accessibilityIdentifier("reply-table-count")
                    Spacer()
                    if column >= 0 {
                        Button(L("Reset order")) { column = -1; descending = false }
                            .buttonStyle(.borderless).accessibilityIdentifier("reply-table-reset")
                    }
                }
                .font(.subheadline)
                if visible.isEmpty {
                    ContentUnavailableView(L("No matching rows"), systemImage: "line.3.horizontal.decrease.circle")
                } else { grid(visible) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .privacySensitive()
            .navigationTitle(L("View table"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }.accessibilityIdentifier("close-reply-table")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 680, minHeight: 370, idealHeight: 535)
        #endif
        .onChange(of: phase) { _, value in if value == .background { dismiss() } }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Menu {
                Picker(L("Sort by column"), selection: $column) {
                    Text(L("Original order")).tag(-1)
                    ForEach(table.header.indices, id: \.self) { col in
                        Text(verbatim: "\(col + 1) · " + String(name(col).prefix(80))).tag(col)
                    }
                }
            } label: {
                Label(column < 0 ? L("Original order") : "\(column + 1) · " + String(name(column).prefix(80)),
                      systemImage: "arrow.up.arrow.down")
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityLabel(L("Sort by column"))
            .accessibilityValue(column < 0 ? L("Original order") : name(column))
            .accessibilityIdentifier("reply-table-column")
            .onChange(of: column) { _, _ in descending = false }
            Button {
                descending.toggle()
            } label: {
                Label(descending ? L("Descending") : L("Ascending"), systemImage: descending ? "arrow.down" : "arrow.up")
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .disabled(column < 0).accessibilityIdentifier("reply-table-direction")
        }
        .buttonStyle(.bordered).controlSize(.large)
    }

    private func grid(_ visible: [Int]) -> some View {
        ScrollViewReader { horizontal in
            ScrollView(.horizontal) {
                ScrollViewReader { vertical in
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                            Section {
                                ForEach(visible, id: \.self) { row in line(row).id(row) }
                            } header: { line(nil).zIndex(2) }
                        }
                    }
                    .onChange(of: visible) { _, next in
                        if let first = next.first { vertical.scrollTo(first, anchor: .top) }
                    }
                }
            }
            .coordinateSpace(name: "reply-table")
            .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)).allowsHitTesting(false))
            .onChange(of: column, initial: true) { _, selected in
                // Scroll only the table. The reading position in chat is untouched.
                horizontal.scrollTo("column-\(max(0, selected))", anchor: selected <= 0 ? .leading : .trailing)
            }
        }
    }

    private func line(_ row: Int?) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(table.header.indices, id: \.self) { col in
                let label = name(col)
                let value = row.map { table.rows[$0][col] } ?? label
                let sorted = column == col
                let mark = row == nil && sorted ? (descending ? " ↓" : " ↑") : ""
                let numeric = table.kinds[col] == .number
                let units: CGFloat = table.kinds[col] == .date ? 7.8 : col == 0 ? 6.6 : numeric ? 6 : 10.5
                let width = min(unit * units, col == 0 ? 142 : 248)
                let content = Text(verbatim: value + mark)
                    .font(row == nil ? .subheadline.weight(.semibold) : .body)
                    .monospacedDigit().lineLimit(row == nil ? 3 : nil)
                    .multilineTextAlignment(numeric ? .trailing : .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: width - 18, alignment: numeric ? .trailing : .leading)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(9)
                    .background(.primary.opacity(row == nil ? 0.073 : sorted ? 0.031 : 0))
                    .background(.background)
                    .overlay(alignment: .trailing) { Divider() }
                    .accessibilityLabel(Text(verbatim: row == nil ? value + mark : label + ", " + value))
                    .accessibilityAddTraits(row == nil ? .isHeader : [])
                let pinned = content.visualEffect { view, geometry in
                    view.offset(x: col == 0 ? max(0, -geometry.frame(in: .named("reply-table")).minX) : 0)
                }.zIndex(col == 0 ? 1 : 0)
                if row == nil { pinned.id("column-\(col)") } else { pinned }
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .overlay(alignment: .bottom) { Divider() }
    }
}
