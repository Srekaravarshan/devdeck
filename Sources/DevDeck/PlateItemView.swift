import AppKit
import SwiftUI

// The plate half of the ticket page (`TicketView`): stage and release, next step, repro, setup
// checklist, test cases, notes, links, release gate, and the sheets that move it along (Start working,
// Change release, Drop / Block, Push & open PR, Comment draft). The pipeline and the PR / Flock details
// come from the Hatch half of the same page.

struct PlatePanel<Timeline: View>: View {
    let key: String
    /// The ticket page's pipeline, shown under the header.
    @ViewBuilder var timeline: Timeline
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @State private var sheet: Sheet?
    @State private var flockAsk: FlockAsk?
    @State private var releasePopover = false

    enum Sheet: String, Identifiable { case start, drop, block, pr, comment, releasepr, announce; var id: String { rawValue } }

    var body: some View {
        let bug = desk.pool(triage: plate.triage).first { $0.key == key }
        let ticket = hatch.tickets.first { $0.key == key }
        if let e = plate.entry(key) {
                VStack(alignment: .leading, spacing: Space.xl) {
                    header(e, bug: bug, ticket: ticket)
                    timeline
                    nextStep(e, ticket: ticket)
                    HStack(alignment: .top, spacing: Space.xl) {
                        VStack(alignment: .leading, spacing: Space.xl) {
                            section("Repro") { NotesEditor(text: e.repro, placeholder: "Steps to reproduce, survey link, account…") { t in plate.update(key) { $0.repro = t } } }
                            section("Test cases") { TestCaseTable(entry: e) }
                            section("Notes") { NotesEditor(text: e.notes, placeholder: "Anything worth remembering") { t in plate.update(key) { $0.notes = t } } }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        VStack(alignment: .leading, spacing: Space.xl) {
                            section("Setup") { SetupChecklist(entry: e, seed: bug?.setup) }
                            section("Links") { links(e, bug: bug, ticket: ticket) }
                            if let t = desk.releaseTicket(key), let checks = t.checks, !checks.isEmpty {
                                section("Release gate") {
                                    ForEach(checks, id: \.self) { c in
                                        HStack(spacing: 6) {
                                            StateGlyph(shape: c.ok == true ? .filled : .ring, color: c.ok == true ? Tag.green.ink : Tag.orange.ink)
                                            Text(c.label ?? "").font(.dsSmall).foregroundStyle(Theme.ink)
                                            Spacer()
                                            Text(c.detail ?? "").font(.dsCaption).foregroundStyle(Theme.ink2).lineLimit(1)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(width: 300, alignment: .topLeading)
                    }
                }
                .padding(.bottom, Space.xl)
            .sheet(item: $sheet) { s in
                switch s {
                case .start: StartWorkingSheet(key: key, title: bug?.title ?? ticketTitle(key))
                case .drop: DropBlockSheet(key: key, block: false)
                case .block: DropBlockSheet(key: key, block: true)
                case .pr: PRSheet(key: key, sources: ticket?.sources ?? e.worktree.map { [$0] } ?? [])
                case .comment: CommentDraftSheet(entry: e, bug: bug, ticket: ticket)
                case .releasepr: ReleasePRSheet(keys: groupKeys)
                case .announce: AnnounceSheet(keys: groupKeys)
                }
            }
            .onAppear {   // debug snapshots: DEVDECK_SNAPSHOT_SHEET=start|drop|block|pr|comment|releasepr|announce
                if let s = ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_SHEET"].flatMap(Sheet.init(rawValue:)) { sheet = s }
            }
        } else {
            HStack(spacing: Space.m) {
                Image(systemName: "tray").foregroundStyle(Theme.ink2)
                Text("Not on your plate. Add it to track repro, test cases and notes, and aim it at a release.")
                    .font(.dsSmall).foregroundStyle(Theme.ink2)
                Spacer()
                Button("Add to Plate") { plate.add([key]) }.buttonStyle(.dsSecondary)
            }
            .padding(Space.m)
            .background(Theme.hover, in: .rect(cornerRadius: Radius.card))
            .padding(.bottom, Space.l)
        }
    }

    // MARK: Header

    private func header(_ e: PlateEntry, bug: PoolBug?, ticket: HatchStore.TicketEntry?) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: 8) {
                PriorityMark(priority: bug?.priority, showLabel: bug?.priority != nil)
                Text(verbatim: key).font(.dsMono).foregroundStyle(Theme.ink2).copyable(key)
                if let s = bug?.jiraStatus ?? ticket?.status?.ticket?.status { JiraPill(status: s) }
                if let ef = bug?.effort { EffortMeter(effort: ef) }
                Spacer()
                Menu {
                    ForEach(PlateStage.boardColumns + [.shipped]) { s in Button(s.label) { plate.setStage(key, s) } }
                    if e.stageOverride { Divider(); Button("Follow Hatch signals") { plate.update(key) { $0.stageOverride = false }; plate.applySignals(hatch) } }
                } label: { PlateStagePill(stage: e.stage) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                Button { releasePopover = true } label: {
                    TagPill(text: desk.release(of: key)?.name ?? "Unscheduled", tag: .grey, systemImage: "flag")
                }
                .buttonStyle(.plain)
                .popover(isPresented: $releasePopover, arrowEdge: .bottom) { ChangeReleasePopover(key: key) }
                Menu {
                    Button("Block…") { sheet = .block }
                    Button("Drop…") { sheet = .drop }
                    Divider()
                    Button("Comment draft…") { sheet = .comment }
                    Button("Mark Shipped") { plate.setStage(key, .shipped) }
                    Divider()
                    if plate.canRemove(key) { Button("Remove from Plate") { plate.remove(key) } }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            Text(bug?.title ?? ticketTitle(key)).font(.dsDocTitle).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if e.stage == .blocked {
                ErrorBanner(message: "Blocked on \(e.blockedOn ?? "someone")" + (e.blockedSince.map { " since \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""),
                            level: .warning, fixTitle: "Unblock", fixImage: "lock.open", onFix: { plate.setStage(key, .fixing) })
            }
            if e.stageOverride, let s = StageSignal.suggested(ticket), s != e.stage {
                Text("Hatch signals say \(s.label).").font(.dsSmall).foregroundStyle(Theme.ink2)
            }
        }
    }

    /// The ticket and any tickets fixed in the same PR: release PRs and posts are per fix.
    private var groupKeys: [String] {
        let g = DeskStore.shared.fixedTogether(with: key).map(\.key)
        return g.isEmpty ? [key] : g
    }

    // MARK: Next step

    private func nextStep(_ e: PlateEntry, ticket: HatchStore.TicketEntry?) -> some View {
        let together = DeskStore.shared.fixedTogether(with: key).map(\.key)
        let keys = together.isEmpty ? [key] : together
        let pipeline = hatch.sharedPipeline(keys)?.pipeline ?? ticket.map { HatchPipeline($0).withRelease(keys, hatch: hatch) }
        let hatchNext = pipeline?.next
        let release: Sheet? = switch hatchNext {
        case "Open the release PR": .releasepr
        case "Post to the release channel": .announce
        default: nil
        }
        let releaseFlock = hatchNext == "Start the release Flock review" ? FlockAsk.release(for: groupKeys, hatch: hatch) : nil
        // Once the release steps are current, an old hand-written next step is stale.
        let text = (release != nil || releaseFlock != nil ? hatchNext : nil) ?? e.nextStep ?? hatchNext ?? defaultNext(e)
        return HStack(spacing: Space.m) {
            Image(systemName: "arrow.right.circle.fill").foregroundStyle(Theme.accentInk).font(.system(size: 18))
            VStack(alignment: .leading, spacing: 2) {
                Text("Next step").font(.dsCaption).foregroundStyle(Theme.ink2)
                Text(text).font(.dsBody.weight(.medium)).foregroundStyle(Theme.ink)
            }
            Spacer()
            if let release {
                Button { sheet = release } label: {
                    Label(release == .releasepr ? "Open Release PR…" : "Announce…", systemImage: release == .releasepr ? "arrow.triangle.pull" : "megaphone")
                }
                .buttonStyle(.dsPrimary)
            } else if let releaseFlock {
                Button { flockAsk = releaseFlock } label: { Label("Start Flock Review…", systemImage: "checkmark.shield") }
                    .buttonStyle(.dsPrimary)
            } else {
            switch e.stage {
            case .picked, .reproducing:
                Button { sheet = .start } label: { Label("Start Working…", systemImage: "play.fill") }.buttonStyle(.dsPrimary)
            case .fixing:
                Button { sheet = .pr } label: { Label("Push & Open PR…", systemImage: "arrow.up.circle") }.buttonStyle(.dsPrimary)
                    .disabled(ticket == nil && e.worktree == nil)
            case .blocked:
                Button("Unblock") { plate.setStage(key, .fixing) }.buttonStyle(.dsPrimary)
            case .inReview, .inSquad, .onStaging, .inRelease:
                EmptyView()   // Hatch actions (Flock, squad merge, deploy) are in the page toolbar
            case .shipped, .dropped:
                Button("Comment Draft…") { sheet = .comment }.buttonStyle(.dsSecondary)
            }
            }
        }
        .padding(Space.l)
        .background(Theme.accentBg, in: .rect(cornerRadius: Radius.card))
        // Spends a Flock review: only ever from this confirm.
        .alert(flockAsk?.title ?? "", isPresented: Binding(get: { flockAsk != nil }, set: { if !$0 { flockAsk = nil } }),
               presenting: flockAsk) { ask in
            Button(ask.confirm) { ask.run(hatch) { Task { await hatch.refreshTicket(key) } } }
            Button("Cancel", role: .cancel) {}
        } message: { ask in Text(ask.message) }
    }

    // MARK: Links

    private func links(_ e: PlateEntry, bug: PoolBug?, ticket: HatchStore.TicketEntry?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let dir = e.worktree ?? ticket?.sources.first
            if let dir {
                link("Open in VS Code", "chevron.left.forwardslash.chevron.right") { openInEditor(dir) }
                link("Ask Claude in this worktree", "sparkles") { askClaude(key: key, title: bug?.title ?? ticketTitle(key), dir: dir) }
                link("Show in Finder", "folder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: dir)]) }
            }
            if let u = bug?.url.flatMap({ URL(string: $0) }) ?? jiraURL(key) { link("Open in Jira", "arrow.up.right.square") { NSWorkspace.shared.open(u) } }
            link("Copy key", "doc.on.doc") { copy(key) }
        }
    }

    private func link(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.dsSmall).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).font(.dsSection).foregroundStyle(Theme.ink)
            c()
        }
    }
}

func openInEditor(_ path: String) {
    let url = URL(fileURLWithPath: path)
    if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") {
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    } else {
        NSWorkspace.shared.open(url)
    }
}

/// Opens Terminal in `dir` running `claude` with a short prompt about the ticket.
func askClaude(key: String, title: String, dir: String) {
    func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    let prompt = "Work on \(key): \(title). Read the ticket, reproduce the bug, and propose a fix. Don't commit or push."
    let cmd = "cd \(q(dir)) && claude \(q(prompt))"
    let script = "tell application \"Terminal\"\nactivate\ndo script \"\(cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\"\nend tell"
    var err: NSDictionary?
    NSAppleScript(source: script)?.executeAndReturnError(&err)
}

// MARK: - Notes editor

private struct NotesEditor: View {
    let text: String
    let placeholder: String
    let save: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $draft, axis: .vertical)
            .textFieldStyle(.plain).font(.dsBody).lineLimit(3...12)
            .focused($focused)
            .padding(Space.m)
            .background(Theme.side, in: .rect(cornerRadius: Radius.card))
            .onAppear { draft = text }
            .onChange(of: text) { _, t in if !focused { draft = t } }
            .onChange(of: focused) { _, f in if !f, draft != text { save(draft) } }
            .onDisappear { if draft != text { save(draft) } }
    }
}

// MARK: - Setup checklist

private struct SetupChecklist: View {
    let entry: PlateEntry
    let seed: String?
    @ObservedObject private var plate = PlateStore.shared
    @State private var newItem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if entry.setup.isEmpty, let seed, !seed.isEmpty {
                Text(seed).font(.dsSmall).foregroundStyle(Theme.ink2)
                Button("Turn into checklist") {
                    let items = seed.split(whereSeparator: { $0 == "\n" || $0 == ";" || $0 == "," })
                        .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                    plate.update(entry.key) { $0.setup = items.map { PlateEntry.SetupItem(text: $0) } }
                }
                .buttonStyle(.dsPlain)
            }
            ForEach(entry.setup) { item in
                HStack(spacing: 8) {
                    Toggle(isOn: Binding(get: { item.done }, set: { v in plate.update(entry.key) { e in
                        if let i = e.setup.firstIndex(where: { $0.id == item.id }) { e.setup[i].done = v } } })) {
                        Text(item.text).font(.dsSmall).strikethrough(item.done).foregroundStyle(item.done ? Theme.ink3 : Theme.ink)
                    }
                    .toggleStyle(.checkbox)
                    Spacer()
                    Button { plate.update(entry.key) { $0.setup.removeAll { $0.id == item.id } } } label: { Image(systemName: "xmark").font(.system(size: 9)) }
                        .buttonStyle(.plain).foregroundStyle(Theme.ink3)
                }
            }
            TextField("Add a setup step", text: $newItem).textFieldStyle(.roundedBorder).font(.dsSmall)
                .onSubmit {
                    let t = newItem.trimmingCharacters(in: .whitespaces)
                    guard !t.isEmpty else { return }
                    plate.update(entry.key) { $0.setup.append(PlateEntry.SetupItem(text: t)) }
                    newItem = ""
                }
        }
    }
}

// MARK: - Test cases

private struct TestCaseTable: View {
    let entry: PlateEntry
    @ObservedObject private var plate = PlateStore.shared
    @State private var name = ""
    @State private var expected = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Case").frame(maxWidth: .infinity, alignment: .leading)
                Text("Expected").frame(maxWidth: .infinity, alignment: .leading)
                Text("Result").frame(width: 70)
            }
            .font(.dsCaption).foregroundStyle(Theme.ink2).padding(.horizontal, Space.m).frame(height: 28)
            ForEach(entry.cases) { c in
                Rectangle().fill(Theme.sep).frame(height: 1)
                HStack {
                    Text(c.name).font(.dsSmall).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                    Text(c.expected).font(.dsSmall).foregroundStyle(Theme.ink2).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 4) {
                        result(c, true); result(c, false)
                    }
                    .frame(width: 70)
                }
                .padding(.horizontal, Space.m).frame(minHeight: 30)
                .contextMenu { Button("Delete") { plate.update(entry.key) { $0.cases.removeAll { $0.id == c.id } } } }
            }
            Rectangle().fill(Theme.sep).frame(height: 1)
            HStack {
                TextField("New case", text: $name).textFieldStyle(.plain)
                TextField("Expected", text: $expected).textFieldStyle(.plain).onSubmit(add)
                Button("Add", action: add).buttonStyle(.dsPlain).frame(width: 70).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .font(.dsSmall).padding(.horizontal, Space.m).frame(height: 30)
        }
        .overlay(RoundedRectangle(cornerRadius: Radius.card).stroke(Theme.sep))
    }

    private func result(_ c: PlateEntry.TestCase, _ pass: Bool) -> some View {
        let on = c.result == pass
        return Button {
            plate.update(entry.key) { e in if let i = e.cases.firstIndex(where: { $0.id == c.id }) { e.cases[i].result = on ? nil : pass } }
        } label: {
            Image(systemName: pass ? "checkmark" : "xmark").font(.system(size: 10, weight: .bold))
                .frame(width: 24, height: 20)
                .background(on ? (pass ? Tag.green.fill : Tag.red.fill) : Theme.seg, in: .rect(cornerRadius: Radius.tag))
                .foregroundStyle(on ? (pass ? Tag.green.ink : Tag.red.ink) : Theme.ink3)
        }
        .buttonStyle(.plain)
    }

    private func add() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        plate.update(entry.key) { $0.cases.append(PlateEntry.TestCase(name: n, expected: expected)) }
        name = ""; expected = ""
    }
}

// MARK: - Start working

struct StartWorkingSheet: View {
    let key: String
    let title: String
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: ActionStore
    @EnvironmentObject private var hatch: HatchStore
    @ObservedObject private var plate = PlateStore.shared
    @State private var repos: [String] = []
    @State private var picked: Set<String> = []
    @State private var useWorkspace = true
    @State private var checkout = ""
    @State private var tree: (branch: String, dirty: Bool)?
    @State private var openEditor = true
    @State private var ask = false
    @State private var loadError: String?

    private var checkouts: [String] {
        Array(Set(store.actions.flatMap(\.contextDirs)))
            .filter { FileManager.default.fileExists(atPath: $0 + "/.git") }.sorted()
    }

    var body: some View {
        let args = ["start", key] + picked.sorted().flatMap { ["-r", $0] } + (useWorkspace ? ["--use-workspace", "--yes"] : [])
        var gates: [GateItem] = []
        if !useWorkspace, let tree {
            gates.append(GateItem(ok: tree.dirty ? .failed : .done, name: "Clean tree",
                                  detail: tree.dirty ? "Uncommitted changes: hatch will refuse. Commit or stash first." : "No uncommitted changes"))
            let other = HatchKey.find(tree.branch).map { $0 != key } ?? false
            gates.append(GateItem(ok: other ? .blocked : .done, name: "Current branch",
                                  detail: other ? "\(tree.branch) belongs to another ticket" : tree.branch))
        }
        gates.append(GateItem(ok: picked.isEmpty ? .notYet : .done, name: "Repositories", detail: picked.isEmpty ? "Pick at least one" : picked.sorted().map(repoShort).joined(separator: ", ")))
        let blocked = picked.isEmpty || (!useWorkspace && (checkout.isEmpty || tree?.dirty == true))
        let allOK = gates.allSatisfy { $0.ok == .done }
        return ConfirmSheet(systemImage: "play.fill", title: "Start working on \(key)",
                            summary: "Creates the work branch on GitHub and moves the Jira ticket to its branch-ready state. \(title)",
                            dryRunState: allOK ? .done : .blocked, dryRunTitle: allOK ? "Checks passed" : "Checks", dryRunWhen: "",
                            gates: gates,
                            command: "hatch " + args.joined(separator: " "),
                            confirmTitle: "Start", canConfirm: !blocked) {
            VStack(alignment: .leading, spacing: Space.s) {
                Picker("Where", selection: $useWorkspace) {
                    Text("New workspace in ~/work").tag(true)
                    Text("An existing checkout").tag(false)
                }
                .pickerStyle(.radioGroup)
                if !useWorkspace {
                    Picker("Checkout", selection: $checkout) {
                        Text("Pick one").tag("")
                        ForEach(checkouts, id: \.self) { Text(($0 as NSString).abbreviatingWithTildeInPath).tag($0) }
                    }
                    .onChange(of: checkout) { _, c in Task { tree = await gitState(c) } }
                }
                Text("Repositories").font(.dsCaption).foregroundStyle(Theme.ink2)
                if let loadError { Text(loadError).font(.dsSmall).foregroundStyle(Tag.red.ink) }
                FlowRow(spacing: 6) {
                    ForEach(repos, id: \.self) { r in
                        ToggleChip(title: repoShort(r), isOn: Binding(get: { picked.contains(r) }, set: { if $0 { picked.insert(r) } else { picked.remove(r) } }))
                    }
                    if repos.isEmpty && loadError == nil { ProgressView().controlSize(.small) }
                }
                Toggle("Open in VS Code when it's ready", isOn: $openEditor).toggleStyle(.checkbox)
                Toggle("Ask Claude in the worktree", isOn: $ask).toggleStyle(.checkbox)
            }
        } onCancel: { dismiss() } onConfirm: {
            let k = key, t = title, ws = useWorkspace, dir = checkout, oe = openEditor, ac = ask
            hatch.startJob(title: "Start \(k)", args: args, cwd: ws ? nil : dir) { out in
                guard out.code == 0 else { return }
                hatch.addTicket(k)
                let path = ws ? (NSHomeDirectory() + "/work/" + k) : dir
                plate.update(k) { $0.stage = .fixing; $0.worktree = path }
                if oe { openInEditor(path) }
                if ac { askClaude(key: k, title: t, dir: path) }
            }
            plate.update(k) { $0.stage = .reproducing }
            dismiss()
        }
        .task {
            struct Repos: Decodable { struct R: Decodable { var repository: String }; var repositories: [R]? }
            let (r, e) = await hatch.decode(Repos.self, ["repos"])
            repos = (r?.repositories ?? []).map(\.repository)
            if repos.count == 1 { picked = Set(repos) }
            loadError = e?.sentence
        }
    }

    private func gitState(_ dir: String) async -> (String, Bool)? {
        guard !dir.isEmpty else { return nil }
        return await Task.detached { () -> (String, Bool) in
            (gitOutput(dir, ["branch", "--show-current"]), !gitOutput(dir, ["status", "--porcelain"]).isEmpty)
        }.value
    }
}

/// Read-only git query in `dir` (branch, status). Never used for anything that changes the repo.
nonisolated func gitOutput(_ dir: String, _ args: [String]) -> String {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = ["-C", dir] + args
    let pipe = Pipe(); p.standardOutput = pipe; p.standardError = Pipe()
    try? p.run(); p.waitUntilExit()
    return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
}

// MARK: - Change release

private struct ChangeReleasePopover: View {
    let key: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var desk = DeskStore.shared
    @ObservedObject private var plate = PlateStore.shared

    var body: some View {
        let current = plate.release(of: key)
        VStack(alignment: .leading, spacing: 2) {
            Text("Aim at release").font(.dsCaption).foregroundStyle(Theme.ink2).padding(.horizontal, 10).padding(.bottom, 4)
            ForEach(desk.upcomingReleases) { r in
                Button { plate.setRelease([key], r.id); dismiss() } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: current == r.id ? "checkmark" : "").frame(width: 12)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name ?? r.id).font(.dsBody).foregroundStyle(Theme.ink)
                            Text(consequence(r)).font(.dsSmall).foregroundStyle(consequenceTag(r).ink)
                            let missing = (r.tickets?.first { $0.key == key }?.checks ?? []).filter { $0.ok != true }
                            if !missing.isEmpty {
                                Text("Gate still needs: " + missing.compactMap(\.label).joined(separator: ", ")).font(.dsCaption).foregroundStyle(Theme.ink2)
                            }
                        }
                        Spacer()
                        Text("\(plate.count(in: r.id))").font(.dsSmall).foregroundStyle(Theme.ink3)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Divider().padding(.vertical, 4)
            Button { plate.setRelease([key], nil); dismiss() } label: {
                HStack { Image(systemName: current == nil ? "checkmark" : "").frame(width: 12); Text("Unscheduled").font(.dsBody); Spacer() }
                    .padding(.horizontal, 10).padding(.vertical, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
        .frame(width: 320)
    }

    private func consequence(_ r: DeskRelease) -> String {
        guard let c = r.cutoffDate else { return "No cutoff set" }
        if c < Date() {
            let h = Int(Date().timeIntervalSince(c) / 3600)
            return "Cutoff passed \(h == 0 ? "just now" : "\(h) h ago") — needs a late-merge OK"
        }
        return "Cutoff in \(ReleaseHeader.countdown(to: c)) · \(ReleaseHeader.cutoffText(c))"
    }
    private func consequenceTag(_ r: DeskRelease) -> Tag { r.cutoffDate.map { ReleaseHeader.urgency($0) } ?? .grey }
}

// MARK: - Drop / Block

private struct DropBlockSheet: View {
    let key: String
    let block: Bool
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var plate = PlateStore.shared
    @State private var text = ""

    var body: some View {
        ConfirmSheet(systemImage: block ? "hand.raised" : "arrow.uturn.backward",
                     title: block ? "Block \(key)" : "Drop \(key)",
                     summary: block ? "It stays on your plate, flagged, until you unblock it." : "It goes back to the bug pool with your reason as its note.",
                     command: block ? "plate: stage → Blocked" : "plate: stage → Dropped",
                     confirmTitle: block ? "Block" : "Drop", destructive: !block,
                     canConfirm: !text.trimmingCharacters(in: .whitespaces).isEmpty) {
            TextField(block ? "Blocked on whom or what?" : "Why drop it? (required)", text: $text, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(2...4)
        } onCancel: { dismiss() } onConfirm: {
            let t = text.trimmingCharacters(in: .whitespaces)
            if block { plate.block(key, on: t) } else { plate.drop(key, reason: t) }
            dismiss()
        }
    }
}

// MARK: - Comment draft

/// Builds the ticket comment (impact area + PR / problem / fix / test cases) to paste into Jira.
private struct CommentDraftSheet: View {
    let entry: PlateEntry
    let bug: PoolBug?
    let ticket: HatchStore.TicketEntry?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Comment draft for \(entry.key)").font(.system(size: 14, weight: .semibold))
            Text("DevDeck can't post to Jira yet. Copy this and paste it into the ticket.").font(.dsSmall).foregroundStyle(Theme.ink2)
            TextEditor(text: $text).font(.dsMono).frame(height: 300)
                .scrollContentBackground(.hidden).padding(6)
                .background(Theme.code, in: .rect(cornerRadius: Radius.card))
            HStack {
                if copied { Text("Copied").font(.dsSmall).foregroundStyle(Tag.green.ink) }
                Spacer()
                Button("Close") { dismiss() }.buttonStyle(.dsSecondary).keyboardShortcut(.cancelAction)
                Button("Copy") { copy(text); copied = true }.buttonStyle(.dsPrimary).keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(Space.xl).frame(width: 620)
        .onAppear { text = draft() }
    }

    private func draft() -> String {
        let prs = (ticket?.status?.currentBranches ?? []).flatMap { $0.pull_requests ?? [] }.compactMap { $0.url }
        var s = "*Impact area*\n\(bug?.area ?? "—")\n\n"
        s += "*PR*\n" + (prs.isEmpty ? "—" : prs.joined(separator: "\n")) + "\n\n"
        s += "*Problem*\n\(entry.repro.isEmpty ? (bug?.title ?? "") : entry.repro)\n\n"
        s += "*Fix*\n\(entry.notes.isEmpty ? "—" : entry.notes)\n\n"
        s += "*Test cases*\n||Case||Expected||Result||\n"
        for c in entry.cases { s += "|\(c.name)|\(c.expected.isEmpty ? "—" : c.expected)|\(c.result == true ? "✅" : c.result == false ? "❌" : "—")|\n" }
        if entry.cases.isEmpty { s += "|—|—|—|\n" }
        return s
    }
}
