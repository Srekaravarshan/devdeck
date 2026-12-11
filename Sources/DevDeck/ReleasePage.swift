import AppKit
import SwiftUI

extension DeskNav {
    static let releasePrefix = "desk:release:"
    static func release(_ id: String) -> String { releasePrefix + id }
}

/// One release: countdown header, how many tickets are merged into their squad line, and per ticket
/// the Hatch pipeline (branch → release) with the gate checks (membership is the desk's).
struct ReleasePageView: View {
    let id: String
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore

    @State private var selection: Set<String> = []
    @State private var editing: DeskRelease?
    @State private var deleting = false

    var body: some View {
        if let r = desk.releases.first(where: { $0.id == id }) {
            let tickets = r.tickets ?? []
            let mine = plate.open.filter { plate.release(of: $0.key) == id }
            let unmerged = plate.unmerged(in: id)
            let rows = desk.fixGroups(tickets).map { ReleaseRowModel($0, release: r, pipeline: groupPipeline($0), plate: plate) }
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Space.m) {
                    facts(r, tickets: tickets.count, plate: mine.count)   // the name is the window title and the sidebar row
                    if !tickets.isEmpty { mergeSummary(tickets) }
                    if let c = r.cutoffDate, c > Date(), c.timeIntervalSinceNow < 3 * 3600, !unmerged.isEmpty {
                        ErrorBanner(message: "Cutoff in \(ReleaseHeader.countdown(to: c)) and \(unmerged.count) plate item\(unmerged.count == 1 ? " isn't" : "s aren't") merged yet.", level: .warning)
                    }
                }
                .padding(.horizontal, Space.xl).padding(.vertical, Space.l)
                .fixedSize(horizontal: false, vertical: true)
                table(rows, total: rows.count).frame(maxHeight: .infinity)
            }
            .background(Theme.page)
            .navigationTitle(r.name ?? r.id)
            .task(id: id) { await loadPipelines(tickets.map(\.key)) }
            .sheet(item: $editing) { ReleaseEditSheet(editing: $0) }
        } else {
            EmptyStateView(systemImage: "flag.slash", title: "Release not found", message: "\(id) isn't in the desk snapshot any more.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    static let sortKeys: [SortKey<ReleaseRowModel>] = [
        SortKey("ticket", "Ticket", \ReleaseRowModel.title), SortKey("stage", "Stage", \ReleaseRowModel.progress),
        SortKey("jira", "Jira", \ReleaseRowModel.jiraStatus), SortKey("gate", "Gate", \ReleaseRowModel.gateSort),
        SortKey("key", "Key", \ReleaseRowModel.id),
    ]

    private func table(_ rows: [ReleaseRowModel], total: Int) -> some View {
        DataTable(noun: "row", rows: rows, total: total,
                  search: { r in (r.tickets.flatMap { [$0.key, ticketTitle($0.key), $0.branch ?? ""] }).joined(separator: " ") },
                  sortKeys: Self.sortKeys, defaultSort: "stage:a,key:a", sortStorage: "release.sortKeys", selection: $selection,
                  primary: { k in open(k) },
                  columns: columns) {
            EmptyView()
        } menu: { ids in
            let picked = rows.filter { ids.contains($0.id) }
            Button("Open in Jira") { for r in picked { for t in r.tickets { openURL(r.jiraURL(t)) } } }
            Button("Open Squad PR") { for r in picked { for pr in r.squadPRs { openURL(pr.url) } } }
                .disabled(picked.allSatisfy { $0.squadPRs.isEmpty })
            Button("Open Release PR") { for r in picked { for u in r.releaseURLs { openURL(u) } } }
                .disabled(picked.allSatisfy { $0.releaseURLs.isEmpty })
            Divider()
            Button(picked.flatMap(\.tickets).count == 1 ? "Copy Key" : "Copy Keys") { copy(picked.flatMap { $0.tickets.map(\.key) }.joined(separator: " ")) }
            Button("Copy Branch") { copy(picked.compactMap(\.branch).joined(separator: "\n")) }
                .disabled(picked.allSatisfy { $0.branch == nil })
        } empty: {
            EmptyStateView(systemImage: "tray", title: "No tickets", message: "No tickets tracked in this release yet.")
        }
    }

    @TableColumnBuilder<ReleaseRowModel, KeyPathComparator<ReleaseRowModel>>
    private func columns(_ h: SortHeader<ReleaseRowModel>) -> some TableColumnContent<ReleaseRowModel, KeyPathComparator<ReleaseRowModel>> {
        TableColumn(h("Ticket", \ReleaseRowModel.title), value: \ReleaseRowModel.title) { r in ticketCell(r) }
            .width(min: 200, ideal: 260)
        TableColumn(h("Jira", \ReleaseRowModel.jiraStatus), value: \ReleaseRowModel.jiraStatus) { r in jiraCell(r) }
            .width(min: 110, ideal: 120)
        TableColumn(h("Stage", \ReleaseRowModel.progress), value: \ReleaseRowModel.progress) { r in stageCell(r) }
            .width(min: PipelineView.width + 10, ideal: PipelineView.width + 10)
        TableColumn("Squad PR") { r in prCell(r.squadPRs, muted: r.squadMerged, line: r.line.map { "Ticket PR into \($0)" }) }
            .width(min: 80, ideal: 95)
        TableColumn("Release PR") { r in releaseCell(r) }
            .width(min: 80, ideal: 95)
        TableColumn(h("Gate", \ReleaseRowModel.gateSort), value: \ReleaseRowModel.gateSort) { r in gateCell(r) }
            .width(min: 60, ideal: 90)
    }

    private func ticketCell(_ r: ReleaseRowModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if r.tickets.count > 1 {
                Label("Fixed together", systemImage: "link").font(.dsCaption).foregroundStyle(Theme.ink3)
            }
            ForEach(r.tickets) { t in TicketLabel(key: t.key, title: t.title) }
        }
        .padding(.vertical, 3)
    }

    /// Jira status per ticket, lined up with the titles in the Ticket column (the key itself links to Jira).
    private func jiraCell(_ r: ReleaseRowModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if r.tickets.count > 1 { Text(" ").font(.dsCaption) }   // lines up with the titles under "Fixed together"
            ForEach(r.tickets) { t in
                Group { if let s = t.jiraStatus { JiraPill(status: s) } else { Text("—").foregroundStyle(Theme.ink3) } }
                    .frame(height: 30, alignment: .leading)
            }
        }
    }

    @ViewBuilder private func stageCell(_ r: ReleaseRowModel) -> some View {
        if let p = r.pipeline {
            VStack(alignment: .leading, spacing: 3) {
                PipelineView(pipeline: p).frame(width: PipelineView.width)
                Text(verbatim: mergeLine(p)).font(.dsCaption).lineLimit(1)
                    .foregroundStyle(p.states[HatchPipeline.Step.squad.rawValue] == .done ? Tag.green.ink : Theme.ink2)
                    .help(mergeLine(p) + (r.tickets.count > 1 ? "\nPipeline from \(r.pipelineKey ?? "")" : ""))
            }
            .padding(.vertical, 4)
        } else if r.tickets.contains(where: { hatch.ticket($0.key)?.loading == true }) {
            Text("Loading…").font(.dsCaption).foregroundStyle(Theme.ink3)
        } else {
            Text("—").foregroundStyle(Theme.ink3)
        }
    }

    private func prCell(_ prs: [DeskPR], muted: Bool, line: String?) -> some View {
        let repos = Set(prs.compactMap(\.repo))
        return VStack(alignment: .leading, spacing: 3) {
            if prs.isEmpty { Text("—").foregroundStyle(Theme.ink3) }
            ForEach(prs, id: \.self) { pr in
                StagePRPill(pr: pr, showRepo: repos.count > 1, help: line)
            }
        }
        .opacity(muted ? 0.55 : 1)
    }

    @ViewBuilder private func releaseCell(_ r: ReleaseRowModel) -> some View {
        let route = "\(r.line ?? "squad line") → \(r.release ?? "release")"
        if !r.releasePRs.isEmpty {
            prCell(r.releasePRs, muted: false, line: route)
        } else if let u = r.pastedRelease {
            Button { openURL(u) } label: { Text("Release PR ↗").font(.dsCaption) }.buttonStyle(.link).help(u + "\n" + route)
        } else if r.squadMerged {
            Text("Not opened").font(.dsCaption).foregroundStyle(Theme.ink3).help(route)
        } else {
            Text("—").foregroundStyle(Theme.ink3)
        }
    }

    @ViewBuilder private func gateCell(_ r: ReleaseRowModel) -> some View {
        if r.checks.isEmpty {
            Text("—").foregroundStyle(Theme.ink3)
        } else {
            HStack(spacing: 3) {
                ForEach(r.checks, id: \.self) { c in
                    StateGlyph(shape: c.ok == true ? .filled : .ring, color: c.ok == true ? Tag.green.ink : Tag.orange.ink, size: 7)
                }
                Text(verbatim: "\(r.checks.filter { $0.ok == true }.count)/\(r.checks.count)").font(.dsCaption).foregroundStyle(Theme.ink2)
            }
            .help(r.checks.map { "\($0.ok == true ? "✓" : "✗") \($0.label ?? "")" + ($0.detail.map { ": " + $0 } ?? "") }.joined(separator: "\n"))
        }
    }

    private func groupPipeline(_ g: [DeskReleaseTicket]) -> (key: String, pipeline: HatchPipeline)? {
        hatch.sharedPipeline(g.map(\.key))
    }

    private func open(_ key: String) { store.selectedActionID = plate.isOnPlate(key) ? AreaNav.item(key) : HatchNav.ticket(key) }

    /// The Hatch pipeline for a ticket, once loaded. A ticket fixed together with others shares the
    /// furthest-along pipeline of its group, so it counts as merged when the shared PR is.
    private func pipeline(_ key: String) -> HatchPipeline? {
        let group = desk.fixedTogether(with: key).map(\.key)
        return hatch.sharedPipeline(group.isEmpty ? [key] : group)?.pipeline
    }

    /// Where the ticket stands against its squad line, from the pipeline's squad and review steps.
    private func mergeLine(_ p: HatchPipeline) -> String {
        let squad = HatchPipeline.Step.squad.rawValue, review = HatchPipeline.Step.review.rawValue
        if p.states[squad] == .done { return "Merged · " + p.details[squad] }
        let reviewText = p.details[review].isEmpty ? "" : " · " + p.details[review]
        return "To merge" + reviewText
    }

    /// "N of M merged into the squad line", with the tickets still to merge.
    private func mergeSummary(_ tickets: [DeskReleaseTicket]) -> some View {
        let squad = HatchPipeline.Step.squad.rawValue
        let loaded = tickets.compactMap { t in pipeline(t.key).map { (t, $0) } }
        let toMerge = loaded.filter { $0.1.states[squad] != .done }
        let merged = loaded.count - toMerge.count
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.s) {
                TagPill(text: "\(merged) of \(tickets.count) merged", tag: merged == tickets.count ? .green : .orange, systemImage: "arrow.triangle.merge")
                if loaded.count < tickets.count {
                    Text("\(tickets.count - loaded.count) still loading from Hatch").font(.dsCaption).foregroundStyle(Theme.ink3)
                }
            }
        }
    }

    /// Ask Hatch for each ticket's status (skips ones fetched recently).
    private func loadPipelines(_ keys: [String]) async {
        for key in keys {
            if hatch.ticket(key) == nil { hatch.addTicket(key) } else { await hatch.loadTicket(key) }
        }
    }

    /// Countdown, dates and counts for the selected release; the name itself lives in the sidebar and title bar.
    private func facts(_ r: DeskRelease, tickets: Int, plate: Int) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.l) {
                if let c = r.cutoffDate {
                    if c > Date() {
                        TagPill(text: "Cutoff in " + ReleaseHeader.countdown(to: c), tag: ReleaseHeader.urgency(c), systemImage: "clock")
                    } else {
                        TagPill(text: "Cutoff passed", tag: .grey, systemImage: "clock")
                    }
                    fact("Cutoff", c.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                }
                if let s = r.releaseDate { fact("Ships", s.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) }
                fact("Tickets", "\(tickets)")
                fact("On my plate", "\(plate)")
                Spacer(minLength: 0)
                if r.isManual {
                    Text("Added in DevDeck").font(.dsSmall).foregroundStyle(Theme.ink3)
                    Button("Edit Dates") { editing = r }.buttonStyle(.dsSecondary)
                    Button("Delete") { deleting = true }.buttonStyle(.dsSecondary).disabled(tickets > 0)
                        .tooltip(tickets > 0 ? "Move its tickets to another release first" : "Remove this release from the desk", disabled: tickets > 0)
                        .confirmationDialog("Delete \(r.name ?? r.id)?", isPresented: $deleting) {
                            Button("Delete Release", role: .destructive) { if desk.deleteRelease(r.id) { store.selectedActionID = DeskNav.releases } }
                        }
                }
            }
            if let n = r.notes, !n.isEmpty {
                Text(n).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(2).help(n).textSelection(.enabled)
            }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label).font(.dsSmall).foregroundStyle(Theme.ink2)
            Text(value).font(.dsSmall.weight(.medium)).foregroundStyle(Theme.ink)
        }
    }

}

/// One release-page row: a fix group (tickets fixed in one PR or branch), usually a single ticket.
@MainActor
struct ReleaseRowModel: Identifiable {
    let id: String                 // the first ticket's key
    let tickets: [DeskReleaseTicket]
    let pipeline: HatchPipeline?
    let pipelineKey: String?
    let title: String
    let progress: Int              // steps done in the shared pipeline; -1 before Hatch answers
    let jiraStatus: String
    let checks: [DeskCheck]        // merged by label across the group: ok only if ok for all
    let gateSort: Int              // failing checks first
    let squadPRs: [DeskPR]
    let releasePRs: [DeskPR]
    let pastedRelease: String?
    let squadMerged: Bool
    let line: String?
    let release: String?
    let branch: String?

    init(_ g: [DeskReleaseTicket], release r: DeskRelease, pipeline shared: (key: String, pipeline: HatchPipeline)?, plate: PlateStore) {
        id = g[0].key
        tickets = g
        pipeline = shared?.pipeline
        pipelineKey = shared?.key
        title = g.map { ticketTitle($0.key) }.joined(separator: " · ")
        progress = shared.map { $0.pipeline.states.filter { $0 == .done }.count } ?? -1
        jiraStatus = g.compactMap(\.jiraStatus).first ?? ""
        var cs: [DeskCheck] = []
        for c in g.flatMap({ $0.checks ?? [] }) {
            if let i = cs.firstIndex(where: { $0.label == c.label }) {
                cs[i].ok = cs[i].ok == true && c.ok == true
                if c.ok != true, let d = c.detail { cs[i].detail = d }
            } else { cs.append(c) }
        }
        checks = cs
        gateSort = -cs.filter { $0.ok != true }.count
        func union(_ f: (DeskReleaseTicket) -> [DeskPR]?) -> [DeskPR] {
            var out: [DeskPR] = []
            // One PR listed on several tickets (with fields set by different writers) shows once.
            func id(_ p: DeskPR) -> String { p.url ?? "\(p.repo ?? "")#\(p.num ?? "")" }
            for p in g.flatMap({ f($0) ?? [] }) where !out.contains(where: { id($0) == id(p) }) { out.append(p) }
            return out
        }
        squadPRs = union(\.prs)
        releasePRs = union(\.releasePrs)
        pastedRelease = g.lazy.compactMap { plate.entry($0.key)?.releasePR }.first { !$0.isEmpty }
        line = g.lazy.compactMap(\.squadLine).first { !$0.isEmpty }
        squadMerged = line != nil || g.contains { $0.status == "merged" }
            || shared?.pipeline.states[HatchPipeline.Step.squad.rawValue] == .done
        release = r.name
        branch = g.lazy.compactMap(\.branch).first { !$0.isEmpty }
    }

    var releaseURLs: [String] { releasePRs.compactMap(\.url) + (pastedRelease.map { [$0] } ?? []) }

    func jiraURL(_ t: DeskReleaseTicket) -> String? { t.url ?? DevDeck.jiraURL(t.key)?.absoluteString }
}

/// "#5843 merged" (with the repo when a row has PRs in several repos); opens the PR.
struct StagePRPill: View {
    let pr: DeskPR
    var showRepo = false
    var help: String? = nil

    var body: some View {
        let state = pr.state ?? ""
        let text = (showRepo ? repoAbbrev(pr.repo) : "") + "#\(pr.num ?? "?")" + (state.isEmpty ? "" : " " + state)
        TagPill(text: text, tag: state == "merged" ? .green : state == "open" ? .blue : .grey, mono: true)
            .contentShape(Rectangle())
            .onTapGesture { openURL(pr.url) }
            .help([pr.repo.map { "\($0) #\(pr.num ?? "")" }, pr.url, help].compactMap { $0 }.joined(separator: "\n"))
            .accessibilityAddTraits(pr.url == nil ? [] : .isLink)
    }
}
