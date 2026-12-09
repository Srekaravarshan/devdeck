# DevDeck

Native macOS button deck for daily dev workflows. Each button runs a shell command with your login-shell environment, streams stdout/stderr live, shows running/stopped status, and can be cancelled. Actions are plain folders, so you add one without touching the app.

## Stack: Swift + SwiftUI (SwiftPM), no dependencies

| Need | How |
|---|---|
| Your shell env (brew, nvm, pyenv…) | Captured once at launch from `$SHELL -ilc 'env -0'`, so both `.zprofile` and `.zshrc` run. Commands then run as `/bin/zsh -c` with that env. Without this, an app launched from Finder only gets launchd's minimal PATH. |
| Long-running processes and cancel | `posix_spawn` puts each command in its **own process group**. Cancel sends SIGTERM to the whole group (wrapper, docker compose, node, Chromium), then SIGKILL after 5s. |
| Live output | stdout/stderr pipes stream into the log. ANSI codes are stripped and `\r` progress redraws collapse to their last frame. |
| Docker / Playwright / anything | It's just a subprocess. No sandbox. |
| Menu bar | `MenuBarExtra`, with status dots and every command button. |
| Global shortcuts | Carbon `RegisterEventHotKey`. Works while the app is in the background and needs no Accessibility permission. |
| `.app` | `scripts/build-app.sh` builds a release binary and wraps it in a bundle with an Info.plist and an ad-hoc signature. |

Electron or Tauri would also work but add a runtime and toolchain for no capability gain here. SwiftUI covers every requirement natively.

## Run

```bash
make run          # dev: swift run (inherits your terminal env)
make app          # build/DevDeck.app
open build/DevDeck.app
make install      # copy to /Applications
```

`make run` and `make app` both create the symlink `~/.config/devdeck/actions -> <repo>/actions`. That folder is the default actions folder.

The actions folder is resolved in this order:
1. `$DEVDECK_ACTIONS_DIR`
2. the folder picked in the app (stored in UserDefaults)
3. `~/.config/devdeck/actions`

Edit an `action.json`, then press ⌘R (Reload) to pick up the change.

## Action format

One folder per action, containing an `action.json` and whatever scripts it needs:

```
actions/
  org-stack/        action.json, start.sh, stop.sh, status.sh, lib.sh
  playwright-example/  action.json, example.mjs, package.json
  env-check/        action.json
```

```jsonc
{
  "name": "Org stack",                 // required
  "hidden": false,                     // true = keep the folder, don't show it
  "sidebar": true,                     // false = loaded (its commands can run elsewhere) but no sidebar page
  "description": "shown under the title",
  "group": "SurveySparrow",            // sidebar section (default "Actions")
  "order": 0,                          // sort within group
  "icon": "shippingbox",               // SF Symbol name
  "cwd": "~/Documents/SurveySparrow/app-v1",  // default: the action folder; relative = relative to it
  "repo": "${APPV1_DIR:-~/Documents/SurveySparrow/app-v1}",  // optional: folder button next to the name opens it in VS Code
  "env": { "STACK_DIR": "~/…" },       // merged over the login-shell env; leading ~/ expanded
  "status": {                          // optional probe, polled
    "run": "\"$DEVDECK_ACTION_DIR/status.sh\"",
    "intervalSeconds": 15              // every 3s while a command of this action runs
  },
  "commands": [                        // required, ≥1. One button each.
    {
      "id": "start",                   // required
      "title": "Start stack",          // required
      "run": "\"$DEVDECK_ACTION_DIR/start.sh\"",  // required, any zsh one-liner
      "icon": "play.fill",
      "cwd": "…",                      // overrides action cwd
      "env": { },                      // merged over action env
      "shortcut": "ctrl+opt+cmd+s",    // global hotkey: cmd/opt/ctrl/shift + a-z, 0-9, f1-f19, space, arrows…
      "confirm": "Really?",            // show a confirm dialog first
      "role": "destructive",           // red button
      "follow": false,
      "more": false,                   // true = put it in the card's ⋯ menu instead of the icon row
      "input": { "prompt": "Paste…" }, // ask for text first; path in $DEVDECK_INPUT_FILE (0600, deleted after)                 // true = log tail: doesn't block other buttons, auto-stopped when another runs
      "interactiveShell": false        // true = run via `$SHELL -ilc` (shell functions like `nvm use`, .nvmrc hooks); slower
    }
  ]
}
```

**Available to every command:** `$DEVDECK_ACTION_DIR` (the action's folder), `$DEVDECK_ACTIONS_ROOT` (the actions folder, for shared helpers like `_tmux/`) and `$DEVDECK_ACTION_ID`. Folders without an `action.json` (like `_tmux/`) are ignored by the loader. `TERM=dumb`.

**Status probe contract:** exit `0` = running (green), `1` = stopped (grey), `2` = partial (yellow), anything else = error (red). The first stdout line is shown as the detail, e.g. `11/11 running`.

**Concurrency:** one command per action at a time, because Start and Stop share state. Different actions run in parallel.

## Built-in actions

- **Org stack**: the `app-v1` compose project, pinned with `--project-name app-v1 -f app-v1/docker-compose.yml` so the duplicate compose file in `worktree2` is never used.
  - *Start*: if the Docker daemon is down, it opens OrbStack or Docker Desktop (whichever matches `docker context show`), waits up to 180s, then runs `docker compose up -d`.
  - *Stop*: runs `docker compose stop`, which keeps containers and volumes.
  - Shortcuts: ⌃⌥⌘S starts the stack, ⌃⌥⌘X stops it.
- **Env check**: prints the resolved `node`, `docker`, `python3` and `PATH`. There's also a `sleep 300` command for testing cancel.
- **Playwright example**: stub, see below.

## Dev services (tmux, shared with Ghostty)

Every dev server runs in its own window of the tmux session **`ss`**, not as a child of DevDeck. DevDeck and Ghostty both show the same live process, and services keep running if DevDeck quits.

| Service | Window | Repo | Command |
|---|---|---|---|
| app-v1 server | `app-server` | app-v1 | `make dev-server` |
| app-v1 client | `app-client` | app-v1 | client `npm start` minus Area51 (superadmin :5682) |
| EUI frontend | `eui-fe` | ss-eui-frontend | `npm run start-client` |
| EUI backend | `eui-be` | ss-eui-backend | `npm run dev` |
| Analyze backend | `analyze` | ss-analyze-backend | `npm run start` |
| Integrations backend | `integrations` | ss-integrations-backend | `npm run start` |

What each button does:
- **Start**: creates the window if it doesn't exist. The window runs your normal interactive zsh in the repo, so `.nvmrc` applies. The command is typed into that shell, then DevDeck follows its log. If the service is already running, Start only follows the log.
- **Stop**: sends Ctrl-C. If the service is still up after 5s it sends Ctrl-C again, then SIGTERM, then SIGKILL to the foreground job. You're left at a shell prompt in the repo, so ↑ + Enter reruns it in Ghostty.
- **Logs**: follows the log without starting anything.
- **Ghostty**: opens Ghostty on `tmux attach -t ss`, already switched to that service's window.
- **All dev services**: no sidebar page (`"sidebar": false`); Overview's Start All / Stop All in the top bar run its commands.

How status and logs work:
- **Status** comes from tmux: the window's foreground command. A bare shell means stopped.
- **Logs** come from `tmux pipe-pane` and are written to `~/.cache/devdeck/logs/<window>.log`. A log is cleared each time its service starts.

The Start and Logs buttons are `"follow": true` commands. Their log tail doesn't block the other buttons, and it stops on its own when you click Stop.

In Ghostty: `tmux attach -t ss`, then `Ctrl-b w` to pick a window, `Ctrl-b n` / `Ctrl-b p` for next and previous, and `Ctrl-b d` to detach.

**Env vars / daily AWS keys (app-v1 server):** **AWS keys + restart** opens a paste box.
- Paste the `export AWS_ACCESS_KEY_ID=…` / `AWS_SECRET_ACCESS_KEY=…` / `AWS_SESSION_TOKEN=…` lines as you get them. Quotes are optional and comment lines are ignored.
- They're saved to `~/.config/devdeck/secrets/aws.env` (mode 0600, outside the repo). Each paste replaces the whole file.
- The server is then stopped and started again.
- Every Start loads that file into the window's shell before running the command, so the variables also stay set in that Ghostty shell.
- The card's status shows when the keys were last set (e.g. `env set Mon 09:14`).
- To give another service the same keys, add `SVC_ENV_FILE="$HOME/.config/devdeck/secrets/aws.env"` to its `service.env`.
- A pasted value never appears on a command line or in DevDeck's environment. The paste is written to a temp file (0600, deleted when the command ends) that only `svc.sh set-env` reads.

**Fetch AWS keys (no copy/paste):** this uses the AWS access portal (`surveysparrow.awsapps.com/start`, IAM Identity Center) through the AWS CLI. There is no page scraping, so a website redesign can't break it.
1. One time, press **AWS SSO setup**. Ghostty opens on `aws configure sso --profile ss-dev`. Enter the start URL and the Identity Center region, then pick the account and role you normally use.
2. Daily, press **Fetch AWS keys**.
   - If your session has expired, `aws sso login` opens the browser for you to approve; you sign in yourself.
   - The keys are taken from `aws configure export-credentials`, saved to `aws.env` (with `AWS_CREDENTIAL_EXPIRATION`), and app-v1 server restarts.
   - The status shows `AWS until <local time>`. Once the keys have expired it shows `AWS EXPIRED`, and the dot turns yellow while the server is still running.

To use a different profile, set `AWS_KEYS_PROFILE`. The helper is `actions/_aws/fetch-keys.sh`.

**Checkout items (`actions/views.json`):**
- The sidebar is a flat list:
  - **app-v1**
  - **app-v1 · worktree2**
  - **EUI · worktree1**
  - **EUI · worktree2**
  - **SS analyze backend**
  - **SS integrations backend**
  - then the rest.
- **Sidebar:** Overview first (⌘0), then each checkout under its `group` heading by `label` (app-v1 › main / worktree2), then standalone actions under their manifest `group` (Services, Tools). ⌘1…⌘9 jump to items.
- **Overview:** what's running, what needs attention (with fix-it buttons), every service with the checkout it runs from, recent tasks, and tools.
- **Detail pane:** the checkout's services as stacked rows (status · Start/Stop/Restart · Log · ⋯), one tabbed log below: a tab per service plus a closable tab per task.
- **Tasks:** one-off commands (install, migrate, …) show as a row under their service and get their own log tab, while the service log keeps streaming. Success folds away after a few seconds; failures stay with Retry.
- **Keys:** ⌘L show log · ⌘. cancel · ⇧⌘R restart the service whose log is showing · ⌘F filter · ⌥⌘F follow · ⌘K clear view · ⌘R reload actions.
- **Env:** each item binds its actions to one checkout through `env` (`APPV1_DIR`, `EUI_FE_DIR`, `EUI_BE_DIR`). `service.env` uses it with a default, e.g. `SVC_DIR="${APPV1_DIR:-…/app-v1}"`.
- **Only one checkout per service can run:**
  - On the other item, the status shows a blue "Other checkout · running from worktree2".
  - Start, Stop, Restart and AWS-restart are disabled there, and the tooltip says where it's running.
  - Install, Migrate and Logs still work on both items.
- **Row ▶ / ■:** each item's ▶ starts all its services. It becomes ■ once they're all running here.
- **Restart (↻):** each service card has one. It stops the service, starts it again and follows the log. If the service is stopped, it just starts it.
- **Bundled actions** are listed only inside their item, not on their own.
- **EUI worktree2:** `ssf-worktree2` and `ssb-worktree2` are git worktrees, created detached at each repo's commit at the time.

**Install / migrate buttons:**
- app-v1 server: `make install-server`, plus Migrate (`make migrate`, asks to confirm first).
- app-v1 client: `make install-client`.
- EUI frontend/backend, analyze and integrations: `npm install`, run in an interactive shell so `.nvmrc` applies.
- They all run in DevDeck (not tmux), in the selected checkout.

**Add a service:** copy a `svc-*` folder, then edit its `service.env` (`SVC_NAME` = tmux window name, `SVC_DIR`, `SVC_CMD`) and the window name in its `action.json`. "All dev services" picks up every `svc-*` folder automatically.

Optional settings: `SVC_SESSION` (default `ss`) and `SVC_LOG_DIR`. The helper is `actions/_tmux/svc.sh`, and you can also use it from a terminal.

## Hatch workspaces

The **Hatch workspaces** item wraps `hatch clean`. It removes Hatch workspaces under `$HATCH_WORK_ROOT` (default `~/work`) **only when nothing would be lost**: no uncommitted or untracked changes, no unpushed commits, no stash.

| Command | What it runs |
|---|---|
| Preview | `hatch clean --all --dry-run` |
| Clean stale | `hatch clean --yes` (idle 14+ days; asks to confirm) |
| Clean all safe | `hatch clean --all --yes` (asks to confirm) |
| Clean specific… (⋯) | paste tickets, branches or paths; `hatch clean <names> --yes` |

- **Status:** shows `N removable`. It refreshes every 10 minutes.
- **No `--force`:** it would delete unsaved work, so DevDeck never offers it. Use a terminal for that.
- **Not touched:** worktrees Hatch didn't create, such as `~/work/master-fixes/*`.

## Hatch section

A sidebar section between Services and Tools that drives the `hatch` CLI (always `--json`; see `docs/hatch-ui.md`).

- **My work**: tickets found in `~/work` manifests, the branch each DevDeck checkout is on, and ones added with **+**. Each row shows the Branch → PR → Review → Squad → Staging → Release pipeline from `hatch status`, and its blocker or next step.
- **Ticket page**: repositories (branch, base, PR, Flock, docs), local folders, gates (Flock findings, docs, Hawk on demand), open review threads (read-only, on demand), deployments. Actions: Push & Open PR (dry run first), Start Flock Review (spends a review; confirm), Merge into Squad Line.
- **Squad lines**: lines from your tickets' PRs plus ones you add; tickets, repositories, drift and merge history. Sync Master, Deploy, Release-merge and Merge Tickets each open a sheet.
- **Staging**: `hatch deploy --targets`, grouped, with app links; Deploy and Turn On per target.
- **Workspaces**: `hatch clean --all --dry-run`; tick safe ones to delete.
- **Account**: each credential's `whoami`; sign-in runs in Terminal (it's interactive).

Reads run when a page opens or on Refresh, never on a timer. Anything that changes shared state goes through a sheet: squad-merge, sync, PR and release-merge need a passing dry run first (release-merge also needs the branch name typed); deploy and instance-on show the exact command. Confirmed commands run as jobs: a tab in the bottom log, a "Running" sidebar section, and a notification when they end. Deploy and instance-on can be left with Stop Waiting (Jenkins carries on); merges can't be cancelled midway.

Not available from hatch, so not shown: who/what is on a staging target and whether it's on, Jenkins stage progress, approval counts, replying to review threads, Hawk sign-off, translations.

## Playwright actions

A Playwright action is a folder with a script and an `action.json` that runs it. The process-group cancel also kills the browser.

**Node** (`actions/playwright-example/`):

```bash
cd actions/playwright-example && npm install && npx playwright install chromium   # or click "Install deps"
```

```json
{ "name": "My flow", "group": "Browser automation", "env": { "HEADLESS": "1" },
  "commands": [{ "id": "run", "title": "Run", "run": "node flow.mjs" }] }
```

- Pass inputs through `env`.
- `console.log` output shows up in the log.
- A non-zero exit means the run failed.
- To reuse an existing Playwright test suite, run it directly, e.g. `"cwd": "~/Documents/SurveySparrow/sse_automation_playwright", "run": "npx playwright test cases/foo.spec.ts --reporter=line"`.

**Python:**

```json
{ "name": "My py flow",
  "commands": [{ "id": "run", "title": "Run", "run": ".venv/bin/python flow.py" }] }
```

Set up the environment once with `python3 -m venv .venv && .venv/bin/pip install playwright && .venv/bin/playwright install chromium`, then use `from playwright.sync_api import sync_playwright` in `flow.py`. Run Python with `-u` or set `PYTHONUNBUFFERED=1` in `env`, otherwise output arrives in bursts.

## Layout

```
Sources/DevDeck/
  ProcessSpawner.swift   posix_spawn + process group + pipes + cancel
  ShellEnvironment.swift login-shell env capture
  ActionModel.swift      action.json schema + loader
  ActionStore.swift      runs, logs, status probes, hotkey wiring
  HotKeys.swift          Carbon global hotkeys
  Views.swift            main window, log view, menu bar panel
  DevDeckApp.swift       App / scenes / quit handling
scripts/build-app.sh     .app bundling
```
