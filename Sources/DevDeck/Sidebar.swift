import AppKit
import SwiftUI

/// The five areas on the rail (⌘1…⌘5). Each owns a set of page ids; ids keep their old prefixes
/// (`__overview`, `hatch:*`, `desk:*`) so stored filters, snapshots and links keep working.
enum SidebarRail: String, CaseIterable, Identifiable {
    case services, work, hatch, helpers, logs
    var id: String { rawValue }

    var title: String {
        switch self {
        case .services: "Services"
        case .work: "Work"
        case .hatch: "Hatch"
        case .helpers: "Helpers"
        case .logs: "Logs"
        }
    }

    /// Area-list heading.
    var heading: String {
        switch self {
        default: title.uppercased()
        }
    }

    var icon: String {
        switch self {
        case .services: "server.rack"
        case .work: "arrow.triangle.branch"
        case .hatch: "shippingbox"
        case .helpers: "wrench.and.screwdriver"
        case .logs: "list.bullet.clipboard"
        }
    }

    /// Page shown the first time the area is opened.
    @MainActor var home: String {
        switch self {
        case .services: ActionStore.overviewID
        case .work: AreaNav.plate
        case .hatch: HatchNav.squad
        case .helpers: HelperNav.colour
        // The Daily log row is hidden for now: land on the first task (the log stays in ⌘K).
        case .logs: DeskStore.shared.sidebarTasks.first.map { HelperNav.task($0.id) } ?? HelperNav.log
        }
    }

    /// Jobs and Notifications: opened from the rail's bottom buttons, in no area.
    static func floats(_ id: String?) -> Bool { id == AreaNav.jobs || id == AreaNav.notifications }

    /// The area a page belongs to.
    static func of(_ id: String?) -> SidebarRail {
        guard let id else { return .services }
        if id == HelperNav.log || id.hasPrefix(HelperNav.taskPrefix) { return .logs }
        if HelperNav.owns(id) { return .helpers }
        // Hatch: the CLI's tools that aren't about one ticket.
        if [HatchNav.squad, HatchNav.staging, HatchNav.workspaces, HatchNav.account].contains(id) { return .hatch }
        // Work holds everything about tickets in one list: bugs and the plate, Hatch tickets, releases and
        // the desk (work items, todos). One area, so opening a ticket from anywhere never swaps the sidebar.
        if id.hasPrefix(AreaNav.bugsPrefix) || id.hasPrefix(HatchNav.prefix) || id.hasPrefix(DeskNav.prefix) { return .work }
        return .services
    }
}

/// One sidebar column (248 pt by default; drag the gap beside it to resize): the 52 pt icon rail, then the list of the chosen area's pages.
/// Rows are plain buttons on a solid background rather than a List, so nothing moves the selection
/// by itself and debug snapshots can draw it.
struct SidebarView: View {
    @EnvironmentObject private var store: ActionStore
    /// Last page opened in each area, so switching back returns to it.
    @State private var lastPage: [SidebarRail: String] = [:]

    /// Jobs and Notifications have no area: while one is open, the sidebar keeps the area you came from.
    @State private var lastRail: SidebarRail = .services

    var body: some View {
        let rail = SidebarRail.floats(store.selectedActionID) ? lastRail : SidebarRail.of(store.selectedActionID)
        HStack(spacing: 0) {
            SidebarRailView(current: rail) { open($0) }
            Rectangle().fill(Theme.sep).frame(width: 1)
            AreaList(rail: rail)
                .id(rail)
                // The theme's art sits at the bottom of the page list, behind the rows.
                .background(alignment: .bottom) { ThemeArtLayer() }
                .frame(maxWidth: .infinity)
        }
        // No background of its own: MainView gives the sidebar panel its colour.
        .onChange(of: store.selectedActionID, initial: true) { _, id in
            if let id, !SidebarRail.floats(id) {
                lastPage[SidebarRail.of(id)] = id
                lastRail = SidebarRail.of(id)
            }
        }
        .taskSheets()
        .background(AreaShortcuts(open: open))
    }

    private func open(_ rail: SidebarRail) {
        if rail == SidebarRail.of(store.selectedActionID), !SidebarRail.floats(store.selectedActionID) {
            store.selectedActionID = rail.home   // clicking the current area again goes to its first page
        } else {
            store.selectedActionID = lastPage[rail] ?? rail.home
        }
    }
}

/// ⌘1…⌘5 open the areas, ⌥⌘1…⌥⌘9 the pages in the current area's list.
private struct AreaShortcuts: View {
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    let open: (SidebarRail) -> Void

    var body: some View {
        let pages = store.pages(in: SidebarRail.of(store.selectedActionID), hatch: hatch)
        Group {
            ForEach(Array(SidebarRail.allCases.enumerated()), id: \.element) { i, r in
                Button("") { open(r) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
            }
            ForEach(0..<min(pages.count, 9), id: \.self) { i in
                Button("") { store.selectedActionID = pages[i] }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.command, .option])
            }
        }
        .opacity(0).allowsHitTesting(false)
    }
}

/// The pages of one area, in list order.
private struct AreaList: View {
    @ObservedObject private var plate = PlateStore.shared
    @ObservedObject private var notifier = Notifier.shared
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @ObservedObject private var desk = DeskStore.shared
    let rail: SidebarRail

    var body: some View {
        SidebarScroll {
            VStack(alignment: .leading, spacing: 0) {
                Text(rail.heading)
                    .font(.system(size: 11, weight: .semibold)).tracking(0.2).foregroundStyle(Theme.ink2)
                    .padding(.horizontal, 8).padding(.top, 2).padding(.bottom, 4)
                switch rail {
                case .services: serviceRows
                case .work: workRows
                case .hatch: hatchRows
                case .helpers: helperRows
                case .logs: logRows
                }
            }
            .padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 8)
        }
        .safeAreaInset(edge: .bottom) { SidebarFooter() }
        .task { desk.start() }
    }

    // MARK: Helpers

    @ViewBuilder private var helperRows: some View {
        ForEach(HelperNav.pages, id: \.id) { p in AreaRow(id: p.id, title: p.title, icon: p.icon) }
    }

    // MARK: Logs

    @ViewBuilder private var logRows: some View {
        // Daily log row hidden for now; the page is still in the command palette (⌘K › Daily log).
        TaskRows()
    }

    // MARK: Services

    @ViewBuilder private var serviceRows: some View {
        AreaRow(id: ActionStore.overviewID, title: "Overview", icon: "square.grid.2x2") { OverviewCounts() }
        ForEach(store.sidebarSections, id: \.title) { section in
            SubHeading(title: section.title)
            ForEach(section.items) { item in
                switch item {
                case .view(let view):
                    AreaRow(id: view.id, title: view.shortTitle, icon: view.icon ?? "square.split.1x2") { ViewRowTrailing(view: view) }
                case .action(let action):
                    AreaRow(id: action.id, title: action.name, icon: action.manifest.icon ?? "terminal") { ActionRowTrailing(action: action) }
                }
            }
        }
        if !store.loadErrors.isEmpty {
            SubHeading(title: "Problems")
            ForEach(store.loadErrors) { ErrorRow(err: $0).padding(.horizontal, 8).padding(.vertical, 4) }
        }
    }

    // MARK: Bugs

    @ViewBuilder private var bugRows: some View {
        AreaRow(id: DeskNav.flow, title: "Flow", icon: "chart.bar.doc.horizontal") { count(FlowBoard.items(desk.snapshot).count) }
        AreaRow(id: AreaNav.plate, title: "My plate", icon: "rectangle.split.3x1") { count(plate.open.count) }
        AreaRow(id: DeskNav.bugs, title: "Bug pool", icon: "tray.and.arrow.down") { count(desk.pool(triage: plate.triage).count) }
        AreaRow(id: DeskNav.backlog, title: "Backlog", icon: "tray.full") { count(desk.backlog.count) }
        AreaRow(id: AreaNav.done, title: "Done this month", icon: "checkmark.circle")
    }

    // MARK: Work

    @ViewBuilder private var workRows: some View {
        SubHeading(title: "Bugs & plate", first: true)
        bugRows
        collectionRows
        SubHeading(title: "Tickets")
        AreaRow(id: HatchNav.home, title: "My work", icon: "tray.full") { MyWorkTrailing() }
        releaseRows
    }

    // MARK: Collections

    @ViewBuilder private var collectionRows: some View {
        if !desk.collections.isEmpty {
            SubHeading(title: "Collections")
            ForEach(desk.collections) { c in
                AreaRow(id: DeskNav.collection(c.id), title: c.title ?? c.id, icon: "list.number") { count(c.items?.count ?? c.tickets?.count ?? 0) }
            }
        }
    }

    // MARK: Hatch

    @ViewBuilder private var hatchRows: some View {
        AreaRow(id: HatchNav.squad, title: "Squad lines", icon: "arrow.triangle.merge")
        AreaRow(id: HatchNav.staging, title: "Staging", icon: "globe") {
            if hatch.jobs.contains(where: { $0.state.isRunning && ["deploy", "instance-on"].contains($0.commandID) }) {
                ProgressView().controlSize(.mini)
            }
        }
        AreaRow(id: HatchNav.workspaces, title: "Workspaces", icon: "folder") { count(hatch.clean?.workspaces?.count ?? 0) }
        AreaRow(id: HatchNav.account, title: "Account", icon: "person.crop.circle") {
            if hatch.updateAvailable || hatch.credentials.contains(where: { $0.error != nil && $0.id != "argocd" }) {
                StatusGlyph(kind: .partial, size: 7).help("A credential needs login, or hatch needs an update")
            }
        }
    }

    // MARK: Releases

    @ViewBuilder private var releaseRows: some View {
        let soon = desk.upcomingReleases.filter { ($0.cutoffDate ?? .distantFuture) < Date().addingTimeInterval(90 * 86_400) }
        let later = desk.upcomingReleases.filter { !soon.map(\.id).contains($0.id) }
        let past = desk.releases.filter { r in !desk.upcomingReleases.contains { $0.id == r.id } }
            .sorted { ($0.cutoffDate ?? .distantPast) > ($1.cutoffDate ?? .distantPast) }
        SubHeading(title: "Releases")
        if soon.isEmpty { Text("No upcoming releases").font(.dsSmall).foregroundStyle(Theme.ink3).padding(.horizontal, 14).frame(height: 24) }
        ForEach(soon) { r in releaseRow(r) }
        // Recent past releases stay one click away, to close out their tickets after the cutoff.
        let recentPast = past.filter { ($0.cutoffDate ?? .distantPast) > Date().addingTimeInterval(-30 * 86_400) }.prefix(3)
        if !recentPast.isEmpty {
            Text("Past").font(.dsCaption).foregroundStyle(Theme.ink3).padding(.horizontal, 14).padding(.top, 4)
            ForEach(Array(recentPast)) { r in releaseRow(r) }
        }
        if !later.isEmpty || !past.isEmpty {
            AreaRow(id: DeskNav.releases, title: "All releases", icon: "list.bullet") { count(later.count + past.count) }
        }
        SubHeading(title: "Desk")
        AreaRow(id: DeskNav.work, title: "Work items", icon: "square.stack.3d.up") { count(desk.work.filter { $0.status == "active" }.count) }
        AreaRow(id: DeskNav.todos, title: "Todos", icon: "checklist") { count(desk.todos.filter { $0.status != "done" }.count) }
    }

    private func releaseRow(_ r: DeskRelease) -> some View {
        AreaRow(id: DeskNav.release(r.id), title: (r.name ?? r.id).replacingOccurrences(of: "release/", with: ""), icon: "flag", mono: true) {
            HStack(spacing: 6) {
                let n = plate.count(in: r.id)
                if n > 0 { Text(verbatim: "\(n)").font(.dsCaption).foregroundStyle(Theme.ink3).help("Plate items aimed here") }
                if let c = r.cutoffDate, c > Date() {
                    Text(ReleaseHeader.countdown(to: c)).font(.dsCaption)
                        .foregroundStyle(c.timeIntervalSinceNow < 86_400 ? ReleaseHeader.urgency(c).ink : Theme.ink2)
                }
            }
        }
        .contextMenu { Button("Copy Release Name") { copy(r.name ?? r.id) } }
    }

    @ViewBuilder private func count(_ n: Int) -> some View {
        if n > 0 { Text(verbatim: "\(n)").font(.dsCaption).monospacedDigit().foregroundStyle(Theme.ink2) }
    }
}

/// A scroll view, except in debug snapshots: a ScrollView in the sidebar column doesn't draw into them.
private struct SidebarScroll<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        if ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] != nil {
            content.frame(maxHeight: .infinity, alignment: .top)
        } else {
            ScrollView { content }   // system scroller, so it's clear the list scrolls
        }
    }
}

extension ActionStore {
    /// Running jobs: Hatch jobs plus service commands that aren't log followers.
    var runningJobCount: Int {
        hatch.jobs.filter { $0.state.isRunning }.count
            + runs.values.reduce(0) { $0 + $1.filter { $0.state.isRunning && !$0.isFollower }.count }
    }

    /// Page ids of an area in list order (for ⌥⌘1…9).
    func pages(in rail: SidebarRail, hatch: HatchStore) -> [String] {
        switch rail {
        case .services: [ActionStore.overviewID] + sidebarOrder
        case .work: [DeskNav.flow, AreaNav.plate, DeskNav.bugs, DeskNav.backlog, AreaNav.done]
            + DeskStore.shared.collections.map { DeskNav.collection($0.id) } + [HatchNav.home]
            + DeskStore.shared.upcomingReleases.prefix(3).map { DeskNav.release($0.id) } + [DeskNav.work, DeskNav.todos]
        case .hatch: [HatchNav.squad, HatchNav.staging, HatchNav.workspaces, HatchNav.account]
        case .helpers: HelperNav.pages.map(\.id)
        case .logs: DeskStore.shared.sidebarTasks.map { HelperNav.task($0.id) }
        }
    }
}

/// A 28 pt page row: icon, title, trailing detail. Selected = tinted fill. Taps select the page;
/// buttons inside the trailing detail (▶ / ■) keep working.
private struct AreaRow<Trailing: View>: View {
    @EnvironmentObject private var store: ActionStore
    let id: String
    let title: String
    let icon: String
    var mono = false
    @ViewBuilder var trailing: Trailing
    @State private var hover = false

    var body: some View {
        let selected = store.selectedActionID == id
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 13)).foregroundStyle(Theme.ink2).frame(width: 16)
            Text(verbatim: title)
                .font(mono ? .system(size: 12, design: .monospaced) : .system(size: 13, weight: selected ? .medium : .regular))
                .foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 8)
        .frame(height: Metric.sidebarRow)
        .background(selected ? Theme.sel : (hover ? Theme.hover : .clear), in: .rect(cornerRadius: Radius.tag))
        .contentShape(Rectangle())
        .onTapGesture { store.selectedActionID = id }
        .onHover { hover = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { store.selectedActionID = id }
    }
}

extension AreaRow where Trailing == EmptyView {
    init(id: String, title: String, icon: String, mono: Bool = false) {
        self.init(id: id, title: title, icon: icon, mono: mono) { EmptyView() }
    }
}

private struct SubHeading: View {
    let title: String
    var first = false
    var body: some View {
        Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
            .padding(.horizontal, 8).padding(.top, first ? 4 : 12).padding(.bottom, 3)
    }
}

private struct OverviewCounts: View {
    @EnvironmentObject private var store: ActionStore
    var body: some View {
        let s = store.serviceSummary
        HStack(spacing: 6) {
            if s.running > 0 { HStack(spacing: 3) { StatusGlyph(kind: .running, size: 7); Text("\(s.running)") }.help("\(s.running) running") }
            if s.attention > 0 { HStack(spacing: 3) { StatusGlyph(kind: .partial, size: 7); Text("\(s.attention)") }.help("\(s.attention) need attention") }
        }
        .font(.dsCaption).monospacedDigit().foregroundStyle(Theme.ink2)
    }
}

/// A checkout's trailing detail: a glyph per service, one ▶ / ■ for all of them.
private struct ViewRowTrailing: View {
    @EnvironmentObject private var store: ActionStore
    let view: ViewSpec
    var body: some View {
        HStack(spacing: 3) {
            ForEach(store.members(view)) { m in
                StatusGlyph(kind: store.kind(m.id), size: 7).help("\(m.name): \(store.badgeTitle(m))")
            }
        }
        ViewPlayButton(view: view)
    }
}

private struct ActionRowTrailing: View {
    @EnvironmentObject private var store: ActionStore
    let action: ActionDef
    var body: some View {
        if action.manifest.status != nil {
            if store.kind(action.id) == .partial, action.command("start") == nil {
                // Tools report counts ("3 removable") rather than a state.
                Text(store.probes[action.id]?.detail.components(separatedBy: " ").first ?? "")
                    .font(.dsCaption).foregroundStyle(Theme.ink2)
                    .padding(.horizontal, 5).frame(height: 16)
                    .background(Theme.seg, in: .rect(cornerRadius: 8))
                    .help(store.probes[action.id]?.detail ?? "")
            } else {
                StatusGlyph(kind: store.kind(action.id), size: 7).help(store.badgeTitle(action))
            }
        }
        RowPlayButton(action: action)
    }
}

private struct MyWorkTrailing: View {
    @EnvironmentObject private var hatch: HatchStore
    var body: some View {
        let blocked = hatch.tickets.filter { HatchPipeline($0).blocker != nil }.count
        if hatch.tickets.contains(where: { $0.loading }) { ProgressView().controlSize(.mini) }
        else if blocked > 0 {
            HStack(spacing: 3) { StatusGlyph(kind: .partial, size: 7); Text("\(blocked)") }
                .font(.dsCaption).foregroundStyle(Theme.ink2).help("\(blocked) ticket(s) blocked")
        } else if !hatch.tickets.isEmpty {
            Text("\(hatch.tickets.count)").font(.dsCaption).foregroundStyle(Theme.ink2)
        }
    }
}

enum SidebarItem: Identifiable {
    case view(ViewSpec), action(ActionDef)
    var id: String {
        switch self {
        case .view(let v): v.id
        case .action(let a): a.id
        }
    }
}

struct SidebarSection {
    let title: String
    var items: [SidebarItem]
}

extension ActionStore {
    var sidebarSections: [SidebarSection] {
        var sections: [SidebarSection] = []
        func add(_ title: String, _ item: SidebarItem) {
            if let i = sections.firstIndex(where: { $0.title == title }) { sections[i].items.append(item) }
            else { sections.append(SidebarSection(title: title, items: [item])) }
        }
        for v in views { add(v.sidebarGroup, .view(v)) }
        for a in standalone where a.manifest.sidebar != false { add(a.manifest.group ?? "Actions", .action(a)) }
        return sections
    }

    /// Sidebar items in order, for ⌘1…⌘9.
    var sidebarOrder: [String] { sidebarSections.flatMap { $0.items.map(\.id) } }
}

struct ViewPlayButton: View {
    @EnvironmentObject private var store: ActionStore
    let view: ViewSpec

    var body: some View {
        let members = store.members(view)
        let allUp = store.viewAllUp(view)
        let blocked = allUp ? nil : store.viewBlockedReason(view)
        if members.contains(where: { store.isBusy($0.id) }) {
            ProgressView().controlSize(.small).frame(width: 22)
        } else {
            IconButton(systemImage: allUp ? "stop.fill" : "play.fill",
                       help: blocked ?? (allUp ? "Stop \(view.title)" : "Start \(view.title)"),
                       tint: allUp ? Theme.red : Theme.ink2,
                       disabled: !store.envReady || blocked != nil) {
                allUp ? store.stopView(view) : store.startView(view)
            }
        }
    }
}

/// Play (or stop, when the status probe says it's up) right on the sidebar row.
struct RowPlayButton: View {
    @EnvironmentObject private var store: ActionStore
    let action: ActionDef

    var body: some View {
        if store.isBusy(action.id) {
            ProgressView().controlSize(.small).frame(width: 22)
        } else if action.command("start") != nil, action.command("stop") != nil {
            let stop = store.showsStop(action)
            let blocked = store.blockedStartReason(action)
            IconButton(systemImage: stop ? "stop.fill" : "play.fill",
                       help: blocked ?? (stop ? "Stop \(action.name)" : "Start \(action.name)"),
                       tint: stop ? Theme.red : Theme.ink2,
                       disabled: !store.envReady || blocked != nil) {
                store.quickToggle(action)
            }
        }
    }
}

struct ErrorRow: View {
    let err: LoadError
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text((err.path as NSString).lastPathComponent == "action.json"
                 ? ((err.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
                 : err.path)
                .font(.callout.bold())
            Text(err.message).font(.caption).foregroundStyle(Tag.red.ink)
        }
    }
}

/// Global hotkey registration failures (shell loading moved into the page as a banner).
struct SidebarFooter: View {
    var body: some View {
        let failures = HotKeyCenter.shared.failures
        if !failures.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Divider()
                ForEach(failures, id: \.self) { Text($0).foregroundStyle(Tag.orange.ink) }
            }
            .font(.dsCaption)
            .padding(.horizontal, 12).padding(.bottom, 8)
        }
    }
}

/// The 52 pt icon column: one button per area (with a dot when something there needs a look),
/// then the running-jobs count at the bottom.
private struct SidebarRailView: View {
    @EnvironmentObject private var store: ActionStore
    @ObservedObject private var notifier = Notifier.shared
    @EnvironmentObject private var hatch: HatchStore
    @ObservedObject private var desk = DeskStore.shared
    let current: SidebarRail
    let select: (SidebarRail) -> Void

    var body: some View {
        VStack(spacing: 2) {
            // The app's own icon (from the bundle's AppIcon.icns) heads the rail.
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high).frame(width: 30, height: 30)
                .padding(.top, 2).padding(.bottom, 8)
                .help("DevDeck")
                .accessibilityLabel("DevDeck")
            ForEach(SidebarRail.allCases) { r in
                RailButton(title: r.title, icon: r.icon, selected: r == current && !SidebarRail.floats(store.selectedActionID), badge: badge(r), help: "\(r.title) (⌘\(index(r)))") { select(r) }
            }
            Spacer()
            RailButton(title: "Alerts", icon: notifier.unread > 0 ? "bell.badge" : "bell",
                       selected: store.selectedActionID == AreaNav.notifications, badge: notifier.unread > 0 ? Theme.orange : nil,
                       help: notifier.unread > 0 ? "Notifications (\(notifier.unread) unread)" : "Notifications", height: 40) {
                store.selectedActionID = AreaNav.notifications
            }
            let jobs = store.runningJobCount
            RailButton(title: jobs == 0 ? "Jobs" : plural(jobs, "job"), icon: jobs > 0 ? "gearshape.2.fill" : "gearshape.2",
                       selected: store.selectedActionID == AreaNav.jobs, badge: nil, help: "Jobs", height: 40) {
                store.selectedActionID = AreaNav.jobs
            }
        }
        .padding(.top, 4).padding(.bottom, 8)
        .frame(width: 52)
        .frame(maxHeight: .infinity)
        .background(Theme.rail)
    }

    private func index(_ r: SidebarRail) -> Int { (SidebarRail.allCases.firstIndex(of: r) ?? 0) + 1 }

    /// Services: orange when something needs attention. Work: orange when a cutoff is under 24 h.
    /// Hatch: red for a credential problem, orange while a job runs.
    private func badge(_ r: SidebarRail) -> Color? {
        switch r {
        case .services: return store.serviceSummary.attention > 0 ? Theme.orange : nil
        case .work:
            return (desk.nextCutoff?.cutoffDate?.timeIntervalSinceNow ?? .infinity) < 86_400 ? Theme.orange : nil
        case .hatch:
            if hatch.credentials.contains(where: { $0.error != nil && $0.id != "argocd" }) { return Theme.red }
            return hatch.anyJobRunning ? Theme.orange : nil
        case .helpers: return nil
        case .logs:
            let today = LogDay.key(Date())
            return desk.todos.contains { $0.owner != "claude" && $0.archived != true && !(TaskState(rawValue: $0.status ?? "open")?.isClosed ?? false) && ($0.due ?? "9999") < today } ? Theme.red : nil
        }
    }
}

private struct RailButton: View {
    let title: String
    let icon: String
    let selected: Bool
    let badge: Color?
    let help: String
    var height: CGFloat = 46
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 15))
                Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? Theme.ink : Theme.ink2)
            .frame(width: 44, height: height)
            .background(selected ? Theme.sel : (hovering ? Theme.hover : .clear), in: .rect(cornerRadius: Radius.card))
            .overlay(alignment: .topTrailing) {
                if let badge {
                    Circle().fill(badge).frame(width: 7, height: 7)
                        .overlay(Circle().strokeBorder(Theme.rail, lineWidth: 2).padding(-2))
                        .offset(x: -9, y: 5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Helpers › Tasks: one row per task of yours (state icon, title), each with a ⋯ menu to log an update or
/// archive it; archived ones fold away at the bottom.
private struct TaskRows: View {
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var ui = TaskUI.shared
    @AppStorage("sidebar.showArchivedTasks") private var showArchived = false

    var body: some View {
        HStack(alignment: .bottom) {
            SubHeading(title: "Tasks")
            Spacer()
            Button { ui.adding = true } label: { Image(systemName: "plus") }
                .buttonStyle(.borderless).foregroundStyle(Theme.ink2).help("Add a task")
                .padding(.trailing, 8).padding(.bottom, 3)
        }
        let tasks = desk.sidebarTasks
        if tasks.isEmpty {
            Text("No tasks. Add one, or tell Claude what you're working on.").font(.dsCaption).foregroundStyle(Theme.ink3)
                .padding(.horizontal, 8).padding(.vertical, 4)
        }
        ForEach(tasks) { t in row(t) }
        let archived = desk.archivedTasks
        if !archived.isEmpty {
            Button { showArchived.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: showArchived ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold))
                    Text("Archived · \(archived.count)").font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(Theme.ink3).padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showArchived { ForEach(archived) { t in row(t) } }
        }
    }

    private func row(_ t: DeskTodo) -> some View {
        let state = TaskState(rawValue: t.status ?? "open") ?? .open
        let today = LogDay.key(Date())
        var help = state.title
        if let w = t.waitingOn, state == .waiting { help += " · waiting on \(w)" }
        if let b = t.blockedBy, state == .blocked { help += " · blocked by \(b)" }
        if let d = t.due { help += " · due \(d)" }
        return AreaRow(id: HelperNav.task(t.id), title: t.text ?? t.id, icon: state.icon) {
            HStack(spacing: 2) {
                if let due = t.due, !state.isClosed, due <= today {
                    Circle().fill(due < today ? Theme.red : Theme.orange).frame(width: 6, height: 6)
                        .help(due < today ? "Overdue" : "Due today")
                }
                TaskActionsMenu(task: t)
            }
        }
        .opacity(t.archived == true || state.isClosed ? 0.6 : 1)
        .help(help)
    }
}
