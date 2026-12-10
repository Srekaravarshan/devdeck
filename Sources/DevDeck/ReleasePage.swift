import AppKit
import SwiftUI

extension DeskNav {
    static let releasePrefix = "desk:release:"
    static func release(_ id: String) -> String { releasePrefix + id }
}

/// One release: countdown header, the gate per tracked ticket, and your plate items aimed at it
/// (flagging the ones that aren't tracked in the release yet).
struct ReleasePageView: View {
    let id: String
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        if let r = desk.releases.first(where: { $0.id == id }) {
            let tickets = r.tickets ?? []
            let mine = plate.open.filter { $0.release == id }
            let tracked = Set(tickets.map(\.key))
            let pool = Dictionary(desk.pool(triage: plate.triage).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    facts(r, tickets: tickets.count, plate: mine.count)   // the name is the window title and the sidebar row
                    if let c = r.cutoffDate, c > Date(), c.timeIntervalSinceNow < 3 * 3600, mine.contains(where: { !tracked.contains($0.key) }) {
                        ErrorBanner(message: "Cutoff in \(ReleaseHeader.countdown(to: c)) and some plate items aren't in this release yet.", level: .warning)
                    }

                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("Tickets · \(tickets.count)").font(.dsSection).foregroundStyle(Theme.ink)
                        if tickets.isEmpty {
                            Text("No tickets tracked in this release yet.").font(.dsSmall).foregroundStyle(Theme.ink2)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(tickets) { t in gateRow(t); Rectangle().fill(Theme.sep).frame(height: 1) }
                            }
                            .overlay(RoundedRectangle(cornerRadius: Radius.card).stroke(Theme.sep))
                        }
                    }

                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("My plate · \(mine.count)").font(.dsSection).foregroundStyle(Theme.ink)
                        if mine.isEmpty {
                            Text("Nothing on your plate is aimed at this release.").font(.dsSmall).foregroundStyle(Theme.ink2)
                        }
                        ForEach(mine) { e in
                            Button { store.selectedActionID = AreaNav.item(e.key) } label: {
                                HStack(spacing: 10) {
                                    Text(verbatim: e.key).font(.dsMonoSmall).foregroundStyle(Theme.ink2).copyMenu(e.key).frame(width: 84, alignment: .leading)
                                    Text(pool[e.key]?.title ?? e.key).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1)
                                    Spacer()
                                    if !tracked.contains(e.key) { TagPill(text: "Not in release yet", tag: .orange) }
                                    PlateStagePill(stage: e.stage)
                                }
                                .frame(height: Metric.rowRich).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(Space.xl).frame(maxWidth: 1000, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.page)
            .navigationTitle(r.name ?? r.id)
        } else {
            EmptyStateView(systemImage: "flag.slash", title: "Release not found", message: "\(id) isn't in the desk snapshot any more.")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func gateRow(_ t: DeskReleaseTicket) -> some View {
        let checks = t.checks ?? []
        return HStack(alignment: .top, spacing: 10) {
            Text(verbatim: t.key).font(.dsMonoSmall).foregroundStyle(Theme.ink2).copyMenu(t.key).frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(t.title ?? t.key).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1)
                if let b = t.branch, !b.isEmpty {
                    Label { Text(verbatim: b).copyMenu(b) } icon: { Image(systemName: "arrow.triangle.branch") }
                        .font(.dsMonoSmall).foregroundStyle(Theme.ink3).lineLimit(1)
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
        .onTapGesture { store.selectedActionID = plate.isOnPlate(t.key) ? AreaNav.item(t.key) : HatchNav.ticket(t.key) }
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
