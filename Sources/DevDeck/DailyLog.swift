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
    case added, started, progress, note, waiting, blocked, resumed, deferred, due, done, reopened, dropped
    var id: String { rawValue }

    var title: String {
        switch self {
        case .added: "Added"
        case .started: "Started"
        case .progress: "Progress"
        case .note: "Note"
        case .waiting: "Waiting"
        case .blocked: "Blocked"
        case .resumed: "Resumed"
        case .deferred: "Deferred"
        case .due: "Commitment"
        case .done: "Done"
        case .reopened: "Reopened"
        case .dropped: "Dropped"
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
        case .added, .progress, .note, .due: nil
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
        case .dropped: .grey
        }
    }

    /// Asks for a day: deferred until, or the new commitment date.
    var needsDay: Bool { self == .deferred || self == .due }
    /// Asks who or what: waiting on, blocked by.
    var needsWho: Bool { self == .waiting || self == .blocked }
    /// Kinds offered in the composer (added is implicit).
    static let composer: [LogKind] = [.progress, .note, .started, .waiting, .blocked, .resumed, .deferred, .due, .done, .reopened, .dropped]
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

// MARK: - Page

/// Home · Daily log: the day's updates as a timeline, the tasks you're on by state, and a composer to log
/// an update (or add a task). Every change goes into the desk file.
struct DailyLogView: View {
    @ObservedObject private var desk = DeskStore.shared
    @State private var day = Date()
    @State private var composer: LogInput?
    @State private var adding = false
    @State private var copied = false

    private var myTasks: [DeskTodo] { desk.todos.filter { $0.owner != "claude" } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                stateStrip
                timeline
                tasks
            }
            .padding(Space.xl)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.pane)
        .task { desk.start() }
        .sheet(item: Binding(get: { composer.map(ComposerItem.init) }, set: { composer = $0?.input })) { item in
            LogComposer(input: item.input, tasks: myTasks) { composer = nil }
        }
        .sheet(isPresented: $adding) { AddTaskSheet() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Space.s) {
            Button { day = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.borderless).help("Previous day")
            Text(LogDay.title(day)).font(.dsSection).foregroundStyle(Theme.ink)
            Text(day.formatted(.dateTime.day().month(.wide).year())).font(.dsSmall).foregroundStyle(Theme.ink2)
            Button { day = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.borderless).help("Next day")
                .disabled(Calendar.current.isDateInToday(day))
            if !Calendar.current.isDateInToday(day) { Button("Today") { day = Date() }.buttonStyle(.dsPlain) }
            Spacer()
            Button { copy(Standup.text(day: day, log: desk.log, todos: myTasks)); copied = true
                Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
            } label: { Label(copied ? "Copied" : "Copy Standup", systemImage: copied ? "checkmark" : "doc.on.doc") }
                .buttonStyle(.dsSecondary)
                .help("Copies the day's done items, updates, what you're on and what's blocked, as plain text")
            Button { adding = true } label: { Label("Add Task", systemImage: "plus") }.buttonStyle(.dsSecondary)
            Button { composer = LogInput(task: myTasks.first { $0.status == TaskState.doing.rawValue }?.id, kind: .progress) } label: {
                Label("Log Update", systemImage: "square.and.pencil")
            }
            .buttonStyle(.dsPrimary)
            .keyboardShortcut("l", modifiers: [.command, .shift])
        }
    }

    // MARK: State strip

    private var stateStrip: some View {
        let open = myTasks.filter { !(TaskState(rawValue: $0.status ?? "open")?.isClosed ?? false) }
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

    // MARK: Timeline

    private var timeline: some View {
        let key = LogDay.key(day)
        let entries = desk.log.filter { $0.date.map(LogDay.key) == key }.sorted { $0.at > $1.at }
        let byID = Dictionary(desk.todos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text("Log").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                Text("\(entries.count)").font(.dsSmall).foregroundStyle(Theme.ink3)
                Spacer()
                Button { composer = LogInput(task: nil, kind: .note) } label: { Label("Add a Note", systemImage: "text.bubble") }
                    .buttonStyle(.dsPlain)
            }
            DSCard {
                if entries.isEmpty {
                    Text(Calendar.current.isDateInToday(day) ? "Nothing logged yet today. Log an update, or tell Claude what you did." : "Nothing logged on this day.")
                        .font(.dsSmall).foregroundStyle(Theme.ink2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Space.l).frame(height: Metric.rowRich)
                } else {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Divider() }
                        LogEntryRow(entry: e, task: e.task.flatMap { byID[$0] }, showTask: true)
                    }
                }
            }
        }
    }

    // MARK: Tasks

    private var tasks: some View {
        let groups = TaskState.allCases.filter { !$0.isClosed }.map { s in (s, myTasks.filter { ($0.status ?? "open") == s.rawValue }) }
            .filter { !$0.1.isEmpty }
        let key = LogDay.key(day)
        let closedToday = myTasks.filter { t in
            (TaskState(rawValue: t.status ?? "open")?.isClosed ?? false) && (t.doneAt.flatMap(parseISO).map(LogDay.key) == key)
        }
        return VStack(alignment: .leading, spacing: Space.l) {
            ForEach(groups, id: \.0) { state, list in
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.xs) {
                        Image(systemName: state.icon).foregroundStyle(state.tag.ink)
                        Text(state.title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                        Text("\(list.count)").font(.dsSmall).foregroundStyle(Theme.ink3)
                    }
                    DSCard {
                        ForEach(Array(sorted(list).enumerated()), id: \.element.id) { i, t in
                            if i > 0 { Divider() }
                            TaskRow(task: t) { kind in composer = LogInput(task: t.id, kind: kind, day: kind == .due ? t.due : nil) }
                        }
                    }
                }
            }
            if !closedToday.isEmpty {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Closed \(LogDay.title(day).lowercased())").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                    DSCard {
                        ForEach(Array(closedToday.enumerated()), id: \.element.id) { i, t in
                            if i > 0 { Divider() }
                            TaskRow(task: t) { kind in composer = LogInput(task: t.id, kind: kind) }
                        }
                    }
                }
            }
            if groups.isEmpty && closedToday.isEmpty {
                EmptyStateView(systemImage: "checklist", title: "No tasks yet",
                               message: "Add a task here, or tell Claude what you're working on and it will add and log them.")
            }
        }
    }

    /// Overdue first, then by commitment date, then oldest.
    private func sorted(_ list: [DeskTodo]) -> [DeskTodo] {
        list.sorted { ($0.due ?? "9999", $0.createdAt ?? "") < ($1.due ?? "9999", $1.createdAt ?? "") }
    }
}

private struct ComposerItem: Identifiable {
    var input: LogInput
    var id: String { (input.task ?? "general") + input.kind.rawValue }
}

/// One update in a timeline: time, kind, task, what changed and the note.
struct LogEntryRow: View {
    let entry: DeskLogEntry
    let task: DeskTodo?
    var showTask: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(entry.date.map(showTask ? LogDay.time : { $0.formatted(.dateTime.day().month(.abbreviated).hour().minute()) }) ?? "")
                .font(.dsMonoSmall).foregroundStyle(Theme.ink3).frame(width: showTask ? 64 : 110, alignment: .leading)
            let k = entry.logKind
            TagPill(text: k?.title ?? entry.kind, tag: k?.tag ?? .grey).frame(width: 96, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if showTask {
                    Text(task?.text ?? (entry.task == nil ? "General" : "Removed task"))
                        .font(.dsBody.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
                }
                if let change = change { Text(change).font(.dsSmall).foregroundStyle(Theme.ink2) }
                if let text = entry.text { Text(text).font(.dsBody).foregroundStyle(showTask ? Theme.ink2 : Theme.ink).textSelection(.enabled) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(entry.tickets ?? [], id: \.self) { TicketChip(key: $0) }
            if let by = entry.by, by.hasPrefix("claude") { TagPill(text: "Claude", tag: .orange).help(by) }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s)
    }

    private var change: String? {
        guard entry.from != nil || entry.to != nil else { return nil }
        if entry.kind == LogKind.due.rawValue {
            return "Commitment " + (entry.from.map { LogDay.short($0) + " → " } ?? "set to ") + (entry.to.map(LogDay.short) ?? "none")
        }
        return [entry.from, entry.to].compactMap { $0 }.joined(separator: " → ")
    }
}

/// A task in the Daily log: state glyph, text, tickets, commitment and what it waits on, with quick actions.
private struct TaskRow: View {
    let task: DeskTodo
    let log: (LogKind) -> Void
    @ObservedObject private var desk = DeskStore.shared
    @State private var showingHistory = false

    var body: some View {
        let state = TaskState(rawValue: task.status ?? "open") ?? .open
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            TodoStatusGlyph(status: task.status).frame(width: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(task.text ?? task.id).font(.dsBody).foregroundStyle(state.isClosed ? Theme.ink3 : Theme.ink)
                    .strikethrough(state.isClosed, color: Theme.ink3).lineLimit(3)
                HStack(spacing: Space.xs) {
                    if let w = task.waitingOn, state == .waiting { Text("Waiting on \(w)").font(.dsSmall).foregroundStyle(Tag.yellow.ink) }
                    if let b = task.blockedBy, state == .blocked { Text("Blocked by \(b)").font(.dsSmall).foregroundStyle(Tag.red.ink) }
                    if let d = task.deferredTo, state == .deferred { Text("Until \(LogDay.short(d))").font(.dsSmall).foregroundStyle(Tag.purple.ink) }
                    if let c = task.commitment { Text(c).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1) }
                    if let last = desk.history(of: task.id).last, let d = last.date {
                        Text("· \(last.logKind?.title ?? last.kind) \(d.formatted(.relative(presentation: .named)))").font(.dsSmall).foregroundStyle(Theme.ink3)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(task.tickets ?? [], id: \.self) { TicketChip(key: $0) }
            if let due = task.due, !state.isClosed { DuePill(day: due) }
            Button { showingHistory = true } label: { Image(systemName: "clock.arrow.circlepath") }
                .buttonStyle(.borderless).foregroundStyle(Theme.ink2).help("History")
                .popover(isPresented: $showingHistory, arrowEdge: .trailing) { TaskHistory(task: task) }
            Menu {
                ForEach(LogKind.composer) { k in
                    if k.state == nil || k.state != state { Button(k.title + (k.needsDay || k.needsWho || k == .progress || k == .note ? "…" : "")) { log(k) } }
                }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Log an update")
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s)
        .contentShape(Rectangle())
        .contextMenu {
            ForEach(LogKind.composer) { k in Button(k.title) { log(k) } }
            Divider()
            Button("Copy Text") { copy(task.text ?? "") }
        }
    }
}

/// Commitment date: red when overdue, orange today, grey later.
private struct DuePill: View {
    let day: String
    var body: some View {
        let today = LogDay.key(Date())
        let tag: Tag = day < today ? .red : (day == today ? .orange : .grey)
        TagPill(text: day == today ? "due today" : "due \(LogDay.short(day))", tag: tag, systemImage: "calendar")
            .help(day < today ? "Overdue: committed for \(day)" : "Committed for \(day)")
    }
}

/// Every update of one task, newest first.
private struct TaskHistory: View {
    let task: DeskTodo
    @ObservedObject private var desk = DeskStore.shared

    var body: some View {
        let h = desk.history(of: task.id).reversed()
        VStack(alignment: .leading, spacing: 0) {
            Text(task.text ?? task.id).font(.dsBody.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
                .padding(Space.m)
            Divider()
            if h.isEmpty {
                Text("No updates logged yet.").font(.dsSmall).foregroundStyle(Theme.ink2).padding(Space.m)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(h.enumerated()), id: \.element.id) { i, e in
                            if i > 0 { Divider() }
                            LogEntryRow(entry: e, task: task, showTask: false)
                        }
                    }
                }
                .frame(maxHeight: 360)
            }
        }
        .frame(width: 520)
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
        case .due: "Why it moved, who you told"
        case .deferred: "Why it waits"
        case .done: "Result: PR, link, what's left"
        default: "Optional"
        }
    }

    private var valid: Bool {
        if input.kind == .progress || input.kind == .note { return !input.text.trimmingCharacters(in: .whitespaces).isEmpty }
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
