import SwiftUI

// Collections: a desk work item of kind "collection" is a ranked list of tickets, each with a one-line
// note (e.g. "bugs with the least code to change"). Each one gets its own row in the Work sidebar and
// this page, a plain DataTable sorted by rank.

extension DeskNav {
    static let collectionPrefix = "desk:collection:"
    static func collection(_ id: String) -> String { collectionPrefix + id }
}

/// One ticket of a collection as a table row.
struct CollectionRow: Identifiable {
    let rank: Int
    let key: String
    let title: String
    let note: String
    let jiraStatus: String
    let effort: Effort?
    let labels: [String]
    let url: String?
    var id: String { key }
    var keySort: Int { Int(key.split(separator: "-").last ?? "") ?? 0 }
    var effortSort: Int { effort.flatMap { Effort.allCases.firstIndex(of: $0) } ?? 9 }
    var labelText: String { labels.joined(separator: " ") }
}

struct CollectionPageView: View {
    let id: String
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared
    @EnvironmentObject private var store: ActionStore
    @State private var selection = Set<String>()

    static let sortKeys: [SortKey<CollectionRow>] = [
        SortKey("rank", "Rank", \CollectionRow.rank), SortKey("key", "Key", \CollectionRow.keySort),
        SortKey("title", "Title", \CollectionRow.title), SortKey("note", "Change", \CollectionRow.note),
        SortKey("status", "Jira", \CollectionRow.jiraStatus), SortKey("effort", "Effort", \CollectionRow.effortSort),
        SortKey("labels", "Labels", \CollectionRow.labelText),
    ]

    var body: some View {
        let work = desk.work.first { $0.id == id }
        let rows = Self.rows(work, pool: desk.pool(triage: plate.triage))
        DataTable(noun: "ticket", rows: rows, total: rows.count,
                  search: { "\($0.key) \($0.title) \($0.note) \($0.jiraStatus) \($0.labelText)" },
                  sortKeys: Self.sortKeys, defaultSort: "rank:a", sortStorage: "collection.\(id).sortKeys", selection: $selection,
                  primary: open, columns: columns) {
            if let first = work?.notes?.split(separator: "\n").first {
                Text(String(first)).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(2)
            }
        } footer: {
            FreshnessLabel(prefix: "snapshot", date: desk.exportedAt, onRefresh: { desk.load() })
        } menu: { keys in
            Button("Open") { if let k = keys.first { open(k) } }.disabled(keys.count != 1)
            Button("Open in Jira") { for k in keys { openJira(k, rows: rows) } }
            Button("Copy Keys") { copy(rows.filter { keys.contains($0.key) }.map(\.key).joined(separator: " ")) }
        } empty: {
            EmptyStateView(systemImage: "list.number", title: "Nothing in this collection",
                           message: "A Claude session fills it from the desk file (a work item of kind \"collection\").")
        }
        .navigationTitle(work?.title ?? "Collection")
    }

    /// Rows in the collection's order: its `items` (key + note), else its plain `tickets`.
    static func rows(_ work: DeskWork?, pool: [PoolBug]) -> [CollectionRow] {
        guard let work else { return [] }
        let items = work.items ?? (work.tickets ?? []).map { DeskCollectionItem(key: $0) }
        let byKey = Dictionary(pool.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        return items.enumerated().map { i, item in
            let bug = byKey[item.key]
            return CollectionRow(rank: i + 1, key: item.key, title: bug?.title ?? item.key, note: item.note ?? "",
                                 jiraStatus: bug?.jiraStatus ?? "", effort: item.effort.flatMap(Effort.init(rawValue:)) ?? bug?.effort,
                                 labels: item.labels ?? [], url: bug?.url)
        }
    }

    private func open(_ key: String) {
        if plate.isOnPlate(key) { store.selectedActionID = AreaNav.item(key) } else { store.selectedActionID = HatchNav.ticket(key) }
    }

    private func openJira(_ key: String, rows: [CollectionRow]) {
        if let link = rows.first(where: { $0.key == key })?.url.flatMap({ URL(string: $0) }) ?? jiraURL(key) { NSWorkspace.shared.open(link) }
    }

    @TableColumnBuilder<CollectionRow, KeyPathComparator<CollectionRow>>
    private func columns(_ h: SortHeader<CollectionRow>) -> some TableColumnContent<CollectionRow, KeyPathComparator<CollectionRow>> {
        TableColumn(h("#", \CollectionRow.rank), value: \CollectionRow.rank) { r in
            Text(verbatim: "\(r.rank)").font(.dsSmall).monospacedDigit().foregroundStyle(Theme.ink3)
        }
        .width(min: 44, ideal: 48, max: 56)
        TableColumn(h("Key", \CollectionRow.keySort), value: \CollectionRow.keySort) { r in Text(verbatim: r.key).font(.dsMonoSmall).foregroundStyle(Theme.ink2) }.width(min: 76, ideal: 88)
        TableColumn(h("Title", \CollectionRow.title), value: \CollectionRow.title) { r in
            Text(r.title).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1).help(r.title)
        }
        .width(min: 160, ideal: 280)
        TableColumn(h("Change", \CollectionRow.note), value: \CollectionRow.note) { r in
            Text(r.note).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1).help(r.note)
        }
        .width(min: 140, ideal: 240)
        TableColumn(h("Jira", \CollectionRow.jiraStatus), value: \CollectionRow.jiraStatus) { r in
            if r.jiraStatus.isEmpty { Text("—").foregroundStyle(Theme.ink3) } else { Pill(text: r.jiraStatus, tag: jiraTag(r.jiraStatus)) }
        }
        .width(min: 70, ideal: 100)
        TableColumn(h("Effort", \CollectionRow.effortSort), value: \CollectionRow.effortSort) { r in
            if let e = r.effort { EffortPill(effort: e) } else { Text("—").foregroundStyle(Theme.ink3) }
        }
        .width(min: 56, ideal: 72)
        TableColumn(h("Labels", \CollectionRow.labelText), value: \CollectionRow.labelText) { r in
            HStack(spacing: 4) { ForEach(r.labels, id: \.self) { Pill(text: $0) } }.help(r.labels.joined(separator: ", "))
        }
        .width(min: 120, ideal: 260)
    }
}
