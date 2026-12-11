# Design brief: Cutoff Desk, "Workspace" and "Active work"

## What the product is

Cutoff Desk is a personal release tracker and work board for one frontend engineer at a SaaS company. It looks like an issue tracker in the style of Linear or Jira. It runs as a single web page.

- **People:** the engineer, plus several AI coding sessions (Claude) that read and write the same data. Each session is identified by a short name, for example `local_9e94…` or "cutoff-desk-check".
- **Data:** live, shared and realtime. An edit made on the page or by a Claude session shows up everywhere within seconds.
- **External systems:** Jira tickets (keys like `SSE-67909`), GitHub PRs, and Hatch, the team's PR pipeline (work branch → squad branch → promote PR → release branch).
- **Existing look:** quiet and dense, with a sidebar and a main pane. The font is Inter, with a mono font for keys. There are light and dark themes. Status colours are:
  - todo: grey
  - dev: amber
  - review: blue
  - merged: green
  - released: purple
  - moved/blocked: red

## Navigation (sidebar)

- **Releases:** upcoming release branches (e.g. `release/14dec2026`), each with its merge-cutoff date. A "Past" toggle shows older ones. *Not in scope for this brief.*
- **Workspace:**
  - Todos (`G T`) with an open count
  - Work (`G W`) with a count
  - Backlog (`G B`) with a count
  - Notes to Claude (`G N`)
- **Active work:** a live list of the non-done work items, with quick links to each.
- **Footer:** "Last checked by Claude: 2 h ago", the time of the last sync.
- **Keyboard first:** `?` opens the shortcuts dialog, `G` + a letter navigates, `[` and `]` switch releases, `O` opens a ticket in Jira, `Esc` closes things.

## Core objects

### Work item

A feature, task, bug fix or chore that spans several Jira tickets.

- **Fields:**
  - title
  - kind: Feature / Task / Bug fix / Chore / Other
  - status: Active / Paused / Done
  - linked ticket keys (0–40)
  - target release (optional, picked from the upcoming releases)
  - free-text notes
  - createdBy ("me" or a Claude session name)
  - created / updated times
- **Derived:**
  - todo progress (done/total)
  - open todos for the engineer vs. open todos for Claude

### Todo

- **Fields:**
  - text, which may contain ticket keys that become links
  - owner: Me / Claude
  - status: Open / Doing / Blocked / Done
  - optional work item
  - linked tickets
  - `claimedBy` and `claimedAt`: which Claude session took it and when
  - `result`: Claude's outcome note, or why it is blocked
  - createdBy, created / updated / done times
- **Claim flow:**
  1. The engineer queues a todo "For Claude".
  2. Any Claude session claims it and the status becomes Doing.
  3. The session finishes with a result, or marks it Blocked with a reason.
  4. If a session dies, the engineer can release its claim.
  5. A "Copy prompt" button copies a one-line instruction to paste into any Claude session.

### Ticket test info (per Jira ticket; shown inside work items and the backlog)

- area, a grouping label such as "Builder" or "EUI classic: Submit / validation"
- test effort, shown as a pill on a five-step scale: E (easy), EM, M, MH, H (hard)
- fix state: Fixed / PR open / No fix
- fix note
- Jira status, priority (Urgent / High / Medium / Low) and the release it's in, if any

### Backlog item

A Jira ticket assigned to the engineer that isn't in any release yet.

- **Fields:**
  - key, title, Jira status, priority, type (Bug / Task / Story / Defect / Epic / Sub-task)
  - fix versions
  - created / updated dates
  - git branches found, and PRs with their states
- **Aim at release:** a desk-only plan that doesn't change Jira.
- **Lanes, derived automatically:**
  - Fire: urgent or high, not built
  - Built, needs a release: PR open or merged, or past dev in Jira
  - Started: a branch or In Progress, no PR
  - Untouched: no branch, no PR
  - Stale: no activity for 90+ days
  - Parked: epics, deferred, or waiting on product

### Note to Claude

A message sent from a release page about selected tickets.

- **Fields:**
  - tickets
  - tags: Merge conflicts, Needs review, Re-raise PR, Move to next cutoff, Check status, Docs check, Flock re-verify, Squad merge, Release merge
  - free note
  - status: New / Done
  - Claude's reply
  - created time
- Action tags show "Waiting for your OK in chat" until the engineer approves them.

## Screens to design

1. **Todos (global)**
   - Header with counts: for you, for Claude, doing, blocked.
   - Filters: All / Mine / Claude, and "Show done (n)".
   - A quick-add row: text, a For me / For Claude toggle, an optional work-item picker, and Add.
   - Groups "For you" and "For Claude", sorted Doing → Blocked → Open → Done.
   - Each row shows:
     - a checkbox
     - the text
     - owner chip, status, claimed-by plus how long ago, work-item link, ticket links and age
     - Claude's result block, highlighted red when blocked
     - row actions: status menu, "Give to Claude" / "Give to me", Copy prompt, Release claim, and delete with confirm
2. **Work (list)**
   - A create row: title, kind, Create.
   - Kind filter tabs with counts: All / Features / Tasks / Bug fixes / Chores / Other.
   - Sections by kind. Done items are collapsed at the bottom.
   - Each row shows title, kind, ticket count, target release, paused state, updated time, open todos split "2 you / 1 Claude", and a progress bar with done/total.
3. **Work item detail** (the most important screen)
   - Header:
     - title, editable inline
     - kind, status and target-release selects
     - "Created 2 d ago by <session> · id"
     - delete, which also offers to delete its todos
   - Tickets section:
     - an issue list grouped by area, sorted easy → hard
     - each row: priority icon, key, title, release label, Jira status, fix-state icon, test-effort pill, and remove on hover
     - a Linear-style filter bar: Filter menu → Difficulty / Fix state / Area / Priority / Jira status, shown as removable "Field is value" pills, plus quick effort pills with counts
     - an add-ticket input with autocomplete over known keys
   - Notes: a large free-text area that autosaves.
   - Todos for this work item, grouped For you / For Claude / Done, with the same row design as the Todos screen.
   - Optional: an activity feed (who changed what: the engineer or a named Claude session).
4. **Backlog**
   - Header counts: open, not planned, urgent, high, aimed.
   - Search, lane chips with counts, and the same filter bar.
   - Lane sections. Stale and Parked are collapsed by default.
   - One-line issue rows with:
     - priority, key, a Jira-status icon, title, area/type label
     - PR/branch chips (at most two, then +N)
     - fix-version label, test-effort pill, last-updated date
     - an "Aim at release" chip/select, which tints the row once set
5. **Notes to Claude**
   - A list of sent notes, newest first.
   - Each note: ticket chips, tag chips (action tags styled differently), the note text, status (New / Done / Waiting for your OK) and Claude's reply.
6. **Sidebar "Active work" block**
   - Compact rows: kind icon, title, a tiny progress ring or done/total, and an attention dot when a Claude todo is blocked or a claim is stale.

## States every screen needs

- Empty: no todos, no work items, filters match nothing, backlog clear.
- Loading, which shows within 10 s, and a "Couldn't load, retry" error.
- Read-only viewer: all inputs disabled, no add rows.
- Saving: an optimistic update with a toast when a write fails.
- Conflict: "Another session claimed this" when two Claude sessions race for one todo.
- Stale claim: Doing for more than a day, with a "Release" affordance.
- Long content: 40-ticket work items, 300-character todo text, 95-item backlog, long area names.
- Responsive:
  - Desktop 1440 / 1280 / 1024.
  - Tablet 768.
  - Mobile 375: the sidebar becomes a drawer, rows stack, and actions move into an overflow menu.
- Light and dark themes. Visible keyboard focus on everything. A focused-row highlight for J/K navigation.

## Use cases to cover

1. Start a feature, e.g. "Dropdown options revamp": create it, link 6 tickets, set a target release, add notes, then queue 3 todos for Claude and 2 for yourself.
2. Hand work to Claude:
   1. Mark a todo "For Claude" and copy the prompt.
   2. Watch it go Open → Doing (claimed by `local_9e94…`, 2 min ago) → Done with a result.
   3. Or it ends Blocked with a reason, and you take it back with "Give to me".
3. Morning triage: on the Todos screen, filter to Claude, look at blocked and stale claims, release a dead claim, and re-queue it.
4. Plan testing for a work item: filter its tickets to Difficulty = E or EM with Fix state = Fixed, then go through them easy → hard by area.
5. Groom the backlog:
   1. Open Fire.
   2. Aim two tickets at `release/14dec2026`.
   3. Search "matrix".
   4. Collapse Stale.
6. Ask Claude about tickets:
   1. Select tickets on a release page.
   2. Tag "Merge conflicts" and send a note.
   3. Later, see Claude's reply on Notes to Claude.
7. Pause a work item, finish another (it moves to Done, collapsed), and delete a mistaken one along with its todos.
8. Glance at the sidebar to see which work items need attention without opening them.
9. Do all of the above on a phone.

## What to deliver

- High-fidelity screens for 1–6 above, in light and dark, at desktop and mobile.
- Component specs:
  - issue row (all variants)
  - todo row (each status and owner, with a result block)
  - work row
  - filter bar and pills
  - chips (owner, status, effort E–H, fix state, area, release, PR)
  - progress bar and ring
  - quick-add row and toggles
  - empty and error states
  - toast
- Keep it dense and calm like Linear: 36–40 px rows, little chrome, colour only for meaning.
