import SwiftUI

/// Page ids for Jobs and Notifications (rail buttons, no area of their own) and the Bugs pages (Services, Work and Releases reuse `__overview`, `hatch:*`, `desk:*`).
enum AreaNav {
    static let homePrefix = "home:"
    static let bugsPrefix = "bugs:"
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
        case AreaNav.jobs: JobsView().navigationTitle("Jobs")
        case AreaNav.notifications: NotificationsView().navigationTitle("Notifications")
        case AreaNav.plate: MyPlateView().navigationTitle("My plate")
        case AreaNav.done: DoneThisMonthView().navigationTitle("Done this month")
        case _ where id.hasPrefix(AreaNav.itemPrefix): TicketView(key: String(id.dropFirst(AreaNav.itemPrefix.count))).id(id)
        default: EmptyStateView(systemImage: "questionmark.square.dashed", title: "Unknown page", message: id)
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
        .background(Theme.pane)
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
        .background(Theme.pane)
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
