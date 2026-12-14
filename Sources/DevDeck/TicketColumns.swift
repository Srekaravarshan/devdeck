import SwiftUI

// The columns every Jira-ticket table shares (Bug pool, My plate, Done this month, Backlog, collections,
// My work, release pages). Each row carries the ticket's `PoolBug` record from `DeskStore.ticket(_:)`, the
// one place a ticket's priority, status, effort, area, stack, labels, PRs, fix, plate stage, release and
// marks are worked out, so a ticket reads the same in every table. A page adds only its own columns
// (stage, pipeline, gate, …) after these. Todos and Workspaces aren't ticket tables and don't use this.

/// A table row about one or more Jira tickets (a release row can hold tickets fixed together).
protocol TicketRow: Identifiable where ID == String {
    /// The first ticket's record; the shared columns and sorts read it.
    var facts: PoolBug { get }
    /// Every ticket in the row, first one first.
    var keys: [String] { get }
}

extension TicketRow {
    var keys: [String] { [id] }
}

extension PoolBug: TicketRow {
    var facts: PoolBug { self }
}

enum TicketColumns {
    /// Sort keys for the shared columns. Pages append their own (with different ids).
    static func sortKeys<Row: TicketRow>() -> [SortKey<Row>] {
        [
            SortKey("priority", "Priority", \Row.facts.prioritySort), SortKey("key", "Key", \Row.facts.keySort),
            SortKey("title", "Title", \Row.facts.title), SortKey("type", "Type", \Row.facts.typeSort),
            SortKey("jira", "Jira", \Row.facts.jiraSort), SortKey("stack", "Stack", \Row.facts.stackSort),
            SortKey("area", "Area", \Row.facts.areaSort), SortKey("effort", "Effort", \Row.facts.effortSort),
            SortKey("labels", "Labels", \Row.facts.labelSort), SortKey("age", "Updated", \Row.facts.ageSort),
            SortKey("fix", "Fix", \Row.facts.fixSort), SortKey("prs", "PRs", \Row.facts.prSort),
            SortKey("plate", "Plate", \Row.facts.plateOrder), SortKey("release", "Release", \Row.facts.releaseSort),
            SortKey("marks", "Marks", \Row.facts.marksSort),
        ]
    }

    /// Title and marks: the first columns of every ticket table. A page's Stage column goes right after.
    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func lead<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Title", \Row.facts.title), value: \Row.facts.title) { r in TitleCell(row: r) }
            .width(min: 200, ideal: 360)
        TableColumn(h("Marks", \Row.facts.marksSort), value: \Row.facts.marksSort) { r in
            PerTicket(keys: r.keys) { MarksCell(key: $0) }
        }
        .width(min: 70, ideal: 140)
    }

    /// Where the work stands: stack, PRs, Flock and release. After the page's Stage, before its other columns.
    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func core<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        stack(h)
        prsAndFlock(h)
        release(h)
    }

    /// The rest of the ticket's details, after any page columns.
    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func details<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        jiraAndType(h)
        areaAndEffort(h)
        labels(h)
        updated(h)
        fix(h)
        plate(h)
    }

    // The pieces, for pages that show only some of them (the release table).

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func stack<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Stack", \Row.facts.stackSort), value: \Row.facts.stackSort) { r in
            if let s = r.facts.stack { TagPill(text: s.rawValue, tag: s.tag) } else { Dash() }
        }
        .width(min: 50, ideal: 60)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func prsAndFlock<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("PRs", \Row.facts.prSort), value: \Row.facts.prSort) { r in TicketPRCell(prs: r.facts.prs) }
            .width(min: 80, ideal: 150)
        TableColumn("Flock") { r in FlockCell(keys: r.keys) }
            .width(min: 70, ideal: 120)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func release<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Release", \Row.facts.releaseSort), value: \Row.facts.releaseSort) { r in
            Text(r.facts.releaseName.isEmpty ? "—" : r.facts.releaseName).font(.dsSmall)
                .foregroundStyle(r.facts.releaseName.isEmpty ? Theme.ink3 : Theme.ink2).lineLimit(1)
        }
        .width(min: 70, ideal: 120)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func jiraAndType<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        jira(h)
        TableColumn(h("Type", \Row.facts.typeSort), value: \Row.facts.typeSort) { r in
            Text(r.facts.type.isEmpty ? "—" : r.facts.type).font(.dsSmall).foregroundStyle(r.facts.type.isEmpty ? Theme.ink3 : Theme.ink2).lineLimit(1)
        }
        .width(min: 44, ideal: 60)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func jira<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Jira", \Row.facts.jiraSort), value: \Row.facts.jiraSort) { r in
            PerTicket(keys: r.keys) { k in JiraCell(status: k == r.id ? r.facts.jiraStatus : nil, key: k) }
        }
        .width(min: 70, ideal: 110)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func areaAndEffort<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Area", \Row.facts.areaSort), value: \Row.facts.areaSort) { r in
            Text(r.facts.area ?? "—").font(.dsSmall).foregroundStyle(r.facts.area == nil ? Theme.ink3 : Theme.ink2).lineLimit(1)
        }
        .width(min: 60, ideal: 110)
        effort(h)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func effort<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Effort", \Row.facts.effortSort), value: \Row.facts.effortSort) { r in
            if let e = r.facts.effort { EffortMeter(effort: e) } else { Dash() }
        }
        .width(min: 64, ideal: 80)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func labels<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Labels", \Row.facts.labelSort), value: \Row.facts.labelSort) { r in
            if r.facts.labels.isEmpty { Dash() }
            else { HStack(spacing: 4) { ForEach(r.facts.labels, id: \.self) { Pill(text: $0) } }.help(r.facts.labels.joined(separator: ", ")) }
        }
        .width(min: 80, ideal: 180)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func updated<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Updated", \Row.facts.ageSort), value: \Row.facts.ageSort) { r in
            Text(r.facts.ageText).font(.dsSmall).foregroundStyle((r.facts.ageDays ?? 0) > 180 ? Tag.orange.ink : Theme.ink2)
                .help("Last updated in Jira")
        }
        .width(min: 52, ideal: 64)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func fix<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Fix", \Row.facts.fixSort), value: \Row.facts.fixSort) { r in FixStatePill(state: r.facts.fix) }
            .width(min: 64, ideal: 76)
    }

    @TableColumnBuilder<Row, KeyPathComparator<Row>>
    static func plate<Row: TicketRow>(_ h: SortHeader<Row>) -> some TableColumnContent<Row, KeyPathComparator<Row>> {
        TableColumn(h("Plate", \Row.facts.plateOrder), value: \Row.facts.plateOrder) { r in
            PlateCell(key: r.id)
        }
        .width(min: 60, ideal: 84)
    }
}

/// The ticket PRs' Flock review, from Flock itself (worst PR wins); falls back to Hatch's view when no
/// Flock API key is set or the ticket has no PR on the desk.
private struct FlockCell: View {
    let keys: [String]
    @ObservedObject private var flock = FlockStore.shared

    var body: some View {
        let refs = keys.flatMap { DeskStore.shared.ticket($0).prs }.compactMap(FlockStore.ref)
        if flock.hasKey, !refs.isEmpty {
            if let v = FlockVerdict.worst(refs.compactMap { flock.verdict($0) }) {
                TagPill(text: v.text, tag: v.tag).help("Flock: " + v.detail + (refs.count > 1 ? " (worst of \(refs.count) PRs)" : ""))
            } else {
                Text("…").font(.dsSmall).foregroundStyle(Theme.ink3).help("Asking Flock")
            }
        } else if let hatch = HatchStore.current {
            HatchReviewCell(keys: keys, hatch: hatch)
        } else {
            Dash()
        }
    }
}

/// Hatch's view of the review step, for tickets Flock can't answer for.
private struct HatchReviewCell: View {
    let keys: [String]
    @ObservedObject var hatch: HatchStore

    var body: some View {
            let i = HatchPipeline.Step.review.rawValue
            if let p = hatch.sharedPipeline(keys)?.pipeline, !p.details[i].isEmpty {
                let tag: Tag = switch p.states[i] {
                case .done: .green
                case .blocked, .failed: .red
                case .running: .blue
                case .current: .orange
                default: .grey
                }
                TagPill(text: p.details[i], tag: tag).help("From Hatch: " + p.details[i])
            } else {
                Dash()
            }
    }
}

/// Jira status pill; `status` nil means look the ticket up (other tickets in a fixed-together row).
private struct JiraCell: View {
    let status: String?
    let key: String
    var body: some View {
        let s = status ?? DeskStore.shared.ticket(key).jiraStatus
        if let s, !s.isEmpty { JiraPill(status: s) } else { Dash() }
    }
}

/// The ticket's stage when it's on the plate.
private struct PlateCell: View {
    let key: String
    @ObservedObject private var plate = PlateStore.shared
    var body: some View {
        if let e = plate.entry(key), e.isOpen { PlateStagePill(stage: e.stage) } else { Dash() }
    }
}

private struct Dash: View {
    var body: some View { Text("—").foregroundStyle(Theme.ink3) }
}

/// One line per ticket, for rows that hold tickets fixed together.
private struct PerTicket<Content: View>: View {
    let keys: [String]
    @ViewBuilder let content: (String) -> Content

    var body: some View {
        if keys.count == 1, let k = keys.first {
            content(k)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(keys, id: \.self) { content($0).frame(height: 30, alignment: .leading) }
            }
        }
    }
}

/// Title cell: the ticket label (one per ticket in a fixed-together row) and the pool's triage notes.
private struct TitleCell<Row: TicketRow>: View {
    let row: Row

    var body: some View {
        if row.keys.count > 1 {
            VStack(alignment: .leading, spacing: 4) {
                Label("Fixed together", systemImage: "link").font(.dsCaption).foregroundStyle(Theme.ink3)
                ForEach(row.keys, id: \.self) { TicketLabel(key: $0, title: ticketTitle($0)).frame(height: 30, alignment: .leading) }
            }
            .padding(.vertical, 3)
        } else {
            HStack(spacing: 6) {
                TicketLabel(key: row.id, title: row.facts.title)
                if let d = row.facts.duplicateOf, !d.isEmpty { TagPill(text: "dup of \(d)", tag: .grey) }
                if let w = row.facts.waitingOn, !w.isEmpty { TagPill(text: "waiting: \(w)", tag: .orange) }
            }
        }
    }
}

/// The ticket's open PR (or first PR), with a count of the rest.
struct TicketPRCell: View {
    let prs: [DeskPR]
    var body: some View {
        HStack(spacing: 4) {
            if let pr = prs.first(where: { $0.state == "open" }) ?? prs.first {
                PRPill(repo: repoShort(pr.repo ?? ""), number: Int(pr.num ?? "") ?? 0,
                       state: pr.state == "merged" ? .merged : (pr.state == "open" ? .open : .draft), url: pr.url)
                    .help(prs.map { "\($0.repo ?? "")#\($0.num ?? "") \($0.state ?? "")" }.joined(separator: "\n"))
            } else {
                Text("—").foregroundStyle(Theme.ink3)
            }
            if prs.count > 1 { Text("+\(prs.count - 1)").font(.dsCaption).foregroundStyle(Theme.ink3) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).clipped()
    }
}
