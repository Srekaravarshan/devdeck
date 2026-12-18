# DevDeck: notes for Claude

DevDeck is a native macOS (14+) SwiftUI app that runs the SurveySparrow dev stack: tmux-backed dev services, the app-v1 Docker stack, daily AWS keys, and a UI over the internal `hatch` CLI. Setup and user docs are in [README.md](README.md); this file is for working on the code. More than one person contributes, so keep this file current when you learn something non-obvious.

## Build, run, verify

```bash
swift build                   # fast compile check (debug); fix all errors and new warnings
scripts/build-app.sh          # release build → build/DevDeckBuild.app (ad-hoc signed)
make install                  # build + copy to /Applications + link ~/.config/devdeck/actions → ./actions
make run                      # swift run with your terminal's env (not the launchd env the real app gets)
```

- SwiftPM only, no dependencies, Swift 5 language mode (`Package.swift`), macOS 14 target. Don't add packages without asking.
- **Don't take screenshots** (no `DEVDECK_SNAPSHOT` runs): they cost too many tokens, and the user tests the UI by eye. Verify with a clean build and automated tests (`swift test`, Swift Testing in `Tests/DevDeckTests`) for logic, and say plainly what you could not verify so the user can check it. The snapshot variables below stay documented for the user's own use.
- `swift build` must stay warning-free in files you touch. A common one: a `static let` on a `@MainActor` class used from a nonisolated context needs `nonisolated static let`.

### Screenshots without Screen Recording permission

The app can render its own window to a PNG. Run the built binary directly (not `open`), with a timeout:

```bash
DEVDECK_SNAPSHOT=/tmp/shot.png DEVDECK_SNAPSHOT_SELECT=<sidebar id> DEVDECK_SNAPSHOT_DELAY=8 \
  timeout 20 build/DevDeckBuild.app/Contents/MacOS/DevDeck -ApplePersistenceIgnoreState YES 2>&1 | grep 'snapshot: \['
```

- The stderr line `snapshot: ["<window title> WxH …"` names the captured page. If the first entry is `Item-0 35x33` and no PNG appears, the main window didn't open: you forgot `-ApplePersistenceIgnoreState YES` (the app restores the user's closed window state).
- The **sidebar renders blank** in snapshots. Check sidebar logic through the Overview or detail pages, or ask the user to look.
- Sidebar ids: `__overview`, a view id from `actions/views.json` (`appv1`, `appv1-wt2`, `eui-wt1`, …), a standalone action folder name (`org-stack`), `hatch:home`, `hatch:squad`, `hatch:staging`, `hatch:workspaces`, `hatch:account`, `hatch:ticket:SSE-123`, `desk:releases`, `desk:work`, `desk:todos`, `desk:backlog`, `desk:bugs`.
- `DEVDECK_SNAPSHOT_RUN=<action id>/<command id>` triggers a command 3 s after launch. Action ids inside a view are `<view id>/<folder>`, e.g. `appv1/svc-app-server`.
- `DEVDECK_SNAPSHOT_SIZE=1440x900` resizes the window before the shot (check tables at a normal width).
- `DEVDECK_SNAPSHOT_APPEARANCE=light|dark` forces the look for the shot. `DEVDECK_SNAPSHOT_SELECT=debug:components` opens the hidden component sheet (`ComponentsGallery.swift`); `DEVDECK_GALLERY_SKIP=<n>` hides its first n sections so later ones fit in one shot.
- `DEVDECK_ACTIONS_DIR=<dir>` replaces the whole actions folder. Use it with a scratch folder of fake actions to test start/stop, status and logs **without touching real services** (step by step in [docs/verifying-changes.md](docs/verifying-changes.md)).
- Hatch pages make real (read-only) `hatch` calls when opened; allow ~10 s delay for `status`.

### Relaunching the user's running DevDeck

**Rule: after every change, commit, push, install and reopen, without asking.** The user's DevDeck is `/Applications/DevDeck.app`; finish every task with `scripts/build-app.sh --install`, then quit and reopen it and confirm the new start time. Never while it's running commands (then tell the user instead):

```bash
P=$(pgrep -f /Applications/DevDeck.app/Contents/MacOS/DevDeck); pgrep -P $P -lf | grep -v 'status\|summary\|tail '   # anything left = busy, don't quit
osascript -e 'tell application "/Applications/DevDeck.app" to quit'; sleep 2; open /Applications/DevDeck.app   # retry open once on error -600
```

Dev services live in tmux, so quitting DevDeck doesn't stop them; running Hatch jobs and one-off commands (install, migrate, deploy) would be killed.

## Safety rules (shared environment)

- **Never start, stop or restart the user's real services** (tmux session `ss`, the Org stack) to test something. Use fake actions via `DEVDECK_ACTIONS_DIR`, or a separate tmux server (`TMUX_BIN` wrapper using `tmux -S <scratch socket>`, `SVC_SESSION=test`).
- **Hatch:** read commands (`status`, `repos`, `deploy --targets`, `clean --dry-run`, `whoami`, `flock review`) are fine. Never run anything that changes shared state yourself: `start`, `pr --push`, `squad-merge`, `sync`, `deploy`, `instance-on`, `release-merge`, `clean --yes`, `flock start`, `flock recheck` (spends a Flock review), `doc check`. Dry runs that hit shared systems also need the user's go-ahead. `flock review --target … --yes` **retargets PRs** — it is not read-only.
- **Desk file:** any non-snapshot launch of a build (`make run`, the .app) now syncs into the real `~/.config/devdeck/cutoff-desk.json` unless `DEVDECK_DESK_FILE` points elsewhere; test with `DEVDECK_SYNC_ONCE` and test files.
- **Secrets:** never print or read `~/.config/devdeck/secrets/aws.env` or `~/.config/surveysparrow/hatch.json` (holds a token). AWS keys must never go on a command line or into DevDeck's env (see `actions/_aws/fetch-keys.sh` and `svc.sh set-env`).
- The repo is **private** (it holds copyrighted theme art; don't make it public). Still don't commit secrets, tokens, personal data, or new internal URLs/hostnames beyond what's already here.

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
Views / Sidebar       main split view, detail routing, menu bar panel, icon rail + per-area sidebar list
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

### v2 design system (`Theme.swift`, `Components.swift`)

The redesign (Claude Design canvas "DevDeck redesign", page *DevDeck v2*; plan in `docs/redesign-build-plan.md`) is built from shared tokens and components. Use them for new UI instead of one-off styling:
- Tokens: `Theme.page/side/code/menu/sep/sep2/hover/sel/seg/accent/accentInk/accentBg/green/orange/blue/grey`, `Space`, `Radius`, `Metric`, `Font.ds*`.
- Components: `StateGlyph` (the five status shapes), `DSButtonStyle` (`.dsPrimary/.dsSecondary/.dsPlain`), `TagPill`, `JiraPill`, `PriorityMark`, `EffortMeter`, `FixStatePill`, `PRPill`, `RepoPill`, `PlateStage`/`PlateStagePill`, `PipelineStrip`, `FilterChip`, `ToggleChip`, `ValueMenu`, `FilterBarShell`, `ReleaseHeader`, `KanbanCard`, `ConfirmSheet` (+ `GateItem`), `JobTile`, `ErrorBanner`, `EmptyStateView`, `FreshnessLabel`, `DSCard`, `FlowRow`.
- **Every list page is a `DataTable`** (`DataTable.swift`): Bug pool, My plate (List), Backlog, Todos, My work, Workspaces, Done this month, the release page (`ReleaseRowModel`, one row per fix group; Squad PR = desk `prs`, Release PR = desk `releasePrs`). A tall header above a `DataTable` must be `.fixedSize(horizontal: false, vertical: true)` with the table `.frame(maxHeight: .infinity)`: when they overflow the window, the whole window draws blank in snapshots. The page passes rows (after its own filters), a `@TableColumnBuilder` columns function taking a `SortHeader` (numbered sort headers), `SortKey`s, a default sort and its `@AppStorage` key, search text, menus, and optional grouping (native table sections), side panel and empty state. The shell owns search, the 3-key sort, the footer count, Reset and no-match states. Put the columns in their own function: inline, the type checker gives up. `DEVDECK_SNAPSHOT_SEARCH=<text>` seeds the search for screenshots. Small tables inside detail pages (ticket repositories, squad detail, account) stay on `HatchTable`.
- **One ticket page**: `bugs:item:KEY` and `hatch:ticket:KEY` both render `TicketView` (HatchViews.swift), which embeds `PlatePanel` (PlateItemView.swift; the plate header, next step, repro, test cases, notes, setup, links, release gate, or an Add to Plate strip) above Hatch's sections. Both prefixes belong to the Work area, so the sidebar doesn't change when a ticket opens.
- Check visual changes against `debug:components` in light and dark.

### Bugs, plate, Home (`PlateStore.swift`, `BugsViews.swift`, `PlateItemView.swift`, `AreaPages.swift`)

- `PlateStore.shared` owns `~/Library/Application Support/DevDeck/plate.json` (`PlateEntry` list + `TriageEdit` per key + capacity), saved atomically on every edit and watched for outside changes (its own saves are ignored for 1 s). `DEVDECK_PLATE_FILE` points it at a test file: use that for screenshots, never the real one.
- **One source of truth: the desk file.** plate.json holds only local workflow state (stage, stageOverride, next step, notes, repro, setup checklist, cases, worktree, pickedAt, blocked/dropped/shipped, waitingOn, duplicateOf). Release membership (`DeskStore.release(of:)` / `PlateStore.release(of:)`), title, Jira status, PRs, branch and the testing record (effort, area, setup, fix note) are read from the desk and never copied to the plate. Moving a ticket between releases (`PlateStore.setRelease` → `DeskStore.moveTickets`) or setting effort/area/setup/note (`setTriage` with a desk field → `DeskStore.setTesting`) writes the desk file. Don't add a plate field that mirrors a desk field.
- `PlateStore.followDesk` runs on every desk or plate load: each ticket in a live release (`upcomingReleases`, cutoff not more than a day past) gets a plate entry (stage from the desk ticket's `status`), and values from old plate files (an entry's `release`, triage effort/area/setup/note) move to the desk once, only where the desk has none. A ticket in a live release can't be removed from the plate; move it to Unscheduled instead. One-click "Add to Plate" never picks a release.
- The pool is `DeskStore.pool(triage:)`: snapshot backlog bugs + `testing` keys + live release tickets; the desk's testing record wins and legacy local triage only fills gaps. Plate stages advance from `StageSignal.suggested` (hatch status) only forward and only when `stageOverride` is false; `applySignals` runs when hatch tickets change, never on a timer.
- Page ids: `bugs:plate`, `bugs:done`, `bugs:item:<KEY>`, `desk:release:<id>`, `home:today|jobs|notifications`. `desk:bugs` is now `BugPoolView`.
- Mutating hatch commands only run from a confirm sheet the user confirms (Start working → `hatch start`). Never run them while testing; check the sheet in a screenshot instead.
- **All detail-pane text is selectable**: `MainView` sets `.textSelection(.enabled)` on the detail column (not the sidebar). Selectable text swallows clicks, so every tap-to-open row adds `.textSelection(.disabled)` before its `.onTapGesture`; do the same for new clickable rows and give their identifiers `.copyMenu`.
- **Fix groups: one PR, one pipeline.** Release tickets that share a PR (repo + number) or a branch are fixed together (`DeskStore.fixGroups` / `fixedTogether(with:)`, joined transitively). The release page draws a group as one table row, and the ticket page shows the group's pipeline with a "Fixed together with …" line. In both, the pipeline is `HatchStore.sharedPipeline(keys)`, the furthest along among them, because the other tickets usually have no Hatch branch of their own. The merge summary counts every member with that shared pipeline.
- **Ticket timeline: 10 steps** (`HatchPipeline.Step`: branch, pr, review, squad, staging, releasePR, announce, releaseFlock, releaseMerge, shipped; README › Ticket timeline). Always index `states`/`details` with `Step.x.rawValue`, never a number. `HatchPipeline(entry)` fills Branch…Staging from `hatch status` and sets the current step only up to Staging; `.withRelease(keys, hatch:)` (`ReleaseFlow.swift`) fills the rest from the desk (release ticket `squadLine`, `releasePrs` with optional `flock`, `checks`, `notes`) and the plate (`releasePR`, `announcedAt`, `releaseFlockAt`: local workflow), marks Staging `.skipped` once squad-merged, and leaves every release step `todo` until the ticket itself is squad-merged (a line's release PR belongs to the tickets already on it). Hatch has no data on promotion PRs (`status <line>` has none; `flock review` takes only a ticket). `ReleaseContext.message` builds the release-channel post; JIRA lists only tickets *merged* onto the line, PR only the release PRs. DevDeck never posts to Slack; the channel link is the `releaseChannelURL` setting (empty by default; never hard-code it). Release Flock runs only through `FlockAsk.release(for:hatch:)` → the confirm alert → `FlockAsk.run`. `PipelineView` (compact) labels every dot and needs `PipelineView.width`; give its table column that width. StageSignal says `.inRelease` only once every desk release PR is merged. Sheets: `DEVDECK_SNAPSHOT_SHEET=releasepr|announce` on a `bugs:item:` page.
- **Ticket names: title first, key second.** Resolve a ticket's name only with `ticketTitle(key)` / `TicketTitles.shared` (TicketTitle.swift): desk backlog / release title, then Jira summaries learnt from `hatch status` (cached in `~/Library/Caches/DevDeck/ticket-titles.json`), then the key. Show it with `TicketLabel` (title, then the key small and muted; the key is a `JiraKeyLink` that opens `ticketJiraURL(key)`: desk link, else Settings' Jira base. It's a plain `Button`, so a click on it never reaches the row's select / double-click; pass `linksKey: false` where that's unwanted) or `TicketChip`; tables have no separate Key column. Never write a per-view `title ?? key` fallback or lead a row with the bare key.
- `.copyable(value)` (Components.swift) makes keys, branches, SHAs and codes selectable with a right-click Copy. Use it for any new identifier text. Inside rows that have their own context menu, add Copy items to that menu instead.
- ⌘R = `ActionStore.refreshCurrentPage()` (read-only reloads), ⌥⌘R = reload actions, ⌘K = `CommandPalette`, ⌘P = add selected pool bugs to the plate.
- `DEVDECK_SNAPSHOT_SHEET=git` (on a checkout page) opens the first git-status dialog.
- `DEVDECK_SNAPSHOT_SHEET=start|drop|block|pr|comment|releasepr|announce` (on a `bugs:item:` page) or `add` (on `desk:bugs`) opens that sheet for a screenshot; it never confirms it. **Never add a snapshot hook that presents an `.alert` with a destructive action**: one for Force Delete All fired its button by itself during a snapshot and ran a real `hatch clean --force`. As a backstop `HatchStore.startJob` refuses to run while `DEVDECK_SNAPSHOT` is set.
- `plate.json` that fails to decode is copied to `plate.json.bad` and DevDeck stops saving until it reads cleanly again.
- `Notifier` uses `UNUserNotificationCenter` inside the .app and falls back to osascript under `swift run`; it posts nothing during snapshots.

### Desk section (`DeskViews.swift`)

- Pages over `~/.config/devdeck/cutoff-desk.json` (schema: `DeskSnapshot`, all optional). `DeskStore.shared` loads it once and watches the folder with a `DispatchSource` (creates the folder if missing). Claude sessions write it too. The app writes it for explicit user edits (`moveTickets`, `setTesting`, `saveRelease`/`deleteRelease`) and from its own sync, always through `DeskStore.write`: re-read from disk, edit with `DeskEdit` / `DeskMerge` on `DeskJSON` (DeskWriter.swift: an order-preserving JSON model that reproduces Python's `indent=1, ensure_ascii=False` output byte for byte, so unknown fields survive and diffs stay small), set `exportedAt`, write `cutoff-desk.json.tmp`, rename. An edit that returns the same bytes isn't written; `write(allowCreate: true)` starts a missing file from `DeskMerge.emptyDesk`. Never round-trip `DeskSnapshot` (it would drop fields). Writes are refused while `DEVDECK_SNAPSHOT` is set; `DEVDECK_DESK_FILE` points at a test copy.
- **Desk sync** (`DeskSync.swift`, merge rules in `DeskMerge.swift`): Jira REST `GET /rest/api/3/myself` first (a bad credential makes search answer 200 with zero issues as an anonymous user, which would empty the backlog; `/myself` gives 401), then `POST /rest/api/3/search/jql` (token paging; a 200 without an `issues` array is an error) with the user's email + API token from DevDeck's **own** secret file (`JiraToken` → `SecretFile`, `~/.config/devdeck/secrets/jira-api-token`, 0600; an old Keychain item `local.devdeck.jira-api-token` is moved into the file on first read); Hatch's token is in Hatch's Keychain item and must never be read. Never print or commit secret files. Site/email come from Settings (`jiraBase`, `jiraEmail`), filled by `hatch jira whoami --json` (Fill from Hatch). GitHub through `gh api graphql` search (`author:@me`, optional `org:`), the user's active gh account; never `gh auth switch`. Field ownership is the table in README › Desk sync and the header of DeskMerge.swift: keep both, the repo skill (`claude/skills/cutoff-desk/SKILL.md`) and any change in step. Rules that keep Claude and the app from fighting: remove backlog items only after a complete, successful Jira fetch; release tickets never enter the backlog; never remove a PR; skip promotion PRs (base `release/…`, Claude's `releasePrs`); only add open/merged PRs (a shared PR id joins tickets into one fix group); new fields get one fixed type (a type mismatch fails the whole `DeskSnapshot` decode). Last-synced times and errors live in memory (`DeskSync.jira/github`), not in the file.
- **The one timer exception**: desk sync runs on launch (after the shell env is ready, for `gh`), every `deskSyncMinutes` (default 15, 0 = off) and from the toolbar's Sync Desk. Nothing else polls. It never runs in snapshot mode and never touches the Keychain there.
- Manual releases (`ReleaseEditSheet`, toolbar Add Release on Releases and release pages) carry `"source": "manual"` and the id Claude's calendar sync uses (`DeskMerge.releaseID`), so the two meet in one record. Only manual releases can be edited or deleted in the app, and only empty ones deleted.
- Test a sync without touching the real desk: `DEVDECK_SYNC_ONCE=1` with `DEVDECK_DESK_FILE` and `DEVDECK_PLATE_FILE` (both required) syncs once, prints `desk-sync: …` and quits. `DEVDECK_JIRA_BASE` / `DEVDECK_JIRA_EMAIL` / `DEVDECK_JIRA_TOKEN` point Jira at a local stub ([docs/verifying-changes.md](docs/verifying-changes.md) › Desk sync).
- Sidebar ids `desk:releases|work|todos|backlog|bugs`; routed by prefix in `Views.swift` → `DeskDetail`.
- Filters: `FilterDim<T>` + `DeskFilterBar` (Filter menu, "field is value" pills, optional quick difficulty toggles). Each page keeps its filters in `@AppStorage("deskFilters.<page>")` as JSON. Add a dimension by appending a `FilterDim` to the page's `dims`.
- Public repo: Jira / GitHub links come from the snapshot's `url` fields; don't hard-code internal hosts in code.
- Snapshot test: `DEVDECK_SNAPSHOT_SELECT=desk:backlog` etc. Seed filters with `defaults write local.devdeck deskFilters.bugs -string '{"effort":["E"]}'` and delete the key afterwards.

### tmux services (`actions/_tmux/svc.sh`)

- Session `ss` (`SVC_SESSION`), one window per service (`SVC_NAME` in `service.env`), command typed into an interactive zsh so `.nvmrc` applies, output mirrored with `pipe-pane` to `~/.cache/devdeck/logs/<name>.log`.
- `start` always follows the log (`exec tail`); only `start-all` passes `nofollow`. Starts are serialized per service with a `mkdir` lock (released before `exec`), and window creation tolerates a session created concurrently ("duplicate session").
- Running = the pane's foreground command isn't a bare shell.
- **The tmux server is a launchd agent** (`local.devdeck.tmux`, plist in `~/Library/LaunchAgents`, `tmux -D`), written and bootstrapped by `ensure_server` the first time no server is running. A server first started from DevDeck died whenever DevDeck quit (cause unknown; not reproducible with a test copy), so it must not be DevDeck's child. A custom `TMUX_BIN` (tests) skips the agent unless `SVC_TMUX_AGENT_LABEL` names a separate one (with `SVC_LAUNCH_AGENTS_DIR`); `SVC_TMUX_AGENT=0` disables it. Never test with the real label.

## SwiftUI/AppKit gotchas found the hard way

- **Sidebar = icon rail + area list, no `List`.** `SidebarRail` (home / services / work / hatch; every `bugs:*`, `desk:*` and `hatch:ticket*` page lives under Work, so opening a ticket from anywhere never swaps the sidebar; Hatch has only `hatch:squad|staging|workspaces|account`) is derived from `selectedActionID` (`SidebarRail.of`), never stored. Page ids keep their old prefixes (`__overview`, `hatch:*`, `desk:*`, plus `home:*` / `bugs:*` in `AreaPages.swift`); Rows are plain `AreaRow`s on `Theme.side` (taps set the selection), so the old NSTableView selection-jump problem is gone. A `ScrollView` in the sidebar column doesn't draw into debug snapshots, so `SidebarScroll` drops it when `DEVDECK_SNAPSHOT` is set. New pages: add the id to `SidebarRail.of`, the area list and `pages(in:)` (⌥⌘1…9).
- **ControlGroup segments draw only SF Symbols or plain text** — a `ProgressView` label doesn't render (show progress on the status pill), and a `Label`'s symbol shows even with `.labelStyle(.titleOnly)`, so text segments need a bare `Text`. Row buttons: start/stop/restart are icons, every other command shows its title (`ActionBar.symbolOnly`).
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
