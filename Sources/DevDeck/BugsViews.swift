import AppKit
import SwiftUI

// Bugs area: the pool (triage + pick), Add to plate, My plate (board / list) and Done this month.

extension AreaNav {
    static let itemPrefix = "bugs:item:"
    static func item(_ key: String) -> String { itemPrefix + key }
}

// MARK: - Bug pool

enum PoolView: String, CaseIterable, Identifiable {
    case all, quickWins, urgent, stale, waiting
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All bugs"
        case .quickWins: "Quick wins"
        case .urgent: "Urgent"
        case .stale: "Stale > 6 months"
        case .waiting: "Waiting on others"
        }
    }
    func matches(_ b: PoolBug) -> Bool {
        switch self {
        case .all: true
        case .quickWins: (b.effort == .E || b.effort == .EM) && b.fix != .fixed && b.waitingOn == nil
        case .urgent: b.isUrgent
        case .stale: (b.ageDays ?? 0) > 180
        case .waiting: b.waitingOn?.isEmpty == false
        }
    }
}

enum PoolGroup: String, CaseIterable { case none, area, effort, release
    var title: String { ["none": "No grouping", "area": "Area", "effort": "Effort", "release": "Release"][rawValue]! }
}

private func priorityRank(_ p: String?) -> Int {
    ["Blocker": 0, "Highest": 0, "Urgent": 0, "Critical": 0, "High": 1, "Medium": 2, "Low": 3, "Lowest": 4][p ?? ""] ?? 5
}

struct BugPoolView: View {
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared
    @EnvironmentObject private var store: ActionStore
    @AppStorage("pool.view") private var view: PoolView = .all
    @AppStorage("pool.group") private var group: PoolGroup = .none
    @AppStorage("pool.hidePlate") private var hideOnPlate = false
    @State private var selection = Set<String>()
    @State private var addKeys: [String]?
    @State private var dupFor: [String]?
    @State private var dupOf = ""

    static let sortKeys: [SortKey<PoolBug>] = [
        SortKey("priority", "Priority", \PoolBug.prioritySort), SortKey("key", "Key", \PoolBug.keySort), SortKey("title", "Title", \PoolBug.title),
        SortKey("area", "Area", \PoolBug.areaSort), SortKey("jira", "Jira", \PoolBug.jiraSort), SortKey("age", "Age", \PoolBug.ageSort),
        SortKey("effort", "Effort", \PoolBug.effortSort), SortKey("fix", "Fix", \PoolBug.fixSort), SortKey("prs", "PRs", \PoolBug.prSort),
        SortKey("plate", "Plate", \PoolBug.plateOrder),
    ]

    var body: some View {
        let all = desk.pool(triage: plate.triage)
        DataTable(noun: "bug", rows: filtered(all), total: all.count,
                  search: { "\($0.key) \($0.title) \($0.area ?? "") \($0.note ?? "")" },
                  sortKeys: Self.sortKeys, defaultSort: "priority:a,key:a", sortStorage: "pool.sortKeys", selection: $selection,
                  group: group == .none ? nil : groupKey, groupOrder: groupOrder,
                  primary: { k in if plate.isOnPlate(k) { store.selectedActionID = AreaNav.item(k) } else { openJira(k) } },
                  columns: columns
        ) {
            ForEach(PoolView.allCases) { v in
                let n = all.filter(v.matches).count
                Button { view = v } label: {
                    Text("\(v.title)  \(n)").font(.dsSmall).foregroundStyle(view == v ? Theme.ink : Theme.ink2)
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(view == v ? Theme.sel : .clear, in: .rect(cornerRadius: Radius.tag))
                }
                .buttonStyle(.plain)
            }
            ToggleChip(title: "Hide on plate", isOn: $hideOnPlate)
        } tools: {
            ValueMenu(title: "Group", options: PoolGroup.allCases.map { ($0, $0.title) }, selection: $group)
        } footer: {
            FreshnessLabel(prefix: "snapshot", date: desk.exportedAt, onRefresh: { desk.load() })
        } menu: { keys in
            Button("Add to Plate…") { addKeys = Array(keys).sorted() }
            Button("Open in Jira") { for k in keys { openJira(k) } }
            Button("Copy Keys") { copy(keys.sorted().joined(separator: " ")) }
            Button("Mark as Duplicate…") { dupFor = Array(keys).sorted() }
        } side: {
            if !selection.isEmpty {
                Rectangle().fill(Theme.sep).frame(width: 1)
                BugInspector(bugs: all.filter { selection.contains($0.key) }, onAdd: { addKeys = $0 })
                    .id(selection.sorted().joined(separator: ","))   // fresh fields per selection; old ones save on disappear
                    .frame(width: 300)
            }
        } empty: {
            EmptyStateView(systemImage: "ladybug", title: "No bugs in the snapshot",
                           message: "The pool reads ~/.config/devdeck/cutoff-desk.json. Ask Claude to “sync the desk to DevDeck” to fill it.",
                           actionTitle: "Show file") { NSWorkspace.shared.activateFileViewerSelecting([DeskStore.fileURL]) }
        }
        .overlay(alignment: .top) { if let e = desk.error ?? plate.error { ErrorBanner(message: e) } }
        .sheet(item: Binding(get: { addKeys.map { KeyList(keys: $0) } }, set: { addKeys = $0?.keys })) { k in
            AddToPlateSheet(keys: k.keys)
        }
        .alert("Mark as duplicate", isPresented: Binding(get: { dupFor != nil }, set: { if !$0 { dupFor = nil } })) {
            TextField("Duplicate of (SSE-…)", text: $dupOf)
            Button("Mark") {
                let k = dupOf.trimmingCharacters(in: .whitespaces).uppercased()
                if let keys = dupFor { plate.setTriage(Set(keys)) { $0.duplicateOf = k.isEmpty ? nil : k } }
                dupOf = ""; dupFor = nil
            }
            Button("Cancel", role: .cancel) { dupFor = nil }
        } message: { Text("Press D on selected bugs to mark them as duplicates of another ticket.") }
        .onAppear {   // debug snapshots: DEVDECK_SNAPSHOT_SHEET=add
            if ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_SHEET"] == "add" { addKeys = Array(all.prefix(2).map(\.key)) }
        }
        .background {
            Button("") { if !selection.isEmpty { addKeys = Array(selection).sorted() } }
                .keyboardShortcut("p", modifiers: .command).opacity(0)
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "dD")) { _ in
            guard !selection.isEmpty else { return .ignored }
            dupFor = Array(selection).sorted()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "emhEMH")) { press in
            guard !selection.isEmpty else { return .ignored }
            let effort: Effort = switch press.characters.lowercased() { case "e": .E; case "m": .M; default: .H }
            plate.setTriage(selection) { $0.effort = effort.rawValue }
            return .handled
        }
    }

    @TableColumnBuilder<PoolBug, KeyPathComparator<PoolBug>>
    private func columns(_ h: SortHeader<PoolBug>) -> some TableColumnContent<PoolBug, KeyPathComparator<PoolBug>> {
        TableColumn(h("Pri", \PoolBug.prioritySort), value: \PoolBug.prioritySort) { b in PriorityMark(priority: b.priority) }.width(min: 44, ideal: 52)
        TableColumn(h("Key", \PoolBug.keySort), value: \PoolBug.keySort) { b in Text(verbatim: b.key).font(.dsMonoSmall).foregroundStyle(Theme.ink2) }.width(min: 76, ideal: 84)
        TableColumn(h("Title", \PoolBug.title), value: \PoolBug.title) { b in
            HStack(spacing: 6) {
                Text(b.title).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1)
                if let d = b.duplicateOf, !d.isEmpty { TagPill(text: "dup of \(d)", tag: .grey) }
                if let w = b.waitingOn, !w.isEmpty { TagPill(text: "waiting: \(w)", tag: .orange) }
            }
        }
        .width(min: 200, ideal: 380)
        TableColumn(h("Area", \PoolBug.areaSort), value: \PoolBug.areaSort) { b in Text(b.area ?? "—").font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1) }
            .width(min: 60, ideal: 110)
        TableColumn(h("Jira", \PoolBug.jiraSort), value: \PoolBug.jiraSort) { b in if let s = b.jiraStatus { JiraPill(status: s) } }.width(min: 70, ideal: 96)
        TableColumn(h("Age", \PoolBug.ageSort), value: \PoolBug.ageSort) { b in Text(b.ageText).font(.dsSmall).foregroundStyle((b.ageDays ?? 0) > 180 ? Tag.orange.ink : Theme.ink2) }.width(min: 56, ideal: 64)
        TableColumn(h("Effort", \PoolBug.effortSort), value: \PoolBug.effortSort) { b in if let e = b.effort { EffortMeter(effort: e) } else { Text("—").foregroundStyle(Theme.ink3) } }.width(min: 70, ideal: 84)
        TableColumn(h("Fix", \PoolBug.fixSort), value: \PoolBug.fixSort) { b in FixStatePill(state: b.fix) }.width(min: 64, ideal: 76)
        TableColumn(h("PRs", \PoolBug.prSort), value: \PoolBug.prSort) { b in PoolPRCell(bug: b) }.width(min: 90, ideal: 170)
        TableColumn(h("Plate", \PoolBug.plateOrder), value: \PoolBug.plateOrder) { b in
            if let e = plate.entry(b.key), e.isOpen { PlateStagePill(stage: e.stage) }
        }
        .width(min: 60, ideal: 84)
    }

    private func filtered(_ all: [PoolBug]) -> [PoolBug] {
        var r = all.filter { view.matches($0) && (!hideOnPlate || !plate.isOnPlate($0.key)) }
        for i in r.indices { r[i].plateOrder = plate.entry(r[i].key).flatMap { $0.isOpen ? PlateStage.allCases.firstIndex(of: $0.stage) : nil } ?? 99 }
        return r
    }

    private func groupKey(_ b: PoolBug) -> String {
        switch group {
        case .none: ""
        case .area: b.area ?? "No area"
        case .effort: b.effort?.label ?? "No effort"
        case .release: desk.releaseNamed(b.release)?.name ?? "Unscheduled"
        }
    }

    private var groupOrder: [String] {
        switch group {
        case .effort: Effort.allCases.map(\.label) + ["No effort"]
        case .release: desk.releases.sorted { ($0.cutoffDate ?? .distantFuture) < ($1.cutoffDate ?? .distantFuture) }.map { $0.name ?? $0.id } + ["Unscheduled"]
        default: []
        }
    }

    private func openJira(_ key: String) {
        let link = desk.pool(triage: plate.triage).first(where: { $0.key == key })?.url.flatMap { URL(string: $0) } ?? jiraURL(key)
        if let link { NSWorkspace.shared.open(link) }
    }
}

private struct PoolPRCell: View {
    let bug: PoolBug
    var body: some View {
        HStack(spacing: 4) {
            if let pr = bug.prs.first(where: { $0.state == "open" }) ?? bug.prs.first {
                PRPill(repo: repoShort(pr.repo ?? ""), number: Int(pr.num ?? "") ?? 0,
                       state: pr.state == "merged" ? .merged : (pr.state == "open" ? .open : .draft), url: pr.url)
                    .help(bug.prs.map { "\($0.repo ?? "")#\($0.num ?? "") \($0.state ?? "")" }.joined(separator: "\n"))
            }
            if bug.prs.count > 1 { Text("+\(bug.prs.count - 1)").font(.dsCaption).foregroundStyle(Theme.ink3) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).clipped()
    }
}

func jiraURL(_ key: String) -> URL? {
    guard let base = ProcessInfo.processInfo.environment["DEVDECK_JIRA_BASE"] ?? UserDefaults.standard.string(forKey: "jiraBase") else { return nil }
    return URL(string: "\(base)/browse/\(key)")
}

func copy(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}

struct KeyList: Identifiable { var keys: [String]; var id: String { keys.joined(separator: ",") } }

// MARK: - Inspector (triage)

private struct BugInspector: View {
    let bugs: [PoolBug]
    let onAdd: ([String]) -> Void
    @ObservedObject private var plate = PlateStore.shared
    @ObservedObject private var desk = DeskStore.shared
    @EnvironmentObject private var store: ActionStore

    var body: some View {
        let keys = Set(bugs.map(\.key))
        let one = bugs.count == 1 ? bugs.first : nil
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if let b = one {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            PriorityMark(priority: b.priority, showLabel: true)
                            Text(verbatim: b.key).font(.dsMonoSmall).foregroundStyle(Theme.ink2).copyable(b.key)
                            Spacer()
                            if let s = b.jiraStatus { JiraPill(status: s) }
                        }
                        Text(b.title).font(.dsTitle).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        if let r = desk.releaseNamed(b.release) {
                            TagPill(text: "Tracked in \(r.name ?? r.id)", tag: .blue, systemImage: "flag")
                        }
                    }
                } else {
                    Text("\(bugs.count) bugs selected").font(.dsTitle).foregroundStyle(Theme.ink)
                    Text("Changes apply to all of them.").font(.dsSmall).foregroundStyle(Theme.ink2)
                }

                if let b = one, let e = plate.entry(b.key), e.isOpen {
                    Button { store.selectedActionID = AreaNav.item(b.key) } label: {
                        Label("On your plate · \(e.stage.label)", systemImage: "tray.full")
                    }
                    .buttonStyle(.dsSecondary)
                } else {
                    Button { onAdd(bugs.map(\.key).sorted()) } label: { Label("Add to Plate…", systemImage: "plus") }
                        .buttonStyle(.dsPrimary).help("⌘P")
                }

                field("Effort") {
                    HStack(spacing: 4) {
                        ForEach(Effort.allCases, id: \.self) { e in
                            let on = one?.effort == e || (one == nil && bugs.allSatisfy { $0.effort == e })
                            Button { plate.setTriage(keys) { $0.effort = e.rawValue } } label: {
                                Text(e.rawValue).font(.dsSmall.weight(.medium))
                                    .frame(width: 34, height: 24)
                                    .background(on ? e.tag.fill : Theme.seg, in: .rect(cornerRadius: Radius.tag))
                                    .foregroundStyle(on ? e.tag.ink : Theme.ink2)
                            }
                            .buttonStyle(.plain).help(e.label)
                        }
                    }
                }
                Text("Keys: E, M, H set effort; D marks duplicates.").font(.dsCaption).foregroundStyle(Theme.ink3)

                TriageField(title: "Area", value: one?.area, keys: keys, path: \.area, placeholder: "e.g. Builder › Logic")
                TriageField(title: "Setup", value: one?.setup, keys: keys, path: \.setup, placeholder: "What a repro needs", multiline: true)
                TriageField(title: "Note", value: one?.note, keys: keys, path: \.note, placeholder: "Your notes", multiline: true)
                TriageField(title: "Waiting on", value: one?.waitingOn, keys: keys, path: \.waitingOn, placeholder: "Person or team")
                TriageField(title: "Duplicate of", value: one?.duplicateOf, keys: keys, path: \.duplicateOf, placeholder: "SSE-…")

                if let b = one {
                    HStack {
                        if let u = b.url.flatMap({ URL(string: $0) }) { Button("Open in Jira") { NSWorkspace.shared.open(u) }.buttonStyle(.dsSecondary) }
                        Button("Copy key") { copy(b.key) }.buttonStyle(.dsPlain)
                    }
                }
            }
            .padding(Space.l)
        }
        .background(Theme.page)
    }

    private func field<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.dsCaption).foregroundStyle(Theme.ink2)
            c()
        }
    }
}

/// A triage text field that saves on submit / focus loss. With several bugs selected it starts empty.
private struct TriageField: View {
    let title: String
    let value: String?
    let keys: Set<String>
    let path: WritableKeyPath<TriageEdit, String?>
    let placeholder: String
    var multiline = false
    @ObservedObject private var plate = PlateStore.shared
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.dsCaption).foregroundStyle(Theme.ink2)
            TextField(placeholder, text: $text, axis: multiline ? .vertical : .horizontal)
                .textFieldStyle(.roundedBorder).font(.dsBody)
                .lineLimit(multiline ? 2...5 : 1...1)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, f in if !f { commit() } }
        }
        .onAppear { text = value ?? "" }
        .onDisappear(perform: commit)
    }

    private func commit() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t != (value ?? "") else { return }
        plate.setTriage(keys) { $0[keyPath: path] = t.isEmpty ? nil : t }
    }
}

// MARK: - Add to plate

struct AddToPlateSheet: View {
    let keys: [String]
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared
    @State private var target: String?? = nil     // .some(nil) = unscheduled

    var body: some View {
        let releases = desk.upcomingReleases.filter { ($0.cutoffDate ?? .distantFuture) < Date().addingTimeInterval(90 * 86_400) }
        let chosen: String?? = target ?? .some(releases.first?.id)
        let after = plate.count(in: chosen ?? nil) + keys.filter { !plate.isOnPlate($0) || plate.entry($0)?.release != chosen ?? nil }.count
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(keys.count == 1 ? "Add \(keys[0]) to your plate" : "Add \(keys.count) bugs to your plate")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("Pick the release you're aiming for. You can change it later.").font(.dsSmall).foregroundStyle(Theme.ink2)
            }
            .padding(.horizontal, Space.xl).padding(.top, 18).padding(.bottom, 12)

            VStack(spacing: 2) {
                ForEach(releases) { r in
                    row(id: r.id, title: r.name ?? r.id, cutoff: r.cutoffDate, count: plate.count(in: r.id), on: chosen == .some(r.id))
                }
                row(id: nil, title: "Unscheduled", cutoff: nil, count: plate.count(in: nil), on: chosen == .some(nil))
            }
            .padding(.horizontal, Space.l)

            if after > plate.capacity, chosen != .some(nil) {
                ErrorBanner(message: "That makes \(after) items for this release; you usually take \(plate.capacity). Fine if they're small.", level: .warning)
                    .padding(.horizontal, Space.l).padding(.top, Space.m)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.dsSecondary).keyboardShortcut(.cancelAction)
                Button("Add to Plate") { plate.add(keys, release: chosen ?? nil); dismiss() }
                    .buttonStyle(.dsPrimary).keyboardShortcut(.return, modifiers: .command).help("⌘⏎")
            }
            .padding(Space.l)
        }
        .frame(width: 460)
        .background(Theme.page)
    }

    private func row(id: String?, title: String, cutoff: Date?, count: Int, on: Bool) -> some View {
        Button { target = .some(id) } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? Theme.accentInk : Theme.ink3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.dsBody).foregroundStyle(Theme.ink)
                    if let cutoff {
                        Text("Cutoff \(ReleaseHeader.cutoffText(cutoff))").font(.dsSmall).foregroundStyle(Theme.ink2)
                    } else {
                        Text("No release yet").font(.dsSmall).foregroundStyle(Theme.ink2)
                    }
                }
                Spacer()
                if let cutoff {
                    TagPill(text: ReleaseHeader.countdown(to: cutoff), tag: ReleaseHeader.urgency(cutoff))
                }
                Text("\(count) on plate").font(.dsSmall).foregroundStyle(Theme.ink2).frame(width: 70, alignment: .trailing)
            }
            .padding(.horizontal, 10).frame(height: 44)
            .background(on ? Theme.sel : .clear, in: .rect(cornerRadius: Radius.card))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - My plate

struct MyPlateView: View {
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @AppStorage("plate.mode") private var mode = "board"
    @AppStorage("plate.blockedOnly") private var blockedOnly = false
    @State private var selection = Set<String>()
    @State private var search = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_SEARCH"] ?? ""

    var body: some View {
        let pool = Dictionary(desk.pool(triage: plate.triage).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        if mode == "list" && !plate.open.isEmpty { listPage(pool) } else { boardPage(pool) }
    }

    @ViewBuilder private var modeControls: some View {
        Picker("", selection: $mode) {
            Label("Board", systemImage: "rectangle.split.3x1").tag("board")
            Label("List", systemImage: "list.bullet").tag("list")
        }
        .pickerStyle(.segmented).labelsHidden().frame(width: 150)
        ToggleChip(title: "Blocked", isOn: $blockedOnly)
    }

    private var poolButton: some View {
        Button { store.selectedActionID = DeskNav.bugs } label: { Label("Bug pool", systemImage: "ladybug") }.buttonStyle(.dsSecondary)
    }

    static let sortKeys: [SortKey<PlateRow>] = [
        SortKey("priority", "Priority", \PlateRow.prioritySort), SortKey("key", "Key", \PlateRow.keySort), SortKey("title", "Title", \PlateRow.title),
        SortKey("release", "Release", \PlateRow.releaseSort), SortKey("stage", "Stage", \PlateRow.stageSort), SortKey("next", "Next step", \PlateRow.next),
        SortKey("effort", "Effort", \PlateRow.effortSort), SortKey("age", "Age", \PlateRow.ageSort),
    ]

    private func listPage(_ pool: [String: PoolBug]) -> some View {
        let rows = plate.open.filter { !blockedOnly || $0.stage == .blocked }.map { row($0, pool[$0.key]) }
        let releases = desk.releases.sorted { ($0.cutoffDate ?? .distantFuture) < ($1.cutoffDate ?? .distantFuture) }
        return DataTable(noun: "item", rows: rows, total: plate.open.count, search: { searchText($0.entry, pool[$0.id]) },
                         sortKeys: Self.sortKeys, defaultSort: "stage:a,priority:a", sortStorage: "plate.sortKeys", selection: $selection,
                         group: { $0.releaseName }, groupOrder: releases.map { $0.name ?? $0.id } + ["Unscheduled"],
                         primary: { store.selectedActionID = AreaNav.item($0) }, query: $search, columns: columns) {
            modeControls
        } tools: {
            untrackedMenu
            poolButton
        } menu: { keys in
            if keys.count == 1, let k = keys.first, let e = plate.entry(k) { stageMenu(e) }
            else { Button("Copy Keys") { copy(keys.sorted().joined(separator: " ")) } }
        }
        .overlay(alignment: .top) { if let e = plate.error { ErrorBanner(message: e) } }
    }

    @TableColumnBuilder<PlateRow, KeyPathComparator<PlateRow>>
    private func columns(_ h: SortHeader<PlateRow>) -> some TableColumnContent<PlateRow, KeyPathComparator<PlateRow>> {
        TableColumn(h("Pri", \PlateRow.prioritySort), value: \PlateRow.prioritySort) { r in PriorityMark(priority: r.priority) }.width(min: 40, ideal: 48)
        TableColumn(h("Key", \PlateRow.keySort), value: \PlateRow.keySort) { r in Text(verbatim: r.id).font(.dsMonoSmall).foregroundStyle(Theme.ink2) }.width(min: 76, ideal: 88)
        TableColumn(h("Title", \PlateRow.title), value: \PlateRow.title) { r in Text(r.title).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1) }.width(min: 200, ideal: 380)
        TableColumn(h("Release", \PlateRow.releaseSort), value: \PlateRow.releaseSort) { r in Text(r.releaseName).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1) }.width(min: 80, ideal: 130)
        TableColumn(h("Stage", \PlateRow.stageSort), value: \PlateRow.stageSort) { r in PlateStagePill(stage: r.entry.stage) }.width(min: 80, ideal: 100)
        TableColumn(h("Next step", \PlateRow.next), value: \PlateRow.next) { r in Text(r.next).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1) }.width(min: 100, ideal: 180)
        TableColumn(h("Effort", \PlateRow.effortSort), value: \PlateRow.effortSort) { r in if let e = r.effort { EffortMeter(effort: e) } else { Text("—").foregroundStyle(Theme.ink3) } }.width(min: 64, ideal: 80)
        TableColumn(h("Age", \PlateRow.ageSort), value: \PlateRow.ageSort) { r in Text(ageText(r.entry.pickedAt)).font(.dsSmall).foregroundStyle(Theme.ink3) }.width(min: 44, ideal: 56)
    }

    /// List view's stand-in for the board's "Untracked work" section.
    @ViewBuilder private var untrackedMenu: some View {
        let keys = Set(plate.entries.map(\.key))
        let loose = hatch.tickets.filter { !keys.contains($0.key) }
        if !loose.isEmpty {
            Menu("Untracked \(loose.count)") {
                ForEach(loose) { t in
                    Menu(t.key + (t.status?.ticket?.summary.map { " · " + $0 } ?? "")) {
                        Button("Add to Plate") { plate.add([t.key], release: desk.upcomingReleases.first?.id) }
                        Button("Open") { store.selectedActionID = HatchNav.ticket(t.key) }
                    }
                }
            }
            .menuStyle(.borderlessButton).fixedSize()
            .help("Tickets with a branch or workspace that aren't on your plate")
        }
    }

    private func boardPage(_ pool: [String: PoolBug]) -> some View {
        let entries = plate.open.filter { (!blockedOnly || $0.stage == .blocked) && matches($0, pool[$0.key]) }
        return VStack(spacing: 0) {
            FilterBarShell {
                modeControls
            } trailing: {
                Text(entries.count == plate.open.count ? "\(plate.open.count) open" : "\(entries.count) of \(plate.open.count) open")
                    .font(.dsSmall).foregroundStyle(Theme.ink2)
                TextField("Search", text: $search).textFieldStyle(.roundedBorder).frame(width: 180)
                poolButton
            }
            if let e = plate.error { ErrorBanner(message: e) }
            if plate.open.isEmpty {
                EmptyStateView(systemImage: "tray", title: "Your plate is empty",
                               message: "Pick bugs from the pool and aim them at a release. They move across the board as you work.",
                               actionTitle: "Open bug pool") { store.selectedActionID = DeskNav.bugs }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                EmptyStateView(systemImage: "magnifyingglass", title: "No matches",
                               message: search.isEmpty ? "Nothing on your plate is blocked." : "Nothing on your plate matches “\(search)”.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: Space.xl) {
                        ForEach(groups(entries), id: \.id) { g in
                            VStack(alignment: .leading, spacing: Space.s) {
                                if let r = g.release {
                                    ReleaseHeader(name: r.name ?? r.id, cutoff: r.cutoffDate, ships: r.releaseDate, itemCount: g.items.count)
                                } else {
                                    Text("Unscheduled · \(g.items.count)").font(.dsSection).foregroundStyle(Theme.ink)
                                }
                                board(g, pool: pool)
                            }
                        }
                        untracked
                    }
                    .padding(Space.xl)
                }
            }
        }
        .background(Theme.page)
    }

    struct Group { var id: String; var release: DeskRelease?; var items: [PlateEntry] }

    private func groups(_ entries: [PlateEntry]) -> [Group] {
        var out: [Group] = []
        let ordered = desk.releases.sorted { ($0.cutoffDate ?? .distantFuture) < ($1.cutoffDate ?? .distantFuture) }
        for r in ordered {
            let items = entries.filter { $0.release == r.id }
            if !items.isEmpty { out.append(Group(id: r.id, release: r, items: items)) }
        }
        let known = Set(ordered.map(\.id))
        let rest = entries.filter { $0.release == nil || !known.contains($0.release!) }
        if !rest.isEmpty { out.append(Group(id: "~", release: nil, items: rest)) }
        return out
    }

    private func board(_ g: Group, pool: [String: PoolBug]) -> some View {
        HStack(alignment: .top, spacing: Space.s) {
            ForEach(PlateStage.boardColumns) { stage in
                let items = g.items.filter { ($0.stage == .blocked ? PlateStage.fixing : $0.stage) == stage }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Text(stage.label).font(.dsCaption.weight(.semibold)).foregroundStyle(Theme.ink2)
                        Text("\(items.count)").font(.dsCaption).foregroundStyle(Theme.ink3)
                    }
                    .padding(.horizontal, 4)
                    ForEach(items) { e in card(e, pool: pool) }
                    Color.clear.frame(height: 24)
                }
                .frame(width: 210, alignment: .topLeading)
                .padding(6)
                .background(Theme.side.opacity(0.6), in: .rect(cornerRadius: Radius.card))
                .dropDestination(for: String.self) { keys, _ in
                    for k in keys {
                        plate.setStage(k, stage)
                        if plate.entry(k)?.release != g.release?.id { plate.setRelease(k, g.release?.id) }
                    }
                    return true
                }
            }
        }
    }

    private func card(_ e: PlateEntry, pool: [String: PoolBug]) -> some View {
        let b = pool[e.key]
        let signal = StageSignal.suggested(hatch.tickets.first { $0.key == e.key })
        return KanbanCard(key: e.key, title: b?.title ?? e.key, effort: b?.effort, urgent: b?.isUrgent ?? false,
                          blocker: e.stage == .blocked ? "Blocked on \(e.blockedOn ?? "someone")" : (e.stageOverride && signal != nil && signal != e.stage ? "Signals say \(signal!.label)" : nil),
                          nextStep: e.nextStep ?? defaultNext(e), age: ageText(e.pickedAt), worktree: e.worktree.map { ($0 as NSString).lastPathComponent },
                          isNew: Date().timeIntervalSince(e.pickedAt) < 86_400,
                          onNext: { store.selectedActionID = AreaNav.item(e.key) })
            .textSelection(.disabled)   // selectable text would swallow the row's click
            .onTapGesture { store.selectedActionID = AreaNav.item(e.key) }
            .draggable(e.key)
            .contextMenu { stageMenu(e) }
    }

    @ViewBuilder private func stageMenu(_ e: PlateEntry) -> some View {
        Menu("Move to") { ForEach(PlateStage.boardColumns + [.shipped]) { s in Button(s.label) { plate.setStage(e.key, s) } } }
        Menu("Release") {
            ForEach(desk.upcomingReleases) { r in Button(r.name ?? r.id) { plate.setRelease(e.key, r.id) } }
            Button("Unscheduled") { plate.setRelease(e.key, nil) }
        }
        Divider()
        Button("Copy Key") { copy(e.key) }
        if let b = e.branch ?? hatch.tickets.first(where: { $0.key == e.key })?.branch { Button("Copy Branch") { copy(b) } }
        if let w = e.worktree { Button("Copy Worktree Path") { copy(w) } }
        Button("Open") { store.selectedActionID = AreaNav.item(e.key) }
        Button("Remove from Plate") { plate.remove(e.key) }
    }

    // MARK: List (sortable table)

    /// Key, title, area, notes, next step, release and branch, case-insensitive.
    private func matches(_ e: PlateEntry, _ b: PoolBug?) -> Bool {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || searchText(e, b).lowercased().contains(q)
    }

    private func searchText(_ e: PlateEntry, _ b: PoolBug?) -> String {
        let release = desk.releaseNamed(e.release)?.name ?? e.release ?? ""
        return [e.key, b?.title ?? "", b?.area ?? "", e.notes, e.repro, e.nextStep ?? defaultNext(e), release, e.branch ?? "", e.stage.label]
            .joined(separator: " ")
    }

    private func row(_ e: PlateEntry, _ b: PoolBug?) -> PlateRow {
        let r = desk.releaseNamed(e.release)
        return PlateRow(entry: e, title: b?.title ?? e.key, priority: b?.priority, prioritySort: b?.prioritySort ?? 5,
                        keySort: Int(e.key.split(separator: "-").last ?? "") ?? 0,
                        releaseName: r?.name ?? e.release ?? "Unscheduled",
                        releaseSort: r?.cutoffDate?.timeIntervalSince1970 ?? .greatestFiniteMagnitude,
                        stageSort: PlateStage.allCases.firstIndex(of: e.stage) ?? 99,
                        next: e.nextStep ?? defaultNext(e), effort: b?.effort, effortSort: b?.effortSort ?? 9,
                        ageSort: e.pickedAt.timeIntervalSince1970)
    }

    @ViewBuilder private var untracked: some View {
        let keys = Set(plate.entries.map(\.key))
        let loose = hatch.tickets.filter { !keys.contains($0.key) }
        if !loose.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Untracked work · \(loose.count)").font(.dsSection).foregroundStyle(Theme.ink)
                Text("Tickets with a branch or workspace that aren't on your plate.").font(.dsSmall).foregroundStyle(Theme.ink2)
                ForEach(loose) { t in
                    HStack(spacing: 10) {
                        Text(verbatim: t.key).font(.dsMonoSmall).foregroundStyle(Theme.ink2).copyable(t.key).frame(width: 84, alignment: .leading)
                        Text(t.status?.ticket?.summary ?? t.branch ?? "").font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer()
                        if let s = StageSignal.suggested(t) { PlateStagePill(stage: s) }
                        Button("Add to Plate") { plate.add([t.key], release: desk.upcomingReleases.first?.id) }.buttonStyle(.dsSecondary)
                        Button("Open") { store.selectedActionID = HatchNav.ticket(t.key) }.buttonStyle(.dsPlain)
                    }
                    .frame(height: Metric.rowRich)
                }
            }
            .frame(maxWidth: 900, alignment: .leading)
        }
    }
}

/// One row of the plate's list table, with sortable values precomputed.
struct PlateRow: Identifiable {
    let entry: PlateEntry
    var id: String { entry.key }
    let title: String
    let priority: String?
    let prioritySort: Int
    let keySort: Int
    let releaseName: String
    let releaseSort: Double
    let stageSort: Int
    let next: String
    let effort: Effort?
    let effortSort: Int
    let ageSort: Double
}

func defaultNext(_ e: PlateEntry) -> String {
    switch e.stage {
    case .picked: "Start working"
    case .reproducing: "Reproduce locally"
    case .fixing: e.cases.isEmpty ? "Write test cases" : "Push & open PR"
    case .inReview: "Address review"
    case .inSquad: "Deploy to staging"
    case .onStaging: "Verify on staging"
    case .inRelease: "Wait for release"
    case .shipped: "Done"
    case .blocked: "Chase \(e.blockedOn ?? "blocker")"
    case .dropped: "—"
    }
}

func ageText(_ d: Date) -> String {
    let days = Int(Date().timeIntervalSince(d) / 86_400)
    return days == 0 ? "today" : "\(days)d"
}

// MARK: - Done this month

/// One shipped plate item as a table row.
struct DoneRow: Identifiable {
    let entry: PlateEntry
    let title: String
    let release: String
    let effort: Effort?
    var id: String { entry.key }
    var keySort: Int { Int(entry.key.split(separator: "-").last ?? "") ?? 0 }
    var effortSort: Int { effort.flatMap { Effort.allCases.firstIndex(of: $0) } ?? 9 }
    var cycleDays: Double { ((entry.shippedAt ?? Date()).timeIntervalSince(entry.pickedAt) / 86_400).rounded(.up) }
    var shipped: Double { entry.shippedAt?.timeIntervalSince1970 ?? 0 }
}

struct DoneThisMonthView: View {
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared
    @EnvironmentObject private var store: ActionStore
    @State private var selection = Set<String>()

    static let sortKeys: [SortKey<DoneRow>] = [
        SortKey("key", "Key", \DoneRow.keySort), SortKey("title", "Title", \DoneRow.title), SortKey("release", "Release", \DoneRow.release),
        SortKey("effort", "Effort", \DoneRow.effortSort), SortKey("cycle", "Cycle time", \DoneRow.cycleDays), SortKey("shipped", "Shipped", \DoneRow.shipped),
    ]

    var body: some View {
        let since = Date().addingTimeInterval(-30 * 86_400)
        let pool = Dictionary(desk.pool(triage: plate.triage).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let rows = plate.entries.filter { $0.stage == .shipped && ($0.shippedAt ?? .distantPast) > since }.map { e in
            DoneRow(entry: e, title: pool[e.key]?.title ?? e.key,
                    release: desk.releaseNamed(e.release).map { $0.name ?? $0.id } ?? "—", effort: pool[e.key]?.effort)
        }
        DataTable(noun: "bug", rows: rows, total: rows.count, search: { "\($0.id) \($0.title) \($0.release)" },
                  sortKeys: Self.sortKeys, defaultSort: "shipped:d", sortStorage: "done.sortKeys", selection: $selection,
                  primary: { store.selectedActionID = AreaNav.item($0) }, columns: columns) {
            if !rows.isEmpty {
                HStack(spacing: Space.xl) {
                    stat("\(rows.count)", "shipped")
                    stat(String(format: "%.1fd", rows.map(\.cycleDays).reduce(0, +) / Double(rows.count)), "average cycle time")
                    stat("\(rows.filter { $0.effort == .E || $0.effort == .EM }.count)", "easy wins")
                }
            }
        } menu: { keys in
            Button("Open") { if let k = keys.first { store.selectedActionID = AreaNav.item(k) } }.disabled(keys.count != 1)
            Button("Copy Keys") { copy(keys.sorted().joined(separator: " ")) }
        } empty: {
            EmptyStateView(systemImage: "checkmark.circle", title: "Nothing shipped this month yet",
                           message: "Bugs you take from your plate to Shipped show here with their release and cycle time.")
        }
    }

    @TableColumnBuilder<DoneRow, KeyPathComparator<DoneRow>>
    private func columns(_ h: SortHeader<DoneRow>) -> some TableColumnContent<DoneRow, KeyPathComparator<DoneRow>> {
        TableColumn(h("Key", \DoneRow.keySort), value: \DoneRow.keySort) { r in Text(verbatim: r.id).font(.dsMonoSmall).foregroundStyle(Theme.ink2) }.width(min: 76, ideal: 88)
        TableColumn(h("Title", \DoneRow.title), value: \DoneRow.title) { r in Text(r.title).font(.dsBody).foregroundStyle(Theme.ink).lineLimit(1) }.width(min: 200, ideal: 420)
        TableColumn(h("Release", \DoneRow.release), value: \DoneRow.release) { r in Text(r.release).font(.dsSmall).foregroundStyle(Theme.ink2).lineLimit(1) }.width(min: 80, ideal: 140)
        TableColumn(h("Effort", \DoneRow.effortSort), value: \DoneRow.effortSort) { r in if let e = r.effort { EffortMeter(effort: e) } else { Text("—").foregroundStyle(Theme.ink3) } }.width(min: 64, ideal: 84)
        TableColumn(h("Cycle", \DoneRow.cycleDays), value: \DoneRow.cycleDays) { r in Text(String(format: "%.0fd", r.cycleDays)).font(.dsSmall).foregroundStyle(Theme.ink2) }.width(min: 44, ideal: 60)
        TableColumn(h("Shipped", \DoneRow.shipped), value: \DoneRow.shipped) { r in
            Text(r.entry.shippedAt.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—").font(.dsSmall).foregroundStyle(Theme.ink3)
        }
        .width(min: 70, ideal: 100)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.dsBody.weight(.semibold)).foregroundStyle(Theme.ink)
            Text(l).font(.dsCaption).foregroundStyle(Theme.ink2)
        }
    }
}
