import AppKit
import SwiftUI

// After a ticket is squad-merged: open the squad line → release PR, then announce that PR in the
// release channel. The desk says which release a ticket is in, its squad line (`squadLine`) and the
// release PRs (`releasePrs`); the plate keeps only local workflow (a pasted release PR URL until the
// desk has one, and when you posted). DevDeck never posts to Slack: the Announce sheet composes the
// message for you to copy.

/// Settings key for the release channel link (a Slack channel URL). Empty by default: the repo is public.
let releaseChannelKey = "releaseChannelURL"

/// What the Release PR and Announce steps need for one ticket (or fix group).
@MainActor
struct ReleaseContext {
    var keys: [String]
    var release: DeskRelease?
    var line: String?
    /// Every ticket of this release on the same squad line: they all go into one release PR.
    var lineTickets: [DeskReleaseTicket]
    var releasePRs: [DeskPR]
    var pastedPR: String?
    var announcedAt: Date?

    var destination: String? { release?.name }
    var prURLs: [String] {
        var out = releasePRs.compactMap(\.url)
        if let p = pastedPR, !p.isEmpty, !out.contains(p) { out.append(p) }
        return out
    }
    var hasReleasePR: Bool { !prURLs.isEmpty }
    var releaseMerged: Bool { !releasePRs.isEmpty && releasePRs.allSatisfy { $0.state == "merged" } }

    init(keys: [String], hatch: HatchStore) {
        let desk = DeskStore.shared, plate = PlateStore.shared
        self.keys = keys
        release = keys.lazy.compactMap { desk.release(of: $0) }.first
        line = keys.lazy.compactMap { Self.line(of: $0, hatch: hatch) }.first
        let tickets = release?.tickets ?? []
        let line = line
        lineTickets = line == nil ? tickets.filter { keys.contains($0.key) }
            : tickets.filter { keys.contains($0.key) || Self.carried($0.key, on: line!, hatch: hatch) }
        var prs: [DeskPR] = []
        for t in lineTickets { for p in t.releasePrs ?? [] where !prs.contains(p) { prs.append(p) } }
        releasePRs = prs
        let all = lineTickets.map(\.key) + keys
        pastedPR = all.lazy.compactMap { plate.entry($0)?.releasePR }.first { !$0.isEmpty }
        announcedAt = all.compactMap { plate.entry($0)?.announcedAt }.max()
    }

    /// The squad line: the desk's `squadLine`, else the ticket PR's base or the line hatch lists.
    static func line(of key: String, hatch: HatchStore) -> String? {
        let t = DeskStore.shared.releaseTicket(key)
        if let l = t?.squadLine, !l.isEmpty { return l }
        if let b = t?.branch, b.hasPrefix("sse-squad-") { return b }
        let s = hatch.ticket(key)?.status
        let bases = (s?.currentBranches ?? []).flatMap { $0.pull_requests ?? [] }.compactMap(\.base)
        return bases.first { $0.hasPrefix("sse-squad-") } ?? s?.squad_branches?.compactMap(\.branch).first
    }

    /// Merged onto the line (not just a PR open into it): the desk's `squadLine`, a merged ticket PR
    /// into the line, or the line's own ticket list from `hatch status <line>`.
    static func carried(_ key: String, on line: String, hatch: HatchStore) -> Bool {
        let t = DeskStore.shared.releaseTicket(key)
        if t?.squadLine == line || t?.branch == line { return true }
        let prs = (hatch.ticket(key)?.status?.currentBranches ?? []).flatMap { $0.pull_requests ?? [] }
        if prs.contains(where: { $0.base == line && ($0.merged_at != nil || $0.state == "merged") }) { return true }
        return (hatch.squadStatus[line]?.repositories ?? []).contains { ($0.tickets ?? []).contains(key) }
    }

    /// The release channel post, in the user's own format (plain text for pasting into Slack).
    var message: String {
        var lines = ["Destination Branch: \(destination ?? "release/…")", "Source Branch: \(line ?? "sse-squad-…")"]
        func jira(_ t: DeskReleaseTicket) -> String {
            let url = t.url ?? jiraURL(t.key)?.absoluteString ?? t.key
            return "<\(url)|\(ticketTitle(t.key))>"
        }
        let tickets = lineTickets.isEmpty ? keys.compactMap { DeskStore.shared.releaseTicket($0) } : lineTickets
        if tickets.count == 1 { lines.append("JIRA: " + jira(tickets[0])) }
        else { lines.append("JIRA:"); lines += tickets.map { "• " + jira($0) } }
        let prs = prURLs
        if prs.count <= 1 { lines.append("PR: " + (prs.first.map { "<\($0)>" } ?? "<release PR url>")) }
        else { lines.append("PR:"); lines += prs.map { "• <\($0)>" } }
        return lines.joined(separator: "\n")
    }
}

extension HatchPipeline {
    /// Fills the steps Hatch can't see (Release PR, Announce, Release Flock, Release merge, Shipped) from
    /// the desk and the plate, marks Staging skipped once the line moves on without a deploy, and adds
    /// the desk's gate checks to Review.
    @MainActor
    func withRelease(_ keys: [String], hatch: HatchStore) -> HatchPipeline {
        var p = self
        let ctx = ReleaseContext(keys: keys, hatch: hatch)
        let desk = DeskStore.shared, plate = PlateStore.shared
        let R = Step.review.rawValue, Q = Step.squad.rawValue, ST = Step.staging.rawValue
        let RP = Step.releasePR.rawValue, A = Step.announce.rawValue, RF = Step.releaseFlock.rawValue
        let RM = Step.releaseMerge.rawValue, SH = Step.shipped.rawValue
        let tickets = keys.compactMap { desk.releaseTicket($0) }

        // Squad: the desk knows too (squadLine / status merged), e.g. before Hatch answers.
        if p.states[Q] != .done, let line = ctx.line, tickets.contains(where: { $0.squadLine == line || $0.status == "merged" }) {
            p.states[Q] = .done
            p.details[Q] = line
        }
        // A follow-up PR still open into the line: the ticket is only partly on it.
        var openIntoLine: [PullRequest] = []
        for k in keys {
            let branches: [TicketStatus.Branch] = hatch.ticket(k)?.status?.currentBranches ?? []
            for b in branches {
                for pr in b.pull_requests ?? [] where pr.state == "open" && pr.base != nil && pr.base == ctx.line { openIntoLine.append(pr) }
            }
        }
        let squadDone = p.states[Q] == .done
        if squadDone, let line = ctx.line {
            let sha = (hatch.squadStatus[line]?.repositories ?? []).flatMap { $0.merges ?? [] }
                .first { keys.contains($0.ticket ?? "") && $0.outcome == "merged" }?.sha
            p.details[Q] = line + (sha.map { " · " + $0.prefix(7) } ?? "")
            if p.states[R] != .done { p.states[R] = .done; p.details[R] = "Passed (squad-merged)" }
            if !openIntoLine.isEmpty {
                p.states[Q] = .current
                let nums: [String] = openIntoLine.compactMap { (pr: PullRequest) -> String? in pr.number.map { "#\($0)" } }
                p.details[Q] = nums.joined(separator: ", ") + " still open into " + line
            }
        } else if p.states[R] != .blocked {
            // Review: the gates squad-merge checks, as the desk records them (CI, approval, Hawk, docs, cases).
            let failing = tickets.flatMap { $0.checks ?? [] }.filter { $0.ok != true }.compactMap(\.label)
            if !failing.isEmpty, p.states[R] == .done || p.states[R] == .current {
                p.states[R] = .current
                p.details[R] = "Missing: " + Array(NSOrderedSet(array: failing)).compactMap { $0 as? String }.joined(separator: ", ")
            }
        }
        // Flock is clean but GitHub still wants a code-owner approval (the desk's `review`, set by desk sync).
        if !squadDone, p.states[R] == .done {
            // One PR fixing several tickets is listed on each of them; it's approved if any copy says so.
            let open = tickets.flatMap { $0.prs ?? [] }.filter { $0.state == "open" }
            let prID: (DeskPR) -> String = { "\($0.repo ?? "")#\($0.num ?? "")" }
            let approved = Set(open.filter { $0.review == "approved" }.map(prID))
            let waiting = Set(open.map(prID)).subtracting(approved)
            if !waiting.isEmpty {
                p.states[R] = .current
                p.details[R] = "Flock clean · needs approval: " + waiting.sorted().map { "#" + ($0.split(separator: "#").last.map(String.init) ?? $0) }.joined(separator: ", ")
                p.next = "Get code-owner approval"
            } else if tickets.contains(where: { !($0.prs ?? []).isEmpty }) {
                p.details[R] = "Flock clean · approved"
                p.next = "Squad-merge"
            }
        }
        if squadDone, [.todo, .current].contains(p.states[ST]) {
            p.states[ST] = .skipped
            p.details[ST] = "Not deployed (optional)"
        }
        // Not on the line yet: the line's release PR (opened for tickets already merged) isn't this one's.
        guard squadDone else {
            for i in RP...SH { p.states[i] = .todo; p.details[i] = "" }
            p.details[SH] = ctx.release?.releaseDate.map { "Ships " + $0.formatted(.dateTime.day().month(.abbreviated)) } ?? ""
            return p
        }

        if ctx.hasReleasePR {
            p.states[RP] = .done
            let first = ctx.releasePRs.first
            p.details[RP] = ctx.releasePRs.count > 1 ? "\(ctx.releasePRs.count) PRs → \(ctx.destination ?? "release")"
                : first.map { "#\($0.num ?? "?") \($0.state ?? ""): \(ctx.line ?? "squad line") → \(ctx.destination ?? "release")" } ?? "Pasted link"
        } else {
            p.states[RP] = squadDone ? .current : .todo
            p.details[RP] = squadDone ? "Not opened" + (ctx.destination.map { " into \($0)" } ?? "") : ""
        }

        let notesSayPosted = tickets.contains { t in
            let n = (t.notes ?? "").lowercased()
            return n.contains("announced") || n.contains("posted to #") || n.contains("posted in #")
        }
        if let at = ctx.announcedAt {
            p.states[A] = .done
            p.details[A] = "Posted " + at.formatted(.dateTime.day().month(.abbreviated))
        } else if notesSayPosted && ctx.hasReleasePR {
            p.states[A] = .done
            p.details[A] = "Posted (desk notes)"
        } else if ctx.releaseMerged {
            // The release managers merged it, so it was announced (DevDeck just has no record of the post).
            p.states[A] = .done
            p.details[A] = "Done (release PR merged)"
        } else {
            p.states[A] = ctx.hasReleasePR ? .current : .todo
            p.details[A] = ctx.hasReleasePR ? "Not posted" : ""
        }

        // The desk's verdict when a Claude session recorded one, else Flock's own review of the release PR.
        let flock = FlockStore.shared
        let live = ctx.releasePRs.compactMap(FlockStore.ref).compactMap { flock.verdict($0) }
        // Flock's own answer wins over a verdict a session wrote down earlier (it can be stale).
        let verdicts = (live.isEmpty ? ctx.releasePRs.compactMap(\.flock) : []) + live.map { v -> String in
            switch v.state {
            case .clean: "clean"
            case .open, .failed: "changes_requested"
            case .reviewing, .reverifying: "reviewing"
            case .needsReverify, .notReviewed: "not_reviewed"
            }
        }
        let startedAt = keys.compactMap { plate.entry($0)?.releaseFlockAt }.max()
        if !verdicts.isEmpty, verdicts.allSatisfy({ $0 == "approved" || $0 == "clean" }) {
            p.states[RF] = .done; p.details[RF] = "Approved"
        } else if ctx.releaseMerged {
            p.states[RF] = .done; p.details[RF] = verdicts.isEmpty ? "Done (release PR merged)" : "Merged with open findings"
        } else if verdicts.contains(where: { $0 == "changes_requested" }) {
            p.states[RF] = .blocked; p.details[RF] = "Changes requested"
        } else if verdicts.contains(where: { $0 == "reviewing" || $0 == "reverifying" }) {
            p.states[RF] = .running; p.details[RF] = "Reviewing"
        } else if let at = startedAt {
            p.states[RF] = .running; p.details[RF] = "Started " + at.formatted(date: .omitted, time: .shortened)
        } else {
            p.states[RF] = p.states[A] == .done ? .current : .todo
            p.details[RF] = p.states[A] == .done ? "Not started" : ""
        }

        if ctx.releaseMerged || p.states[RM] == .done {
            p.states[RM] = .done
            p.details[RM] = "Merged into \(ctx.destination ?? "release")"
        } else if p.states[RF] == .done {
            p.states[RM] = .current
            p.details[RM] = "Waiting for release managers"
        } else { p.states[RM] = .todo; p.details[RM] = "" }

        let shipDate = ctx.release?.releaseDate
        let shippedOnPlate = keys.contains { plate.entry($0)?.stage == .shipped }
        if p.states[RM] == .done, (shipDate.map { $0 <= Date() } ?? false) || shippedOnPlate {
            p.states[SH] = .done
            p.details[SH] = shipDate.map { "Released " + $0.formatted(.dateTime.day().month(.abbreviated)) } ?? "Shipped"
        } else {
            p.states[SH] = p.states[RM] == .done ? .current : .todo
            p.details[SH] = shipDate.map { "Ships " + $0.formatted(.dateTime.day().month(.abbreviated)) } ?? ""
        }

        // The next step, once the ticket is past the squad merge.
        if squadDone {
            p.next = switch true {
            case p.states[RP] == .current: "Open the release PR"
            case p.states[A] == .current: "Post to the release channel"
            case p.states[RF] == .current: "Start the release Flock review"
            default: nil   // waiting on Flock or the release managers
            }
        }
        return p
    }
}

// MARK: - Announce sheet

/// Shows the composed post with Copy, Open channel (when a link is set in Settings) and Mark posted.
struct AnnounceSheet: View {
    let keys: [String]
    @EnvironmentObject private var hatch: HatchStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(releaseChannelKey) private var channel = ""
    @State private var copied = false

    var body: some View {
        let ctx = ReleaseContext(keys: keys, hatch: hatch)
        VStack(alignment: .leading, spacing: 12) {
            Text("Post the release PR").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            Text("Paste this in the release channel. DevDeck doesn't post for you.").font(.dsSmall).foregroundStyle(Theme.ink2)
            if !ctx.hasReleasePR {
                ErrorBanner(message: "No release PR yet: open the squad line → release PR first.", level: .warning)
            }
            Text(ctx.message)
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.fill.opacity(0.6), in: .rect(cornerRadius: 6))
            if let at = ctx.announcedAt {
                Text("Marked posted \(at.formatted(date: .abbreviated, time: .shortened)).").font(.dsSmall).foregroundStyle(Tag.green.ink)
            }
            HStack {
                Button(copied ? "Copied" : "Copy") { copy(ctx.message); copied = true }.buttonStyle(.dsSecondary)
                if let u = URL(string: channel), !channel.isEmpty {
                    Button("Open channel") { NSWorkspace.shared.open(u) }.buttonStyle(.dsSecondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.dsSecondary).keyboardShortcut(.cancelAction)
                Button(ctx.announcedAt == nil ? "Mark posted" : "Unmark posted") {
                    let at: Date? = ctx.announcedAt == nil ? Date() : nil
                    let plate = PlateStore.shared
                    for k in keys {
                        if plate.entry(k) == nil { plate.add([k]) }
                        plate.update(k) { $0.announcedAt = at }
                    }
                    dismiss()
                }
                .buttonStyle(.dsPrimary).disabled(!ctx.hasReleasePR && ctx.announcedAt == nil)
            }
        }
        .padding(Space.xl).frame(width: 600).background(Theme.page)
    }
}

// MARK: - Release PR sheet

/// Opens the squad line → release PR with `hatch pr <line> --remote --destination release/<date>`:
/// dry run first, then only the repos where the line has commits. Or paste an existing PR's link.
struct ReleasePRSheet: View {
    let keys: [String]
    @EnvironmentObject private var hatch: HatchStore
    @State private var dryRun: String?
    @State private var error: HatchError?
    @State private var loading = false
    @State private var ranAt: Date?
    @State private var okFor: [String]?
    @State private var picked: Set<String> = []
    @State private var pasted = ""

    var body: some View {
        let ctx = ReleaseContext(keys: keys, hatch: hatch)
        let line = ctx.line ?? "", dest = ctx.destination ?? ""
        let base = ["pr", line, "--remote", "--destination", dest]
        let args = base + picked.sorted().flatMap { ["--repo", $0] } + ["--yes"]
        let repos = candidateRepos(line)
        SheetFrame(title: "Open the release PR?",
                   subtitle: "Opens a PR from the squad line into the release branch in each picked repository. Reuse an existing PR instead of opening a second one.",
                   confirmTitle: "Open Release PR",
                   canConfirm: !line.isEmpty && !dest.isEmpty && !picked.isEmpty && okFor == base && !ctx.hasReleasePR) {
            hatch.startJob(title: "Release PR \(line)", args: args) { _ in Task { await hatch.loadSquad(line, force: true) } }
        } content: {
            KV(key: "From", value: line.isEmpty ? "No squad line found" : line, mono: true)
            KV(key: "Into", value: dest.isEmpty ? "Not in a desk release" : dest, mono: true)
            if ctx.hasReleasePR {
                Text("This line already has a release PR: " + ctx.prURLs.joined(separator: ", ")).font(.system(size: 12)).foregroundStyle(Tag.orange.ink)
            }
            Text("Repositories with commits on the line").font(.system(size: 12, weight: .medium))
            if repos.isEmpty {
                Text(hatch.squadStatus[line] == nil ? "Loading the line…" : "No repository has commits on this line.").font(.system(size: 12)).foregroundStyle(Theme.ink2)
            }
            ForEach(repos, id: \.self) { r in
                Toggle(repoShort(r), isOn: Binding(get: { picked.contains(r) }, set: { if $0 { picked.insert(r) } else { picked.remove(r) } }))
            }
            DryRunButton(loading: loading, ranAt: ranAt) { runDry(base) }.disabled(line.isEmpty || dest.isEmpty)
            if let error { Text(error.sentence).font(.system(size: 12)).foregroundStyle(Tag.red.ink) }
            if let dryRun {
                ScrollView { Text(dryRun).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 120).padding(6).background(Theme.fill.opacity(0.6), in: .rect(cornerRadius: 4))
            }
            CommandPreview(args: args)
            HStack {
                TextField("Or paste an existing release PR link", text: $pasted).textFieldStyle(.roundedBorder)
                Button("Save link") {
                    let plate = PlateStore.shared
                    for k in keys {
                        if plate.entry(k) == nil { plate.add([k]) }
                        plate.update(k) { $0.releasePR = pasted.trimmingCharacters(in: .whitespaces) }
                    }
                }
                .disabled(URL(string: pasted.trimmingCharacters(in: .whitespaces))?.host == nil)
            }
        }
        .task(id: line) {
            guard !line.isEmpty else { return }
            await hatch.loadSquad(line)
            picked = Set(candidateRepos(line))
        }
    }

    /// Only repos where the line has commits: tickets merged there, or a sha that moved since creation.
    private func candidateRepos(_ line: String) -> [String] {
        (hatch.squadStatus[line]?.repositories ?? []).filter { r in
            !(r.tickets ?? []).isEmpty || (r.created_sha != nil && r.current_sha != nil && r.created_sha != r.current_sha)
        }
        .compactMap(\.repository)
    }

    private func runDry(_ base: [String]) {
        loading = true
        Task {
            let out = await hatch.run(base + ["--dry-run"])
            if let obj = try? JSONSerialization.jsonObject(with: out.json),
               let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
                dryRun = String(decoding: pretty, as: UTF8.self)
            } else { dryRun = out.json.isEmpty ? nil : String(decoding: out.json, as: UTF8.self) }
            error = out.error
            okFor = out.code == 0 && out.error == nil ? base : nil
            ranAt = Date(); loading = false
        }
    }
}
