import Foundation

// Decoded `hatch … --json` payloads. Everything optional: most payloads are the orchestrator's
// response passed through, and fields/states are server-defined.

struct HatchError: Decodable, Error {
    var code: String?
    var message: String?
    var details: Details? = nil

    /// Only the parts the UI uses; anything else in `details` is ignored.
    struct Details: Decodable {
        var checks: [MergeResult.TicketChecks]?
        init(from decoder: Decoder) throws {
            struct D: Decodable { var checks: [MergeResult.TicketChecks]? }
            checks = (try? D(from: decoder))?.checks
        }
    }

    init(code: String?, message: String?) { self.code = code; self.message = message }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try? c.decode(String.self, forKey: .code)
        message = try? c.decode(String.self, forKey: .message)
        details = try? c.decode(Details.self, forKey: .details)
    }
    private enum CodingKeys: String, CodingKey { case code, message, details }

    /// One plain sentence for known codes, else hatch's own message.
    var sentence: String {
        switch code {
        case "jira_auth_required": "Jira sign-in needed."
        case "aio_auth_required": "AIO Tests sign-in needed."
        case "jenkins_developer_credential_rejected": "Jenkins rejected your credential."
        case "hatch_update_required": "Hatch needs an update before it runs."
        case "squad_merge_checks_failed": "Some tickets didn't pass the squad-merge checks."
        case "deployment_squad_branch_required": "Staging only takes squad lines."
        case "argocd_environment_unhealthy": "That staging environment is unhealthy in ArgoCD."
        case "argocd_cli_missing": "The argocd CLI isn't installed (brew install argocd)."
        default: message ?? code ?? "hatch failed"
        }
    }

    /// Terminal command that fixes it, if one does.
    var fixCommand: String? {
        switch code {
        case "jira_auth_required": "hatch jira login"
        case "aio_auth_required": "hatch aio login"
        case "jenkins_developer_credential_rejected": "hatch jenkins login"
        case "hatch_update_required": "npm install --global --prefer-online @surveysparrow/hatch@latest"
        case "argocd_auth_required": "hatch argocd login"
        default: nil
        }
    }
}

struct HatchErrorEnvelope: Decodable { var error: HatchError? }

// MARK: status <KEY>

struct TicketStatus: Decodable {
    struct Ticket: Decodable { var key: String?; var summary: String?; var status: String?; var squads: [String]?; var url: String?; var assignee: String? }
    struct Branch: Decodable, Identifiable {
        var repository: String?
        var branch: String?
        var base_ref: String?
        var remote_exists: Bool?
        var remote_sha: String?
        var state: String?
        var pull_requests: [PullRequest]?
        var docs: Docs?
        var id: String { (repository ?? "") + "/" + (branch ?? "") }
    }
    struct Docs: Decodable { var status: String?; var detail: String? }
    struct SquadBranch: Decodable { var repository: String?; var branch: String? }
    var ticket: Ticket?
    var branches: [Branch]?
    var squad_branches: [SquadBranch]?
    var deployments: [Deployment]?
    var evaluated_at: String?
}

extension TicketStatus {
    /// Branches still in play. Drops superseded ones: deleted on the remote, every PR closed unmerged,
    /// or (once the ticket has a PR into a squad line) only unmerged draft/closed PRs into master.
    var currentBranches: [Branch] {
        let all = branches ?? []
        let unmerged: (PullRequest) -> Bool = { $0.merged_at == nil && $0.state != "merged" }
        let onSquadLine = all.contains { ($0.pull_requests ?? []).contains { $0.base?.hasPrefix("sse-squad-") == true && $0.state != "closed" } }
        return all.filter { b in
            let prs = b.pull_requests ?? []
            if b.remote_exists == false && prs.allSatisfy(unmerged) { return false }
            if !prs.isEmpty && prs.allSatisfy({ $0.state == "closed" && unmerged($0) }) { return false }
            if onSquadLine && !prs.isEmpty
                && prs.allSatisfy({ $0.base == "master" && ($0.draft == true || $0.state == "closed") && unmerged($0) }) { return false }
            return true
        }
    }
}

struct PullRequest: Decodable, Identifiable {
    var number: Int?
    var title: String?
    var url: String?
    var state: String?
    var draft: Bool?
    var base: String?
    var merged_at: String?
    var orchestrator_created: Bool?
    var head_sha: String?
    var flock: Flock?
    var id: Int { number ?? 0 }

    struct Flock: Decodable {
        var state: String?
        var blocking_findings: Int?
        var url: String?
        var status: String?
        var verification_state: String?
        var reviewed_sha: String?
        var completed_at: String?
        var open_findings: Counts?
        var raised_findings: Counts?
        struct Counts: Decodable { var high: Int?; var medium: Int?; var low: Int? }
    }

    /// Flock reviewed an older commit than the PR's head: fixes pushed since need a re-verify. Not when
    /// Flock says its verification is current (a re-verify covered the new commits).
    var flockBehindHead: Bool {
        guard flock?.verification_state != "current", let r = flock?.reviewed_sha, let h = head_sha, !r.isEmpty, !h.isEmpty else { return false }
        return r != h
    }
}

struct Deployment: Decodable, Identifiable {
    var deployment_id: String?
    var target_name: String?
    var branch: String?
    var head_sha: String?
    var outcome: String?
    var build_url: String?
    var status_message: String?
    var failure_stage: String?
    var target_urls: [String: String]?
    var id: String { deployment_id ?? UUID().uuidString }
}

// MARK: status <squad line>

struct SquadStatus: Decodable {
    struct Line: Decodable { var squad: String?; var name: String?; var branch: String?; var tickets: [String]? }
    struct Repo: Decodable, Identifiable {
        var repository: String?
        var base_ref: String?
        var current_sha: String?
        var created_sha: String?
        var remote_sha: String?
        var drifted: Bool?
        var deployment_supported: Bool?
        var tickets: [String]?
        var merges: [Merge]?
        var id: String { repository ?? "" }
    }
    struct Merge: Decodable { var ticket: String?; var sha: String?; var merged_at: String?; var created_at: String?; var requested_by: String?; var outcome: String? }
    var squad_branch: Line?
    var repositories: [Repo]?
}

/// squad-merge / sync / release-merge results share this loose shape.
struct MergeResult: Decodable {
    struct Check: Decodable { var status: String?; var detail: String? }
    struct TicketChecks: Decodable { var ticket: String?; var passed: Bool?; var checks: [String: Check]? }
    struct Repo: Decodable, Identifiable {
        var repository: String?
        var outcome: String?
        var behind_by: Int?
        var conflict_files: [String]?
        var detail: String?
        var reason: String?
        var id: String { repository ?? UUID().uuidString }
    }
    struct TicketLine: Decodable { var ticket: String?; var status: String?; var detail: String? }
    var status: String?
    var dry_run: Bool?
    var plan_id: String?
    var checks: [TicketChecks]?
    var repositories: [Repo]?
    var tickets: [TicketLine]?
}

/// release-merge's `checks` is an object, not the per-ticket array of squad-merge.
struct ReleaseResult: Decodable {
    var status: String?
    var plan_id: String?
    var tickets: [MergeResult.TicketLine]?
    var repositories: [MergeResult.Repo]?
}

// MARK: deploy --targets / instance-on

struct TargetList: Decodable {
    struct Target: Decodable, Identifiable, Hashable {
        var id: String
        var name: String?
        var group: String?
        var urls: [String: String]?
        var title: String { name ?? id }
    }
    var targets: [Target]?
}

// MARK: clean --dry-run

struct CleanReport: Decodable {
    struct Workspace: Decodable, Identifiable {
        struct Repo: Decodable { var path: String?; var changes: Int?; var unpushed_commits: Int?; var stashes: Int? }
        var path: String
        var name: String?
        var kind: String?
        var ticket: String?
        var branch: String?
        var idle_days: Int?
        var safe: Bool?
        var blockers: [String]?
        var repositories: [Repo]?
        var action: String?
        var reason: String?
        var id: String { path }
        var repoNames: [String] { (repositories ?? []).compactMap { $0.path.map { ($0 as NSString).lastPathComponent } } }
    }
    var work_root: String?
    var stale_days: Int?
    var workspaces: [Workspace]?
}

// MARK: workspace manifest

struct WorkspaceManifest: Decodable {
    struct Repo: Decodable { var repository: String?; var branch: String?; var path: String? }
    var kind: String?
    var ticket: StringOrKey?
    var branch: String?
    var root: String?
    var repositories: [Repo]?

    /// `ticket` is a key string or a {key,…} object depending on the hatch version.
    struct StringOrKey: Decodable {
        var key: String?
        init(from decoder: Decoder) throws {
            if let s = try? decoder.singleValueContainer().decode(String.self) { key = s; return }
            struct K: Decodable { var key: String? }
            key = try? K(from: decoder).key
        }
    }
}

enum HatchKey {
    private static let pattern = try! NSRegularExpression(pattern: #"\b([A-Z][A-Z0-9]+-\d+)"#)
    /// "SSE-67909-dropdown-options-dnd" → "SSE-67909".
    static func find(_ text: String) -> String? {
        guard let m = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }
}

// MARK: pr --dry-run

struct PRPlan: Decodable {
    struct Target: Decodable, Identifiable {
        struct Merge: Decodable { var status: String? }
        var repository: String?
        var head: String?
        var base_ref: String?
        var merge: Merge?
        var id: String { (repository ?? "") + (head ?? "") }
    }
    struct Conflict: Decodable { var repository: String?; var hint: String? }
    var status: String?
    var targets: [Target]?
    var conflicts: [Conflict]?
}

// MARK: flock review / pr comments / hawk check

struct FlockReview: Decodable {
    struct PR: Decodable { var repository: String?; var number: Int?; var findings: [Finding]? }
    struct Finding: Decodable, Identifiable {
        var key: String?
        var severity: String?
        var title: String?
        var file: String?
        var line: Int?
        var description: String?
        var suggested_fix: String?
        var id: String { key ?? (file ?? "") + "\(line ?? 0)" + (title ?? "") }
    }
    var pull_requests: [PR]?
}

struct PRComments: Decodable {
    struct Thread: Decodable, Identifiable {
        struct Comment: Decodable { var author: String?; var body: String? }
        var id: String
        var path: String?
        var line: Int?
        var resolved: Bool?
        var outdated: Bool?
        var comments: [Comment]?
    }
    struct PR: Decodable { var url: String? }
    var pull_request: PR?
    var threads: [Thread]?
}

struct HawkCheck: Decodable {
    struct Check: Decodable { var pull_number: Int?; var status: String?; var detail: String? }
    var passed: Bool?
    var enforced: Bool?
    var checks: [Check]?
}
