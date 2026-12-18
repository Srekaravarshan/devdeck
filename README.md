# DevDeck

A native macOS app for running the SurveySparrow dev stack from one window: start and stop every dev service, watch their logs, bring up the Docker stack, refresh daily AWS keys, and drive the `hatch` CLI (tickets, Flock reviews, squad lines, staging). Each service runs in tmux, so you can also attach to it from Ghostty.

Commands run with your login-shell environment (brew, nvm, …), stream their output live, and can be cancelled. Actions are plain folders under `actions/`, so you add a button without touching the app.

**New here?** Follow [SETUP.md](SETUP.md): the access to ask for, every step with its check, and a prompt that has Claude Code walk you through it. Inside the app, **Helpers › Setup & connections** checks GitHub, Hatch, Jira, Flock, AWS, Docker and Claude and connects whatever is missing.

**Contents**

1. [Set up a new Mac](#set-up-a-new-mac)
2. [AWS keys for app-v1 server](#aws-keys-for-app-v1-server)
3. [Daily use](#daily-use)
4. [Troubleshooting](#troubleshooting)
5. [Reference](#reference): action format, built-in actions, dev services, Hatch, Playwright, code layout

Contributing: see [CONTRIBUTING.md](CONTRIBUTING.md). Developer notes (architecture, safety rules, gotchas), also used by Claude Code, are in [CLAUDE.md](CLAUDE.md).

---

## Set up a new Mac

Requires macOS 14 (Sonoma) or later on Apple silicon. Plan for about an hour, most of it cloning repos and installing dependencies.

### 1. Command Line Tools and Homebrew

```bash
xcode-select --install
```

The Command Line Tools include Swift, which is all DevDeck needs to build; full Xcode also works. Then install [Homebrew](https://brew.sh):

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
eval "$(/opt/homebrew/bin/brew shellenv)"
```

### 2. GitHub access

```bash
brew install gh
gh auth login                       # GitHub.com, SSH, generate and upload a new key, sign in with the browser
gh auth refresh -h github.com -s read:packages
```

`read:packages` lets npm install Hatch from GitHub Packages (step 6). Your GitHub account must be in the `surveysparrow` org. The DevDeck repo is private, so you also need access to it.

### 3. Clone DevDeck and install the tools

```bash
mkdir -p ~/Documents/personal && cd ~/Documents/personal
gh repo clone Srekaravarshan/devdeck
cd devdeck
brew bundle --file=Brewfile
```

The [`Brewfile`](Brewfile) installs:

| Tool | Why |
|---|---|
| `git`, `gh` | cloning, GitHub auth, Hatch's npm package |
| `tmux` | every dev service runs in tmux session `ss` |
| `nvm` | per-repo Node versions from `.nvmrc` |
| `awscli`, `python` | fetching daily AWS keys for app-v1 server |
| Ghostty | terminal DevDeck opens for `tmux attach` and AWS setup |
| OrbStack | Docker engine for the Org stack (Docker Desktop also works) |
| VS Code | the folder button next to each service opens its repo |

Open OrbStack once so it finishes its own setup and installs the `docker` CLI.

### 4. Shell setup (nvm)

DevDeck reads your environment from a login shell (`zsh -il`), so anything it needs must be set up in `~/.zprofile` or `~/.zshrc`. Add this to `~/.zshrc`:

```bash
# nvm (Homebrew)
export NVM_DIR="$HOME/.nvm"
mkdir -p "$NVM_DIR"
[ -s "/opt/homebrew/opt/nvm/nvm.sh" ] && . "/opt/homebrew/opt/nvm/nvm.sh"

# Switch Node when entering a folder with .nvmrc (dev services rely on this)
autoload -U add-zsh-hook
load-nvmrc() {
  local nvmrc_path="$(nvm_find_nvmrc)"
  if [ -n "$nvmrc_path" ]; then
    local want="$(nvm version "$(cat "$nvmrc_path")")"
    if [ "$want" = "N/A" ]; then
      nvm install
    elif [ "$want" != "$(nvm version)" ]; then
      nvm use --silent
    fi
  elif [ "$(nvm version)" != "$(nvm version default)" ]; then
    nvm use default --silent
  fi
}
add-zsh-hook chpwd load-nvmrc
load-nvmrc
```

Then install a default Node (Hatch needs Node 22 or later):

```bash
exec zsh
nvm install 24
nvm alias default 24
```

Don't lazy-load nvm (for example `NVM_LAZY_LOAD=true` in some zsh plugins) unless `node` is still on `PATH` in a fresh `zsh -ilc 'command -v node'`. Otherwise DevDeck can't find `node` or `hatch`.

### 5. Clone the SurveySparrow repos

DevDeck expects these folders. To use other paths, edit [`actions/views.json`](actions/views.json) and the `SVC_DIR` lines in `actions/svc-*/service.env`.

```bash
mkdir -p ~/Documents/SurveySparrow && cd ~/Documents/SurveySparrow
git clone git@github.com:surveysparrow/surveysparrow.git app-v1
git clone git@github.com:surveysparrow/ss-eui-frontend.git
git clone git@github.com:surveysparrow/ss-eui-backend.git
git clone git@github.com:surveysparrow/ss-analyze-backend.git
git clone git@github.com:surveysparrow/ss-integrations-backend.git
```

| Folder | Repo | Sidebar item |
|---|---|---|
| `app-v1` | surveysparrow/surveysparrow | app-v1 › main |
| `worktree2` (optional) | worktree of app-v1 | app-v1 › worktree2 |
| `ss-eui-frontend`, `ss-eui-backend` | surveysparrow/ss-eui-frontend, ss-eui-backend | EUI › worktree1 |
| `ssf-worktree2`, `ssb-worktree2` (optional) | worktrees of the EUI repos | EUI › worktree2 |
| `ss-analyze-backend` | surveysparrow/ss-analyze-backend | SS analyze backend |
| `ss-integrations-backend` | surveysparrow/ss-integrations-backend | SS integrations backend |

The worktrees are optional second checkouts, so you can run another branch without disturbing the first. Create them like this:

```bash
git -C app-v1 worktree add ../worktree2 <branch>
git -C ss-eui-frontend worktree add ../ssf-worktree2 <branch>
git -C ss-eui-backend worktree add ../ssb-worktree2 <branch>
```

If you skip them, delete their entries from `actions/views.json`.

Each repo has its own setup steps (config files, `.env`, database seeds); follow its README. Install dependencies once per repo, in a new shell so `.nvmrc` switches Node first. DevDeck also has these as buttons in each service's ⋯ menu:

```bash
cd ~/Documents/SurveySparrow/app-v1 && make install-server && make install-client
cd ~/Documents/SurveySparrow/ss-eui-frontend && npm install
cd ~/Documents/SurveySparrow/ss-eui-backend && npm install
cd ~/Documents/SurveySparrow/ss-analyze-backend && npm install
cd ~/Documents/SurveySparrow/ss-integrations-backend && npm install
```

### 6. Install and sign in to Hatch

Hatch is SurveySparrow's CLI for tickets, PRs, Flock reviews, squad lines and deploys. It's published to GitHub Packages:

```bash
npm config set @surveysparrow:registry https://npm.pkg.github.com
npm config set //npm.pkg.github.com/:_authToken "$(gh auth token)"
npm install -g @surveysparrow/hatch
hatch --version
```

The package installs into the current nvm Node, so do this with your default Node active (step 4). Then sign in to each service Hatch uses:

```bash
hatch login                          # GitHub
hatch jira login --email <you>@surveysparrow.com
hatch jenkins login
hatch aio login
# Optional, only for ArgoCD commands: brew install argocd && hatch argocd login
```

DevDeck's **Hatch › Account** page shows which of these are signed in and opens the sign-in command in Terminal for any that aren't.

### 7. Build and install DevDeck

```bash
cd ~/Documents/personal/devdeck
make install        # builds build/DevDeckBuild.app ("DevDeck Build") and installs it as /Applications/DevDeck.app
open /Applications/DevDeck.app
```

`make` also links `~/.config/devdeck/actions` to this repo's `actions/`, so editing an `action.json` here changes the app (press ⌥⌘R in DevDeck to reload). The app is ad-hoc signed and built on your Mac, so Gatekeeper doesn't block it.

On first launch:
- The sidebar footer shows **Login shell env loaded** once DevDeck has read your shell environment. Buttons stay disabled until then (up to 15 s).
- Run **Tools › Env check › Check env**. `node`, `npm`, `docker` and `python3` should all resolve; `MISSING` means step 4 isn't set up for login shells.
- DevDeck posts a notification when a long job ends, and opens Terminal for Hatch sign-ins. If macOS asks to allow notifications or to let DevDeck control Terminal, allow it.
- Closing the window keeps DevDeck in the menu bar. Click its menu bar icon to reopen the window or start and stop services from there.

To update later: `git pull && make install`, then quit and reopen DevDeck.

### 8. Start the stack

1. **Tools › Org stack › Start**: starts the app-v1 Docker services (Postgres, Valkey/Redis, DynamoDB, Cassandra, SQS, OpenSearch, ClickHouse, …). It opens OrbStack or Docker Desktop if the daemon isn't running. The first start pulls images and takes a while.
2. Set up AWS keys for app-v1 server (next section).
3. Start the services you need from their sidebar items, or **Start All** on the Overview.

Start the Org stack before app-v1 server. Without Redis, the server prints `ClusterAllFailedError: Failed to refresh slots cache` in a loop.

### 9. Fill your desk (Jira and GitHub)

The Desk and Bugs pages (Backlog, Bug pool, releases) read `~/.config/devdeck/cutoff-desk.json`. DevDeck fills it from your own Jira issues and GitHub PRs, read-only (see [Desk sync](#desk-sync)):

1. **Jira** (after `hatch jira login`, step 6): open **DevDeck › Settings › Desk sync** and press **Fill from Hatch**. That copies your Jira site and email from `hatch jira whoami` (no token). Hatch keeps its token in its own Keychain item, which DevDeck doesn't read, so [create an API token](https://id.atlassian.com/manage-profile/security/api-tokens), paste it and press **Save**. It goes into `~/.config/devdeck/secrets/jira-api-token` (folder 0700, file 0600), so there is no Keychain prompt. Builds that kept it in the Keychain move it into the file on first use (one last prompt).
2. **GitHub**: nothing to do if `gh auth status` shows you signed in (step 2). DevDeck uses your active `gh` account. Optionally set **GitHub owner** to your org so PRs in personal repos are left out.
3. Press **Sync Desk** (tray icon) in the toolbar of any Desk page. It syncs again on every launch and every 15 min (Settings › Desk sync).
4. **Releases**: press **Add Release** (calendar icon) on Releases and enter the name, merge cutoff and release day of your team's next release. Or let Claude bring the release calendar (see [Claude, optional](#claude-optional)).

---

## AWS keys for app-v1 server

app-v1 server needs short-lived AWS credentials. DevDeck gets them from the AWS access portal (IAM Identity Center at `https://surveysparrow.awsapps.com/start`) with the AWS CLI. You sign in through your browser and DevDeck never sees your password.

### One-time setup

Open **app-v1 › main**, then app-v1 server's **⋯ › AWS SSO setup**. Ghostty opens on `aws configure sso --profile ss-dev`. Answer the prompts:

| Prompt | Answer |
|---|---|
| SSO session name | `surveysparrow` |
| SSO start URL | `https://surveysparrow.awsapps.com/start` |
| SSO region | `us-east-1` |
| SSO registration scopes | press Enter for the default |

Your browser opens to approve the sign-in. Back in the terminal, pick the AWS account and role you normally use in the portal, then:

| Prompt | Answer |
|---|---|
| Default client Region | `us-east-1` |
| CLI default output format | press Enter |
| Profile name (if asked) | `ss-dev` |

You can run the same thing yourself in any terminal:

```bash
aws configure sso --profile ss-dev
```

To use a different profile name, set `AWS_KEYS_PROFILE` in your shell config.

### Every day

Press app-v1 server's **⋯ › Fetch AWS keys**:
- If your SSO session has expired, your browser opens for `aws sso login`; approve it.
- The keys are saved to `~/.config/devdeck/secrets/aws.env` (mode 0600, outside the repo) and the server restarts with them.
- The service shows `AWS until <time>`. Once they expire it shows `AWS EXPIRED` and turns yellow; fetch again.

### Pasting keys instead

If you copy keys from the portal's "Access keys" page, use **⋯ › Paste AWS keys** and paste the `export AWS_ACCESS_KEY_ID=…` / `AWS_SECRET_ACCESS_KEY=…` / `AWS_SESSION_TOKEN=…` lines (quotes optional; comments ignored). They replace `aws.env` and the server restarts.

### How the keys are handled

- Every start of app-v1 server sources `aws.env` into its tmux shell, so the variables also stay set if you attach in Ghostty.
- Keys never appear on a command line or in DevDeck's own environment. They go from the AWS CLI (or your paste) to a 0600 temp file that's deleted afterwards, then to `aws.env`.
- To give another service the same keys, add `SVC_ENV_FILE="$HOME/.config/devdeck/secrets/aws.env"` to its `service.env`.
- The helper is [`actions/_aws/fetch-keys.sh`](actions/_aws/fetch-keys.sh) (`setup` / `fetch <service-dir>`).

---

## Daily use

- **Overview** (⌘0): what's running, anything that needs attention (expired AWS keys, errors) with fix buttons, every service and the checkout it runs from. **Start All / Stop All** are in the top bar.
- **Checkout items** (app-v1 › main, EUI › worktree1, …): that checkout's services stacked, each with Start / Stop / Restart, Log and ⋯ (install, migrate, Ghostty, AWS). Only one checkout of a service can run at a time.
- **Feedback**: after you press Start or Stop, the button shows a spinner and the service shows *Starting…* / *Stopping…* until its status confirms it.
- **Logs** are hidden by default. Press Log (⌘L) to show a service's log; click the tab again to hide it.
- **Ghostty**: ⋯ › Ghostty attaches to the service's tmux window. In tmux, `Ctrl-b w` picks a window and `Ctrl-b d` detaches.
- **Hatch** section: your tickets, Flock reviews, squad lines, staging. See [Hatch section](#hatch-section).
- **Keys:** ⌘1…⌘5 areas · ⌥⌘1…⌥⌘9 pages in the area · ⌘L log · ⌘. cancel · ⇧⌘R restart the service whose log is showing · ⌘F filter · ⌥⌘F follow · ⇧⌘K clear · ⌘K command palette · ⌘R refresh the page · ⌥⌘R reload actions · ⌘P add selected bugs to your plate.

Services run in tmux, so they keep running when you quit DevDeck. Reopen it and it picks them up.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| Buttons stay disabled after launch | Wait for **Login shell env loaded** in the sidebar footer. If it shows a warning, your `~/.zshrc` takes over 15 s or fails in a non-terminal shell; run `time zsh -ilc true` to check. |
| Env check shows `MISSING` for node or hatch | nvm isn't loaded in login shells, or is lazy-loaded. See [step 4](#4-shell-setup-nvm). |
| Window is gone | DevDeck is still in the menu bar; click its icon. |
| app-server log floods with `ClusterAllFailedError` | Redis isn't up. Start **Org stack** first. |
| app-server can't reach AWS / shows `AWS EXPIRED` | **⋯ › Fetch AWS keys**. |
| Fetch AWS keys says the profile isn't set up | Run **⋯ › AWS SSO setup** once. |
| Org stack: "Docker daemon did not come up" | Open OrbStack (or Docker Desktop) and finish its setup, then Start again. |
| A service says "Running from <other checkout>" | It's running from another checkout's item. Stop it there first. |
| `npm install -g @surveysparrow/hatch` fails with 401/404 | `gh auth refresh -h github.com -s read:packages`, then set the token again (step 6). |
| Hatch pages show a sign-in error | **Hatch › Account** and sign in to that service. |
| A service won't start | Show its Log, or attach in Ghostty (⋯ › Ghostty) to see the shell. |

Logs live in `~/.cache/devdeck/logs/<window>.log` and are cleared each time their service starts.

### Signing (stop the permission prompts after each install)

macOS ties its Documents and Keychain permissions to the app's code signature. An ad-hoc signed build gets a new identity every time, so macOS asks again after each `make install`. Sign every build with one local certificate instead:

1. Open **Keychain Access › Keychain Access menu › Certificate Assistant › Create a Certificate…**
2. Name it `DevDeck Local`, Identity Type **Self-Signed Root**, Certificate Type **Code Signing**, then **Create**.
3. Run `make install`. The build script signs with `DevDeck Local` when it finds it (another name: set `DEVDECK_SIGN_IDENTITY`).
4. Allow Documents once, and click **Always Allow** on the Keychain prompt once. Later builds keep the same identity, so the prompts don't come back.

The first time `codesign` uses the certificate, macOS asks to let it use the key: click **Always Allow**.

---

## Reference

### How it works

| Need | How |
|---|---|
| Your shell env (brew, nvm, pyenv…) | Captured once at launch from `$SHELL -ilc 'env -0'`, so both `.zprofile` and `.zshrc` run. Commands then run as `/bin/zsh -c` with that env. Without this, an app launched from Finder only gets launchd's minimal PATH. |
| Long-running processes and cancel | `posix_spawn` puts each command in its **own process group**. Cancel sends SIGTERM to the whole group (wrapper, docker compose, node, Chromium), then SIGKILL after 5s. |
| Live output | stdout/stderr are split and cleaned (ANSI stripped, `\r` progress redraws collapsed) off the main thread and reach the log in batches, so a service printing thousands of lines a second can't freeze the UI. |
| Docker / Playwright / anything | It's just a subprocess. No sandbox. |
| Menu bar | `MenuBarExtra`, with status dots and every command button. |
| Global shortcuts | Carbon `RegisterEventHotKey`. Works while the app is in the background and needs no Accessibility permission. |
| `.app` | `scripts/build-app.sh` builds a release binary and wraps it in a bundle with an Info.plist and an ad-hoc signature. |

Swift + SwiftUI with SwiftPM and no dependencies. Electron or Tauri would also work but add a runtime and toolchain for no capability gain here.

### Build commands

```bash
make run          # dev: swift run (inherits your terminal env)
make app          # build/DevDeckBuild.app
make install      # build and copy to /Applications
```

The actions folder is resolved in this order:
1. `$DEVDECK_ACTIONS_DIR`
2. the folder picked in the app (stored in UserDefaults)
3. `~/.config/devdeck/actions` (linked to this repo's `actions/` by `make`)

Debug launch variables, used for screenshots and load tests: `DEVDECK_SNAPSHOT=<png>` writes a screenshot of the window, `DEVDECK_SNAPSHOT_SELECT=<sidebar id>` opens that item, `DEVDECK_SNAPSHOT_DELAY=<s>` waits before the screenshot, `DEVDECK_SNAPSHOT_RUN=<action>/<command>` runs a command 3 s after launch, `DEVDECK_SNAPSHOT_APPEARANCE=light|dark` forces the look, `DEVDECK_PLATE_FILE=<json>` uses a test plate instead of yours, `DEVDECK_DESK_FILE=<json>` a test desk file, and `DEVDECK_SNAPSHOT_PALETTE=1` opens the ⌘K palette. `DEVDECK_SNAPSHOT_SELECT=debug:components` opens a hidden page with every shared component.

### Action format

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
      "follow": false,                 // true = log tail: doesn't block other buttons, auto-stopped when another runs
      "more": false,                   // true = put it in the card's ⋯ menu instead of the icon row
      "input": { "prompt": "Paste…" }, // ask for text first; path in $DEVDECK_INPUT_FILE (0600, deleted after)
      "interactiveShell": false        // true = run via `$SHELL -ilc` (shell functions like `nvm use`, .nvmrc hooks); slower
    }
  ]
}
```

**Available to every command:** `$DEVDECK_ACTION_DIR` (the action's folder), `$DEVDECK_ACTIONS_ROOT` (the actions folder, for shared helpers like `_tmux/`) and `$DEVDECK_ACTION_ID`. Folders without an `action.json` (like `_tmux/`) are ignored by the loader. `TERM=dumb`.

**Status probe contract:** exit `0` = running (green), `1` = stopped (grey), `2` = partial (yellow), anything else = error (red). The first stdout line is shown as the detail, e.g. `11/11 running`.

**Concurrency:** one command per action at a time, because Start and Stop share state. Different actions run in parallel.

### Built-in actions

- **Org stack**: the `app-v1` compose project, pinned with `--project-name app-v1 -f app-v1/docker-compose.yml` so the duplicate compose file in `worktree2` is never used.
  - *Start*: if the Docker daemon is down, it opens OrbStack or Docker Desktop (whichever matches `docker context show`), waits up to 180s, then runs `docker compose up -d`.
  - *Stop*: runs `docker compose stop`, which keeps containers and volumes.
  - Shortcuts: ⌃⌥⌘S starts the stack, ⌃⌥⌘X stops it.
- **Env check**: prints the resolved `node`, `docker`, `python3` and `PATH`. There's also a `sleep 300` command for testing cancel.
- **Playwright example**: stub, see below.

### Dev services (tmux, shared with Ghostty)

Every dev server runs in its own window of the tmux session **`ss`**, not as a child of DevDeck. DevDeck and Ghostty both show the same live process, and services keep running if DevDeck quits. The tmux server itself runs as a launchd agent (`~/Library/LaunchAgents/local.devdeck.tmux.plist`, created the first time a service starts with no tmux running), so it never depends on DevDeck. To remove it: `launchctl bootout gui/$(id -u)/local.devdeck.tmux` and delete the plist.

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

**AWS keys (app-v1 server):** see [AWS keys for app-v1 server](#aws-keys-for-app-v1-server). Fetch AWS keys, Paste AWS keys and AWS SSO setup are in app-v1 server's ⋯ menu.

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
- **Keys:** ⌘L show log · ⌘. cancel · ⇧⌘R restart the service whose log is showing · ⌘F filter · ⌥⌘F follow · ⇧⌘K clear view · ⌘R refresh the page · ⌥⌘R reload actions.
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

### Daily log

The Daily log (⌘K › Daily log; its sidebar row is hidden for now) and Logs › Tasks track your own tasks (desk todos with `owner: "me"`) and what happened to them, day by day.

- **States:** open, doing, waiting (on whom), blocked (by what), deferred (until a day), done, dropped. A task can carry a commitment date (`due`); overdue ones show red, today's orange.
- **Log:** every update is an entry in the desk file's `log` array: added, started, status update, note, decision, design change, scope change, review / QA, waiting, blocked, resumed, deferred, commitment moved, done, reopened, dropped. State and commitment changes record before → after. Entries are never edited or removed. Each kind has its own coloured tag and icon, and the Daily log's **Show** menu filters the timeline by group (status changes, decisions & changes, commitments, updates & notes). Archived tasks and archive entries stay out of the Daily log (each task's page still has its full history). An entry can carry a `source`: a Slack, Jira, Figma or PR link (shown as a clickable chip under the note) or "in person" (shown with who said it).
- **Daily log:** every update as one timeline, newest day first; Go to Date jumps to a day (or the closest earlier one with updates). Log Update (⇧⌘L), Add Task, and Copy Standup (today's summary as plain text).
- **Tasks:** each task is a sidebar row (state icon; a red or orange dot when overdue or due today) whose page shows its state, commitment, tickets and whole history. The ⋯ menu logs an update or archives the task; archived tasks fold under "Archived" and keep their history.
- **From Claude:** tell a session with the desk skill what you're doing, what's blocked or moved, and it adds the tasks and log entries (schema in `claude/skills/cutoff-desk/SKILL.md` › Daily log).

### Sidebar

One sidebar column: a 52 pt icon rail with five areas, and the list of the chosen area's pages. Drag the gap between the sidebar and the page to resize the sidebar (200–520 pt; a bar shows on hover, double-click resets to 248 pt). The width is remembered.

| Area | Key | Pages |
|---|---|---|
| Services | ⌘1 | Overview · checkouts · single services · tools |
| Work | ⌘2 | Bugs & plate (Flow · My plate · Bug pool · Backlog · Done this month · items on your plate) · Tickets (My work; open a ticket from there) · Releases (upcoming · All releases) · Desk (Work items · Todos) |
| Hatch | ⌘3 | Squad lines · Staging · Workspaces · Account |
| Helpers | ⌘4 | Setup & connections (check and connect GitHub, Hatch, Jira, Flock, AWS, Docker, Claude) · Colour (picker, screen eyedropper, HEX ⇄ RGB ⇄ HSL ⇄ SwiftUI, WCAG contrast, recent colours) |
| Logs | ⌘5 | Daily log · Tasks: one row per task, ⋯ menu to log an update or archive (a red dot on the rail when a commitment is overdue) |

Bugs and tickets share the Work area, so opening a ticket from the plate, the pool or My work never swaps the sidebar. The list scrolls when it's taller than the window. Each area remembers its last page; clicking the current area again goes to its first page. A dot on an area means something there needs a look. The bottom of the rail has Alerts (Notifications, with a dot for unread) and Jobs (how many are running); those two pages belong to no area, so the sidebar keeps showing the area you were in. A strip along the bottom of every page has one tab per running job; click it to see the log. Login-shell loading shows as a banner at the top of the page.

### Hatch section

My work and ticket pages are in the Work area; the Hatch area (⌘4) has Squad lines, Staging, Workspaces and Account. Both drive the `hatch` CLI (always `--json`; see `docs/hatch-ui.md`).

- **My work**: tickets found in `~/work` manifests, the branch checked out in each DevDeck checkout or any other git worktree of the same repos (such as `~/work/master-fixes/*`), and ones added with **Add Ticket**. A branch that isn't checked out anywhere isn't found; add its ticket by hand. Each row shows the Branch → PR → Review → Squad → Staging → Release pipeline from `hatch status`, and its blocker or next step. A ticket's page shows the same pipeline full width, with each step's state and a detail line (push state, PR number, Flock result, squad line, last deploy, release merge).
- **Ticket page**: repositories (branch, base, PR, Flock, docs), local folders, gates (Flock findings, docs, Hawk on demand), open review threads (read-only, on demand), deployments. A Flock panel per open PR shows its state, open findings, and whether there are new commits since the review; Start Review and Re-verify ask first because they spend a Flock review, and Refresh Check (free) re-evaluates the PR's check. Other actions: Push & Open PR (dry run first), Merge into Squad Line.
- **Squad lines**: lines from your tickets' PRs plus ones you add; tickets, repositories, drift and merge history. Sync Master, Deploy, Release-merge and Merge Tickets each open a sheet.
- **Staging**: `hatch deploy --targets`, grouped, with app links; Deploy and Turn On per target.
- **Workspaces**: `hatch clean --all --dry-run` under `$HATCH_WORK_ROOT` (default `~/work`). Select workspaces and **Delete** (`hatch clean <paths> --yes`), or **Clean** › Clean Stale (`hatch clean --yes`, idle 14+ days) or Clean All Safe (`hatch clean --all --yes`); each asks first. Those only remove a workspace when nothing would be lost (no uncommitted or untracked changes, unpushed commits or stash). **Clean › Force Delete Selected / Force Delete All** (`hatch clean <paths> --force --yes`) removes them anyway: the confirmation shows how many have unsaved work and names each one. Hatch never removes the workspace your shell is in. Worktrees Hatch didn't create, such as `~/work/master-fixes/*`, aren't touched.
- **Account**: each credential's `whoami`; sign-in runs in Terminal (it's interactive).

At launch DevDeck loads Hatch data in the background with read-only calls: one `hatch status` per ticket in My work, then the squad lines they mention, your account, and staging targets (cached for a day). After that, a page reloads its data when opened only if it's more than 10 minutes old; **Refresh** reloads it now. Anything that changes shared state goes through a sheet: squad-merge, sync, PR and release-merge need a passing dry run first (release-merge also needs the branch name typed); deploy and instance-on show the exact command. Confirmed commands run as jobs: a tab in the bottom log, a "Running" sidebar section, and a notification when they end. Deploy and instance-on can be left with Stop Waiting (Jenkins carries on); merges can't be cancelled midway.

Not available from hatch, so not shown: who/what is on a staging target and whether it's on, Jenkins stage progress, approval counts, replying to review threads, Hawk sign-off, translations.

### Bugs and your plate

- **Bug pool**: every bug in the desk snapshot (backlog bugs, the ones with test records, and tickets in upcoming releases), in a table with priority, area, Jira status, age, effort, fix state, PRs and plate stage. Saved views: All, Quick wins, Urgent, Stale > 6 months, Waiting on others. Group, sort, search, hide what's already on your plate.
- **Triage** (select one or more rows): effort (or press E / M / H; D marks the selection as duplicates), area, setup, note, waiting on, duplicate of. These are your own edits and win over the snapshot.
- **Add to plate** (⌘P or the inspector button): pick the release you're aiming at (this adds the ticket to that release in the desk file). Each release shows its countdown and how many items you already have there; more than your usual number (Settings) shows a warning.
- **Flow**: your open tickets by delivery phase, with a count per phase along the top: Open → Review → Ready for review → Under testing → Pre-Prod → Regression. The phase comes from the Jira status (Waiting for Review / Code Review → Review; Ready to Test, Ready for Integration testing, QA in Progress, Under UAT → Under testing; Pre-Prod Ready → Pre-Prod; Ready for Regression, Ready for Release, Awaiting Prod Sanity → Regression; anything else → Open). Done tickets leave the board, and Open tickets show only once they have a PR. ← / → move a ticket by hand (right-click for any phase); the move holds until its Jira status changes phase, then clears itself, and **Back to Jira stage** undoes it. "Ready for review" has no Jira status, so tickets only get there by hand. A filter above the counts narrows the board to **Bugs** (Bug + Defect), **Tasks & stories** (tasks, stories, FE/BE development, sub-tasks, epics) or **Other**; the phase counts follow it and the choice is remembered. PRs are grouped by repo with short names (`eui-fe: #321, #322 · AppV1: #3098`), with a GitHub search link when none is known. Moves are kept in the desk file's `flow` object.
- **My plate**: a board (Picked → Reproducing → Fixing → In review → In squad → On staging → In release), one row per release, or a list: a table of every open item you can sort by any column (click a header; double-click a row to open it). **Search** filters both by key, title, area, notes, next step, release or branch. Every ticket in an upcoming desk release is on the plate under that release, whether or not you added it. Drag a card to another column to change its stage, or to another release's row to move it to that release (in the desk file). Items move forward by themselves when `hatch status` shows a branch, PR, squad merge, deploy or release merge, unless you set the stage yourself (the card then says what the signals say). Untracked work lists Hatch tickets that aren't on the plate.
- **Ticket page** (the same page from the plate, the pool and My work): stage and release, full pipeline, next step with its action (Start working, Push & open PR), repro, setup checklist, test-case table (✓ / ✗), notes, links (VS Code, Ask Claude in the worktree, Finder, Jira), release gate, then Hatch's repositories, worktrees, Flock, gates, review threads and deployments. The ⋯ menu has Block, Drop, Comment draft (impact area, PR, problem, fix and test cases, to copy into Jira) and Mark shipped. A ticket that isn't on the plate shows Add to Plate; one Hatch doesn't track yet shows Load from Hatch.
- **Timeline**: the ticket page shows the full ticket timeline (see Ticket timeline below), with the next step's action in the Next step box and the toolbar.
- **Start working** runs `hatch start KEY -r … [--use-workspace --yes]` after a confirm sheet that checks the chosen checkout is clean and not on another ticket's branch. It can open VS Code and start Claude in Terminal afterwards.
- **Done this month**: what you shipped in the last 30 days, with release, effort and cycle time.

The plate lives in `~/Library/Application Support/DevDeck/plate.json` and holds only your workflow: stage, next step, repro, setup checklist, test cases, notes, worktree, a pasted release PR link and when you posted it. Which release a ticket is in, its title, Jira status, PRs, branch and its effort / area / setup / note come from the desk file, so every page agrees. Changing a release or one of those triage fields from DevDeck writes the desk file (format kept, `exportedAt` updated).

A ticket's key (the small SSE-… under its title) opens it in Jira, anywhere it appears. Ticket keys, branch names, SHAs, release names and error codes can be selected, and right-click › Copy copies them. Plate cards and rows have Copy Key / Copy Branch / Copy Worktree Path in their menus.

### Ticket timeline

Every ticket goes through the same ten steps. The ticket page shows them with a detail line each; tables (a release, My work) show a compact row of dots with each step's name under its dot (hover for the detail). Tickets fixed in one PR share one timeline.

1. **Branch**: the work branch is pushed.
2. **PR**: the ticket PR into the squad line is open (`#5843 open → sse-squad-…`).
3. **Review**: the gates squad-merge checks: Flock approved on the latest commit, docs, and the desk's checks (CI, code-owner approval, Hawk, manual cases). Blocked while Flock findings are open.
4. **Squad**: merged into the squad line (line and short sha).
5. **Staging**: the line deployed to staging. Optional: marked skipped once the ticket moves on without a deploy.
6. **Release PR**: the squad line → `release/<date>` PR exists (the desk's `releasePrs`, or a link you pasted). Action: Open Release PR… (`hatch pr <line> --remote --destination release/<date> --repo …`, dry run first, only repos with commits on the line, never a second PR).
7. **Announce**: posted in the release channel. Action: Announce… shows the post (Destination Branch, Source Branch, JIRA, PR = the release PR; several tickets or repos become bullets) with Copy, Open channel (set the link in Settings › Links) and Mark posted. Also done when the desk notes say it was announced. DevDeck never posts to Slack.
8. **Release Flock**: Flock's review of the release PR. Action: Start Flock Review… (`hatch flock start <line> --repo <owner/repo>`), behind a confirm because it spends a review. Hatch reports nothing on promotion PRs, so the verdict comes from the desk (`releasePrs[].flock`); a review you started shows as running.
9. **Release merge**: the release managers merge the release PR. DevDeck only shows it.
10. **Shipped**: the release date has passed with the ticket merged in.

### Jobs and notifications

- **Jobs** (bottom of the rail): every Hatch job and running service command of this session.
- **Notifications** (Alerts, bottom of the rail): jobs that finished or failed, and a warning 3 h before a cutoff while plate items in that release aren't merged yet. Both can be turned off here or in Settings.
- **⌘K** finds any page, ticket, release or service, and runs service commands by name (commands that ask first open their page instead).

### Desk section

The Desk area of the sidebar shows a personal Cutoff Desk (a release/work tracker kept outside this repo):

- **Releases**: upcoming release branches with a countdown to each merge cutoff, and the tickets in each with their PRs, Jira status and release-gate checks (hover for the list). Click a release (or pick it in the sidebar) for its own page: cutoff, how many tickets are merged into their squad line, then a table with one row per fix (tickets fixed in one PR share a row): ticket titles, the Jira status per ticket (the key under each title opens Jira), the stage (pipeline and "Merged · line" / "To merge · …"), the Squad PR (the ticket PR into the line, muted once merged), the Release PR (squad line → release branch, from the desk's `releasePrs`; "Not opened" once squad-merged) and the gate checks (n/m, hover for each). Sort by ticket, stage, Jira or gate (failing first); double-click opens the ticket; right-click opens Jira, the squad PR or the release PR, or copies keys or the branch.
- **Work**: work items with their notes, tickets (Jira status, fix state, test effort) and todos. Lists over 8 tickets start collapsed.
- **Todos**: grouped by work item; filter by status, owner, work item.

Every list (Bug pool, My plate list, Backlog, Todos, My work, Workspaces, Done this month, a release's tickets) is the same table: search on the right of the filter bar, click a header to sort (up to 3 keys, numbered; kept between launches; Reset returns to the default), double-click or Return opens a row, right-click for actions, and a count and sort summary along the bottom.
- **Backlog**: open Jira tickets in lanes (In progress, Review & QA, To do, Waiting / deferred).

Every list has a **Filter** menu that adds removable "field is value" pills (Difficulty, Type, Priority, Lane, Jira status, Fix state, Area, …), plus quick difficulty toggles with counts on Backlog and Bugs. Filters are remembered per page. Click a row to open the ticket in Jira.

Everything on these pages comes from one file, `~/.config/devdeck/cutoff-desk.json`, which DevDeck reloads whenever it changes. It is the source of truth for releases and tickets. Two writers keep it current: DevDeck's own sync (below) and, optionally, Claude sessions with the desk skill. DevDeck also writes it when you move a ticket to another release, set a bug's effort, area, setup or note, or add a release by hand. Every write re-reads the file, changes only its own fields, keeps the 1-space JSON indent and unknown fields, and replaces the file atomically (`.tmp`, then rename); a sync that changes nothing doesn't write.

#### Desk sync

**Sync Desk** (tray icon in every Desk page's toolbar) fetches, read-only:

- **Jira**: `assignee = currentUser() AND (statusCategory != Done OR updated >= -30d)` (editable in Settings) over the REST API with your email and API token, every page; plus the tickets in desk releases that this search doesn't return.
- **GitHub**: your open PRs and those updated in the last 30 days, through `gh api graphql` (number, state, review decision, head and base branch). A PR belongs to every ticket key (`ABC-123`) in its title or head branch. Promotion PRs (base `release/…`) are skipped: they are the Claude-tracked release PRs.

It runs on launch, every N minutes (Settings › Desk sync; 0 = only on launch and from the button) and from the button. The check / warning icon next to it shows when each source last synced and any error, with a hint for what to fix (missing token, `gh` not signed in, bad JQL). A failed fetch changes nothing in the file.

**Who owns what in the desk file:**

| Field | Written by |
|---|---|
| `backlog` membership: your open assigned issues that aren't in a release (done ones and ones no longer assigned drop out; an item's other fields, such as `notes`, stay while it's listed) | DevDeck (Jira) |
| Per ticket in the backlog or a release: `jiraStatus`, `type`, `priority`, `labels`, `fixVersions`, `updated`, `url`, and `title` (Jira's summary, also on release tickets); `backlogAt` | DevDeck (Jira) |
| `prs[]` entries it finds: `state` (`open` / `merged` / `declined`), `review` (`approved` / `changes_requested` / `review_required`), `url`; adds open or merged PRs that aren't listed; never removes one. A release ticket's `branch` when it has none. A release ticket's squad line → release PRs (found by searching PRs into each release branch shipping within 45 days; matched by head = the ticket's squad line, a title naming the ticket, or already listed on it) go into `releasePrs` with GitHub's state, and out of `prs` | DevDeck (GitHub) |
| Releases with `"source": "manual"` (Releases › Add Release; their dates are editable and an empty one can be deleted on its page) | You, in DevDeck |
| Releases from the calendar, which tickets are in which release, `status`, `notes`, `squadLine`, `releasePrs`, `checks`, `work` (and collections), `todos` | Claude (optional) |
| `testing` (effort, area, setup, fix note) and release moves | You, in DevDeck, or Claude |

A manual release gets the id Claude's calendar sync uses (`release/07dec2026` → `r-07dec2026`), so when the calendar later brings the same release, Claude fills in that record instead of adding a second one.

#### Claude, optional

A Claude Code session with the desk skill adds what DevDeck can't fetch: the release calendar (from a Slack canvas), which tickets go into which release, release PRs and gates, work items, todos and **collections** (ranked lists of tickets, made on request). Install it once:

```bash
mkdir -p ~/.claude/skills && cp -R claude/skills/cutoff-desk ~/.claude/skills/
cp claude/skills/cutoff-desk/config.example.json ~/.config/devdeck/desk-skill.json   # then fill in your values
```

Then ask Claude to "sync the desk" or "add a todo". The skill reads `~/.config/devdeck/desk-skill.json` for your Jira site, GitHub org and calendar canvas, so nothing personal lives in the skill. Without Claude every page still works; Collections and the calendar simply stay empty.

### Playwright actions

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

### Code layout

```
Sources/DevDeck/
  DevDeckApp.swift       App, scenes (window + menu bar), quit handling, snapshot debug hooks
  ShellEnvironment.swift login-shell env capture
  ProcessSpawner.swift   posix_spawn + process group + pipes + cancel
  ActionModel.swift      action.json / views.json schema + loader
  ActionStore.swift      runs, batched logs, status probes, pending start/stop, hotkey wiring
  HotKeys.swift          Carbon global hotkeys
  Views.swift            main window, detail routing, menu bar panel
  Sidebar.swift          sidebar sections and row play buttons
  OverviewView.swift     Overview page
  CheckoutView.swift     checkout pages: service rows, action bar, branch labels
  LogPane.swift          tabbed log pane
  Theme.swift            colors, status badges, icon buttons
  ThemeArt.swift         per-theme artwork: folder, picker, sidebar character and blurred main-pane photo
  ThemeExtras.swift      colour seeds for the generated themes
  HatchModels.swift      decodable hatch --json output
  HatchStore.swift       runs hatch, lazy per-page loading, jobs
  HatchViews.swift       Hatch pages (My work, ticket, squad lines, staging, workspaces, account)
  HatchSheets.swift      confirm sheets with dry runs (PR, squad-merge, sync, deploy, release)
  Components.swift       Shared v2 components (tags, pipeline strip, filter bar, cards, confirm sheet…)
  ComponentsGallery.swift Hidden debug:components page showing them all
  DeskViews.swift        Desk pages (releases, work, todos, backlog) from ~/.config/devdeck/cutoff-desk.json
  AreaPages.swift        Jobs, Notifications and Bugs pages, job strip, ⌘R page refresh
  PlateStore.swift       plate.json (local workflow per ticket), stage signals, following the desk, the bug pool
  DeskWriter.swift       format-preserving edits of cutoff-desk.json (release moves, testing fields)
  DeskMerge.swift        what a sync may change in cutoff-desk.json (Jira, GitHub, manual releases)
  DeskSync.swift         desk sync: Jira REST + gh fetches, token file, schedule, toolbar, Settings section
  ReleaseEditSheet.swift add a release by hand / change its dates
  BugsViews.swift        Bug pool, triage inspector, Add to plate, My plate board/list, Done this month
  PlateItemView.swift    one plate item and its sheets (Start working, release, drop/block, comment draft)
  ReleasePage.swift      per-release page
  CommandPalette.swift   ⌘K
  DailyLog.swift         task states, commitments, the append-only task log, Daily log and task pages
  Notifier.swift         notifications + the Notifications page
  SettingsView.swift     Settings window
actions/                 one folder per action; _tmux/svc.sh and _aws/fetch-keys.sh are shared helpers
scripts/build-app.sh     .app bundling
docs/hatch-ui.md         Hatch CLI inventory and UI design notes
docs/verifying-changes.md  how to check a change (build, screenshots, fake actions)
claude/skills/cutoff-desk  optional Claude Code skill that writes the desk file (calendar, todos, collections)
CLAUDE.md                developer notes and rules (loaded by Claude Code)
Brewfile                 tools for a new Mac
```

## Navigation and small helpers

- **Back / Forward**: toolbar arrows or ⌘[ / ⌘]. Nested pages (a plate item, a Hatch ticket) also have a "‹ My plate" / "‹ My work" link at the top.
- **Releases**: the Releases sidebar lists Upcoming, Later and Shipped releases; the page shows only the release you pick (opens on the next cutoff).
- **Bug pool sorting**: click a column header to sort by it. The earlier keys stay as tie-breakers (up to 3), and each sorted header shows its place and direction, e.g. `Effort 1↑`, `Pri 2↑`. Reset in the footer.
- **Flock**: the ticket page links to the Flock review for each open PR that has one.
- **Git status**: each service card on a checkout page shows the checkout's state (`clean`, `3 changed`, `↑2`, `↓1`, conflicts). Click it for the changed files: each with its state (M/A/D/R/?/U) and tags for `package` files (package.json, lockfiles, node_modules), `submodule` and `staged`, plus the raw `git status` text on the Raw tab. Discard throws away one file, the selected files or all of them after a confirmation: tracked files go back to the last commit, new files are deleted, submodules are reset to the recorded commit, and ignored files are never touched. The pill itself only reads: it runs `git --no-optional-locks status` every 30 s while visible. Hatch › Workspaces has the same pill per repository in its Changes column.

## App icon

A minimalist dusk landscape drawn in code by `scripts/make-icon.swift`. To change it, edit the script, then run `swift scripts/make-icon.swift Resources/AppIcon.png` and rebuild `Resources/AppIcon.icns` with `sips` + `iconutil` (see the script header).

## Appearance

Settings (⌘,) › Appearance: **Theme** is a grid of 13 themes, each with a light and a dark version: Default, Graffiti, Blueprint, Terminal, Confetti, Galaxy, Japan, Tokyo, Paris, Anime, Thunder, Kimono and Racing. Every theme colours the icon rail, the sidebar and the main pane apart. **Theme art**: up to two images per theme in `~/.config/devdeck/theme-art/`, never in the repo. `<theme>.<ext>` is the background photo: it fills the whole window once, blurred, title bar included (`PhotoBackdrop`), with the sidebar and main pane floating on it as rounded, frosted panels (Image, Blur and Darkness sliders). `<theme>-character.<ext>` (a transparent PNG) stands at the bottom of the sidebar, nudged right (Size and Opacity). Every image added is kept in `<theme>/<kind>/` (the chosen one named in `.selected` and copied to the flat file); when a theme has more than one, Settings lists their thumbnails as a radio list to switch between them. Every slider is saved per theme (`ArtSettings`). A theme with a background also takes its colours from it (`PhotoColors`, `ThemeSeed.tinted`): page and sidebar lean toward the photo's tone, and the accent becomes its most vivid colour, adjusted to stay readable. Themes with art show a photo icon in the grid. **Mode** forces Light or Dark or follows the system. Default is tuned by hand; the others are mixed from a seed per mode in `ThemeSeed.extraSeeds` (`ThemeExtras.swift`), and `ThemeTests` checks each keeps text readable. Debug: `DEVDECK_SNAPSHOT_COLORS=<theme>` renders a screenshot in that theme without changing the saved setting.

## Flock column

Every ticket table has a **Flock** column with the latest Flock review of the ticket's PRs (worst PR wins): Clean, *N* open (red when any is high), Reviewing, Re-verifying, Re-verify, Failed or Not reviewed; the tooltip has the high / medium / low counts. DevDeck reads it from Flock's MCP server (`list_reviews`, `get_review_status`; read-only, refreshed every 5 minutes) with the API key saved in Settings › Flock (kept in `~/.config/devdeck/secrets/flock-api-key`). Without a key it falls back to what `hatch status` reports. Debug: `DEVDECK_FLOCK_KEY` supplies the key for a run.

