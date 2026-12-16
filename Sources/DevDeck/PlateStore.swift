import Foundation
import SwiftUI

// The plate: bugs you're working on and how far each has got. It holds only local workflow state, in
// ~/Library/Application Support/DevDeck/plate.json: stage, next step, repro, setup, test cases, notes,
// worktree, when you picked it. Anything the desk file (`DeskStore`) knows is read from the desk and
// never copied here: which release a ticket is in, its title, Jira status, PRs, branch, and its testing
// record (effort, area, setup, fix note). Changing one of those from the plate writes the desk file.
// Every ticket in a live desk release is on the plate (`followDesk` adds an entry for it).

struct PlateEntry: Codable, Identifiable, Hashable {
    struct TestCase: Codable, Hashable, Identifiable {
        var id = UUID()
        var name: String
        var expected: String = ""
        var result: Bool?            // nil: not run, true ✓, false ✗
        init(name: String, expected: String = "") { self.name = name; self.expected = expected }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            expected = try c.decodeIfPresent(String.self, forKey: .expected) ?? ""
            result = try c.decodeIfPresent(Bool.self, forKey: .result)
        }
    }
    struct SetupItem: Codable, Hashable, Identifiable {
        var id = UUID()
        var text: String
        var done = false
        init(text: String) { self.text = text }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
            done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        }
    }

    var key: String
    var stage: PlateStage = .picked
    var stageOverride = false        // true: the user set the stage; signals only hint
    var pickedAt = Date()
    var worktree: String?
    var branch: String?              // legacy, written by hand / Claude; the desk's and hatch's branch win (`PlateStore.branch`)
    var nextStep: String?
    var blockedOn: String?
    var blockedSince: Date?
    var droppedReason: String?
    var shippedAt: Date?
    var announcedAt: Date?
    var releaseFlockAt: Date?        // when you started the release PR's Flock review from DevDeck           // when you posted the release PR to the release channel (DevDeck never posts)
    var releasePR: String?           // a release PR URL you pasted, when the desk has none yet
    var notes: String = ""
    var repro: String = ""
    var setup: [SetupItem] = []
    var cases: [TestCase] = []
    var id: String { key }

    var isOpen: Bool { stage != .shipped && stage != .dropped }

    init(key: String, stage: PlateStage = .picked) { self.key = key; self.stage = stage }

    /// Every field but `key` may be missing (hand- or Claude-written files). An old `release` key is
    /// ignored here; `PlateFile` reads it once to migrate it to the desk.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        stage = (try? c.decodeIfPresent(PlateStage.self, forKey: .stage)) ?? .picked
        stageOverride = try c.decodeIfPresent(Bool.self, forKey: .stageOverride) ?? false
        pickedAt = try c.decodeIfPresent(Date.self, forKey: .pickedAt) ?? Date()
        worktree = try c.decodeIfPresent(String.self, forKey: .worktree)
        branch = try c.decodeIfPresent(String.self, forKey: .branch)
        nextStep = try c.decodeIfPresent(String.self, forKey: .nextStep)
        blockedOn = try c.decodeIfPresent(String.self, forKey: .blockedOn)
        blockedSince = try c.decodeIfPresent(Date.self, forKey: .blockedSince)
        droppedReason = try c.decodeIfPresent(String.self, forKey: .droppedReason)
        shippedAt = try c.decodeIfPresent(Date.self, forKey: .shippedAt)
        announcedAt = try c.decodeIfPresent(Date.self, forKey: .announcedAt)
        releaseFlockAt = try c.decodeIfPresent(Date.self, forKey: .releaseFlockAt)
        releasePR = try c.decodeIfPresent(String.self, forKey: .releasePR)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        repro = try c.decodeIfPresent(String.self, forKey: .repro) ?? ""
        setup = try c.decodeIfPresent([SetupItem].self, forKey: .setup) ?? []
        cases = try c.decodeIfPresent([TestCase].self, forKey: .cases) ?? []
    }
}

/// Local triage for one bug: only what the desk has no field for (waiting on, duplicate of).
/// `effort`, `area`, `setup` and `note` are legacy: the desk's `testing` record owns them now. Old
/// values are moved to the desk once (`followDesk`) and only fill in where the desk has none.
struct TriageEdit: Codable, Hashable {
    var effort: String?
    var area: String?
    var setup: String?
    var note: String?
    var waitingOn: String?
    var duplicateOf: String?

    /// The desk `testing` field a triage field maps to, if the desk owns it.
    static func deskField(_ path: WritableKeyPath<TriageEdit, String?>) -> String? {
        switch path {
        case \TriageEdit.effort: "effort"
        case \TriageEdit.area: "area"
        case \TriageEdit.setup: "setup"
        case \TriageEdit.note: "fixNote"
        default: nil
        }
    }
    static let deskPaths: [WritableKeyPath<TriageEdit, String?>] = [\.effort, \.area, \.setup, \.note]
}

private struct PlateFile: Codable {
    var version = 1
    var entries: [PlateEntry] = []
    var triage: [String: TriageEdit] = [:]
    var capacity: Int?
    /// key → release id from files written before the desk owned release membership. Read, never written.
    var legacyReleases: [String: String] = [:]
    private struct LegacyRelease: Decodable { var key: String; var release: String? }
    enum CodingKeys: String, CodingKey { case version, entries, triage, capacity }

    init(entries: [PlateEntry], triage: [String: TriageEdit], capacity: Int?) { self.entries = entries; self.triage = triage; self.capacity = capacity }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        entries = try c.decodeIfPresent([PlateEntry].self, forKey: .entries) ?? []
        triage = try c.decodeIfPresent([String: TriageEdit].self, forKey: .triage) ?? [:]
        capacity = try c.decodeIfPresent(Int.self, forKey: .capacity)
        for l in (try? c.decodeIfPresent([LegacyRelease].self, forKey: .entries)) ?? [] {
            if let r = l.release { legacyReleases[l.key] = r }
        }
    }
}

/// What `hatch status` says about a ticket, as a plate stage.
enum StageSignal {
    /// In release only once the release PR is merged (desk `releasePrs`); a release PR that is only
    /// open leaves the ticket in squad / on staging.
    @MainActor
    static func suggested(_ entry: HatchStore.TicketEntry?) -> PlateStage? {
        if let k = entry?.key, let prs = DeskStore.shared.releaseTicket(k)?.releasePrs, !prs.isEmpty,
           prs.allSatisfy({ $0.state == "merged" }) { return .inRelease }
        guard let s = entry?.status else { return entry?.branch == nil ? nil : .fixing }
        let branches = s.currentBranches
        let prs = branches.flatMap { $0.pull_requests ?? [] }
        let merged = prs.contains { $0.merged_at != nil || $0.state == "merged" }
        if prs.contains(where: { $0.base?.hasPrefix("release/") == true && ($0.merged_at != nil || $0.state == "merged") }) { return .inRelease }
        if (s.deployments ?? []).contains(where: { $0.outcome == "succeeded" }) { return .onStaging }
        if !(s.squad_branches ?? []).isEmpty || (merged && prs.contains { $0.base?.hasPrefix("sse-squad-") == true }) { return .inSquad }
        if prs.contains(where: { $0.state == "open" }) { return .inReview }
        if branches.contains(where: { $0.remote_exists == true }) || entry?.branch != nil { return .fixing }
        return nil
    }
}

@MainActor
final class PlateStore: ObservableObject {
    static let shared = PlateStore()

    @Published private(set) var entries: [PlateEntry] = []
    @Published private(set) var triage: [String: TriageEdit] = [:]
    @Published private(set) var error: String?
    @Published var capacity = 6
    private var watcher: DispatchSourceFileSystemObject?
    private var lastWrite: Date?
    private var unreadable = false
    private var legacyReleases: [String: String] = [:]
    private var following = false
    private var loaded = false   // followDesk must never add to (and save over) a plate it hasn't read

    static let fileURL: URL = {
        if let p = ProcessInfo.processInfo.environment["DEVDECK_PLATE_FILE"] { return URL(fileURLWithPath: p) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DevDeck/plate.json")
    }()

    var open: [PlateEntry] { entries.filter(\.isOpen) }
    func entry(_ key: String) -> PlateEntry? { entries.first { $0.key == key } }
    func isOnPlate(_ key: String) -> Bool { entry(key)?.isOpen == true }
    /// The desk release a ticket is in (nil: unscheduled). The plate stores none of its own.
    func release(of key: String) -> String? { DeskStore.shared.release(of: key)?.id }
    func count(in release: String?) -> Int { open.filter { self.release(of: $0.key) == release }.count }
    /// Branch for a ticket: the desk's, then the one hatch found, then a legacy plate value.
    func branch(of key: String, hatch: HatchStore) -> String? {
        DeskStore.shared.releaseTicket(key)?.branch ?? hatch.tickets.first { $0.key == key }?.branch ?? entry(key)?.branch
    }
    /// Open plate items in a release that haven't reached it yet (not In release / Shipped).
    func unmerged(in release: String) -> [PlateEntry] {
        open.filter { self.release(of: $0.key) == release && $0.stage != .inRelease && $0.stage != .shipped }
    }
    /// A ticket in a live desk release is always on the plate; take it out of the release instead.
    func canRemove(_ key: String) -> Bool { !DeskStore.shared.liveReleaseTickets.contains { $0.ticket.key == key } }

    func start() {
        load()
        guard watcher == nil else { return }
        let dir = Self.fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = Darwin.open(dir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if let w = self.lastWrite, Date().timeIntervalSince(w) < 1 { return }   // our own save
                self.load()
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        watcher = src
    }

    func load() {
        guard let data = try? Data(contentsOf: Self.fileURL) else {
            entries = []; triage = [:]; error = nil; loaded = true
            if DeskStore.shared.snapshot != nil { followDesk(DeskStore.shared) }
            return
        }
        do {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            let f = try dec.decode(PlateFile.self, from: data)
            entries = f.entries; triage = f.triage; capacity = f.capacity ?? 6; error = nil; unreadable = false
            legacyReleases = f.legacyReleases
            loaded = true
            if DeskStore.shared.snapshot != nil { followDesk(DeskStore.shared) }
        } catch {
            unreadable = true
            self.error = "Couldn't read plate.json (\(error.localizedDescription)). Changes aren't saved until it's fixed; a copy is in plate.json.bad."
            try? FileManager.default.removeItem(at: Self.fileURL.appendingPathExtension("bad"))
            try? FileManager.default.copyItem(at: Self.fileURL, to: Self.fileURL.appendingPathExtension("bad"))
        }
    }

    private func save() {
        guard !unreadable else { return }   // never overwrite a file we couldn't read
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(PlateFile(entries: entries, triage: triage, capacity: capacity)) else { return }
        lastWrite = Date()
        do {
            try FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: Self.fileURL, options: .atomic)
            error = nil
        } catch {
            self.error = "Couldn't save plate.json: \(error.localizedDescription)"
        }
    }

    // MARK: Following the desk

    /// Stage a desk ticket's `status` implies (Claude keeps it current from GitHub / Hatch).
    static func deskStage(_ status: String?) -> PlateStage? {
        switch status?.lowercased() {
        case "merged", "in-release", "released": .inRelease
        case "squad", "in-squad": .inSquad
        case "staging", "on-staging": .onStaging
        case "in-review", "review", "pr-open", "pr": .inReview
        case "fixing", "in-progress", "doing": .fixing
        default: nil
        }
    }

    /// Runs whenever the desk or the plate file loads: every live desk-release ticket gets a plate
    /// entry (stage from the desk's status), open entries the user hasn't staged by hand move forward
    /// to that stage, and values from older plate files move to the desk once.
    func followDesk(_ desk: DeskStore) {
        guard loaded, !following, !unreadable else { return }
        following = true
        defer { following = false }
        var changed = false
        for (_, t) in desk.liveReleaseTickets {
            let hint = Self.deskStage(t.status)
            if let i = entries.firstIndex(where: { $0.key == t.key }) {
                guard entries[i].isOpen, !entries[i].stageOverride, entries[i].stage != .blocked, let hint,
                      PlateStage.allCases.firstIndex(of: hint)! > PlateStage.allCases.firstIndex(of: entries[i].stage)! else { continue }
                entries[i].stage = hint
            } else {
                entries.append(PlateEntry(key: t.key, stage: hint ?? .picked))
            }
            changed = true
        }
        if migrateLegacy(desk) { changed = true }
        if changed { save() }
    }

    /// Old plate files kept their own release per entry and their own effort / area / setup / note.
    /// The desk wins: a legacy value is copied to the desk only where the desk has nothing, then dropped.
    private func migrateLegacy(_ desk: DeskStore) -> Bool {
        var changed = false
        if !legacyReleases.isEmpty {
            let legacy = legacyReleases
            legacyReleases = [:]   // before writing: the desk reload calls back into followDesk
            var byRelease: [String: [String]] = [:]
            for (k, r) in legacy where desk.release(of: k) == nil && desk.releaseNamed(r) != nil { byRelease[r, default: []].append(k) }
            if byRelease.allSatisfy({ desk.moveTickets($0.value.sorted(), to: $0.key) }) {
                changed = true   // the next save drops the old keys
            } else {
                legacyReleases = legacy   // couldn't write the desk (snapshot run): try again next load
            }
        }
        for path in TriageEdit.deskPaths {
            guard let field = TriageEdit.deskField(path) else { continue }
            let keys = triage.filter { $0.value[keyPath: path] != nil }.map(\.key)
            guard !keys.isEmpty else { continue }
            var ok = true
            for k in keys.sorted() {
                let t = desk.testing[k]
                let has: String? = switch field { case "effort": t?.effort; case "area": t?.area; case "setup": t?.setup; default: t?.fixNote }
                if has?.isEmpty ?? true, let v = triage[k]?[keyPath: path] {
                    ok = desk.setTesting([k], field: field, value: v) && ok
                }
            }
            guard ok else { continue }   // couldn't write (snapshot run): keep the local values
            for k in keys { triage[k]?[keyPath: path] = nil }
            changed = true
        }
        return changed
    }

    // MARK: Plate edits

    /// Puts keys on the plate (or back on it). Release membership is the desk's: see `setRelease`.
    func add(_ keys: [String]) {
        for key in keys {
            if let i = entries.firstIndex(where: { $0.key == key }) {
                if !entries[i].isOpen { entries[i].stage = .picked; entries[i].droppedReason = nil; entries[i].pickedAt = Date() }
            } else {
                entries.append(PlateEntry(key: key))
            }
        }
        save()
    }

    func update(_ key: String, _ change: (inout PlateEntry) -> Void) {
        guard let i = entries.firstIndex(where: { $0.key == key }) else { return }
        change(&entries[i])
        save()
    }

    func setStage(_ key: String, _ stage: PlateStage) {
        update(key) {
            $0.stage = stage; $0.stageOverride = true
            if stage == .shipped { $0.shippedAt = Date() }
            if stage != .blocked { $0.blockedOn = nil; $0.blockedSince = nil }
        }
    }

    func setCapacity(_ n: Int) { capacity = n; save() }

    /// Moves tickets to a desk release (nil: out of every release) by writing the desk file.
    func setRelease(_ keys: [String], _ release: String?) { DeskStore.shared.moveTickets(keys, to: release) }

    func drop(_ key: String, reason: String) {
        update(key) { $0.stage = .dropped; $0.droppedReason = reason }
    }

    func block(_ key: String, on who: String) {
        update(key) { $0.stage = .blocked; $0.stageOverride = true; $0.blockedOn = who; $0.blockedSince = Date() }
    }

    func remove(_ key: String) { entries.removeAll { $0.key == key }; save() }

    /// Moves non-overridden entries to the stage `hatch status` suggests. Called when ticket status loads.
    func applySignals(_ hatch: HatchStore) {
        var changed = false
        for i in entries.indices where entries[i].isOpen && !entries[i].stageOverride && entries[i].stage != .blocked {
            guard let s = StageSignal.suggested(hatch.tickets.first(where: { $0.key == entries[i].key })),
                  PlateStage.boardColumns.firstIndex(of: s) ?? 0 > PlateStage.boardColumns.firstIndex(of: entries[i].stage) ?? 0 else { continue }
            entries[i].stage = s
            changed = true
        }
        if changed { save() }
    }

    // MARK: Triage

    /// Sets one triage field for keys. Effort, area, setup and note go to the desk's testing record;
    /// waiting-on and duplicate-of stay local.
    func setTriage(_ keys: Set<String>, _ path: WritableKeyPath<TriageEdit, String?>, _ value: String?) {
        if let field = TriageEdit.deskField(path) {
            guard DeskStore.shared.setTesting(keys.sorted(), field: field, value: value) else { return }
            var stale = false
            for k in keys where triage[k]?[keyPath: path] != nil { triage[k]?[keyPath: path] = nil; stale = true }
            if stale { save() }
            return
        }
        for k in keys { var t = triage[k] ?? TriageEdit(); t[keyPath: path] = value; triage[k] = t }
        save()
    }
}

// MARK: - The bug pool

/// One row in the bug pool: snapshot info + test record + local triage + plate state.
struct PoolBug: Identifiable, Hashable {
    var key: String
    var title: String
    var priority: String?
    var jiraStatus: String?
    var updated: Date?
    var url: String?
    var prs: [DeskPR]
    var effort: Effort?
    var area: String?
    var setup: String?
    var note: String?
    var fix: FixState
    var waitingOn: String?
    var duplicateOf: String?
    var release: String?          // the desk release it's tracked in, if any
    var labels: [String] = []     // Jira labels
    var stack: Stack?             // frontend, backend or both
    var plateOrder = 99           // board column index when on the plate, for sorting
    var type = ""                 // Jira issue type (Bug, Story, …)
    var releaseName = ""          // the desk release's name, "" when in none
    var releaseSort = Double.greatestFiniteMagnitude   // its cutoff, soonest first
    var marksSort = "~"           // the ticket's marks by name; unmarked last
    var id: String { key }

    // Sort keys for the pool table's column headers.
    var prioritySort: Int { ["Blocker": 0, "Highest": 0, "Urgent": 0, "Critical": 0, "High": 1, "Medium": 2, "Low": 3, "Lowest": 4][priority ?? ""] ?? 5 }
    var keySort: Int { Int(key.split(separator: "-").last ?? "") ?? 0 }
    var areaSort: String { area ?? "~" }
    var jiraSort: String { jiraStatus ?? "~" }
    var ageSort: Int { ageDays ?? Int.max }
    var effortSort: Int { effort.flatMap { Effort.allCases.firstIndex(of: $0) } ?? 9 }
    var fixSort: Int { FixState.allCases.firstIndex(of: fix) ?? 0 }
    var prSort: Int { prs.count }
    var labelSort: String { labels.isEmpty ? "~" : labels.sorted().joined(separator: " ") }
    var stackSort: Int { stack.map { Stack.allCases.firstIndex(of: $0) ?? 9 } ?? 9 }
    var typeSort: String { type.isEmpty ? "~" : type }

    var isUrgent: Bool { ["Urgent", "Highest", "Blocker", "Critical"].contains(priority ?? "") }
    var ageDays: Int? { updated.map { Int(Date().timeIntervalSince($0) / 86_400) } }
    var ageText: String {
        guard let d = ageDays else { return "—" }
        if d >= 365 { return "\(d / 365)y" }
        if d >= 30 { return "\(d / 30)mo" }
        return "\(d)d"
    }
}

/// Which side of the product a bug's fix lives on.
enum Stack: String, CaseIterable {
    case frontend = "FE", backend = "BE", both = "Both"

    /// `FE` / `BE` / `Both` (any case, or the full words) from the desk.
    init?(desk value: String?) {
        switch value?.lowercased() {
        case "fe", "frontend", "front-end", "front end": self = .frontend
        case "be", "backend", "back-end", "back end": self = .backend
        case "both", "fe+be", "full-stack", "fullstack": self = .both
        default: return nil
        }
    }

    /// Works it out from the PRs' repo names: a repo whose name says frontend or backend.
    /// A repo that says neither (a full-stack app) gives no answer on its own.
    init?(prs: [DeskPR]) {
        let repos = prs.compactMap { $0.repo?.lowercased() }
        let fe = repos.contains { $0.contains("frontend") || $0.hasSuffix("-fe") || $0.contains("-ui") }
        let be = repos.contains { $0.contains("backend") || $0.hasSuffix("-be") || $0.contains("-api") }
        switch (fe, be) {
        case (true, true): self = .both
        case (true, false): self = .frontend
        case (false, true): self = .backend
        default: return nil
        }
    }

    var tag: Tag {
        switch self {
        case .frontend: .blue
        case .backend: .orange
        case .both: .green
        }
    }
}

extension DeskStore {
    /// Bugs from the snapshot's backlog (type Bug) and live release tickets, merged by key.
    /// The desk's testing record wins; old local triage only fills gaps until it's migrated.
    func pool(triage: [String: TriageEdit]) -> [PoolBug] {
        var keys: [String] = []
        var seen = Set<String>()
        func add(_ k: String) { if seen.insert(k).inserted { keys.append(k) } }
        for b in backlog where (b.type ?? "Bug").localizedCaseInsensitiveContains("bug") { add(b.key) }
        // The backlog is the open Jira tickets, so once it's synced a testing record alone doesn't list a bug:
        // a ticket that was closed or cancelled drops out of the backlog but keeps its testing record.
        // Before the first backlog sync, testing records stand in for it. (A record that only says the
        // stack is a label, not a reason to list the bug.)
        if backlog.isEmpty {
            for (k, t) in testing.sorted(by: { $0.key < $1.key }) where [t.area, t.effort, t.setup, t.fix, t.fixNote].contains(where: { $0 != nil }) { add(k) }
        }
        for (_, t) in liveReleaseTickets { add(t.key) }
        // A bug stays in the pool until Jira closes it, even after its release's cutoff has passed
        // (a release that slips past its cutoff still carries open bugs).
        let closed = ["done", "closed", "cancelled", "canceled", "resolved", "rejected", "won't do", "duplicate"]
        for r in releases {
            for t in r.tickets ?? [] where (t.type ?? "Bug").localizedCaseInsensitiveContains("bug") {
                let s = (t.jiraStatus ?? "").lowercased()
                if !closed.contains(s) { add(t.key) }
            }
        }
        return keys.map { ticket($0, triage: triage) }
    }

    /// Everything DevDeck knows about one Jira ticket, from the desk file (backlog, release tickets, testing,
    /// collections, marks) and the plate. Every ticket table reads its shared columns from this, so a ticket
    /// shows the same values everywhere. `jiraStatus` fills the status when the desk doesn't know the ticket.
    func ticket(_ key: String, triage: [String: TriageEdit]? = nil, jiraStatus fallback: String? = nil) -> PoolBug {
        let triage = triage ?? PlateStore.shared.triage
        let b = backlog.first { $0.key == key }
        let rt = releaseTicket(key)
        let t = testing[key]
        let tr = triage[key] ?? TriageEdit()
        let item = work.lazy.compactMap { $0.items?.first { $0.key == key } }.first
        let prs = b?.prs ?? rt?.prs ?? []
        let fix: FixState = {
            switch t?.fix?.lowercased() {
            case "fixed", "merged", "done": return .fixed
            case "pr", "pr open", "propen", "open": return .prOpen
            default:
                if prs.contains(where: { $0.state == "merged" }) { return .fixed }
                return prs.contains { $0.state == "open" } ? .prOpen : .none
            }
        }()
        let rel = release(of: key)
        let plate = PlateStore.shared.entry(key)
        let markNames = marks(of: key).map { $0.name.lowercased() }
        return PoolBug(key: key, title: TicketTitles.shared.display(key),
                       priority: b?.priority ?? rt?.priority, jiraStatus: b?.jiraStatus ?? rt?.jiraStatus ?? fallback,
                       updated: b?.updated.flatMap { parseISO($0) ?? parseDay($0) }, url: b?.url ?? rt?.url, prs: prs,
                       effort: Effort(rawValue: t?.effort ?? tr.effort ?? item?.effort ?? ""), area: t?.area ?? tr.area, setup: t?.setup ?? tr.setup,
                       note: t?.fixNote ?? tr.note, fix: fix, waitingOn: tr.waitingOn, duplicateOf: tr.duplicateOf,
                       release: rel?.id, labels: b?.labels ?? rt?.labels ?? item?.labels ?? [],
                       stack: Stack(desk: t?.stack) ?? Stack(prs: prs),
                       plateOrder: plate.flatMap { $0.isOpen ? PlateStage.allCases.firstIndex(of: $0.stage) : nil } ?? 99,
                       type: b?.type ?? "",
                       releaseName: rel.map { $0.name ?? $0.id } ?? "",
                       releaseSort: rel?.cutoffDate?.timeIntervalSince1970 ?? .greatestFiniteMagnitude,
                       marksSort: markNames.isEmpty ? "~" : markNames.joined(separator: " "))
    }

    /// Releases you can aim a bug at: cutoff ahead (or within the last day), soonest first.
    var upcomingReleases: [DeskRelease] {
        releases.filter { ($0.cutoffDate ?? .distantFuture) > Date().addingTimeInterval(-86_400) }
            .sorted { ($0.cutoffDate ?? .distantFuture) < ($1.cutoffDate ?? .distantFuture) }
    }

    func releaseNamed(_ id: String?) -> DeskRelease? { id.flatMap { i in releases.first { $0.id == i } } }
}
