// SPDX-License-Identifier: MIT
import SwiftUI

/// Search the whole local notebook, keep only the visible page in view state.
struct NotebookRows<Row: View>: View {
    let store: LocalStore
    let documents: Bool
    let revision: Int
    var unscoped = false
    @ViewBuilder let row: (Recall) -> Row

    @State private var query = ""
    @State private var offsets = [0]
    @State private var items = [Recall]()
    @State private var more = false
    @State private var loading = true
    @State private var failed = false
    private var current: Int { offsets.last ?? 0 }
    private struct Key: Equatable {
        let query: String
        let revision: Int
        let offset: Int
    }
    private var key: Key { Key(query: query, revision: revision, offset: current) }

    var body: some View {
        TextField(L("Search"), text: $query)
            .accessibilityIdentifier("notebook-query")
            .onChange(of: query) { _, _ in offsets = [0] }
            .onChange(of: revision) { _, _ in offsets = [0] }
            .task(id: key) {
                let request = key
                do {
                    loading = true
                    failed = false
                    if !query.isEmpty {
                        try await Task.sleep(for: .milliseconds(180))
                    }
                    let page = try await store.notebookPage(
                        documents: documents, query: request.query, offset: request.offset, unscoped: unscoped)
                    guard !Task.isCancelled, key == request else { return }
                    items = page.items
                    more = page.more
                    loading = false
                } catch {
                    guard !Task.isCancelled, key == request else { return }
                    items = []
                    more = false
                    loading = false
                    failed = true
                }
            }
        if loading {
            ProgressView().controlSize(.small)
        } else if failed {
            Text(L("Could not load these entries.")).foregroundStyle(.secondary)
        } else if items.isEmpty {
            Text(L(query.isEmpty ? "Nothing saved yet." : "No matching entries")).foregroundStyle(.secondary)
        } else {
            ForEach(items) { entry in row(entry) }
        }
        if offsets.count > 1 || more {
            HStack {
                Button(L("Previous page")) { if offsets.count > 1 { offsets.removeLast() } }
                    .disabled(loading || offsets.count == 1)
                Spacer()
                Text(String(offsets.count)).monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button(L("Next page")) { offsets.append(current + items.count) }
                    .disabled(loading || !more || items.isEmpty)
            }.buttonStyle(.borderless)
        }
    }
}
