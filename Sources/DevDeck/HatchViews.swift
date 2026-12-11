import AppKit
import SwiftUI

// MARK: - Navigation

enum HatchNav {
    static let prefix = "hatch:"
    static let home = "hatch:home"
    static let squad = "hatch:squad"
    static let staging = "hatch:staging"
    static let workspaces = "hatch:workspaces"
    static let account = "hatch:account"
    static func ticket(_ key: String) -> String { "hatch:ticket:" + key }
    static func ticketKey(_ id: String) -> String? {
        id.hasPrefix("hatch:ticket:") ? String(id.dropFirst("hatch:ticket:".count)) : nil
    }
}

/// Detail pane for a `hatch:` selection.
struct HatchDetail: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    let id: String

    var body: some View {
        Group {
            if !store.envReady {
                // hatch needs the login shell's PATH; pages load their data once it is captured.
                ProgressView("Loading shell environment…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let key = HatchNav.ticketKey(id) {
                TicketView(key: key)
            } else {
                switch id {
                case HatchNav.squad: HatchSquadView()
                case HatchNav.staging: HatchStagingView()
                case HatchNav.workspaces: HatchWorkspacesView()
                case HatchNav.account: HatchAccountView()
                default: HatchHomeView()
                }
            }
        }
    }
}

extension ActionStore {
    /// Every checkout folder DevDeck knows (for finding the ticket each one is on).
    var checkoutPaths: [String] { actions.compactMap(\.repoPath) }
}

// MARK: - Pipeline

/// Where a ticket stands: Branch → PR → Review → Squad → Staging → Release, from `hatch status`.
extension HatchStore {
    /// For tickets fixed together (one PR or branch), the pipeline of the one furthest along: the
    /// others usually have no branch of their own in Hatch, so their own pipeline would sit empty.
    func sharedPipeline(_ keys: [String]) -> (key: String, pipeline: HatchPipeline)? {
        keys.compactMap { k -> (String, HatchPipeline)? in
            guard let e = ticket(k), e.status != nil else { return nil }
            return (k, HatchPipeline(e).withRelease(keys, hatch: self))
        }
        .max { a, b in a.1.states.filter { $0 == .done }.count < b.1.states.filter { $0 == .done }.count }
        .map { (key: $0.0, pipeline: $0.1) }
    }
}

struct HatchPipeline {
    /// The whole path of a ticket. `init(entry)` fills Branch…Staging from `hatch status`; `withRelease`
    /// fills Release PR…Shipped from the desk and the plate (Hatch has no data on promotion PRs).
    enum Step: Int, CaseIterable { case branch, pr, review, squad, staging, releasePR, announce, releaseFlock, releaseMerge, shipped
        var title: String {
            ["Branch", "PR", "Review", "Squad", "Staging", "Release PR", "Announce", "Release Flock", "Release merge", "Shipped"][rawValue]
        }
        /// What the step means, for the tooltip of a step with no live detail yet.
        var meaning: String {
            [
                "Push the ticket's work branch (hatch start creates it)",
                "Open the ticket PR into its squad line",
                "Pass the squad-merge gates: CI, code-owner approval, Flock on the latest commit, Hawk, docs, manual cases",
                "Merge the ticket into its squad line with hatch squad-merge",
                "Deploy the squad line to staging (optional)",
                "Open the squad line → release branch PR (hatch pr <line> --remote --destination release/<date>)",
                "Post the release PR in the release channel with the template",
                "Get Flock's approval on the release PR (hatch flock start <line> --repo …)",
                "The release managers merge the release PR into the release branch",
                "The release goes out with the ticket in it",
            ][rawValue]
        }
    }

    /// Hover text for a step: "Title — state", then the live detail, or what the step means.
    func tooltip(_ step: Step) -> String {
        let d = details[step.rawValue]
        return "\(step.title) — \(PipelineView.label(states[step.rawValue]))\n" + (d.isEmpty ? step.meaning : d)
    }
    static let stepCount = Step.allCases.count
    /// `skipped`: Staging is optional, so once the line moves on without a deploy it doesn't block.
    enum StepState { case done, current, blocked, failed, running, todo, skipped }

    /// For the component gallery.
    init(sample states: [StepState], details: [String] = []) {
        self.states = states
        self.details = details + Array(repeating: "", count: max(0, Self.stepCount - details.count))
    }
    struct Blocker { var kind: ProbeResult.Kind; var text: String }

    var states: [StepState] = Array(repeating: .todo, count: HatchPipeline.stepCount)
    /// One short line per step for the full timeline ("2 of 2 pushed", "#5589 open", "Flock clean").
    var details: [String] = Array(repeating: "", count: HatchPipeline.stepCount)
    var blocker: Blocker?
    var next: String?

    init(_ entry: HatchStore.TicketEntry) {
        guard let s = entry.status else {
            if let e = entry.error { blocker = Blocker(kind: .error, text: e.sentence) }
            return
        }
        let branches = s.currentBranches
        let prs = branches.flatMap { $0.pull_requests ?? [] }
        let open = prs.filter { $0.state == "open" }
        let merged = prs.filter { $0.merged_at != nil || $0.state == "merged" }
        var reached = 0

        let B = Step.branch.rawValue, P = Step.pr.rawValue, R = Step.review.rawValue, Q = Step.squad.rawValue
        let D = Step.staging.rawValue, L = Step.releaseMerge.rawValue
        if branches.contains(where: { $0.remote_exists == true }) { states[B] = .done; reached = B + 1 }
        if !prs.isEmpty { states[P] = open.contains { $0.draft == true } && merged.isEmpty ? .current : .done; reached = P + 1 }

        let flocks = open.compactMap(\.flock)
        let blocking = flocks.reduce(0) { $0 + ($1.blocking_findings ?? 0) }
        if !open.isEmpty || !merged.isEmpty {
            if blocking > 0 || flocks.contains(where: { $0.state == "changes_requested" }) {
                states[R] = .blocked
                blocker = Blocker(kind: .partial, text: "\(blocking) blocking Flock finding\(blocking == 1 ? "" : "s")")
                if open.contains(where: \.flockBehindHead) { next = "Re-verify Flock" }
            } else if flocks.contains(where: { ["reviewing", "reverifying"].contains($0.state ?? "") }) {
                states[R] = .running
            } else if open.contains(where: { $0.flockBehindHead || $0.flock?.state == "stale" }) {
                states[R] = .current
                next = "Re-verify Flock"
            } else if !merged.isEmpty || (!flocks.isEmpty && flocks.allSatisfy { $0.state == "clean" }) {
                states[R] = .done; reached = R + 1
            } else {
                states[R] = .current
                next = flocks.contains { $0.state == "not_reviewed" } ? "Start Flock review" : nil
            }
        }
        if branches.contains(where: { $0.docs?.status == "failed" }) && blocker == nil {
            blocker = Blocker(kind: .partial, text: "Docs gate failed")
        }

        let onSquad = !(s.squad_branches ?? []).isEmpty || merged.contains { $0.base?.hasPrefix("sse-squad-") == true }
        if onSquad { states[Q] = .done; reached = Q + 1 }

        let deploys = s.deployments ?? []
        if deploys.contains(where: { ["queued", "running", "prepared"].contains($0.outcome ?? "") }) { states[D] = .running }
        else if deploys.contains(where: { $0.outcome == "succeeded" }) { states[D] = .done; reached = D + 1 }
        else if let d = deploys.first, ["failed", "unstable", "aborted"].contains(d.outcome ?? "") {
            states[D] = .failed
            blocker = blocker ?? Blocker(kind: .error, text: "Deploy \(d.outcome!)" + (d.failure_stage.map { " at \($0)" } ?? ""))
        }

        // A ticket PR merged straight into a release branch (no squad line): the release merge is done.
        if merged.contains(where: { $0.base?.hasPrefix("release/") == true || $0.base == "master" }) { states[L] = .done }
        // Steps after Staging are the desk's (`withRelease`), so only mark the current step up to here.
        if reached <= D, states[reached] == .todo { states[reached] = .current }
        details = Self.details(s, branches: branches, prs: prs, open: open, merged: merged, blocking: blocking)
        if next == nil {
            next = switch reached {
            case B: "Push the branch"
            case P: "Push & open PR"
            case Q: "Merge into a squad line"
            default: nil
            }
        }
    }
}

extension HatchPipeline {
    private static func details(_ s: TicketStatus, branches: [TicketStatus.Branch], prs: [PullRequest],
                                open: [PullRequest], merged: [PullRequest], blocking: Int) -> [String] {
        var d = Array(repeating: "", count: stepCount)
        let D = Step.staging.rawValue, L = Step.releaseMerge.rawValue
        let pushed = branches.filter { $0.remote_exists == true }.count
        d[0] = branches.isEmpty ? "No branch yet"
            : pushed == branches.count ? (branches.count == 1 ? "Pushed" : "\(pushed) branches pushed")
            : pushed == 0 ? "Not pushed" : "\(pushed) of \(branches.count) pushed"

        if prs.isEmpty { d[1] = "No PR yet" }
        else if prs.count == 1, let pr = prs.first, let n = pr.number {
            let st = pr.merged_at != nil || pr.state == "merged" ? "merged" : pr.draft == true ? "draft" : (pr.state ?? "")
            d[1] = "#\(n) \(st)" + (pr.base.map { " → \($0)" } ?? "")
        } else {
            d[1] = [open.isEmpty ? nil : "\(open.count) open", merged.isEmpty ? nil : "\(merged.count) merged"]
                .compactMap { $0 }.joined(separator: " · ")
            if d[1].isEmpty { d[1] = "\(prs.count) closed" }
        }

        let flocks = open.compactMap(\.flock)
        if blocking > 0 { d[2] = "\(blocking) blocking finding\(blocking == 1 ? "" : "s")" }
        else if flocks.contains(where: { ["reviewing", "reverifying"].contains($0.state ?? "") }) { d[2] = "Flock reviewing" }
        else if open.contains(where: \.flockBehindHead) { d[2] = "New commits since review" }
        else if flocks.contains(where: { $0.state == "changes_requested" }) { d[2] = "Changes requested" }
        else if !flocks.isEmpty && flocks.allSatisfy({ $0.state == "clean" }) { d[2] = "Flock clean" }
        else if flocks.contains(where: { $0.state == "not_reviewed" }) { d[2] = "Not reviewed" }
        else if let st = flocks.first?.state { d[2] = "Flock " + st.replacingOccurrences(of: "_", with: " ") }
        else if !merged.isEmpty { d[2] = "Merged" }
        else if !prs.isEmpty { d[2] = "No Flock review" }

        if let sq = s.squad_branches?.compactMap(\.branch).first { d[3] = sq }
        else if let base = merged.compactMap(\.base).first(where: { $0.hasPrefix("sse-squad-") }) { d[3] = base }
        else if let base = open.compactMap(\.base).first(where: { $0.hasPrefix("sse-squad-") }) { d[3] = "PR open into \(base)" }
        else { d[3] = "Not on a squad line" }

        if let dep = s.deployments?.first {
            let outcome = (dep.outcome ?? "unknown").replacingOccurrences(of: "_", with: " ").capitalized
            d[D] = outcome + (dep.target_name.map { " on \($0)" } ?? "")
            if let f = dep.failure_stage, ["failed", "unstable", "aborted"].contains(dep.outcome ?? "") { d[D] += " at \(f)" }
        } else { d[D] = "Not deployed" }

        if let base = merged.compactMap(\.base).first(where: { $0.hasPrefix("release/") || $0 == "master" }) { d[L] = "Merged into \(base)" }
        return d
    }
}

/// Full-width version of `PipelineView` for the ticket page: each step with its name and a detail line under it.
struct PipelineTimeline: View {
    let pipeline: HatchPipeline

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(HatchPipeline.Step.allCases, id: \.self) { step in
                let i = step.rawValue
                let state = pipeline.states[i]
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        PipelineView.dot(state).frame(width: 14, height: 14)
                        if step != .shipped {
                            Rectangle().fill(PipelineView.lineColor(state)).frame(height: 1.5).padding(.trailing, 6)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(state == .todo || state == .skipped ? Theme.ink2 : Theme.ink)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        Text(PipelineView.label(state).capitalizedFirst)
                            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(PipelineView.color(state))
                        if !pipeline.details[i].isEmpty {
                            Text(verbatim: pipeline.details[i]).font(.system(size: 11)).foregroundStyle(Theme.ink2)
                                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.trailing, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .help(pipeline.tooltip(step))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.hover.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.sep, lineWidth: 1))
    }
}

private extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

/// Compact pipeline for tables: a dot per step with its short name under it (current step in ink),
/// the state and detail in the tooltip. Needs about 44 pt per step.
struct PipelineView: View {
    let pipeline: HatchPipeline
    static let width: CGFloat = 460

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(HatchPipeline.Step.allCases, id: \.self) { step in
                let i = step.rawValue
                let state = pipeline.states[i]
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 0) {
                        Self.dot(state).frame(width: 12, height: 12)
                        if step != .shipped {
                            Rectangle().fill(Self.lineColor(state)).frame(height: 1.5)
                        }
                    }
                    Text(step.title)
                        .font(.system(size: 9, weight: state == .current || state == .blocked ? .semibold : .regular))
                        .foregroundStyle(state == .current || state == .blocked ? Theme.ink : Theme.ink3)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .help(pipeline.tooltip(step))
            }
        }
    }

    static func lineColor(_ s: HatchPipeline.StepState) -> Color {
        s == .done || s == .skipped ? Tag.green.ink.opacity(0.6) : Theme.ink3.opacity(0.4)
    }

    static func color(_ s: HatchPipeline.StepState) -> Color {
        switch s { case .done: Tag.green.ink; case .current, .running: Tag.blue.ink; case .blocked: Tag.orange.ink
        case .failed: Tag.red.ink; case .todo, .skipped: Theme.ink3 }
    }

    @ViewBuilder static func dot(_ state: HatchPipeline.StepState) -> some View {
        switch state {
        case .done: Image(systemName: "circle.fill").font(.system(size: 9)).foregroundStyle(Tag.green.ink)
        case .current: Image(systemName: "circle.inset.filled").font(.system(size: 11)).foregroundStyle(Tag.blue.ink)
        case .blocked: Image(systemName: "triangle.fill").font(.system(size: 9)).foregroundStyle(Tag.orange.ink)
        case .failed: Image(systemName: "diamond.fill").font(.system(size: 9)).foregroundStyle(Tag.red.ink)
        case .running: ProgressView().controlSize(.mini).frame(width: 12, height: 12)
        case .todo: Image(systemName: "circle").font(.system(size: 9)).foregroundStyle(Theme.ink3)
        case .skipped: Image(systemName: "minus.circle").font(.system(size: 9)).foregroundStyle(Theme.ink3)
        }
    }

    static func label(_ s: HatchPipeline.StepState) -> String {
        switch s { case .done: "done"; case .current: "current"; case .blocked: "blocked"
        case .failed: "failed"; case .running: "running"; case .todo: "not yet"; case .skipped: "skipped" }
    }
}

// MARK: - Page chrome

/// Hatch page: scrollable content, error banner, and the jobs log at the bottom.
struct HatchPage<Content: View, Tools: View>: View {
    @EnvironmentObject private var hatch: HatchStore
    let title: String
    var error: HatchError? = nil
    @ViewBuilder let content: Content
    @ViewBuilder let tools: Tools

    var body: some View {
        VStack(spacing: 0) {
            if let error { HatchErrorBanner(error: error) }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HatchLogPane()
                .fixedSize(horizontal: false, vertical: hatch.logTab == nil)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(title)
        // Page actions as text, so they don't read as duplicates of the window's icon buttons.
        .toolbar { ToolbarItemGroup(placement: .primaryAction) { Group { tools }.labelStyle(.titleOnly) } }
    }
}

struct HatchErrorBanner: View {
    let error: HatchError

    var body: some View {
        HStack(spacing: 8) {
            StatusGlyph(kind: .partial, size: 8)
            Text(error.sentence).foregroundStyle(Theme.ink)
            if let code = error.code { Text(code).copyable(code).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink3) }
            Spacer()
            if let fix = error.fixCommand {
                Button("Run \(fix.split(separator: " ").prefix(3).joined(separator: " "))…") { HatchStore.runInTerminal(fix) }
                    .controlSize(.small)
                    .help("Opens Terminal: \(fix)")
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 20).frame(height: 34)
        .background(Tag.orange.fill)
    }
}

/// Section heading + content, like the Overview.
struct HatchSection<Content: View>: View {
    let title: String
    var trailing: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                if let trailing { Text(trailing).font(.system(size: 11)).foregroundStyle(Theme.ink2) }
            }
            content
        }
        .padding(.bottom, 18)
    }
}

/// Bordered table container.
struct HatchTable<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.group, in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.fill))
    }
}

struct HatchHeaderRow: View {
    let columns: [(String, CGFloat?)]   // nil width = flexible
    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, c in
                if let w = c.1 { Text(c.0).frame(width: w, alignment: .leading) }
                else { Text(c.0).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
        .padding(.horizontal, 12).frame(height: 28)
    }
}

struct Pill: View {
    let text: String
    var tag: Tag = .grey
    var body: some View {
        Text(text).lineLimit(1)
            .font(.system(size: 11, weight: .medium)).foregroundStyle(tag.ink)
            .padding(.horizontal, 6).frame(height: 18)
            .background(tag.fill, in: .rect(cornerRadius: 4))
    }
}

func jiraTag(_ status: String?) -> Tag {
    let s = (status ?? "").lowercased()
    if s.contains("done") || s.contains("release") || s.contains("closed") { return .green }
    if s.contains("review") || s.contains("qa") || s.contains("test") || s.contains("pre-prod") { return .blue }
    if s.contains("progress") { return .orange }
    return .grey
}

func openURL(_ s: String?) { if let s, let url = URL(string: s) { NSWorkspace.shared.open(url) } }

func repoShort(_ r: String?) -> String { (r ?? "").split(separator: "/").last.map(String.init) ?? "" }

func shortSHA(_ s: String?) -> String { s.map { String($0.prefix(7)) } ?? "—" }

// MARK: - Log pane

/// Tabs for Hatch jobs; hidden until a tab is picked.
struct HatchLogPane: View {
    @EnvironmentObject private var hatch: HatchStore
    @State private var follow = true
    @State private var closed: Set<UUID> = []

    var body: some View {
        let jobs = hatch.jobs.filter { !closed.contains($0.id) }.reversed()
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                if jobs.isEmpty {
                    Text("Jobs you start here (deploy, merge, PR…) show their output in this log.")
                        .font(.system(size: 11)).foregroundStyle(Theme.ink3).padding(.horizontal, 10)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(Array(jobs)) { job in
                            TaskTabButton(run: job, selected: hatch.logTab == job.id) {
                                hatch.logTab = hatch.logTab == job.id ? nil : job.id
                            } onClose: {
                                closed.insert(job.id)
                                if hatch.logTab == job.id { hatch.logTab = nil }
                            }
                        }
                    }
                }
                Spacer()
                // Only waits can be abandoned: Jenkins keeps going. Merges/syncs aren't cut off mid-way.
                if let job = shown, job.state.isRunning, ["deploy", "instance-on"].contains(job.commandID) {
                    Button("Stop Waiting") { hatch.cancel(job) }.controlSize(.small)
                        .help("Stops following here; the Jenkins build keeps running")
                }
                if hatch.logTab == nil, !jobs.isEmpty {
                    Text("Log hidden · click a tab to show it").font(.system(size: 11)).foregroundStyle(Theme.ink3)
                }
            }
            .padding(.horizontal, 10).frame(height: 38)
            .background(Color(nsColor: .windowBackgroundColor))
            if let job = shown {
                Divider()
                LogLines(run: job, follow: $follow, filter: "", clearedThrough: -1)
                Divider()
                LogFooter(run: job, follow: follow)
            }
        }
        .background(Theme.log)
        .frame(maxHeight: shown == nil ? nil : 320)
    }

    private var shown: CommandRun? { hatch.logTab.flatMap { id in hatch.jobs.first { $0.id == id } } }
}

// MARK: - My work

/// Hatch list pages: shared table on top, the Hatch job log below, page actions in the toolbar.
struct HatchListPage<Content: View, Tools: View>: View {
    @EnvironmentObject private var hatch: HatchStore
    let title: String
    var error: HatchError? = nil
    @ViewBuilder let content: Content
    @ViewBuilder let tools: Tools

    var body: some View {
        VStack(spacing: 0) {
            if let error { HatchErrorBanner(error: error) }
            content
            Divider()
            HatchLogPane().fixedSize(horizontal: false, vertical: hatch.logTab == nil)
        }
        .background(Theme.page)
        .navigationTitle(title)
        .toolbar { ToolbarItemGroup(placement: .primaryAction) { Group { tools }.labelStyle(.titleOnly) } }
    }
}

/// One My work ticket as a table row, with sortable values.
struct TicketRowModel: Identifiable {
    let entry: HatchStore.TicketEntry
    let pipeline: HatchPipeline
    var id: String { entry.key }
    var keySort: Int { Int(entry.key.split(separator: "-").last ?? "") ?? 0 }
    var summary: String { entry.status?.ticket?.summary ?? entry.branch ?? "" }
    var title: String
    var jira: String { entry.status?.ticket?.status ?? "" }
    /// Steps done, so further-along tickets sort later.
    var progress: Int { pipeline.states.filter { $0 == .done }.count }
    var next: String { pipeline.blocker?.text ?? pipeline.next ?? "" }
    /// Blockers first, then tickets with a next step, then the rest.
    var nextSort: Int { pipeline.blocker != nil ? 0 : pipeline.next != nil ? 1 : 2 }
}

struct HatchHomeView: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @State private var adding = false
    @State private var newKey = ""
    @State private var starting = false
    @State private var selection = Set<String>()

    static let sortKeys: [SortKey<TicketRowModel>] = [
        SortKey("key", "Ticket", \TicketRowModel.keySort), SortKey("summary", "Summary", \TicketRowModel.title),
        SortKey("jira", "Jira", \TicketRowModel.jira), SortKey("progress", "Pipeline", \TicketRowModel.progress),
        SortKey("next", "Next", \TicketRowModel.nextSort),
    ]

    var body: some View {
        let rows = hatch.tickets.map { TicketRowModel(entry: $0, pipeline: HatchPipeline($0).withRelease([$0.key], hatch: hatch), title: ticketTitle($0.key)) }
        HatchListPage(title: "My work") {
            DataTable(noun: "ticket", rows: rows, total: rows.count,
                      search: { [$0.id, $0.summary, $0.jira, $0.entry.branch ?? "", $0.next].joined(separator: " ") },
                      sortKeys: Self.sortKeys, defaultSort: "next:a,key:d", sortStorage: "mywork.sortKeys", selection: $selection,
                      primary: { store.selectedActionID = HatchNav.ticket($0) }, columns: columns) {
                EmptyView()
            } menu: { keys in
                Button("Open") { if let k = keys.first { store.selectedActionID = HatchNav.ticket(k) } }.disabled(keys.count != 1)
                Button("Refresh") { for k in keys { Task { await hatch.refreshTicket(k) } } }
                let urls = hatch.tickets.filter { keys.contains($0.key) }.compactMap { $0.status?.ticket?.url }
                if !urls.isEmpty { Button("Open in Jira") { urls.forEach { openURL($0) } } }
                Button("Copy Keys") { copy(keys.sorted().joined(separator: " ")) }
                let removable = hatch.tickets.filter { keys.contains($0.key) && $0.sources.isEmpty }
                if !removable.isEmpty { Button("Stop Tracking") { removable.forEach { hatch.removeTicket($0.key) } } }
            } empty: {
                EmptyStateView(systemImage: "tray", title: "No tickets yet",
                               message: "Hatch finds tickets in ~/work and in the branches your checkouts are on.",
                               actionTitle: "Start Ticket…") { starting = true }
            }
        } tools: {
            Button { Task { await hatch.refreshMyWork(checkoutPaths: store.checkoutPaths) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .help("Re-reads ~/work, then runs hatch status once per ticket")
            Button { adding = true } label: { Label("Add Ticket", systemImage: "plus") }
                .help("Track a ticket that isn't in ~/work or a checkout")
                .popover(isPresented: $adding) {
                    HStack {
                        TextField("SSE-12345", text: $newKey).frame(width: 160).onSubmit(add)
                        Button("Add", action: add).keyboardShortcut(.defaultAction)
                    }
                    .padding(12)
                }
            Button { starting = true } label: { Label("Start Ticket…", systemImage: "play.fill") }
                .keyboardShortcut("n", modifiers: .command)
        }
        .sheet(isPresented: $starting) { StartTicketSheet() }
    }

    @TableColumnBuilder<TicketRowModel, KeyPathComparator<TicketRowModel>>
    private func columns(_ h: SortHeader<TicketRowModel>) -> some TableColumnContent<TicketRowModel, KeyPathComparator<TicketRowModel>> {
        TableColumn(h("Ticket", \TicketRowModel.keySort), value: \TicketRowModel.keySort) { r in
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).font(.dsBody.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(verbatim: r.entry.loading && r.title == r.id ? "\(r.id) · Loading…" : [r.id, r.entry.error?.sentence].compactMap { $0 }.joined(separator: " · "))
                    .font(.dsCaption.monospaced()).foregroundStyle(Theme.ink3).lineLimit(1)
            }
        }
        .width(min: 180, ideal: 320)
        TableColumn(h("Jira", \TicketRowModel.jira), value: \TicketRowModel.jira) { r in
            if r.jira.isEmpty { Text("—").foregroundStyle(Theme.ink3) } else { JiraPill(status: r.jira) }
        }
        .width(min: 110, ideal: 130)
        TableColumn(h("Pipeline", \TicketRowModel.progress), value: \TicketRowModel.progress) { r in PipelineView(pipeline: r.pipeline).frame(width: PipelineView.width) }.width(min: PipelineView.width + 10, ideal: PipelineView.width + 10)
        TableColumn(h("Next", \TicketRowModel.nextSort), value: \TicketRowModel.nextSort) { r in
            HStack(spacing: 6) {
                if let b = r.pipeline.blocker {
                    StatusGlyph(kind: b.kind, size: 7)
                    Text(b.text).foregroundStyle(b.kind.tag.ink)
                } else if let n = r.pipeline.next {
                    Text(n).foregroundStyle(Theme.ink2)
                } else if r.entry.status == nil, !r.entry.loading, r.entry.error == nil {
                    Text("Not loaded").foregroundStyle(Theme.ink3)
                }
                if r.entry.loading { ProgressView().controlSize(.mini) }
            }
            .font(.dsSmall).lineLimit(1)
        }
        .width(min: 140, ideal: 280)
    }

    private func add() { hatch.addTicket(newKey); newKey = ""; adding = false }
}

// MARK: - Ticket

/// The one page for a ticket, opened from Work (`hatch:ticket:KEY`) and from Bugs (`bugs:item:KEY`):
/// header, the full pipeline, the plate panel (stage, release, next step, repro, test cases, notes,
/// setup, links, release gate) and Hatch's details (repositories, worktrees, Flock, gates, review
/// threads, deployments). Both ids live in the Work area, so opening a ticket never swaps the sidebar.
struct TicketView: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @ObservedObject private var plate = PlateStore.shared
    let key: String
    @State private var flock: FlockReview?
    @State private var flockError: HatchError?
    @State private var flockLoading = false
    @State private var hawk: HawkCheck?
    @State private var hawkError: HatchError?
    @State private var threads: [Int: PRComments] = [:]
    @State private var prSheet = false
    @State private var mergeSheet = false
    @State private var releasePRSheet = false
    @State private var announceSheet = false
    @State private var reviewMessage = false
    @State private var flockAsk: FlockAsk?

    var body: some View {
        let entry = hatch.ticket(key) ?? HatchStore.TicketEntry(key: key)
        let s = entry.status
        let branches = s?.currentBranches ?? []
        let together = DeskStore.shared.fixedTogether(with: key)
        let shared = together.count > 1 ? hatch.sharedPipeline(together.map(\.key)) : nil
        let p = shared?.pipeline ?? HatchPipeline(entry).withRelease(together.isEmpty ? [key] : together.map(\.key), hatch: hatch)
        let onPlate = plate.isOnPlate(key)
        let hasPanel = plate.entry(key) != nil   // PlatePanel also draws for shipped / dropped entries
        let tracked = hatch.ticket(key) != nil
        HatchPage(title: key, error: entry.error) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    if onPlate { BackLink(title: "My plate", parent: AreaNav.plate) }
                    BackLink(title: "My work", parent: HatchNav.home)
                }
                .padding(.bottom, 8)
                if !hasPanel {   // the plate panel has its own header with these
                    HStack(spacing: 8) {
                        Text(verbatim: key).font(.dsMono).foregroundStyle(Theme.ink2).copyable(key)
                        if let st = s?.ticket?.status { JiraPill(status: st) }
                        Spacer()
                    }
                    .padding(.bottom, 4)
                    Text(TicketTitles.shared.known(key) ?? (entry.loading ? "Loading…" : key)).font(.dsDocTitle).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true).padding(.bottom, 12)
                }
                PlatePanel(key: key) { sharedTimeline(p, together: together, lead: shared?.key) }
                if !hasPanel { sharedTimeline(p, together: together, lead: shared?.key).padding(.bottom, 16) }
                if !tracked {
                    HStack(spacing: Space.m) {
                        Image(systemName: "arrow.triangle.branch").foregroundStyle(Theme.ink2)
                        Text("Branches, PRs, Flock and deploys come from Hatch.").font(.dsSmall).foregroundStyle(Theme.ink2)
                        Spacer()
                        Button("Load from Hatch") { hatch.addTicket(key) }.buttonStyle(.dsSecondary)
                            .help("Runs hatch status \(key) (read-only) and adds it to My work")
                    }
                    .padding(Space.m)
                    .background(Theme.hover, in: .rect(cornerRadius: Radius.card))
                    .padding(.bottom, 16)
                }

                HatchSection(title: "Repositories") {
                    HatchTable {
                        HatchHeaderRow(columns: [("Repo", 130), ("Branch", nil), ("Base", 190), ("Pull request", 110), ("Flock", 110), ("Docs", 60)])
                        if branches.isEmpty {
                            Divider()
                            Text(entry.loading ? "Loading…" : "No branches yet.").font(.system(size: 12)).foregroundStyle(Theme.ink2)
                                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(branches) { b in Divider(); RepoBranchRow(branch: b) }
                    }
                }

                if !entry.sources.isEmpty {
                    HatchSection(title: "On this Mac") {
                        HatchTable {
                            ForEach(Array(entry.sources.enumerated()), id: \.offset) { i, path in
                                if i > 0 { Divider() }
                                HStack {
                                    Image(systemName: "folder").foregroundStyle(Theme.ink2)
                                    Text((path as NSString).abbreviatingWithTildeInPath).copyable(path).font(.system(size: 12))
                                    if let br = GitInfo.branch(at: path) { Text(br).copyable(br).font(.system(size: 11)).foregroundStyle(Theme.ink2) }
                                    Spacer()
                                    Button("VS Code") { openInVSCode(path) }.controlSize(.small)
                                    Button("Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }.controlSize(.small)
                                }
                                .padding(.horizontal, 12).frame(height: 36)
                            }
                        }
                    }
                }

                let openPRs = branches.flatMap { b in (b.pull_requests ?? []).filter { $0.state == "open" }.map { (b.repository ?? "", $0) } }
                HatchSection(title: "Flock", trailing: flockSummary(branches).0) {
                    HatchTable {
                        if openPRs.isEmpty {
                            Text(entry.loading ? "Loading…" : "No open pull request.").font(.system(size: 12)).foregroundStyle(Theme.ink2)
                                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(Array(openPRs.enumerated()), id: \.offset) { i, item in
                            if i > 0 { Divider() }
                            FlockPRRow(ticketKey: key, repository: item.0, pr: item.1, ask: { flockAsk = $0 },
                                       refreshCheck: { refreshCheck(repository: item.0, number: item.1.number ?? 0) })
                        }
                        if !openPRs.isEmpty {
                            Divider()
                            HStack {
                                Text(flock == nil ? "Findings load on demand." : "\(findings.count) open finding\(findings.count == 1 ? "" : "s")")
                                    .font(.system(size: 12)).foregroundStyle(Theme.ink2)
                                Spacer()
                                Button(flockLoading ? "Loading…" : (flock == nil ? "Show Findings" : "Reload Findings")) { loadFlock() }
                                    .controlSize(.small).disabled(flockLoading)
                            }
                            .padding(.horizontal, 12).frame(height: 36)
                        }
                        if let flockError { Divider(); Text(flockError.sentence).font(.system(size: 12)).foregroundStyle(Tag.red.ink).padding(10) }
                        ForEach(findings) { f in Divider(); FindingRow(finding: f) }
                    }
                }

                HatchSection(title: "Gates") {
                    HatchTable {
                        gateRow("Docs", value: docsSummary(branches)) { EmptyView() }
                        Divider()
                        gateRow("Hawk", value: hawkSummary) {
                            Button("Check") { loadHawk() }.controlSize(.small)
                        }
                    }
                }

                let prs = branches.flatMap { b in (b.pull_requests ?? []).filter { $0.state == "open" }.map { (b.repository ?? "", $0) } }
                if !prs.isEmpty {
                    HatchSection(title: "Review threads") {
                        HatchTable {
                            ForEach(Array(prs.enumerated()), id: \.offset) { i, item in
                                if i > 0 { Divider() }
                                ThreadsBlock(repository: item.0, pr: item.1, comments: threads[item.1.number ?? 0]) {
                                    loadThreads(repository: item.0, number: item.1.number ?? 0)
                                }
                            }
                        }
                    }
                }

                HatchSection(title: "Deployments") {
                    let deploys = s?.deployments ?? []
                    if deploys.isEmpty {
                        Text("None yet. Staging takes squad lines.").font(.system(size: 12)).foregroundStyle(Theme.ink2)
                    } else {
                        HatchTable {
                            ForEach(Array(deploys.enumerated()), id: \.offset) { i, d in
                                if i > 0 { Divider() }
                                DeploymentRow(deployment: d)
                            }
                        }
                    }
                }
            }
        } tools: {
            Button { Task { await hatch.refreshTicket(key) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            if let url = s?.ticket?.url {
                Button { openURL(url) } label: { Label("Open in Jira", systemImage: "arrow.up.right.square") }
            }
            Menu {
                Button("Push & Open PR…") { prSheet = true }
                Button("Start Flock Review…") { flockAsk = .start(key, repo: nil) }
                Button("Re-verify Flock…") { flockAsk = .recheck(key, repo: nil) }
                Button("Merge into Squad Line…") { mergeSheet = true }
                Button("Open Release PR…") { releasePRSheet = true }
                Button("Announce Release PR…") { announceSheet = true }
                Button("Start Release Flock Review…") { flockAsk = releaseFlockAsk }
                    .disabled(releaseFlockAsk == nil || p.states[HatchPipeline.Step.releaseFlock.rawValue] != .current)
                Divider()
                Button("Copy Review Message…") { reviewMessage = true }
            } label: {
                Label(["Deploy the squad line", "Release-merge"].contains(p.next ?? "") ? "Go to Squad Lines" : (p.next ?? "Actions"), systemImage: "bolt")
            } primaryAction: {
                switch p.next {
                case "Start Flock review": flockAsk = .start(key, repo: nil)
                case "Re-verify Flock": flockAsk = .recheck(key, repo: nil)
                case "Merge into a squad line": mergeSheet = true
                case "Push & open PR", "Push the branch": prSheet = true
                case "Open the release PR": releasePRSheet = true
                case "Post to the release channel": announceSheet = true
                case "Start the release Flock review": flockAsk = releaseFlockAsk
                default: store.selectedActionID = HatchNav.squad   // deploy / release happen on the line
                }
            }
            .fixedSize()
        }
        .task(id: key) {
            if hatch.ticket(key) != nil { await hatch.loadTicket(key) }
            for t in DeskStore.shared.fixedTogether(with: key) where t.key != key && hatch.ticket(t.key) != nil { await hatch.loadTicket(t.key) }
        }
        .sheet(isPresented: $prSheet) { PRSheet(key: key, sources: entry.sources) }
        .sheet(isPresented: $mergeSheet) { SquadMergeSheet(line: nil, preset: [key]) }
        .sheet(isPresented: $releasePRSheet) { ReleasePRSheet(keys: fixKeys) }
        .sheet(isPresented: $announceSheet) { AnnounceSheet(keys: fixKeys) }
        .sheet(isPresented: $reviewMessage) { ReviewMessageSheet(key: key, status: s) }
        .alert(flockAsk?.title ?? "", isPresented: Binding(get: { flockAsk != nil }, set: { if !$0 { flockAsk = nil } }),
               presenting: flockAsk) { ask in
            Button(ask.confirm) {
                ask.run(hatch) { flock = nil; Task { await hatch.refreshTicket(key) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { ask in
            Text(ask.message)
        }
    }

    private var releaseFlockAsk: FlockAsk? { FlockAsk.release(for: fixKeys, hatch: hatch) }

    /// This ticket and any fixed in the same PR: they share one release PR and one post.
    private var fixKeys: [String] {
        let g = DeskStore.shared.fixedTogether(with: key).map(\.key)
        return g.isEmpty ? [key] : g
    }

    /// The timeline, plus a line naming the other tickets when one PR fixes several.
    @ViewBuilder private func sharedTimeline(_ p: HatchPipeline, together: [DeskReleaseTicket], lead: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if together.count > 1 {
                HStack(spacing: 6) {
                    Image(systemName: "link").foregroundStyle(Theme.ink3)
                    Text(fixedTogetherText(together, lead: lead))
                        .font(.dsSmall).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            PipelineTimeline(pipeline: p)
        }
    }

    private func fixedTogetherText(_ together: [DeskReleaseTicket], lead: String?) -> String {
        let others: [String] = together.filter { $0.key != key }.map { "\(ticketTitle($0.key)) (\($0.key))" }
        let prs: [String] = Set(together.flatMap { $0.prs ?? [] }.compactMap { p -> String? in p.num.map { "\(p.repo ?? "")#\($0)" } }).sorted()
        var text = "Fixed together with " + others.joined(separator: ", ")
        if !prs.isEmpty { text += " in " + prs.joined(separator: ", ") }
        if let lead, lead != key { text += ". Pipeline from \(lead)" }
        return text + "."
    }

    /// Free: re-evaluates the hatch/flock-review check on one PR without spending a review.
    private func refreshCheck(repository: String, number: Int) {
        hatch.startJob(title: "Flock check \(repoShort(repository))#\(number)",
                       args: ["flock", "recheck", "--pr", "\(repository)#\(number)"]) { _ in
            Task { await hatch.refreshTicket(key) }
        }
    }

    private var findings: [FlockReview.Finding] {
        (flock?.pull_requests ?? []).flatMap { $0.findings ?? [] }
            .sorted { rank($0.severity) < rank($1.severity) }
    }
    private func rank(_ s: String?) -> Int { ["high": 0, "medium": 1, "low": 2][s?.lowercased() ?? ""] ?? 3 }

    private func gateRow<A: View>(_ name: String, value: (String, ProbeResult.Kind), @ViewBuilder action: () -> A) -> some View {
        HStack(spacing: 10) {
            StatusGlyph(kind: value.1, size: 7)
            Text(name).font(.system(size: 12, weight: .medium)).frame(width: 70, alignment: .leading)
            Text(value.0).font(.system(size: 12)).foregroundStyle(Theme.ink2).lineLimit(1)
            Spacer()
            action()
        }
        .padding(.horizontal, 12).frame(height: 36)
    }

    private func flockSummary(_ branches: [TicketStatus.Branch]) -> (String, ProbeResult.Kind) {
        let flocks = branches.flatMap { ($0.pull_requests ?? []).filter { $0.state == "open" }.compactMap(\.flock) }
        guard !flocks.isEmpty else { return ("No open PR", .unknown) }
        let o = flocks.compactMap(\.open_findings)
        let h = o.reduce(0) { $0 + ($1.high ?? 0) }, m = o.reduce(0) { $0 + ($1.medium ?? 0) }, l = o.reduce(0) { $0 + ($1.low ?? 0) }
        let states = Set(flocks.compactMap(\.state)).sorted().joined(separator: ", ")
        let text = "\(states) · \(h) high · \(m) medium · \(l) low open"
        return (text, h + m > 0 ? .partial : (flocks.allSatisfy { $0.state == "clean" } ? .running : .unknown))
    }

    private func docsSummary(_ branches: [TicketStatus.Branch]) -> (String, ProbeResult.Kind) {
        let docs = branches.compactMap(\.docs)
        guard !docs.isEmpty else { return ("—", .unknown) }
        if docs.contains(where: { $0.status == "failed" }) { return (docs.compactMap(\.detail).first ?? "failed", .partial) }
        return (docs.compactMap(\.detail).first ?? docs.compactMap(\.status).first ?? "", docs.allSatisfy { $0.status == "passed" } ? .running : .unknown)
    }

    private var hawkSummary: (String, ProbeResult.Kind) {
        if let hawkError { return (hawkError.sentence, .error) }
        guard let hawk else { return ("Not checked", .unknown) }
        let detail = (hawk.checks ?? []).compactMap(\.detail).first ?? ""
        return ((hawk.passed == true ? "passed" : "not passed") + (detail.isEmpty ? "" : " · \(detail)"), hawk.passed == true ? .running : .partial)
    }

    private func loadFlock() {
        flockLoading = true
        Task {
            let (r, e) = await hatch.decode(FlockReview.self, ["flock", "review", key])
            flock = r; flockError = r == nil ? e : nil; flockLoading = false
        }
    }

    private func loadHawk() {
        Task {
            let (r, e) = await hatch.decode(HawkCheck.self, ["hawk", "check", key])
            hawk = r; hawkError = r == nil ? e : nil
        }
    }

    private func loadThreads(repository: String, number: Int) {
        Task {
            let (r, _) = await hatch.decode(PRComments.self, ["pr", "comments", "\(repository)#\(number)"])
            if let r { threads[number] = r }
        }
    }
}

private struct RepoBranchRow: View {
    let branch: TicketStatus.Branch

    var body: some View {
        let pr = branch.pull_requests?.first
        HStack(spacing: 12) {
            Text(repoShort(branch.repository)).copyable(branch.repository).font(.system(size: 12, weight: .medium)).frame(width: 130, alignment: .leading)
            Text(branch.branch ?? "").copyable(branch.branch).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading).help(branch.branch ?? "")
            Text(pr?.base ?? branch.base_ref ?? "—").copyable(pr?.base ?? branch.base_ref).font(.system(size: 12)).foregroundStyle(Theme.ink2).lineLimit(1)
                .truncationMode(.middle).frame(width: 190, alignment: .leading).help(pr?.base ?? "")
            Group {
                if let pr {
                    Button { openURL(pr.url) } label: {
                        HStack(spacing: 4) {
                            Text(verbatim: "#" + String(pr.number ?? 0)).foregroundStyle(Tag.blue.ink)
                            Pill(text: pr.merged_at != nil ? "Merged" : (pr.draft == true ? "Draft" : (pr.state ?? "").capitalized),
                                 tag: pr.merged_at != nil ? .green : (pr.draft == true ? .grey : .blue))
                        }
                    }
                    .buttonStyle(.plain).help(pr.title ?? "")
                } else {
                    Text(branch.remote_exists == true ? "No PR" : "Not pushed").foregroundStyle(Theme.ink3)
                }
            }
            .font(.system(size: 12)).frame(width: 110, alignment: .leading)
            Group {
                if let f = pr?.flock {
                    Button { openURL(f.url) } label: {
                        HStack(spacing: 4) {
                            StatusGlyph(kind: flockKind(f.state), size: 7)
                            Text((f.state ?? "").replacingOccurrences(of: "_", with: " "))
                        }
                    }
                    .buttonStyle(.plain)
                } else { Text("—").foregroundStyle(Theme.ink3) }
            }
            .font(.system(size: 12)).frame(width: 110, alignment: .leading)
            Text(branch.docs?.status ?? "—").font(.system(size: 12))
                .foregroundStyle(branch.docs?.status == "failed" ? Tag.orange.ink : Theme.ink2)
                .frame(width: 60, alignment: .leading).help(branch.docs?.detail ?? "")
        }
        .padding(.horizontal, 12).frame(height: 38)
    }
}

func flockKind(_ s: String?) -> ProbeResult.Kind {
    switch s {
    case "clean": .running
    case "changes_requested", "stale": .partial
    case "failed": .error
    case "reviewing", "reverifying": .unknown
    default: .stopped
    }
}

/// A Flock command that spends (or may spend) a review: always confirmed first.
struct FlockAsk {
    var key: String
    var repo: String?
    var recheck: Bool
    /// A release PR review: `key` is the squad line (it names the promotion PR), one job per repo,
    /// and these plate entries get `releaseFlockAt` when it starts.
    var releaseRepos: [String] = []
    var releaseKeys: [String] = []

    static func release(line: String, repos: [String], keys: [String]) -> FlockAsk {
        FlockAsk(key: line, repo: nil, recheck: false, releaseRepos: repos, releaseKeys: keys)
    }
    /// Flock review of the release PR(s): `hatch flock start <line> --repo <owner/repo>` per repo.
    @MainActor
    static func release(for keys: [String], hatch: HatchStore) -> FlockAsk? {
        let ctx = ReleaseContext(keys: keys, hatch: hatch)
        guard let line = ctx.line else { return nil }
        var repos: [String] = []
        for r in ctx.releasePRs.compactMap(\.ownerRepo) where !repos.contains(r) { repos.append(r) }
        return repos.isEmpty ? nil : .release(line: line, repos: repos, keys: keys)
    }

    /// Runs the confirmed command(s) as jobs; a release review that starts is noted on the plate.
    @MainActor
    func run(_ hatch: HatchStore, done: @escaping () -> Void) {
        for job in jobs {
            hatch.startJob(title: job.title, args: job.args) { out in
                if out.code == 0 { for k in releaseKeys { PlateStore.shared.update(k) { $0.releaseFlockAt = Date() } } }
                done()
            }
        }
    }

    /// The commands to run: one for a ticket, one per repository for a release PR.
    var jobs: [(title: String, args: [String])] {
        releaseRepos.isEmpty ? [(jobTitle, args)]
            : releaseRepos.map { ("Release Flock \(key) · \(repoShort($0))", ["flock", "start", key, "--repo", $0]) }
    }

    static func start(_ key: String, repo: String?) -> FlockAsk { FlockAsk(key: key, repo: repo, recheck: false) }
    static func recheck(_ key: String, repo: String?) -> FlockAsk { FlockAsk(key: key, repo: repo, recheck: true) }

    private var scope: String { repo.map { repoShort($0) } ?? "every open PR of \(key)" }
    var title: String {
        !releaseRepos.isEmpty ? "Start a Flock review of the release PR?"
            : recheck ? "Re-verify \(scope) with Flock?" : "Start a Flock review of \(scope)?"
    }
    var confirm: String { recheck ? "Re-verify" : "Start Review" }
    var jobTitle: String { (recheck ? "Flock re-verify " : "Flock review ") + (repo.map { "\(key) · \(repoShort($0))" } ?? key) }
    var args: [String] { ["flock", recheck ? "recheck" : "start", key] + (repo.map { ["--repo", $0] } ?? []) }
    var message: String {
        !releaseRepos.isEmpty
            ? "This spends a Flock review of the \(key) → release PR in \(releaseRepos.map(repoShort).joined(separator: ", "))."
            : recheck
            ? "Flock re-checks its findings against the latest commits. This spends a Flock review when there are new commits since the last one."
            : "This spends a Flock review. Pull requests Flock already reviewed are left alone; re-verify those instead."
    }
}

/// One open PR's Flock state, with the actions that make sense for it.
private struct FlockPRRow: View {
    let ticketKey: String
    let repository: String
    let pr: PullRequest
    let ask: (FlockAsk) -> Void
    let refreshCheck: () -> Void

    var body: some View {
        let f = pr.flock
        let state = f?.state ?? "not_reviewed"
        let busy = ["reviewing", "reverifying"].contains(state)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: "\(repoShort(repository)) #\(pr.number ?? 0)").font(.system(size: 12, weight: .medium))
                    Pill(text: state.replacingOccurrences(of: "_", with: " ").capitalized, tag: flockKind(state).tag)
                    if let o = f?.open_findings, (o.high ?? 0) + (o.medium ?? 0) + (o.low ?? 0) > 0 {
                        Text(verbatim: "\(o.high ?? 0) H · \(o.medium ?? 0) M · \(o.low ?? 0) L open")
                            .font(.system(size: 11)).foregroundStyle((o.high ?? 0) > 0 ? Tag.red.ink : Theme.ink2)
                    }
                }
                Text(detail).font(.system(size: 11))
                    .foregroundStyle(pr.flockBehindHead ? Tag.orange.ink : Theme.ink2).lineLimit(1)
            }
            Spacer()
            if let url = f?.url {
                Button { openURL(url) } label: { Label("Open Flock", systemImage: "arrow.up.right.square") }
                    .buttonStyle(.dsSecondary).help(url).contextMenu { Button("Copy Flock Link") { copy(url) } }
            }
            if busy { ProgressView().controlSize(.small) }
            if state == "not_reviewed" || f == nil {
                Button("Start Review…") { ask(.start(ticketKey, repo: repository)) }.controlSize(.small)
            } else if !busy {
                Button("Re-verify…") { ask(.recheck(ticketKey, repo: repository)) }.controlSize(.small)
                        .buttonStyle(.borderedProminent).tint(pr.flockBehindHead || state == "stale" ? .accentColor : .gray)
                    .help(pr.flockBehindHead ? "New commits since Flock's review" : "Re-check findings against the latest commit")
            }
            Menu {
                Button("Refresh Check (free)", action: refreshCheck)
                    .help("Re-evaluates the hatch/flock-review check without spending a review")
                if let url = f?.url { Button("Open in Flock") { openURL(url) } }
                if let url = pr.url { Button("Open Pull Request") { openURL(url) } }
            } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private var detail: String {
        guard let f = pr.flock, f.reviewed_sha != nil || f.completed_at != nil else {
            return "Flock hasn't reviewed this pull request."
        }
        var parts: [String] = []
        if pr.flockBehindHead {
            parts.append("New commits since review: reviewed \(shortSHA(f.reviewed_sha)), head \(shortSHA(pr.head_sha)). Re-verify after pushing fixes.")
        } else {
            parts.append("Reviewed \(shortSHA(f.reviewed_sha))" + (pr.head_sha != nil ? " (head)" : ""))
        }
        if let when = isoRelative(f.completed_at) { parts.append(when) }
        if let v = f.verification_state, v != "current" { parts.append("verification \(v)") }
        return parts.joined(separator: " · ")
    }
}

private struct FindingRow: View {
    let finding: FlockReview.Finding
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Pill(text: (finding.severity ?? "").capitalized,
                     tag: finding.severity == "high" ? .red : (finding.severity == "medium" ? .orange : .grey))
                Text("\(finding.file ?? "")\(finding.line.map { ":\($0)" } ?? "")").copyable(finding.file).font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.ink2).lineLimit(1).truncationMode(.head)
                Text(finding.title ?? "").font(.system(size: 12)).lineLimit(1)
                Spacer()
                Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 10)).foregroundStyle(Theme.ink3)
            }
            if open {
                if let d = finding.description { Text(d).font(.system(size: 12)).foregroundStyle(Theme.ink2).textSelection(.enabled) }
                if let fix = finding.suggested_fix { Text("Fix: " + fix).font(.system(size: 12)).textSelection(.enabled) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .contentShape(Rectangle())
        .textSelection(.disabled)   // selectable text would swallow the row's click
        .onTapGesture { open.toggle() }
    }
}

private struct ThreadsBlock: View {
    let repository: String
    let pr: PullRequest
    let comments: PRComments?
    let load: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: "\(repoShort(repository)) #" + String(pr.number ?? 0)).font(.system(size: 12, weight: .medium))
                if let c = comments {
                    let open = (c.threads ?? []).filter { $0.resolved != true }.count
                    Text("\(open) open · \((c.threads ?? []).count - open) resolved").font(.system(size: 11)).foregroundStyle(Theme.ink2)
                }
                Spacer()
                Button(comments == nil ? "Load Threads" : "Reload", action: load).controlSize(.small)
                Button("Open on GitHub") { openURL(pr.url) }.controlSize(.small)
            }
            ForEach((comments?.threads ?? []).filter { $0.resolved != true }) { t in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(t.comments?.first?.author ?? "") · \(t.path ?? "")\(t.line.map { ":\($0)" } ?? "")")
                        .font(.system(size: 11)).foregroundStyle(Theme.ink2)
                    Text(t.comments?.first?.body ?? "").font(.system(size: 12)).lineLimit(4).textSelection(.enabled)
                    if (t.comments?.count ?? 0) > 1 {
                        Text("\(t.comments!.count - 1) repl\(t.comments!.count == 2 ? "y" : "ies")").font(.system(size: 11)).foregroundStyle(Theme.ink3)
                    }
                }
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.fill.opacity(0.5), in: .rect(cornerRadius: 4))
            }
            if let c = comments, (c.threads ?? []).allSatisfy({ $0.resolved == true }) {
                Text("No open threads.").font(.system(size: 12)).foregroundStyle(Theme.ink2)
            }
        }
        .padding(12)
    }
}

struct DeploymentRow: View {
    let deployment: Deployment

    var body: some View {
        HStack(spacing: 10) {
            StatusGlyph(kind: deployKind(deployment.outcome), size: 7)
            Text(deployment.target_name ?? "").font(.system(size: 12, weight: .medium))
            Text("\(deployment.branch ?? "") @ \(shortSHA(deployment.head_sha))").copyable(deployment.branch).font(.system(size: 12)).foregroundStyle(Theme.ink2)
            Text(deployment.outcome ?? "").font(.system(size: 12))
            if let stage = deployment.failure_stage { Text("at \(stage)").font(.system(size: 12)).foregroundStyle(Tag.red.ink) }
            Spacer()
            if let app = deployment.target_urls?["app"] { Button("Open App") { openURL(app) }.controlSize(.small) }
            if let b = deployment.build_url { Button("Jenkins") { openURL(b) }.controlSize(.small) }
        }
        .padding(.horizontal, 12).frame(height: 36)
    }
}

func deployKind(_ outcome: String?) -> ProbeResult.Kind {
    switch outcome {
    case "succeeded": .running
    case "failed", "aborted", "not_built": .error
    case "unstable": .partial
    default: .unknown
    }
}

func openInVSCode(_ path: String) {
    let url = URL(fileURLWithPath: path)
    if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") {
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    } else {
        NSWorkspace.shared.open(url)
    }
}

// MARK: - Squad lines

struct HatchSquadView: View {
    @EnvironmentObject private var hatch: HatchStore
    @State private var selected: String?
    @State private var newLine = ""
    @State private var addingLine = false
    @State private var sheet: SquadSheet?

    enum SquadSheet: Identifiable { case merge, sync, deploy, release, message
        var id: Int { hashValue }
    }

    var body: some View {
        let line = selected ?? hatch.squadLines.first
        HatchPage(title: line.map { "Squad lines › \($0)" } ?? "Squad lines", error: line.flatMap { hatch.squadErrors[$0] }) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(hatch.squadLines, id: \.self) { l in
                        Button { selected = l } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(l.replacingOccurrences(of: "sse-squad-", with: "").split(separator: "/").first.map(String.init) ?? "")
                                    .font(.system(size: 11)).foregroundStyle(Theme.ink2)
                                Text(l.split(separator: "/").dropFirst().joined(separator: "/")).font(.system(size: 12, weight: .medium))
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(l == line ? Theme.fill : .clear, in: .rect(cornerRadius: 5))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Copy Branch “\(l)”") { copy(l) } }
                        .contextMenu { Button("Stop Tracking") { hatch.removeSquadLine(l) } }
                    }
                    Button { addingLine = true } label: { Label("Add Line", systemImage: "plus").font(.system(size: 12)) }
                        .buttonStyle(.borderless).padding(.top, 6)
                        .popover(isPresented: $addingLine) {
                            TextField("sse-squad-<squad>/<name>", text: $newLine).frame(width: 260).padding(12)
                                .onSubmit { hatch.addSquadLine(newLine); selected = newLine; newLine = ""; addingLine = false }
                        }
                    Text("Lines come from your tickets' PRs; add others by name.")
                        .font(.system(size: 10)).foregroundStyle(Theme.ink3)
                }
                .frame(width: 200)

                if let line {
                    SquadDetail(line: line)
                } else {
                    Text("No squad lines yet. Your tickets' PRs into sse-squad-* branches show up here.")
                        .font(.system(size: 12)).foregroundStyle(Theme.ink2)
                }
            }
        } tools: {
            Button { if let line { Task { await hatch.loadSquad(line, force: true) } } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            Button { sheet = .sync } label: { Label("Sync Master…", systemImage: "arrow.triangle.2.circlepath") }
                .disabled(line == nil).help("Sync master into this line…")
            Button { sheet = .deploy } label: { Label("Deploy…", systemImage: "paperplane") }
                .disabled(line == nil).help("Deploy this line to staging…")
            Button { sheet = .release } label: { Label("Release-merge…", systemImage: "shippingbox") }
                .disabled(line == nil).help("Release-merge this line…")
            Button { sheet = .merge } label: { Label("Merge Tickets…", systemImage: "arrow.triangle.merge") }
                .disabled(line == nil)
            Button { sheet = .message } label: { Label("Copy Release Message…", systemImage: "doc.on.doc") }
                .disabled(line == nil).help("Copy the release-merge message for the group")
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .merge: SquadMergeSheet(line: line, preset: [])
            case .sync: SyncSheet(line: line ?? "")
            case .deploy: DeploySheet(line: line, target: nil)
            case .release: ReleaseSheet(line: line ?? "")
            case .message:
                let tickets = lineTickets(line)
                ReleaseMessageSheet(line: line ?? "", tickets: tickets, jiraRoot: jiraRoot(tickets))
            }
        }
        .task(id: line) { if let line { await hatch.loadSquad(line) } }
    }

    /// Jira site root from the first ticket hatch has a browse URL for.
    private func jiraRoot(_ tickets: [String]) -> String? {
        let url = (tickets + hatch.tickets.map(\.key)).lazy.compactMap { hatch.ticket($0)?.status?.ticket?.url }.first
        guard let url, let r = url.range(of: "/browse/") else { return nil }
        return String(url[..<r.lowerBound])
    }

    /// Tickets merged into the line, across its repositories.
    private func lineTickets(_ line: String?) -> [String] {
        guard let line, let s = hatch.squadStatus[line] else { return [] }
        return Array(Set((s.squad_branch?.tickets ?? []) + (s.repositories ?? []).flatMap { $0.tickets ?? [] })).sorted()
    }
}

private struct SquadDetail: View {
    @EnvironmentObject private var hatch: HatchStore
    let line: String

    var body: some View {
        let s = hatch.squadStatus[line]
        let repos = s?.repositories ?? []
        let tickets = Array(Set((s?.squad_branch?.tickets ?? []) + repos.flatMap { $0.tickets ?? [] })).sorted()
        VStack(alignment: .leading, spacing: 0) {
            HatchSection(title: "Tickets on the line", trailing: "\(tickets.count)") {
                if tickets.isEmpty {
                    Text(s == nil ? "Loading…" : "None merged yet.").font(.system(size: 12)).foregroundStyle(Theme.ink2)
                } else {
                    HatchTable {
                        ForEach(Array(tickets.enumerated()), id: \.offset) { i, t in
                            if i > 0 { Divider() }
                            HStack {
                                TicketLabel(key: t, font: .system(size: 12, weight: .medium))
                                Spacer()
                            }
                            .padding(.horizontal, 12).frame(height: 32)
                        }
                    }
                }
            }
            HatchSection(title: "Repositories") {
                HatchTable {
                    HatchHeaderRow(columns: [("Repo", 140), ("Base", 140), ("Line @", 70), ("Remote", 70), ("Drift", nil)])
                    ForEach(repos) { r in
                        Divider()
                        HStack(spacing: 12) {
                            Text(repoShort(r.repository)).font(.system(size: 12, weight: .medium)).frame(width: 140, alignment: .leading)
                            Text(r.base_ref ?? "—").font(.system(size: 12)).foregroundStyle(Theme.ink2).lineLimit(1).frame(width: 140, alignment: .leading)
                            Text(shortSHA(r.current_sha)).copyable(r.current_sha).font(.system(size: 12, design: .monospaced)).frame(width: 70, alignment: .leading)
                            Text(shortSHA(r.remote_sha)).copyable(r.remote_sha).font(.system(size: 12, design: .monospaced)).frame(width: 70, alignment: .leading)
                            HStack(spacing: 4) {
                                StatusGlyph(kind: r.drifted == true ? .partial : .running, size: 7)
                                Text(r.drifted == true ? "Drifted from hatch's record" : "In sync")
                            }
                            .font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 12).frame(height: 34)
                    }
                }
            }
            let merges = repos.flatMap { r in (r.merges ?? []).map { (repoShort(r.repository), $0) } }
            if !merges.isEmpty {
                HatchSection(title: "Merge history") {
                    HatchTable {
                        ForEach(Array(merges.enumerated()), id: \.offset) { i, m in
                            if i > 0 { Divider() }
                            HStack {
                                if let t = m.1.ticket { TicketLabel(key: t, font: .system(size: 12, weight: .medium)) } else { Text("master synced").font(.system(size: 12, weight: .medium)) }
                                Text(m.0).font(.system(size: 12)).foregroundStyle(Theme.ink2)
                                Text(shortSHA(m.1.sha)).copyable(m.1.sha).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink2)
                                Spacer()
                                Text([m.1.requested_by, isoRelative(m.1.merged_at ?? m.1.created_at)].compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 11)).foregroundStyle(Theme.ink3)
                            }
                            .padding(.horizontal, 12).frame(height: 30)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Staging

struct HatchStagingView: View {
    @EnvironmentObject private var hatch: HatchStore
    @State private var deploy: TargetList.Target?
    @State private var deployAny = false
    @State private var instance: TargetList.Target?

    var body: some View {
        let groups = Dictionary(grouping: hatch.targets) { $0.group ?? "Other" }
        HatchPage(title: "Staging", error: hatch.targetsError) {
            if hatch.targets.isEmpty {
                Text(hatch.targetsError == nil ? "Loading targets…" : "").font(.system(size: 12)).foregroundStyle(Theme.ink2)
            }
            ForEach(groups.keys.sorted(by: >), id: \.self) { g in
                HatchSection(title: g.replacingOccurrences(of: "Deployments", with: ""), trailing: "\(groups[g]!.count)") {
                    HatchTable {
                        HatchHeaderRow(columns: [("Target", 260), ("App", nil), ("", 210)])
                        ForEach(groups[g]!.sorted { $0.title < $1.title }) { t in
                            Divider()
                            TargetRow(target: t, deploy: { deploy = t }, turnOn: { instance = t })
                        }
                    }
                }
            }
            Text("Hatch doesn't report what's on a target or whether it's on; deploys you run here show their progress in the log below.")
                .font(.system(size: 11)).foregroundStyle(Theme.ink3)
        } tools: {
            Button { Task { await hatch.loadTargets(force: true) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            Button { deployAny = true } label: { Label("Deploy…", systemImage: "paperplane") }
        }
        .sheet(item: $deploy) { t in DeploySheet(line: nil, target: t.id) }
        .sheet(isPresented: $deployAny) { DeploySheet(line: nil, target: nil) }
        .sheet(item: $instance) { t in InstanceOnSheet(target: t) }
        .task { await hatch.loadTargets() }
    }
}

private struct TargetRow: View {
    @EnvironmentObject private var hatch: HatchStore
    let target: TargetList.Target
    let deploy: () -> Void
    let turnOn: () -> Void
    @State private var hovering = false

    var body: some View {
        let running = hatch.jobs.first { $0.state.isRunning && $0.lines.first?.text.contains("--target \(target.id)") == true }
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(target.title).font(.system(size: 12, weight: .medium))
                Text(target.id).font(.system(size: 11)).foregroundStyle(Theme.ink3)
            }
            .frame(width: 260, alignment: .leading)
            Group {
                if let app = target.urls?["app"] {
                    Button(app.replacingOccurrences(of: "https://", with: "")) { openURL(app) }
                        .buttonStyle(.plain).foregroundStyle(Tag.blue.ink)
                } else { Text("—").foregroundStyle(Theme.ink3) }
            }
            .font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                if let running {
                    ProgressView().controlSize(.mini)
                    Button("Log") { hatch.logTab = running.id }.controlSize(.small)
                }
                Button("Turn On…", action: turnOn).controlSize(.small)
                Button("Deploy…", action: deploy).controlSize(.small)
            }
            .opacity(hovering || running != nil ? 1 : 0)
            .frame(width: 210, alignment: .trailing)
        }
        .padding(.horizontal, 12).frame(height: 40)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

// MARK: - Workspaces

/// One workspace as a table row, with sortable values.
struct WorkspaceRowModel: Identifiable {
    let ws: CleanReport.Workspace
    var id: String { ws.path }
    var path: String { (ws.path as NSString).abbreviatingWithTildeInPath }
    var repos: String { ws.repoNames.joined(separator: ", ") }
    var idle: Int { ws.idle_days ?? 0 }
    var safeSort: Int { ws.safe == true ? 0 : 1 }
    var status: String { ws.safe == true ? "Safe · all pushed" : (ws.blockers ?? [ws.reason ?? ""]).joined(separator: "; ") }
}

struct HatchWorkspacesView: View {
    @EnvironmentObject private var hatch: HatchStore
    @State private var selection: Set<String> = []
    @State private var confirm = false
    @State private var bulk: Bulk?
    /// Paths to remove with `--force` (deletes unsaved work), waiting on the confirm dialog.
    @State private var forcePaths: [String]?

    /// `hatch clean` without names: stale = idle 14+ days, all = every workspace. Both skip unsaved work.
    enum Bulk: String, Identifiable {
        case stale, all
        var id: String { rawValue }
        var args: [String] { self == .stale ? ["clean", "--yes"] : ["clean", "--all", "--yes"] }
        var title: String { self == .stale ? "Clean stale workspaces?" : "Clean all safe workspaces?" }
        var message: String {
            self == .stale
                ? "Removes every Hatch workspace idle for 14+ days that has nothing unsaved."
                : "Removes every Hatch workspace that has nothing unsaved, however recently used."
        }
    }

    static let sortKeys: [SortKey<WorkspaceRowModel>] = [
        SortKey("path", "Workspace", \WorkspaceRowModel.path), SortKey("repos", "Repos", \WorkspaceRowModel.repos),
        SortKey("idle", "Idle", \WorkspaceRowModel.idle), SortKey("status", "Status", \WorkspaceRowModel.safeSort),
    ]

    /// Selected workspaces hatch would actually delete (nothing unsaved).
    private var picked: [String] {
        (hatch.clean?.workspaces ?? []).filter { selection.contains($0.path) && $0.safe == true }.map(\.path)
    }

    /// Every selected workspace, safe or not (for Force Delete Selected).
    private var selectedPaths: [String] {
        (hatch.clean?.workspaces ?? []).map(\.path).filter { selection.contains($0) }
    }

    var body: some View {
        let rows = (hatch.clean?.workspaces ?? []).map(WorkspaceRowModel.init)
        let all = (hatch.clean?.workspaces ?? []).map(\.path)
        HatchListPage(title: "Workspaces", error: hatch.cleanError) {
            DataTable(noun: "workspace", rows: rows, total: rows.count,
                      search: { "\($0.path) \($0.repos) \($0.status) \($0.ws.ticket ?? "") \($0.ws.branch ?? "")" },
                      sortKeys: Self.sortKeys, defaultSort: "idle:d", sortStorage: "workspaces.sortKeys", selection: $selection,
                      primary: { openInVSCode($0) }, columns: columns) {
                Text("Select workspaces to delete. Hatch only deletes one when nothing would be lost.")
                    .font(.dsSmall).foregroundStyle(Theme.ink3)
            } menu: { paths in
                Button("Open in VS Code") { paths.forEach(openInVSCode) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) }) }
                Button("Copy Path") { copy(paths.sorted().joined(separator: "\n")) }
            } empty: {
                EmptyStateView(systemImage: "folder", title: hatch.clean == nil ? "Loading…" : "\((hatch.workRoot as NSString).abbreviatingWithTildeInPath) is empty",
                               message: "Workspaces appear when you start a ticket with a workspace.")
            }
        } tools: {
            Button { Task { await hatch.loadClean(force: true) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            Button { confirm = true } label: {
                Label(picked.isEmpty ? "Delete…" : "Delete \(picked.count) Workspace\(picked.count == 1 ? "" : "s")…", systemImage: "trash")
            }
            .disabled(picked.isEmpty)
            .help(selection.count > picked.count ? "Workspaces with unsaved work are skipped" : "Delete the selected workspaces")
            Menu {
                Button("Clean Stale (idle 14+ days)…") { bulk = .stale }
                Button("Clean All Safe…") { bulk = .all }
                    .disabled(!(hatch.clean?.workspaces ?? []).contains { $0.safe == true })
                Divider()
                // `--all` can't be combined with `--force`, so every path is named.
                Button("Force Delete \(selectedPaths.count) Selected…") { forcePaths = selectedPaths }
                    .disabled(selectedPaths.isEmpty)
                Button("Force Delete All…") { forcePaths = all }
                    .disabled(all.isEmpty)
            } label: { Label("Clean", systemImage: "trash") }
            .disabled(all.isEmpty)
            .help("Clean Stale and Clean All Safe keep unsaved work. Force Delete removes it too, after a confirmation.")
        }
        .alert(forceTitle, isPresented: Binding(get: { forcePaths != nil }, set: { if !$0 { forcePaths = nil } }), presenting: forcePaths) { paths in
            Button("Force Delete", role: .destructive) {
                selection = []
                hatch.startJob(title: "Force delete \(paths.count) workspace\(paths.count == 1 ? "" : "s")",
                               args: ["clean"] + paths + ["--force", "--yes"]) { _ in
                    Task { await hatch.loadClean(force: true) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { paths in
            Text(forceMessage(paths))
        }
        .alert(bulk?.title ?? "", isPresented: Binding(get: { bulk != nil }, set: { if !$0 { bulk = nil } }), presenting: bulk) { b in
            Button("Clean", role: .destructive) {
                hatch.startJob(title: b == .stale ? "Clean stale workspaces" : "Clean all safe workspaces", args: b.args) { _ in
                    Task { await hatch.loadClean(force: true) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { b in
            Text(b.message + " Ones with uncommitted changes, unpushed commits or stashes are kept.")
        }
        .alert("Delete \(picked.count) workspace\(picked.count == 1 ? "" : "s") from disk?", isPresented: $confirm) {
            Button("Delete", role: .destructive) {
                let paths = picked
                selection = []
                hatch.startJob(title: "Clean \(paths.count) workspace\(paths.count == 1 ? "" : "s")", args: ["clean"] + paths + ["--yes"]) { _ in
                    Task { await hatch.loadClean(force: true) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(picked.map { ($0 as NSString).lastPathComponent }.sorted().joined(separator: ", ")
                 + "\n\nHatch re-checks each one and refuses any with unsaved work.")
        }
        .task { await hatch.loadClean() }
    }

    private var forceTitle: String {
        let n = forcePaths?.count ?? 0
        return "Force delete \(n) workspace\(n == 1 ? "" : "s")?"
    }

    /// Counts, then names every workspace whose unsaved work would be lost.
    private func forceMessage(_ paths: [String]) -> String {
        let unsafe = (hatch.clean?.workspaces ?? []).filter { paths.contains($0.path) && $0.safe != true }
        var text = "\(paths.count) workspace\(paths.count == 1 ? "" : "s"), \(unsafe.count) with unsaved work."
        if !unsafe.isEmpty {
            text += "\n\nThese lose uncommitted changes, unpushed commits or stashes for good:\n"
                + unsafe.map { w in
                    let why = (w.blockers ?? []).first.map { " (\($0))" } ?? ""
                    return "• " + (w.path as NSString).lastPathComponent + why
                }.sorted().joined(separator: "\n")
        }
        return text + "\n\nThis can't be undone. Hatch never removes the workspace your shell is in."
    }

    @TableColumnBuilder<WorkspaceRowModel, KeyPathComparator<WorkspaceRowModel>>
    private func columns(_ h: SortHeader<WorkspaceRowModel>) -> some TableColumnContent<WorkspaceRowModel, KeyPathComparator<WorkspaceRowModel>> {
        TableColumn(h("Workspace", \WorkspaceRowModel.path), value: \WorkspaceRowModel.path) { r in Text(r.path).font(.dsBody.weight(.medium)).lineLimit(1) }.width(min: 180, ideal: 300)
        TableColumn(h("Repos", \WorkspaceRowModel.repos), value: \WorkspaceRowModel.repos) { r in Text(r.repos).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1) }.width(min: 100, ideal: 200)
        TableColumn(h("Idle", \WorkspaceRowModel.idle), value: \WorkspaceRowModel.idle) { r in Text(verbatim: "\(r.idle) d").font(.dsSmall) }.width(min: 40, ideal: 56)
        TableColumn(h("Status", \WorkspaceRowModel.safeSort), value: \WorkspaceRowModel.safeSort) { r in
            HStack(spacing: 5) {
                StatusGlyph(kind: r.ws.safe == true ? .running : .partial, size: 7)
                Text(r.status).lineLimit(1).help((r.ws.blockers ?? []).joined(separator: "\n"))
            }
            .font(.dsSmall)
        }
        .width(min: 160, ideal: 420)
    }
}

// MARK: - Account

struct HatchAccountView: View {
    @EnvironmentObject private var hatch: HatchStore

    var body: some View {
        HatchPage(title: "Account") {
            if hatch.updateAvailable, let l = hatch.latestVersion {
                HStack {
                    StatusGlyph(kind: .partial, size: 8)
                    Text("hatch \(l) is available · you have \(hatch.version ?? "?")").font(.system(size: 12))
                    Spacer()
                    Button("Update in Terminal") { HatchStore.runInTerminal("npm install --global --prefer-online @surveysparrow/hatch@latest") }
                        .controlSize(.small)
                }
                .padding(10).background(Tag.orange.fill, in: .rect(cornerRadius: 6)).padding(.bottom, 16)
            }
            HatchSection(title: "Credentials") {
                HatchTable {
                    ForEach(Array(hatch.credentials.enumerated()), id: \.offset) { i, c in
                        if i > 0 { Divider() }
                        HStack(spacing: 10) {
                            if c.loading { ProgressView().controlSize(.mini).frame(width: 9) }
                            else { StatusGlyph(kind: c.error == nil ? .running : .partial, size: 7) }
                            Text(c.title).font(.system(size: 12, weight: .medium)).frame(width: 90, alignment: .leading)
                            Text(c.identity ?? c.error?.sentence ?? "").font(.system(size: 12))
                                .foregroundStyle(c.error == nil ? Theme.ink : Tag.orange.ink).lineLimit(1)
                            Spacer()
                            let cmd = c.error?.code == "argocd_cli_missing" ? "brew install argocd" : c.loginCommand
                            Button(c.error?.code == "argocd_cli_missing" ? "Install…" : (c.error == nil ? "Sign In Again…" : "Sign In…")) {
                                HatchStore.runInTerminal(cmd)
                            }
                            .controlSize(.small)
                            .help("Opens Terminal: \(cmd)")
                        }
                        .padding(.horizontal, 12).frame(height: 38)
                    }
                }
                Text("Sign-in is interactive, so it runs in Terminal. Refresh here when it's done.")
                    .font(.system(size: 11)).foregroundStyle(Theme.ink3)
            }
            HatchSection(title: "CLI") {
                HStack {
                    Text("hatch \(hatch.version ?? "—")").font(.system(size: 12, weight: .medium))
                    Text("~/work → \((hatch.workRoot as NSString).abbreviatingWithTildeInPath)").font(.system(size: 12)).foregroundStyle(Theme.ink2)
                }
            }
        } tools: {
            Button { Task { await hatch.loadAccount(force: true) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
        }
        .task { await hatch.loadAccount() }
    }
}

/// "2026-12-02T14:18:35Z" → "6 days ago".
func isoRelative(_ iso: String?) -> String? {
    guard let iso else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return iso }
    return RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
}
