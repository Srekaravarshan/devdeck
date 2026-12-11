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
        if let l = DeskStore.shared.releaseTicket(key)?.squadLine, !l.isEmpty { return l }
        let s = hatch.ticket(key)?.status
        let bases = (s?.currentBranches ?? []).flatMap { $0.pull_requests ?? [] }.compactMap(\.base)
        return bases.first { $0.hasPrefix("sse-squad-") } ?? s?.squad_branches?.compactMap(\.branch).first
    }

    /// Merged onto the line (not just a PR open into it): the desk's `squadLine`, a merged ticket PR
    /// into the line, or the line's own ticket list from `hatch status <line>`.
    static func carried(_ key: String, on line: String, hatch: HatchStore) -> Bool {
        if DeskStore.shared.releaseTicket(key)?.squadLine == line { return true }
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
    /// Fills the Release PR and Announce steps (and a merged release PR) from the desk and the plate.
    @MainActor
    func withRelease(_ keys: [String], hatch: HatchStore) -> HatchPipeline {
        var p = self
        let ctx = ReleaseContext(keys: keys, hatch: hatch)
        let Q = Step.squad.rawValue, RP = Step.releasePR.rawValue, A = Step.announce.rawValue, L = Step.release.rawValue
        let squadDone = p.states[Q] == .done
        if ctx.hasReleasePR {
            p.states[RP] = .done
            let first = ctx.releasePRs.first
            p.details[RP] = ctx.releasePRs.count > 1 ? "\(ctx.releasePRs.count) PRs"
                : first.map { "#\($0.num ?? "?") \($0.state ?? "")" } ?? "Pasted link"
        } else {
            p.states[RP] = squadDone ? .current : .todo
            p.details[RP] = squadDone ? "Not opened" + (ctx.destination.map { " into \($0)" } ?? "") : ""
        }
        if let at = ctx.announcedAt {
            p.states[A] = .done
            p.details[A] = "Posted " + at.formatted(.dateTime.day().month(.abbreviated))
        } else {
            p.states[A] = ctx.hasReleasePR ? .current : .todo
            p.details[A] = ctx.hasReleasePR ? "Not posted" : ""
        }
        if ctx.releaseMerged {
            p.states[L] = .done
            p.details[L] = "Merged into \(ctx.destination ?? "release")"
        }
        let releaseNexts = ["Open the release PR", "Post to the release channel", "Deploy the squad line", "Release-merge"]
        if p.next == nil || releaseNexts.contains(p.next!) {
            if squadDone && !ctx.hasReleasePR { p.next = "Open the release PR" }
            else if ctx.hasReleasePR && ctx.announcedAt == nil { p.next = "Post to the release channel" }
            else if p.next.map(releaseNexts.prefix(2).contains) == true { p.next = nil }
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
