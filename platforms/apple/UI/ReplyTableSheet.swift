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

private struct TableBodyHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct ReplyTableSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 16
    @State private var query = ""
    @State private var column = -1
    @State private var descending = false
    @State private var bodyHeight: CGFloat = 0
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

    // Compute once per change to the view, independent of filtering.
    // Reserve enough room for ordinary dates and exact long integers.
    private var widths: [CGFloat] {
        let sizes = table.header.indices.map { col -> CGFloat in
            let longest = table.rows.reduce(0) { max($0, $1[col].prefix(24).count) }
            let label = min(12, name(col).prefix(12).count)
            let units: CGFloat
            switch table.kinds[col] {
            case .date: units = 7.8
            case .number: units = max(5.6, 1.5 + CGFloat(longest) * 0.65)
            case .text: units = max(5.6, 1.55 + CGFloat(longest))
            }
            return ceil(min(unit * max(units, CGFloat(label) + 2.3), col == 0 ? 146 : 238))
        }
        #if os(macOS)
        let spare = max(0, 504 - sizes.reduce(0, +)) / CGFloat(sizes.count)
        return sizes.map { $0 + floor(spare) }
        #else
        return sizes
        #endif
    }

    var body: some View {
        let sizes = widths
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
                } else { grid(visible, sizes) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        .font(.body).foregroundStyle(.primary)
        #if os(macOS)
        .frame(width: min(840, max(536, sizes.reduce(0, +) + 32)),
               height: min(620, max(395, 254 + CGFloat(table.rows.count) * 35)))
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
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up.arrow.down").imageScale(.small)
                    Text(verbatim: column < 0 ? L("Original order") : "\(column + 1) · " + String(name(column).prefix(80)))
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).frame(minHeight: 44)
                .contentShape(Rectangle())
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.16)))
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
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.16)))
            }
            .disabled(column < 0).accessibilityIdentifier("reply-table-direction")
        }
        #if os(macOS)
        .menuStyle(.button)
        #endif
        .buttonStyle(.plain)
        .font(.callout)
    }

    private func grid(_ visible: [Int], _ sizes: [CGFloat]) -> some View {
        ScrollViewReader { horizontal in
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    // A sibling of the vertical scroll view keeps the header
                    // visible and lets horizontal navigation target its cells.
                    line(nil, sizes)
                    ScrollViewReader { vertical in
                        ScrollView(.vertical) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(visible, id: \.self) { row in line(row, sizes).id(row) }
                            }
                            .background {
                                GeometryReader { geometry in
                                    Color.clear.preference(key: TableBodyHeight.self, value: geometry.size.height)
                                }
                            }
                        }
                        .frame(maxHeight: bodyHeight > 0 ? bodyHeight : .infinity)
                        .onPreferenceChange(TableBodyHeight.self) { value in bodyHeight = ceil(value) }
                        .onChange(of: visible) { _, next in
                            if let first = next.first { vertical.scrollTo(first, anchor: .top) }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)).allowsHitTesting(false))
            }
            .coordinateSpace(name: "reply-table")
            .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
            .task(id: column) {
                await Task.yield()
                guard !Task.isCancelled else { return }
                // Wait for a restored grid to lay out before revealing a distant column.
                horizontal.scrollTo("column-\(max(0, column))", anchor: column <= 0 ? .leading : .trailing)
            }
        }
    }

    private func line(_ row: Int?, _ sizes: [CGFloat]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(table.header.indices, id: \.self) { col in
                let label = name(col)
                let value = row.map { table.rows[$0][col] } ?? label
                let sorted = column == col
                let mark = row == nil && sorted ? (descending ? " ↓" : " ↑") : ""
                let numeric = table.kinds[col] == .number
                let width = sizes[col]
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
