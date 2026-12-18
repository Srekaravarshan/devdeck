import SwiftUI

// MARK: - Git working-tree status for service checkouts (read-only)

/// Parsed `git status --porcelain -b`: what the badge shows.
struct GitStatusSummary: Equatable {
    var changed = 0      // staged + unstaged tracked files
    var untracked = 0
    var conflicts = 0
    var ahead = 0
    var behind = 0
    var checkedAt = Date()

    var isClean: Bool { changed == 0 && untracked == 0 && conflicts == 0 }

    static func parse(_ text: String) -> GitStatusSummary {
        var s = GitStatusSummary()
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if line.hasPrefix("## ") {
                if let r = line.range(of: #"ahead (\d+)"#, options: .regularExpression) {
                    s.ahead = Int(line[r].split(separator: " ").last ?? "") ?? 0
                }
                if let r = line.range(of: #"behind (\d+)"#, options: .regularExpression) {
                    s.behind = Int(line[r].split(separator: " ").last ?? "") ?? 0
                }
            } else if line.hasPrefix("??") {
                s.untracked += 1
            } else if line.count >= 2 {
                let xy = String(line.prefix(2))
                if ["DD", "AU", "UD", "UA", "DU", "AA", "UU"].contains(xy) { s.conflicts += 1 } else { s.changed += 1 }
            }
        }
        return s
    }
}

/// Runs git without touching the index lock, off the main thread.
nonisolated func runGit(_ dir: String, _ args: [String]) -> String { runGitCode(dir, args).out }

/// Same as `runGit`, with the exit code (0 = success). Pass `locks: true` for commands that write
/// the index (restore, rm, clean); read-only commands skip the lock so they never block a real git.
nonisolated func runGitCode(_ dir: String, _ args: [String], locks: Bool = false) -> (code: Int32, out: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    p.arguments = (locks ? [] : ["--no-optional-locks"]) + ["-C", dir] + args
    var env = ProcessInfo.processInfo.environment
    env["GIT_TERMINAL_PROMPT"] = "0"
    p.environment = env
    let out = Pipe()
    p.standardOutput = out
    p.standardError = out
    do { try p.run() } catch { return (-1, "git failed: \(error.localizedDescription)") }
    let data = out.fileHandleForReading.readDataToEndOfFile()   // read before waiting so big output can't block
    p.waitUntilExit()
    return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
}

// MARK: - Changed files (porcelain v2), and discarding them

/// One changed path from `git status --porcelain=v2 -z`.
struct GitChange: Identifiable, Equatable, Hashable {
    enum Kind: String { case modified, added, deleted, renamed, untracked, conflict, typeChange }
    var path: String
    var origPath: String? = nil
    var x: Character = "."      // index (staged) state
    var y: Character = "."      // working-tree state
    var kind: Kind
    var isSubmodule = false
    var id: String { path }

    /// Lockfiles, package manifests and anything under node_modules: the usual "not real work" changes.
    var isPackage: Bool {
        let name = (path as NSString).lastPathComponent
        return Self.packageFiles.contains(name) || path.hasPrefix("node_modules/") || path.contains("/node_modules/")
    }
    static let packageFiles: Set<String> = ["package.json", "package-lock.json", "npm-shrinkwrap.json", "yarn.lock",
                                            "pnpm-lock.yaml", "bun.lockb", "Podfile.lock", "Gemfile.lock", "Package.resolved"]

    /// One letter for the status pill.
    var letter: String {
        switch kind {
        case .modified: "M"
        case .added: "A"
        case .deleted: "D"
        case .renamed: "R"
        case .untracked: "?"
        case .conflict: "U"
        case .typeChange: "T"
        }
    }

    var staged: Bool { x != "." && x != "?" && kind != .untracked }

    static func kind(_ x: Character, _ y: Character) -> Kind {
        for c in [x, y] {
            switch c {
            case "A": return .added
            case "D": return .deleted
            case "R", "C": return .renamed
            case "T": return .typeChange
            default: continue
            }
        }
        return .modified
    }

    /// Parses `git status --porcelain=v2 -z [-b]` output. Header lines (`# …`) and ignored files are skipped.
    static func parse(_ text: String) -> [GitChange] {
        var out: [GitChange] = []
        var tokens = text.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)[...]
        while let t = tokens.popFirst() {
            guard let tag = t.first else { continue }
            switch tag {
            case "?":
                out.append(GitChange(path: String(t.dropFirst(2)), x: "?", y: "?", kind: .untracked))
            case "1", "2", "u":
                let fieldCount = tag == "1" ? 8 : (tag == "2" ? 9 : 10)
                let parts = t.split(separator: " ", maxSplits: fieldCount, omittingEmptySubsequences: false)
                guard parts.count == fieldCount + 1 else { continue }
                let xy = Array(parts[1])
                guard xy.count == 2 else { continue }
                let sub = parts[2].hasPrefix("S")
                var c = GitChange(path: String(parts[fieldCount]), x: xy[0], y: xy[1],
                                  kind: tag == "u" ? .conflict : kind(xy[0], xy[1]), isSubmodule: sub)
                if tag == "2" { c.origPath = tokens.popFirst() }
                out.append(c)
            default:
                continue   // "# branch…" headers, "!" ignored
            }
        }
        return out
    }

    /// `# branch.head <name>` from the same output.
    static func branch(_ text: String) -> String? {
        for t in text.split(separator: "\0") where t.hasPrefix("# branch.head ") {
            return String(t.dropFirst("# branch.head ".count))
        }
        return nil
    }

    /// The git commands that throw this change away, in order. Each is run with `-C <repo>` (submodule
    /// clean-up runs inside the submodule). Untracked and newly added files are deleted from disk; ignored
    /// files (node_modules, build output) are never touched.
    func discardCommands(repo: String) -> [(dir: String, args: [String])] {
        if isSubmodule {
            let inner = (repo as NSString).appendingPathComponent(path)
            return [(repo, ["submodule", "update", "--init", "--force", "--", path]),
                    (inner, ["reset", "--hard", "-q"]),
                    (inner, ["clean", "-fdq"])]
        }
        switch kind {
        case .untracked:
            return [(repo, ["clean", "-fdq", "--", path])]
        case .added:
            return [(repo, ["rm", "-rfq", "--cached", "--ignore-unmatch", "--", path]),
                    (repo, ["clean", "-fdq", "--", path])]
        case .renamed:
            var cmds: [(String, [String])] = [(repo, ["rm", "-rfq", "--cached", "--ignore-unmatch", "--", path]),
                                              (repo, ["clean", "-fdq", "--", path])]
            if let o = origPath { cmds.append((repo, ["restore", "--source=HEAD", "--staged", "--worktree", "--", o])) }
            return cmds
        default:
            return [(repo, ["restore", "--source=HEAD", "--staged", "--worktree", "--", path])]
        }
    }
}

/// Throws the given changes away. Returns the git output of any step that failed (empty = all good).
nonisolated func discardGitChanges(_ repo: String, _ changes: [GitChange]) -> String {
    var errors: [String] = []
    for c in changes {
        for cmd in c.discardCommands(repo: repo) {
            let r = runGitCode(cmd.dir, cmd.args, locks: true)
            if r.code != 0 {
                errors.append("\(c.path): " + r.out.trimmingCharacters(in: .whitespacesAndNewlines))
                break
            }
        }
    }
    return errors.joined(separator: "\n")
}

@MainActor
final class GitStatusStore: ObservableObject {
    static let shared = GitStatusStore()
    @Published private(set) var summaries: [String: GitStatusSummary] = [:]
    private var inFlight: Set<String> = []

    func summary(_ path: String) -> GitStatusSummary? { summaries[path] }

    /// Refreshes if the cached value is older than `maxAge` seconds.
    func refresh(_ path: String, maxAge: TimeInterval = 20) {
        if let s = summaries[path], Date().timeIntervalSince(s.checkedAt) < maxAge { return }
        guard !inFlight.contains(path) else { return }
        inFlight.insert(path)
        Task.detached(priority: .utility) {
            let text = runGit(path, ["status", "--porcelain=v1", "-b"])
            let s = GitStatusSummary.parse(text)
            await MainActor.run {
                self.summaries[path] = s
                self.inFlight.remove(path)
            }
        }
    }
}

/// Pill beside a service name: "3 changed", "↑2", or a quiet "clean". Click → full `git status`.
struct GitStatusBadge: View {
    let path: String
    @ObservedObject private var git = GitStatusStore.shared
    @State private var showing = false
    @MainActor private static var debugOpened = false

    var body: some View {
        HStack(spacing: 0) {   // a real view even before the first result, so .task runs
            if let s = git.summary(path) {
                Button { showing = true } label: { label(s) }
                    .buttonStyle(.plain)
                    .help(help(s))
            } else {
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .task(id: path) {
            while !Task.isCancelled {
                git.refresh(path)
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .sheet(isPresented: $showing) { GitStatusSheet(path: path) }
        .onAppear {   // debug snapshots: DEVDECK_SNAPSHOT_SHEET=git opens the first badge's sheet
            if ProcessInfo.processInfo.environment["DEVDECK_SNAPSHOT_SHEET"] == "git", !Self.debugOpened {
                Self.debugOpened = true; showing = true
            }
        }
    }

    @ViewBuilder private func label(_ s: GitStatusSummary) -> some View {
        HStack(spacing: 4) {
            if s.conflicts > 0 {
                TagPill(text: "\(s.conflicts) conflict\(s.conflicts == 1 ? "" : "s")", tag: .red)
            }
            if s.changed + s.untracked > 0 {
                TagPill(text: "\(s.changed + s.untracked) changed", tag: .orange)
            }
            if s.ahead > 0 { TagPill(text: "↑\(s.ahead)", tag: .blue) }
            if s.behind > 0 { TagPill(text: "↓\(s.behind)", tag: .grey) }
            if s.isClean && s.ahead == 0 && s.behind == 0 { TagPill(text: "clean", tag: .grey) }
        }
        .contentShape(Rectangle())
    }

    private func help(_ s: GitStatusSummary) -> String {
        var parts: [String] = []
        if s.changed > 0 { parts.append("\(s.changed) modified") }
        if s.untracked > 0 { parts.append("\(s.untracked) untracked") }
        if s.conflicts > 0 { parts.append("\(s.conflicts) conflicted") }
        if s.ahead > 0 { parts.append("\(s.ahead) to push") }
        if s.behind > 0 { parts.append("\(s.behind) to pull") }
        return (parts.isEmpty ? "Working tree clean" : parts.joined(separator: ", ")) + " — click for git status"
    }
}

/// `git status` for a checkout: every changed file with its state, and a way to throw changes away
/// (selected files or all of them, after a confirmation). The raw `git status` text is one tab away.
struct GitStatusSheet: View {
    let path: String
    @Environment(\.dismiss) private var dismiss
    @State private var changes: [GitChange] = []
    @State private var branch: String?
    @State private var raw = ""
    @State private var loading = true
    @State private var showRaw = false
    @State private var selection: Set<String> = []
    @State private var pendingDiscard: [GitChange]?
    @State private var discarding = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let error {
                HStack(alignment: .top, spacing: Space.s) {
                    StatusGlyph(kind: .partial, size: 8).padding(.top, 4)
                    Text(error).font(.dsSmall).foregroundStyle(Theme.ink).textSelection(.enabled)
                    Spacer()
                    Button { self.error = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(Theme.ink2)
                }
                .padding(Space.s).background(Tag.orange.fill, in: .rect(cornerRadius: Radius.tag))
                .padding(.horizontal, Space.l).padding(.bottom, Space.s)
            }
            Group {
                if showRaw { rawView } else { fileList }
            }
            .background(Theme.code, in: .rect(cornerRadius: Radius.tag))
            .padding(.horizontal, Space.l)
            footer
        }
        .frame(width: 720, height: 520)
        .background(Theme.menu)
        .onAppear { load() }
        .alert(discardTitle, isPresented: Binding(get: { pendingDiscard != nil }, set: { if !$0 { pendingDiscard = nil } }),
               presenting: pendingDiscard) { list in
            Button("Discard", role: .destructive) { discard(list) }
            Button("Cancel", role: .cancel) {}
        } message: { list in
            Text(discardMessage(list))
        }
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "arrow.triangle.branch").foregroundStyle(Theme.ink2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.xs) {
                    Text("git status").font(.dsSection).foregroundStyle(Theme.ink)
                    if let branch { TagPill(text: branch, tag: .blue) }
                }
                Text((path as NSString).abbreviatingWithTildeInPath).font(.dsMonoSmall).foregroundStyle(Theme.ink2)
                    .textSelection(.enabled)
            }
            Spacer()
            if loading || discarding { ProgressView().controlSize(.small) }
            Picker("", selection: $showRaw) {
                Text("Files").tag(false)
                Text("Raw").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 130)
        }
        .padding(Space.l)
    }

    private var rawView: some View {
        ScrollView {
            Text(verbatim: raw.isEmpty && !loading ? "(no output)" : raw)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.m)
        }
    }

    @ViewBuilder private var fileList: some View {
        if changes.isEmpty {
            VStack(spacing: Space.s) {
                Image(systemName: "checkmark.circle").font(.system(size: 22)).foregroundStyle(Theme.ink3)
                Text(loading ? "Loading…" : "Nothing to commit, working tree clean").font(.dsSmall).foregroundStyle(Theme.ink2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                HStack(spacing: Space.s) {
                    Toggle("", isOn: Binding(get: { selection.count == changes.count },
                                             set: { selection = $0 ? Set(changes.map(\.id)) : [] }))
                        .toggleStyle(.checkbox).labelsHidden()
                    Text("\(changes.count) changed file\(changes.count == 1 ? "" : "s")" + (selection.isEmpty ? "" : " · \(selection.count) selected"))
                        .font(.dsSmall.weight(.medium)).foregroundStyle(Theme.ink2)
                    Spacer()
                    let pkgs = changes.filter(\.isPackage)
                    if !pkgs.isEmpty {
                        Button("Select package files (\(pkgs.count))") { selection = Set(pkgs.map(\.id)) }.buttonStyle(.dsPlain)
                    }
                    let subs = changes.filter(\.isSubmodule)
                    if !subs.isEmpty {
                        Button("Select submodules (\(subs.count))") { selection = Set(subs.map(\.id)) }.buttonStyle(.dsPlain)
                    }
                }
                .padding(.horizontal, Space.m).frame(height: 30)
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(changes) { c in
                            GitChangeRow(change: c, selected: selection.contains(c.id),
                                         toggle: { if selection.contains(c.id) { selection.remove(c.id) } else { selection.insert(c.id) } },
                                         discard: { pendingDiscard = [c] },
                                         open: { openInEditor((path as NSString).appendingPathComponent(c.path)) })
                            Divider().opacity(0.5)
                        }
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: Space.s) {
            Button("Refresh") { load() }.buttonStyle(DSButtonStyle(kind: .secondary))
                .keyboardShortcut("r")
            Button("Copy") { copy(showRaw ? raw : changes.map { "\($0.letter) \($0.path)" }.joined(separator: "\n")) }
                .buttonStyle(DSButtonStyle(kind: .secondary))
            Button("Open in VS Code") { openInEditor(path) }.buttonStyle(DSButtonStyle(kind: .secondary))
            Spacer()
            let picked = changes.filter { selection.contains($0.id) }
            Button(picked.isEmpty ? "Discard All…" : "Discard \(picked.count) Selected…") {
                pendingDiscard = picked.isEmpty ? changes : picked
            }
            .buttonStyle(DSButtonStyle(kind: .destructive))
            .disabled(changes.isEmpty || discarding)
            .help("Throws the changes away: restores tracked files to the last commit and deletes untracked ones. Ignored files stay.")
            Button("Close") { dismiss() }.buttonStyle(DSButtonStyle(kind: .primary))
                .keyboardShortcut(.cancelAction)
        }
        .padding(Space.l)
    }

    // MARK: Discard

    private var discardTitle: String {
        let n = pendingDiscard?.count ?? 0
        return n == changes.count && n > 1 ? "Discard all \(n) changes?" : "Discard \(n) change\(n == 1 ? "" : "s")?"
    }

    private func discardMessage(_ list: [GitChange]) -> String {
        let shown = list.prefix(12).map { "• \($0.letter)  \($0.path)\($0.isSubmodule ? " (submodule)" : "")" }.joined(separator: "\n")
        let more = list.count > 12 ? "\n… and \(list.count - 12) more" : ""
        let deletes = list.filter { $0.kind == .untracked || $0.kind == .added }.count
        var text = shown + more + "\n\nTracked files go back to the last commit"
        text += deletes > 0 ? "; \(deletes) new file\(deletes == 1 ? " is" : "s are") deleted from disk." : "."
        if list.contains(where: \.isSubmodule) { text += " Submodules are reset to the commit this repo records." }
        return text + " This can't be undone."
    }

    private func discard(_ list: [GitChange]) {
        discarding = true
        let p = path
        Task.detached(priority: .userInitiated) {
            let failed = discardGitChanges(p, list)
            await MainActor.run {
                discarding = false
                selection = []
                error = failed.isEmpty ? nil : failed
                load()
            }
        }
    }

    private func load() {
        loading = true
        let p = path
        Task.detached(priority: .userInitiated) {
            let v2 = runGit(p, ["status", "--porcelain=v2", "-z", "-b"])
            let text = runGit(p, ["-c", "color.ui=never", "status"])
            await MainActor.run {
                changes = GitChange.parse(v2)
                branch = GitChange.branch(v2)
                raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
                selection = selection.intersection(changes.map(\.id))
                loading = false
                GitStatusStore.shared.refresh(p, maxAge: 0)
            }
        }
    }
}

/// One file in the git status sheet: checkbox, state letter, path, package/submodule/staged tags,
/// and Open / Discard on the right.
private struct GitChangeRow: View {
    let change: GitChange
    let selected: Bool
    let toggle: () -> Void
    let discard: () -> Void
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: Space.s) {
            Toggle("", isOn: Binding(get: { selected }, set: { _ in toggle() })).toggleStyle(.checkbox).labelsHidden()
            Text(change.letter)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(tag.ink)
                .frame(width: 18, height: 18)
                .background(tag.fill, in: .rect(cornerRadius: Radius.tag))
                .help(change.kind.rawValue.capitalized)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: change.path).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink)
                    .lineLimit(1).truncationMode(.middle)
                if let o = change.origPath {
                    Text(verbatim: "from \(o)").font(.dsMonoSmall).foregroundStyle(Theme.ink3).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: Space.s)
            if change.isSubmodule { TagPill(text: "submodule", tag: .purple) }
            if change.isPackage { TagPill(text: "package", tag: .yellow) }
            if change.staged { TagPill(text: "staged", tag: .green) }
            HStack(spacing: 2) {
                Button(action: open) { Image(systemName: "arrow.up.forward.square") }
                    .help("Open in VS Code")
                Button(action: discard) { Image(systemName: "trash") }
                    .help("Discard this change")
            }
            .buttonStyle(.borderless).foregroundStyle(Theme.ink2)
            .opacity(hover ? 1 : 0.35)
        }
        .padding(.horizontal, Space.m).frame(height: change.origPath == nil ? 30 : 40)
        .background(selected ? Theme.sel : (hover ? Theme.hover : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .onHover { hover = $0 }
        .contextMenu {
            Button("Open in VS Code", action: open)
            Button("Copy Path") { copy(change.path) }
            Divider()
            Button("Discard Change…", role: .destructive, action: discard)
        }
    }

    private var tag: Tag {
        switch change.kind {
        case .modified, .typeChange: .orange
        case .added, .untracked: .green
        case .deleted, .conflict: .red
        case .renamed: .blue
        }
    }
}
