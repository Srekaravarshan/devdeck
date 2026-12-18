import AppKit
import SwiftUI

// Daily log: every task (a desk todo) keeps a history in the desk file's top-level `log` array, one entry
// per update: started, progress, waiting, blocked, deferred, commitment moved, done… Claude sessions append
// to it when the user reports on their tasks (cutoff-desk skill), and the Daily log page (Home) adds to it
// too. Entries are never edited or removed; the task record holds the current state.

// MARK: - Model

/// Where a task stands. Stored as the todo's `status`.
enum TaskState: String, CaseIterable, Identifiable {
    case doing, waiting, blocked, open, deferred, done, dropped
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var order: Int { Self.allCases.firstIndex(of: self)! }
    var isClosed: Bool { self == .done || self == .dropped }
    var icon: String {
        switch self {
        case .doing: "circle.lefthalf.filled"
        case .waiting: "hourglass.circle.fill"
        case .blocked: "exclamationmark.circle.fill"
        case .open: "circle"
        case .deferred: "moon.circle.fill"
        case .done: "checkmark.circle.fill"
        case .dropped: "xmark.circle"
        }
    }
    var tag: Tag {
        switch self {
        case .doing: .blue
        case .waiting: .yellow
        case .blocked: .red
        case .open: .grey
        case .deferred: .purple
        case .done: .green
        case .dropped: .grey
        }
    }
}

/// What an update says. Most kinds also move the task to a state.
enum LogKind: String, CaseIterable, Identifiable {
    case added, started, progress, note, decision, design, scope, review, waiting, blocked, resumed, deferred, due, done, reopened, dropped, archived, unarchived
    var id: String { rawValue }

    var title: String {
        switch self {
        case .added: "Added"
        case .started: "Started"
        case .progress: "Status update"
        case .note: "Note"
        case .decision: "Decision"
        case .design: "Design change"
        case .scope: "Scope change"
        case .review: "Review / QA"
        case .waiting: "Waiting"
        case .blocked: "Blocked"
        case .resumed: "Resumed"
        case .deferred: "Deferred"
        case .due: "Commitment"
        case .done: "Done"
        case .reopened: "Reopened"
        case .dropped: "Dropped"
        case .archived: "Archived"
        case .unarchived: "Unarchived"
        }
    }

    /// The state the task moves to (nil: unchanged).
    var state: TaskState? {
        switch self {
        case .started, .resumed: .doing
        case .waiting: .waiting
        case .blocked: .blocked
        case .deferred: .deferred
        case .done: .done
        case .reopened: .open
        case .dropped: .dropped
        case .added, .progress, .note, .decision, .design, .scope, .review, .due, .archived, .unarchived: nil
        }
    }

    var tag: Tag {
        switch self {
        case .added, .note, .reopened: .grey
        case .started, .resumed, .progress: .blue
        case .waiting: .yellow
        case .blocked: .red
        case .deferred: .purple
        case .due: .orange
        case .done: .green
        case .dropped, .archived, .unarchived: .grey
        case .decision: .pink
        case .design, .scope: .purple
        case .review: .green
        }
    }

    var icon: String {
        switch self {
        case .added: "plus"
        case .started, .resumed: "play.fill"
        case .progress: "arrow.up.forward"
        case .note: "text.alignleft"
        case .decision: "checkmark.seal"
        case .design: "paintbrush.pointed"
        case .scope: "arrow.left.and.right.square"
        case .review: "eye"
        case .waiting: "hourglass"
        case .blocked: "xmark.octagon"
        case .deferred: "moon.zzz"
        case .due: "calendar"
        case .done: "checkmark.circle.fill"
        case .reopened: "arrow.uturn.backward"
        case .dropped: "trash"
        case .archived, .unarchived: "archivebox"
        }
    }

    /// Kinds that carry a written note and need one.
    var needsText: Bool { [.progress, .note, .decision, .design, .scope, .review].contains(self) }

    /// Groups for the Daily log's Show filter.
    enum Group: String, CaseIterable, Identifiable {
        case status = "Status changes", changes = "Decisions & changes", commitments = "Commitments", updates = "Updates & notes"
        var id: String { rawValue }
    }
    var group: Group {
        switch self {
        case .decision, .design, .scope, .review: .changes
        case .due, .deferred: .commitments
        case .progress, .note: .updates
        default: .status
        }
    }

    /// Asks for a day: deferred until, or the new commitment date.
    var needsDay: Bool { self == .deferred || self == .due }
    /// Asks who or what: waiting on, blocked by.
    var needsWho: Bool { self == .waiting || self == .blocked }
    /// Kinds offered in the composer (added is implicit).
    static let composer: [LogKind] = [.progress, .note, .decision, .design, .scope, .review, .started, .waiting, .blocked, .resumed, .deferred, .due, .done, .reopened, .dropped]
}

struct DeskLogEntry: Decodable, Identifiable, Hashable {
    var id: String
    var at: String
    /// The todo id this update is about (nil: a general note for the day).
    var task: String?
    var tickets: [String]?
    var kind: String
    var text: String?
    /// For state and commitment changes: the value before and after (status names or YYYY-MM-DD).
    var from: String?
    var to: String?
    /// Waiting on / blocked by, or who told the user (in person).
    var who: String?
    /// Where the update came from: a Slack / Jira / Figma / PR link, or "in person".
    var source: String?
    /// "me" or "claude:<session>".
    var by: String?

    var date: Date? { parseISO(at) }
    var logKind: LogKind? { LogKind(rawValue: kind) }
}

/// One update to log.
struct LogInput {
    var task: String?
    var kind: LogKind
    var text: String = ""
    /// YYYY-MM-DD: deferred until / new commitment date.
    var day: String?
    /// Waiting on / blocked by.
    var who: String?
    /// A Slack / Jira / Figma / PR link, or "in person".
    var source: String?
    var by = "me"
}

// MARK: - Edits (pure, on the file's bytes)

extension DeskEdit {
    struct MissingTask: Error, LocalizedError {
        let id: String
        var errorDescription: String? { "Task \(id) isn't in the desk file any more." }
    }

    /// Appends a log entry and applies it to its task: state, commitment date, waiting-on / blocked-by,
    /// deferred-until, `updatedAt` (and `doneAt`). State and commitment changes record `from` → `to`.
    static func logUpdate(_ data: Data, _ input: LogInput, now: Date = Date(), id: String = newID("l")) throws -> Data {
        var root = try DeskJSON.parse(data)
        var todos = root["todos"]?.arrayValue ?? []
        var entry = DeskJSON.object([("id", .string(id)), ("at", .string(stamp(now)))])
        entry["task"] = input.task.map(DeskJSON.string)
        entry["kind"] = .string(input.kind.rawValue)
        let text = input.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { entry["text"] = .string(text) }

        if let taskID = input.task {
            guard let i = todos.firstIndex(where: { $0["id"]?.stringValue == taskID }) else { throw MissingTask(id: taskID) }
            var t = todos[i]
            if let tickets = t["tickets"], case .array(let a) = tickets, !a.isEmpty { entry["tickets"] = tickets }
            let who = input.who?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            if input.kind == .due {
                entry["from"] = t["due"]?.stringValue.map(DeskJSON.string)
                entry["to"] = input.day.map(DeskJSON.string)
                t["due"] = input.day.map(DeskJSON.string)
            }
            if let next = input.kind.state {
                let before = t["status"]?.stringValue ?? "open"
                if before != next.rawValue {
                    entry["from"] = .string(before)
                    entry["to"] = .string(next.rawValue)
                }
                t["status"] = .string(next.rawValue)
                t["waitingOn"] = next == .waiting ? (who.map(DeskJSON.string) ?? t["waitingOn"]) : nil
                t["blockedBy"] = next == .blocked ? (who.map(DeskJSON.string) ?? t["blockedBy"]) : nil
                t["deferredTo"] = next == .deferred ? input.day.map(DeskJSON.string) : nil
                t["doneAt"] = next == .done ? .string(stamp(now)) : nil
                if next == .deferred, let d = input.day { entry["to"] = .string("deferred until \(d)") }
            }
            if let who, input.kind.needsWho { entry["who"] = .string(who) }
            t["updatedAt"] = .string(stamp(now))
            todos[i] = t
            root["todos"] = .array(todos)
        }
        if let src = input.source?.trimmingCharacters(in: .whitespacesAndNewlines), !src.isEmpty { entry["source"] = .string(src) }
        entry["by"] = .string(input.by)
        var log = root["log"]?.arrayValue ?? []
        log.append(entry)
        root["log"] = .array(log)
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }

    /// Adds a task (a todo owned by the user) and logs it as added.
    static func addTask(_ data: Data, text: String, tickets: [String], workId: String?, due: String?,
                        now: Date = Date(), id: String = newID("t"), logID: String = newID("l")) throws -> Data {
        var root = try DeskJSON.parse(data)
        var todos = root["todos"]?.arrayValue ?? []
        var t = DeskJSON.object([("id", .string(id)), ("text", .string(text)), ("owner", .string("me")), ("status", .string("open"))])
        t["workId"] = workId.map(DeskJSON.string) ?? .null
        t["tickets"] = .array(tickets.map(DeskJSON.string))
        t["due"] = due.map(DeskJSON.string)
        t["createdAt"] = .string(stamp(now))
        t["updatedAt"] = .string(stamp(now))
        todos.append(t)
        root["todos"] = .array(todos)
        var entry = DeskJSON.object([("id", .string(logID)), ("at", .string(stamp(now))), ("task", .string(id)), ("kind", .string("added"))])
        if !tickets.isEmpty { entry["tickets"] = .array(tickets.map(DeskJSON.string)) }
        if let due { entry["to"] = .string(due) }
        entry["by"] = .string("me")
        var log = root["log"]?.arrayValue ?? []
        log.append(entry)
        root["log"] = .array(log)
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }

    /// Archives a task (hidden from the sidebar, history kept) or brings it back, and logs it.
    static func setArchived(_ data: Data, task: String, _ on: Bool, now: Date = Date(), id: String = newID("l")) throws -> Data {
        var root = try DeskJSON.parse(data)
        var todos = root["todos"]?.arrayValue ?? []
        guard let i = todos.firstIndex(where: { $0["id"]?.stringValue == task }) else { throw MissingTask(id: task) }
        todos[i]["archived"] = on ? .bool(true) : nil
        todos[i]["updatedAt"] = .string(stamp(now))
        root["todos"] = .array(todos)
        var entry = DeskJSON.object([("id", .string(id)), ("at", .string(stamp(now))), ("task", .string(task)),
                                     ("kind", .string(on ? "archived" : "unarchived")), ("by", .string("me"))])
        if let t = todos[i]["tickets"], case .array(let a) = t, !a.isEmpty { entry["tickets"] = t }
        var log = root["log"]?.arrayValue ?? []
        log.append(entry)
        root["log"] = .array(log)
        root["exportedAt"] = .string(stamp(now))
        return root.serialized()
    }

    /// `t-` / `l-` + base36 time + 4 random characters, like the desk skill's ids.
    static func newID(_ prefix: String) -> String {
        let time = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return prefix + "-" + time + String((0..<4).map { _ in chars.randomElement()! })
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension DeskStore {
    @discardableResult func logUpdate(_ input: LogInput) -> Bool { write { try DeskEdit.logUpdate($0, input) } }
    @discardableResult func setArchived(_ task: String, _ on: Bool) -> Bool { write { try DeskEdit.setArchived($0, task: task, on) } }
    @discardableResult func addTask(text: String, tickets: [String], workId: String?, due: String?) -> Bool {
        write { try DeskEdit.addTask($0, text: text, tickets: tickets, workId: workId, due: due) }
    }

    /// History of one task, oldest first.
    func history(of task: String) -> [DeskLogEntry] { log.filter { $0.task == task } }
}

// MARK: - Days

enum LogDay {
    static func key(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
    static func title(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    /// "18 Dec" from YYYY-MM-DD.
    static func short(_ day: String) -> String { parseDay(day)?.formatted(.dateTime.day().month(.abbreviated)) ?? day }
}

/// Plain-text summary of a day, for standups.
enum Standup {
    static func text(day: Date, log: [DeskLogEntry], todos: [DeskTodo]) -> String {
        let key = LogDay.key(day)
        let byID = Dictionary(todos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let entries = log.filter { $0.date.map(LogDay.key) == key }
        func name(_ e: DeskLogEntry) -> String { e.task.flatMap { byID[$0]?.text } ?? "General" }
        var lines = ["\(LogDay.title(day)) (\(day.formatted(.dateTime.day().month(.abbreviated))))"]
        let done = entries.filter { $0.kind == LogKind.done.rawValue }
        let moved = entries.filter { $0.kind != LogKind.done.rawValue && $0.kind != LogKind.added.rawValue }
        if !done.isEmpty { lines.append("Done:"); lines += done.map { "• \(name($0))" + ($0.text.map { " — \($0)" } ?? "") } }
        if !moved.isEmpty {
            lines.append("Updates:")
            lines += moved.map { e in
                let k = e.logKind?.title ?? e.kind
                return "• [\(k)] \(name(e))" + (e.text.map { " — \($0)" } ?? "")
            }
        }
        let open = todos.filter { !(TaskState(rawValue: $0.status ?? "open")?.isClosed ?? false) && $0.owner != "claude" }
        let doing = open.filter { $0.status == TaskState.doing.rawValue }
        let stuck = open.filter { $0.status == TaskState.blocked.rawValue || $0.status == TaskState.waiting.rawValue }
        if !doing.isEmpty { lines.append("Doing:"); lines += doing.map { "• \($0.text ?? $0.id)" + ($0.due.map { " (due \(LogDay.short($0)))" } ?? "") } }
        if !stuck.isEmpty {
            lines.append("Blocked / waiting:")
            lines += stuck.map { t in "• \(t.text ?? t.id) — \(t.status == "blocked" ? "blocked by \(t.blockedBy ?? "?")" : "waiting on \(t.waitingOn ?? "?")")" }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Shared sheets

/// The log composer and Add Task sheet, opened from the sidebar's task menus and from the pages. One
/// `.taskSheets()` (on the sidebar) presents them, so two views never race to show the same sheet.
@MainActor
final class TaskUI: ObservableObject {
    static let shared = TaskUI()
    @Published var composer: LogInput?
    @Published var adding = false

    func log(_ task: String?, _ kind: LogKind, day: String? = nil) { composer = LogInput(task: task, kind: kind, day: day) }
}

private struct TaskSheets: ViewModifier {
    @ObservedObject private var ui = TaskUI.shared
    @ObservedObject private var desk = DeskStore.shared

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { ui.composer.map(ComposerItem.init) }, set: { ui.composer = $0?.input })) { item in
                LogComposer(input: item.input, tasks: desk.myTasks) { ui.composer = nil }
            }
            .sheet(isPresented: $ui.adding) { AddTaskSheet() }
    }
}

extension View {
    func taskSheets() -> some View { modifier(TaskSheets()) }
}

private struct ComposerItem: Identifiable {
    var input: LogInput
    var id: String { (input.task ?? "general") + input.kind.rawValue }
}

extension DeskStore {
    /// The user's own tasks (Claude's todos stay on the Todos page).
    var myTasks: [DeskTodo] { todos.filter { $0.owner != "claude" } }

    /// Sidebar order: doing, waiting, blocked, open, deferred, then closed; overdue commitments first within a state.
    var sidebarTasks: [DeskTodo] {
        myTasks.filter { $0.archived != true }.sorted {
            let a = TaskState(rawValue: $0.status ?? "open")?.order ?? 3, b = TaskState(rawValue: $1.status ?? "open")?.order ?? 3
            return (a, $0.due ?? "9999", $0.createdAt ?? "") < (b, $1.due ?? "9999", $1.createdAt ?? "")
        }
    }
    var archivedTasks: [DeskTodo] { myTasks.filter { $0.archived == true } }
}

// MARK: - Daily log page

/// Helpers · Daily log: every update, newest day first, as one timeline. Go to Date jumps to a day.
struct DailyLogView: View {
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var ui = TaskUI.shared
    @State private var jumpOpen = false
    @State private var jumpDay = Date()
    @State private var target: String?
    @State private var missed: String?
    @State private var copied = false
    @AppStorage("logs.hiddenGroups") private var hiddenRaw = ""

    private var hidden: Set<String> { Set(hiddenRaw.split(separator: ",").map(String.init)) }
    /// Archive / unarchive entries and anything about an archived task stay out of the timeline (the task page keeps them).
    private func shown(_ e: DeskLogEntry, archived: Set<String>) -> Bool {
        if e.logKind == .archived || e.logKind == .unarchived { return false }
        if let t = e.task, archived.contains(t) { return false }
        return !hidden.contains((e.logKind?.group ?? .status).rawValue)
    }

    var body: some View {
        let archived = Set(desk.todos.filter { $0.archived == true }.map(\.id))
        let byDay = Dictionary(grouping: desk.log.filter { shown($0, archived: archived) }) { $0.date.map(LogDay.key) ?? String($0.at.prefix(10)) }
        let today = LogDay.key(Date())
        let days = Array(Set(byDay.keys).union([today])).sorted(by: >)
        let byID = Dictionary(desk.todos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header(proxy, days: days)
                    stateStrip
                    if let missed {
                        Text(missed).font(.dsSmall).foregroundStyle(Theme.ink2)
                    }
                    ForEach(days, id: \.self) { day in
                        DayTimeline(day: day, entries: (byDay[day] ?? []).sorted { $0.at > $1.at }, tasks: byID, showTask: true,
                                    highlighted: target == day)
                            .id(day)
                    }
                }
                .padding(Space.xl)
                .frame(maxWidth: 980, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Theme.pane)
        .task { desk.start() }
    }

    /// Which kinds of entries the timeline shows, by group (status changes, decisions, commitments, notes).
    private var showMenu: some View {
        Menu {
            ForEach(LogKind.Group.allCases) { g in
                Toggle(g.rawValue, isOn: Binding(get: { !hidden.contains(g.rawValue) }, set: { on in
                    var h = hidden; if on { h.remove(g.rawValue) } else { h.insert(g.rawValue) }
                    hiddenRaw = h.sorted().joined(separator: ",")
                }))
            }
            Divider()
            Button("Show All") { hiddenRaw = "" }
        } label: {
            Label(hidden.isEmpty ? "Show: All" : "Show: \(LogKind.Group.allCases.count - hidden.count) of \(LogKind.Group.allCases.count)",
                  systemImage: "line.3.horizontal.decrease.circle")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .help("Filter the timeline by kind of update")
    }

    private func header(_ proxy: ScrollViewProxy, days: [String]) -> some View {
        HStack(spacing: Space.s) {
            let n = { let a = Set(desk.todos.filter { $0.archived == true }.map(\.id)); return desk.log.filter { shown($0, archived: a) }.count }()
            Text("\(n) update\(n == 1 ? "" : "s") on \(days.count) day\(days.count == 1 ? "" : "s")")
                .font(.dsSmall).foregroundStyle(Theme.ink2)
            Spacer()
            showMenu
            Button("Today") { go(LogDay.key(Date()), days: days, proxy) }.buttonStyle(.dsPlain)
            Button { jumpOpen = true } label: { Label("Go to Date", systemImage: "calendar") }
                .buttonStyle(.dsSecondary)
                .popover(isPresented: $jumpOpen, arrowEdge: .bottom) {
                    VStack(alignment: .trailing, spacing: Space.s) {
                        DatePicker("", selection: $jumpDay, in: ...Date(), displayedComponents: .date)
                            .datePickerStyle(.graphical).labelsHidden()
                        Button("Go") { jumpOpen = false; go(LogDay.key(jumpDay), days: days, proxy) }
                            .buttonStyle(.dsPrimary).keyboardShortcut(.defaultAction)
                    }
                    .padding(Space.m)
                }
            Button { copy(Standup.text(day: Date(), log: desk.log, todos: desk.myTasks)); copied = true
                Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
            } label: { Label(copied ? "Copied" : "Copy Standup", systemImage: copied ? "checkmark" : "doc.on.doc") }
                .buttonStyle(.dsSecondary)
                .help("Today's done items, updates, what you're on and what's blocked, as plain text")
            Button { ui.adding = true } label: { Label("Add Task", systemImage: "plus") }.buttonStyle(.dsSecondary)
            Button { ui.log(desk.sidebarTasks.first { $0.status == TaskState.doing.rawValue }?.id, .progress) } label: {
                Label("Log Update", systemImage: "square.and.pencil")
            }
            .buttonStyle(.dsPrimary)
            .keyboardShortcut("l", modifiers: [.command, .shift])
        }
    }

    /// Scrolls to the day, or the closest earlier day with updates.
    private func go(_ day: String, days: [String], _ proxy: ScrollViewProxy) {
        let hit = days.first { $0 <= day } ?? days.last
        missed = hit == day || hit == nil ? nil : "Nothing logged on \(LogDay.short(day)); showing \(LogDay.short(hit!))."
        target = hit
        withAnimation { proxy.scrollTo(hit, anchor: .top) }
        Task { try? await Task.sleep(for: .seconds(2)); if target == hit { target = nil } }
    }

    private var stateStrip: some View {
        let open = desk.myTasks.filter { $0.archived != true && !(TaskState(rawValue: $0.status ?? "open")?.isClosed ?? false) }
        let today = LogDay.key(Date())
        let overdue = open.filter { ($0.due ?? "9999") < today }.count
        let dueToday = open.filter { $0.due == today }.count
        let resurface = open.filter { $0.status == TaskState.deferred.rawValue && ($0.deferredTo ?? "9999") <= today }.count
        return HStack(spacing: Space.s) {
            ForEach([TaskState.doing, .waiting, .blocked, .open, .deferred], id: \.self) { s in
                let n = open.filter { ($0.status ?? "open") == s.rawValue }.count
                TagPill(text: "\(n) \(s.title.lowercased())", tag: n == 0 ? .grey : s.tag, systemImage: s.icon)
            }
            Spacer()
            if overdue > 0 { TagPill(text: "\(overdue) overdue", tag: .red, systemImage: "calendar.badge.exclamationmark") }
            if dueToday > 0 { TagPill(text: "\(dueToday) due today", tag: .orange, systemImage: "calendar") }
            if resurface > 0 { TagPill(text: "\(resurface) deferred until today", tag: .purple, systemImage: "moon") }
        }
    }
}

/// One day of updates: a heading and a card of entries.
private struct DayTimeline: View {
    let day: String
    let entries: [DeskLogEntry]
    let tasks: [String: DeskTodo]
    var showTask: Bool
    var highlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.xs) {
                Text(parseDay(day).map(LogDay.title) ?? day).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(parseDay(day)?.formatted(.dateTime.day().month(.abbreviated).year()) ?? "").font(.dsSmall).foregroundStyle(Theme.ink3)
                Text("· \(entries.count)").font(.dsSmall).foregroundStyle(Theme.ink3)
            }
            DSCard {
                if entries.isEmpty {
                    Text("Nothing logged yet. Log an update, or tell Claude what you did.").font(.dsSmall).foregroundStyle(Theme.ink2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Space.l).frame(height: Metric.rowRich)
                } else {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Divider() }
                        LogEntryRow(entry: e, task: e.task.flatMap { tasks[$0] }, showTask: showTask)
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Theme.accent, lineWidth: highlighted ? 2 : 0))
        }
    }
}

// MARK: - Task page

/// Helpers · Tasks › one task: its state, commitment and blockers, quick updates, and its whole history.
struct TaskPageView: View {
    let id: String
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var ui = TaskUI.shared

    var body: some View {
        if let task = desk.todos.first(where: { $0.id == id }) {
            let history = desk.history(of: id)
            let byDay = Dictionary(grouping: history) { $0.date.map(LogDay.key) ?? String($0.at.prefix(10)) }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header(task)
                    if history.isEmpty {
                        EmptyStateView(systemImage: "clock", title: "No updates yet", message: "Log one, or tell Claude how it's going.")
                    }
                    ForEach(byDay.keys.sorted(by: >), id: \.self) { day in
                        DayTimeline(day: day, entries: (byDay[day] ?? []).sorted { $0.at > $1.at }, tasks: [id: task], showTask: false)
                    }
                }
                .padding(Space.xl)
                .frame(maxWidth: 980, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.pane)
            .navigationTitle(task.text ?? "Task")
        } else {
            EmptyStateView(systemImage: "questionmark.square.dashed", title: "Task not found", message: "It may have been removed from the desk file.")
        }
    }

    private func header(_ task: DeskTodo) -> some View {
        let state = TaskState(rawValue: task.status ?? "open") ?? .open
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(task.text ?? task.id).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink).textSelection(.enabled)
                Spacer()
                TaskActionsMenu(task: task, style: .button)
                Button { ui.log(task.id, .progress) } label: { Label("Log Update", systemImage: "square.and.pencil") }
                    .buttonStyle(.dsPrimary)
                    .keyboardShortcut("l", modifiers: [.command, .shift])
            }
            HStack(spacing: Space.xs) {
                TagPill(text: state.title, tag: state.tag, systemImage: state.icon)
                if task.archived == true { TagPill(text: "Archived", tag: .grey, systemImage: "archivebox") }
                if let due = task.due, !state.isClosed { DuePill(day: due) }
                ForEach(task.tickets ?? [], id: \.self) { TicketChip(key: $0) }
                if let w = task.waitingOn, state == .waiting { Text("Waiting on \(w)").font(.dsSmall).foregroundStyle(Tag.yellow.ink) }
                if let b = task.blockedBy, state == .blocked { Text("Blocked by \(b)").font(.dsSmall).foregroundStyle(Tag.red.ink) }
                if let d = task.deferredTo, state == .deferred { Text("Until \(LogDay.short(d))").font(.dsSmall).foregroundStyle(Tag.purple.ink) }
                if let c = task.commitment { Text(c).font(.dsSmall).foregroundStyle(Theme.ink2) }
                Spacer()
                if let created = task.createdAt.flatMap(parseISO) {
                    Text("Added \(created.formatted(.dateTime.day().month(.abbreviated)))").font(.dsSmall).foregroundStyle(Theme.ink3)
                }
            }
        }
    }
}

/// The ⋯ menu of a task (sidebar row and task page): every update kind, archive, copy.
struct TaskActionsMenu: View {
    enum Style { case icon, button }
    let task: DeskTodo
    var style: Style = .icon
    @ObservedObject private var ui = TaskUI.shared

    var body: some View {
        Menu {
            items
        } label: {
            if style == .icon { Image(systemName: "ellipsis") } else { Label("Update", systemImage: "ellipsis.circle") }
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Log an update, archive")
    }

    @ViewBuilder var items: some View {
        let state = TaskState(rawValue: task.status ?? "open") ?? .open
        ForEach(LogKind.composer) { k in
            if k.state == nil || k.state != state {
                Button(k.title + (k.needsDay || k.needsWho || k.needsText ? "…" : "")) {
                    ui.log(task.id, k, day: k == .due ? task.due : nil)
                }
            }
        }
        Divider()
        if task.archived == true {
            Button("Unarchive") { DeskStore.shared.setArchived(task.id, false) }
        } else {
            Button("Archive") { DeskStore.shared.setArchived(task.id, true) }
        }
        Button("Copy Text") { copy(task.text ?? "") }
    }
}

/// One update in a timeline: time, kind, task, what changed and the note.
struct LogEntryRow: View {
    let entry: DeskLogEntry
    let task: DeskTodo?
    var showTask: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(entry.date.map(LogDay.time) ?? "")
                .font(.dsMonoSmall).foregroundStyle(Theme.ink3).frame(width: 64, alignment: .leading)
            let k = entry.logKind
            TagPill(text: k?.title ?? entry.kind, tag: k?.tag ?? .grey, systemImage: k?.icon).frame(width: 128, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if showTask {
                    Text(task?.text ?? (entry.task == nil ? "General" : "Removed task"))
                        .font(.dsBody.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
                }
                if let change { Text(change).font(.dsSmall).foregroundStyle(Theme.ink2) }
                if let text = entry.text { Text(text).font(.dsBody).foregroundStyle(showTask ? Theme.ink2 : Theme.ink).textSelection(.enabled) }
                if let src = LogSource(entry) { LogSourceView(source: src) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(entry.tickets ?? [], id: \.self) { TicketChip(key: $0) }
            if let by = entry.by, by.hasPrefix("claude") { TagPill(text: "Claude", tag: .orange).help(by) }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if showTask, let t = entry.task { ActionStore.current?.selectedActionID = HelperNav.task(t) } }
    }

    private var change: String? {
        guard entry.from != nil || entry.to != nil else { return nil }
        if entry.kind == LogKind.due.rawValue {
            return "Commitment " + (entry.from.map { LogDay.short($0) + " → " } ?? "set to ") + (entry.to.map(LogDay.short) ?? "none")
        }
        return [entry.from, entry.to].compactMap { $0 }.joined(separator: " → ")
    }
}

/// Where a log entry came from, for display: a link (Slack, Jira, Figma, GitHub, other) or told in person.
struct LogSource: Equatable {
    let label: String
    let icon: String
    let url: URL?

    init?(_ e: DeskLogEntry) {
        guard let raw = e.source?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        self.init(raw: raw, who: e.who, kind: e.kind)
    }

    init(raw: String, who: String?, kind: String) {
        let person = (kind == LogKind.waiting.rawValue || kind == LogKind.blocked.rawValue) ? nil : who
        if let u = URL(string: raw), let scheme = u.scheme, scheme.hasPrefix("http"), let host = u.host?.lowercased() {
            url = u
            if host.hasSuffix("slack.com") { label = "Slack"; icon = "bubble.left.and.bubble.right" }
            else if host.hasSuffix("atlassian.net") {
                label = u.path.split(separator: "/").last.map { "Jira " + $0 } ?? "Jira"; icon = "ticket"
            } else if host.hasSuffix("figma.com") { label = "Figma"; icon = "paintpalette" }
            else if host.hasSuffix("github.com") {
                let parts = u.path.split(separator: "/")
                label = parts.count >= 4 && parts[2] == "pull" ? "\(parts[1]) #\(parts[3])" : "GitHub"; icon = "arrow.triangle.pull"
            } else { label = host; icon = "link" }
        } else {
            url = nil
            let inPerson = raw.lowercased().contains("person") || raw.lowercased().contains("call")
            label = inPerson ? (person.map { "In person · \($0)" } ?? raw.prefix(1).uppercased() + raw.dropFirst())
                             : raw
            icon = inPerson ? "person.2" : "text.quote"
        }
    }
}

struct LogSourceView: View {
    let source: LogSource
    var body: some View {
        let content = Label(source.label, systemImage: source.icon).font(.dsSmall).lineLimit(1)
        if let url = source.url {
            Link(destination: url) { content.foregroundStyle(Theme.accent) }
                .help(url.absoluteString)
        } else {
            content.foregroundStyle(Theme.ink3)
        }
    }
}

/// Commitment date: red when overdue, orange today, grey later.
struct DuePill: View {
    let day: String
    var body: some View {
        let today = LogDay.key(Date())
        let tag: Tag = day < today ? .red : (day == today ? .orange : .grey)
        TagPill(text: day == today ? "due today" : "due \(LogDay.short(day))", tag: tag, systemImage: "calendar")
            .help(day < today ? "Overdue: committed for \(day)" : "Committed for \(day)")
    }
}

// MARK: - Sheets

/// Log one update: task, kind, and the note (plus a day or who, when the kind needs one).
private struct LogComposer: View {
    @State var input: LogInput
    let tasks: [DeskTodo]
    let close: () -> Void
    @State private var dayValue = Date()
    @State private var hasDay = false

    var body: some View {
        let open = tasks.filter { !(TaskState(rawValue: $0.status ?? "open")?.isClosed ?? false) || $0.id == input.task }
        SheetFrame(title: "Log an update", subtitle: "Goes into the task's history and the day's log.",
                   confirmTitle: "Log", canConfirm: valid, confirm: save) {
            Form {
                Picker("Task", selection: $input.task) {
                    Text("General (no task)").tag(String?.none)
                    ForEach(open) { t in Text((t.text ?? t.id).prefix(80)).tag(Optional(t.id)) }
                }
                Picker("Update", selection: $input.kind) {
                    ForEach(input.task == nil ? [LogKind.note] : LogKind.composer) { Text($0.title).tag($0) }
                }
                if input.kind.needsWho {
                    TextField(input.kind == .waiting ? "Waiting on" : "Blocked by",
                              text: Binding(get: { input.who ?? "" }, set: { input.who = $0 }),
                              prompt: Text(input.kind == .waiting ? "Jeyashree's approval, QA build…" : "Hatch docs gate, API bug…"))
                }
                if input.kind.needsDay {
                    DatePicker(input.kind == .due ? "Committed for" : "Pick up on", selection: $dayValue, displayedComponents: .date)
                }
                TextField("Note", text: $input.text, prompt: Text(placeholder), axis: .vertical).lineLimit(3...6)
                TextField("Source", text: Binding(get: { input.source ?? "" }, set: { input.source = $0 }),
                          prompt: Text("Slack / Jira / Figma link, or \"in person\""))
            }
            .formStyle(.grouped)
        }
        .frame(width: 520)
        .onAppear {
            if input.task == nil { input.kind = .note }
            if let d = input.day.flatMap(parseDay) { dayValue = d }
            else if input.kind == .deferred { dayValue = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date() }
        }
    }

    private var placeholder: String {
        switch input.kind {
        case .progress: "What moved"
        case .decision: "What was decided, by whom"
        case .design: "What changed in the design: old → new"
        case .scope: "What's in or out now"
        case .review: "Review / QA result, what's left"
        case .due: "Why it moved, who you told"
        case .deferred: "Why it waits"
        case .done: "Result: PR, link, what's left"
        default: "Optional"
        }
    }

    private var valid: Bool {
        if input.kind.needsText { return !input.text.trimmingCharacters(in: .whitespaces).isEmpty }
        return true
    }

    private func save() {
        var i = input
        if i.kind.needsDay { i.day = LogDay.key(dayValue) }
        if DeskStore.shared.logUpdate(i) { close() }
    }
}

/// Add a task: text, tickets, work item and an optional commitment date.
private struct AddTaskSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var desk = DeskStore.shared
    @State private var text = ""
    @State private var tickets = ""
    @State private var workId: String?
    @State private var hasDue = false
    @State private var due = Date()

    var body: some View {
        SheetFrame(title: "Add a task", subtitle: "A todo of yours, with its history in the daily log.",
                   confirmTitle: "Add", canConfirm: !text.trimmingCharacters(in: .whitespaces).isEmpty, confirm: save) {
            Form {
                TextField("Task", text: $text, prompt: Text("What you're doing"), axis: .vertical).lineLimit(2...4)
                TextField("Tickets", text: $tickets, prompt: Text("SSE-12345 SSE-67890"))
                Picker("Work item", selection: $workId) {
                    Text("None").tag(String?.none)
                    ForEach(desk.work.filter { $0.status != "done" }) { w in Text(w.title ?? w.id).tag(Optional(w.id)) }
                }
                Toggle("Committed for a day", isOn: $hasDue)
                if hasDue { DatePicker("Due", selection: $due, displayedComponents: .date) }
            }
            .formStyle(.grouped)
        }
        .frame(width: 520)
    }

    private func save() {
        let keys = tickets.uppercased().split(whereSeparator: { " ,".contains($0) }).map(String.init)
        if desk.addTask(text: text.trimmingCharacters(in: .whitespacesAndNewlines), tickets: keys, workId: workId,
                        due: hasDue ? LogDay.key(due) : nil) { dismiss() }
    }
}
