# DevDeck v2: build plan

How to turn the **DevDeck v2** design (Claude Design canvas "DevDeck redesign", page *DevDeck v2*, 31 boards) into the app. The brief is [redesign-brief.md](redesign-brief.md).

## Approach

- **Work on a branch** (`redesign-v2`), one commit per step, so `main` keeps working while this is built. Merge when Phase 2 is done; after that, each phase merges on its own.
- **Foundations first.** Build tokens and components before any page, so every page is assembled from the same parts.
- **Keep all logic.** `ActionStore`, `HatchStore`, `ProcessSpawner`, the tmux helpers and the Hatch models stay. The redesign replaces views and adds two stores (plate, triage). It doesn't rewrite plumbing.
- **Verify each step** with the snapshot hook (`DEVDECK_SNAPSHOT_SELECT`) and fake actions, per [verifying-changes.md](verifying-changes.md). The sidebar list can't be snapshotted, so check it by hand.
- **Same safety rules.** No launch-time network calls; shared-state actions only through confirm sheets with dry runs; no new packages.

## Design → code map (from the component sheet)

| Design piece | SwiftUI |
|---|---|
| Shell | `NavigationSplitView { HStack { Rail; AreaList } } detail: { Page }`, one 248 pt sidebar |
| Inspector | `.inspector(isPresented:)`; auto-hidden below 1,200 pt, an overlay at 1,100 × 700 |
| Tables | `Table(rows, selection:)` + `.contextMenu(forSelectionType:)` |
| Kanban | `ScrollView { LazyVGrid }` + `.draggable` / `.dropDestination` |
| Filter bar | `Menu { Menu { Toggle } }` + pill row (today's `DeskFilterBar`, generalised) |
| Sheets / popovers | `.sheet(item:)`, `.alert` for simple confirms, `.popover` for Change release |
| Palette | custom panel (not `.searchable`) |
| Drawer | `VSplitView`, collapsed = 28 pt tab strip that doubles as the job indicator |
| Logs | `NSTextView` via `NSViewRepresentable` (virtualised) |
| Menu bar | `MenuBarExtra { Panel }.menuBarExtraStyle(.window)` |

**Areas and SF Symbols:**

| Area | Key | Symbol |
|---|---|---|
| Home | ⌘1 | `house` |
| Services | ⌘2 | `server.rack` |
| Bugs | ⌘3 | `ladybug` |
| Work | ⌘4 | `arrow.triangle.branch` |
| Releases | ⌘5 | `flag` |

Pages inside an area take ⌥⌘1–9.

**Tokens:**
- spacing 4 · 6 · 8 · 10 · 12 · 16 · 20 · 28 · 40
- type: body 13, small 12, caption 11, rail 10, title 13/600, section 15/600, doc title 32/700, mono 11–12
- row heights: 30 (dense), 34–38 (rich), sidebar row 28
- bars: top 52, filter 38, drawer strip 28
- radii: 4 (tag/button), 6 (card/menu), 10 (sheet/popover)
- colours: light/dark pairs for ink, ink 2, page, sidebar, code, divider, accent, green, orange, red, blue. These are close to today's `Theme` and `Tag` values.

## Phases

Size: S ≈ a session, M ≈ 2–3 sessions, L ≈ 4+.

### Phase 0 — Foundations (M) — done

Built in `Theme.swift` (tokens), `Components.swift` and `ComponentsGallery.swift` (`debug:components`), checked in light and dark.

No page changes yet.

1. **`Tokens.swift`**: spacing, type and radius constants. Extend `Theme` with the missing colours (page, sidebar, code, divider, accent).
2. **`Components/`**, one file per group:
   - `StatusBadge` (restyle the existing one: add Checking…/Starting…/Stopping…)
   - `PipelineStrip` (Branch → PR → Review → Squad → Staging → Release → Shipped; each stage done, current, blocked, failed, not yet or n/a)
   - pills: Jira, priority bars, effort meter, fix state, PR chip, repo tag, plate stage
   - `FilterBar` (generalised from `DeskFilterBar`, plus Group / Sort / saved views)
   - `ReleaseHeader` (cutoff countdown, orange under 24 h, item count)
   - `KanbanCard` (one next-step button, age, worktree tag)
   - `ConfirmSheet` (summary, exact command, dry-run gate table, ⌘⏎; generalises `HatchSheets`)
   - `JobTile`, `ErrorBanner` (code + fix button), `EmptyState`, `FreshnessLabel` ("updated 4 min ago" / "snapshot 2 days old")
3. **Hidden `debug:components` page** that shows every component in light and dark, so snapshots can check them.

Done when the component page matches the design's component sheet in both modes, with no warnings.

### Phase 1 — Shell and navigation (M) — done, except the drawer merge

Built: five-area rail with badges and a jobs count, area lists (`Sidebar.swift`), Home and Bugs pages (`AreaPages.swift`: Today, Jobs, Notifications, My plate and Done placeholders), ⌘1–5 / ⌥⌘1–9, ⇧⌘K clear log, shell banner in the page, and the 28 pt job strip (`DrawerStrip`). Still to do: merging `LogPane` and `HatchLogPane` into one drawer (the strip opens each job's log in its page's own pane for now), the inspector container, ⌘R as page refresh.

1. **Rail**: five areas, a jobs count at the bottom, Settings. Each area remembers its last page; badge dots for attention.
2. **Area lists** per area, matching the IA.
   - Old ids (`hatch:*`, `desk:*`) map to the new areas: Desk Bugs/Backlog → Bugs; Releases, Work items and Todos → Releases; Hatch → Work.
3. **Top bar pattern**: title, actions, freshness label, Refresh (⌘R), inspector toggle (⌥⌘I).
4. **Inspector** container with selection plumbing; auto-hide below 1,200 pt.
5. **Drawer**:
   - Merge `LogPane` and `HatchLogPane` into one drawer, with tabs for services, tasks and Hatch jobs, and a 28 pt strip that's always visible.
   - Keep the batched-log performance rule from `CLAUDE.md`.
   - Move the log view to `NSTextView` if `List` can't keep up.
6. **Shortcuts**: ⌘1–5, ⌥⌘1–9, ⌘L, ⇧⌘K clear (moved off ⌘K), ⌘. cancel, ⇧⌘R restart.
7. **Shell-env loading banner** in the page area, replacing the sidebar footer.

Done when every existing page is reachable in the new shell (old views inside new chrome is fine) and the snapshots pass.

### Phase 2 — Services (S–M) — partly done: menu bar panel has cutoff, plate and jobs; the Services pages keep their current look

Restyle with the existing logic:
- Overview (stack summary, attention with fix buttons, Start all)
- Checkout page with drawer
- Running-elsewhere state
- One-off task sub-rows
- Infra stack partial state
- Menu bar panel: services, next cutoff, jobs. Plate items arrive in Phase 4.

Boards: *Services overview*, *Checkout + log drawer*, *Menu bar panel*.

→ **Merge `redesign-v2` into `main` here.** The app is fully usable in the new shell.

### Phase 3 — Bug and plate data (M) — done

1. **`PlateStore`**, local JSON at `~/Library/Application Support/DevDeck/plate.json`, watched for changes. Each entry holds:
   - key, target release (or unscheduled), stage, stage override, picked date
   - worktree / branch, next step
   - blocked (on whom, since when), dropped (reason)
   - notes, repro notes, setup checklist, test-case rows (case, expected, ✓/✗)
2. **`TriageStore`**: local effort, area, setup, note, waiting-on, duplicate-of. It seeds from the desk snapshot's `testing`; local edits win.
3. **Pool source**: desk snapshot backlog bugs + testing + release tickets (see open question 1).
4. **Stage signals**, computed on demand, never on a timer:

   | Signal (from `hatch status`) | Suggested stage |
   |---|---|
   | branch exists | Fixing |
   | PR open | In review |
   | merged into squad line | In squad |
   | in a release branch | In release |
   | fix version released | Shipped |

   The user's override wins and shows a "signals say In review" hint.
5. **Untracked work**: tickets Hatch knows about (workspaces, checkout branches) with no plate entry.
6. Unit-testable logic lives in plain structs, but the package has no test target, so it's checked with a debug JSON fixture plus snapshots.

### Phase 4 — Bugs area (L) — done

Boards: *Bug pool*, *Bug inspector*, *Add to plate*, *My plate board / list*, *Done this month*.

1. **Bug pool**:
   - `Table` with multi-select; columns priority, key, title, area, Jira status, age, effort, fix state, PRs, on-plate marker
   - filter / group / sort
   - saved views: Quick wins, Urgent, Stale > 6 months, Waiting on others
2. **Inspector triage**: effort, area, setup, note, waiting-on, duplicate. Keys E / M / H / D. Bulk edit on multi-select.
3. **Add to plate** (⌘P): sheet with upcoming releases, each with its countdown and current plate count, plus a soft capacity warning.
4. **My plate**:
   - **Board**: stages as columns, rows grouped by release with `ReleaseHeader`. Dragging between columns changes the stage; between release rows, the release.
   - **List** mode.
   - "Mine only" / Blocked filters.
   - Untracked work section.
5. **Done this month**: shipped entries with release, cycle time and effort.
6. Menu bar panel: plate items with their next step.

### Phase 5 — Working a plate item (L) — done (comment posting stays copy-to-clipboard)

Boards: *Plate item · Fixing*, *Start working*, *Change release*, *Push & open PR*, *Drop / Block*, *Comment draft*.

1. **Plate item detail**: pipeline strip, next step, repro notes, setup checklist, test-case table, notes, quick links (local survey, staging, drawer filtered to the service).
2. **Start working** sheet:
   - `hatch start` dry run → confirm
   - pick a worktree (warn on dirty tree or another ticket's branch)
   - optional Jira → In Progress
   - start that checkout's services
   - open in editor
   - **Ask Claude** (opens Terminal in the worktree with `claude` and a ticket prompt)
3. **Change release** popover: cutoff consequences ("cutoff passed 2 h ago") and what the release gate still needs.
4. **Drop / Block** sheet (reason required). The bug returns to the pool with the note.
5. **Push & open PR**: today's PR sheet in the new `ConfirmSheet`.
6. **Comment draft**: build the impact + PR/problem/fix/test-case text from the entry, then Copy. Posting depends on open question 3.

### Phase 6 — Work area (Hatch) (M) — partly done: sheets use the new frame, untracked tickets show on My plate; ticket page not restyled yet

Boards: *Ticket · in review*, *Merge to squad*, *Promote to release*, *Squad lines*, *Staging*, *Workspaces*, *Account*.

- Restyle the ticket page: repos table, gates, Flock panel, review threads, deployments.
- Move My work into My plate, as the design does.
- Squad-merge, release-merge, deploy and instance-on sheets in `ConfirmSheet`.
- **Promote to release** sheet (open question 4).

### Phase 7 — Releases area (S–M) — done (no cutoff history: the snapshot doesn't keep one)

Boards: *Releases*, *Work items*, *Todos* (Backlog moves to Bugs).

- Rebuild today's Desk pages with the new components.
- Each release gets its own page: gate table per ticket, cutoff history, my plate items targeting it.

### Phase 8 — Home, palette, notifications (M) — done (no CI / review-comment feed yet: hatch status has no such field)

Boards: *Home · Today*, *Command palette ⌘K*, *Menu bar panel & notifications*.

1. **Home · Today**:
   - plate by cutoff urgency, with the "2 Easy bugs and 9 h to the cutoff" hint
   - stack health
   - next cutoff, with plate items not yet in it
   - waiting on you: CI failed, Flock findings, review comments, expired keys
   - jobs, today's todos
2. **⌘K palette**: pages, tickets (plate, pool, Hatch), services, and actions by name.
3. **Notifications** (`UNUserNotificationCenter`): job finished or failed, Flock finished, cutoff in 3 h with plate items not in the release, keys expired. Jobs and Notifications pages under Home.

### Phase 9 — States and polish (M) — partly done: Settings window, empty/error states on new pages, dark pass; 1,100 × 700 and VoiceOver passes not done

Boards: *Loading, empty & error* A and B.

- Every page gets its loading, empty and error states, plus the first-run guides (no actions folder, Hatch not signed in, no snapshot).
- Dark-mode pass, 1,100 × 700 pass, VoiceOver labels, keyboard focus.
- Settings: worktree locations, snapshot path, notifications, release capacity.
- README and `CLAUDE.md` updates.

## Open questions (decide before the phase that needs them)

| # | Question | Needed by | My recommendation |
|---|---|---|---|
| 1 | Where does the bug pool come from beyond the desk snapshot? DevDeck can't search Jira: Hatch has no search, and its Jira token is in the Keychain, which the repo's rules say not to read. | Phase 3 | Snapshot only for v2. Claude refreshes it ("sync the desk to DevDeck"), extended to include squad bugs. Revisit a Jira search command in Hatch later. |
| 2 | Plate storage: local only, or synced to the Cutoff Desk? | Phase 3 | Local file; a Claude session can copy it to the desk when asked. |
| 3 | Jira writes from DevDeck (close duplicate, comment) | Phase 5 | Transitions via `hatch jira transition` (confirm sheet). Comments: Copy to clipboard until Hatch has a comment command. |
| 4 | Which Hatch command does "Promote to release" map to (`release-merge` vs a PR to the release branch)? | Phase 6 | Check `hatch --help` / docs before building the sheet. |
| 5 | Big-bang branch vs incremental on `main` | Start | Branch until Phase 2, then incremental. |
| 6 | Keep the old "DevDeck" and "Hatch" pages on the canvas? | — | Leave them; build from *DevDeck v2* only. |

## Order and rough size

| Phase | What | Size | Depends on |
|---|---|---|---|
| 0 | Foundations | M | — |
| 1 | Shell and navigation | M | 0 |
| 2 | Services (merge to main) | S–M | 1 |
| 3 | Bug and plate data | M | 1 |
| 4 | Bugs area | L | 0, 3 |
| 5 | Working a plate item | L | 4 |
| 6 | Work area (Hatch) | M | 0, 1 |
| 7 | Releases area | S–M | 0, 1 |
| 8 | Home, palette, notifications | M | 2, 4, 6 |
| 9 | States and polish | M | all |

Phases 6 and 7 can run in parallel with 3–5 once Phase 1 has landed. They touch different files.
