import AppKit
import SwiftUI

// Connections: every account and tool DevDeck needs, checked in one place, each with a button that connects
// it (a browser page, a sign-in command in Terminal, or the place in DevDeck that finishes it). Shown at the
// top of Settings and as Helpers › Setup. Checks only read: `gh auth status`, `aws configure get`, `docker info`,
// whether a secret file exists (never its contents).

struct ConnFix: Identifiable, Hashable {
    enum Kind: Hashable {
        case terminal(String)     // run in Terminal (interactive sign-ins)
        case url(URL)             // open in the browser
        case page(String)         // open a DevDeck page
        case installSkill         // copy the desk skill into ~/.claude/skills
    }
    let title: String
    let kind: Kind
    var primary = false
    var id: String { title }
}

struct ConnCheck: Identifiable {
    enum State { case ok, missing, warn, checking }
    let id: String
    let title: String
    let icon: String
    var state: State = .checking
    var detail = ""
    var fixes: [ConnFix] = []
    /// What it's for, shown under the title.
    let why: String
}

@MainActor
final class Connections: ObservableObject {
    static let shared = Connections()
    @Published private(set) var checks: [ConnCheck] = Connections.initial
    @Published private(set) var running = false
    @Published private(set) var checkedAt: Date?

    nonisolated static var awsProfile: String { ShellEnvironment.shared.variables["AWS_KEYS_PROFILE"].flatMap { $0.isEmpty ? nil : $0 } ?? "ss-dev" }
    nonisolated static let awsPortal = URL(string: "https://surveysparrow.awsapps.com/start")!
    nonisolated static let jiraTokenPage = URL(string: "https://id.atlassian.com/manage-profile/security/api-tokens")!
    nonisolated static let claudeDocs = URL(string: "https://docs.claude.com/en/docs/claude-code/setup")!

    /// The DevDeck checkout (the actions folder is a link into it), for the Brewfile and the desk skill.
    nonisolated static var repo: URL? {
        let link = ActionLoader.actionsDirectory.resolvingSymlinksInPath()
        let root = link.deletingLastPathComponent()
        return FileManager.default.fileExists(atPath: root.appendingPathComponent("Brewfile").path) ? root : nil
    }

    nonisolated private static let initial: [ConnCheck] = [
        ConnCheck(id: "shell", title: "Shell environment", icon: "terminal", why: "brew, nvm and node from your login shell; every button needs it"),
        ConnCheck(id: "tools", title: "Command-line tools", icon: "shippingbox", why: "git, gh, tmux, node, aws, docker (Brewfile)"),
        ConnCheck(id: "github", title: "GitHub", icon: "arrow.triangle.pull", why: "clone repos, PRs on the desk, Hatch's npm package"),
        ConnCheck(id: "hatch", title: "Hatch", icon: "bird", why: "tickets, PRs, Flock, squad lines, staging"),
        ConnCheck(id: "jira", title: "Jira (Desk sync)", icon: "ticket", why: "your tickets, statuses and backlog on the Desk and Flow pages"),
        ConnCheck(id: "flock", title: "Flock", icon: "checkmark.seal", why: "review status and findings on PRs"),
        ConnCheck(id: "aws", title: "AWS (app-v1 server)", icon: "key", why: "daily SSO keys for app-v1 server"),
        ConnCheck(id: "docker", title: "Docker", icon: "cube.box", why: "the Org stack: Postgres, Redis, DynamoDB, …"),
        ConnCheck(id: "claude", title: "Claude Code + desk skill", icon: "sparkles", why: "optional: release calendar, todos, daily log, collections"),
    ]

    var problems: Int { checks.filter { $0.state == .missing || $0.state == .warn }.count }

    func refresh() {
        guard !running else { return }
        running = true
        checks = Self.initial
        Task.detached(priority: .userInitiated) {
            let results = await withTaskGroup(of: ConnCheck.self) { group in
                for c in Self.initial { group.addTask { await Self.run(c) } }
                var out: [String: ConnCheck] = [:]
                for await r in group { out[r.id] = r }
                return out
            }
            await MainActor.run {
                self.checks = Self.initial.map { results[$0.id] ?? $0 }
                self.running = false
                self.checkedAt = Date()
            }
        }
    }

    // MARK: Checks (off the main thread)

    nonisolated private static func sh(_ cmd: String, timeout: TimeInterval = 12) -> (code: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", cmd]
        p.environment = ShellEnvironment.shared.variables
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let deadline = DispatchTime.now() + timeout
        DispatchQueue.global().asyncAfter(deadline: deadline) { if p.isRunning { p.terminate() } }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    nonisolated private static func has(_ tool: String) -> Bool { sh("command -v \(tool)").code == 0 }

    nonisolated private static func run(_ base: ConnCheck) async -> ConnCheck {
        var c = base
        switch c.id {
        case "shell":
            if let e = ShellEnvironment.shared.captureError {
                c.state = .warn; c.detail = e
                c.fixes = [ConnFix(title: "Check timing", kind: .terminal("time zsh -ilc true"))]
            } else { c.state = .ok; c.detail = "Login shell environment loaded" }

        case "tools":
            let missing = ["git", "gh", "tmux", "node", "aws", "docker", "python3"].filter { !has($0) }
            if missing.isEmpty { c.state = .ok; c.detail = "All found" } else {
                c.state = .missing; c.detail = "Missing: " + missing.joined(separator: ", ")
                if let r = repo { c.fixes = [ConnFix(title: "Install (brew bundle)", kind: .terminal("cd \(shellQuote(r.path)) && brew bundle --file=Brewfile"), primary: true)] }
                if missing.contains("node") { c.fixes.append(ConnFix(title: "Install Node", kind: .terminal("nvm install 24 && nvm alias default 24"))) }
            }

        case "github":
            guard has("gh") else { c.state = .missing; c.detail = "gh isn't installed"; break }
            let r = sh("gh auth status -h github.com")
            if r.code != 0 {
                c.state = .missing; c.detail = "Not signed in"
                c.fixes = [ConnFix(title: "Sign in", kind: .terminal("gh auth login -h github.com -p ssh -w"), primary: true)]
            } else {
                let account = r.out.range(of: #"account (\S+)"#, options: .regularExpression).map { String(r.out[$0].dropFirst(8)) } ?? "signed in"
                if r.out.contains("read:packages") { c.state = .ok; c.detail = "Signed in as \(account)" } else {
                    c.state = .warn; c.detail = "Signed in as \(account); missing the read:packages scope Hatch's install needs"
                    c.fixes = [ConnFix(title: "Add scope", kind: .terminal("gh auth refresh -h github.com -s read:packages"), primary: true)]
                }
            }

        case "hatch":
            if !has("hatch") {
                c.state = .missing; c.detail = "Not installed"
                c.fixes = [ConnFix(title: "Install", kind: .terminal(
                    "npm config set @surveysparrow:registry https://npm.pkg.github.com && npm config set //npm.pkg.github.com/:_authToken \"$(gh auth token)\" && npm install -g @surveysparrow/hatch && hatch login"),
                    primary: true)]
            } else {
                let r = sh("hatch whoami", timeout: 15)
                if r.code == 0 { c.state = .ok; c.detail = "Installed and signed in to GitHub" } else {
                    c.state = .missing; c.detail = "Installed, not signed in"
                    c.fixes = [ConnFix(title: "Sign in", kind: .terminal("hatch login"), primary: true)]
                }
                c.fixes.append(ConnFix(title: "Jira, Jenkins, AIO sign-ins", kind: .page(HatchNav.account)))
            }

        case "jira":
            let d = UserDefaults.standard
            let site = (d.string(forKey: "jiraBase") ?? "").trimmingCharacters(in: .whitespaces)
            let email = (d.string(forKey: DeskSyncSettings.emailKey) ?? "").trimmingCharacters(in: .whitespaces)
            let token = ProcessInfo.processInfo.environment["DEVDECK_JIRA_TOKEN"] != nil || SecretFile.exists("jira-api-token")
            if !site.isEmpty, !email.isEmpty, token { c.state = .ok; c.detail = "\(email) on \(URL(string: site)?.host ?? site)" } else {
                c.state = .missing
                c.detail = [site.isEmpty ? "site" : nil, email.isEmpty ? "email" : nil, token ? nil : "API token"].compactMap { $0 }.joined(separator: ", ") + " not set"
                c.fixes = [ConnFix(title: "Create API token", kind: .url(jiraTokenPage), primary: true),
                           ConnFix(title: "Paste it in Desk sync", kind: .page(settingsPage))]
            }

        case "flock":
            if ProcessInfo.processInfo.environment["DEVDECK_FLOCK_KEY"] != nil || SecretFile.exists("flock-api-key") { c.state = .ok; c.detail = "API key saved" } else {
                c.state = .warn; c.detail = "No API key (Flock columns stay empty)"
                c.fixes = [ConnFix(title: "Paste key in Flock settings", kind: .page(settingsPage))]
            }

        case "aws":
            guard has("aws") else { c.state = .missing; c.detail = "AWS CLI isn't installed"; break }
            let profile = awsProfile
            let conf = sh("aws configure get sso_start_url --profile \(shellQuote(profile)) || aws configure get sso_session --profile \(shellQuote(profile))")
            if conf.code != 0 || conf.out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                c.state = .missing; c.detail = "Profile \(profile) isn't set up"
                c.fixes = [ConnFix(title: "Set up SSO", kind: .terminal("aws configure sso --profile \(shellQuote(profile))"), primary: true),
                           ConnFix(title: "Open AWS portal", kind: .url(awsPortal))]
            } else if sh("aws sts get-caller-identity --profile \(shellQuote(profile))", timeout: 15).code == 0 {
                c.state = .ok; c.detail = "Profile \(profile), SSO session active"
                c.fixes = [ConnFix(title: "Open AWS portal", kind: .url(awsPortal))]
            } else {
                c.state = .warn; c.detail = "Profile \(profile) set up; SSO session expired (normal each day)"
                c.fixes = [ConnFix(title: "Sign in", kind: .terminal("aws sso login --profile \(shellQuote(profile))"), primary: true),
                           ConnFix(title: "Open AWS portal", kind: .url(awsPortal))]
            }

        case "docker":
            guard has("docker") else {
                c.state = .missing; c.detail = "docker CLI not found (install OrbStack, then open it once)"
                c.fixes = [ConnFix(title: "Install OrbStack", kind: .terminal("brew install --cask orbstack && open -a OrbStack"), primary: true)]
                break
            }
            if sh("docker info --format '{{.ServerVersion}}'", timeout: 8).code == 0 { c.state = .ok; c.detail = "Daemon running" } else {
                c.state = .warn; c.detail = "Daemon not running (Org stack › Start opens it)"
                c.fixes = [ConnFix(title: "Open OrbStack", kind: .terminal("open -a OrbStack || open -a Docker"), primary: true)]
            }

        case "claude":
            let skill = FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.claude/skills/cutoff-desk/SKILL.md")
            let config = FileManager.default.fileExists(atPath: NSHomeDirectory() + "/.config/devdeck/desk-skill.json")
            if !has("claude") {
                c.state = .warn; c.detail = "Claude Code isn't installed (optional)"
                c.fixes = [ConnFix(title: "Install Claude Code", kind: .url(claudeDocs), primary: true)]
            } else if !skill || !config {
                c.state = .warn; c.detail = skill ? "Skill installed; ~/.config/devdeck/desk-skill.json missing" : "Desk skill not installed"
                c.fixes = [ConnFix(title: skill ? "Create config" : "Install skill", kind: .installSkill, primary: true)]
            } else { c.state = .ok; c.detail = "Installed, desk skill ready" }

        default: break
        }
        return c
    }

    nonisolated static let settingsPage = "settings"

    // MARK: Fixes

    func perform(_ fix: ConnFix) {
        switch fix.kind {
        case .terminal(let cmd): HatchStore.runInTerminal(cmd)
        case .url(let u): NSWorkspace.shared.open(u)
        case .page(let id):
            if id == Self.settingsPage { NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil); NSApp.activate() }
            else { ActionStore.current?.selectedActionID = id }
        case .installSkill: installSkill()
        }
    }

    /// Copies `claude/skills/cutoff-desk` into `~/.claude/skills` (keeps an existing copy) and the example config
    /// into `~/.config/devdeck/desk-skill.json` when there is none, then opens the config to fill in.
    private func installSkill() {
        guard let repo = Self.repo else { return }
        let fm = FileManager.default
        let src = repo.appendingPathComponent("claude/skills/cutoff-desk")
        let skills = URL(fileURLWithPath: NSHomeDirectory() + "/.claude/skills")
        let dst = skills.appendingPathComponent("cutoff-desk")
        try? fm.createDirectory(at: skills, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: dst.path) { try? fm.copyItem(at: src, to: dst) }
        let config = URL(fileURLWithPath: NSHomeDirectory() + "/.config/devdeck/desk-skill.json")
        if !fm.fileExists(atPath: config.path) {
            try? fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.copyItem(at: src.appendingPathComponent("config.example.json"), to: config)
            NSWorkspace.shared.open(config)
        }
        refresh()
    }
}

nonisolated func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

// MARK: - Views

/// The list of connections with their state and Connect buttons.
struct ConnectionsList: View {
    @ObservedObject private var conn = Connections.shared
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(conn.checks.enumerated()), id: \.element.id) { i, c in
                if i > 0 { Divider() }
                ConnRow(check: c, compact: compact)
            }
        }
        .onAppear { if conn.checkedAt == nil { conn.refresh() } }
    }
}

private struct ConnRow: View {
    let check: ConnCheck
    var compact: Bool
    @ObservedObject private var conn = Connections.shared

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            dot
            VStack(alignment: .leading, spacing: 2) {
                Label(check.title, systemImage: check.icon).font(.system(size: 13, weight: .medium))
                Text(check.state == .checking ? "Checking…" : check.detail).font(.caption).foregroundStyle(.secondary)
                if !compact { Text(check.why).font(.caption2).foregroundStyle(.tertiary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                ForEach(check.fixes) { f in
                    if f.primary { Button(f.title) { conn.perform(f) }.buttonStyle(.borderedProminent) }
                    else { Button(f.title) { conn.perform(f) } }
                }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 7)
    }

    @ViewBuilder private var dot: some View {
        switch check.state {
        case .checking: ProgressView().controlSize(.mini).frame(width: 12)
        case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .warn: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
        case .missing: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        }
    }
}

/// Settings › Connections.
struct ConnectionsSettingsSection: View {
    @ObservedObject private var conn = Connections.shared
    var body: some View {
        Section {
            ConnectionsList(compact: true)
            HStack {
                Text(conn.checkedAt.map { "Checked \($0.formatted(date: .omitted, time: .shortened))" } ?? "").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(conn.running ? "Checking…" : "Check Again") { conn.refresh() }.disabled(conn.running)
            }
        } header: {
            Text("Connections")
        } footer: {
            Text("Sign-ins open in Terminal or your browser; DevDeck never sees your passwords. Run Check Again when you're done.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Helpers › Setup: the same checks as a page, with the first-time order spelled out.
struct SetupPageView: View {
    @ObservedObject private var conn = Connections.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(conn.running ? "Checking your setup…" : conn.problems == 0 ? "Everything is connected" : "\(conn.problems) thing\(conn.problems == 1 ? "" : "s") to connect")
                            .font(.system(size: 18, weight: .semibold))
                        Text("Work top to bottom: each row's button opens the sign-in (Terminal or browser) or the place in DevDeck that finishes it. Then press Check Again.")
                            .font(.dsSmall).foregroundStyle(Theme.ink2)
                    }
                    Spacer()
                    Button { conn.refresh() } label: { Label(conn.running ? "Checking…" : "Check Again", systemImage: "arrow.clockwise") }
                        .buttonStyle(.dsSecondary).disabled(conn.running)
                }
                DSCard { ConnectionsList().padding(.horizontal, Space.l) }
                Text("Need AWS access? Your role is granted in the AWS access portal by an admin; if the portal shows no account for you, ask your manager to request it. The full guide is SETUP.md in the DevDeck repo.")
                    .font(.dsSmall).foregroundStyle(Theme.ink3)
            }
            .padding(Space.xl)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.pane)
        .navigationTitle("Setup")
    }
}
