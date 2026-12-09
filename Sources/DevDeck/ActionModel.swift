import Foundation

/// One `action.json` = one card in the UI. See README for the format.
struct ActionManifest: Decodable {
    var name: String
    /// Keep the folder but don't show it in the app.
    var hidden: Bool?
    /// false: loaded (other screens can use its commands) but no sidebar page.
    var sidebar: Bool?
    /// Sidebar divider groups: a line is drawn where this changes (default: `group`).
    var section: String?
    var description: String?
    var group: String?
    var order: Int?
    var icon: String?
    var cwd: String?
    /// The code checkout this action works on ("$APPV1_DIR", "${X:-~/default}"): the row's folder button opens it in VS Code.
    var repo: String?
    var env: [String: String]?
    var status: StatusProbe?
    var commands: [CommandSpec]

    struct StatusProbe: Decodable {
        var run: String
        var intervalSeconds: Double?
        var cwd: String?
    }

    struct CommandSpec: Decodable {
        var id: String
        var title: String
        var icon: String?
        var run: String
        var cwd: String?
        var env: [String: String]?
        var shortcut: String?
        var confirm: String?
        /// Run via `$SHELL -ilc` instead of the captured env + `zsh -c` (needed for shell
        /// functions like `nvm use`, or per-directory .nvmrc hooks). Slower.
        var interactiveShell: Bool?
        var role: String?   // "destructive" tints the button red
        /// Long-running log follower (e.g. `tail -F`): doesn't block the action's other buttons,
        /// is cancelled automatically when another command of the action starts, and doesn't
        /// count as "busy" for the menu bar icon / quit prompt.
        var follow: Bool?
        /// Put this command in the "⋯" overflow menu instead of the button row.
        var more: Bool?
        /// Starts/restarts the service (default: only id "start"). Gated to the live checkout tab.
        var starts: Bool?
        /// Ask for pasted text before running. It's written to a 0600 temp file whose path is in
        /// $DEVDECK_INPUT_FILE; the file is deleted when the command exits. Never put in argv/env.
        var input: InputSpec?
    }

    struct InputSpec: Decodable {
        var prompt: String
        var placeholder: String?
    }
}

struct ActionDef: Identifiable {
    let id: String            // folder name, or "<view>/<folder>" for a view's context copy
    let directory: URL
    let manifest: ActionManifest
    /// Folder name (DEVDECK_ACTION_ID); same as `id` unless this is a view context.
    var baseID: String
    /// Set for an action shown inside a view (views.json): that view's id and env.
    var viewID: String? = nil
    var contextEnv: [String: String] = [:]

    init(id: String, directory: URL, manifest: ActionManifest) {
        self.id = id
        self.directory = directory
        self.manifest = manifest
        self.baseID = id
    }

    /// Copy of this action bound to a view's env.
    func inView(_ view: ViewSpec) -> ActionDef {
        var copy = ActionDef(id: "\(view.id)/\(id)", directory: directory, manifest: manifest)
        copy.baseID = id
        copy.viewID = view.id
        copy.contextEnv = view.env
        return copy
    }

    /// Checkout dirs this context is bound to (its view env values, ~ expanded).
    var contextDirs: [String] { contextEnv.values.map { ($0 as NSString).expandingTildeInPath } }

    /// `repo` with $VAR / ${VAR:-default} expanded from the view env, the manifest env and the process env.
    var repoPath: String? {
        guard let raw = manifest.repo, !raw.isEmpty else { return nil }
        let env = ProcessInfo.processInfo.environment.merging(manifest.env ?? [:]) { $1 }.merging(contextEnv) { $1 }
        let pattern = try! NSRegularExpression(pattern: #"\$\{(\w+)(?::-([^}]*))?\}|\$(\w+)"#)
        var out = raw
        for m in pattern.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)).reversed() {
            let name = Range(m.range(at: 1), in: raw).map { String(raw[$0]) } ?? Range(m.range(at: 3), in: raw).map { String(raw[$0]) } ?? ""
            let fallback = Range(m.range(at: 2), in: raw).map { String(raw[$0]) } ?? ""
            let value = env[name].flatMap { $0.isEmpty ? nil : $0 } ?? fallback
            out.replaceSubrange(Range(m.range, in: out)!, with: value)
        }
        return resolveDirectory(out)
    }

    var name: String { manifest.name }
    var group: String { manifest.group ?? "Actions" }

    func command(_ commandID: String) -> ActionManifest.CommandSpec? {
        manifest.commands.first { $0.id == commandID }
    }

    /// `~` expanded; relative paths resolved against the action folder.
    func resolveDirectory(_ path: String?) -> String {
        guard let path, !path.isEmpty else { return directory.path }
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return expanded }
        return directory.appendingPathComponent(expanded).standardizedFileURL.path
    }
}

struct LoadError: Identifiable {
    let id = UUID()
    let path: String
    let message: String
}

enum ActionLoader {
    static let defaultsKey = "actionsDirectory"

    static var actionsDirectory: URL {
        if let env = ProcessInfo.processInfo.environment["DEVDECK_ACTIONS_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: (env as NSString).expandingTildeInPath)
        }
        if let stored = UserDefaults.standard.string(forKey: defaultsKey), !stored.isEmpty {
            return URL(fileURLWithPath: stored)
        }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".config/devdeck/actions")
    }

    static func load() -> (actions: [ActionDef], errors: [LoadError]) {
        let root = actionsDirectory.resolvingSymlinksInPath()
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return ([], [LoadError(path: root.path, message: "Actions folder not found")])
        }
        var actions: [ActionDef] = []
        var errors: [LoadError] = []
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true   // comments + trailing commas allowed in action.json
        for dir in entries where (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let file = dir.appendingPathComponent("action.json")
            guard fm.fileExists(atPath: file.path) else { continue }
            do {
                let manifest = try decoder.decode(ActionManifest.self, from: Data(contentsOf: file))
                if manifest.hidden != true {
                    actions.append(ActionDef(id: dir.lastPathComponent, directory: dir, manifest: manifest))
                }
            } catch {
                errors.append(LoadError(path: file.path, message: describe(error)))
            }
        }
        // Groups ordered by their lowest `order`, then name; actions by order, then name.
        var groupRank: [String: Int] = [:]
        for a in actions { groupRank[a.group] = min(groupRank[a.group] ?? Int.max, a.manifest.order ?? 100) }
        actions.sort {
            (groupRank[$0.group]!, $0.group, $0.manifest.order ?? 100, $0.name)
                < (groupRank[$1.group]!, $1.group, $1.manifest.order ?? 100, $1.name)
        }
        return (actions, errors)
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case let DecodingError.keyNotFound(key, ctx):
            return "Missing \"\(key.stringValue)\" at \(ctx.codingPath.map(\.stringValue).joined(separator: "."))"
        case let DecodingError.typeMismatch(_, ctx), let DecodingError.valueNotFound(_, ctx):
            return "\(ctx.debugDescription) at \(ctx.codingPath.map(\.stringValue).joined(separator: "."))"
        case let DecodingError.dataCorrupted(ctx):
            return ctx.underlyingError?.localizedDescription ?? ctx.debugDescription
        default:
            return error.localizedDescription
        }
    }
}

/// `views.json` in the actions folder: sidebar items that bundle several actions (e.g. client +
/// server) bound to one checkout via `env`. Bundled actions aren't listed on their own.
struct ViewSpec: Decodable, Identifiable {
    var id: String
    var title: String
    /// Sidebar divider group (default: its action list, so checkouts of the same pair stay together).
    var section: String?
    var icon: String?
    /// Sidebar heading this checkout sits under ("app-v1") and its short label there ("main").
    var group: String?
    var label: String?
    var actions: [String]
    var env: [String: String]

    var sidebarGroup: String { group ?? title }
    var shortTitle: String { label ?? title }
}

enum ViewLoader {
    private struct File: Decodable { var views: [ViewSpec] }

    static func load() -> ([ViewSpec], LoadError?) {
        let file = ActionLoader.actionsDirectory.resolvingSymlinksInPath().appendingPathComponent("views.json")
        guard let data = try? Data(contentsOf: file) else { return ([], nil) }
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        do {
            return (try decoder.decode(File.self, from: data).views, nil)
        } catch {
            return ([], LoadError(path: file.path, message: error.localizedDescription))
        }
    }
}
