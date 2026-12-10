import SwiftUI

/// Page ids for the Home and Bugs areas (Services, Work and Releases reuse `__overview`, `hatch:*`, `desk:*`).
enum AreaNav {
    static let homePrefix = "home:"
    static let bugsPrefix = "bugs:"
    static let today = "home:today"
    static let jobs = "home:jobs"
    static let notifications = "home:notifications"
    static let plate = "bugs:plate"
    static let done = "bugs:done"

    static func owns(_ id: String) -> Bool { id.hasPrefix(homePrefix) || id.hasPrefix(bugsPrefix) }
}

struct AreaPage: View {
    let id: String

    var body: some View {
        switch id {
        case AreaNav.today: TodayView().navigationTitle("Today")
        case AreaNav.jobs: JobsView().navigationTitle("Jobs")
        case AreaNav.notifications: NotificationsView().navigationTitle("Notifications")
        case AreaNav.plate: MyPlateView().navigationTitle("My plate")
        case AreaNav.done: DoneThisMonthView().navigationTitle("Done this month")
        case _ where id.hasPrefix(AreaNav.itemPrefix): TicketView(key: String(id.dropFirst(AreaNav.itemPrefix.count))).id(id)
        default: EmptyStateView(systemImage: "questionmark.square.dashed", title: "Unknown page", message: id)
        }
    }
}

// MARK: - Today

/// Home · Today: next cutoff, stack health, running jobs and today's todos, from data DevDeck already has.
private struct TodayView: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if let next = desk.nextCutoff {
                    let tracked = Set((next.tickets ?? []).map(\.key))
                    let missing = plate.open.filter { $0.release == next.id && !tracked.contains($0.key) }
                    TodayCard(title: "Next cutoff", trailing: {
                        Button("Open release") { store.selectedActionID = DeskNav.release(next.id) }.buttonStyle(.dsPlain)
                    }) {
                        ReleaseHeader(name: next.name ?? next.id, cutoff: next.cutoffDate, ships: next.releaseDate,
                                      note: missing.isEmpty ? nil : "\(missing.count) plate item\(missing.count == 1 ? "" : "s") not in this release yet")
                    }
                }
                plateCard
                waiting
                stack
                jobs
                todos
            }
            .padding(Space.xl)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.page)
        .task { desk.start() }
    }

    /// Open plate items, most urgent cutoff first, with a hint when easy wins fit before the cutoff.
    @ViewBuilder private var plateCard: some View {
        let pool = Dictionary(desk.pool(triage: plate.triage).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let cutoff: (PlateEntry) -> Date = { desk.releaseNamed($0.release)?.cutoffDate ?? .distantFuture }
        let items = plate.open.sorted { (cutoff($0), $0.key) < (cutoff($1), $1.key) }
        TodayCard(title: "My plate", trailing: {
            Button("Open plate") { store.selectedActionID = AreaNav.plate }.buttonStyle(.dsPlain)
        }) {
            if items.isEmpty {
                HStack {
                    Text("Nothing on your plate.").font(.dsSmall).foregroundStyle(Theme.ink2)
                    Spacer()
                    Button("Pick from the pool") { store.selectedActionID = DeskNav.bugs }.buttonStyle(.dsPlain)
                }
                .padding(.horizontal, Space.l).frame(height: Metric.rowDense)
            } else {
                if let next = desk.nextCutoff, let c = next.cutoffDate {
                    let easy = desk.pool(triage: plate.triage).filter { ($0.effort == .E) && !plate.isOnPlate($0.key) && $0.fix == .none }.count
                    if easy > 0 {
                        Text("\(easy) Easy bug\(easy == 1 ? "" : "s") in the pool and \(ReleaseHeader.countdown(to: c)) to the \(next.name ?? "next") cutoff.")
                            .font(.dsSmall).foregroundStyle(Theme.ink2).padding(.horizontal, Space.l).padding(.top, Space.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                ForEach(Array(items.prefix(8).enumerated()), id: \.element.id) { i, e in
                    if i > 0 { Divider() }
                    Button { store.selectedActionID = AreaNav.item(e.key) } label: {
                        HStack(spacing: Space.s) {
                            Text(verbatim: e.key).font(.dsMonoSmall).foregroundStyle(Theme.ink2).copyMenu(e.key).frame(width: 84, alignment: .leading)
                            Text(pool[e.key]?.title ?? e.key).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer()
                            Text(e.nextStep ?? defaultNext(e)).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1)
                            if let c = desk.releaseNamed(e.release)?.cutoffDate {
                                TagPill(text: ReleaseHeader.countdown(to: c), tag: ReleaseHeader.urgency(c))
                            }
                            PlateStagePill(stage: e.stage)
                        }
                        .padding(.horizontal, Space.l).frame(height: Metric.rowRich).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Tickets whose Hatch status has a blocker: failed deploys, Flock findings, docs gate.
    @ViewBuilder private var waiting: some View {
        let blocked = hatch.tickets.compactMap { t -> (String, HatchPipeline.Blocker, String?)? in
            let p = HatchPipeline(t)
            guard let b = p.blocker else { return nil }
            return (t.key, b, p.next)
        }
        if !blocked.isEmpty {
            TodayCard(title: "Waiting on you", trailing: { EmptyView() }) {
                ForEach(Array(blocked.enumerated()), id: \.element.0) { i, row in
                    if i > 0 { Divider() }
                    Button { store.selectedActionID = HatchNav.ticket(row.0) } label: {
                        HStack(spacing: Space.s) {
                            StatusGlyph(kind: row.1.kind, size: 9)
                            Text(verbatim: row.0).font(.dsMonoSmall).foregroundStyle(Theme.ink2).copyMenu(row.0).frame(width: 84, alignment: .leading)
                            Text(row.1.text).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer()
                            if let n = row.2 { Text(n).font(.dsSmall).foregroundStyle(Theme.accentInk) }
                        }
                        .padding(.horizontal, Space.l).frame(height: Metric.rowRich).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var stack: some View {
        let s = store.serviceSummary
        let total = store.services.count
        return TodayCard(title: "Stack", trailing: {
            Button("Open services") { store.selectedActionID = ActionStore.overviewID }.buttonStyle(.dsPlain)
        }) {
            HStack(spacing: Space.s) {
                StatusGlyph(kind: s.attention > 0 ? .partial : (s.running == total && total > 0 ? .running : .stopped), size: 9)
                Text("\(s.running) of \(total) running").font(.dsBody).foregroundStyle(Theme.ink)
                if s.attention > 0 { TagPill(text: "\(s.attention) need attention", tag: .orange, shape: .triangle) }
                Spacer()
            }
            .padding(.horizontal, Space.l).frame(height: Metric.rowRich)
        }
    }

    @ViewBuilder private var jobs: some View {
        let running = hatch.jobs.filter { $0.state.isRunning }
        if !running.isEmpty {
            TodayCard(title: "Jobs", trailing: { EmptyView() }) {
                ForEach(Array(running.enumerated()), id: \.element.id) { i, job in
                    if i > 0 { Divider() }
                    JobRow(job: job)
                }
            }
        }
    }

    @ViewBuilder private var todos: some View {
        let mine = desk.todos.filter { ($0.owner ?? "me") == "me" && $0.status != "done" }
        TodayCard(title: "Todos", trailing: {
            Button("Open todos") { store.selectedActionID = DeskNav.todos }.buttonStyle(.dsPlain)
        }) {
            if mine.isEmpty {
                Text("Nothing open.").font(.dsSmall).foregroundStyle(Theme.ink2)
                    .padding(.horizontal, Space.l).frame(height: Metric.rowDense)
            } else {
                ForEach(Array(mine.prefix(8).enumerated()), id: \.element.id) { i, t in
                    if i > 0 { Divider() }
                    HStack(spacing: Space.s) {
                        StateGlyph(shape: t.status == "blocked" ? .triangle : (t.status == "doing" ? .ringDot : .ring),
                                   color: t.status == "blocked" ? Theme.orange : (t.status == "doing" ? Theme.blue : Theme.grey), size: 9)
                        Text(t.text ?? t.id).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, Space.l).frame(height: Metric.rowDense)
                }
            }
        }
    }
}

private struct TodayCard<Trailing: View, Content: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                Spacer()
                trailing
            }
            DSCard { content }
        }
    }
}

// MARK: - Jobs

/// Home · Jobs: every Hatch job and running service command of this session, newest first.
private struct JobsView: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore

    var body: some View {
        let serviceRuns = store.runs.values.flatMap { $0 }.filter { !$0.isFollower && $0.state.isRunning }
        let all = (hatch.jobs + serviceRuns).sorted { $0.startedAt > $1.startedAt }
        Group {
            if all.isEmpty {
                EmptyStateView(systemImage: "gearshape.2", title: "No jobs",
                               message: "Deploys, merges, installs and other long commands show here while they run.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    DSCard {
                        ForEach(Array(all.enumerated()), id: \.element.id) { i, job in
                            if i > 0 { Divider() }
                            JobRow(job: job)
                        }
                    }
                    .padding(Space.xl)
                    .frame(maxWidth: 900, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(Theme.page)
    }
}

/// A job as a JobTile: title, last output line or result, elapsed time; Show log opens its log.
private struct JobRow: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @ObservedObject var job: CommandRun

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            JobTile(title: store.jobLabel(job), detail: detail(ctx.date), state: tileState, actionTitle: "Show log") { showLog() }
        }
    }

    private var tileState: JobTile.State {
        switch job.state {
        case .running: .running
        case .succeeded: .done
        case .failed, .cancelled: .failed
        }
    }

    private func detail(_ now: Date) -> String {
        let time = elapsed(job.startedAt, job.endedAt ?? now)
        switch job.state {
        case .running:
            let last = job.lines.last(where: { !$0.text.hasPrefix("▸") })?.text ?? "Running"
            return "\(last) · \(time)"
        case .succeeded: return "Done · \(time)"
        case .failed(let code): return "Failed · exit \(code)"
        case .cancelled: return "Cancelled · \(time)"
        }
    }

    private func showLog() {
        if hatch.jobs.contains(where: { $0.id == job.id }) {
            hatch.logTab = job.id
            store.selectedActionID = HatchNav.home
        } else if let action = store.action(job.actionID) {
            store.open(action, showLog: true)
        }
    }
}

// MARK: - Plate (until Phase 3–4)

private struct PlatePlaceholder: View {
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        EmptyStateView(systemImage: "rectangle.split.3x1", title: "Nothing on your plate",
                       message: "Pick bugs from the pool to plan your release.", actionTitle: "Open bug pool") {
            store.selectedActionID = DeskNav.bugs
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
    }
}

// MARK: - Drawer strip

/// The 28 pt strip along the bottom of every page: one tab per running job (service command or Hatch job).
/// A tab opens that job's log in its page's log pane. It doubles as the job indicator.
struct DrawerStrip: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore

    var body: some View {
        let serviceRuns = store.runs.values.flatMap { $0 }.filter { $0.state.isRunning && !$0.isFollower }
        let jobs = (serviceRuns + hatch.jobs.filter { $0.state.isRunning }).sorted { $0.startedAt < $1.startedAt }
        HStack(spacing: 2) {
            if jobs.isEmpty {
                Text("No jobs running").font(.dsSmall).foregroundStyle(Theme.ink3).padding(.horizontal, 10)
            }
            ForEach(jobs) { job in
                Button { open(job) } label: {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text(store.jobLabel(job)).lineLimit(1)
                    }
                    .font(.dsSmall).foregroundStyle(Theme.ink2)
                    .padding(.horizontal, 10).frame(height: Metric.drawerStrip)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.dsPlain)
                .help("Show its log")
            }
            Spacer(minLength: 0)
            Text("⌘L").font(.dsCaption).foregroundStyle(Theme.ink2).padding(.trailing, 12)
        }
        .padding(.horizontal, 6)
        .frame(height: Metric.drawerStrip)
        .background(Theme.side)
        .overlay(alignment: .top) { Rectangle().fill(Theme.sep).frame(height: 1) }
    }

    private func open(_ job: CommandRun) {
        if hatch.jobs.contains(where: { $0.id == job.id }) {
            hatch.logTab = job.id
            if store.selectedActionID?.hasPrefix(HatchNav.prefix) != true { store.selectedActionID = HatchNav.home }
        } else if let action = store.action(job.actionID) {
            store.open(action, showLog: true)
        }
    }
}

extension ActionStore {
    /// "app-v1 server · Start" for service commands; Hatch jobs already carry a full title.
    func jobLabel(_ job: CommandRun) -> String {
        guard let action = action(job.actionID), !job.title.contains(action.name) else { return job.title }
        return "\(action.name) · \(job.title)"
    }
}

// MARK: - ⌘R

extension ActionStore {
    /// ⌘R: refresh what the current page shows (read-only: re-reads files, re-probes, re-runs `hatch status`).
    func refreshCurrentPage() {
        let id = selectedActionID ?? ""
        if id.hasPrefix(DeskNav.prefix) || id.hasPrefix(AreaNav.bugsPrefix) || id.hasPrefix(AreaNav.homePrefix) {
            DeskStore.shared.load()
            PlateStore.shared.load()
            if let key = id.hasPrefix(AreaNav.itemPrefix) ? String(id.dropFirst(AreaNav.itemPrefix.count)) : nil,
               hatch.tickets.contains(where: { $0.key == key }) {
                Task { await hatch.loadTicket(key, force: true) }
            }
        } else if let key = HatchNav.ticketKey(id) {
            Task { await hatch.loadTicket(key, force: true) }
        } else if id.hasPrefix(HatchNav.prefix) {
            // Same reload as each page's own Refresh button (forced, read-only).
            switch id {
            case HatchNav.squad:
                Task { await withTaskGroup(of: Void.self) { g in
                    for line in hatch.squadLines { g.addTask { await self.hatch.loadSquad(line, force: true) } }
                } }
            case HatchNav.staging: Task { await hatch.loadTargets(force: true) }
            case HatchNav.workspaces: Task { await hatch.loadClean(force: true) }
            case HatchNav.account: Task { await hatch.loadAccount(force: true) }
            default: Task { await hatch.refreshMyWork(checkoutPaths: checkoutPaths) }   // My work
            }
        } else {
            reload()
        }
    }
}
