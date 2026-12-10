# DevDeck: notes for Claude

DevDeck is a native macOS (14+) SwiftUI app that runs the SurveySparrow dev stack: tmux-backed dev services, the app-v1 Docker stack, daily AWS keys, and a UI over the internal `hatch` CLI. Setup and user docs are in [README.md](README.md); this file is for working on the code. More than one person contributes, so keep this file current when you learn something non-obvious.

## Build, run, verify

```bash
swift build                   # fast compile check (debug); fix all errors and new warnings
scripts/build-app.sh          # release build → build/DevDeck.app (ad-hoc signed)
make install                  # build + copy to /Applications + link ~/.config/devdeck/actions → ./actions
make run                      # swift run with your terminal's env (not the launchd env the real app gets)
```

- SwiftPM only, no dependencies, Swift 5 language mode (`Package.swift`), macOS 14 target. Don't add packages without asking.
- There is no test target. Verify UI changes with screenshots (below) and logic with fake actions — follow [docs/verifying-changes.md](docs/verifying-changes.md) before saying a change works, and say plainly what you could not verify.
- `swift build` must stay warning-free in files you touch. A common one: a `static let` on a `@MainActor` class used from a nonisolated context needs `nonisolated static let`.

### Screenshots without Screen Recording permission

The app can render its own window to a PNG. Run the built binary directly (not `open`), with a timeout:

```bash
DEVDECK_SNAPSHOT=/tmp/shot.png DEVDECK_SNAPSHOT_SELECT=<sidebar id> DEVDECK_SNAPSHOT_DELAY=8 \
  timeout 20 build/DevDeck.app/Contents/MacOS/DevDeck -ApplePersistenceIgnoreState YES 2>&1 | grep 'snapshot: \['
```

- The stderr line `snapshot: ["<window title> WxH …"` names the captured page. If the first entry is `Item-0 35x33` and no PNG appears, the main window didn't open: you forgot `-ApplePersistenceIgnoreState YES` (the app restores the user's closed window state).
- The **sidebar renders blank** in snapshots. Check sidebar logic through the Overview or detail pages, or ask the user to look.
- Sidebar ids: `__overview`, a view id from `actions/views.json` (`appv1`, `appv1-wt2`, `eui-wt1`, …), a standalone action folder name (`org-stack`), `hatch:home`, `hatch:squad`, `hatch:staging`, `hatch:workspaces`, `hatch:account`, `hatch:ticket:SSE-123`.
- `DEVDECK_SNAPSHOT_RUN=<action id>/<command id>` triggers a command 3 s after launch. Action ids inside a view are `<view id>/<folder>`, e.g. `appv1/svc-app-server`.
- `DEVDECK_ACTIONS_DIR=<dir>` replaces the whole actions folder. Use it with a scratch folder of fake actions to test start/stop, status and logs **without touching real services** (step by step in [docs/verifying-changes.md](docs/verifying-changes.md)).
- Hatch pages make real (read-only) `hatch` calls when opened; allow ~10 s delay for `status`.

### Relaunching the user's running DevDeck

Only when asked or clearly expected after a build, and never while it's running commands:

```bash
P=$(pgrep -x DevDeck); pgrep -P $P -lf | grep -v 'status\|summary\|tail '   # anything left = busy, don't quit
osascript -e 'quit app id "local.devdeck"'; sleep 2; open build/DevDeck.app       # retry open once on error -600
```

Dev services live in tmux, so quitting DevDeck doesn't stop them; running Hatch jobs and one-off commands (install, migrate, deploy) would be killed.

## Safety rules (shared environment)

- **Never start, stop or restart the user's real services** (tmux session `ss`, the Org stack) to test something. Use fake actions via `DEVDECK_ACTIONS_DIR`, or a separate tmux server (`TMUX_BIN` wrapper using `tmux -S <scratch socket>`, `SVC_SESSION=test`).
- **Hatch:** read commands (`status`, `repos`, `deploy --targets`, `clean --dry-run`, `whoami`, `flock review`) are fine. Never run anything that changes shared state yourself: `start`, `pr --push`, `squad-merge`, `sync`, `deploy`, `instance-on`, `release-merge`, `clean --yes`, `flock start`, `flock recheck` (spends a Flock review), `doc check`. Dry runs that hit shared systems also need the user's go-ahead. `flock review --target … --yes` **retargets PRs** — it is not read-only.
- **Secrets:** never print or read `~/.config/devdeck/secrets/aws.env` or `~/.config/surveysparrow/hatch.json` (holds a token). AWS keys must never go on a command line or into DevDeck's env (see `actions/_aws/fetch-keys.sh` and `svc.sh set-env`).
- The repo is **public**. Don't commit secrets, tokens, personal data, or new internal URLs/hostnames beyond what's already here.

## Architecture

```
DevDeckApp.swift      @main: Window("main") + MenuBarExtra; AppDelegate (snapshot hook, quit confirm,
                      stays alive when the window closes); bootstrapOnce
ShellEnvironment      captures `$SHELL -ilc 'env -0'` once in the background (15 s timeout) → envReady
ProcessSpawner        posix_spawn in a new process group, stdout/stderr pipes, terminateGroup(grace:)
ActionModel           action.json (ActionManifest/CommandSpec) and views.json (ViewSpec) loaders.
                      Decoded as JSON5 (comments, trailing commas allowed)
ActionStore           @MainActor ObservableObject: actions, views, runs, probes, pending, log tabs,
                      triggers, status probes, hotkeys. Owns `hatch: HatchStore`
  CommandRun          one command execution: state, lines (batched via LogInbox), handle
Views / Sidebar       main split view, detail routing, menu bar panel, sidebar sections
OverviewView          Overview page (needs attention, all services, tasks, tools)
CheckoutView          a view's page: ServiceRow (status pill, ActionBar, branch label, folder button)
LogPane               tabbed log (per service + per task), hidden by default
Theme                 Tag colors, StatusBadge/StatusGlyph, IconButton, badge titles
Hatch*                Hatch section: models (decodable --json), store (runs hatch, jobs, lazy
                      loading), views (pages), sheets (dry-run-gated confirms)
actions/              the buttons. _tmux/svc.sh (tmux services) and _aws/fetch-keys.sh are shared helpers;
                      folders without action.json are ignored by the loader
```

### Actions and views

- An **action** is a folder with `action.json` (see README › Action format). A **view** (`actions/views.json`) bundles actions bound to one checkout via `env` (`APPV1_DIR`, `EUI_FE_DIR`, …); `ActionDef.inView` makes a copy with id `<view>/<folder>`, `baseID`, `viewID`, `contextEnv`. Bundled actions don't appear standalone.
- Manifest flags: `hidden` (not loaded at all), `sidebar: false` (loaded, no sidebar page; e.g. `dev-services`, whose commands back Overview's Start All / Stop All), `more` (command goes in the ⋯ menu), `follow` (log tail), `starts` (controls the service's process, so it's blocked while it runs from another checkout; defaults to true for `start`/`stop`), `input` (text → 0600 temp file in `$DEVDECK_INPUT_FILE`), `interactiveShell` (`$SHELL -ilc`, for `.nvmrc`), `confirm`.
- **Status probe contract:** exit 0 running, 1 stopped, 2 partial, other error; first stdout line = detail. For svc services line 2 may be `checkout=<path>` (which checkout is live → `.elsewhere` on the other view).
- **`partial` means two things.** For a stack (Org stack) it's "some containers down" and Start must stay enabled; for a single tmux service it's "running, but AWS keys expired" and Start is blocked (those have a `restart` command). See `blockReason` in CheckoutView.
- Only one checkout of a service runs at a time: `blockedStartReason` / `otherCheckoutView`.

### Runs, followers and pending state

- One non-follower command per action at a time (`isBusy`). Followers (`follow: true`: Start and Logs of svc services) tail a log and don't block; a new follower replaces the old one.
- svc **Start is a follower** (`svc.sh start` ends in `exec tail -F`), so its run never "finishes". That's why `ActionStore.pending` exists: set in `trigger` for start/stop/restart-like commands on actions with a status probe, cleared in `settlePending` when the probe confirms (restart waits to see it go down, or 20 s), on non-zero exit, or after 90 s. `isBusy` includes pending; Stop may interrupt a pending start. UI: spinner in row play buttons, `Starting…`/`Stopping…` on the StatusBadge.
- `startFastProbing` re-probes every 3 s while busy.

### Logs: performance rule

Services can print thousands of lines a second (app-server prints a Redis error loop when the Org stack is down). Output goes spawner thread → `LogInbox.add` (split, strip ANSI, keep last `\r` frame, cap backlog) → one main-thread `drain` per ~100 ms → a **single** mutation of `lines` (max 10 000). Never append to a `@Published` array per line or hop to the main actor per chunk: each mutation copies the array SwiftUI holds and it hung the app before (hang report showed `CommandRun.append` → `Array.replaceSubrange`). Use `run.receive(data, isError:)` from spawner callbacks.

### Hatch integration

- Always `hatch … --json` with `HATCH_NO_SPINNER=1 NO_COLOR=1`. Success JSON on stdout; errors on stderr as `{"error":{code,message,details},"exit_code"}` (spinner noise may precede it; see `lastJSONObject`). Exit 2 = invalid input / `confirmation_required` / partial, 1 = failure.
- Models in `HatchModels.swift` are all-optional `Decodable` so CLI additions don't break decoding. A wrong type fails the whole decode: when adding fields, check a real `--json` payload first and skip fields whose type varies.
- **Launch preload, then per-page staleness.** Launch does local discovery (`discoverTickets`: `~/work/*/.hatch-workspace.json` manifests, the branch of every git worktree of each checkout's repo via `GitInfo.worktrees` (reads `.git/worktrees/*` files, no `git` process), manually added keys), then once the shell env is ready `HatchStore.preload()` runs read-only calls in the background: `hatch status` per ticket, then each squad line it found, the account, and staging targets (disk-cached 24 h in `~/Library/Caches/DevDeck/hatch`). Pages load in `.task` via `loadTicket/loadSquad/loadClean/loadAccount/loadTargets`, skipped if fetched < 10 min ago (`staleAfter`). Refresh buttons pass `force: true`. After a job, refresh only what it touched. No timers or polling: keep calls to launch, page opens and explicit refreshes.
- Mutating commands run only from a sheet/alert confirm via `hatch.startJob` (job tab in the log, Running sidebar section, notification). Sheets that support it require a passing dry run matching the current inputs before Confirm enables.
- Flock: `flock start KEY [--repo r]` and `flock recheck KEY [--repo r]` spend reviews → confirm alert (`FlockAsk`). `flock recheck --pr owner/repo#N` is free (re-evaluates the check). `PullRequest.flockBehindHead` (reviewed_sha ≠ head_sha) drives the "new commits since review" warning and the pipeline's "Re-verify Flock" next step.
- `docs/hatch-ui.md` is the inventory of hatch commands and what the UI covers or deliberately leaves out.

### tmux services (`actions/_tmux/svc.sh`)

- Session `ss` (`SVC_SESSION`), one window per service (`SVC_NAME` in `service.env`), command typed into an interactive zsh so `.nvmrc` applies, output mirrored with `pipe-pane` to `~/.cache/devdeck/logs/<name>.log`.
- `start` always follows the log (`exec tail`); only `start-all` passes `nofollow`. Starts are serialized per service with a `mkdir` lock (released before `exec`), and window creation tolerates a session created concurrently ("duplicate session").
- Running = the pane's foreground command isn't a bare shell.

## SwiftUI/AppKit gotchas found the hard way

- **Sidebar selection jumps** when rows change (NSTableView keeps the selected index). `Sidebar.swift` uses a mapped binding that only accepts changes when `NSApp.currentEvent` is a mouse/key event, and maps ticket pages to `hatch:home`. Don't add rows that appear/disappear above the selection without testing this.
- **ControlGroup segments draw only SF Symbols or plain text** — a `ProgressView` label doesn't render (show progress on the status pill), and a `Label`'s symbol shows even with `.labelStyle(.titleOnly)`, so text segments need a bare `Text`. Row buttons: start/stop/restart are icons, every other command shows its title (`ActionBar.symbolOnly`).
- **All detail-pane text is selectable**: `MainView` sets `.textSelection(.enabled)` on the detail column (not the sidebar). Selectable text swallows clicks, so every tap-to-open row adds `.textSelection(.disabled)` before its `.onTapGesture`; do the same for new clickable rows.
- `Text("#\(n)")` formats numbers with grouping (`#5,589`); use `Text(verbatim:)` for ids, PR numbers, shas.
- Tooltips don't show on disabled controls: use `.tooltip(_:disabled:)` from Views.swift, **except inside a ControlGroup**, where its overlay renders as an extra blank segment (use `.help` + `.disabled` there).
- `IconButton` uses `.buttonStyle(.accessoryBarAction)` for native hover/pressed feedback; prefer native styles over custom ones.
- zsh: `$var` doesn't word-split; use `${=var}`.
- Commands run as `/bin/zsh -c` with the captured env, not an interactive shell: shell functions (`nvm use`) need `interactiveShell: true`.

## Conventions

- Keep the UI native macOS: system controls, SF Symbols, `Theme` colors/tags. The Hatch pages follow a Claude Design canvas (see `docs/hatch-ui.md`).
- Small, focused changes; match the surrounding style (terse doc comments explaining *why*).
- User-visible text: short, plain, sentence case; buttons say what they do.
- When behaviour changes, update README.md (user docs) and this file (developer memory) in the same change.
- Commits: imperative summary line, body for the why. Don't commit `build/`, `.build/`, `.DS_Store`, `node_modules/` (all gitignored).
