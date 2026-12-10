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
nonisolated func runGit(_ dir: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    p.arguments = ["--no-optional-locks", "-C", dir] + args
    var env = ProcessInfo.processInfo.environment
    env["GIT_TERMINAL_PROMPT"] = "0"
    p.environment = env
    let out = Pipe()
    p.standardOutput = out
    p.standardError = out
    do { try p.run() } catch { return "git failed: \(error.localizedDescription)" }
    let data = out.fileHandleForReading.readDataToEndOfFile()   // read before waiting so big output can't block
    p.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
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

/// Read-only `git status` output for a checkout.
struct GitStatusSheet: View {
    let path: String
    @Environment(\.dismiss) private var dismiss
    @State private var output = ""
    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s) {
                Image(systemName: "arrow.triangle.branch").foregroundStyle(Theme.ink2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("git status").font(.dsSection).foregroundStyle(Theme.ink)
                    Text((path as NSString).abbreviatingWithTildeInPath).font(.dsMonoSmall).foregroundStyle(Theme.ink2)
                        .textSelection(.enabled)
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
            }
            .padding(Space.l)

            ScrollView {
                Text(verbatim: output.isEmpty && !loading ? "(no output)" : output)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.m)
            }
            .background(Theme.code, in: .rect(cornerRadius: Radius.tag))
            .padding(.horizontal, Space.l)

            HStack(spacing: Space.s) {
                Button("Refresh") { load() }.buttonStyle(DSButtonStyle(kind: .secondary))
                    .keyboardShortcut("r")
                Button("Copy") { copy(output) }.buttonStyle(DSButtonStyle(kind: .secondary))
                Button("Open in VS Code") { openInEditor(path) }.buttonStyle(DSButtonStyle(kind: .secondary))
                Spacer()
                Button("Close") { dismiss() }.buttonStyle(DSButtonStyle(kind: .primary))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(Space.l)
        }
        .frame(width: 640, height: 460)
        .background(Theme.menu)
        .onAppear { load() }
    }

    private func load() {
        loading = true
        let p = path
        Task.detached(priority: .userInitiated) {
            let text = runGit(p, ["-c", "color.ui=never", "status"])
            await MainActor.run {
                output = text.trimmingCharacters(in: .whitespacesAndNewlines)
                loading = false
                GitStatusStore.shared.refresh(p, maxAge: 0)
            }
        }
    }
}
