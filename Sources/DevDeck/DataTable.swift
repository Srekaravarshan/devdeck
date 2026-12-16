import SwiftUI

// One list-page layout for every table in the app (Bug pool, My plate, Backlog, Todos, My work,
// Workspaces, Done this month). A page supplies only its rows, columns, search text and menus; the
// shell owns the rest so every list behaves the same:
//   filter bar (page filters on the left, search on the right) · native Table · footer
//   sorting: click a header to sort by it first; earlier keys stay as tie-breakers (up to 3,
//            numbered in the header), kept across launches under `sortStorage`; Reset restores the default
//   optional group headers (sorted within each group), selection, right-click menu, double-click / Return
//   "no data" and "no matches" states, an optional side panel (e.g. the pool's inspector)

/// A column the table can sort by: stable id (for storage), title (for the footer) and its comparator.
struct SortKey<Row> {
    let id: String
    let title: String
    let path: PartialKeyPath<Row>
    let make: (SortOrder) -> KeyPathComparator<Row>

    init<V: Comparable>(_ id: String, _ title: String, _ path: KeyPath<Row, V>) {
        self.id = id; self.title = title; self.path = path
        make = { KeyPathComparator(path, order: $0) }
    }
}

/// Header titles with the column's place in the sort ("Effort 2↑"). Passed to the page's column builder.
struct SortHeader<Row> {
    let order: [KeyPathComparator<Row>]
    func callAsFunction<V>(_ title: String, _ path: KeyPath<Row, V>) -> String {
        guard let i = order.firstIndex(where: { $0.keyPath == path as PartialKeyPath<Row> }) else { return title }
        return "\(title) \(i + 1)\(order[i].order == .forward ? "↑" : "↓")"
    }
}

struct DataTable<Row: Identifiable, Columns: TableColumnContent, Filters: View, Tools: View, Footer: View, Menu: View, Side: View, Empty: View>: View
where Row.ID == String, Columns.TableRowValue == Row, Columns.TableColumnSortComparator == KeyPathComparator<Row> {
    /// "bugs", "tickets", … for the footer count.
    let noun: String
    /// Rows after the page's own filters (search is applied here).
    let rows: [Row]
    /// Rows before any filter, for "N of M".
    let total: Int
    let search: (Row) -> String
    let sortKeys: [SortKey<Row>]
    let defaultSort: String
    @AppStorage private var storedSort: String
    @Binding var selection: Set<String>
    /// Optional grouping: group title for a row, and the order groups appear in (others follow, by title).
    var group: ((Row) -> String)? = nil
    var groupOrder: [String] = []
    var primary: ((Row.ID) -> Void)? = nil
    /// Ticket tables: the Jira keys in a row. Turns on the Marks filter and the Marks right-click submenu.
    var marks: ((Row) -> [String])? = nil
    @AppStorage private var marksFilter: String
    let columns: (SortHeader<Row>) -> Columns
    @ViewBuilder let filters: Filters
    @ViewBuilder let tools: Tools
    @ViewBuilder let footer: Footer
    @ViewBuilder let menu: (Set<String>) -> Menu
    @ViewBuilder let side: Side
    @ViewBuilder let empty: Empty

    @State private var sortOrder: [KeyPathComparator<Row>] = []
    @State private var ownQuery = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_SEARCH"] ?? ""
    /// Set when the page keeps the search itself (e.g. shared with a board view of the same items).
    private var externalQuery: Binding<String>?
    private var queryBinding: Binding<String> { externalQuery ?? $ownQuery }
    private var query: String { queryBinding.wrappedValue }

    init(noun: String, rows: [Row], total: Int, search: @escaping (Row) -> String,
         sortKeys: [SortKey<Row>], defaultSort: String, sortStorage: String, selection: Binding<Set<String>>,
         group: ((Row) -> String)? = nil, groupOrder: [String] = [], primary: ((Row.ID) -> Void)? = nil,
         query: Binding<String>? = nil, marks: ((Row) -> [String])? = nil,
         @ViewBuilder columns: @escaping (SortHeader<Row>) -> Columns,
         @ViewBuilder filters: () -> Filters = { EmptyView() },
         @ViewBuilder tools: () -> Tools = { EmptyView() },
         @ViewBuilder footer: () -> Footer = { EmptyView() },
         @ViewBuilder menu: @escaping (Set<String>) -> Menu = { _ in EmptyView() },
         @ViewBuilder side: () -> Side = { EmptyView() },
         @ViewBuilder empty: () -> Empty = { EmptyView() }) {
        self.noun = noun; self.rows = rows; self.total = total; self.search = search
        self.sortKeys = sortKeys; self.defaultSort = defaultSort
        _storedSort = AppStorage(wrappedValue: defaultSort, sortStorage)
        _selection = selection
        self.group = group; self.groupOrder = groupOrder; self.primary = primary; externalQuery = query
        self.marks = marks
        _marksFilter = AppStorage(wrappedValue: "", sortStorage + ".marks")
        self.columns = columns; self.filters = filters(); self.tools = tools(); self.footer = footer()
        self.menu = menu; self.side = side(); self.empty = empty()
    }

    var body: some View {
        let shown = sorted(filtered)
        VStack(spacing: 0) {
            FilterBarShell {
                filters
                if marks != nil { MarksFilterMenu(stored: $marksFilter) }
            } trailing: {
                tools
                TextField("Search", text: queryBinding).textFieldStyle(.roundedBorder).frame(width: 180)
            }
            if total == 0 && Empty.self != EmptyView.self {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shown.isEmpty {
                EmptyStateView(systemImage: "magnifyingglass", title: "No matches",
                               message: query.isEmpty ? "Remove a filter to see more." : "Nothing matches “\(query)”. Clear the search or remove a filter.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    table(shown)
                    if Side.self != EmptyView.self { side }
                }
            }
            HStack(spacing: 6) {
                Text(shown.count == total ? plural(total, noun) : "\(shown.count) of \(plural(total, noun))")
                    .font(.dsSmall).foregroundStyle(Theme.ink2)
                if !sortOrder.isEmpty {
                    Text("· sorted by \(summary)").font(.dsSmall).foregroundStyle(Theme.ink3).lineLimit(1)
                    if Self.encode(sortOrder, sortKeys) != defaultSort {
                        Button("Reset") { sortOrder = Self.decode(defaultSort, sortKeys) }.buttonStyle(.dsPlain)
                            .help("Back to the default order")
                    }
                }
                Spacer()
                footer
            }
            .padding(.horizontal, Space.l).frame(height: 28)
            .overlay(alignment: .top) { Rectangle().fill(Theme.sep).frame(height: 1) }
        }
        .background(Theme.pane)
        .onAppear { if sortOrder.isEmpty { sortOrder = Self.decode(storedSort, sortKeys) } }
    }

    private var filtered: [Row] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var r = q.isEmpty ? rows : rows.filter { search($0).lowercased().contains(q) }
        if let marks {
            let picked = MarksFilterMenu.decode(marksFilter)
            if !picked.isEmpty { r = r.filter { row in marks(row).contains { MarksFilterMenu.matches($0, picked) } } }
        }
        return r
    }

    private func sorted(_ r: [Row]) -> [Row] {
        r.sorted(using: sortOrder.isEmpty ? Self.decode(storedSort, sortKeys) : sortOrder)
    }

    private struct RowGroup: Identifiable { let id: String; let rows: [Row] }

    private func groups(_ shown: [Row]) -> [RowGroup] {
        guard let group else { return [] }
        let by = Dictionary(grouping: shown, by: group)
        let names = groupOrder.filter { by[$0] != nil } + by.keys.filter { !groupOrder.contains($0) }.sorted()
        return names.map { RowGroup(id: $0, rows: by[$0] ?? []) }
    }

    @ViewBuilder private func table(_ shown: [Row]) -> some View {
        Group {
            if group != nil {
                let gs = groups(shown)
                Table(of: Row.self, selection: $selection, sortOrder: $sortOrder) {
                    columns(SortHeader(order: sortOrder))
                } rows: {
                    ForEach(gs) { g in
                        Section("\(g.id)  \(g.rows.count)") { ForEach(g.rows) { TableRow($0) } }
                    }
                }
            } else {
                Table(shown, selection: $selection, sortOrder: $sortOrder) { columns(SortHeader(order: sortOrder)) }
            }
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(ThemeArt.photoActive ? .hidden : .automatic)
        .textSelection(.disabled)   // the detail column is selectable; selectable cells would swallow row clicks
        .onChange(of: sortOrder) { _, new in
            // Clicking a header makes it the first key and keeps the others after it; keep 3 so the order stays readable.
            var seen = Set<String>(), trimmed: [KeyPathComparator<Row>] = []
            for c in new { if let k = sortKeys.first(where: { $0.path == c.keyPath }), seen.insert(k.id).inserted { trimmed.append(c) } }
            trimmed = Array(trimmed.prefix(3))
            if trimmed != new { sortOrder = trimmed; return }
            storedSort = Self.encode(new, sortKeys)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            menu(ids)
            if let marks {
                Divider()
                MarksMenu(keys: rows.filter { ids.contains($0.id) }.flatMap(marks))
            }
        } primaryAction: { ids in
            if ids.count == 1, let id = ids.first { primary?(id) }
        }
    }

    private var summary: String {
        sortOrder.compactMap { c in sortKeys.first { $0.path == c.keyPath }.map { "\($0.title) \(c.order == .forward ? "↑" : "↓")" } }
            .joined(separator: ", then ")
    }

    static func decode(_ s: String, _ keys: [SortKey<Row>]) -> [KeyPathComparator<Row>] {
        s.split(separator: ",").compactMap { part in
            let p = part.split(separator: ":")
            // Old ids from before the shared ticket columns: Backlog's "updated" is now the shared "age".
            let id = p.first.map { $0 == "updated" ? "age" : String($0) } ?? ""
            guard p.count == 2, let k = keys.first(where: { $0.id == id }) else { return nil }
            return k.make(p[1] == "a" ? .forward : .reverse)
        }
    }

    static func encode(_ order: [KeyPathComparator<Row>], _ keys: [SortKey<Row>]) -> String {
        order.compactMap { c in keys.first { $0.path == c.keyPath }.map { "\($0.id):\(c.order == .forward ? "a" : "d")" } }.joined(separator: ",")
    }
}
