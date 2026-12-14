import AppKit
import Foundation

/// Drives the `hatch` CLI (always `--json`). Reads run on demand (open / refresh), never on a timer.
/// Mutating commands only run from a sheet's confirm button; long ones become jobs with a log.
@MainActor
final class HatchStore: ObservableObject {
    /// The app's store, for views that can be shown where no `environmentObject` was passed down
    /// (table cells in some windows): reading a missing `@EnvironmentObject` crashes the app.
    nonisolated(unsafe) static private(set) weak var current: HatchStore?
    init() { HatchStore.current = self }

    struct TicketEntry: Identifiable {
        var key: String
        var sources: [String] = []      // where we found it: workspace or checkout paths
        var branch: String?             // local branch name, shown before any status is loaded
        var status: TicketStatus?
        var fetchedAt: Date?
        var error: HatchError?
        var loading = false
        var id: String { key }
    }

    struct Credential: Identifiable {
        let id: String            // github, jira, jenkins, aio, argocd
        let title: String
        var identity: String?
        var error: HatchError?
        var loading = true
        var loginCommand: String
    }

    @Published var tickets: [TicketEntry] = [] { didSet { TicketTitles.shared.learn(tickets) } }
    @Published var squadLines: [String] = []
    @Published var squadStatus: [String: SquadStatus] = [:]
    @Published var squadErrors: [String: HatchError] = [:]
    @Published var targets: [TargetList.Target] = []
    @Published var targetsError: HatchError?
    @Published var clean: CleanReport?
    @Published var cleanError: HatchError?
    @Published var credentials: [Credential] = []
    @Published var version: String?
    @Published var latestVersion: String?
    @Published var jobs: [CommandRun] = []
    /// Bottom log tab for Hatch pages (hidden by default).
    @Published var logTab: UUID?
    /// When each page's data was last fetched (ticket keys use the ticket's own fetchedAt).
    @Published var fetchedAt: [String: Date] = [:]
    /// Pages reload on open only when their data is older than this; Refresh always reloads.
    nonisolated static let staleAfter: TimeInterval = 10 * 60
    private var inFlight: Set<String> = []

    private var extraKeys: [String] {
        get { UserDefaults.standard.stringArray(forKey: "hatch.extraTickets") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "hatch.extraTickets") }
    }
    private var extraLines: [String] {
        get { UserDefaults.standard.stringArray(forKey: "hatch.extraLines") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "hatch.extraLines") }
    }

    var anyJobRunning: Bool { jobs.contains { $0.state.isRunning } }
    var workRoot: String { ProcessInfo.processInfo.environment["HATCH_WORK_ROOT"] ?? (NSHomeDirectory() + "/work") }

    // MARK: Running hatch

    struct Output { var json: Data; var error: HatchError?; var code: Int32 }

    /// Runs `hatch <args> --json` and returns stdout (success JSON) and the stderr error envelope.
    func run(_ args: [String], cwd: String? = nil, timeout: TimeInterval = 90) async -> Output {
        let env = Self.environment()
        return await withCheckedContinuation { cont in
            var out = Data(), err = Data()
            let lock = NSLock()
            do {
                let handle = try ProcessSpawner.spawn(
                    executable: "/bin/zsh", arguments: ["-c", "hatch \"$@\"", "hatch"] + args + ["--json"],
                    environment: env, workingDirectory: cwd ?? NSHomeDirectory(),
                    onOutput: { data, isError in lock.lock(); if isError { err.append(data) } else { out.append(data) }; lock.unlock() },
                    onExit: { code in
                        lock.lock(); let o = out, e = err; lock.unlock()
                        var error: HatchError?
                        if code != 0 {
                            error = (try? JSONDecoder().decode(HatchErrorEnvelope.self, from: Self.lastJSONObject(e))).flatMap(\.error)
                                ?? HatchError(code: nil, message: String(decoding: e, as: UTF8.self)
                                    .trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? "hatch exited \(code)")
                        }
                        cont.resume(returning: Output(json: o, error: error, code: code))
                    })
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { handle.terminateGroup(grace: 1) }
            } catch {
                cont.resume(returning: Output(json: Data(), error: HatchError(code: nil, message: error.localizedDescription), code: -1))
            }
        }
    }

    func decode<T: Decodable>(_ type: T.Type, _ args: [String], cwd: String? = nil) async -> (T?, HatchError?) {
        let out = await run(args, cwd: cwd)
        if let value = try? JSONDecoder().decode(T.self, from: out.json) { return (value, out.code == 0 ? nil : out.error) }
        return (nil, out.error ?? HatchError(code: nil, message: "Unexpected output from hatch"))
    }

    /// stderr can hold spinner noise before the JSON error object.
    nonisolated private static func lastJSONObject(_ data: Data) -> Data {
        let text = String(decoding: data, as: UTF8.self)
        guard let start = text.range(of: "{\"error\"", options: .backwards)?.lowerBound else { return data }
        return Data(text[start...].utf8)
    }

    nonisolated static func environment() -> [String: String] {
        var env = ShellEnvironment.shared.variables
        env["HATCH_NO_SPINNER"] = "1"
        env["NO_COLOR"] = "1"
        return env
    }

    /// A long or mutating command: shown as a job with its own log tab, notifies when done.
    @discardableResult
    func startJob(title: String, args: [String], cwd: String? = nil, json: Bool = true,
                  onDone: ((Output) -> Void)? = nil) -> CommandRun {
        let run = CommandRun(actionID: "hatch", commandID: args.first ?? "hatch", title: title, isFollower: false)
        let full = args + (json ? ["--json"] : [])
        run.appendSystem("▸ hatch " + full.map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: " "))
        jobs.insert(run, at: 0)
        if jobs.count > 20, let i = jobs.lastIndex(where: { !$0.state.isRunning }) { jobs.remove(at: i) }
        logTab = run.id
        // Debug snapshots must never change anything. A SwiftUI alert shown by a snapshot hook once fired its
        // destructive button by itself and ran a real `hatch clean --force`, so jobs refuse to start here.
        if ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] != nil {
            run.appendSystem("▸ Not run: DevDeck is in snapshot mode (DEVDECK_SNAPSHOT)")
            run.state = .failed(-1)
            run.endedAt = Date()
            return run
        }
        var out = Data(), err = Data()
        let lock = NSLock()
        do {
            run.handle = try ProcessSpawner.spawn(
                executable: "/bin/zsh", arguments: ["-c", "hatch \"$@\"", "hatch"] + full,
                environment: Self.environment(), workingDirectory: cwd ?? NSHomeDirectory(),
                onOutput: { data, isError in
                    lock.lock(); if isError { err.append(data) } else { out.append(data) }; lock.unlock()
                    run.receive(data, isError: isError)
                },
                onExit: { code in
                    lock.lock(); let o = out, e = err; lock.unlock()
                    Task { @MainActor [weak self] in
                        run.flush()
                        run.endedAt = Date()
                        run.state = run.cancelRequested ? .cancelled : (code == 0 ? .succeeded : .failed(code))
                        run.appendSystem("▸ \(run.cancelRequested ? "Cancelled" : "Exited \(code)") after \(elapsed(run.startedAt, run.endedAt!))")
                        let error = code == 0 ? nil : (try? JSONDecoder().decode(HatchErrorEnvelope.self, from: Self.lastJSONObject(e)))?.error
                        if let error { run.appendSystem("▸ " + error.sentence + (error.fixCommand.map { " Fix: \($0)" } ?? "")) }
                        if !run.cancelRequested {
                            Notifier.shared.post("\(run.title) " + (code == 0 ? "finished" : "failed"), error?.sentence ?? "",
                                                 kind: code == 0 ? .running : .error, page: AreaNav.jobs)
                        }
                        onDone?(Output(json: o, error: error, code: code))
                        self?.objectWillChange.send()
                    }
                })
        } catch {
            run.appendSystem("▸ \(error.localizedDescription)")
            run.state = .failed(-1)
            run.endedAt = Date()
        }
        return run
    }

    func cancel(_ run: CommandRun) {
        guard run.state.isRunning else { return }
        run.cancelRequested = true
        run.appendSystem("▸ Cancel requested")
        run.handle?.terminateGroup(grace: 5)
    }

    func cancelAll() { jobs.filter { $0.state.isRunning }.forEach { $0.handle?.terminateGroup(grace: 1) } }

    /// `login` commands are interactive: run them in Terminal.
    static func runInTerminal(_ command: String) {
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "tell application \"Terminal\" to do script \"\(escaped)\"", "-e", "tell application \"Terminal\" to activate"]
        try? p.run()
    }

    // MARK: Loading

    func isStale(_ key: String, maxAge: TimeInterval = staleAfter) -> Bool {
        guard let t = fetchedAt[key] else { return true }
        return Date().timeIntervalSince(t) > maxAge
    }

    /// Runs `load` once at a time per key, and only if `force` or the data is stale.
    private func load(_ key: String, force: Bool, maxAge: TimeInterval = staleAfter, _ body: @escaping () async -> Void) async {
        guard force || isStale(key, maxAge: maxAge), !inFlight.contains(key) else { return }
        inFlight.insert(key)
        await body()
        fetchedAt[key] = Date()
        inFlight.remove(key)
    }

    /// My work's Refresh: rediscover local tickets, then load every ticket's status (one call each).
    func refreshMyWork(checkoutPaths: [String]) async {
        discoverTickets(checkoutPaths: checkoutPaths)
        await refreshTickets()
    }

    /// Launch preload: every ticket's status, then the squad lines they mention, the account and
    /// the staging targets (disk-cached). Read-only calls; pages still skip anything fetched < 10 min ago.
    func preload() async {
        await refreshTickets()
        await withTaskGroup(of: Void.self) { group in
            for line in squadLines { group.addTask { await self.loadSquad(line) } }
            group.addTask { await self.loadAccount() }
            group.addTask { await self.loadTargets() }
        }
    }

    func loadTicket(_ key: String, force: Bool = false) async {
        if !force, let t = ticket(key), let at = t.fetchedAt, Date().timeIntervalSince(at) < Self.staleAfter { return }
        await refreshTicket(key)
    }

    func loadSquad(_ line: String, force: Bool = false) async {
        await load("squad:" + line, force: force) { await self.refreshSquad(line) }
    }

    func loadClean(force: Bool = false) async {
        await load("clean", force: force) { await self.refreshClean() }
    }

    func loadAccount(force: Bool = false) async {
        await load("account", force: force) { await self.refreshAccount() }
    }

    /// Targets barely change: cached on disk for a day.
    func loadTargets(force: Bool = false) async {
        if !force, targets.isEmpty, let cached = Self.readCache("targets", maxAge: 24 * 3600),
           let list = try? JSONDecoder().decode(TargetList.self, from: cached.data) {
            targets = list.targets ?? []
            fetchedAt["targets"] = cached.date
        }
        await load("targets", force: force, maxAge: 24 * 3600) { await self.refreshTargets() }
    }

    private static var cacheDir: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("DevDeck/hatch")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func readCache(_ name: String, maxAge: TimeInterval) -> (data: Data, date: Date)? {
        let url = cacheDir.appendingPathComponent(name + ".json")
        guard let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
              Date().timeIntervalSince(date) < maxAge, let data = try? Data(contentsOf: url) else { return nil }
        return (data, date)
    }

    private static func writeCache(_ name: String, _ data: Data) {
        try? data.write(to: cacheDir.appendingPathComponent(name + ".json"))
    }

    /// Tickets from ~/work manifests, the branch each DevDeck checkout is on, and ones added by hand.
    func discoverTickets(checkoutPaths: [String]) {
        var found: [String: [String]] = [:]
        var branches: [String: String] = [:]
        let fm = FileManager.default
        if let entries = try? fm.contentsOfDirectory(atPath: workRoot) {
            for name in entries where !name.hasPrefix(".") {
                let dir = (workRoot as NSString).appendingPathComponent(name)
                let manifestPath = (dir as NSString).appendingPathComponent(".hatch-workspace.json")
                guard let data = fm.contents(atPath: manifestPath),
                      let manifest = try? JSONDecoder().decode(WorkspaceManifest.self, from: data),
                      let key = manifest.ticket?.key ?? HatchKey.find(manifest.branch ?? name) else { continue }
                found[key, default: []].append(dir)
                if let b = manifest.branch { branches[key] = branches[key] ?? b }
            }
        }
        // DevDeck's checkouts, plus every other git worktree of the same repos (e.g. ~/work/master-fixes/*).
        for repo in Set(checkoutPaths) {
            for wt in GitInfo.worktrees(of: repo) {
                guard let branch = wt.branch, let key = HatchKey.find(branch) else { continue }
                found[key, default: []].append(wt.path)
                branches[key] = branches[key] ?? branch
            }
        }
        for key in extraKeys where found[key] == nil { found[key] = [] }
        let old = Dictionary(uniqueKeysWithValues: tickets.map { ($0.key, $0) })
        tickets = found.keys.sorted(by: >).map { key in
            var t = old[key] ?? TicketEntry(key: key)
            t.sources = Array(Set(found[key]!)).sorted()
            t.branch = branches[key] ?? t.branch
            return t
        }
    }

    func addTicket(_ raw: String) {
        guard let key = HatchKey.find(raw.uppercased()) else { return }
        if !extraKeys.contains(key) { extraKeys.append(key) }
        if !tickets.contains(where: { $0.key == key }) { tickets.insert(TicketEntry(key: key), at: 0) }
        Task { await refreshTicket(key) }
    }

    func removeTicket(_ key: String) {
        extraKeys.removeAll { $0 == key }
        if tickets.first(where: { $0.key == key })?.sources.isEmpty == true { tickets.removeAll { $0.key == key } }
    }

    func refreshTickets() async {
        await withTaskGroup(of: Void.self) { group in
            for t in tickets { group.addTask { await self.refreshTicket(t.key) } }
        }
        updateSquadLines()
    }

    func refreshTicket(_ key: String) async {
        setTicket(key) { $0.loading = true }
        let (status, error) = await decode(TicketStatus.self, ["status", key])
        setTicket(key) { $0.status = status ?? $0.status; $0.error = error; $0.loading = false; $0.fetchedAt = Date() }
        updateSquadLines()
    }

    private func setTicket(_ key: String, _ change: (inout TicketEntry) -> Void) {
        guard let i = tickets.firstIndex(where: { $0.key == key }) else { return }
        change(&tickets[i])
    }

    func ticket(_ key: String) -> TicketEntry? { tickets.first { $0.key == key } }

    /// Squad lines: the ticket statuses' squad branches, PR bases that are squad lines, and manual adds.
    func updateSquadLines() {
        var lines = Set(extraLines)
        for t in tickets {
            for sb in t.status?.squad_branches ?? [] { if let b = sb.branch { lines.insert(b) } }
            for b in t.status?.branches ?? [] {
                for pr in b.pull_requests ?? [] where pr.base?.hasPrefix("sse-squad-") == true { lines.insert(pr.base!) }
            }
        }
        squadLines = lines.sorted()
    }

    func addSquadLine(_ raw: String) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.hasPrefix("sse-squad-") else { return }
        if !extraLines.contains(line) { extraLines.append(line) }
        updateSquadLines()
        Task { await refreshSquad(line) }
    }

    func removeSquadLine(_ line: String) {
        extraLines.removeAll { $0 == line }
        updateSquadLines()
    }

    func refreshSquad(_ line: String) async {
        let (status, error) = await decode(SquadStatus.self, ["status", line])
        if let status { squadStatus[line] = status }
        squadErrors[line] = error
    }

    func refreshClean() async {
        let (report, error) = await decode(CleanReport.self, ["clean", "--all", "--dry-run"])
        clean = report ?? clean
        cleanError = error
    }

    func refreshTargets() async {
        let out = await run(["deploy", "--targets"])
        let list = try? JSONDecoder().decode(TargetList.self, from: out.json)
        let error = list == nil ? (out.error ?? HatchError(code: nil, message: "Unexpected output from hatch")) : (out.code == 0 ? nil : out.error)
        if list != nil, out.code == 0 { Self.writeCache("targets", out.json) }
        targets = list?.targets ?? targets
        targetsError = error
    }

    func refreshAccount() async {
        credentials = [
            Credential(id: "github", title: "GitHub", loginCommand: "hatch login"),
            Credential(id: "jira", title: "Jira", loginCommand: "hatch jira login"),
            Credential(id: "jenkins", title: "Jenkins", loginCommand: "hatch jenkins login"),
            Credential(id: "aio", title: "AIO Tests", loginCommand: "hatch aio login"),
            Credential(id: "argocd", title: "ArgoCD", loginCommand: "hatch argocd login"),
        ]
        readVersion()
        await withTaskGroup(of: Void.self) { group in
            for c in credentials { group.addTask { await self.refreshCredential(c.id) } }
        }
    }

    private func refreshCredential(_ id: String) async {
        let args = id == "github" ? ["whoami"] : [id, "whoami"]
        let out = await run(args, timeout: 30)
        var identity: String?
        if out.error == nil, let obj = try? JSONSerialization.jsonObject(with: out.json) as? [String: Any] {
            identity = (obj["login"] ?? obj["displayName"] ?? obj["name"] ?? obj["user"]) as? String
            if identity == nil, obj["authenticated"] as? Bool == true { identity = "Signed in" }
        }
        guard let i = credentials.firstIndex(where: { $0.id == id }) else { return }
        credentials[i].identity = identity
        credentials[i].error = identity == nil ? (out.error ?? HatchError(code: nil, message: "Not signed in")) : nil
        credentials[i].loading = false
    }

    /// From hatch's own update-check cache (no network).
    func readVersion() {
        let path = NSHomeDirectory() + "/.config/surveysparrow/hatch-update-check.json"
        guard let data = FileManager.default.contents(atPath: path),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        version = obj["current_version"] as? String
        latestVersion = obj["latest_version"] as? String
    }

    var updateAvailable: Bool {
        guard let v = version, let l = latestVersion else { return false }
        return v.compare(l, options: .numeric) == .orderedAscending
    }
}
