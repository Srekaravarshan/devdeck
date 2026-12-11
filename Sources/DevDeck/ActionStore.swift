import AppKit
import Foundation

struct LogLine: Identifiable {
    let id: Int
    let text: String
    let isError: Bool
}

@MainActor
final class CommandRun: ObservableObject, Identifiable {
    enum State: Equatable {
        case running, succeeded, failed(Int32), cancelled
        var isRunning: Bool { self == .running }
    }

    let id = UUID()
    let actionID: String
    let commandID: String
    let title: String
    let isFollower: Bool
    let startedAt = Date()
    @Published private(set) var lines: [LogLine] = []
    @Published var state: State = .running
    @Published var endedAt: Date?
    var handle: ProcessSpawner.Handle?
    var cancelRequested = false

    private var nextLineID = 0
    nonisolated static let maxLines = 10_000
    /// Output arrives on spawner threads; it's split and cleaned there and handed to the main
    /// thread in batches (at most ~10 per second), so a service printing thousands of lines
    /// a second can't freeze the UI.
    nonisolated let inbox = LogInbox(maxLines: CommandRun.maxLines)

    init(actionID: String, commandID: String, title: String, isFollower: Bool) {
        self.actionID = actionID
        self.commandID = commandID
        self.title = title
        self.isFollower = isFollower
    }

    func appendSystem(_ text: String) { drain(); appendLines([(text, false)]) }

    /// Call from any thread with raw process output.
    nonisolated func receive(_ data: Data, isError: Bool) {
        guard inbox.add(data, isError: isError) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            MainActor.assumeIsolated { self?.drain() }
        }
    }

    func drain() { appendLines(inbox.take()) }

    /// After the process exits: everything left, including a last line without a newline.
    func flush() { appendLines(inbox.take() + inbox.takePartial()) }

    /// One mutation of `lines` per batch (each mutation copies the array SwiftUI holds).
    private func appendLines(_ new: [(String, Bool)]) {
        guard !new.isEmpty else { return }
        let batch = new.suffix(Self.maxLines)
        var all = lines
        let overflow = all.count + batch.count - Self.maxLines
        if overflow > 0 { all.removeFirst(min(overflow, all.count)) }
        for (text, isError) in batch {
            all.append(LogLine(id: nextLineID, text: text, isError: isError))
            nextLineID += 1
        }
        lines = all
    }
}

/// Thread-safe buffer between a process's output and its CommandRun.
final class LogInbox: @unchecked Sendable {
    private let lock = NSLock()
    private let maxLines: Int
    private var partial: [Bool: String] = [:]
    private var ready: [(String, Bool)] = []
    private var scheduled = false
    private static let ansi = try! NSRegularExpression(pattern: "\u{1B}(\\[[0-?]*[ -/]*[@-~]|\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)|k[^\u{1B}]*\u{1B}\\\\|[()][0-9A-Za-z]|[=>78])")

    init(maxLines: Int) { self.maxLines = maxLines }

    /// Returns true when the caller should schedule a drain.
    func add(_ data: Data, isError: Bool) -> Bool {
        let chunk = String(decoding: data, as: UTF8.self)
        lock.lock(); defer { lock.unlock() }
        var parts = ((partial[isError] ?? "") + chunk).components(separatedBy: "\n")
        partial[isError] = parts.removeLast()
        ready.append(contentsOf: parts.map { (Self.clean($0), isError) })
        // The UI only keeps maxLines; don't let a backlog grow without bound.
        if ready.count > maxLines * 2 { ready.removeFirst(ready.count - maxLines) }
        if scheduled || ready.isEmpty { return false }
        scheduled = true
        return true
    }

    func take() -> [(String, Bool)] {
        lock.lock(); defer { lock.unlock() }
        let out = ready
        ready = []
        scheduled = false
        return out
    }

    func takePartial() -> [(String, Bool)] {
        lock.lock(); defer { lock.unlock() }
        let out = partial.filter { !$0.value.isEmpty }.map { (Self.clean($0.value), $0.key) }
        partial = [:]
        return out
    }

    private static func clean(_ raw: String) -> String {
        // Progress bars redraw with \r: keep only the last frame of the line.
        let lastFrame = raw.split(separator: "\r", omittingEmptySubsequences: true).last.map(String.init) ?? ""
        return ansi.stringByReplacingMatches(in: lastFrame, range: NSRange(lastFrame.startIndex..., in: lastFrame), withTemplate: "")
    }
}

enum LogTab: Hashable {
    case service(String)   // action id: its start/stop/log runs
    case run(UUID)         // one task run (install, migrate, …)
    case none              // log hidden: the user deselected the tab
}

struct ProbeResult: Equatable {
    /// elsewhere: up, but from another checkout than this view's (only one view per service runs).
    enum Kind { case running, stopped, partial, error, unknown, elsewhere }
    var kind: Kind
    var detail: String
    /// From a `checkout=<path>` stdout line: where the service is actually running.
    var checkout: String? = nil
    static let unknown = ProbeResult(kind: .unknown, detail: "")
}

@MainActor
final class ActionStore: ObservableObject {
    /// The app's store, for views that only navigate. Reading it doesn't subscribe the view, so a page
    /// isn't redrawn on every service status probe (that made tables jump and popovers lose focus).
    private(set) static weak var current: ActionStore?

    init() { Self.current = self }

    /// Everything runnable: standalone actions + one context copy per (view, member action).
    @Published private(set) var actions: [ActionDef] = []
    @Published private(set) var views: [ViewSpec] = []
    /// Sidebar order: views first, then actions not bundled in any view.
    @Published private(set) var standalone: [ActionDef] = []
    @Published private(set) var loadErrors: [LoadError] = []
    @Published private(set) var runs: [String: [CommandRun]] = [:]   // action/context id -> newest first
    @Published private(set) var probes: [String: ProbeResult] = [:]
    @Published var pending: [String: Pending] = [:]
    @Published private(set) var envReady = false
    /// A view id or a standalone action id.
    @Published var selectedActionID: String? {
        didSet {
            guard oldValue != selectedActionID, let old = oldValue else { return }
            if navigatingHistory { navigatingHistory = false; return }
            backStack.append(old)
            if backStack.count > 50 { backStack.removeFirst() }
            forwardStack.removeAll()
        }
    }
    /// Page history for Back / Forward (⌘[ / ⌘]), like a browser.
    @Published private(set) var backStack: [String] = []
    @Published private(set) var forwardStack: [String] = []
    private var navigatingHistory = false

    func goBack() {
        guard let prev = backStack.popLast() else { return }
        if let cur = selectedActionID { forwardStack.append(cur) }
        navigatingHistory = true
        selectedActionID = prev
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        if let cur = selectedActionID { backStack.append(cur) }
        navigatingHistory = true
        selectedActionID = next
    }

    private var probeTimers: [String: Timer] = [:]
    private var probesInFlight: Set<String> = []
    private static let maxRunsPerAction = 15

    /// Hatch section's state and jobs (its own ObservableObject; views get it as an environment object).
    let hatch = HatchStore()

    var anyRunning: Bool { runs.values.contains { $0.contains { $0.state.isRunning && !$0.isFollower } } || hatch.anyJobRunning }

    static let overviewID = "__overview"
    /// Log tab picked per sidebar item (checkout view id / action id).
    @Published var logTabs: [String: LogTab] = [:]
    /// Task runs whose log tab the user closed.
    @Published var dismissedRuns: Set<UUID> = []

    func bootstrap() {
        reload()
        hatch.discoverTickets(checkoutPaths: checkoutPaths)   // local only: sidebar rows exist before statuses load
        Task.detached(priority: .userInitiated) {
            ShellEnvironment.shared.capture()
            await MainActor.run {
                self.envReady = true
                self.actions.forEach { self.probe($0.id) }
                Task { await self.hatch.preload() }   // read-only hatch calls so pages open with data
                DeskSync.shared.start()   // needs the env for gh; syncs now, then on its interval
            }
        }
    }

    func reload() {
        var (loaded, errors) = ActionLoader.load()
        let (loadedViews, viewError) = ViewLoader.load()
        if let viewError { errors.append(viewError) }
        let byID = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        var contexts: [ActionDef] = []
        for view in loadedViews {
            for member in view.actions {
                if let base = byID[member] { contexts.append(base.inView(view)) }
                else { errors.append(LoadError(path: "views.json", message: "\(view.id): unknown action \"\(member)\"")) }
            }
        }
        let bundled = Set(loadedViews.flatMap(\.actions))
        standalone = loaded.filter { !bundled.contains($0.id) }
            .sorted { ($0.manifest.order ?? 100, $0.name) < ($1.manifest.order ?? 100, $1.name) }
        views = loadedViews
        actions = contexts + standalone
        loadErrors = errors
        let validSelection = selectedActionID == Self.overviewID || selectedActionID?.hasPrefix(HatchNav.prefix) == true
            || loadedViews.contains { $0.id == selectedActionID } || standalone.contains { $0.id == selectedActionID && $0.manifest.sidebar != false }
        if !validSelection { selectedActionID = Self.overviewID }

        probeTimers.values.forEach { $0.invalidate() }
        probeTimers = [:]
        for action in actions {
            guard let status = action.manifest.status else { continue }
            let interval = max(status.intervalSeconds ?? 15, 2)
            let id = action.id
            probeTimers[id] = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.probe(id) }
            }
            if envReady { probe(id) }
        }
        HotKeyCenter.shared.rebind(actions: standalone) { [weak self] actionID, commandID in
            self?.trigger(actionID: actionID, commandID: commandID, fromHotKey: true)
        }
    }

    func action(_ id: String) -> ActionDef? { actions.first { $0.id == id } }
    func view(_ id: String) -> ViewSpec? { views.first { $0.id == id } }
    func members(_ view: ViewSpec) -> [ActionDef] { actions.filter { $0.viewID == view.id } }
    func latestRun(_ actionID: String) -> CommandRun? { runs[actionID]?.first }
    /// Anything running for the action (a command or a log follower).
    func isRunning(_ actionID: String) -> Bool { runs[actionID]?.contains { $0.state.isRunning } == true }
    /// The running command (not a log follower): other commands of the action wait for it.
    func busyRun(_ actionID: String) -> CommandRun? { runs[actionID]?.first { $0.state.isRunning && !$0.isFollower } }
    func isBusy(_ actionID: String) -> Bool { busyRun(actionID) != nil || pending[actionID] != nil }
    /// What the action is busy with, for tooltips ("Starting…", "Install running").
    func busyTitle(_ actionID: String) -> String? {
        if let p = pending[actionID] { return p.label }
        return busyRun(actionID).map { "\($0.title) running" }
    }
    /// The command whose button should show a spinner.
    func workingCommand(_ actionID: String) -> String? { pending[actionID]?.commandID ?? busyRun(actionID)?.commandID }

    /// Start / stop / restart until the status probe confirms it (start follows its log, so its
    /// run never "finishes"; without this the button gave no sign anything happened).
    struct Pending {
        let commandID: String
        let wantUp: Bool
        let since = Date()
        var sawDown = false
        var label: String { commandID == "stop" ? "Stopping…" : commandID == "restart" ? "Restarting…" : "Starting…" }
    }

    func settlePending(_ actionID: String) {
        guard var p = pending[actionID] else { return }
        let kind = kind(actionID)
        let age = Date().timeIntervalSince(p.since)
        if !kind.isUp && kind != .elsewhere { p.sawDown = true; pending[actionID] = p }
        let done: Bool
        if age > 90 || kind == .error { done = true }
        else if !p.wantUp { done = !kind.isUp }
        else if p.commandID == "restart" { done = kind.isUp && (p.sawDown || age > 20) }
        else { done = kind.isUp || kind == .elsewhere }
        if done { pending[actionID] = nil }
    }
    /// The live log follower (start / restart / logs), if any.
    func follower(_ actionID: String) -> CommandRun? { runs[actionID]?.first { $0.state.isRunning && $0.isFollower } }

    /// One-off commands of a service (install, migrate, …): shown as task rows with their own log tab.
    /// Starting, stopping and following stay in the service's tab.
    func isTask(_ run: CommandRun) -> Bool {
        guard let action = action(run.actionID), action.command("start") != nil else { return false }
        return !run.isFollower && run.commandID != "stop" && run.commandID != "start"
    }
    func serviceRuns(_ actionID: String) -> [CommandRun] { (runs[actionID] ?? []).filter { !isTask($0) } }
    func taskRuns(_ actionID: String) -> [CommandRun] { (runs[actionID] ?? []).filter { isTask($0) } }

    private func isUp(_ actionID: String) -> Bool {
        let kind = probes[actionID]?.kind
        return kind == .running || kind == .partial
    }

    // MARK: Quick start/stop (sidebar)

    /// "start" command if the action has one, else its first command.
    func primaryCommand(_ action: ActionDef) -> ActionManifest.CommandSpec? {
        action.command("start") ?? action.manifest.commands.first
    }

    /// Up here (not from another checkout) and there's a "stop" to offer instead of play.
    func showsStop(_ action: ActionDef) -> Bool {
        action.command("stop") != nil && isUp(action.id)
    }

    func quickToggle(_ action: ActionDef) {
        if showsStop(action) {
            trigger(actionID: action.id, commandID: "stop")
        } else if let command = primaryCommand(action) {
            trigger(actionID: action.id, commandID: command.id)
        }
    }

    /// Commands that control the service's process: start/restart ("start" or "starts": true)
    /// and "stop". Only the checkout it's running from may use them.
    func commandStarts(_ command: ActionManifest.CommandSpec) -> Bool {
        command.starts ?? (command.id == "start" || command.id == "stop")
    }

    /// Only one checkout per service can run: if this context's service is up from another
    /// checkout, say where so the user stops it there first.
    func blockedStartReason(_ action: ActionDef) -> String? {
        guard probes[action.id]?.kind == .elsewhere else { return nil }
        let other = actions.first { $0.baseID == action.baseID && $0.id != action.id && isUp($0.id) }
        let whereText = other.flatMap { $0.viewID }.flatMap { view($0)?.title }
            ?? probes[action.id]?.checkout.map { ($0 as NSString).lastPathComponent } ?? "another checkout"
        return "\(action.name) is running from \(whereText). Start/stop it from there."
    }

    // MARK: View (bundle) start/stop

    func viewAllUp(_ view: ViewSpec) -> Bool {
        let startable = members(view).filter { $0.command("start") != nil }
        return !startable.isEmpty && startable.allSatisfy { isUp($0.id) }
    }

    func viewAnyUp(_ view: ViewSpec) -> Bool { members(view).contains { isUp($0.id) } }

    func viewBlockedReason(_ view: ViewSpec) -> String? {
        members(view).lazy.compactMap { self.blockedStartReason($0) }.first
    }

    func startView(_ view: ViewSpec) {
        for action in members(view) where action.command("start") != nil {
            guard !isBusy(action.id), !isUp(action.id), blockedStartReason(action) == nil else { continue }
            trigger(actionID: action.id, commandID: "start")
        }
    }

    func stopView(_ view: ViewSpec) {
        for action in members(view) where action.command("stop") != nil && isUp(action.id) {
            guard !isBusy(action.id) else { continue }
            trigger(actionID: action.id, commandID: "stop")
        }
    }

    // MARK: Commands

    func trigger(actionID: String, commandID: String, fromHotKey: Bool = false) {
        Self.debugLog("trigger \(actionID) \(commandID) probe=\(String(describing: probes[actionID]?.kind)) actions=\(actions.count)")
        guard let action = action(actionID), let command = action.command(commandID) else {
            Self.debugLog("  no action/command")
            NSSound.beep(); return
        }
        // Stop may interrupt a start that hasn't come up yet.
        if commandID == "stop", busyRun(actionID) == nil { pending[actionID] = nil }
        if isBusy(actionID) {
            Self.debugLog("  busy with \(busyTitle(actionID) ?? "?")")
            NSSound.beep()
            return
        }
        if commandStarts(command), let reason = blockedStartReason(action) {
            Self.debugLog("  blocked: \(reason)")
            NSSound.beep()
            return
        }
        if let message = command.confirm {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "\(action.name): \(command.title)"
            alert.informativeText = message
            alert.addButton(withTitle: command.title)
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        var inputFile: URL?
        if let spec = command.input {
            guard let text = Self.askForInput(title: "\(action.name): \(command.title)", spec: spec) else { return }
            do { inputFile = try Self.writePrivateTemp(text) } catch {
                NSSound.beep(); return
            }
        }
        // One tail per service: a new follower replaces the old one; tasks and Stop leave it streaming.
        if command.follow == true, let follower = follower(actionID) {
            follower.cancelRequested = true
            follower.appendSystem("▸ Stopped following (\(command.title) started)")
            follower.handle?.terminateGroup(grace: 1)
        }
        if action.manifest.status != nil, commandID == "stop" || commandStarts(command) {
            pending[actionID] = Pending(commandID: commandID, wantUp: commandID != "stop")
        }
        run(action: action, command: command, inputFile: inputFile)
    }

    static func debugLog(_ line: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/devdeck/debug.log")
        let data = Data("\(Date()) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { try? data.write(to: url) }
    }

    private static func askForInput(title: String, spec: ActionManifest.InputSpec) -> String? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = spec.prompt
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 460, height: 150)
        scroll.borderType = .bezelBorder
        let textView = scroll.documentView as! NSTextView
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        alert.accessoryView = scroll
        alert.window.initialFirstResponder = textView
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let text = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func writePrivateTemp(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("devdeck-input-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    /// Cancels the running command, else stops following the log.
    func cancel(actionID: String) {
        guard let run = busyRun(actionID) ?? follower(actionID) else { return }
        cancel(run)
    }

    func cancel(_ run: CommandRun) {
        guard run.state.isRunning else { return }
        run.cancelRequested = true
        run.appendSystem(run.isFollower ? "▸ Stopped following (the service keeps running)"
                                        : "▸ Cancel requested (SIGTERM to process group, SIGKILL in 5s)")
        run.handle?.terminateGroup(grace: run.isFollower ? 1 : 5)
    }

    func stopFollowing(_ actionID: String) { if let run = follower(actionID) { cancel(run) } }

    func cancelAll() {
        for list in runs.values { for run in list where run.state.isRunning { run.handle?.terminateGroup(grace: 1) } }
        hatch.cancelAll()
    }

    private func run(action: ActionDef, command: ActionManifest.CommandSpec, inputFile: URL? = nil) {
        let run = CommandRun(actionID: action.id, commandID: command.id, title: command.title, isFollower: command.follow == true)
        if let viewID = action.viewID, let dir = action.contextDirs.first, view(viewID) != nil {
            run.appendSystem("▸ checkout: \(dir)")
        }
        var list = runs[action.id] ?? []
        list.insert(run, at: 0)
        // Trim the oldest finished runs; never drop one that's still running.
        while list.count > Self.maxRunsPerAction, let i = list.lastIndex(where: { !$0.state.isRunning }) { list.remove(at: i) }
        runs[action.id] = list
        selectedActionID = selectedActionID ?? action.id
        let tabOwner = action.viewID ?? action.id
        if let shown = logTabs[tabOwner], shown != LogTab.none {   // hidden (the default) stays hidden
            logTabs[tabOwner] = isTask(run) ? .run(run.id) : .service(action.id)
        }

        let cwd = action.resolveDirectory(command.cwd ?? action.manifest.cwd)
        run.appendSystem("▸ \(command.run)")
        run.appendSystem("  in \(cwd)")

        var extraEnv = command.env ?? [:]
        if let inputFile { extraEnv["DEVDECK_INPUT_FILE"] = inputFile.path }
        let (exe, args, env) = commandLine(for: action, script: command.run, interactive: command.interactiveShell == true, extraEnv: extraEnv)
        do {
            run.handle = try ProcessSpawner.spawn(
                executable: exe, arguments: args, environment: env, workingDirectory: cwd,
                onOutput: { data, isError in
                    run.receive(data, isError: isError)
                },
                onExit: { code in
                    if let inputFile { try? FileManager.default.removeItem(at: inputFile) }
                    Task { @MainActor [weak self] in
                        run.flush()
                        run.endedAt = Date()
                        run.state = run.cancelRequested ? .cancelled : (code == 0 ? .succeeded : .failed(code))
                        if code != 0, !run.cancelRequested { self?.pending[action.id] = nil }
                        let elapsed = String(format: "%.1fs", run.endedAt!.timeIntervalSince(run.startedAt))
                        run.appendSystem("▸ \(run.cancelRequested ? "Cancelled" : "Exited \(code)") after \(elapsed)")
                        // Failures, and long commands that finish, are worth a notification; log tails aren't.
                        if !run.cancelRequested, !run.isFollower, code != 0 || run.endedAt!.timeIntervalSince(run.startedAt) > 20 {
                            Notifier.shared.post("\(action.name) · \(run.title) " + (code == 0 ? "finished" : "failed"),
                                                 code == 0 ? "After \(elapsed)" : "Exited \(code)", kind: code == 0 ? .running : .error,
                                                 page: action.viewID ?? action.id)
                        }
                        self?.objectWillChange.send()
                        self?.probe(action.id)
                    }
                }
            )
            startFastProbing(action.id)
        } catch {
            if let inputFile { try? FileManager.default.removeItem(at: inputFile) }
            run.appendSystem("▸ \(error.localizedDescription)")
            run.state = .failed(-1)
            run.endedAt = Date()
        }
        objectWillChange.send()
    }

    private func commandLine(for action: ActionDef, script: String, interactive: Bool, extraEnv: [String: String]?) -> (String, [String], [String: String]) {
        let shellEnv = ShellEnvironment.shared
        var env = shellEnv.variables
        env.merge(action.contextEnv) { $1 }
        env.merge(action.manifest.env ?? [:]) { $1 }
        env.merge(extraEnv ?? [:]) { $1 }
        env["DEVDECK_ACTION_DIR"] = action.directory.path
        env["DEVDECK_ACTION_ID"] = action.baseID
        env["DEVDECK_ACTIONS_ROOT"] = action.directory.deletingLastPathComponent().path
        for (key, value) in env where value.hasPrefix("~/") { env[key] = (value as NSString).expandingTildeInPath }
        if interactive { return (shellEnv.shell, ["-ilc", script], env) }
        return ("/bin/zsh", ["-c", script], env)
    }

    // MARK: Status probes

    /// While a command runs, re-probe every 3s so the dot tracks containers coming up/down.
    private func startFastProbing(_ actionID: String) {
        guard action(actionID)?.manifest.status != nil else { return }
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self, self.isBusy(actionID) else { timer.invalidate(); return }
                self.probe(actionID)
            }
        }
    }

    func probe(_ actionID: String) {
        guard envReady, let action = action(actionID), let status = action.manifest.status,
              !probesInFlight.contains(actionID) else { return }
        probesInFlight.insert(actionID)
        let (exe, args, env) = commandLine(for: action, script: status.run, interactive: false, extraEnv: nil)
        let cwd = action.resolveDirectory(status.cwd ?? action.manifest.cwd)
        var output = ""
        let lock = NSLock()
        do {
            let handle = try ProcessSpawner.spawn(
                executable: exe, arguments: args, environment: env, workingDirectory: cwd,
                onOutput: { data, isError in
                    guard !isError else { return }
                    lock.lock(); output += String(decoding: data, as: UTF8.self); lock.unlock()
                },
                onExit: { code in
                    lock.lock(); let text = output; lock.unlock()
                    let lines = text.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }
                    let detail = lines.first ?? ""
                    let checkout = lines.first { $0.hasPrefix("checkout=") }.map { String($0.dropFirst("checkout=".count)) }
                    let kind: ProbeResult.Kind = switch code {
                    case 0: .running
                    case 1: .stopped
                    case 2: .partial
                    default: .error
                    }
                    // A view context is "up" only if it's running from its own checkout.
                    let dirs = action.contextDirs
                    let elsewhere = !dirs.isEmpty && (kind == .running || kind == .partial)
                        && checkout.map { path in !dirs.contains { path == $0 || path.hasPrefix($0 + "/") } } == true
                    if ProcessInfo.processInfo.environment["DEVDECK_DEBUG"] != nil {
                        FileHandle.standardError.write("probe \(actionID) kind=\(kind) checkout=\(checkout ?? "nil") dirs=\(dirs) elsewhere=\(elsewhere)\n".data(using: .utf8)!)
                    }
                    let result = elsewhere
                        ? ProbeResult(kind: .elsewhere, detail: "running from \(((checkout ?? "") as NSString).lastPathComponent)", checkout: checkout)
                        : ProbeResult(kind: kind, detail: detail, checkout: checkout)
                    Task { @MainActor [weak self] in
                        self?.probesInFlight.remove(actionID)
                        self?.probes[actionID] = result
                        self?.settlePending(actionID)
                    }
                }
            )
            DispatchQueue.global().asyncAfter(deadline: .now() + 20) { handle.terminateGroup(grace: 1) }
        } catch {
            probesInFlight.remove(actionID)
            probes[actionID] = ProbeResult(kind: .error, detail: error.localizedDescription)
        }
    }
}
