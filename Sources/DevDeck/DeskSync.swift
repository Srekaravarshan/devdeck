import AppKit
import Security
import SwiftUI

// Built-in desk sync: fills the desk file from the user's own Jira issues and GitHub PRs, so the Desk pages
// work without Claude. Read-only on both sides. Runs on launch (once the login-shell env is ready, for `gh`),
// every `deskSyncMinutes`, and from the Sync button. What it may change in the file: DeskMerge.swift.
// The release calendar and collections stay with Claude (optional); releases can also be added by hand.

// MARK: - Settings and credential

enum DeskSyncSettings {
    static let minutesKey = "deskSyncMinutes"
    static let emailKey = "jiraEmail"
    static let jqlKey = "deskSyncJQL"
    static let ownerKey = "deskSyncGitHubOwner"
    static let defaultJQL = "assignee = currentUser() AND (statusCategory != Done OR updated >= -30d) ORDER BY updated DESC"

    static var minutes: Int { UserDefaults.standard.object(forKey: minutesKey) as? Int ?? 15 }
    static var jql: String { (UserDefaults.standard.string(forKey: jqlKey)).flatMap { $0.isEmpty ? nil : $0 } ?? defaultJQL }
    static var owner: String { UserDefaults.standard.string(forKey: ownerKey)?.trimmingCharacters(in: .whitespaces) ?? "" }

    /// Env overrides exist for tests against a local stub (docs/verifying-changes.md); normal use is Settings.
    static var site: String? {
        let env = ProcessInfo.processInfo.environment["DEVDECK_JIRA_BASE"]
        let s = (env ?? UserDefaults.standard.string(forKey: "jiraBase") ?? "").trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : (s.hasSuffix("/") ? String(s.dropLast()) : s)
    }

    static var email: String? {
        let s = ProcessInfo.processInfo.environment["DEVDECK_JIRA_EMAIL"] ?? UserDefaults.standard.string(forKey: emailKey) ?? ""
        return s.isEmpty ? nil : s
    }
}

/// DevDeck's own Keychain item for the Jira API token (Hatch's item belongs to Hatch; DevDeck never reads it).
enum JiraToken {
    private static let service = "local.devdeck.jira-api-token"

    static func read(account: String) -> String? {
        if let t = ProcessInfo.processInfo.environment["DEVDECK_JIRA_TOKEN"] { return t }
        // Snapshot runs never touch the Keychain (a prompt would block the shot).
        guard ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil else { return nil }
        var out: CFTypeRef?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func exists(account: String) -> Bool {
        guard ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil else { return false }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecUseAuthenticationUI as String: kSecUseAuthenticationUISkip]
        let s = SecItemCopyMatching(q as CFDictionary, nil)
        return s == errSecSuccess || s == errSecInteractionNotAllowed
    }

    @discardableResult
    static func save(_ token: String, account: String) -> Bool {
        delete(account: account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecAttrLabel as String: "DevDeck Jira API token",
                                kSecValueData as String: Data(token.utf8)]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: - Fetching

struct SyncFailure: Error, LocalizedError {
    var message: String
    /// What the user can do about it ("Add a Jira API token in Settings").
    var hint: String?
    var errorDescription: String? { message }
}

enum JiraFetch {
    private static let fields = ["summary", "status", "issuetype", "priority", "labels", "fixVersions", "updated"]

    /// Every page of a JQL search (`/rest/api/3/search/jql`, token paging). Throws on any failed page, so a
    /// partial result never empties the backlog.
    static func search(site: String, email: String, token: String, jql: String) async throws -> [JiraIssue] {
        guard let url = URL(string: site + "/rest/api/3/search/jql") else { throw SyncFailure(message: "Jira site isn't a URL: \(site)", hint: "Fix it in Settings › Desk sync.") }
        let auth = "Basic " + Data("\(email):\(token)".utf8).base64EncodedString()
        try await checkAuth(site: site, auth: auth)
        var issues: [JiraIssue] = []
        var next: String?
        for _ in 0..<20 {
            var body: [String: Any] = ["jql": jql, "fields": fields, "maxResults": 100]
            if let next { body["nextPageToken"] = next }
            var req = URLRequest(url: url, timeoutInterval: 30)
            req.httpMethod = "POST"
            req.setValue(auth, forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, resp): (Data, URLResponse)
            do { (data, resp) = try await URLSession.shared.data(for: req) } catch {
                throw SyncFailure(message: "Couldn't reach Jira: \(error.localizedDescription)", hint: nil)
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            switch code {
            case 200: break
            case 401, 403: throw SyncFailure(message: "Jira refused the credential (HTTP \(code)).", hint: "Check the email and API token in Settings › Desk sync.")
            default:
                let msg = (json?["errorMessages"] as? [String])?.first ?? "HTTP \(code)"
                throw SyncFailure(message: "Jira search failed: \(msg)", hint: code == 400 ? "Check the JQL in Settings › Desk sync." : nil)
            }
            // A 200 without an issues list (a login page, a proxy) must not read as "no issues": that would empty the backlog.
            guard let page = json?["issues"] as? [[String: Any]] else { throw SyncFailure(message: "Jira answered without an issue list.", hint: "Check the Jira site in Settings › Desk sync.") }
            for raw in page { if let i = issue(raw, site: site) { issues.append(i) } }
            next = json?["nextPageToken"] as? String
            if next == nil || json?["isLast"] as? Bool == true { return issues }
        }
        throw SyncFailure(message: "Jira returned more than 2000 issues; narrow the JQL.", hint: "Settings › Desk sync › JQL.")
    }

    /// Jira serves a bad or missing credential as an anonymous user: search then answers 200 with no issues,
    /// which would empty the backlog. `/myself` answers 401 instead, so check it first.
    private static func checkAuth(site: String, auth: String) async throws {
        guard let url = URL(string: site + "/rest/api/3/myself") else { return }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let resp: URLResponse
        do { (_, resp) = try await URLSession.shared.data(for: req) } catch {
            throw SyncFailure(message: "Couldn't reach Jira: \(error.localizedDescription)", hint: nil)
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw SyncFailure(message: "Jira refused the credential (HTTP \(code)).", hint: "Check the email and API token in Settings › Desk sync.")
        }
    }

    static func issue(_ raw: [String: Any], site: String) -> JiraIssue? {
        guard let key = raw["key"] as? String else { return nil }
        let f = raw["fields"] as? [String: Any] ?? [:]
        func name(_ k: String) -> String? { (f[k] as? [String: Any])?["name"] as? String }
        let status = f["status"] as? [String: Any]
        return JiraIssue(
            key: key, title: f["summary"] as? String, status: status?["name"] as? String,
            category: (status?["statusCategory"] as? [String: Any])?["key"] as? String,
            type: name("issuetype"), priority: name("priority"),
            labels: f["labels"] as? [String] ?? [],
            fixVersions: (f["fixVersions"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String },
            updated: (f["updated"] as? String).map { String($0.prefix(10)) },
            url: site + "/browse/" + key)
    }
}

enum GitHubFetch {
    private static let query = """
    query($q: String!, $after: String) { search(query: $q, type: ISSUE, first: 100, after: $after) {
      pageInfo { hasNextPage endCursor }
      nodes { ... on PullRequest { number title url state headRefName baseRefName reviewDecision repository { nameWithOwner } } } } }
    """

    /// The user's open PRs plus those updated in the last 30 days, through `gh` (the user's own login).
    static func myPRs(owner: String) async throws -> [GitHubPR] {
        let since = Calendar.current.date(byAdding: .day, value: -30, to: Date())!
        let day = DeskEdit.stamp(since).prefix(10)
        let scope = owner.isEmpty ? "" : " org:\(owner)"
        var seen = Set<String>()
        var out: [GitHubPR] = []
        for q in ["is:pr author:@me is:open\(scope)", "is:pr author:@me updated:>=\(day)\(scope)"] {
            for pr in try await search(q) where seen.insert(pr.url).inserted { out.append(pr) }
        }
        return out
    }

    /// Every PR into these release branches (anyone's: squad lines are shared), for `releasePrs`.
    static func releasePRs(names: [String], owner: String) async throws -> [GitHubPR] {
        let scope = owner.isEmpty ? "" : " org:\(owner)"
        var out: [GitHubPR] = []
        for n in names { out += try await search("is:pr base:\(n)\(scope)") }
        return out
    }

    private static func search(_ q: String) async throws -> [GitHubPR] {
        var prs: [GitHubPR] = []
        var after: String?
        for _ in 0..<10 {
            var args = ["api", "graphql", "-f", "query=\(query)", "-f", "q=\(q)"]
            if let after { args += ["-f", "after=\(after)"] }
            let data = try await run("gh", args, env: ShellEnvironment.shared.variables.merging(["GH_PROMPT_DISABLED": "1", "NO_COLOR": "1"]) { $1 })
            let search = (((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["data"] as? [String: Any])?["search"] as? [String: Any]
            guard let search else { throw SyncFailure(message: "Unexpected output from gh.", hint: nil) }
            for n in search["nodes"] as? [[String: Any]] ?? [] {
                guard let num = n["number"] as? Int, let url = n["url"] as? String,
                      let repo = (n["repository"] as? [String: Any])?["nameWithOwner"] as? String else { continue }
                let state = (n["state"] as? String) == "MERGED" ? "merged" : (n["state"] as? String) == "OPEN" ? "open" : "declined"
                prs.append(GitHubPR(ownerRepo: repo, number: num, title: n["title"] as? String ?? "", url: url, state: state,
                                    review: (n["reviewDecision"] as? String)?.lowercased(),
                                    head: n["headRefName"] as? String ?? "", base: n["baseRefName"] as? String ?? ""))
            }
            let page = search["pageInfo"] as? [String: Any]
            guard page?["hasNextPage"] as? Bool == true, let c = page?["endCursor"] as? String else { return prs }
            after = c
        }
        return prs
    }

    /// Runs a CLI from the login-shell PATH; stdout on success, a SyncFailure with gh-style hints otherwise.
    static func run(_ tool: String, _ args: [String], env: [String: String]) async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            var out = Data(), err = Data()
            let lock = NSLock()
            do {
                let handle = try ProcessSpawner.spawn(
                    executable: "/bin/zsh", arguments: ["-c", tool + " \"$@\"", tool] + args, environment: env, workingDirectory: NSHomeDirectory(),
                    onOutput: { d, isErr in lock.lock(); if isErr { err.append(d) } else { out.append(d) }; lock.unlock() },
                    onExit: { code in
                        lock.lock(); let o = out, e = String(decoding: err, as: UTF8.self); lock.unlock()
                        if code == 0 { cont.resume(returning: o); return }
                        let line = e.split(separator: "\n").last.map(String.init) ?? "\(tool) exited \(code)"
                        let hint: String? = code == 127 || e.contains("command not found") ? (tool == "gh" ? "Install the GitHub CLI: brew install gh" : "\(tool) isn't on your PATH.")
                            : e.contains("auth login") || e.contains("not logged") ? "Run gh auth login in Terminal." : nil
                        cont.resume(throwing: SyncFailure(message: "\(tool): " + line, hint: hint))
                    })
                DispatchQueue.global().asyncAfter(deadline: .now() + 60) { handle.terminateGroup(grace: 1) }
            } catch {
                cont.resume(throwing: SyncFailure(message: error.localizedDescription, hint: nil))
            }
        }
    }
}

// MARK: - Store

@MainActor
final class DeskSync: ObservableObject {
    static let shared = DeskSync()

    struct Source: Equatable {
        var at: Date?
        var count: Int?
        var error: String?
        var hint: String?
    }

    @Published private(set) var running = false
    @Published private(set) var jira = Source()
    @Published private(set) var github = Source()
    private var timer: Task<Void, Never>?
    private var started = false

    var hasProblem: Bool { jira.error != nil || github.error != nil }

    /// Called once the login-shell env is ready. Not in snapshot runs; `DEVDECK_SYNC_ONCE=1` (test file only)
    /// syncs once, logs the result and quits.
    func start() {
        guard !started else { return }
        started = true
        let env = ProcessInfo.processInfo.environment
        if env["DEVDECK_SYNC_ONCE"] != nil {
            guard env["DEVDECK_DESK_FILE"] != nil, env["DEVDECK_PLATE_FILE"] != nil, env["DEVDECK_SNAPSHOT"] == nil else {
                log("refused: DEVDECK_SYNC_ONCE needs DEVDECK_DESK_FILE and DEVDECK_PLATE_FILE (test files) and no DEVDECK_SNAPSHOT")
                NSApp.terminate(nil)
                return
            }
            Task {
                await sync()
                log("jira \(jira.error ?? "ok \(jira.count ?? 0)") · github \(github.error ?? "ok \(github.count ?? 0)")")
                NSApp.terminate(nil)
            }
            return
        }
        guard env["DEVDECK_SNAPSHOT"] == nil else { return }
        reschedule()
    }

    /// Syncs now (unless `syncNow` is false), then every `deskSyncMinutes` (0: only on launch and from the Sync button).
    func reschedule(syncNow: Bool = true) {
        guard started, ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT"] == nil else { return }
        timer?.cancel()
        timer = Task { [weak self] in
            if syncNow { await self?.sync() }
            while !Task.isCancelled {
                let m = DeskSyncSettings.minutes
                guard m > 0 else { return }
                try? await Task.sleep(nanoseconds: UInt64(m) * 60 * 1_000_000_000)
                if Task.isCancelled { return }
                await self?.sync()
            }
        }
    }

    func sync() async {
        guard !running else { return }
        running = true
        defer { running = false }

        async let jiraResult = fetchJira()
        async let ghResult = fetchGitHub()
        let (j, g) = await (jiraResult, ghResult)

        var jiraData: (assigned: [JiraIssue], others: [JiraIssue])?
        switch j {
        case .success(let v): jiraData = v
        case .failure(let e): jira.error = e.message; jira.hint = e.hint
        }
        var prs: [GitHubPR]?
        switch g {
        case .success(let v): prs = v
        case .failure(let e): github.error = e.message; github.hint = e.hint
        }
        guard jiraData != nil || prs != nil else { return }
        // PRs alone have no tickets to attach to: don't create an empty desk (it would hide the setup hint).
        let exists = FileManager.default.fileExists(atPath: DeskStore.fileURL.path)
        if !exists, jiraData == nil {
            if let prs { github = Source(at: Date(), count: prs.count) }
            return
        }
        let ok = DeskStore.shared.write(allowCreate: true) { data in
            try DeskMerge.sync(data, jira: jiraData, github: prs)
        }
        let now = Date()
        if let jiraData {
            if ok { jira = Source(at: now, count: jiraData.assigned.count) } else { jira.error = DeskStore.shared.error }
        }
        if let prs {
            if ok { github = Source(at: now, count: prs.count) } else { github.error = DeskStore.shared.error }
        }
    }

    private func fetchJira() async -> Result<(assigned: [JiraIssue], others: [JiraIssue]), SyncFailure> {
        guard let site = DeskSyncSettings.site, let email = DeskSyncSettings.email else {
            return .failure(SyncFailure(message: "Jira isn't set up.", hint: "Add your Jira site, email and an API token in Settings › Desk sync (Fill from Hatch fills the first two)."))
        }
        guard let token = JiraToken.read(account: email) else {
            return .failure(SyncFailure(message: "No Jira API token.", hint: "Create one at id.atlassian.com › Security › API tokens and save it in Settings › Desk sync."))
        }
        do {
            let assigned = try await JiraFetch.search(site: site, email: email, token: token, jql: DeskSyncSettings.jql)
            let have = Set(assigned.map(\.key))
            let missing = Array(Set(DeskMerge.releaseKeys((try? Data(contentsOf: DeskStore.fileURL)) ?? Data())).subtracting(have)).sorted()
            var others: [JiraIssue] = []
            for chunk in stride(from: 0, to: missing.count, by: 50).map({ Array(missing[$0..<min($0 + 50, missing.count)]) }) {
                // A key Jira doesn't know fails the whole JQL; skip those tickets rather than the sync.
                others += (try? await JiraFetch.search(site: site, email: email, token: token, jql: "key in (\(chunk.joined(separator: ",")))")) ?? []
            }
            return .success((assigned, others))
        } catch let e as SyncFailure {
            return .failure(e)
        } catch {
            return .failure(SyncFailure(message: error.localizedDescription))
        }
    }

    private func fetchGitHub() async -> Result<[GitHubPR], SyncFailure> {
        do {
            var prs = try await GitHubFetch.myPRs(owner: DeskSyncSettings.owner)
            let names = DeskMerge.currentReleaseNames((try? Data(contentsOf: DeskStore.fileURL)) ?? Data())
            let seen = Set(prs.map(\.url))
            prs += try await GitHubFetch.releasePRs(names: names, owner: DeskSyncSettings.owner).filter { !seen.contains($0.url) }
            return .success(prs)
        } catch let e as SyncFailure {
            return .failure(e)
        } catch {
            return .failure(SyncFailure(message: error.localizedDescription))
        }
    }

    private func log(_ s: String) { FileHandle.standardError.write(Data("desk-sync: \(s)\n".utf8)) }

    /// Site and email from Hatch's Jira login (`hatch jira whoami --json`: public profile only, no token).
    static func hatchIdentity() async -> (site: String, email: String)? {
        struct Who: Decodable { var `self`: String?; var emailAddress: String? }
        let env = HatchStore.environment()
        guard let out = try? await GitHubFetch.run("hatch", ["jira", "whoami", "--json"], env: env),
              let who = try? JSONDecoder().decode(Who.self, from: out), let s = who.`self`, let u = URL(string: s),
              let host = u.host, let email = who.emailAddress else { return nil }
        return ("https://" + host, email)
    }
}

// MARK: - UI

/// Toolbar for every Desk page: Sync, with last-synced time, per-source errors and sign-in hints in a popover.
struct DeskSyncToolbar: View {
    @ObservedObject private var sync = DeskSync.shared
    @State private var showInfo = false

    var body: some View {
        HStack(spacing: 2) {
            Button { showInfo.toggle() } label: {
                Label("Sync status", systemImage: sync.hasProblem ? "exclamationmark.triangle" : "checkmark.circle")
                    .foregroundStyle(sync.hasProblem ? Tag.orange.ink : Theme.ink2)
            }
            .help(sync.hasProblem ? "Desk sync has a problem" : "Desk sync status")
            .popover(isPresented: $showInfo, arrowEdge: .bottom) { DeskSyncStatus().padding(14).frame(width: 340) }
            Button { Task { await sync.sync() } } label: {
                if sync.running { ProgressView().controlSize(.small) } else { Label("Sync Desk", systemImage: "tray.and.arrow.down") }
            }
            .disabled(sync.running)
            .help("Fetch your Jira issues and GitHub PRs into the desk")
        }
    }
}

struct DeskSyncStatus: View {
    @ObservedObject private var sync = DeskSync.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Desk sync").font(.dsTitle)
            row("Jira", sync.jira, noun: "issue")
            row("GitHub", sync.github, noun: "PR")
            Text("Releases come from Claude's calendar sync or Releases › Add Release. Collections are Claude only.")
                .font(.dsSmall).foregroundStyle(Theme.ink3).fixedSize(horizontal: false, vertical: true)
            HStack {
                SettingsLink { Text("Settings…") }
                Spacer()
                Text(DeskSyncSettings.minutes > 0 ? "Every \(DeskSyncSettings.minutes) min" : "Manual only").font(.dsSmall).foregroundStyle(Theme.ink3)
            }
        }
        .textSelection(.enabled)
    }

    private func row(_ name: String, _ s: DeskSync.Source, noun: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                StatusGlyph(kind: s.error != nil ? .partial : s.at != nil ? .running : .stopped, size: 8)
                Text(name).font(.system(size: 12, weight: .semibold))
                Spacer()
                if let at = s.at {
                    Text("\(s.count.map { plural($0, noun) + " · " } ?? "")\(at.formatted(.relative(presentation: .named)))")
                        .font(.dsSmall).foregroundStyle(Theme.ink2)
                } else if s.error == nil {
                    Text("not synced yet").font(.dsSmall).foregroundStyle(Theme.ink3)
                }
            }
            if let e = s.error { Text(e).font(.dsSmall).foregroundStyle(Tag.orange.ink).fixedSize(horizontal: false, vertical: true) }
            if let h = s.hint { Text(h).font(.dsSmall).foregroundStyle(Theme.ink2).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// Settings › Desk sync.
struct DeskSyncSettingsSection: View {
    @AppStorage("jiraBase") private var site = ""
    @AppStorage(DeskSyncSettings.emailKey) private var email = ""
    @AppStorage(DeskSyncSettings.jqlKey) private var jql = ""
    @AppStorage(DeskSyncSettings.ownerKey) private var owner = ""
    @AppStorage(DeskSyncSettings.minutesKey) private var minutes = 15
    @State private var token = ""
    @State private var hasToken = false
    @State private var note: String?

    var body: some View {
        Section("Desk sync") {
            TextField("Jira site", text: $site, prompt: Text("https://your-site.atlassian.net"))
            TextField("Jira email", text: $email, prompt: Text("you@company.com"))
            HStack {
                SecureField("API token", text: $token, prompt: Text(hasToken ? "Saved in Keychain" : "Paste a token"))
                Button("Save") {
                    hasToken = JiraToken.save(token, account: email)
                    note = hasToken ? "Token saved in DevDeck's Keychain item. Syncing now." : "Couldn't save to the Keychain."
                    token = ""
                    // Sync now, so an earlier "No Jira API token" error doesn't stay up until the next scheduled sync.
                    if hasToken { DeskSync.shared.reschedule() }
                }
                .disabled(token.isEmpty || email.isEmpty)
                if hasToken { Button("Remove") { JiraToken.delete(account: email); hasToken = false; note = nil } }
            }
            HStack {
                Button("Fill from Hatch") {
                    Task {
                        if let who = await DeskSync.hatchIdentity() { site = who.site; email = who.email; note = "Filled from hatch jira whoami." }
                        else { note = "hatch jira whoami didn't answer. Run hatch jira login first, or type them in." }
                        hasToken = JiraToken.exists(account: email)
                    }
                }
                Link("Create an API token", destination: URL(string: "https://id.atlassian.com/manage-profile/security/api-tokens")!)
            }
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            TextField("JQL", text: $jql, prompt: Text(DeskSyncSettings.defaultJQL), axis: .vertical).lineLimit(1...3)
            TextField("GitHub owner", text: $owner, prompt: Text("any (e.g. your org)"))
            Text("PRs come from gh (your active gh login). Leave the owner empty to search every org.").font(.caption).foregroundStyle(.secondary)
            Stepper(minutes == 0 ? "Sync on launch and with the Sync button only" : "Sync every \(minutes) min", value: $minutes, in: 0...240, step: 5)
                .onChange(of: minutes) { DeskSync.shared.reschedule(syncNow: false) }
        }
        .onAppear { hasToken = !email.isEmpty && JiraToken.exists(account: email) }
        .onChange(of: email) { hasToken = !email.isEmpty && JiraToken.exists(account: email) }
    }
}
