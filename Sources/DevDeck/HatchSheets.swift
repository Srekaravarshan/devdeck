import SwiftUI

// Confirmation sheets for everything that touches shared state. Each shows the exact plan
// (a dry run where hatch has one) before its confirm button runs the real command as a job.

struct SheetFrame<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var subtitle: String? = nil
    var destructive = false
    let confirmTitle: String
    let canConfirm: Bool
    let confirm: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Space.m) {
                Image(systemName: destructive ? "exclamationmark.triangle" : "arrow.triangle.branch")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(destructive ? Tag.red.ink : Theme.accentInk)
                    .frame(width: 32, height: 32)
                    .background(destructive ? Tag.red.fill : Theme.accentBg, in: .rect(cornerRadius: Radius.card))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    if let subtitle {
                        Text(subtitle).font(.dsSmall).foregroundStyle(destructive ? Tag.red.ink : Theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, Space.xl).padding(.top, 18).padding(.bottom, 14)
            VStack(alignment: .leading, spacing: 12) { content }
                .padding(.horizontal, Space.xl).padding(.bottom, Space.l)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.dsSecondary).keyboardShortcut(.cancelAction)
                Button(confirmTitle) { confirm(); dismiss() }
                    .buttonStyle(DSButtonStyle(kind: destructive ? .destructive : .primary))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canConfirm)
                    .help("⌘⏎")
            }
            .padding(.horizontal, Space.xl).padding(.vertical, Space.m)
            .background(Theme.side)
            .overlay(alignment: .top) { Rectangle().fill(Theme.sep).frame(height: 1) }
        }
        .frame(width: 560)
        .background(Theme.page)
    }
}

/// Label: value rows in a sheet.
struct KV: View {
    let key: String
    let value: String
    var mono = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(key).font(.system(size: 12)).foregroundStyle(Theme.ink2).frame(width: 90, alignment: .leading)
            Text(value).font(.system(size: 12, design: mono ? .monospaced : .default)).textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}

struct CommandPreview: View {
    let args: [String]
    var body: some View {
        Text("hatch " + args.map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: " "))
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink2)
            .textSelection(.enabled)
            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.fill.opacity(0.6), in: .rect(cornerRadius: 4))
    }
}

struct DryRunButton: View {
    let loading: Bool
    let ranAt: Date?
    let action: () -> Void
    var body: some View {
        HStack {
            Button(loading ? "Running dry run…" : (ranAt == nil ? "Run Dry Run" : "Re-run Dry Run"), action: action)
                .disabled(loading)
            if loading { ProgressView().controlSize(.small) }
            if let ranAt { Text("Dry run \(ranAt.clock)").font(.system(size: 11)).foregroundStyle(Theme.ink2) }
        }
    }
}

// MARK: Start ticket

struct StartTicketSheet: View {
    @EnvironmentObject private var hatch: HatchStore
    @State private var key = ""
    @State private var repos: [String] = []
    @State private var picked: Set<String> = []
    @State private var loadError: HatchError?

    var body: some View {
        let args = ["start", key.uppercased()] + picked.sorted().flatMap { ["-r", $0] } + ["--use-workspace", "--yes"]
        SheetFrame(title: "Start a ticket", subtitle: "Creates the work branch on GitHub in each repository and a workspace in ~/work. Your existing checkouts aren't touched.",
                   confirmTitle: "Start", canConfirm: HatchKey.find(key.uppercased()) != nil && !picked.isEmpty) {
            let k = key.uppercased()
            hatch.startJob(title: "Start \(k)", args: args) { _ in hatch.addTicket(k) }
        } content: {
            TextField("Jira key, e.g. SSE-12345", text: $key).textFieldStyle(.roundedBorder)
            Text("Repositories").font(.system(size: 12, weight: .medium))
            if let loadError { Text(loadError.sentence).font(.system(size: 12)).foregroundStyle(Tag.red.ink) }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(repos, id: \.self) { r in
                        Toggle(repoShort(r), isOn: Binding(get: { picked.contains(r) },
                                                           set: { if $0 { picked.insert(r) } else { picked.remove(r) } }))
                    }
                    if repos.isEmpty && loadError == nil { ProgressView().controlSize(.small) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 180)
            CommandPreview(args: args)
        }
        .task {
            struct Repos: Decodable { struct R: Decodable { var repository: String }; var repositories: [R]? }
            let (r, e) = await hatch.decode(Repos.self, ["repos"])
            repos = (r?.repositories ?? []).map(\.repository)
            loadError = e
        }
    }
}

// MARK: PR

struct PRSheet: View {
    @EnvironmentObject private var hatch: HatchStore
    let key: String
    let sources: [String]
    @State private var cwd: String = ""
    @State private var draft = false
    @State private var plan: PRPlan?
    @State private var error: HatchError?
    @State private var loading = false
    @State private var ranAt: Date?
    @State private var okFor: String?   // cwd the last clean dry run was for

    var body: some View {
        let args = ["pr", key, "--push", "--yes"] + (draft ? ["--draft"] : [])
        let conflicts = plan?.conflicts ?? []
        SheetFrame(title: "Push & open PR for \(key)?",
                   subtitle: "Pushes the branch and opens (or updates) a Jira-linked PR in each repository with commits.",
                   confirmTitle: "Push & Open PR", canConfirm: okFor == cwd && conflicts.isEmpty) {
            hatch.startJob(title: "PR \(key)", args: args, cwd: cwd) { _ in Task { await hatch.refreshTicket(key) } }
        } content: {
            if sources.isEmpty {
                Text("No local workspace or checkout for \(key) on this Mac, so there's nothing to push from here.")
                    .font(.system(size: 12)).foregroundStyle(Tag.orange.ink)
            } else {
                Picker("From", selection: $cwd) {
                    ForEach(sources, id: \.self) { Text(($0 as NSString).abbreviatingWithTildeInPath).tag($0) }
                }
                Toggle("Draft", isOn: $draft)
                DryRunButton(loading: loading, ranAt: ranAt) { dryRun() }
                if let error { Text(error.sentence).font(.system(size: 12)).foregroundStyle(Tag.red.ink) }
                ForEach(plan?.targets ?? []) { t in
                    KV(key: repoShort(t.repository), value: "\(t.head ?? "") → \(t.base_ref ?? "") · merge \(t.merge?.status ?? "?")")
                }
                ForEach(Array(conflicts.enumerated()), id: \.offset) { _, c in
                    Text("Conflicts in \(repoShort(c.repository)). \(c.hint ?? "")").font(.system(size: 12)).foregroundStyle(Tag.red.ink)
                }
                CommandPreview(args: args)
            }
        }
        .onAppear { cwd = sources.first ?? "" }
    }

    private func dryRun() {
        loading = true
        Task {
            let dir = cwd
            let out = await hatch.run(["pr", key, "--dry-run"], cwd: dir)
            plan = try? JSONDecoder().decode(PRPlan.self, from: out.json)
            error = out.error
            okFor = out.code == 0 && out.error == nil && plan?.status == "planned" ? dir : nil
            ranAt = Date(); loading = false
        }
    }
}

// MARK: Squad merge

struct SquadMergeSheet: View {
    @EnvironmentObject private var hatch: HatchStore
    @State var line: String?
    let preset: [String]
    @State private var picked: Set<String> = []
    @State private var extra = ""
    @State private var lineText = ""
    @State private var result: MergeResult?
    @State private var error: HatchError?
    @State private var loading = false
    @State private var ranAt: Date?
    @State private var okFor: String?   // "<into>|<keys>" of the last passing dry run

    init(line: String?, preset: [String]) {
        _line = State(initialValue: line)
        self.preset = preset
    }

    private var into: String { line ?? lineText }
    private var keys: [String] {
        (Array(picked) + extra.split(whereSeparator: { $0 == "," || $0 == " " }).compactMap { HatchKey.find(String($0).uppercased()) })
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.sorted()
    }

    var body: some View {
        let args = ["squad-merge"] + keys + ["--into", into]
        let runKey = into + "|" + keys.joined(separator: ",")
        SheetFrame(title: "Merge into the squad line?",
                   subtitle: ranAt.map { "Dry run at \($0.clock) against \(into)" } ?? "Run a dry run first: every ticket must pass PR, CI, approval, Hawk, Flock and docs.",
                   confirmTitle: "Merge \(keys.count) Ticket\(keys.count == 1 ? "" : "s")",
                   canConfirm: okFor == runKey && !keys.isEmpty && !into.isEmpty) {
            let l = into, ks = keys
            hatch.startJob(title: "Squad-merge → \(l.split(separator: "/").last ?? "")", args: args) { _ in
                Task {
                    await hatch.loadSquad(l, force: true)
                    for k in ks { await hatch.refreshTicket(k) }
                }
            }
        } content: {
            if line == nil {
                Picker("Into", selection: $lineText) {
                    Text("Choose…").tag("")
                    ForEach(hatch.squadLines, id: \.self) { Text($0).tag($0) }
                }
            } else {
                KV(key: "Into", value: into, mono: true)
            }
            Text("Tickets").font(.system(size: 12, weight: .medium))
            VStack(alignment: .leading, spacing: 3) {
                ForEach(hatch.tickets) { t in
                    Toggle(ticketTitle(t.key) == t.key ? t.key : "\(ticketTitle(t.key))  ·  \(t.key)", isOn: Binding(
                        get: { picked.contains(t.key) }, set: { if $0 { picked.insert(t.key) } else { picked.remove(t.key) } }))
                        .lineLimit(1)
                }
                TextField("Other keys, comma separated", text: $extra).textFieldStyle(.roundedBorder)
            }
            DryRunButton(loading: loading, ranAt: ranAt) { dryRun() }.disabled(keys.isEmpty || into.isEmpty)
            if let error { Text(error.sentence).font(.system(size: 12)).foregroundStyle(Tag.red.ink) }
            if let r = result { CheckMatrix(result: r) }
            else if let checks = error?.details?.checks { CheckMatrix(result: MergeResult(checks: checks)) }
            CommandPreview(args: args)
        }
        .onAppear { picked = Set(preset) }
    }

    private func dryRun() {
        loading = true
        let k = keys, target = into
        Task {
            let out = await hatch.run(["squad-merge"] + k + ["--into", target, "--dry-run"], timeout: 180)
            result = try? JSONDecoder().decode(MergeResult.self, from: out.json)
            error = out.error
            let passed = out.code == 0 && out.error == nil && result?.dry_run != false
                && (result?.checks ?? []).allSatisfy { $0.passed != false }
            okFor = passed ? target + "|" + k.joined(separator: ",") : nil
            ranAt = Date(); loading = false
        }
    }
}

/// Tickets × checks, columns from whatever check names hatch returned.
struct CheckMatrix: View {
    let result: MergeResult

    var body: some View {
        let rows = result.checks ?? []
        let names = Array(Set(rows.flatMap { ($0.checks ?? [:]).keys })).sorted()
        VStack(alignment: .leading, spacing: 6) {
            if !rows.isEmpty {
                HatchTable {
                    HStack(spacing: 8) {
                        Text("Ticket").frame(width: 90, alignment: .leading)
                        ForEach(names, id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ")).frame(width: 60) }
                        Spacer()
                    }
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.ink2).padding(.horizontal, 10).frame(height: 24)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        Divider()
                        HStack(spacing: 8) {
                            Text(row.ticket ?? "").font(.system(size: 12, weight: .medium)).frame(width: 90, alignment: .leading)
                            ForEach(names, id: \.self) { n in
                                let c = row.checks?[n]
                                StatusGlyph(kind: checkKind(c?.status), size: 7).frame(width: 60)
                                    .help("\(n): \(c?.status ?? "—")\(c?.detail.map { " · \($0)" } ?? "")")
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 10).frame(height: 28)
                    }
                }
                let failing = rows.flatMap { r in (r.checks ?? [:]).filter { checkKind($0.value.status) != .running }
                    .map { "\(r.ticket ?? "") · \($0.key): \($0.value.detail ?? $0.value.status ?? "")" } }
                ForEach(failing.sorted(), id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(Tag.orange.ink) }
            }
            ForEach(result.repositories ?? []) { r in
                KV(key: repoShort(r.repository), value: [r.outcome, r.detail].compactMap { $0 }.joined(separator: " · "))
            }
        }
    }

    private func checkKind(_ s: String?) -> ProbeResult.Kind {
        switch s?.lowercased() {
        case "passed", "pass", "ok", "success", "skipped", "not_required": .running
        case "failed", "fail", "error": .error
        case nil: .unknown
        default: .partial
        }
    }
}

// MARK: Sync

struct SyncSheet: View {
    @EnvironmentObject private var hatch: HatchStore
    let line: String
    @State private var result: MergeResult?
    @State private var error: HatchError?
    @State private var loading = false
    @State private var ranAt: Date?
    @State private var ok = false

    var body: some View {
        let repos = result?.repositories ?? []
        let conflicts = repos.filter { $0.outcome?.contains("conflict") == true }
        SheetFrame(title: "Sync master into \(line)?",
                   subtitle: "Merges master into the line on GitHub. Conflicts leave the line unchanged.",
                   confirmTitle: "Sync", canConfirm: ok && conflicts.isEmpty) {
            hatch.startJob(title: "Sync \(line.split(separator: "/").last ?? "")", args: ["sync", line]) { _ in
                Task { await hatch.loadSquad(line, force: true) }
            }
        } content: {
            DryRunButton(loading: loading, ranAt: ranAt) { dryRun() }
            if let error { Text(error.sentence).font(.system(size: 12)).foregroundStyle(Tag.red.ink) }
            ForEach(repos) { r in
                KV(key: repoShort(r.repository),
                   value: [r.outcome, r.behind_by.map { "↓\($0)" }, r.conflict_files.map { $0.joined(separator: ", ") }, r.reason]
                    .compactMap { $0 }.joined(separator: " · "))
            }
            if !conflicts.isEmpty {
                Text("Resolve the conflicts on the work branches first; syncing now would stop at them.")
                    .font(.system(size: 12)).foregroundStyle(Tag.orange.ink)
            }
            CommandPreview(args: ["sync", line])
        }
        .task { dryRun() }
    }

    private func dryRun() {
        loading = true
        Task {
            let out = await hatch.run(["sync", line, "--dry-run"], timeout: 180)
            result = try? JSONDecoder().decode(MergeResult.self, from: out.json)
            error = out.error
            ok = out.code == 0 && out.error == nil && result?.dry_run != false
            ranAt = Date(); loading = false
        }
    }
}

// MARK: Deploy

struct DeploySheet: View {
    @EnvironmentObject private var hatch: HatchStore
    @State private var line: String
    @State private var target: String
    @State private var skipAssets = false
    @State private var notes = ""
    @State private var repo = ""

    init(line: String?, target: String?) {
        _line = State(initialValue: line ?? "")
        _target = State(initialValue: target ?? "")
    }

    var body: some View {
        let t = hatch.targets.first { $0.id == target }
        let repos = (hatch.squadStatus[line]?.repositories ?? []).filter { $0.deployment_supported != false }
        let args = ["deploy", line] + (repo.isEmpty ? [] : ["-r", repo]) + ["--target", target, "--wait", "--yes"]
            + (skipAssets ? ["--skip-assets"] : []) + (notes.isEmpty ? [] : ["--description", notes])
        SheetFrame(title: target.isEmpty ? "Deploy to staging" : "Deploy to \(t?.title ?? target)?",
                   subtitle: "Replaces what's on the target for everyone using it.",
                   confirmTitle: "Deploy", canConfirm: line.hasPrefix("sse-squad-") && !target.isEmpty && (repos.count <= 1 || !repo.isEmpty)) {
            let l = line
            hatch.startJob(title: "Deploy → \(t?.title ?? target)", args: args) { _ in
                Task { await hatch.refreshSquad(l) }
            }
        } content: {
            Picker("Line", selection: $line) {
                Text("Choose…").tag("")
                ForEach(hatch.squadLines, id: \.self) { Text($0).tag($0) }
            }
            Picker("Target", selection: $target) {
                Text("Choose…").tag("")
                ForEach(hatch.targets.sorted { ($0.group ?? "", $0.title) < ($1.group ?? "", $1.title) }) { tg in
                    Text("\(tg.title)").tag(tg.id)
                }
            }
            if repos.count > 1 {
                Picker("Repository", selection: $repo) {
                    Text("Choose…").tag("")
                    ForEach(repos) { Text(repoShort($0.repository)).tag($0.repository ?? "") }
                }
            }
            if let app = t?.urls?["app"] { KV(key: "App", value: app) }
            if let r = repos.first(where: { $0.repository == repo }) ?? (repos.count == 1 ? repos.first : nil) {
                KV(key: "Commit", value: "\(repoShort(r.repository)) @ \(shortSHA(r.remote_sha))", mono: true)
            }
            KV(key: "Job", value: "Jenkins deploy, runs in the background; you'll get a notification")
            Toggle("Skip app-v1 asset compilation", isOn: $skipAssets)
            TextField("Description (optional)", text: $notes).textFieldStyle(.roundedBorder)
            CommandPreview(args: args)
        }
        .task(id: line) {
            if !line.isEmpty, hatch.squadStatus[line] == nil { await hatch.refreshSquad(line) }
            let rs = (hatch.squadStatus[line]?.repositories ?? []).filter { $0.deployment_supported != false }
            repo = rs.count == 1 ? (rs[0].repository ?? "") : ""
        }
    }
}

// MARK: Instance on

struct InstanceOnSheet: View {
    @EnvironmentObject private var hatch: HatchStore
    let target: TargetList.Target
    @State private var hour = 19
    @State private var nextDay = false
    @State private var services: Set<String> = []

    static let knownServices = ["haproxy", "application", "generic-worker", "eui-backend-application",
                                "analyze-backend-application", "integrations-backend-application",
                                "ticket-backend-application", "reputation-backend-application", "mailpit", "sparrowconnect"]

    var body: some View {
        let time = String(format: "%02d:00", hour)
        let args = ["instance-on", target.id, "--turn-off-time", time] + (nextDay ? ["--nextday"] : [])
            + (services.isEmpty ? [] : ["--services", Self.knownServices.filter(services.contains).joined(separator: ",")])
            + ["--wait", "--yes"]
        SheetFrame(title: "Turn on \(target.title)?",
                   subtitle: "Shared \(target.group?.replacingOccurrences(of: "Deployments", with: "") ?? "") target: others see it come up.",
                   confirmTitle: "Turn On", canConfirm: true) {
            hatch.startJob(title: "Instance on → \(target.title)", args: args)
        } content: {
            HStack {
                Picker("Turn off at", selection: $hour) {
                    ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
                }
                .frame(width: 200)
                Toggle("Next day", isOn: $nextDay)
            }
            Text(nextDay ? "Keeps it on until \(time) tomorrow." : "Turns off at \(time) today.")
                .font(.system(size: 11)).foregroundStyle(Theme.ink2)
            Text("Services (none picked = the job's default)").font(.system(size: 12, weight: .medium))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                ForEach(Self.knownServices, id: \.self) { s in
                    Toggle(s, isOn: Binding(get: { services.contains(s) },
                                            set: { if $0 { services.insert(s) } else { services.remove(s) } }))
                        .font(.system(size: 12))
                }
            }
            CommandPreview(args: args)
        }
    }
}

// MARK: Release merge

struct ReleaseSheet: View {
    @EnvironmentObject private var hatch: HatchStore
    let line: String
    @State private var into = "release/"
    @State private var type = "regular"
    @State private var typed = ""
    @State private var result: ReleaseResult?
    @State private var error: HatchError?
    @State private var loading = false
    @State private var ranAt: Date?
    @State private var ranFor = ""
    @State private var okRun = false

    static let types = ["regular", "no-testing", "regression", "integration", "emergency-release"]

    var body: some View {
        let args = ["release-merge", line, "--into", into, "--yes"] + (type == "regular" ? [] : ["--type", type])
        let ready = okRun && result?.status == "ready" && ranFor == into + type
        SheetFrame(title: "Release-merge into \(into)", subtitle: "This can't be undone. Release branches are never rewritten.",
                   destructive: true, confirmTitle: "Release-merge",
                   canConfirm: ready && typed == into) {
            hatch.startJob(title: "Release-merge → \(into)", args: args) { _ in Task { await hatch.loadSquad(line, force: true) } }
        } content: {
            KV(key: "From", value: line, mono: true)
            TextField("release/<name>", text: $into).textFieldStyle(.roundedBorder)
            Picker("Type", selection: $type) { ForEach(Self.types, id: \.self) { Text($0).tag($0) } }
            DryRunButton(loading: loading, ranAt: ranAt) { dryRun() }.disabled(!into.hasPrefix("release/") || into.count < 9)
            if let error { Text(error.sentence).font(.system(size: 12)).foregroundStyle(Tag.red.ink) }
            if let r = result {
                KV(key: "Status", value: r.status ?? "?")
                if let t = r.tickets, !t.isEmpty {
                    KV(key: "Tickets", value: t.map { "\($0.ticket ?? "") \($0.status ?? "")" }.joined(separator: ", "))
                }
                ForEach(r.repositories ?? []) { repo in
                    KV(key: repoShort(repo.repository), value: [repo.outcome, repo.detail].compactMap { $0 }.joined(separator: " · "))
                }
            }
            if ready {
                Text("Type \(into) to confirm").font(.system(size: 12, weight: .medium))
                TextField(into, text: $typed).textFieldStyle(.roundedBorder)
            }
            CommandPreview(args: args)
        }
    }

    private func dryRun() {
        loading = true
        let key = into + type
        Task {
            let out = await hatch.run(["release-merge", line, "--into", into, "--dry-run"] + (type == "regular" ? [] : ["--type", type]), timeout: 300)
            result = try? JSONDecoder().decode(ReleaseResult.self, from: out.json)
            error = out.error
            okRun = out.code == 0 && out.error == nil
            ranAt = Date(); ranFor = key; loading = false
        }
    }
}
