import AppKit
import SwiftUI

/// A checkout (several services) or a single action: header, service rows on top, one tabbed log below.
struct CheckoutView: View {
    @EnvironmentObject private var store: ActionStore
    /// Sidebar item id (view id or action id): owns the log tab selection.
    let ownerID: String
    let title: String
    let subtitle: String
    let members: [ActionDef]
    var view: ViewSpec? = nil

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                ServicesSection(ownerID: ownerID, members: members)
                    .padding(.horizontal, 20).padding(.vertical, 14)
            }
            .frame(minHeight: 110, maxHeight: logHidden ? .infinity : servicesHeight)
            .fixedSize(horizontal: false, vertical: !logHidden)
            Divider()
            LogPane(ownerID: ownerID, members: members)
                .fixedSize(horizontal: false, vertical: logHidden)
            if logHidden { Spacer(minLength: 0) }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .background(shortcuts)
        .navigationTitle(title)
        .toolbar {
            if let view {
                ToolbarItem(placement: .navigation) { ViewActionBar(view: view).help(subtitle) }
            }
        }
    }

    private var logHidden: Bool { (store.logTabs[ownerID] ?? LogTab.none) == LogTab.none }   // hidden by default

    /// Room for the rows plus a couple of task rows; the log takes the rest.
    private var servicesHeight: CGFloat { CGFloat(members.count) * 64 + 160 }

    /// ⌘. cancel · ⌘L log · ⌘⇧R restart, for the service whose log tab is showing.
    private var shortcuts: some View {
        let current = currentAction
        return Group {
            Button("") { if let a = current { store.cancel(actionID: a.id) } }.keyboardShortcut(".", modifiers: .command)
            Button("") { if let a = current { showLog(a) } }.keyboardShortcut("l", modifiers: .command)
            Button("") {
                if let a = current, a.command("restart") != nil { store.trigger(actionID: a.id, commandID: "restart") }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
        }
        .opacity(0).allowsHitTesting(false)
    }

    private var currentAction: ActionDef? {
        switch store.logTabs[ownerID] {
        case .service(let id): return members.first { $0.id == id }
        case .run(let runID):
            return members.first { m in store.runs[m.id]?.contains { $0.id == runID } == true }
        case nil, .some(.none): return members.first
        }
    }

    private func showLog(_ action: ActionDef) { ServiceRow.showLog(store, ownerID: ownerID, action: action) }
}

/// Header: start / stop / restart every service of the checkout.
private struct ViewActionBar: View {
    @EnvironmentObject private var store: ActionStore
    let view: ViewSpec

    var body: some View {
        let members = store.members(view)
        let busy = members.contains { store.isBusy($0.id) }
        let allUp = store.viewAllUp(view)
        let anyUp = store.viewAnyUp(view)
        let blocked = store.viewBlockedReason(view)
        // Plain .help/.disabled: `.tooltip`'s overlay would add a blank segment to the group.
        ControlGroup {
            Button { store.startView(view) } label: { Label("Start all", systemImage: "play.fill") }
                .help(blocked ?? (allUp ? "Already running" : "Start all"))
                .disabled(busy || allUp || !store.envReady)
            Button { store.stopView(view) } label: { Label("Stop all", systemImage: "stop.fill") }
                .help(anyUp ? "Stop all" : "Nothing running here")
                .disabled(busy || !anyUp || !store.envReady)
            Button {
                for m in members where store.kind(m.id).isUp && m.command("restart") != nil && !store.isBusy(m.id) {
                    store.trigger(actionID: m.id, commandID: "restart")
                }
            } label: { Label("Restart all", systemImage: "arrow.clockwise") }
                .help(anyUp ? "Restart what's running here" : "Nothing running here")
                .disabled(busy || !anyUp || !store.envReady)
        }
        .labelStyle(.iconOnly)
        .controlSize(.small)
        .fixedSize()
    }
}

// MARK: - Services

private struct ServicesSection: View {
    @EnvironmentObject private var store: ActionStore
    let ownerID: String
    let members: [ActionDef]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(members.allSatisfy { $0.command("start") != nil } ? "Services" : "Actions")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
            VStack(spacing: 0) {
                ForEach(Array(members.enumerated()), id: \.element.id) { index, member in
                    if index > 0 { Divider() }
                    ServiceRow(ownerID: ownerID, action: member)
                    ServiceCallout(ownerID: ownerID, action: member)
                    TaskRows(ownerID: ownerID, action: member)
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
        }
    }
}

struct ServiceRow: View {
    @EnvironmentObject private var store: ActionStore
    let ownerID: String
    let action: ActionDef
    @State private var hovering = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                identity.frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
                status.frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
                ActionBar(ownerID: ownerID, action: action)
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    identity
                    status
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ActionBar(ownerID: ownerID, action: action)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var identity: some View {
        HStack(spacing: 10) {
            Image(systemName: action.manifest.icon ?? "terminal")
                .frame(width: 28, height: 28)
                .background(Theme.fill, in: .rect(cornerRadius: 4))
                .foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(action.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    if let repo = action.repoPath { GitStatusBadge(path: repo) }
                    if let repo = action.repoPath { RepoButtons(path: repo).opacity(hovering ? 1 : 0) }   // shown on row hover
                }
                if let repo = action.repoPath, let branch = GitInfo.branch(at: repo) {   // services: the checkout's branch
                    Label(branch, systemImage: "arrow.triangle.branch")
                        .labelStyle(BranchLabelStyle())
                        .font(.system(size: 11)).foregroundStyle(Theme.ink2).lineLimit(1).truncationMode(.middle)
                        .help("\(branch) — \((repo as NSString).abbreviatingWithTildeInPath)")
                        .textSelection(.enabled)
                        .contextMenu { Button("Copy Branch") { copy(branch) }; Button("Copy Path") { copy(repo) } }
                } else if action.command("start") == nil, let desc = action.manifest.description {
                    Text(desc).font(.system(size: 11)).foregroundStyle(Theme.ink2).lineLimit(1).truncationMode(.tail).help(desc)
                }
            }
        }
    }

    @ViewBuilder private var status: some View {
        if action.manifest.status != nil {
            let probe = store.probes[action.id]
            HStack(spacing: 8) {
                StatusBadge(kind: store.kind(action.id), title: store.badgeTitle(action), help: probe?.detail ?? "",
                            working: store.pending[action.id] != nil)
                if store.pending[action.id] == nil {
                    Text(detailText(probe)).font(.system(size: 11)).foregroundStyle(Theme.ink2).lineLimit(1)
                        .truncationMode(.tail).help(probe?.detail ?? "")
                }
            }
        }
    }

    private func detailText(_ probe: ProbeResult?) -> String {
        guard let probe else { return "" }
        switch probe.kind {
        case .running, .elsewhere, .partial:
            return ""   // the badge says it all; the detail is just the folder name
        case _ where action.command("start") == nil || action.command("stop") == nil:
            return ""   // the badge already shows the tool's summary
        default: return probe.detail
        }
    }

    /// Show this service's log tab and make sure something is streaming into it.
    static func showLog(_ store: ActionStore, ownerID: String, action: ActionDef) {
        store.logTabs[ownerID] = .service(action.id)
        if store.follower(action.id) == nil, action.command("logs") != nil, !store.isBusy(action.id) {
            store.trigger(actionID: action.id, commandID: "logs")
        }
    }
}

/// Start · Stop · Restart (or a tool's own commands), Log, and ⋯.
private struct ActionBar: View {
    @EnvironmentObject private var store: ActionStore
    let ownerID: String
    let action: ActionDef

    /// Play / stop / restart symbols read at a glance; any other command shows its title.
    private static let symbolOnly: Set<String> = ["start", "stop", "restart"]

    var body: some View {
        let primary = action.manifest.commands.filter { $0.more != true && $0.id != "logs" }
        let controls = primary.filter { Self.symbolOnly.contains($0.id) }
        let others = primary.filter { !Self.symbolOnly.contains($0.id) }
        HStack(spacing: 6) {
            if !controls.isEmpty {
                ControlGroup { buttons(controls, text: false) }
                    .labelStyle(.iconOnly)
                    .controlSize(.regular)
                    .fixedSize()
            }
            if !others.isEmpty {
                ControlGroup { buttons(others, text: true) }
                    .controlSize(.regular)
                    .fixedSize()
            }
            if action.command("logs") != nil { logButton }
            MoreMenu(action: action)
        }
    }

    private func buttons(_ commands: [ActionManifest.CommandSpec], text: Bool) -> some View {
        ForEach(commands, id: \.id) { command in
            let block = blockReason(command)
            Button { store.trigger(actionID: action.id, commandID: command.id) } label: {
                // Segmented controls draw a label's symbol even with .titleOnly, so text buttons get a
                // bare Text. The spinner is on the status pill (segments can't show a ProgressView).
                if text { Text(command.title) } else { Label(command.title, systemImage: command.icon ?? "play") }
            }
            .tint(command.role == "destructive" ? Theme.red : nil)
            // Not `.tooltip(_:disabled:)`: its overlay becomes an extra (blank) segment
            // inside a ControlGroup. The status pill explains why a button is disabled.
            .help(block ?? (command.title + (command.shortcut.map { "  " + HotKeyCenter.display($0) } ?? "")))
            .disabled(block != nil)
        }
    }

    private var logButton: some View {
        let showing = store.logTabs[ownerID] == .service(action.id)
        return Button {
            if showing { store.logTabs[ownerID] = LogTab.none } else { ServiceRow.showLog(store, ownerID: ownerID, action: action) }
        } label: {
            Label("Log", systemImage: "text.alignleft").font(.system(size: 12))
        }
        .buttonStyle(.borderless)
        .focusable(false)
        .padding(.horizontal, 7).frame(height: 24)
        .background(showing ? Theme.fill : .clear, in: .rect(cornerRadius: 4))
        .foregroundStyle(showing ? Theme.ink : Theme.ink2)
        .help(showing ? "Hide the log" : "Show this service's log (⌘L)")
    }

    /// Why a command can't run right now, or nil.
    private func blockReason(_ command: ActionManifest.CommandSpec) -> String? {
        if !store.envReady { return "Loading login shell env…" }
        if let busy = store.busyRun(action.id) { return "Wait: \(busy.title) running" }
        // While a start is pending, Stop stays available to abort it.
        if let p = store.pending[action.id], !(command.id == "stop" && p.commandID != "stop") { return p.label }
        guard action.manifest.status != nil, action.command("start") != nil else { return nil }
        let kind = store.kind(action.id)
        let other = store.otherCheckoutView(action)?.title ?? store.otherCheckoutName(action)
        switch command.id {
        case "start":
            if kind == .elsewhere { return "Running from \(other)" }
            // Partial means "some parts down" for a stack (start brings up the rest), but
            // "running, with a warning" for a single service (those have Restart instead).
            if kind == .running || (kind == .partial && action.command("restart") != nil) { return "Already running" }
        case "stop", "restart":
            if kind == .elsewhere { return "Managed in \(other)" }
            if !kind.isUp && command.id == "stop" { return "Not running" }
        default:
            if store.commandStarts(command), kind == .elsewhere { return "Running from \(other)" }
        }
        return nil
    }
}

private struct MoreMenu: View {
    @EnvironmentObject private var store: ActionStore
    let action: ActionDef

    var body: some View {
        let overflow = action.manifest.commands.filter { $0.more == true }
        let busy = store.busyRun(action.id)
        let following = store.follower(action.id) != nil
        if !overflow.isEmpty || following || busy != nil {
            Menu {
                if let busy {
                    Button { store.cancel(busy) } label: { Label("Cancel \(busy.title)", systemImage: "xmark.octagon") }
                    Divider()
                }
                ForEach(overflow, id: \.id) { command in
                    let otherCheckout = store.commandStarts(command) && store.blockedStartReason(action) != nil
                    let suffix = busy != nil ? "  (wait: \(busy!.title) running)" : otherCheckout ? "  (running from other checkout)" : ""
                    Button { store.trigger(actionID: action.id, commandID: command.id) } label: {
                        Label(command.title + (command.confirm != nil || command.input != nil ? "…" : "") + suffix,
                              systemImage: command.icon ?? "play")
                    }
                    .disabled(busy != nil || otherCheckout || !store.envReady)
                }
                if following {
                    Divider()
                    Button { store.stopFollowing(action.id) } label: {
                        Label("Stop Following Log", systemImage: "eye.slash")
                    }
                }
                Divider()
                Button { NSWorkspace.shared.open(action.directory) } label: { Label("Open Action Folder", systemImage: "folder") }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(busy.map { "\($0.title) is running: cancel it here" } ?? "More")
        }
    }
}

// MARK: - Callouts & tasks

/// Warning / error: the explanation and the fix right under the row.
private struct ServiceCallout: View {
    @EnvironmentObject private var store: ActionStore
    let ownerID: String
    let action: ActionDef

    var body: some View {
        let kind = store.kind(action.id)
        let probe = store.probes[action.id]
        if action.command("start") != nil, let probe {
            switch kind {
            case .partial:
                callout(kind, title: ActionStore.reason(probe.detail), message: nil) {
                    ForEach(["fetch-aws", "aws"], id: \.self) { id in
                        if let c = action.command(id) {
                            Button(c.title + (c.input != nil ? "…" : "")) { store.trigger(actionID: action.id, commandID: id) }
                                .disabled(store.isBusy(action.id))
                        }
                    }
                    if action.command("fetch-aws") == nil, action.command("restart") != nil {
                        Button("Restart") { store.trigger(actionID: action.id, commandID: "restart") }.disabled(store.isBusy(action.id))
                    }
                }
            case .error:
                callout(kind, title: probe.detail.isEmpty ? "Status check failed" : probe.detail, message: nil) {
                    Button("Show Log") { ServiceRow.showLog(store, ownerID: ownerID, action: action) }
                    if action.command("restart") != nil {
                        Button("Restart") { store.trigger(actionID: action.id, commandID: "restart") }.disabled(store.isBusy(action.id))
                    }
                }
            default: EmptyView()
            }
        }
    }

    private func callout(_ kind: ProbeResult.Kind, title: String, message: String?,
                         @ViewBuilder actions: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: kind.glyph).font(.system(size: 9, weight: .bold)).foregroundStyle(kind.tag.ink)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(kind.tag.ink).lineLimit(2)
                if let message { Text(message).font(.system(size: 11)).foregroundStyle(Theme.ink2).lineLimit(2) }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) { actions() }.controlSize(.small)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(kind.tag.fill, in: .rect(cornerRadius: 4))
        .padding(.horizontal, 12).padding(.bottom, 10)
    }
}

/// Install / Migrate / … under their service while the live log keeps streaming.
/// Success folds away after a few seconds; failures stay until dismissed.
private struct TaskRows: View {
    @EnvironmentObject private var store: ActionStore
    let ownerID: String
    let action: ActionDef

    var body: some View {
        let tasks = store.taskRuns(action.id).filter { !store.dismissedRuns.contains($0.id) }
        if !tasks.isEmpty {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let visible = tasks.filter { run in
                    switch run.state {
                    case .running: true
                    case .succeeded: (run.endedAt.map { context.date.timeIntervalSince($0) < 4 }) ?? true
                    case .failed, .cancelled: (run.endedAt.map { context.date.timeIntervalSince($0) < 600 }) ?? true
                    }
                }
                VStack(spacing: 6) {
                    ForEach(visible) { run in TaskRow(ownerID: ownerID, run: run) }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, visible.isEmpty ? 0 : 10)
            }
        }
    }
}

private struct TaskRow: View {
    @EnvironmentObject private var store: ActionStore
    let ownerID: String
    @ObservedObject var run: CommandRun

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(run.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(lastLine).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.ink2).lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 8)
            if run.state.isRunning {
                Text(run.startedAt, style: .timer).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.ink2)
            } else {
                Text(stateText).font(.system(size: 11)).foregroundStyle(Theme.ink2)
            }
            Button("Output") { store.logTabs[ownerID] = .run(run.id); store.dismissedRuns.remove(run.id) }
            if run.state.isRunning {
                Button("Cancel") { store.cancel(run) }
            } else {
                if case .failed = run.state {
                    Button("Retry") { store.trigger(actionID: run.actionID, commandID: run.commandID) }
                        .disabled(store.isBusy(run.actionID))
                }
                IconButton(systemImage: "xmark", help: "Dismiss") { store.dismissedRuns.insert(run.id) }
            }
        }
        .controlSize(.small)
        .padding(8)
        .background(background, in: .rect(cornerRadius: 4))
    }

    private var lastLine: String {
        run.lines.last { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty && !$0.text.hasPrefix("▸") }?.text ?? "Starting…"
    }

    private var stateText: String {
        let took = run.endedAt.map { " · " + elapsed(run.startedAt, $0) } ?? ""
        switch run.state {
        case .running: return ""
        case .succeeded: return "Succeeded" + took
        case .failed(let code): return "Failed · exit \(code)" + took
        case .cancelled: return "Cancelled"
        }
    }

    @ViewBuilder private var icon: some View {
        switch run.state {
        case .running: ProgressView().controlSize(.mini)
        case .succeeded: Image(systemName: "checkmark").foregroundStyle(Tag.green.ink)
        case .failed: Image(systemName: "xmark").foregroundStyle(Tag.red.ink)
        case .cancelled: Image(systemName: "slash.circle").foregroundStyle(Theme.ink2)
        }
    }

    private var background: Color {
        switch run.state {
        case .succeeded: Tag.green.fill
        case .failed: Tag.red.fill
        default: Theme.group
        }
    }
}

/// Icon buttons next to a service name for the checkout it runs from.
private struct RepoButtons: View {
    let path: String

    var body: some View {
        let exists = FileManager.default.fileExists(atPath: path)
        IconButton(systemImage: "folder", help: exists ? "Open \((path as NSString).abbreviatingWithTildeInPath) in VS Code" : "Not found: \(path)",
                   disabled: !exists) { openInVSCode() }
            .disabled(!exists)
            .focusable(false)
    }

    private func openInVSCode() {
        let url = URL(fileURLWithPath: path)
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)   // no VS Code: Finder
        }
    }
}

private struct BranchLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}

/// Current branch of a checkout, read straight from .git (no git process): handles worktrees (`.git` file).
enum GitInfo {
    static func branch(at repo: String) -> String? {
        guard let gitDir = gitDir(at: repo) else { return nil }
        return headBranch(gitDir: gitDir)
    }

    /// Every checkout that shares `repo`'s git data: the main one and all `git worktree` folders,
    /// with the branch each has checked out (nil when detached). Reads files only, no `git` process.
    static func worktrees(of repo: String) -> [(path: String, branch: String?)] {
        guard let gitDir = gitDir(at: repo) else { return [] }
        // A worktree's git dir is <common>/worktrees/<name>; the main checkout's is <common>.
        let common = (gitDir as NSString).deletingLastPathComponent.hasSuffix("/worktrees")
            ? ((gitDir as NSString).deletingLastPathComponent as NSString).deletingLastPathComponent : gitDir
        var result: [(String, String?)] = []
        if (common as NSString).lastPathComponent == ".git" {
            result.append(((common as NSString).deletingLastPathComponent, headBranch(gitDir: common)))
        }
        let wtRoot = (common as NSString).appendingPathComponent("worktrees")
        for name in (try? FileManager.default.contentsOfDirectory(atPath: wtRoot)) ?? [] {
            let dir = (wtRoot as NSString).appendingPathComponent(name)
            // `gitdir` holds the worktree's own .git file path; skip ones whose folder is gone.
            guard let link = try? String(contentsOfFile: (dir as NSString).appendingPathComponent("gitdir"), encoding: .utf8) else { continue }
            let path = (link.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).deletingLastPathComponent
            guard FileManager.default.fileExists(atPath: path) else { continue }
            result.append((path, headBranch(gitDir: dir)))
        }
        return result
    }

    /// The checkout's git dir: `.git` itself, or where a worktree's `.git` file ("gitdir: …") points.
    private static func gitDir(at repo: String) -> String? {
        let dotGit = (repo as NSString).appendingPathComponent(".git")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit, isDirectory: &isDir) else { return nil }
        if isDir.boolValue { return dotGit }
        guard let text = try? String(contentsOfFile: dotGit, encoding: .utf8),
              let line = text.split(separator: "\n").first(where: { $0.hasPrefix("gitdir:") }) else { return nil }
        let path = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        return path.hasPrefix("/") ? path : (repo as NSString).appendingPathComponent(path)
    }

    private static func headBranch(gitDir: String) -> String? {
        guard let head = try? String(contentsOfFile: (gitDir as NSString).appendingPathComponent("HEAD"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if head.hasPrefix("ref: refs/heads/") { return String(head.dropFirst("ref: refs/heads/".count)) }
        return head.isEmpty ? nil : "detached @ " + head.prefix(8)
    }
}
