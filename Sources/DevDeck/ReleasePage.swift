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

    var body: some View {
        if let r = desk.releases.first(where: { $0.id == id }) {
            let tickets = r.tickets ?? []
            let mine = plate.open.filter { plate.release(of: $0.key) == id }
            let unmerged = plate.unmerged(in: id)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    facts(r, tickets: tickets.count, plate: mine.count)   // the name is the window title and the sidebar row
                    if !tickets.isEmpty { mergeSummary(tickets) }
                    if let c = r.cutoffDate, c > Date(), c.timeIntervalSinceNow < 3 * 3600, !unmerged.isEmpty {
                        ErrorBanner(message: "Cutoff in \(ReleaseHeader.countdown(to: c)) and \(unmerged.count) plate item\(unmerged.count == 1 ? " isn't" : "s aren't") merged yet.", level: .warning)
                    }

                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("Tickets · \(tickets.count)").font(.dsSection).foregroundStyle(Theme.ink)
                        if tickets.isEmpty {
                            Text("No tickets tracked in this release yet.").font(.dsSmall).foregroundStyle(Theme.ink2)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(desk.fixGroups(tickets), id: \.first!.key) { g in
                                    if g.count == 1 { gateRow(g[0]) } else { groupRow(g) }
                                    Rectangle().fill(Theme.sep).frame(height: 1)
                                }
                            }
                            .overlay(RoundedRectangle(cornerRadius: Radius.card).stroke(Theme.sep))
                        }
                    }
                }
                .padding(Space.xl).frame(maxWidth: 1000, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.page)
            .navigationTitle(r.name ?? r.id)
            .task(id: id) { await loadPipelines(tickets.map(\.key)) }
        } else {
            EmptyStateView(systemImage: "flag.slash", title: "Release not found", message: "\(id) isn't in the desk snapshot any more.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func gateRow(_ t: DeskReleaseTicket) -> some View {
        let checks = t.checks ?? []
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                TicketLabel(key: t.key, title: t.title).copyMenu(t.key)
                if let b = t.branch, !b.isEmpty {
                    Label { Text(verbatim: b).copyMenu(b) } icon: { Image(systemName: "arrow.triangle.branch") }
                        .font(.dsMonoSmall).foregroundStyle(Theme.ink3).lineLimit(1)
                }
                if let p = pipeline(t.key) {
                    HStack(spacing: Space.s) {
                        PipelineView(pipeline: p).frame(width: 200)
                        Text(verbatim: mergeLine(p)).font(.dsCaption)
                            .foregroundStyle(p.states[HatchPipeline.Step.squad.rawValue] == .done ? Tag.green.ink : Theme.ink2).lineLimit(1)
                    }
                    .padding(.vertical, 2)
                } else if hatch.ticket(t.key)?.loading == true {
                    Text("Loading pipeline…").font(.dsCaption).foregroundStyle(Theme.ink3)
                }
                if let n = t.notes, !n.isEmpty { Text(n).font(.dsCaption).foregroundStyle(Theme.ink2).lineLimit(2) }
                if !checks.isEmpty {
                    FlowRow(spacing: 6) {
                        ForEach(checks, id: \.self) { c in
                            HStack(spacing: 4) {
                                StateGlyph(shape: c.ok == true ? .filled : .ring, color: c.ok == true ? Tag.green.ink : Tag.orange.ink, size: 8)
                                Text(c.label ?? "").font(.dsCaption).foregroundStyle(Theme.ink2)
                            }
                            .help(c.detail ?? "")
                        }
                    }
                }
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach((t.prs ?? []).prefix(3), id: \.self) { pr in
                    PRPill(repo: pr.repo ?? "", number: Int(pr.num ?? "") ?? 0,
                           state: pr.state == "merged" ? .merged : (pr.state == "open" ? .open : .draft), url: pr.url)
                }
            }
            if let s = t.jiraStatus { JiraPill(status: s) }
            if plate.isOnPlate(t.key) { TagPill(text: "On plate", tag: .blue) }
        }
        .padding(.horizontal, Space.m).padding(.vertical, 8)
        .contentShape(Rectangle())
        .textSelection(.disabled)   // selectable text would swallow the row's click
        .onTapGesture { open(t.key) }
    }

    /// Tickets fixed in one PR (or branch) as one row: each title with its notes, one branch, one
    /// pipeline (the furthest along among them), the PRs, checks merged by label, Jira statuses.
    private func groupRow(_ g: [DeskReleaseTicket]) -> some View {
        let prs = Array(Set(g.flatMap { $0.prs ?? [] })).sorted { "\($0.repo ?? "")#\($0.num ?? "")" < "\($1.repo ?? "")#\($1.num ?? "")" }
        let prNames = prs.compactMap { p in p.num.map { "\(p.repo ?? "")#\($0)" } }
        var checks: [DeskCheck] = []
        for c in g.flatMap({ $0.checks ?? [] }) {
            if let i = checks.firstIndex(where: { $0.label == c.label }) {
                checks[i].ok = checks[i].ok == true && c.ok == true
                if c.ok != true, let d = c.detail { checks[i].detail = d }
            } else { checks.append(c) }
        }
        var jira: [String] = []
        for st in g.compactMap(\.jiraStatus) where !jira.contains(st) { jira.append(st) }
        let branch = g.compactMap(\.branch).first { !$0.isEmpty }
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Label("Fixed together" + (prNames.isEmpty ? "" : " in " + prNames.joined(separator: ", ")), systemImage: "link")
                    .font(.dsCaption).foregroundStyle(Theme.ink3)
                ForEach(g) { t in
                    VStack(alignment: .leading, spacing: 2) {
                        TicketLabel(key: t.key, title: t.title).copyMenu(t.key)
                        if let n = t.notes, !n.isEmpty { Text(n).font(.dsCaption).foregroundStyle(Theme.ink2).lineLimit(2) }
                    }
                    .contentShape(Rectangle())
                    .textSelection(.disabled)
                    .onTapGesture { open(t.key) }
                }
                if let b = branch {
                    Label { Text(verbatim: b).copyMenu(b) } icon: { Image(systemName: "arrow.triangle.branch") }
                        .font(.dsMonoSmall).foregroundStyle(Theme.ink3).lineLimit(1)
                }
                if let p = hatch.sharedPipeline(g.map(\.key)) {
                    HStack(spacing: Space.s) {
                        PipelineView(pipeline: p.pipeline).frame(width: 200)
                        Text(verbatim: mergeLine(p.pipeline) + (g.count > 1 ? " · from \(p.key)" : "")).font(.dsCaption)
                            .foregroundStyle(p.pipeline.states[HatchPipeline.Step.squad.rawValue] == .done ? Tag.green.ink : Theme.ink2).lineLimit(1)
                    }
                    .padding(.vertical, 2)
                } else if g.contains(where: { hatch.ticket($0.key)?.loading == true }) {
                    Text("Loading pipeline…").font(.dsCaption).foregroundStyle(Theme.ink3)
                }
                if !checks.isEmpty {
                    FlowRow(spacing: 6) {
                        ForEach(checks, id: \.self) { c in
                            HStack(spacing: 4) {
                                StateGlyph(shape: c.ok == true ? .filled : .ring, color: c.ok == true ? Tag.green.ink : Tag.orange.ink, size: 8)
                                Text(c.label ?? "").font(.dsCaption).foregroundStyle(Theme.ink2)
                            }
                            .help(c.detail ?? "")
                        }
                    }
                }
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(prs.prefix(3), id: \.self) { pr in
                    PRPill(repo: pr.repo ?? "", number: Int(pr.num ?? "") ?? 0,
                           state: pr.state == "merged" ? .merged : (pr.state == "open" ? .open : .draft), url: pr.url)
                }
            }
            VStack(alignment: .trailing, spacing: 4) { ForEach(jira, id: \.self) { JiraPill(status: $0) } }
        }
        .padding(.horizontal, Space.m).padding(.vertical, 8)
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
            if !toMerge.isEmpty {
                Text("To merge: " + toMerge.map { ticketTitle($0.0.key) }.joined(separator: " · "))
                    .font(.dsSmall).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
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
            }
            if let n = r.notes, !n.isEmpty {
                Text(n).font(.dsSmall).foregroundStyle(Theme.ink2).textSelection(.enabled)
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
