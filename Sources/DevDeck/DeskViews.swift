import AppKit
import SwiftUI

// The Desk section: releases, work items, todos, Jira backlog and bug test records, from
// `~/.config/devdeck/cutoff-desk.json`. Claude sessions keep that file current and it is the one source
// of truth for release membership, Jira info, PRs, branches and testing (effort / area / setup / fix note).
// DevDeck writes it for an explicit user edit (`DeskStore.moveTickets`, `setTesting`, manual releases) and
// from its own Jira / GitHub sync (DeskSync.swift, fields listed in DeskMerge.swift), always through
// `DeskStore.write`, which keeps the file's format.

// MARK: - Navigation

enum DeskNav {
    static let prefix = "desk:"
    static let releases = "desk:releases"
    static let work = "desk:work"
    static let todos = "desk:todos"
    static let backlog = "desk:backlog"
    static let bugs = "desk:bugs"
    static let flow = "desk:flow"
}

/// Detail pane for a `desk:` selection.
struct DeskDetail: View {
    let id: String
    @State private var addingRelease = false

    var body: some View {
        page
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if id == DeskNav.releases || id.hasPrefix(DeskNav.releasePrefix) {
                        Button { addingRelease = true } label: { Label("Add Release", systemImage: "calendar.badge.plus") }
                            .help("Add a release by hand (name, cutoff, release day)")
                    }
                    DeskSyncToolbar()
                }
            }
            .sheet(isPresented: $addingRelease) { ReleaseEditSheet(editing: nil) }
    }

    @ViewBuilder private var page: some View {
        switch id {
        case DeskNav.work: DeskWorkView()
        case DeskNav.todos: DeskTodosView()
        case DeskNav.backlog: DeskBacklogView()
        case DeskNav.bugs: BugPoolView().navigationTitle("Bug pool")
        case DeskNav.flow: FlowView()
        case _ where id.hasPrefix(DeskNav.collectionPrefix): CollectionPageView(id: String(id.dropFirst(DeskNav.collectionPrefix.count)))
        case _ where id.hasPrefix(DeskNav.releasePrefix): ReleasePageView(id: String(id.dropFirst(DeskNav.releasePrefix.count)))
        default:
            if let next = DeskStore.shared.nextCutoff { ReleasePageView(id: next.id) } else { DeskReleasesView() }
        }
    }
}

// MARK: - Model (all optional, so older or newer exports still decode)

struct DeskSnapshot: Decodable {
    var title: String?
    var exportedAt: String?
    var backlogAt: String?
    var releases: [DeskRelease]?
    var work: [DeskWork]?
    var todos: [DeskTodo]?
    var backlog: [DeskBacklogItem]?
    var testing: [String: DeskTest]?
    /// The user's own labels (Marks): their names and colours, in the order they were made.
    var markDefs: [DeskMarkDef]?
    /// Ticket key → ids of the marks on it.
    var marks: [String: [String]]?
    /// Task history: every status, commitment and progress update, oldest first (DailyLog.swift).
    var log: [DeskLogEntry]?
    /// Flow board: tickets moved to a phase by hand (Flow.swift).
    var flow: [String: FlowMove]?
}

struct DeskPR: Decodable, Hashable {
    var repo: String?
    var num: String?
    var state: String?
    var url: String?
    /// Release PRs only: Flock's verdict (`approved`, `reviewing`, `changes_requested`, `not_reviewed`).
    /// Hatch reports nothing on promotion PRs, so Claude sessions record it here.
    var flock: String?
    /// GitHub's review decision (`approved`, `changes_requested`, `review_required`); DevDeck's sync sets it.
    var review: String?

    /// `owner/repo`, from the PR URL (the desk's `repo` is usually the short name).
    var ownerRepo: String? {
        if let u = url.flatMap(URL.init(string:)), u.pathComponents.count >= 3 { return u.pathComponents[1] + "/" + u.pathComponents[2] }
        return repo.flatMap { $0.contains("/") ? $0 : nil }
    }
}

struct DeskCheck: Decodable, Hashable {
    var label: String?
    var ok: Bool?
    var detail: String?
}

struct DeskReleaseTicket: Decodable, Identifiable, Hashable {
    var key: String
    var title: String?
    var status: String?
    var jiraStatus: String?
    var branch: String?
    var notes: String?
    var url: String?
    var prs: [DeskPR]?               // the ticket PR(s), into the squad line
    var checks: [DeskCheck]?
    /// The squad line the ticket was merged into (`sse-squad-<squad>/<name>`).
    var squadLine: String?
    /// The promotion PR(s) from the squad line into this release branch: the ones that get announced.
    var releasePrs: [DeskPR]?
    var type: String?
    var priority: String?
    var labels: [String]?
    var fixVersions: [String]?
    var id: String { key }
}

struct DeskRelease: Decodable, Identifiable {
    var id: String
    var name: String?
    var cutoff: String?
    var release: String?
    var notes: String?
    var tickets: [DeskReleaseTicket]?
    /// "manual": added in DevDeck (Releases › Add Release); otherwise from Claude's calendar sync.
    var source: String?

    var isManual: Bool { source == "manual" }
    var cutoffDate: Date? { cutoff.flatMap(parseISO) }
    var releaseDate: Date? { release.flatMap(parseDay) }
}

struct DeskWork: Decodable, Identifiable {
    var id: String
    var title: String?
    var kind: String?
    var status: String?
    var notes: String?
    var tickets: [String]?
    var updatedAt: String?
    /// Ranked tickets with a one-line note each; a work item of kind "collection" uses these.
    var items: [DeskCollectionItem]?

    var isCollection: Bool { kind == "collection" }
}

struct DeskCollectionItem: Decodable, Hashable {
    var key: String
    var note: String?
    /// E / EM / M / MH / H; wins over the bug pool's effort for this list.
    var effort: String?
    /// Jira labels.
    var labels: [String]?
}

struct DeskTodo: Decodable, Identifiable {
    var id: String
    var text: String?
    var owner: String?
    var status: String?
    var workId: String?
    var tickets: [String]?
    var createdAt: String?
    var result: String?
    /// Commitment: the day it's promised for (YYYY-MM-DD), and to whom / what exactly (optional).
    var due: String?
    var commitment: String?
    /// Who or what it waits on (status waiting) or is blocked by (status blocked).
    var waitingOn: String?
    var blockedBy: String?
    /// Status deferred: the day to pick it up again (YYYY-MM-DD).
    var deferredTo: String?
    var updatedAt: String?
    var doneAt: String?
    /// Hidden from the Helpers sidebar; its history stays.
    var archived: Bool?
}

struct DeskBacklogItem: Decodable, Identifiable {
    var key: String
    var title: String?
    var jiraStatus: String?
    var priority: String?
    var type: String?
    var updated: String?
    var url: String?
    var prs: [DeskPR]?
    var labels: [String]?
    var fixVersions: [String]?
    var id: String { key }
}

struct DeskTest: Decodable {
    var area: String?
    var effort: String?
    var setup: String?
    var fix: String?
    var fixNote: String?
    /// Where the fix lives: `FE`, `BE` or `Both`. Optional; the pool works it out from PR repos when unset.
    var stack: String?
}

/// One bug on the Bugs page: test record joined with the ticket's Jira info.
struct DeskBug: Identifiable {
    var key: String
    var title: String?
    var jiraStatus: String?
    var priority: String?
    var url: String?
    var test: DeskTest
    var id: String { key }
}

/// Test effort, easiest first.
enum Effort: String, CaseIterable {
    case E, EM, M, MH, H
    var label: String { ["E": "Easy", "EM": "E–M", "M": "Medium", "MH": "M–H", "H": "Hard"][rawValue]! }
    var help: String {
        ["E": "Easy to test", "EM": "Easy to medium", "M": "Medium", "MH": "Medium to hard", "H": "Hard to test"][rawValue]!
    }
    var tag: Tag {
        switch self {
        case .E: .green
        case .EM: .blue
        case .M: .grey
        case .MH: .orange
        case .H: .red
        }
    }
    var order: Int { Self.allCases.firstIndex(of: self)! }
}

func parseISO(_ s: String) -> Date? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

func parseDay(_ s: String) -> Date? {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f.date(from: String(s.prefix(10)))
}

// MARK: - Store

@MainActor
final class DeskStore: ObservableObject {
    static let shared = DeskStore()

    @Published private(set) var snapshot: DeskSnapshot?
    @Published private(set) var error: String?
    private var watcher: DispatchSourceFileSystemObject?
    /// The bytes last decoded: the folder watcher fires for every write (ours included), and re-publishing
    /// an unchanged snapshot redraws every table, closing popovers and dropping focus.
    private var loadedData: Data?

    nonisolated static let fileURL: URL = {
        if let p = ProcessInfo.processInfo.environment["DEVDECK_DESK_FILE"] { return URL(fileURLWithPath: p) }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".config/devdeck/cutoff-desk.json")
    }()

    var releases: [DeskRelease] { snapshot?.releases ?? [] }
    var work: [DeskWork] { snapshot?.work ?? [] }
    var collections: [DeskWork] { work.filter { $0.isCollection && $0.status != "done" } }
    var todos: [DeskTodo] { snapshot?.todos ?? [] }
    var log: [DeskLogEntry] { snapshot?.log ?? [] }
    var backlog: [DeskBacklogItem] { snapshot?.backlog ?? [] }
    var testing: [String: DeskTest] { snapshot?.testing ?? [:] }
    var markDefs: [DeskMarkDef] { snapshot?.markDefs ?? [] }
    /// The marks on a ticket, in the order the marks were made (unknown ids are skipped).
    func marks(of key: String) -> [DeskMarkDef] {
        let ids = Set(snapshot?.marks?[key] ?? [])
        return ids.isEmpty ? [] : markDefs.filter { ids.contains($0.id) }
    }

    /// Reads the file now and re-reads it whenever something in its folder changes (no polling).
    func start() {
        if snapshot == nil { load() }
        guard watcher == nil else { return }
        // The folder must exist to be watched; a new install has none until the first sync.
        try? FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(Self.fileURL.deletingLastPathComponent().path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in Task { @MainActor in self?.load() } }
        src.setCancelHandler { close(fd) }
        src.resume()
        watcher = src
    }

    func load() {
        guard let data = try? Data(contentsOf: Self.fileURL) else {
            snapshot = nil
            error = nil   // no file yet: pages explain how to get one
            return
        }
        if data == loadedData, snapshot != nil { return }
        do {
            snapshot = try JSONDecoder().decode(DeskSnapshot.self, from: data)
            loadedData = data
            error = nil
            PlateStore.shared.followDesk(self)
        } catch {
            self.error = "Couldn't read cutoff-desk.json: \(error.localizedDescription)"
        }
    }

    /// Title / Jira status / priority / link for a ticket key, from the backlog or a release.
    func info(_ key: String) -> (title: String?, status: String?, priority: String?, url: String?) {
        if let b = backlog.first(where: { $0.key == key }) { return (b.title, b.jiraStatus, b.priority, b.url) }
        for r in releases {
            if let t = r.tickets?.first(where: { $0.key == key }) { return (t.title, t.jiraStatus, t.priority, t.url) }
        }
        return (nil, nil, nil, nil)
    }

    /// The release a ticket is tracked in. The only answer to "which release is this in?": the plate,
    /// bug pool, release pages and notifications all ask here.
    func release(of key: String) -> DeskRelease? {
        releases.first { $0.tickets?.contains { $0.key == key } ?? false }
    }

    /// Tickets fixed together: release tickets that share a PR (repo + number) or a branch, joined
    /// transitively, in the order given. One fix, one pipeline: pages show such a group as one.
    func fixGroups(_ tickets: [DeskReleaseTicket]) -> [[DeskReleaseTicket]] {
        func ids(_ t: DeskReleaseTicket) -> Set<String> {
            var s = Set((t.prs ?? []).compactMap { p in p.num.map { "\(p.repo ?? "")#\($0)" } })
            if let b = t.branch, !b.isEmpty { s.insert("branch:" + b) }
            return s
        }
        var groups: [(ids: Set<String>, tickets: [DeskReleaseTicket])] = []
        for t in tickets {
            var mine = ids(t)
            var members = [t]
            var first: Int?
            for i in groups.indices.reversed() where !groups[i].ids.isDisjoint(with: mine) {
                mine.formUnion(groups[i].ids)
                members = groups[i].tickets + members
                groups.remove(at: i)
                first = i
            }
            groups.insert((mine, members), at: first ?? groups.count)
        }
        return groups.map { g in tickets.filter { t in g.tickets.contains { $0.key == t.key } } }
    }

    /// The release tickets fixed together with `key` (itself included); just `key`'s ticket when alone.
    func fixedTogether(with key: String) -> [DeskReleaseTicket] {
        guard let r = release(of: key) else { return releaseTicket(key).map { [$0] } ?? [] }
        return fixGroups(r.tickets ?? []).first { $0.contains { $0.key == key } } ?? []
    }

    func releaseTicket(_ key: String) -> DeskReleaseTicket? {
        releases.lazy.compactMap { $0.tickets?.first { $0.key == key } }.first
    }

    /// Tickets in releases whose cutoff hasn't passed (by more than a day): these are always on the plate.
    var liveReleaseTickets: [(release: DeskRelease, ticket: DeskReleaseTicket)] {
        upcomingReleases.flatMap { r in (r.tickets ?? []).map { (r, $0) } }
    }

    // MARK: Writes (explicit user edits only)

    /// Puts `keys` in release `target` (nil: out of every release) in the desk file.
    @discardableResult
    func moveTickets(_ keys: [String], to target: String?) -> Bool {
        let keys = keys.filter { release(of: $0)?.id != target }
        guard !keys.isEmpty else { return true }
        return write { data in
            try DeskEdit.moveTickets(data, keys: keys, to: target) { k in
                let i = self.info(k)
                return .init(title: i.title, jiraStatus: i.status, url: i.url)
            }
        }
    }

    /// Sets one field (`effort`, `area`, `setup`, `fixNote`) of the keys' testing records; nil or "" clears it.
    @discardableResult
    func setTesting(_ keys: [String], field: String, value: String?) -> Bool {
        let v = value?.isEmpty == true ? nil : value
        return write { try DeskEdit.setTesting($0, keys: keys, field: field, value: v) }
    }

    /// Puts mark `id` on every key (`on`), or takes it off.
    @discardableResult
    func setMark(_ id: String, on: Bool, keys: [String]) -> Bool {
        write { try DeskEdit.setMark($0, id: id, on: on, keys: keys) }
    }

    /// Makes a new mark and returns its id (nil if the desk file couldn't be written).
    func createMark(name: String, color: String) -> String? {
        let id = "m-" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) + String(UUID().uuidString.prefix(4)).lowercased()
        return write({ try DeskEdit.saveMarkDef($0, id: id, name: name, color: color) }) ? id : nil
    }

    @discardableResult
    func updateMark(_ id: String, name: String? = nil, color: String? = nil) -> Bool {
        guard let def = markDefs.first(where: { $0.id == id }) else { return false }
        return write { try DeskEdit.saveMarkDef($0, id: id, name: name ?? def.name, color: color ?? def.color ?? "grey") }
    }

    /// Deletes a mark and takes it off every ticket.
    @discardableResult
    func deleteMark(_ id: String) -> Bool {
        write { try DeskEdit.deleteMarkDef($0, id: id) }
    }

    /// Adds a release by hand, or changes the dates of one added in the app.
    @discardableResult
    func saveRelease(name: String, cutoff: Date, releaseDay: String, editing: String? = nil) -> Bool {
        write(allowCreate: true) { try DeskMerge.saveRelease($0, name: name, cutoff: cutoff, releaseDay: releaseDay, editing: editing) }
    }

    @discardableResult
    func deleteRelease(_ id: String) -> Bool {
        write { try DeskMerge.deleteRelease($0, id: id) }
    }

    /// Re-reads the file (a Claude session may have just written it), applies the edit, writes
    /// `cutoff-desk.json.tmp` and renames it over the file; skips the write when the edit changes nothing.
    /// With `allowCreate` a missing file is created (the edit gets nil). Never during snapshots.
    @discardableResult
    func write(_ edit: (Data) throws -> Data) -> Bool {
        write(allowCreate: false) { data in
            guard let data else { throw CocoaError(.fileReadNoSuchFile) }
            return try edit(data)
        }
    }

    @discardableResult
    func write(allowCreate: Bool, _ edit: (Data?) throws -> Data) -> Bool {
        guard ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil else { return false }
        do {
            let exists = FileManager.default.fileExists(atPath: Self.fileURL.path)
            let data = exists ? try Data(contentsOf: Self.fileURL) : nil
            if !exists, !allowCreate { throw CocoaError(.fileReadNoSuchFile) }
            let out = try edit(data)
            if out == data { return true }
            try FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let tmp = Self.fileURL.appendingPathExtension("tmp")
            try out.write(to: tmp)
            guard rename(tmp.path, Self.fileURL.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            load()
            return true
        } catch {
            self.error = "Couldn't update cutoff-desk.json: \(error.localizedDescription)"
            return false
        }
    }

    var bugs: [DeskBug] {
        testing.map { key, t in
            let i = info(key)
            return DeskBug(key: key, title: i.title, jiraStatus: i.status, priority: i.priority, url: i.url, test: t)
        }
    }

    /// The next cutoff that hasn't passed (placeholder years far ahead still count; they sort last).
    var nextCutoff: DeskRelease? {
        releases.filter { ($0.cutoffDate ?? .distantPast) > Date() }.min { ($0.cutoffDate ?? .distantFuture) < ($1.cutoffDate ?? .distantFuture) }
    }

    /// When the desk was last known current: the file's `exportedAt`, or a later sync that found nothing to change
    /// (those don't rewrite the file).
    var exportedAt: Date? {
        let file = snapshot?.exportedAt.flatMap(parseISO)
        let synced = [DeskSync.shared.jira.at, DeskSync.shared.github.at].compactMap { $0 }.max()
        return [file, synced].compactMap { $0 }.max()
    }
}

// MARK: - Filters (Linear-style: "Filter" menu → "<field> is <values> ×" pills)

struct FilterDim<T> {
    let id: String
    let title: String
    let icon: String
    let value: (T) -> String
    /// Fixed value order; values not listed sort alphabetically after.
    var order: [String] = []
    var label: (String) -> String = { $0 }

    func options(_ items: [T]) -> [String] {
        let present = Set(items.map(value)).subtracting([""])
        return order.filter(present.contains) + present.subtracting(order).sorted()
    }
}

typealias FilterSet = [String: Set<String>]

/// Active filters per page, kept across launches in UserDefaults as JSON.
enum FilterStore {
    static func decode(_ s: String) -> FilterSet {
        let raw = (try? JSONDecoder().decode([String: [String]].self, from: Data(s.utf8))) ?? [:]
        return raw.filter { !$0.value.isEmpty }.mapValues(Set.init)
    }

    static func encode(_ f: FilterSet) -> String {
        let raw = f.filter { !$0.value.isEmpty }.mapValues { $0.sorted() }
        return (try? String(data: JSONEncoder().encode(raw), encoding: .utf8)) ?? "{}"
    }

    static func apply<T>(_ items: [T], _ dims: [FilterDim<T>], _ f: FilterSet) -> [T] {
        items.filter { item in
            dims.allSatisfy { d in f[d.id].map { $0.contains(d.value(item)) } ?? true }
        }
    }
}

struct DeskFilterBar<T>: View {
    let items: [T]
    let dims: [FilterDim<T>]
    @Binding var stored: String
    /// When set, quick difficulty toggles (with counts) follow the Filter menu.
    var effort: ((T) -> String)? = nil

    private var filters: FilterSet { FilterStore.decode(stored) }

    private func toggle(_ dim: String, _ v: String) {
        var f = filters
        var s = f[dim] ?? []
        if s.contains(v) { s.remove(v) } else { s.insert(v) }
        f[dim] = s
        stored = FilterStore.encode(f)
    }

    var body: some View {
        let f = filters
        HStack(spacing: 6) {
            Menu {
                ForEach(Array(dims.enumerated()), id: \.offset) { _, d in
                    let opts = d.options(items)
                    if !opts.isEmpty {
                        Menu {
                            ForEach(opts, id: \.self) { v in
                                let n = items.filter { d.value($0) == v }.count
                                Toggle(isOn: Binding(get: { f[d.id]?.contains(v) ?? false }, set: { _ in toggle(d.id, v) })) {
                                    Text("\(d.label(v))  (\(n))")
                                }
                            }
                        } label: {
                            Label(d.title + (f[d.id].map { " · \($0.count)" } ?? ""), systemImage: d.icon)
                        }
                    }
                }
            } label: {
                Label("Filter", systemImage: "line.3.horizontal.decrease")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Add a filter")

            ForEach(Array(dims.enumerated()), id: \.offset) { _, d in
                if let sel = f[d.id] {
                    FilterPill(title: d.title, icon: d.icon, isEffort: d.id == "effort",
                               values: d.options(items).filter(sel.contains), label: d.label) {
                        var all = f; all[d.id] = nil; stored = FilterStore.encode(all)
                    }
                }
            }

            if let effort {
                Divider().frame(height: 16).padding(.horizontal, 2)
                ForEach(Effort.allCases, id: \.self) { e in
                    let n = items.filter { effort($0) == e.rawValue }.count
                    let on = f["effort"]?.contains(e.rawValue) ?? false
                    Button { toggle("effort", e.rawValue) } label: {
                        HStack(spacing: 5) {
                            EffortPill(effort: e)
                            Text(verbatim: "\(n)").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
                        }
                        .padding(.horizontal, 5).frame(height: 24)
                        .background(on ? Theme.fill : .clear, in: .rect(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? Theme.ink3 : Theme.fill))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Difficulty: \(e.help)")
                    .disabled(n == 0)
                }
            }

            if !f.isEmpty {
                Button("Clear") { stored = "{}" }.buttonStyle(.link).font(.system(size: 12))
            }
            Spacer(minLength: 0)
        }
    }
}

/// "Difficulty | is any of | Easy, Medium | ×"
private struct FilterPill: View {
    let title: String
    let icon: String
    let isEffort: Bool
    let values: [String]
    let label: (String) -> String
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Label(title, systemImage: icon).font(.system(size: 12, weight: .medium)).padding(.horizontal, 7)
            Divider()
            Text(values.count > 1 ? "is any of" : "is").foregroundStyle(Theme.ink2).padding(.horizontal, 7)
            Divider()
            Group {
                if isEffort {
                    HStack(spacing: 3) { ForEach(values, id: \.self) { v in if let e = Effort(rawValue: v) { EffortPill(effort: e) } } }
                } else {
                    Text(values.count > 2 ? "\(values.count) values" : values.map(label).joined(separator: ", ")).lineLimit(1)
                }
            }
            .padding(.horizontal, 7)
            Divider()
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 22, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Theme.ink2).help("Remove \(title) filter")
        }
        .font(.system(size: 12)).foregroundStyle(Theme.ink)
        .frame(height: 24)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.fill))
    }
}

// MARK: - Shared page chrome and pieces

/// Page layout for every Desk page: error banner, optional filter bar, scrolling content,
/// "synced N ago" subtitle, search, Reload / Show File.
private struct DeskPage<Bar: View, Content: View>: View {
    @ObservedObject private var desk = DeskStore.shared
    let title: String
    let subtitle: String
    @Binding var search: String
    let isEmpty: Bool
    /// Shown instead of "Nothing matches" when the page has no items at all.
    var none: String? = nil
    @ViewBuilder let bar: Bar
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            if let err = desk.error {
                HStack(spacing: 8) { StatusGlyph(kind: .partial, size: 8); Text(err) }
                    .font(.system(size: 12)).padding(.horizontal, 20).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading).background(Tag.orange.fill)
            }
            if desk.snapshot == nil {
                DeskEmptyState()
            } else {
                bar.padding(.horizontal, 20).padding(.vertical, 10)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if isEmpty, let none {
                            EmptyStateView(systemImage: "tray", title: "Nothing here yet", message: none)
                        } else if isEmpty {
                            VStack(spacing: 6) {
                                Text("Nothing matches").font(.system(size: 13, weight: .semibold))
                                Text("Remove a filter or clear the search.").font(.system(size: 12)).foregroundStyle(Theme.ink2)
                            }
                            .frame(maxWidth: .infinity).padding(.top, 60)
                        }
                        content
                    }
                    .padding(.horizontal, 20).padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(Theme.window)
        .navigationTitle(title)
        .navigationSubtitle([subtitle, desk.exportedAt.map { "synced " + $0.formatted(.relative(presentation: .named)) }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
        .searchable(text: $search, placement: .toolbar, prompt: "Search")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { desk.load() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                    .help("Re-read ~/.config/devdeck/cutoff-desk.json")
                Button { NSWorkspace.shared.activateFileViewerSelecting([DeskStore.fileURL]) } label: {
                    Label("Show File", systemImage: "doc.text.magnifyingglass")
                }
                .help("Show the snapshot file in Finder")
            }
        }
        .task { desk.start() }
    }
}

private struct DeskEmptyState: View {
    /// What to say when the desk exists but this page has nothing (nil: the "no desk yet" setup hint).
    var whenDesk: String? = nil
    @ObservedObject private var desk = DeskStore.shared

    var body: some View {
        if let whenDesk, desk.snapshot != nil {
            EmptyStateView(systemImage: "tray", title: "Nothing here yet", message: whenDesk).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            setup
        }
    }

    private var setup: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray").font(.largeTitle).foregroundStyle(.secondary)
            Text("No desk yet").font(.system(size: 13, weight: .semibold))
            Text("Sync fetches your Jira issues and GitHub PRs into ~/.config/devdeck/cutoff-desk.json. Set up Jira in Settings › Desk sync first. A Claude session with the desk skill can add the release calendar and collections.")
                .font(.system(size: 12)).foregroundStyle(Theme.ink2).multilineTextAlignment(.center).frame(maxWidth: 380)
            Button("Sync Now") { Task { await DeskSync.shared.sync() } }.buttonStyle(.dsPrimary).padding(.top, 4)
                .disabled(DeskSync.shared.running)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct GroupHeader: View {
    let title: String
    let count: Int
    var detail: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
            Text(verbatim: "\(count)").font(.system(size: 11)).foregroundStyle(Theme.ink3)
            if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(Theme.ink2) }
        }
    }
}

struct EffortPill: View {
    let effort: Effort
    var body: some View { Pill(text: effort.label, tag: effort.tag).help("Test effort: \(effort.help)") }
}

private struct PriorityGlyph: View {
    let priority: String?
    var body: some View {
        Group {
            switch priority {
            case "Urgent": Image(systemName: "exclamationmark.square.fill").foregroundStyle(Tag.red.ink)
            case "High": Image(systemName: "chart.bar.fill").foregroundStyle(Theme.ink)
            case "Medium": Image(systemName: "chart.bar").foregroundStyle(Theme.ink2)
            case "Low": Image(systemName: "chart.bar").foregroundStyle(Theme.ink3)
            default: Image(systemName: "minus").foregroundStyle(Theme.ink3)
            }
        }
        .frame(width: 14)
        .help(priority ?? "No priority")
    }
}

private struct KeyText: View {
    let key_: String
    var body: some View {
        Text(verbatim: key_).copyable(key_).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink3).fixedSize()
    }
}

private struct FixGlyph: View {
    let fix: String?
    var body: some View {
        Group {
            switch fix {
            case "ok": Image(systemName: "checkmark.circle.fill").foregroundStyle(Tag.green.ink).help("Fixed")
            case "part": Image(systemName: "circle.lefthalf.filled").foregroundStyle(Tag.orange.ink).help("PR open")
            default: Image(systemName: "circle").foregroundStyle(Theme.ink3).help("No fix yet")
            }
        }
        .frame(width: 16)
    }
}

private struct PRChip: View {
    let pr: DeskPR
    var body: some View {
        let tag: Tag = pr.state == "merged" ? .green : pr.state == "open" ? .blue : .grey
        Button { openURL(pr.url) } label: {
            Text(verbatim: "\(repoAbbrev(pr.repo))#\(pr.num ?? "?")").font(.system(size: 11, weight: .medium))
                .foregroundStyle(tag.ink).padding(.horizontal, 5).frame(height: 18)
                .background(tag.fill, in: .rect(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help("\(pr.repo ?? "") #\(pr.num ?? "") · \(pr.state ?? "")")
    }
}

func repoAbbrev(_ r: String?) -> String {
    switch r {
    case "surveysparrow": "ss"
    case "ss-eui-frontend": "ssf"
    case "ss-eui-backend": "ssb"
    default: (r ?? "").replacingOccurrences(of: "ss-", with: "").replacingOccurrences(of: "-backend", with: "")
    }
}

/// A table row that highlights on hover and opens the ticket on click.
private struct HoverRow<Content: View>: View {
    var url: String?
    var help: String = ""
    var key_: String? = nil
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.horizontal, 12).frame(minHeight: 40)
            .background(hovering ? Theme.fill.opacity(0.6) : .clear)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .textSelection(.disabled)   // selectable text would swallow the row's click
            .onTapGesture { openURL(url) }
            .help(help)
            .contextMenu {
                Button("Open in Jira") { openURL(url) }.disabled(url == nil)
                if let key_ {
                    Button("Copy Key") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(key_, forType: .string) }
                }
            }
    }
}

private func matches(_ q: String, _ parts: String?...) -> Bool {
    let q = q.trimmingCharacters(in: .whitespaces).lowercased()
    return q.isEmpty || parts.compactMap { $0 }.joined(separator: " ").lowercased().contains(q)
}

func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

private func effortOrder(_ e: String?) -> Int { Effort(rawValue: e ?? "")?.order ?? 9 }

// MARK: - Releases

struct DeskReleasesView: View {
    @ObservedObject private var desk = DeskStore.shared
    private let store = Nav()
    @State private var search = ""
    @State private var adding = false

    var body: some View {
        let now = Date()
        let all = desk.releases.sorted { ($0.cutoffDate ?? .distantFuture) < ($1.cutoffDate ?? .distantFuture) }
        let upcoming = all.filter { ($0.releaseDate ?? .distantFuture) >= Calendar.current.startOfDay(for: now) }
        let shipped = all.filter { !upcoming.map(\.id).contains($0.id) }.reversed()
        let tickets = desk.releases.reduce(0) { $0 + ($1.tickets?.count ?? 0) }
        DeskPage(title: "Releases", subtitle: "\(upcoming.count) upcoming · \(tickets) tickets tracked", search: $search, isEmpty: false) {
            HStack(spacing: 8) {
                if let next = desk.nextCutoff, let c = next.cutoffDate {
                    Image(systemName: "timer").foregroundStyle(Tag.orange.ink)
                    Text("Next cutoff: ").foregroundStyle(Theme.ink2) + Text(next.name ?? next.id).bold()
                        + Text(" · ").foregroundStyle(Theme.ink3) + Text(c, style: .relative).foregroundStyle(Tag.orange.ink)
                        + Text(" · \(c.formatted(.dateTime.weekday().day().month().hour().minute()))").foregroundStyle(Theme.ink2)
                }
                Spacer()
            }
            .font(.system(size: 12))
        } content: {
            if all.isEmpty {
                EmptyStateView(systemImage: "calendar", title: "No releases yet",
                               message: "Add your team's next release by hand, or let a Claude session with the desk skill bring the release calendar (README › Claude, optional).",
                               actionTitle: "Add Release") { adding = true }
                    .sheet(isPresented: $adding) { ReleaseEditSheet(editing: nil) }
            }
            ForEach(upcoming) { r in ReleaseCard(release: r, search: search, now: now).contentShape(Rectangle())
                .textSelection(.disabled)   // selectable text would swallow the row's click
                .onTapGesture { store.selectedActionID = DeskNav.release(r.id) } }
            if !shipped.isEmpty {
                Text("Shipped").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2).padding(.top, 6)
                ForEach(Array(shipped)) { ReleaseCard(release: $0, search: search, now: now).opacity(0.7) }
            }
        }
    }
}

private struct ReleaseCard: View {
    let release: DeskRelease
    let search: String
    let now: Date

    var body: some View {
        let tickets = (release.tickets ?? []).filter { matches(search, $0.key, $0.title, $0.branch) }
        let cutoffPassed = (release.cutoffDate ?? .distantFuture) < now
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(verbatim: release.name ?? release.id).copyable(release.name ?? release.id).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.ink)
                if let c = release.cutoffDate {
                    Pill(text: cutoffPassed ? "Cutoff passed" : "Cutoff " + c.formatted(.relative(presentation: .named)),
                         tag: cutoffPassed ? .grey : (c.timeIntervalSince(now) < 86_400 ? .orange : .blue))
                        .help("Merge cutoff: \(c.formatted(date: .complete, time: .shortened))")
                }
                if let r = release.releaseDate {
                    Text("Release \(r.formatted(.dateTime.weekday(.abbreviated).day().month()))").font(.system(size: 11)).foregroundStyle(Theme.ink2)
                }
                Spacer()
                Text(verbatim: plural(release.tickets?.count ?? 0, "ticket")).font(.system(size: 11)).foregroundStyle(Theme.ink3)
            }
            if let n = release.notes, !n.isEmpty {
                Text(n).font(.system(size: 11)).foregroundStyle(Theme.ink3).lineLimit(2).textSelection(.enabled)
            }
            if !tickets.isEmpty {
                HatchTable {
                    ForEach(Array(tickets.enumerated()), id: \.element.id) { n, t in
                        if n > 0 { Divider() }
                        ReleaseTicketRow(ticket: t)
                    }
                }
            }
        }
    }
}

private struct ReleaseTicketRow: View {
    let ticket: DeskReleaseTicket

    var body: some View {
        let checks = ticket.checks ?? []
        let passed = checks.filter { $0.ok == true }.count
        let failing = checks.filter { $0.ok != true }.compactMap(\.label)
        HoverRow(url: ticket.url, help: ([ticket.notes] + checks.map { "\($0.ok == true ? "✓" : "✗") \($0.label ?? "")\($0.detail.map { " — \($0)" } ?? "")" })
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"), key_: ticket.key) {
            VStack(alignment: .leading, spacing: 2) {
                Text(ticket.title ?? ticketTitle(ticket.key)).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                HStack(spacing: 6) {
                    KeyText(key_: ticket.key)
                    Text(verbatim: ticket.branch ?? "").copyable(ticket.branch).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink3).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 3) { ForEach((ticket.prs ?? []).prefix(3), id: \.self) { PRChip(pr: $0) } }
            if let s = ticket.jiraStatus { Pill(text: s, tag: jiraTag(s)) }
            if !checks.isEmpty {
                Pill(text: "Gate \(passed)/\(checks.count)", tag: passed == checks.count ? .green : .orange)
                    .help(failing.isEmpty ? "All release gate checks pass" : "Failing: " + failing.joined(separator: ", "))
            }
        }
    }
}

// MARK: - Work

struct DeskWorkView: View {
    @ObservedObject private var desk = DeskStore.shared
    @AppStorage("deskFilters.work") private var stored = "{}"
    @State private var search = ""

    private let dims: [FilterDim<DeskWork>] = [
        FilterDim(id: "status", title: "Status", icon: "circle.dashed", value: { $0.status ?? "" }, order: ["active", "paused", "done"], label: { $0.capitalized }),
        FilterDim(id: "kind", title: "Kind", icon: "square.stack.3d.up", value: { $0.kind ?? "" }, order: ["feature", "bug", "task", "chore", "other"], label: { $0.capitalized }),
    ]

    var body: some View {
        let all = desk.work.sorted { ($0.status == "active" ? 0 : 1, $1.updatedAt ?? "") < ($1.status == "active" ? 0 : 1, $0.updatedAt ?? "") }
        let shown = FilterStore.apply(all, dims, FilterStore.decode(stored)).filter { matches(search, $0.title, $0.notes, ($0.tickets ?? []).joined(separator: " ")) }
        DeskPage(title: "Work", subtitle: "\(all.filter { $0.status == "active" }.count) active", search: $search, isEmpty: shown.isEmpty,
                 none: all.isEmpty ? "Work items come from a Claude session with the desk skill (optional): ask it to track a feature across tickets." : nil) {
            DeskFilterBar(items: all, dims: dims, stored: $stored)
        } content: {
            ForEach(shown) { WorkCard(work: $0) }
        }
    }
}

private struct WorkCard: View {
    @ObservedObject private var desk = DeskStore.shared
    let work: DeskWork
    /// Long ticket lists start collapsed so the page stays scannable.
    @State private var open: Bool

    init(work: DeskWork) {
        self.work = work
        _open = State(initialValue: (work.tickets?.count ?? 0) <= 8)
    }

    var body: some View {
        let todos = desk.todos.filter { $0.workId == work.id }
        let openTodos = todos.filter { $0.status != "done" }
        let keys = (work.tickets ?? []).sorted { effortOrder(desk.testing[$0]?.effort) < effortOrder(desk.testing[$1]?.effort) }
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy(duration: 0.15)) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.ink3)
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text(work.title ?? work.id).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    if let k = work.kind { Pill(text: k.capitalized, tag: k == "bug" ? .red : k == "feature" ? .blue : .grey) }
                    if let s = work.status, s != "active" { Pill(text: s.capitalized) }
                    Spacer()
                    Text(verbatim: "\(plural(keys.count, "ticket")) · \(plural(openTodos.count, "open todo"))").font(.system(size: 11)).foregroundStyle(Theme.ink3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                if let n = work.notes, !n.isEmpty {
                    Text(n).font(.system(size: 12)).foregroundStyle(Theme.ink2).textSelection(.enabled)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.group, in: .rect(cornerRadius: 6))
                }
                if !keys.isEmpty {
                    HatchTable {
                        ForEach(Array(keys.enumerated()), id: \.element) { n, k in
                            if n > 0 { Divider() }
                            WorkTicketRow(key: k)
                        }
                    }
                }
                if !todos.isEmpty {
                    HatchTable {
                        ForEach(Array(todos.enumerated()), id: \.element.id) { n, t in
                            if n > 0 { Divider() }
                            TodoRow(todo: t, showWork: false)
                        }
                    }
                }
            }
        }
        .padding(.bottom, 4)
    }
}

private struct WorkTicketRow: View {
    @ObservedObject private var desk = DeskStore.shared
    let key: String

    var body: some View {
        let i = desk.info(key)
        let t = desk.testing[key]
        HoverRow(url: i.url ?? "", help: [i.title, t?.setup.map { "Needs: \($0)" }, t?.fixNote].compactMap { $0 }.joined(separator: "\n"), key_: key) {
            PriorityGlyph(priority: i.priority)
            VStack(alignment: .leading, spacing: 2) {
                Text(ticketTitle(key)).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                HStack(spacing: 6) {
                    KeyText(key_: key)
                    if let r = desk.release(of: key) {
                        Text(verbatim: r.name ?? r.id).copyable(r.name ?? r.id).font(.system(size: 11, design: .monospaced)).foregroundStyle(Tag.blue.ink)
                    } else if let a = t?.area {
                        Text(a).font(.system(size: 11)).foregroundStyle(Theme.ink3)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let s = i.status { Pill(text: s, tag: jiraTag(s)) }
            if let t {
                FixGlyph(fix: t.fix)
                if let e = Effort(rawValue: t.effort ?? "") { EffortPill(effort: e).frame(width: 64, alignment: .leading) }
            }
        }
    }
}

// MARK: - Todos

/// One todo as a table row, with sortable values.
struct TodoRowModel: Identifiable {
    let todo: DeskTodo
    let workTitle: String
    var id: String { todo.id }
    var text: String { todo.text ?? "" }
    var statusSort: Int { TaskState(rawValue: todo.status ?? "open")?.order ?? 2 }
    var owner: String { todo.owner == "claude" ? "Claude" : "Me" }
    var ticketsText: String { (todo.tickets ?? []).joined(separator: " ") }
    var created: String { todo.createdAt ?? "" }
}

struct DeskTodosView: View {
    @ObservedObject private var desk = DeskStore.shared
    @AppStorage("deskFilters.todos") private var stored = "{\"status\":[\"blocked\",\"doing\",\"open\",\"waiting\",\"deferred\"]}"
    @State private var selection = Set<String>()

    private var dims: [FilterDim<DeskTodo>] {
        let work = Dictionary(uniqueKeysWithValues: desk.work.map { ($0.id, $0.title ?? $0.id) })
        return [
            FilterDim(id: "status", title: "Status", icon: "circle.dashed", value: { $0.status ?? "open" }, order: TaskState.allCases.map(\.rawValue), label: { $0.capitalized }),
            FilterDim(id: "owner", title: "Owner", icon: "person", value: { $0.owner ?? "me" }, order: ["me", "claude"], label: { $0 == "me" ? "Me" : "Claude" }),
            FilterDim(id: "work", title: "Work item", icon: "square.stack.3d.up", value: { $0.workId ?? "none" }, label: { work[$0] ?? "No work item" }),
        ]
    }

    static let sortKeys: [SortKey<TodoRowModel>] = [
        SortKey("status", "Status", \TodoRowModel.statusSort), SortKey("text", "Todo", \TodoRowModel.text),
        SortKey("tickets", "Tickets", \TodoRowModel.ticketsText), SortKey("owner", "Owner", \TodoRowModel.owner),
        SortKey("work", "Work item", \TodoRowModel.workTitle), SortKey("created", "Created", \TodoRowModel.created),
    ]

    var body: some View {
        let all = desk.todos
        let work = Dictionary(uniqueKeysWithValues: desk.work.map { ($0.id, $0.title ?? $0.id) })
        let rows = FilterStore.apply(all, dims, FilterStore.decode(stored)).map { TodoRowModel(todo: $0, workTitle: $0.workId.flatMap { work[$0] } ?? "No work item") }
        DataTable(noun: "todo", rows: rows, total: all.count,
                  search: { "\($0.text) \($0.ticketsText) \($0.todo.result ?? "") \($0.workTitle)" },
                  sortKeys: Self.sortKeys, defaultSort: "status:a,created:a", sortStorage: "todos.sortKeys", selection: $selection,
                  group: { $0.workTitle }, groupOrder: desk.work.map { $0.title ?? $0.id } + ["No work item"],
                  columns: columns) {
            DeskFilterBar(items: all, dims: dims, stored: $stored)
        } footer: {
            FreshnessLabel(prefix: "snapshot", date: desk.exportedAt, onRefresh: { desk.load() })
        } menu: { ids in
            Button("Copy Text") { copy(rows.filter { ids.contains($0.id) }.map(\.text).joined(separator: "\n")) }
            let keys = rows.filter { ids.contains($0.id) }.flatMap { $0.todo.tickets ?? [] }
            if !keys.isEmpty { Button("Copy Ticket Keys") { copy(keys.joined(separator: " ")) } }
        } empty: {
            DeskEmptyState(whenDesk: "Todos come from a Claude session with the desk skill (optional): ask it to \"add a todo\".")
        }
        .navigationTitle("Todos")
        .help("Read-only here. To add, claim or finish a todo, use the desk or ask Claude.")
        .task { desk.start() }
    }

    @TableColumnBuilder<TodoRowModel, KeyPathComparator<TodoRowModel>>
    private func columns(_ h: SortHeader<TodoRowModel>) -> some TableColumnContent<TodoRowModel, KeyPathComparator<TodoRowModel>> {
        TableColumn(h("", \TodoRowModel.statusSort), value: \TodoRowModel.statusSort) { r in TodoStatusGlyph(status: r.todo.status) }.width(min: 24, ideal: 28, max: 40)
        TableColumn(h("Todo", \TodoRowModel.text), value: \TodoRowModel.text) { r in
            VStack(alignment: .leading, spacing: 2) {
                Text(r.text).font(.dsBody).foregroundStyle(r.todo.status == "done" ? Theme.ink3 : Theme.ink)
                    .strikethrough(r.todo.status == "done", color: Theme.ink3).lineLimit(2)
                if let res = r.todo.result, !res.isEmpty { Text(res).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1) }
            }
            .help(r.text)
        }
        .width(min: 260, ideal: 560)
        TableColumn(h("Tickets", \TodoRowModel.ticketsText), value: \TodoRowModel.ticketsText) { r in
            HStack(spacing: 4) { ForEach(r.todo.tickets ?? [], id: \.self) { TicketChip(key: $0) } }
        }
        .width(min: 120, ideal: 260)
        TableColumn(h("Owner", \TodoRowModel.owner), value: \TodoRowModel.owner) { r in TagPill(text: r.owner, tag: r.owner == "Claude" ? .orange : .grey) }.width(min: 56, ideal: 70)
        TableColumn(h("Work item", \TodoRowModel.workTitle), value: \TodoRowModel.workTitle) { r in Text(r.workTitle).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1) }.width(min: 80, ideal: 160)
        TableColumn(h("Created", \TodoRowModel.created), value: \TodoRowModel.created) { r in Text(String(r.created.prefix(10))).font(.dsSmall).foregroundStyle(Theme.ink3) }.width(min: 70, ideal: 84)
    }
}

/// A todo inside a work item's card.
private struct TodoRow: View {
    let todo: DeskTodo
    var showWork: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            TodoStatusGlyph(status: todo.status).frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(todo.text ?? "").font(.dsBody).foregroundStyle(todo.status == "done" ? Theme.ink3 : Theme.ink)
                    .strikethrough(todo.status == "done", color: Theme.ink3)
                if let r = todo.result, !r.isEmpty { Text(r).font(.dsSmall).foregroundStyle(Theme.ink2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(todo.tickets ?? [], id: \.self) { TicketChip(key: $0) }
            TagPill(text: todo.owner == "claude" ? "Claude" : "Me", tag: todo.owner == "claude" ? .orange : .grey)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }
}

struct TodoStatusGlyph: View {
    let status: String?
    var body: some View {
        let s = TaskState(rawValue: status ?? "open") ?? .open
        Image(systemName: s.icon).foregroundStyle(s == .open || s == .dropped ? Theme.ink3 : s.tag.ink).help(s.title)
    }
}

// MARK: - Backlog

/// Jira statuses folded into Linear-style lanes.
private func laneOf(_ status: String?) -> String {
    let s = (status ?? "").lowercased()
    if s.contains("progress") || s.contains("execution") { return "In progress" }
    if s.contains("review") || s.contains("test") || s.contains("qa") || s.contains("uat") || s.contains("sanity") || s.contains("release") { return "Review & QA" }
    if s.contains("to-do") || s.contains("to do") { return "To do" }
    return "Waiting / deferred"
}

private let lanes = ["In progress", "Review & QA", "To do", "Waiting / deferred"]

/// One backlog ticket as a table row, with its test record and sortable values.
struct BacklogRowModel: TicketRow {
    let item: DeskBacklogItem
    let facts: PoolBug
    var id: String { item.key }
    var lane: String { laneOf(item.jiraStatus) }
}

struct DeskBacklogView: View {
    @ObservedObject private var desk = DeskStore.shared
    @AppStorage("deskFilters.backlog") private var stored = "{}"
    @State private var selection = Set<String>()

    private var dims: [FilterDim<DeskBacklogItem>] {
        let t = desk.testing
        return [
            FilterDim(id: "effort", title: "Difficulty", icon: "gauge.with.dots.needle.33percent", value: { t[$0.key]?.effort ?? "" },
                      order: Effort.allCases.map(\.rawValue), label: { Effort(rawValue: $0)?.label ?? $0 }),
            FilterDim(id: "type", title: "Type", icon: "tag", value: { $0.type ?? "" }, order: ["Bug", "Defect", "Story", "Task"]),
            FilterDim(id: "priority", title: "Priority", icon: "exclamationmark.triangle", value: { $0.priority ?? "" }, order: ["Urgent", "High", "Medium", "Low"]),
            FilterDim(id: "lane", title: "Lane", icon: "rectangle.split.3x1", value: { laneOf($0.jiraStatus) }, order: lanes),
            FilterDim(id: "status", title: "Jira status", icon: "circle.dashed", value: { $0.jiraStatus ?? "" }),
            FilterDim(id: "pr", title: "Pull request", icon: "arrow.triangle.pull", value: { ($0.prs ?? []).isEmpty ? "none" : "open" },
                      order: ["open", "none"], label: { $0 == "open" ? "Has open PR" : "No PR" }),
        ]
    }

    static let sortKeys: [SortKey<BacklogRowModel>] = TicketColumns.sortKeys()

    var body: some View {
        let all = desk.backlog
        let rows = FilterStore.apply(all, dims, FilterStore.decode(stored)).map { BacklogRowModel(item: $0, facts: desk.ticket($0.key)) }
        DataTable(noun: "ticket", rows: rows, total: all.count,
                  search: { "\($0.id) \($0.facts.title) \($0.facts.type) \($0.facts.jiraStatus ?? "") \($0.facts.area ?? "") \($0.facts.note ?? "")" },
                  sortKeys: Self.sortKeys, defaultSort: "age:a", sortStorage: "backlog.sortKeys", selection: $selection,
                  group: { $0.lane }, groupOrder: lanes,
                  primary: { k in openURL(all.first { $0.key == k }?.url) },
                  marks: { $0.keys }, columns: columns) {
            DeskFilterBar(items: all, dims: dims, stored: $stored, effort: { desk.testing[$0.key]?.effort ?? "" })
        } footer: {
            FreshnessLabel(prefix: "snapshot", date: desk.exportedAt, onRefresh: { desk.load() })
        } menu: { keys in
            Button("Open in Jira") { for k in keys { openURL(all.first { $0.key == k }?.url) } }
            Button("Copy Keys") { copy(keys.sorted().joined(separator: " ")) }
        } empty: {
            DeskEmptyState(whenDesk: "No open Jira issues assigned to you outside a release. Sync Desk refreshes it.")
        }
        .navigationTitle("Backlog")
        .task { desk.start() }
    }

    @TableColumnBuilder<BacklogRowModel, KeyPathComparator<BacklogRowModel>>
    private func columns(_ h: SortHeader<BacklogRowModel>) -> some TableColumnContent<BacklogRowModel, KeyPathComparator<BacklogRowModel>> {
        TicketColumns.lead(h)
        TicketColumns.core(h)
        TicketColumns.details(h)
    }
}

// MARK: - Bugs (test effort)

struct DeskBugsView: View {
    @ObservedObject private var desk = DeskStore.shared
    @AppStorage("deskFilters.bugs") private var stored = "{}"
    @State private var search = ""

    private let dims: [FilterDim<DeskBug>] = [
        FilterDim(id: "effort", title: "Difficulty", icon: "gauge.with.dots.needle.33percent", value: { $0.test.effort ?? "" },
                  order: Effort.allCases.map(\.rawValue), label: { Effort(rawValue: $0)?.label ?? $0 }),
        FilterDim(id: "fix", title: "Fix state", icon: "wrench.and.screwdriver", value: { $0.test.fix ?? "none" },
                  order: ["ok", "part", "none"], label: { ["ok": "Fixed", "part": "PR open", "none": "No fix"][$0] ?? $0 }),
        FilterDim(id: "area", title: "Area", icon: "square.stack.3d.up", value: { $0.test.area ?? "" }),
        FilterDim(id: "priority", title: "Priority", icon: "exclamationmark.triangle", value: { $0.priority ?? "" }, order: ["Urgent", "High", "Medium", "Low"]),
        FilterDim(id: "status", title: "Jira status", icon: "circle.dashed", value: { $0.jiraStatus ?? "" }),
    ]

    var body: some View {
        let all = desk.bugs
        let shown = FilterStore.apply(all, dims, FilterStore.decode(stored)).filter { matches(search, $0.key, $0.title, $0.test.area, $0.test.fixNote) }
        let groups = Dictionary(grouping: shown) { $0.test.area ?? "Other" }
            .map { ($0.key, $0.value.sorted { (effortOrder($0.test.effort), $0.key) < (effortOrder($1.test.effort), $1.key) }) }
            .sorted { ($0.1.count, $1.0) > ($1.1.count, $0.0) }
        DeskPage(title: "Bugs", subtitle: shown.count == all.count ? "\(all.count) bugs" : "\(shown.count) of \(all.count) bugs",
                 search: $search, isEmpty: shown.isEmpty) {
            DeskFilterBar(items: all, dims: dims, stored: $stored, effort: { $0.test.effort ?? "" })
        } content: {
            ForEach(groups, id: \.0) { area, rows in
                VStack(alignment: .leading, spacing: 6) {
                    GroupHeader(title: area, count: rows.count)
                    HatchTable {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { n, b in
                            if n > 0 { Divider() }
                            BugRow(bug: b)
                        }
                    }
                }
            }
        }
    }
}

private struct BugRow: View {
    let bug: DeskBug

    var body: some View {
        HoverRow(url: bug.url, help: [bug.title, bug.test.setup.map { "Needs: \($0)" }, bug.test.fixNote].compactMap { $0 }.joined(separator: "\n"), key_: bug.key) {
            PriorityGlyph(priority: bug.priority)
            VStack(alignment: .leading, spacing: 2) {
                Text(bug.title ?? ticketTitle(bug.key)).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                HStack(spacing: 6) {
                    KeyText(key_: bug.key)
                    if let n = bug.test.fixNote, !n.isEmpty { Text(n).font(.system(size: 11)).foregroundStyle(Theme.ink3).lineLimit(1) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let s = bug.jiraStatus { Pill(text: s, tag: jiraTag(s)) }
            FixGlyph(fix: bug.test.fix)
            Group {
                if let e = Effort(rawValue: bug.test.effort ?? "") { EffortPill(effort: e) } else { Text("—").foregroundStyle(Theme.ink3) }
            }
            .frame(width: 64, alignment: .leading)
        }
    }
}
