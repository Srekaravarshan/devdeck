# Hatch in DevDeck: what hatch does, and the design brief

hatch v0.4.133 (`@surveysparrow/hatch`). Every command takes `--json`. On success it writes the result to stdout. On failure it writes `{"error":{"code","message","details"},"exit_code"}` to stderr. Exit code 2 means one of three things: bad input, a confirmation is needed (`--yes`), or a partial result. Exit code 1 means it failed. So a GUI can drive the CLI directly, the same way DevDeck runs its other actions.

## What hatch can do

Grouped by stage of the ticket → staging → release flow. "RO" means read-only. ⚠ marks commands that touch shared things (GitHub, Jira, Jenkins, staging).

### 1. Account
- **`login`**: an interactive browser sign-in for GitHub, then token prompts for Jira, Jenkins and AIO Tests. ArgoCD SSO is optional.
- **`whoami`**, plus **`jira`**, **`jenkins`**, **`aio`** and **`argocd`** with `whoami`, `login` and `logout`: show and manage each credential (RO apart from login and logout).
- **Where credentials live:**
  - GitHub: `~/.config/surveysparrow/hatch.json`
  - Jira, Jenkins, AIO: the macOS Keychain
- **Updates:** an out-of-date CLI refuses every command with `hatch_update_required`.

### 2. Start work
- **`repos`** (RO): the 15 repositories you can write to, with their default base branch.
- **`start <KEY>`** ⚠: creates the ticket's work branch on GitHub.
  - By default it checks out in place, in the current repository.
  - `--use-workspace` builds `~/work/<KEY>` with one checkout per repository. Each checkout is a git worktree or a clone, and node_modules is copied cheaply where the lockfile matches.
  - It offers a Jira move such as "In Progress".
  - It refuses to run if the checkout has uncommitted changes.
- **`clone <branch>`**: checks out an existing branch, in place or into a workspace. It needs no ticket.
- **`link <KEY> --pr|--branch`** ⚠ and **`unlink`** ⚠: adopt a PR or branch made outside hatch, or undo that.
- **`jira transition <KEY>`** ⚠: any Jira transition. It may ask for required fields.

### 3. Pull request and review
- **`pr <KEY>`** ⚠: opens the Jira-linked PRs. In a workspace it opens one PR per changed repository in a single batch.
  - Options: `--push`, `--draft`, `--destination` (retargets the existing PR).
  - It checks for conflicts with the base first. `--dry-run` shows the plan and the conflicts.
  - After the PRs exist, it offers to move the Jira ticket to the review stage.
- **`pr comments <pr>`** (RO): review threads, with their resolved and outdated state.
- **`pr reply <pr>`** ⚠: replies to threads and resolves them, in batches.
- **`pr recheck <pr>`** ⚠: re-runs Hatch's own checks on the PR.
- **Flock** (AI code review):
  - `flock start` ⚠ spends a review.
  - `flock review` (RO) lists findings by severity. High and medium findings block approval.
  - `flock recheck` and `flock rules`.
  - The PR's Flock state is one of: not_reviewed, reviewing, reverifying, changes_requested, clean, stale, failed.
- **Hawk** (test cases):
  - `hawk check` (RO): the pre-merge verdict.
  - `hawk signoff` ⚠: confirm the manual cases were tested by hand. This attaches a report to Jira.
  - `hawk upload` ⚠: push the ticket's test cases to AIO Tests.
  - `hawk status` (RO).
- **Docs gate:**
  - `doc check`: runs the `claude` CLI, takes minutes, and returns a verdict of ship or fix-first.
  - `doc plan`, `doc change`, `doc write`: write the owed docs under `ss-documentation/`.
- **Translations:**
  - `translate check` (RO, local): reports missing keys.
  - `translate run` ⚠: runs the Jenkins Translate job, then pulls.

### 4. Squad lines, merge and release (shared branches)
- **`squad-create --squad --name`** ⚠: creates the living branch `sse-squad-<squad>/<name>`.
- **`squad-merge <KEY…> --into <line>`** ⚠: the only way onto a squad line.
  - Each ticket is gated on: PR open, CI green, approved, Hawk, Flock, docs, manual cases.
  - It prints a table of ticket × check × pass/fail. If any check fails, nothing is merged.
  - `--dry-run` previews it.
  - `--from <line> --except <KEY>` builds a line that leaves tickets out.
- **`sync <line>`** ⚠: merges master into the line.
  - On a conflict it can file a Jira "Merge Conflict" ticket and create fix branches.
  - The result shows, per repository: synced, up_to_date, conflict, with files and behind_by.
- **`merge`** ⚠: merges a work PR into another working branch. It always does a dry run first, and the status is ready, merged or blocked.
- **`release-merge <line|KEY> --into release/<x> --type …`** ⚠ **irreversible**.
  - It merges across every repository and bumps submodules.
  - A dry run produces a plan that stays valid for 15 minutes.
  - Status is one of: ready, blocked, nothing_to_merge, merged, partial.

### 5. Staging
- **`deploy --targets`** (RO): 23 targets (19 SquadDeployments, 4 CommonPool), each with its app and API URLs.
- **`deploy <squad line|cmp-id> --target <t>`** ⚠: a real Jenkins build on a shared staging environment.
  - It checks ArgoCD health first.
  - There is no dry run; it asks for confirmation instead.
  - `--wait` polls every 10 s. The deployment goes prepared → queued → running → succeeded, failed, unstable or aborted. It reports the build URL and the failed stage.
  - A ticket is refused: deploy its squad line instead.
- **`instance-on <target> --turn-off-time HH:00 [--nextday] [--services …]`** ⚠: switches a staging environment on, with a scheduled shutdown.
  - The turn-off times are read live from the Jenkins job.
  - Services: haproxy, application, generic-worker, the eui / analyze / integrations / ticket / reputation backends, mailpit, sparrowconnect.

### 6. Inspection (all RO)
- **`status <KEY>`**:
  - the Jira status and squads;
  - per repository: branch, base, state, whether it exists on the remote, docs gate;
  - PRs, each with draft state and Flock state;
  - deployments and squad branches.
- **`status <squad line>`**: the tickets on the line, current vs remote SHA, drift, and Hawk uploads.
- **`status cmp-…`**: the legacy compositions, which are still readable and deployable.

### 7. Local workspaces
- **`clean [--all|--stale-days n|<KEY>…] [--dry-run]`**: for each workspace, its idle days and safe or unsafe.
  - It only removes a workspace when nothing would be lost.
  - Blockers: uncommitted changes, unpushed commits, stash entries, foreign files.
  - Auto-clean runs after `start` and `clone`, for workspaces idle 14 days or more.
- **Manifest:** `.hatch-workspace.json` holds the ticket, branch, root, and the repositories with their path, base, checkout mode, submodules and dependencies.

### 8. Ops and agent setup
- **`debug "<prompt>"`**: an sre-agent production investigation, typically 2 minutes and up to an hour. `--status` and `--active` follow it.
- **`metrics [view]`** (RO): overview, kpis, me, releases, release, ticket, bugs, github, activity, daily. Someone else's personal figures need admin.
- **`init`**, **`agents`**, **`mcp`**: agent guidance and the MCP server, which is how you mostly use hatch today. Your shell history shows `hatch pr` 9 times and `hatch mcp` 6 times.

### What hatch cannot do
- **No "my tickets" list.** The GUI has to build it from:
  - the workspaces in `~/work` (their manifests);
  - local branches named `SSE-*` in your checkouts, e.g. worktree2's `SSE-67909-dropdown-options-dnd`;
  - `status <KEY>` for each of them.
  - `metrics me` may also help.
- **No list of squad lines** other than `status <line>` for a line you already know. Lines come from `status <KEY>`'s `squad_branches` and from the remote `sse-squad-*` branches.
- **No list of staging state or recent deploys per target.** Deployments only appear inside `status` results.

### Your state right now
- One workspace: `~/work/SSE-36023-combined-deploy`, a clone of surveysparrow and ss-eui-frontend. `hatch clean` keeps it because it has uncommitted changes.
- Logged in to GitHub as `srekaravarshanss`.

---

## Prompt for Claude Design

> Design a **Hatch** section inside DevDeck, an existing native macOS app (SwiftUI, macOS 14). Match its current look: a sidebar with Overview, checkouts and Tools; warm neutral greys; dark-mode first; tag colours green, orange, red, blue and grey; status shown as shape plus colour (filled circle = running/ok, hollow = stopped, triangle = warning, diamond = error); the page title in the window's top bar; page-level actions at the top-bar right; dense rows rather than cards; a collapsible tabbed log at the bottom that is hidden by default.
>
> **What Hatch is.** A CLI that takes a Jira ticket to staging and release. The flow is: `start` (create the work branches and check them out) → commit → `pr` (one Jira-linked PR per repository, with a conflict check) → review gates (Flock AI review findings by severity, Hawk test cases and manual sign-off, docs gate, translations) → `squad-merge` (merge approved tickets onto a shared "squad line" branch, gated per ticket on PR open, CI, approval, Hawk, Flock and docs) → `deploy` the squad line to one of 23 shared staging targets (Jenkins: queued → running → succeeded/failed, with a build link and the failed stage) → `release-merge` into `release/<x>` (irreversible). It also has: `sync` (merge master into a line, which can file a conflict ticket), `instance-on` (switch a staging environment on until a turn-off time, choosing services), `clean` (remove local workspaces only when nothing unsaved would be lost), `jira transition`, `pr comments` / `pr reply`, `debug` (an sre-agent investigation that takes minutes), and `metrics`.
>
> **The entities to design around:**
> - **Ticket** (SSE-12345): Jira status, its repositories, each with a branch, a PR (number, draft, open or merged) and a Flock state, plus the gates and deployments.
> - **Squad line** (`sse-squad-<squad>/<name>`): its tickets, per-repository drift, merge history.
> - **Staging target**: name, group, app URL, on/off, last deploy.
> - **Workspace** (`~/work/<KEY>`): its repositories, idle days, safe-to-delete or the blockers.
> - **Credentials**: GitHub, Jira, Jenkins, AIO Tests, ArgoCD.
>
> **Screens I want:**
> 1. **Hatch home: my work.** Every ticket I'm on, built from local workspaces and `SSE-*` branches. Per ticket, a compact pipeline showing Branch → PR → Review → Squad → Staging → Release, with the current step and any blocker highlighted. Plus a "Start ticket" button.
> 2. **Ticket page:**
>    - a header with key, summary and Jira status (clickable to transition);
>    - a repositories table: repo, branch, base, ahead/behind or dirty, PR link and state, Flock state, Open in VS Code;
>    - a "Gates" panel: CI, approval, Flock findings (high/med/low, expandable to file:line and suggested fix), Hawk, manual sign-off, docs, translations, each with its fix action;
>    - PR review threads with reply and resolve;
>    - deployments.
>
>    Primary actions follow the stage: Push & open PR, Start Flock review, Sign off manual cases, Merge into squad line.
> 3. **Squad lines:** the tickets on each line; the squad-merge check matrix (tickets × checks, pass/fail with detail), always previewed by a dry run before the real merge; drift; Sync master (shows behind_by and conflict files); Deploy.
> 4. **Staging:** the 23 targets grouped (Squad / CommonPool), each with its app URL, on/off, and the last deploy (what, who, outcome). Instance On asks for a turn-off time, next-day and services. Deploy shows live progress (queued → running → result, with the Jenkins link and the failed stage) in the bottom log.
> 5. **Workspaces:** a list with idle days and safe/kept reasons, and Clean actions (preview first).
> 6. **Account:** the five credentials with signed-in identity or "needs login", and a CLI update notice.
>
> **Rules:**
> - Anything that touches shared state (deploy, squad-merge, sync, release-merge, instance-on, PR create, Jira transition) opens a confirmation sheet that shows the exact plan: the dry-run result where hatch has one, and the target or branch and SHA where it doesn't.
> - release-merge is styled as irreversible.
> - Long jobs (deploy --wait, debug, doc check, translate run) run in the background with progress in the sidebar and bottom log, and a notification when done.
> - Errors come back as codes (e.g. `jira_auth_required`, `squad_merge_checks_failed`, `deployment_squad_branch_required`). Show each as a plain sentence plus the one fix button.
> - Keep it keyboard-friendly, and don't add charts or metrics dashboards in v1.
>
> Give me: the sidebar structure, each screen at 1200×800 in dark mode, the confirmation sheets for deploy / squad-merge / release-merge, empty and error states, and how a running deploy looks in the sidebar and the bottom log.
