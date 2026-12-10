import Foundation
import SwiftUI

// The plate: bugs you've picked to fix, each aimed at a release. Local only, in
// ~/Library/Application Support/DevDeck/plate.json (a Claude session can copy it to the desk when asked).
// Triage edits (effort, area, setup, note, waiting-on, duplicate) live in the same file and win over
// the desk snapshot's `testing` record.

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
    var release: String?             // desk release id; nil = unscheduled
    var stage: PlateStage = .picked
    var stageOverride = false        // true: the user set the stage; signals only hint
    var pickedAt = Date()
    var worktree: String?
    var branch: String?
    var nextStep: String?
    var blockedOn: String?
    var blockedSince: Date?
    var droppedReason: String?
    var shippedAt: Date?
    var notes: String = ""
    var repro: String = ""
    var setup: [SetupItem] = []
    var cases: [TestCase] = []
    var id: String { key }

    var isOpen: Bool { stage != .shipped && stage != .dropped }

    init(key: String, release: String?) { self.key = key; self.release = release }

    /// Every field but `key` may be missing (hand- or Claude-written files).
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        release = try c.decodeIfPresent(String.self, forKey: .release)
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
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        repro = try c.decodeIfPresent(String.self, forKey: .repro) ?? ""
        setup = try c.decodeIfPresent([SetupItem].self, forKey: .setup) ?? []
        cases = try c.decodeIfPresent([TestCase].self, forKey: .cases) ?? []
    }
}

/// Local triage for one bug. Every field is optional: nil means "use the snapshot's value".
struct TriageEdit: Codable, Hashable {
    var effort: String?
    var area: String?
    var setup: String?
    var note: String?
    var waitingOn: String?
    var duplicateOf: String?
}

private struct PlateFile: Codable {
    var version = 1
    var entries: [PlateEntry] = []
    var triage: [String: TriageEdit] = [:]
    var capacity: Int?
    init(entries: [PlateEntry], triage: [String: TriageEdit], capacity: Int?) { self.entries = entries; self.triage = triage; self.capacity = capacity }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        entries = try c.decodeIfPresent([PlateEntry].self, forKey: .entries) ?? []
        triage = try c.decodeIfPresent([String: TriageEdit].self, forKey: .triage) ?? [:]
        capacity = try c.decodeIfPresent(Int.self, forKey: .capacity)
    }
}

/// What `hatch status` says about a ticket, as a plate stage.
enum StageSignal {
    static func suggested(_ entry: HatchStore.TicketEntry?) -> PlateStage? {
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

    static let fileURL: URL = {
        if let p = ProcessInfo.processInfo.environment["DEVDECK_PLATE_FILE"] { return URL(fileURLWithPath: p) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DevDeck/plate.json")
    }()

    var open: [PlateEntry] { entries.filter(\.isOpen) }
    func entry(_ key: String) -> PlateEntry? { entries.first { $0.key == key } }
    func isOnPlate(_ key: String) -> Bool { entry(key)?.isOpen == true }
    func count(in release: String?) -> Int { open.filter { $0.release == release }.count }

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
        guard let data = try? Data(contentsOf: Self.fileURL) else { entries = []; triage = [:]; error = nil; return }
        do {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            let f = try dec.decode(PlateFile.self, from: data)
            entries = f.entries; triage = f.triage; capacity = f.capacity ?? 6; error = nil; unreadable = false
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

    // MARK: Plate edits

    func add(_ keys: [String], release: String?) {
        for key in keys {
            if let i = entries.firstIndex(where: { $0.key == key }) {
                entries[i].release = release
                if !entries[i].isOpen { entries[i].stage = .picked; entries[i].droppedReason = nil; entries[i].pickedAt = Date() }
            } else {
                entries.append(PlateEntry(key: key, release: release))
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

    func setRelease(_ key: String, _ release: String?) { update(key) { $0.release = release } }

    func drop(_ key: String, reason: String) {
        update(key) { $0.stage = .dropped; $0.droppedReason = reason }
        if !reason.isEmpty { setTriage(key) { $0.note = "Dropped: \(reason)" } }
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

    func setTriage(_ key: String, _ change: (inout TriageEdit) -> Void) {
        var t = triage[key] ?? TriageEdit()
        change(&t)
        triage[key] = t
        save()
    }

    func setTriage(_ keys: Set<String>, _ change: (inout TriageEdit) -> Void) {
        for k in keys { var t = triage[k] ?? TriageEdit(); change(&t); triage[k] = t }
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
    var plateOrder = 99           // board column index when on the plate (filled by the pool view, for sorting)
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

    var isUrgent: Bool { ["Urgent", "Highest", "Blocker", "Critical"].contains(priority ?? "") }
    var ageDays: Int? { updated.map { Int(Date().timeIntervalSince($0) / 86_400) } }
    var ageText: String {
        guard let d = ageDays else { return "—" }
        if d >= 365 { return "\(d / 365)y" }
        if d >= 30 { return "\(d / 30)mo" }
        return "\(d)d"
    }
}

extension DeskStore {
    /// Bugs from the snapshot's backlog (type Bug), its testing records, and release tickets, merged by key.
    func pool(triage: [String: TriageEdit]) -> [PoolBug] {
        var keys: [String] = []
        var seen = Set<String>()
        func add(_ k: String) { if seen.insert(k).inserted { keys.append(k) } }
        for b in backlog where (b.type ?? "Bug").localizedCaseInsensitiveContains("bug") { add(b.key) }
        for k in testing.keys.sorted() { add(k) }
        return keys.map { key in
            let b = backlog.first { $0.key == key }
            let rt = releases.lazy.compactMap { $0.tickets?.first { $0.key == key } }.first
            let t = testing[key]
            let tr = triage[key] ?? TriageEdit()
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
            return PoolBug(key: key, title: b?.title ?? rt?.title ?? info(key).title ?? key,
                           priority: b?.priority, jiraStatus: b?.jiraStatus ?? rt?.jiraStatus,
                           updated: b?.updated.flatMap { parseISO($0) ?? parseDay($0) }, url: b?.url ?? rt?.url, prs: prs,
                           effort: Effort(rawValue: tr.effort ?? t?.effort ?? ""), area: tr.area ?? t?.area, setup: tr.setup ?? t?.setup,
                           note: tr.note ?? t?.fixNote, fix: fix, waitingOn: tr.waitingOn, duplicateOf: tr.duplicateOf,
                           release: release(of: key)?.id)
        }
    }

    /// Releases you can aim a bug at: cutoff ahead (or within the last day), soonest first.
    var upcomingReleases: [DeskRelease] {
        releases.filter { ($0.cutoffDate ?? .distantFuture) > Date().addingTimeInterval(-86_400) }
            .sorted { ($0.cutoffDate ?? .distantFuture) < ($1.cutoffDate ?? .distantFuture) }
    }

    func releaseNamed(_ id: String?) -> DeskRelease? { id.flatMap { i in releases.first { $0.id == i } } }
}
