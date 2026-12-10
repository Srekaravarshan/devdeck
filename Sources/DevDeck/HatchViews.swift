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
                HatchTicketView(key: key)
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

// MARK: - Sidebar

struct HatchSidebarSection: View {
    @EnvironmentObject private var hatch: HatchStore

    var body: some View {
        Section("Hatch") {
            // No nested ticket rows: rows appearing above a selected item make the List move its selection.
            HatchSidebarRow(title: "My work", icon: "tray.full") {
                let blocked = hatch.tickets.filter { HatchPipeline($0).blocker != nil }.count
                if hatch.tickets.contains(where: { $0.loading }) { ProgressView().controlSize(.mini) }
                else if blocked > 0 {
                    HStack(spacing: 3) { StatusGlyph(kind: .partial, size: 7); Text("\(blocked)") }
                        .font(.system(size: 11)).foregroundStyle(Theme.ink2).help("\(blocked) ticket(s) blocked")
                } else if !hatch.tickets.isEmpty {
                    Text("\(hatch.tickets.count)").font(.system(size: 11)).foregroundStyle(Theme.ink2)
                }
            }
            .tag(HatchNav.home)
            HatchSidebarRow(title: "Squad lines", icon: "arrow.triangle.merge") { EmptyView() }.tag(HatchNav.squad)
            HatchSidebarRow(title: "Staging", icon: "server.rack") {
                if hatch.jobs.contains(where: { $0.state.isRunning && ["deploy", "instance-on"].contains($0.commandID) }) {
                    ProgressView().controlSize(.mini)
                }
            }
            .tag(HatchNav.staging)
            HatchSidebarRow(title: "Workspaces", icon: "folder") {
                if let n = hatch.clean?.workspaces?.count, n > 0 { Text("\(n)").font(.system(size: 11)).foregroundStyle(Theme.ink2) }
            }
            .tag(HatchNav.workspaces)
            HatchSidebarRow(title: "Account", icon: "person.crop.circle") {
                // ArgoCD is optional (deploy only warns without it), so it doesn't count here.
                if hatch.updateAvailable || hatch.credentials.contains(where: { $0.error != nil && $0.id != "argocd" }) {
                    StatusGlyph(kind: .partial, size: 7).help("A credential needs login, or hatch needs an update")
                }
            }
            .tag(HatchNav.account)
        }
    }
}

/// Running Hatch jobs; placed last in the sidebar so it appearing doesn't shift other rows.
struct HatchRunningSection: View {
    @EnvironmentObject private var hatch: HatchStore

    var body: some View {
        let running = hatch.jobs.filter { $0.state.isRunning }
        if !running.isEmpty {
            Section("Running") {
                ForEach(running) { job in HatchJobSidebarRow(job: job) }
            }
        }
    }
}

private struct HatchSidebarRow<Trailing: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon).frame(width: 18).foregroundStyle(Theme.ink2)
            Text(title).lineLimit(1)
            Spacer(minLength: 4)
            trailing
        }
    }
}

private struct HatchJobSidebarRow: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @ObservedObject var job: CommandRun

    var body: some View {
        Button {
            hatch.logTab = job.id
            if store.selectedActionID?.hasPrefix(HatchNav.prefix) != true { store.selectedActionID = HatchNav.home }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    ProgressView().controlSize(.mini)
                    Text(job.title).lineLimit(1)
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(elapsed(job.startedAt, ctx.date)).monospacedDigit().foregroundStyle(Theme.ink2)
                    }
                }
                if let last = job.lines.last(where: { !$0.text.hasPrefix("▸") })?.text {
                    Text(last).lineLimit(1).font(.system(size: 11)).foregroundStyle(Theme.ink2)
                }
            }
            .font(.system(size: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show its log")
    }
}

// MARK: - Pipeline

/// Where a ticket stands: Branch → PR → Review → Squad → Staging → Release, from `hatch status`.
struct HatchPipeline {
    enum Step: Int, CaseIterable { case branch, pr, review, squad, staging, release
        var title: String { ["Branch", "PR", "Review", "Squad", "Staging", "Release"][rawValue] }
    }
    enum StepState { case done, current, blocked, failed, running, todo }
    struct Blocker { var kind: ProbeResult.Kind; var text: String }

    var states: [StepState] = Array(repeating: .todo, count: 6)
    var blocker: Blocker?
    var next: String?

    init(_ entry: HatchStore.TicketEntry) {
        guard let s = entry.status else {
            if let e = entry.error { blocker = Blocker(kind: .error, text: e.sentence) }
            return
        }
        let branches = s.branches ?? []
        let prs = branches.flatMap { $0.pull_requests ?? [] }
        let open = prs.filter { $0.state == "open" }
        let merged = prs.filter { $0.merged_at != nil || $0.state == "merged" }
        var reached = 0

        if branches.contains(where: { $0.remote_exists == true }) { states[0] = .done; reached = 1 }
        if !prs.isEmpty { states[1] = open.contains { $0.draft == true } && merged.isEmpty ? .current : .done; reached = 2 }

        let flocks = open.compactMap(\.flock)
        let blocking = flocks.reduce(0) { $0 + ($1.blocking_findings ?? 0) }
        if !open.isEmpty || !merged.isEmpty {
            if blocking > 0 || flocks.contains(where: { $0.state == "changes_requested" }) {
                states[2] = .blocked
                blocker = Blocker(kind: .partial, text: "\(blocking) blocking Flock finding\(blocking == 1 ? "" : "s")")
                if open.contains(where: \.flockBehindHead) { next = "Re-verify Flock" }
            } else if flocks.contains(where: { ["reviewing", "reverifying"].contains($0.state ?? "") }) {
                states[2] = .running
            } else if open.contains(where: { $0.flockBehindHead || $0.flock?.state == "stale" }) {
                states[2] = .current
                next = "Re-verify Flock"
            } else if !merged.isEmpty || (!flocks.isEmpty && flocks.allSatisfy { $0.state == "clean" }) {
                states[2] = .done; reached = 3
            } else {
                states[2] = .current
                next = flocks.contains { $0.state == "not_reviewed" } ? "Start Flock review" : nil
            }
        }
        if branches.contains(where: { $0.docs?.status == "failed" }) && blocker == nil {
            blocker = Blocker(kind: .partial, text: "Docs gate failed")
        }

        let onSquad = !(s.squad_branches ?? []).isEmpty || merged.contains { $0.base?.hasPrefix("sse-squad-") == true }
        if onSquad { states[3] = .done; reached = 4 }

        let deploys = s.deployments ?? []
        if deploys.contains(where: { ["queued", "running", "prepared"].contains($0.outcome ?? "") }) { states[4] = .running }
        else if deploys.contains(where: { $0.outcome == "succeeded" }) { states[4] = .done; reached = 5 }
        else if let d = deploys.first, ["failed", "unstable", "aborted"].contains(d.outcome ?? "") {
            states[4] = .failed
            blocker = blocker ?? Blocker(kind: .error, text: "Deploy \(d.outcome!)" + (d.failure_stage.map { " at \($0)" } ?? ""))
        }

        if merged.contains(where: { $0.base?.hasPrefix("release/") == true || $0.base == "master" }) {
            states[5] = .done; reached = 6
        }
        if reached < 6, states[reached] == .todo { states[reached] = .current }
        if next == nil {
            next = switch reached {
            case 0: "Push the branch"
            case 1: "Push & open PR"
            case 3: "Merge into a squad line"
            case 4: "Deploy the squad line"
            case 5: "Release-merge"
            default: nil
            }
        }
    }
}

struct PipelineView: View {
    let pipeline: HatchPipeline

    var body: some View {
        HStack(spacing: 0) {
            ForEach(HatchPipeline.Step.allCases, id: \.self) { step in
                let state = pipeline.states[step.rawValue]
                HStack(spacing: 0) {
                    dot(state).help("\(step.title): \(label(state))")
                    if step != .release {
                        Rectangle().fill(state == .done ? Tag.green.ink.opacity(0.6) : Theme.ink3.opacity(0.5))
                            .frame(height: 1.5)
                    }
                }
                .frame(maxWidth: step == .release ? 12 : .infinity)
            }
        }
        .frame(height: 14)
    }

    @ViewBuilder private func dot(_ state: HatchPipeline.StepState) -> some View {
        switch state {
        case .done: Image(systemName: "circle.fill").font(.system(size: 9)).foregroundStyle(Tag.green.ink)
        case .current: Image(systemName: "circle.inset.filled").font(.system(size: 11)).foregroundStyle(Tag.blue.ink)
        case .blocked: Image(systemName: "triangle.fill").font(.system(size: 9)).foregroundStyle(Tag.orange.ink)
        case .failed: Image(systemName: "diamond.fill").font(.system(size: 9)).foregroundStyle(Tag.red.ink)
        case .running: ProgressView().controlSize(.mini).frame(width: 12, height: 12)
        case .todo: Image(systemName: "circle").font(.system(size: 9)).foregroundStyle(Theme.ink3)
        }
    }

    private func label(_ s: HatchPipeline.StepState) -> String {
        switch s { case .done: "done"; case .current: "current"; case .blocked: "blocked"
        case .failed: "failed"; case .running: "running"; case .todo: "not yet" }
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
            if let code = error.code { Text(code).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink3) }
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

struct HatchHomeView: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @State private var adding = false
    @State private var newKey = ""
    @State private var starting = false

    var body: some View {
        HatchPage(title: "My work") {
            if hatch.tickets.isEmpty {
                VStack(spacing: 8) {
                    Text("No tickets yet").font(.system(size: 13, weight: .semibold))
                    Text("Hatch finds tickets in ~/work and in the branches your checkouts are on.")
                        .font(.system(size: 12)).foregroundStyle(Theme.ink2)
                    Button("Start Ticket…") { starting = true }
                }
                .frame(maxWidth: .infinity).padding(.top, 80)
            } else {
                HatchTable {
                    HatchHeaderRow(columns: [("Ticket", 250), ("Jira", 120), ("Pipeline", 240), ("Next", nil)])
                    ForEach(hatch.tickets) { t in
                        Divider()
                        HatchTicketRow(entry: t)
                    }
                }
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

    private func add() { hatch.addTicket(newKey); newKey = ""; adding = false }
}

private struct HatchTicketRow: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    let entry: HatchStore.TicketEntry
    @State private var hovering = false

    var body: some View {
        let p = HatchPipeline(entry)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.key).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(entry.status?.ticket?.summary ?? (entry.loading ? "Loading…" : entry.error?.sentence ?? entry.branch ?? ""))
                    .font(.system(size: 11)).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            .frame(width: 250, alignment: .leading)
            Group {
                if let s = entry.status?.ticket?.status { Pill(text: s, tag: jiraTag(s)) } else { Text("—").foregroundStyle(Theme.ink3) }
            }
            .frame(width: 120, alignment: .leading)
            PipelineView(pipeline: p).frame(width: 240)
            HStack(spacing: 6) {
                if let b = p.blocker {
                    StatusGlyph(kind: b.kind, size: 7)
                    Text(b.text).foregroundStyle(b.kind.tag.ink)
                } else if let n = p.next {
                    Text(n).foregroundStyle(Theme.ink2)
                } else if entry.status == nil, !entry.loading, entry.error == nil {
                    Text("Not loaded").foregroundStyle(Theme.ink3)
                }
                if entry.loading { ProgressView().controlSize(.mini) }
            }
            .font(.system(size: 12)).lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).frame(height: 48)
        .background(hovering ? Theme.fill.opacity(0.5) : .clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .textSelection(.disabled)   // selectable text would swallow the row's click
        .onTapGesture { store.selectedActionID = HatchNav.ticket(entry.key) }
        .contextMenu {
            Button("Refresh") { Task { await hatch.refreshTicket(entry.key) } }
            if let url = entry.status?.ticket?.url { Button("Open in Jira") { openURL(url) } }
            if entry.sources.isEmpty { Button("Stop Tracking") { hatch.removeTicket(entry.key) } }
        }
    }
}

// MARK: - Ticket

struct HatchTicketView: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    let key: String
    @State private var flock: FlockReview?
    @State private var flockError: HatchError?
    @State private var flockLoading = false
    @State private var hawk: HawkCheck?
    @State private var hawkError: HatchError?
    @State private var threads: [Int: PRComments] = [:]
    @State private var prSheet = false
    @State private var mergeSheet = false
    @State private var flockAsk: FlockAsk?

    var body: some View {
        let entry = hatch.ticket(key) ?? HatchStore.TicketEntry(key: key)
        let s = entry.status
        let branches = s?.branches ?? []
        let p = HatchPipeline(entry)
        HatchPage(title: key, error: entry.error) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(s?.ticket?.summary ?? (entry.loading ? "Loading…" : "")).font(.system(size: 14, weight: .medium))
                    if let st = s?.ticket?.status { Pill(text: st, tag: jiraTag(st)) }
                    Spacer()
                    PipelineView(pipeline: p).frame(width: 220)
                }
                .padding(.bottom, 16)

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
                                    Text((path as NSString).abbreviatingWithTildeInPath).font(.system(size: 12))
                                    if let br = GitInfo.branch(at: path) { Text(br).font(.system(size: 11)).foregroundStyle(Theme.ink2) }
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
            } label: {
                Label(["Deploy the squad line", "Release-merge"].contains(p.next ?? "") ? "Go to Squad Lines" : (p.next ?? "Actions"), systemImage: "bolt")
            } primaryAction: {
                switch p.next {
                case "Start Flock review": flockAsk = .start(key, repo: nil)
                case "Re-verify Flock": flockAsk = .recheck(key, repo: nil)
                case "Merge into a squad line": mergeSheet = true
                case "Push & open PR", "Push the branch": prSheet = true
                default: store.selectedActionID = HatchNav.squad   // deploy / release happen on the line
                }
            }
            .fixedSize()
        }
        .task(id: key) { await hatch.loadTicket(key) }
        .sheet(isPresented: $prSheet) { PRSheet(key: key, sources: entry.sources) }
        .sheet(isPresented: $mergeSheet) { SquadMergeSheet(line: nil, preset: [key]) }
        .alert(flockAsk?.title ?? "", isPresented: Binding(get: { flockAsk != nil }, set: { if !$0 { flockAsk = nil } }),
               presenting: flockAsk) { ask in
            Button(ask.confirm) {
                hatch.startJob(title: ask.jobTitle, args: ask.args) { _ in
                    flock = nil
                    Task { await hatch.refreshTicket(key) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { ask in
            Text(ask.message)
        }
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
            Text(repoShort(branch.repository)).font(.system(size: 12, weight: .medium)).frame(width: 130, alignment: .leading)
            Text(branch.branch ?? "").font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading).help(branch.branch ?? "")
            Text(pr?.base ?? branch.base_ref ?? "—").font(.system(size: 12)).foregroundStyle(Theme.ink2).lineLimit(1)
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

    static func start(_ key: String, repo: String?) -> FlockAsk { FlockAsk(key: key, repo: repo, recheck: false) }
    static func recheck(_ key: String, repo: String?) -> FlockAsk { FlockAsk(key: key, repo: repo, recheck: true) }

    private var scope: String { repo.map { repoShort($0) } ?? "every open PR of \(key)" }
    var title: String { recheck ? "Re-verify \(scope) with Flock?" : "Start a Flock review of \(scope)?" }
    var confirm: String { recheck ? "Re-verify" : "Start Review" }
    var jobTitle: String { (recheck ? "Flock re-verify " : "Flock review ") + (repo.map { "\(key) · \(repoShort($0))" } ?? key) }
    var args: [String] { ["flock", recheck ? "recheck" : "start", key] + (repo.map { ["--repo", $0] } ?? []) }
    var message: String {
        recheck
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
                Text("\(finding.file ?? "")\(finding.line.map { ":\($0)" } ?? "")").font(.system(size: 11, design: .monospaced))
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
            Text("\(deployment.branch ?? "") @ \(shortSHA(deployment.head_sha))").font(.system(size: 12)).foregroundStyle(Theme.ink2)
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

    enum SquadSheet: Identifiable { case merge, sync, deploy, release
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
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .merge: SquadMergeSheet(line: line, preset: [])
            case .sync: SyncSheet(line: line ?? "")
            case .deploy: DeploySheet(line: line, target: nil)
            case .release: ReleaseSheet(line: line ?? "")
            }
        }
        .task(id: line) { if let line { await hatch.loadSquad(line) } }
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
                                Text(t).font(.system(size: 12, weight: .medium))
                                Text(hatch.ticket(t)?.status?.ticket?.summary ?? "").font(.system(size: 12)).foregroundStyle(Theme.ink2)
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
                            Text(shortSHA(r.current_sha)).font(.system(size: 12, design: .monospaced)).frame(width: 70, alignment: .leading)
                            Text(shortSHA(r.remote_sha)).font(.system(size: 12, design: .monospaced)).frame(width: 70, alignment: .leading)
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
                                Text(m.1.ticket ?? "master synced").font(.system(size: 12, weight: .medium))
                                Text(m.0).font(.system(size: 12)).foregroundStyle(Theme.ink2)
                                Text(shortSHA(m.1.sha)).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink2)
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

struct HatchWorkspacesView: View {
    @EnvironmentObject private var hatch: HatchStore
    @State private var picked: Set<String> = []
    @State private var confirm = false

    var body: some View {
        let list = hatch.clean?.workspaces ?? []
        HatchPage(title: "Workspaces", error: hatch.cleanError) {
            if list.isEmpty {
                VStack(spacing: 6) {
                    Text(hatch.clean == nil ? "Loading…" : "\((hatch.workRoot as NSString).abbreviatingWithTildeInPath) is empty")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Workspaces appear when you start a ticket with a workspace.").font(.system(size: 12)).foregroundStyle(Theme.ink2)
                }
                .frame(maxWidth: .infinity).padding(.top, 80)
            } else {
                HatchTable {
                    HatchHeaderRow(columns: [("", 20), ("Workspace", 300), ("Repos", 200), ("Idle", 50), ("Status", nil)])
                    ForEach(list) { w in
                        Divider()
                        HStack(spacing: 12) {
                            Toggle("", isOn: Binding(get: { picked.contains(w.path) },
                                                     set: { if $0 { picked.insert(w.path) } else { picked.remove(w.path) } }))
                                .labelsHidden().disabled(w.safe != true).frame(width: 20)
                                .help(w.safe == true ? "Select to delete" : "Has unsaved work: hatch won't delete it")
                            Text((w.path as NSString).abbreviatingWithTildeInPath).font(.system(size: 12, weight: .medium))
                                .frame(width: 300, alignment: .leading)
                            Text(w.repoNames.joined(separator: ", ")).font(.system(size: 12)).foregroundStyle(Theme.ink2)
                                .lineLimit(1).frame(width: 200, alignment: .leading)
                            Text("\(w.idle_days ?? 0) d").font(.system(size: 12)).frame(width: 50, alignment: .leading)
                            HStack(spacing: 5) {
                                StatusGlyph(kind: w.safe == true ? .running : .partial, size: 7)
                                Text(w.safe == true ? "Safe · all pushed" : (w.blockers ?? [w.reason ?? ""]).joined(separator: "; "))
                                    .lineLimit(1).help((w.blockers ?? []).joined(separator: "\n"))
                            }
                            .font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
                            IconButton(systemImage: "folder", help: "Open in VS Code") { openInVSCode(w.path) }
                        }
                        .padding(.horizontal, 12).frame(height: 38)
                    }
                }
                Text("Hatch only deletes a workspace when nothing would be lost: no uncommitted changes, unpushed commits or stashes.")
                    .font(.system(size: 11)).foregroundStyle(Theme.ink3).padding(.top, 8)
            }
        } tools: {
            Button { Task { await hatch.loadClean(force: true) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            Button { confirm = true } label: {
                Label(picked.isEmpty ? "Delete…" : "Delete \(picked.count) Workspace\(picked.count == 1 ? "" : "s")…", systemImage: "trash")
            }
            .disabled(picked.isEmpty)
        }
        .alert("Delete \(picked.count) workspace\(picked.count == 1 ? "" : "s") from disk?", isPresented: $confirm) {
            Button("Delete", role: .destructive) {
                let paths = Array(picked)
                picked = []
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
