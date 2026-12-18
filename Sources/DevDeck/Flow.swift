import AppKit
import SwiftUI

// Flow: where each of your open tickets is in the delivery pipeline, by phase (Open → Review → Ready for
// review → Under testing → Pre-Prod → Regression), with a count per phase. The phase comes from the Jira
// status; you can move a ticket by hand, and that move holds until the ticket's Jira status changes phase.
// Moves live in the desk file's top-level `flow` object: {"SSE-1": {"lane": "testing", "jira": "review", "at": ISO}}.
// Done tickets are not on the board.

enum FlowPhase: String, CaseIterable, Identifiable, Codable {
    case open, review, ready, testing, preprod, regression
    var id: String { rawValue }

    var title: String {
        switch self {
        case .open: "Open"
        case .review: "Review"
        case .ready: "Ready for review"
        case .testing: "Under testing"
        case .preprod: "Pre-Prod"
        case .regression: "Regression"
        }
    }

    var icon: String {
        switch self {
        case .open: "circle"
        case .review: "eye"
        case .ready: "checkmark.circle"
        case .testing: "testtube.2"
        case .preprod: "shippingbox"
        case .regression: "arrow.triangle.2.circlepath"
        }
    }

    var tag: Tag {
        switch self {
        case .open: .grey
        case .review, .ready: .blue
        case .testing: .orange
        case .preprod: .purple
        case .regression: .green
        }
    }

    var index: Int { Self.allCases.firstIndex(of: self)! }
    var previous: FlowPhase? { index > 0 ? Self.allCases[index - 1] : nil }
    var next: FlowPhase? { index < Self.allCases.count - 1 ? Self.allCases[index + 1] : nil }

    /// Exact SurveySparrow status names first, then by words. `nil`: done, off the board.
    /// "Ready for review" has no Jira status: a ticket only gets there by a manual move.
    static func from(jiraStatus: String?) -> FlowPhase? {
        let s = (jiraStatus ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        if let exact = exact[s] { return exact }
        if ["done", "closed", "resolved", "released", "cancelled", "canceled", "won't do", "wont do"].contains(s) { return nil }
        if s.contains("regression") || s.contains("release") || s.contains("prod sanity") { return .regression }
        if s.contains("pre-prod") || s.contains("preprod") { return .preprod }
        if s.contains("test") || s.contains("qa") || s.contains("uat") { return .testing }
        if s.contains("review") { return .review }
        return .open
    }

    private static let exact: [String: FlowPhase] = [
        "code review": .review, "waiting for review": .review, "review": .review, "in review": .review,
        "ready for integration testing": .testing, "ready to test": .testing, "testing in progress": .testing,
        "testing": .testing, "qa in progress": .testing, "under uat": .testing,
        "pre-prod ready": .preprod,
        "ready for regression": .regression, "ready for release": .regression, "awaiting prod sanity": .regression,
    ]
}

/// Ticket kinds for the Flow filter. Bugs = Bug + Defect; Dev work = tasks, stories, FE/BE development, sub-tasks, epics.
enum FlowKind: String, CaseIterable, Identifiable {
    case all, bugs, dev, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .bugs: "Bugs"
        case .dev: "Tasks & stories"
        case .other: "Other"
        }
    }
    var icon: String {
        switch self {
        case .all: "square.stack.3d.up"
        case .bugs: "ladybug"
        case .dev: "hammer"
        case .other: "ellipsis.circle"
        }
    }

    static func of(type: String?) -> FlowKind {
        let t = (type ?? "").lowercased()
        if t.contains("bug") || t.contains("defect") { return .bugs }
        if t.isEmpty { return .other }
        if ["task", "story", "sub-task", "subtask", "epic", "improvement", "feature"].contains(t) || t.contains("development") { return .dev }
        return .other
    }

    func includes(_ type: String?) -> Bool { self == .all || Self.of(type: type) == self }
}

/// A manual move: the lane you put the ticket in, and the Jira phase it had then.
struct FlowMove: Decodable, Hashable {
    var lane: String?
    var jira: String?
    var at: String?
}

/// One ticket on the board.
struct FlowItem: Identifiable, Hashable {
    var key: String
    var title: String?
    var jiraStatus: String?
    var priority: String?
    var type: String?
    var updated: String?
    var url: String?
    var prs: [DeskPR]
    var jiraPhase: FlowPhase
    var move: FlowMove?
    var id: String { key }

    /// The move, if it still holds: Jira's phase hasn't changed since you moved it.
    var activeMove: FlowPhase? {
        guard let m = move, let lane = m.lane.flatMap(FlowPhase.init(rawValue:)), lane != jiraPhase,
              m.jira == jiraPhase.rawValue else { return nil }
        return lane
    }
    var phase: FlowPhase { activeMove ?? jiraPhase }
    /// A move Jira has overtaken (its status changed phase since): cleared on the next look.
    var staleMove: Bool { move != nil && activeMove == nil }
}

enum FlowBoard {
    /// Your open tickets: every release ticket and backlog ticket that isn't done, has a PR, is past Open in
    /// Jira, or was moved by hand. Release ticket data wins over backlog data for the same key.
    static func items(_ snap: DeskSnapshot?) -> [FlowItem] {
        guard let snap else { return [] }
        var byKey: [String: FlowItem] = [:]
        let moves = snap.flow ?? [:]
        for b in snap.backlog ?? [] {
            guard let p = FlowPhase.from(jiraStatus: b.jiraStatus) else { continue }
            byKey[b.key] = FlowItem(key: b.key, title: b.title, jiraStatus: b.jiraStatus, priority: b.priority, type: b.type,
                                    updated: b.updated, url: b.url, prs: b.prs ?? [], jiraPhase: p, move: moves[b.key])
        }
        for r in snap.releases ?? [] {
            for t in r.tickets ?? [] {
                let status = t.jiraStatus ?? byKey[t.key]?.jiraStatus
                guard let p = FlowPhase.from(jiraStatus: status) else { byKey[t.key] = nil; continue }
                let old = byKey[t.key]
                let prs = (t.prs ?? []) + (old?.prs ?? []).filter { o in !(t.prs ?? []).contains { $0.url == o.url && $0.num == o.num } }
                byKey[t.key] = FlowItem(key: t.key, title: t.title ?? old?.title, jiraStatus: status, priority: t.priority ?? old?.priority,
                                        type: t.type ?? old?.type, updated: old?.updated, url: t.url ?? old?.url, prs: prs,
                                        jiraPhase: p, move: moves[t.key])
            }
        }
        return byKey.values
            .filter { $0.jiraPhase != .open || !$0.prs.isEmpty || $0.activeMove != nil }
            .sorted { ($0.updated ?? "") != ($1.updated ?? "") ? ($0.updated ?? "") > ($1.updated ?? "") : $0.key < $1.key }
    }

    static func counts(_ items: [FlowItem]) -> [FlowPhase: Int] {
        Dictionary(grouping: items, by: \.phase).mapValues(\.count)
    }
}

// MARK: - PRs grouped by repo

enum RepoShort {
    static let names = [
        "ss-eui-frontend": "eui-fe", "ss-eui-backend": "eui-be", "surveysparrow": "AppV1", "ss-analyze-backend": "analyze-be",
        "ss-integrations-backend": "integrations-be", "repl-scripts": "repl", "surveysparrow-db-models": "db-models",
        "surveysparrow-staging-config": "staging-config", "ss-eui-commons": "eui-commons",
    ]

    /// The repo's name without the owner (`ss-eui-frontend`), from the desk's `repo` or the PR URL.
    static func repo(_ pr: DeskPR) -> String {
        if let r = pr.ownerRepo?.split(separator: "/").last { return String(r) }
        return pr.repo?.split(separator: "/").last.map(String.init) ?? "repo"
    }

    static func short(_ repo: String) -> String { names[repo] ?? repo }

    /// `[(short name, [PR])]`, repos in first-seen order, PRs de-duplicated by number.
    static func grouped(_ prs: [DeskPR]) -> [(String, [DeskPR])] {
        var order: [String] = [], map: [String: [DeskPR]] = [:]
        for p in prs {
            let r = short(repo(p))
            if map[r] == nil { order.append(r); map[r] = [] }
            if !map[r]!.contains(where: { $0.num == p.num && p.num != nil }) { map[r]!.append(p) }
        }
        return order.map { ($0, map[$0]!) }
    }

    static func findURL(_ key: String) -> URL? {
        URL(string: "https://github.com/search?type=pullrequests&q=org%3Asurveysparrow+\(key)")
    }
}

// MARK: - Edits

extension DeskEdit {
    /// Put a ticket in `lane` by hand (nil: back to its Jira phase). `jira` is its Jira phase now.
    static func setFlowMove(_ data: Data, key: String, lane: FlowPhase?, jira: FlowPhase, now: Date = Date()) throws -> Data {
        var root = try DeskJSON.parse(data)
        var flow = root["flow"] ?? .object([])
        if case .object = flow {} else { flow = .object([]) }
        if let lane, lane != jira {
            flow[key] = .object([("lane", .string(lane.rawValue)), ("jira", .string(jira.rawValue)), ("at", .string(stamp(now)))])
        } else {
            flow[key] = nil
        }
        root["flow"] = flow
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }

    /// Drop moves Jira has overtaken. Returns the data unchanged when there's nothing to drop.
    static func pruneFlowMoves(_ data: Data, stale keys: Set<String>, now: Date = Date()) throws -> Data {
        guard !keys.isEmpty else { return data }
        var root = try DeskJSON.parse(data)
        guard var flow = root["flow"], case .object = flow else { return data }
        for k in keys { flow[k] = nil }
        root["flow"] = flow
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }
}

// MARK: - Page

struct FlowView: View {
    @ObservedObject private var desk = DeskStore.shared
    @AppStorage("flow.phase") private var selected = FlowPhase.review.rawValue
    @AppStorage("flow.kind") private var kindRaw = FlowKind.all.rawValue
    @State private var search = ""

    var body: some View {
        let all = FlowBoard.items(desk.snapshot)
        let kind = FlowKind(rawValue: kindRaw) ?? .all
        let items = all.filter { kind.includes($0.type) }
        let counts = FlowBoard.counts(items)
        let phase = FlowPhase(rawValue: selected) ?? .review
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let rows = items.filter { $0.phase == phase }.filter { q.isEmpty || matches($0, q) }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                kindPicker(all, kind: kind)
                strip(counts, total: items.count, selected: phase)
                HStack(spacing: Space.s) {
                    Text("\(rows.count) \(kind == .all ? "" : kind.title.lowercased() + " ")in \(phase.title)").font(.dsSmall).foregroundStyle(Theme.ink2)
                    Spacer()
                    TextField("Search key, title, status or PR", text: $search).textFieldStyle(.roundedBorder).frame(width: 260)
                }
                list(rows, phase: phase, filtered: !q.isEmpty)
                Text("Phases come from the Jira status. A move by hand holds until the ticket's Jira status changes phase. Done tickets leave the board; tickets still Open show only when they have a PR.")
                    .font(.dsSmall).foregroundStyle(Theme.ink3)
            }
            .padding(Space.xl)
            .frame(maxWidth: 1080, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.pane)
        .navigationTitle("Flow")
        .task { desk.start() }
        .onAppear { prune(all) }
        .onChange(of: all.map(\.jiraPhase)) { _, _ in prune(all) }
    }

    /// All · Bugs · Tasks & stories · Other, each with how many open tickets it holds; the phase counts follow it.
    private func kindPicker(_ all: [FlowItem], kind: FlowKind) -> some View {
        HStack(spacing: Space.xs) {
            ForEach(FlowKind.allCases) { k in
                let n = all.filter { k.includes($0.type) }.count
                let on = k == kind
                Button { kindRaw = k.rawValue } label: {
                    HStack(spacing: 5) {
                        Image(systemName: k.icon)
                        Text(k.title)
                        Text("\(n)").monospacedDigit().foregroundStyle(on ? Theme.ink : Theme.ink3)
                    }
                    .font(.dsSmall.weight(on ? .semibold : .regular))
                    .foregroundStyle(on ? Theme.ink : Theme.ink2)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(on ? Theme.accent.opacity(0.15) : Color.clear, in: Capsule())
                    .overlay(Capsule().strokeBorder(on ? Theme.accent.opacity(0.6) : Theme.sep))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(n == 0 && k != .all)
                .help(k == .bugs ? "Bug and Defect tickets only" : k == .dev ? "Tasks, stories, FE/BE development, sub-tasks, epics" : k == .other ? "Every other type (QA execution, merge conflict…)" : "Every open ticket")
            }
            Spacer()
        }
    }

    private func list(_ rows: [FlowItem], phase: FlowPhase, filtered: Bool) -> some View {
        DSCard {
            if rows.isEmpty {
                Text(filtered ? "Nothing in \(phase.title) matches." : "Nothing in \(phase.title).")
                    .font(.dsSmall).foregroundStyle(Theme.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.l).frame(height: Metric.rowRich)
            } else {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, item in
                    if i > 0 { Divider() }
                    FlowTicketRow(item: item)
                }
            }
        }
    }

    private func strip(_ counts: [FlowPhase: Int], total: Int, selected: FlowPhase) -> some View {
        HStack(spacing: Space.s) {
            ForEach(FlowPhase.allCases) { p in
                let on = p == selected
                Button { self.selected = p.rawValue } label: { PhaseTile(phase: p, count: counts[p] ?? 0, on: on) }
                .buttonStyle(.plain)
                .help("\(counts[p] ?? 0) of \(total) open tickets in \(p.title)")
            }
        }
    }

    private func matches(_ i: FlowItem, _ q: String) -> Bool {
        let prs = i.prs.map { "\(RepoShort.short(RepoShort.repo($0))) \(RepoShort.repo($0)) #\($0.num ?? "")" }.joined(separator: " ")
        return [i.key, i.title ?? "", i.jiraStatus ?? "", i.type ?? "", prs].joined(separator: " ").lowercased().contains(q)
    }

    private func prune(_ items: [FlowItem]) {
        let stale = Set(items.filter(\.staleMove).map(\.key))
        guard !stale.isEmpty else { return }
        DispatchQueue.main.async { _ = desk.write { try DeskEdit.pruneFlowMoves($0, stale: stale) } }
    }
}

private struct FlowTicketRow: View {
    let item: FlowItem
    @ObservedObject private var desk = DeskStore.shared

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: Space.s) {
                    TicketKeyLink(key: item.key, url: item.url)
                    if let s = item.jiraStatus { JiraPill(status: s) }
                    if let p = item.priority, ["urgent", "highest", "high", "critical"].contains(p.lowercased()) {
                        PriorityMark(priority: p, showLabel: true)
                    }
                    if let t = item.type, !t.isEmpty { Text(t).font(.dsSmall).foregroundStyle(Theme.ink3) }
                    if let u = item.updated, !u.isEmpty { Text("· updated \(u)").font(.dsSmall).foregroundStyle(Theme.ink3) }
                }
                Text(item.title ?? item.key).font(.dsBody.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
                prLine
                if let lane = item.activeMove {
                    Label("Moved here by hand\(item.move?.at.flatMap(parseISO).map { " · " + $0.formatted(.dateTime.day().month(.abbreviated).hour().minute()) } ?? "") · Jira: \(item.jiraPhase.title)",
                          systemImage: "hand.point.up.left")
                        .font(.dsSmall).foregroundStyle(Tag.orange.ink)
                        .help("Shown in \(lane.title) until its Jira status changes phase")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.xs) {
                if let prev = item.phase.previous {
                    Button { move(prev) } label: { Text("← \(prev.title)") }.buttonStyle(.dsSecondary)
                }
                if let next = item.phase.next {
                    Button { move(next) } label: { Text("\(next.title) →") }.buttonStyle(.dsPrimary)
                }
                if item.activeMove != nil {
                    Button("Back to Jira stage") { move(nil) }.buttonStyle(.dsPlain)
                        .help("Show it in \(item.jiraPhase.title) again, as Jira says")
                }
            }
            .controlSize(.small)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        .contextMenu {
            ForEach(FlowPhase.allCases.filter { $0 != item.phase }) { p in Button("Move to \(p.title)") { move(p) } }
            if item.activeMove != nil { Divider(); Button("Back to Jira stage") { move(nil) } }
        }
    }

    @ViewBuilder private var prLine: some View {
        let groups = RepoShort.grouped(item.prs)
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.pull").font(.dsSmall).foregroundStyle(Theme.ink3)
            if groups.isEmpty {
                if let u = RepoShort.findURL(item.key) {
                    Link("Find PR on GitHub ↗", destination: u).font(.dsSmall)
                }
            } else {
                ForEach(groups, id: \.0) { repo, prs in
                    HStack(spacing: 3) {
                        Text("\(repo):").font(.dsSmall).foregroundStyle(Theme.ink2)
                        ForEach(prs, id: \.self) { pr in
                            if let u = pr.url.flatMap(URL.init(string:)) {
                                Link("#\(pr.num ?? "?")", destination: u).font(.dsSmall)
                                    .help("\(RepoShort.repo(pr)) #\(pr.num ?? "") · \(pr.state ?? "")")
                            } else {
                                Text("#\(pr.num ?? "?")").font(.dsSmall).foregroundStyle(Theme.ink2)
                            }
                        }
                    }
                }
            }
        }
    }

    private func move(_ lane: FlowPhase?) {
        _ = desk.write { try DeskEdit.setFlowMove($0, key: item.key, lane: lane, jira: item.jiraPhase) }
    }
}

/// Ticket key that opens the ticket in Jira.
private struct TicketKeyLink: View {
    let key: String
    let url: String?
    var body: some View {
        let u = url.flatMap(URL.init(string:)) ?? jiraURL(key)
        if let u {
            Link(destination: u) { Text(verbatim: key).font(.dsCaption.monospaced().weight(.semibold)) }
                .help("Open \(key) in Jira")
        } else {
            Text(verbatim: key).font(.dsCaption.monospaced().weight(.semibold))
        }
    }
}

private struct PhaseTile: View {
    let phase: FlowPhase
    let count: Int
    let on: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 4) {
            Text("\(count)").font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(count == 0 ? Theme.ink3 : Theme.ink)
            Label(phase.title, systemImage: phase.icon).font(.dsSmall).lineLimit(1)
                .foregroundStyle(on ? phase.tag.ink : Theme.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.m).padding(.vertical, Space.s)
        .background(on ? phase.tag.fill : Theme.page, in: shape)
        .overlay(shape.strokeBorder(on ? phase.tag.ink.opacity(0.5) : Theme.sep))
        .contentShape(shape)
    }
}
