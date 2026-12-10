# DevDeck redesign: brief for Claude Design

Paste everything below the line into Claude Design. It is self-contained.

---

## 1. What I want from you

Redesign **DevDeck**, a native macOS app I use all day as a developer. Design the whole app, not a single screen: the overall layout and navigation, every page listed below with its loading, empty and error states, the sheets and dialogs, and a small component set I can build in SwiftUI.

I also want one **new workflow**, described in section 7: a single **bug pool** where I triage bugs, pick some onto **my plate**, work on them and fix them, and decide which **release** each fix ships in.

Design it as a real Mac app, not a website in a window. Use macOS 14+ conventions: a `NavigationSplitView` sidebar, a unified toolbar, SF Symbols, system controls, sheets, popovers, a context menu on every row, and keyboard shortcuts everywhere. Do both light and dark mode. Target a 1280×800 window that still works at 1100×700. Keep it dense the way Linear, Xcode and Tower are dense, not airy like a marketing page.

## 2. Who uses it and why

I'm a full-stack developer on a product squad. One web product spans several repositories:

- the main app (builder/admin)
- a respondent survey frontend and its backend
- a few smaller backend services

On a normal day I:

1. Bring up the local stack: a Docker stack, plus 2–6 dev servers from one or two git worktrees.
2. Refresh expiring cloud credentials.
3. Pick up tickets, mostly bugs, and fix them on a branch.
4. Open PRs, get an AI code review ("Flock") to pass, and merge into a squad branch.
5. Deploy to a shared staging environment to test.
6. Get the fix into a release branch before its merge cutoff.

I juggle several tickets and worktrees at once. The cost I pay today is context switching: "which worktree is this ticket in, is its server running, did Flock pass, is it in the release, when is the cutoff?" DevDeck exists to answer those questions at a glance and to run the commands for me.

## 3. Design principles

1. **Glanceable state first.** Every object (service, ticket, PR, release) shows its state as shape + colour + word, so it reads in grayscale too.
2. **One next step.** Wherever something is blocked, say what's blocking it and offer the one action that moves it forward.
3. **Safe by default.** Anything that changes shared state goes through a confirm sheet that shows the exact command. Where the CLI has a dry run, Confirm stays disabled until the dry run passes for the current inputs. Nothing destructive is ever one click.
4. **No surprise network calls.** Pages load their data when opened, show how old it is ("updated 4 min ago"), and have a Refresh. No timers, no fetching at launch.
5. **Keyboard-first, mouse-friendly.** A command palette, shortcuts on every common action, arrow-key lists.
6. **Plain copy.** Short, sentence case. Buttons say what they do ("Start server", "Open PR", not "Submit").
7. **Long-running work is visible but out of the way.** Jobs show in one place with progress and a notification at the end. Logs are hidden until asked for.

## 4. Proposed information architecture (challenge it if you have better)

```
┌──────┬──────────────────┬──────────────────────────────────────┬───────────────┐
│ Rail │ Area list        │ Main content                          │ Inspector     │
│      │ (pages of area)  │ (page)                                │ (optional, ⌥⌘I)│
│ ▣    │                  │                                       │ selected item │
│ ⑂    │                  │                                       │ details       │
│ ☰    │                  │                                       │               │
│ 🐞   │                  ├──────────────────────────────────────┤               │
│      │                  │ Log / jobs drawer (hidden by default) │               │
└──────┴──────────────────┴──────────────────────────────────────┴───────────────┘
```

- **Icon rail** (about 52 pt): one icon per area with its label, a badge dot when something there needs attention, and a jobs indicator at the bottom. The areas are **Home**, **Services**, **Work** (Hatch), **Bugs & plate** (new), **Releases**, plus **Settings** at the bottom.
- **Area list**: the pages of the chosen area. Each area remembers its last page.
- **Main content**: the page.
- **Inspector**: details of the selected row (a ticket, service or PR) without leaving the list.
- **Log / jobs drawer**: tabs for service logs, one-off tasks and long jobs. Hidden by default, toggled with ⌘L.
- **Menu bar extra**: a compact panel showing status and the top actions, so the window can stay closed.
- **Command palette (⌘K)**: jump to any page, ticket, service or action; run commands by name. (⌘K currently clears the log view; move that to ⌘⇧K.)

## 5. Global elements to design

- **Status vocabulary**, as one component used everywhere:
  - Service states: running, stopped, partial / needs attention, error, running elsewhere (another worktree), unknown / checking, starting…, stopping….
  - Ticket pipeline stages: branch → PR → review (CI + approval + AI review) → squad branch → staging → release → shipped.
  - Each stage is done, current, blocked or not applicable.
- **Pills and tags**: Jira status (category colours), priority (Urgent, High, Medium, Low as bar glyphs), test effort (Easy, Easy–Medium, Medium, Medium–Hard, Hard), fix state (no fix, PR open, fixed), repository short names, PR chips (repo#123, coloured by open, merged or declined).
- **Filter bar (Linear-style)**: a "Filter" menu with a submenu per field and a checkbox per value with counts. Active filters show as removable pills, "Difficulty | is any of | Easy, Medium | ×". Quick toggle pills for the most-used field. Clear. Filters remembered per page. Also "Group by", "Sort by" and saved views.
- **Confirm sheet**: title, plain-language summary, the exact command in monospace, the dry-run result (pass/fail table), required typed confirmation for the riskiest actions, and Confirm / Cancel.
- **Job tile**: running, succeeded, failed (exit code) or cancelled, with elapsed time and a "Show output" link. "Stop waiting" applies where the remote job keeps going anyway.
- **Error banner**: plain sentence, error code in monospace, and a fix button ("Run login in Terminal").
- **Freshness label**: "updated 4 min ago · Refresh".
- **Empty states**: one line saying what would appear here and one action that gets you there.
- **Toasts / notifications**: job finished, cutoff approaching, AI review finished.

## 6. Existing use cases (all must survive the redesign)

### 6.1 Home (new: the morning view)

One screen that answers "what should I do now?":

- Stack health: N of M services running, anything needing attention, and Start all.
- **My plate** summary: tickets I'm working on, each with its pipeline and next step.
- **Next cutoff** countdown: the release, time left, and my tickets that aren't in it yet.
- Items blocked on me: failing CI, Flock findings, review comments, expired credentials.
- Running jobs.
- Today's todos.

### 6.2 Services (local dev stack)

- **Overview**: every service with its state and the worktree it runs from; a "needs attention" list with fix buttons (expired cloud keys → Fetch keys; Docker down → Start Docker); Start All / Stop All; recent one-off tasks; tools.
- **Checkout pages**, one per worktree group, for example "app-v1 › main", "app-v1 › worktree2", "Survey UI › worktree1". Each shows that checkout's services stacked. Each service row has:
  - status, and the branch the checkout is on
  - Start / Stop / Restart, Log
  - a ⋯ menu: install deps, run migrations (with confirm), attach in terminal (tmux), fetch / paste cloud keys, SSO setup
  - Only one checkout of a service can run at a time. On the other checkout's page the row says "Running from worktree2" and Start is disabled, with a tooltip explaining why.
- **Pending feedback**: after Start/Stop, a spinner and "Starting…" until the status confirms, with a 90 s timeout and an error after that.
- **One-off tasks** (install, migrate): show as a sub-row under their service with their own log tab. Success folds away; failure stays with Retry.
- **Infrastructure stack** (Docker compose): Start (opens Docker if needed, waits up to 3 min), Stop, partial state ("3 of 11 containers down").
- **Logs drawer**: one tab per service and one per task. Follow, filter (⌘F), clear, copy, open the log file. Streaming must cope with thousands of lines per second, so design for a virtualised view and a "paused, 1,204 new lines" pill.
- **Tools**: environment check, workspace cleanup (preview → clean stale / clean all safe / clean specific, never force), automation scripts.
- **Shell environment loading**: on launch, buttons are disabled until the login-shell environment is captured. Show that clearly (it currently sits in a sidebar footer).
- **Global hotkeys**: start/stop the infra stack from anywhere.

### 6.3 Work (Hatch: tickets → PRs → staging → release)

Hatch is our internal CLI; DevDeck is its GUI.

- **My work**: the tickets I have branches or workspaces for. Each row: key, summary, Jira status, a pipeline strip (Branch → PR → Review → Squad → Staging → Release), the blocker or next step, and a link to its worktree folder. "Load statuses" refreshes all of them in one go (it costs API calls, so it's manual). "Start ticket…" (⌘N) and "Track a ticket".
- **Ticket page**:
  - **Repositories table**: branch, base, PR (number, state, CI, approval), Flock state, docs state.
  - **Local folders**: open in editor, Finder, terminal.
  - **Gates**: Flock findings by severity (high and medium block), docs check, test cases (Hawk), translations.
  - **Flock panel per PR**: state (not reviewed, reviewing, changes requested, clean, stale, failed), open findings, and a warning if there are new commits since the review.
    - Start review and Re-verify spend a paid review, so they ask first.
    - Refresh check is free.
  - **Review threads**: read-only list with resolved/outdated state.
  - **Deployments**: which staging target, when.
  - **Actions**:
    - Push & open PR: dry run first, conflict preview.
    - Merge into squad line: the gate table must pass.
    - Deploy to staging.
    - Move Jira status.
- **Squad lines** (shared integration branches):
  - Each line shows its tickets, its repositories, how far it has drifted from master, and its merge history.
  - Actions: Sync master, Deploy, Release-merge (type the branch name to confirm), Merge tickets (gate table: ticket × check).
- **Staging**: deploy targets grouped, with app links. Deploy / Turn on per target, with the Jenkins wait as a job.
- **Workspaces**: per-ticket workspaces on disk. Tick the ones that are safe to delete; never delete unsaved work.
- **Account**: each credential's sign-in state (GitHub, Jira, Jenkins, test management, Argo); sign-in opens Terminal; "CLI update available".

### 6.4 Releases and desk (currently read-only)

- **Releases**: upcoming release branches with a cutoff countdown (orange under 24 h) and release date. Each release lists its tickets with PRs, Jira status and release gate (7 checks: Jira status, fix version, before cutoff, promote PR merged, CI, AI review, approval). Shipped releases are dimmed. Cutoffs move often, so show the history ("moved 3 Dec → 9 Dec").
- **Work items**: a feature or chore that spans tickets, with notes, its tickets and its todos.
- **Todos**: mine and ones queued for an AI assistant. Statuses: open, doing, blocked, done. Grouped by work item.
- **Backlog**: all my open Jira tickets in lanes (In progress, Review & QA, To do, Waiting / deferred). Filters: difficulty, type, priority, lane, Jira status, has PR.

## 7. New workflow: bug pool → my plate → release

### Goal

All the bugs I could work on live in **one pool**. I triage them, pick a few onto **my plate**, work through them to a fix, and decide which **release** each fix targets. The app should make it obvious what is on my plate, what state each item is in, and whether it will make its release's cutoff.

### Objects

| Object | Fields |
|---|---|
| **Bug** | key, title, Jira status, priority, type, area/component, reporter, age (created, last updated), linked PRs and branches, duplicates/related, customer impact flag, environment (prod / staging / mobile SDK…) |
| **Triage data** (mine, local) | test effort (E, EM, M, MH, H), setup needed ("needs SDK build + device", "negative-UTC timezone"), fix state (none, partial/PR open, fixed), note, waiting-on (person or "product decision"), "likely duplicate of …" |
| **Plate entry** | bug, target release (or "unscheduled"), my stage (see below), date picked, time-box estimate, next step, worktree/branch, linked AI session, test checklist |
| **Release** | name, cutoff (datetime), release date, gate checks, tickets in it, history of date moves |

### Plate stages (my own lane, separate from the Jira status)

`Picked` → `Reproducing` → `Fixing` → `In review` (PR open; CI, approval, Flock) → `In squad branch` → `On staging / testing` → `In release` → `Shipped`, plus the side states `Blocked (on whom / what)` and `Dropped (with reason)`.

The app should suggest the stage from real signals (branch exists → Fixing; PR open → In review; merged into squad line → In squad branch; in a release branch → In release; fix version released → Shipped). I can override it.

### Use cases to design

1. **Browse the pool.** A dense table of every bug:
   - **Sources**: my Jira bugs, unassigned bugs in my squad's components, and prod-bug sweeps.
   - **Columns**: priority, key, title, area, Jira status, age, test effort, fix state, PRs, on-plate marker.
   - **Filter / group / sort**: effort, area, priority, age, fix state, has PR, waiting-on, release; "easiest first", "oldest first", "urgent first".
   - **Saved views**: "Quick wins" (Easy + no PR), "Urgent", "Stale > 6 months", "Waiting on others".
2. **Triage a bug** in the inspector without leaving the list:
   - set effort, area, setup, note, waiting-on
   - mark duplicate/related
   - see the description, last comments and linked PRs
   - keyboard: E / M / H set effort, D marks a duplicate.
3. **Bulk triage.** Multi-select → set area, effort, waiting-on, or "close as duplicate" (a Jira write, so it confirms first).
4. **Pick onto my plate.** Select one or more bugs → "Add to plate" (⌘P) → a sheet to choose the target release:
   - Upcoming releases, each with its cutoff countdown and how many plate items already target it.
   - "Unscheduled".
   - A capacity hint, e.g. "3 items targeting release/14dec, cutoff in 2 days: tight". A soft warning, never a block.
5. **My plate view.** Kanban (stages as columns) and list modes, grouped by target release with each release's cutoff as a header and countdown.
   - **Card**: key, title, effort pill, stage, the next step as a button ("Start branch", "Open PR", "Fix 2 Flock findings", "Merge to squad", "Deploy to staging", "Promote to release"), worktree and running-services indicator, and days on plate.
   - **Drag behaviour**: dragging a card between stages updates my stage only. Dragging it between release groups changes its target release.
6. **Start working on a bug** (one primary button on a Picked card). A sheet offers:
   - Create the branch / workspace with Hatch (confirm, shows the exact command).
   - Choose which worktree to use, with a warning if that worktree has uncommitted changes or another ticket's branch.
   - Move Jira to In Progress (optional checkbox).
   - Start the services that worktree needs.
   - Open the repo in the editor.
   - "Ask an AI assistant to investigate": opens a coding-assistant session pre-filled with the ticket, repro steps and the relevant repo.
7. **Reproduce and fix.** While a card is in Reproducing/Fixing, its detail page shows:
   - repro notes and the setup checklist
   - quick links: survey on local app, staging, logs drawer filtered to the relevant service
   - a test-case table (case, expected, result ✓/✗) I fill in as I test
   - a scratch notes field
8. **Decide / change the release.**
   - Change the target from the card, the detail page, or by dragging between release groups.
   - Show the consequences: "Cutoff for release/03dec passed 2 h ago. Pick a later release or ask for an exception."
   - Show what the release's gate still needs for this ticket (fix version, promote PR, CI, approval, AI review).
9. **Ship it.** From In squad branch: Promote to release (creates the promote PR via Hatch; dry run + confirm) → watch the gate checks go green → In release → Shipped once the release goes out.
10. **Block, hand back, drop.**
    - Blocked: pick on whom or what; the card shows it, and Home shows "waiting on X for 3 days".
    - Drop: a reason is required (duplicate, can't reproduce, won't fix, reassigned). The bug returns to the pool with the note.
11. **Write it up.** Generate a ticket comment draft from the plate entry, in a fixed format: the impact area, then PR / problem / fix / a test-case table. I review and edit it, then post (a Jira write, so it confirms first).
12. **Daily focus.** Home shows the plate sorted by cutoff urgency, and suggests "you have 2 Easy bugs and 6 h to the cutoff".
13. **History.** Shipped items stay in a "Done this month" list: release, cycle time, effort.

### Where the data comes from (keep the design honest)

- **Live via CLI** (on demand, never at launch): PRs, CI, approvals, AI review state, squad lines, staging, Jira transitions.
- **Snapshot file** written by an AI assistant session from my tracking board: releases, cutoffs, work items, todos, backlog, test effort. It can be minutes to hours old, so always show "synced N ago".
- **Local to DevDeck**: plate entries, my stages, notes, test-case results, saved views. Can be edited offline.
- **Writes to Jira or GitHub** (close duplicate, transition, comment, PR) always go through a confirm sheet. The app never writes silently.

## 8. Cross-cutting use cases

- Keyboard map for every area (⌘0–⌘9 pages, ⌘K palette, ⌘L logs, ⌘N start ticket, ⌘P add to plate, ⌘R refresh, ⌘F filter, ⌘. cancel job, ⇧⌘R restart the service whose log is showing).
- Menu bar panel: services with ▶/■, plate items with their next step, next cutoff, running jobs, and Open DevDeck.
- Notifications: job finished or failed, AI review finished, cutoff in 3 h with plate items not in the release, cloud keys expired.
- Multiple windows: open a ticket in its own window (optional, nice to have).
- First-run / setup: the actions folder isn't found, the CLI isn't signed in, the snapshot file is missing. Each one gets a guided empty state.
- Settings: worktree locations, which services belong to which checkout, the snapshot file path, notification preferences, default release capacity.

## 9. Sample data to use in mocks

- **Services**: app-v1 client and app-v1 server (worktree2, both running), survey frontend (running from worktree1), survey backend (stopped), analyze backend (stopped), infra stack ("3 of 11 containers down").
- **Releases**:

  | Release | Cutoff | Ships | Tickets |
  |---|---|---|---|
  | release/03dec2026 | today 23:59, 9 h left | 10 Dec | 5, all gate 7/7 |
  | release/14dec2026 | in 2 days | 17 Dec | |
  | release/21dec2026 | in 6 days | | |

- **Bug pool (26 bugs)**:
  - **By area**: Builder 4, Survey UI layout 5, Survey UI submit/validation 3, Mobile/SDK/in-app 5, Submission/backend 4, Email/notifications 3, Respondent data 2.
  - **By effort**: Easy 9, E–M 3, Medium 8, M–H 3, Hard 3.
  - **Example rows**:
    - SSE-65318 "Deleted Matrix statement should be shown as deleted in Display Logic": Builder, Easy, no fix.
    - SSE-60742 "Submit button remains disabled for non-required Slider question": Easy, PR approved not merged.
    - SSE-64660 "Editing the first question through an embedded email keeps loading": Urgent, Medium, needs a real email.
    - SSE-31001 "Mandatory date question not working in SDK": Hard, needs SDK build + device.
- **My plate**:

  | Ticket | Stage | Target release | Next step |
  |---|---|---|---|
  | SSE-65318 | Fixing | release/14dec | Open PR |
  | SSE-60742 | In review | release/14dec | Merge (approved) |
  | SSE-67105 | Blocked | Unscheduled | Product decision; fix parked locally |

- **A ticket in review**:
  - 2 repositories: main app PR #5471 (open, CI green, 1 approval) and survey frontend #590.
  - Flock: changes requested, 1 high and 2 medium findings, with new commits since the review.
- **Todos**: 2 for a feature (UI polish items), 8 for a side project, 1 loose.

## 10. Deliverables

1. **IA and navigation**: the rail, the area lists, the inspector and the drawer, with a rationale and any change you'd make to my proposal.
2. **Screens** (light + dark), each with its loading, empty and error states:
   - Home
   - Services overview, a checkout page, the logs drawer
   - My work, a ticket page, squad lines, staging, workspaces, account
   - Releases, work items, todos, backlog
   - **Bug pool**, **bug inspector**, **Add to plate sheet**, **My plate (kanban + list)**, **plate item detail**, **Start working sheet**, **Change release** popover, **Promote to release** confirm sheet, **Drop/Block** sheet, **comment draft** sheet
   - Command palette, menu bar panel, notifications
3. **Key flows** as clickable prototypes:
   - pick 3 bugs → choose a release → start working on one → open PR → merge to squad → promote → shipped
   - morning: open Home → start the stack → fix an expired-credential warning → resume the top plate item
4. **Component sheet**: status glyph and badge, pills (Jira, priority, effort, fix state, PR chip), filter bar and pills, pipeline strip, release header with countdown, kanban card, table row, confirm sheet, job tile, error banner, empty state, freshness label.
5. **Notes for implementation in SwiftUI**: which system controls to use, spacing scale, type scale, colour tokens for light/dark, SF Symbol names.

## 11. Constraints and don'ts

- Native macOS only: no web-style navbars, hamburger menus, floating action buttons or big hero headers.
- No feature that needs a server I don't have: everything comes from the CLI, the snapshot file or local storage.
- Never make a destructive or shared-state action one click, and never offer "force delete" for workspaces.
- Don't hide which worktree / branch a thing belongs to: that's the most common mistake I make.
- Don't use colour alone for state.
- Keep the counts honest. If data is stale or partial, say so instead of showing zeros.
