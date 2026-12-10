import AppKit
import SwiftUI

// Copy-ready group messages for two pipeline moments: a PR is up for review (ticket page), and a
// squad line goes to a release branch (squad page). Nothing is sent; the sheet only copies text.

/// Sheet with a live preview of `text` and a Copy button.
private struct CopyMessageFrame<Fields: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let text: String
    @ViewBuilder let fields: Fields
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 14, weight: .semibold))
            fields
            ScrollView {
                Text(text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            .frame(height: 220)
            .background(Theme.fill, in: .rect(cornerRadius: 6))
            HStack {
                if copied { Text("Copied").font(.system(size: 12)).foregroundStyle(Theme.green) }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Copy Message") { copy(text); copied = true }.keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(20).frame(width: 580)
    }
}

// MARK: - After the PR is created

/// "Ready for Review" message for a ticket's open PRs.
struct ReviewMessageSheet: View {
    let key: String
    let status: TicketStatus?
    @State private var module: String
    @State private var testing = "Done"
    @State private var qa = "No"
    @State private var env: String
    @State private var releasePlan: String

    init(key: String, status: TicketStatus?) {
        self.key = key
        self.status = status
        let repos = Set((status?.currentBranches ?? []).compactMap(\.repository))
        _module = State(initialValue: repos.contains { $0.contains("ss-eui") } ? "EUI" : "Builder")
        let deployed = (status?.deployments ?? []).first { $0.outcome == "succeeded" }
        _env = State(initialValue: deployed?.target_name ?? "")
        _releasePlan = State(initialValue: Self.releasePlan(DeskStore.shared.releaseNamed(PlateStore.shared.entry(key)?.release)))
    }

    /// "release/14dec2026, cut-off 14 Dec" for the plate's target release; "" when unscheduled.
    private static func releasePlan(_ release: DeskRelease?) -> String {
        guard let release else { return "" }
        let name: String = release.name ?? release.id
        guard let cutoff = release.cutoffDate else { return name }
        let day: String = cutoff.formatted(.dateTime.day().month(.abbreviated))
        return "\(name), cut-off \(day)"
    }

    private var prLinks: [String] {
        (status?.currentBranches ?? []).flatMap { ($0.pull_requests ?? []).filter { $0.state == "open" }.compactMap(\.url) }
    }

    private var text: String {
        let ticketURL = status?.ticket?.url ?? "[Jira link for \(key)]"
        var lines = [
            "Ticket: \(ticketURL) → Ready for Review ✅",
            "Link: \(prLinks.isEmpty ? "[PR URL]" : prLinks.joined(separator: "\n"))",
            "Module: \(module)",
            "Testing: \(testing)",
            "QA support required: \(qa)",
        ]
        if !env.isEmpty { lines.append("Env: \(env)") }
        lines.append("Release plan: \(releasePlan.isEmpty ? "[merge cut-off date]" : releasePlan)")
        lines += [
            "Pre-checks:",
            "",
            "* Ticket status updated",
            "* Impact areas and test case should be there in the ticket command as human written and readable format",
            "* Self-reviewed the diff and test case",
            "* No debug/console logs left",
            "* Ensure Flock commands are addressed before sharing the PR",
            "* Task ticket: add the tech doc in confluence,",
            "* Bug ticket: Add what is the issue, how it fixed and fix is in UI then add UI changes screenshot",
        ]
        return lines.joined(separator: "\n")
    }

    var body: some View {
        CopyMessageFrame(title: "Review message · \(key)", text: text) {
            HStack {
                TextField("Module", text: $module).frame(width: 150)
                Picker("Testing", selection: $testing) { Text("Done").tag("Done"); Text("Not").tag("Not") }.frame(width: 130)
                Picker("QA", selection: $qa) { Text("No").tag("No"); Text("Yes").tag("Yes") }.frame(width: 100)
            }
            TextField("Env (optional staging env)", text: $env)
            TextField("Release plan", text: $releasePlan)
        }
    }
}

// MARK: - After the squad line is merged

/// "Destination / Source / JIRA / PRs" message for a squad line going into a release branch.
struct ReleaseMessageSheet: View {
    let line: String
    let tickets: [String]
    /// Jira site root (e.g. https://<site>.atlassian.net), taken from a ticket URL hatch returned.
    let jiraRoot: String?
    @State private var destination: String
    @State private var prs = ""
    @State private var loadingPRs = false

    init(line: String, tickets: [String], jiraRoot: String?) {
        self.line = line
        self.tickets = tickets
        self.jiraRoot = jiraRoot
        _destination = State(initialValue: DeskStore.shared.upcomingReleases.first?.name ?? "release/")
    }

    private var text: String {
        let keys = tickets.joined(separator: ",")
        let jql = "key in (\(keys))".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return """
        Destination Branch: \(destination)
        Source Branch: \(line)

        JIRA: \(jiraRoot.map { "\($0)/issues/?jql=\(jql)" } ?? "[Jira filter link]") (\(tickets.joined(separator: ", ")))

        PRs from all repos:
        \(prs.isEmpty ? "[repo]: [PR URL]" : prs)
        """
    }

    var body: some View {
        CopyMessageFrame(title: "Release message · \(line)", text: text) {
            TextField("Destination branch", text: $destination)
            HStack {
                Text("PRs (one per line, repo: url)").font(.system(size: 12)).foregroundStyle(Theme.ink2)
                Spacer()
                Button(loadingPRs ? "Loading…" : "Find PRs into \(destination)") { loadPRs() }
                    .controlSize(.small).disabled(loadingPRs || destination.count < 9)
            }
            TextEditor(text: $prs).font(.system(size: 11, design: .monospaced)).frame(height: 70)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.sep2))
        }
    }

    /// Fills `prs` with every surveysparrow PR from this line into the destination, via `gh`.
    /// Set DEVDECK_GH_USER to read with a specific `gh` account (e.g. the work one).
    private func loadPRs() {
        loadingPRs = true
        let script = """
        if [ -n "$DEVDECK_GH_USER" ]; then export GH_TOKEN=$(gh auth token --user "$DEVDECK_GH_USER"); fi
        gh search prs --owner surveysparrow --head "$1" --base "$2" --json repository,url --limit 50 \
          --jq '.[] | "\\(.repository.name): \\(.url)"'
        """
        Task {
            let out = await shellOutput(script, args: [line, destination])
            prs = out.trimmingCharacters(in: .whitespacesAndNewlines)
            loadingPRs = false
        }
    }
}

/// Runs a zsh script with the login-shell environment and returns stdout ("" on failure).
private func shellOutput(_ script: String, args: [String], timeout: TimeInterval = 30) async -> String {
    await withCheckedContinuation { cont in
        var out = Data()
        let lock = NSLock()
        do {
            let handle = try ProcessSpawner.spawn(
                executable: "/bin/zsh", arguments: ["-c", script, "devdeck"] + args,
                environment: ShellEnvironment.shared.variables, workingDirectory: NSHomeDirectory(),
                onOutput: { data, isError in if !isError { lock.lock(); out.append(data); lock.unlock() } },
                onExit: { _ in lock.lock(); let o = out; lock.unlock(); cont.resume(returning: String(decoding: o, as: UTF8.self)) })
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { handle.terminateGroup(grace: 1) }
        } catch {
            cont.resume(returning: "")
        }
    }
}
