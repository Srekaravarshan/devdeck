# Setting up DevDeck, start to finish

DevDeck is a macOS app that runs the SurveySparrow dev stack from one window: dev services in tmux, the Docker
Org stack, daily AWS keys, Hatch (tickets, PRs, Flock, squad lines, staging), your Jira desk (releases, backlog,
bugs, the Flow board), a plate for the bugs you're on, and a daily log of your tasks.

It's new and was built quickly, so expect rough edges. If something breaks, fix it (see [Improving DevDeck](#improving-devdeck))
or send the issue to the owner.

This guide has three parts:

1. [Before you start: access to ask for](#1-before-you-start-access-to-ask-for)
2. [Set up by hand](#2-set-up-by-hand), step by step
3. [Set up with Claude Code](#3-set-up-with-claude-code): give Claude one prompt and it walks you through the same steps

When DevDeck is running, **Helpers › Setup & connections** (or **Settings › Connections**, or ⌘K "Setup") shows
every connection with a ✓ / ! / ✗ and a button that connects it: a sign-in in Terminal, a page in your browser, or
the place in DevDeck that finishes it. Come back to it whenever something looks disconnected.

---

## 1. Before you start: access to ask for

| Access | Why | How to get it |
|---|---|---|
| GitHub account in the `surveysparrow` org | Clone repos, Hatch, PRs | Your manager or the GitHub org admins |
| The DevDeck repo (`Srekaravarshan/devdeck`, private) | Clone DevDeck | Ask the owner to add your GitHub username as a collaborator |
| AWS access portal role (`https://surveysparrow.awsapps.com/start`) | Daily keys for app-v1 server | Your manager requests the role for you (approval from the AWS admins). Check by opening the portal: you should see an account and a role |
| Jira account (`surveysparrow.atlassian.net`) | Hatch's Jira commands, DevDeck's Desk sync | You have it already if you can open a ticket |
| Flock API key (optional) | Flock review status on PRs | Flock › Settings › API keys |
| Claude Code (optional) | Release calendar, todos, daily log, collections, and the guided setup below | Your Claude account; install from [docs.claude.com](https://docs.claude.com/en/docs/claude-code/setup) |

You need a Mac on Apple silicon with macOS 14 (Sonoma) or later. Plan for about an hour, most of it cloning
repos and installing dependencies.

---

## 2. Set up by hand

Each step says how to check it. The [README](README.md#set-up-a-new-mac) has the same steps with more detail
and the Troubleshooting table.

### Step 1. Command Line Tools and Homebrew

```bash
xcode-select --install
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
eval "$(/opt/homebrew/bin/brew shellenv)"
```

Check: `swift --version` and `brew --version` both print a version.

### Step 2. GitHub

```bash
brew install gh
gh auth login -h github.com -p ssh -w        # sign in with the browser; let it create and upload an SSH key
gh auth refresh -h github.com -s read:packages
```

Check: `gh auth status` shows your account, and the scopes include `read:packages`.

### Step 3. DevDeck and its tools

```bash
mkdir -p ~/Documents/personal && cd ~/Documents/personal
gh repo clone Srekaravarshan/devdeck
cd devdeck
brew bundle --file=Brewfile          # git, gh, tmux, nvm, awscli, python, Ghostty, OrbStack, VS Code
open -a OrbStack                     # once, so it installs the docker CLI
```

Check: `command -v tmux aws docker` prints three paths.

### Step 4. Shell (nvm and Node)

DevDeck reads your environment from a login shell, so nvm must load in `~/.zshrc`. Copy the nvm block from
[README › Shell setup](README.md#4-shell-setup-nvm) into `~/.zshrc`, then:

```bash
exec zsh
nvm install 24
nvm alias default 24
```

Check: `zsh -ilc 'command -v node'` prints a path inside `~/.nvm`.

### Step 5. SurveySparrow repos

```bash
mkdir -p ~/Documents/SurveySparrow && cd ~/Documents/SurveySparrow
git clone git@github.com:surveysparrow/surveysparrow.git app-v1
git clone git@github.com:surveysparrow/ss-eui-frontend.git
git clone git@github.com:surveysparrow/ss-eui-backend.git
git clone git@github.com:surveysparrow/ss-analyze-backend.git
git clone git@github.com:surveysparrow/ss-integrations-backend.git
```

Follow each repo's own README for config files and dependencies (DevDeck also has install buttons in each
service's ⋯ menu). If your folders differ, edit `actions/views.json` and the `SVC_DIR` lines in
`actions/svc-*/service.env`. Remove the optional `worktree2` / `ssf-worktree2` / `ssb-worktree2` entries
from `actions/views.json` if you don't have those worktrees.

### Step 6. Hatch

```bash
cd ~
npm config set @surveysparrow:registry https://npm.pkg.github.com
npm config set //npm.pkg.github.com/:_authToken "$(gh auth token)"
npm install -g @surveysparrow/hatch
hatch login                                        # GitHub
hatch jira login --email <you>@surveysparrow.com
hatch jenkins login
hatch aio login
```

Check: `hatch whoami` succeeds. Later, DevDeck's **Hatch › Account** page shows each sign-in with a button for
any that's missing.

### Step 7. Build and open DevDeck

```bash
cd ~/Documents/personal/devdeck
make install
open /Applications/DevDeck.app
```

Allow notifications and "control Terminal" if macOS asks. Wait for **Login shell env loaded** in the sidebar
footer, then open **Helpers › Setup & connections**. Everything from here on can be done from that page.

### Step 8. AWS keys (app-v1 server)

Needs the portal role from part 1. On **Setup & connections**, the AWS row says what's missing:

- **Set up SSO** (once) opens `aws configure sso --profile ss-dev` in Terminal. Answers:

  | Prompt | Answer |
  |---|---|
  | SSO session name | `surveysparrow` |
  | SSO start URL | `https://surveysparrow.awsapps.com/start` |
  | SSO region | `us-east-1` |
  | Registration scopes | Enter |
  | Account / role | the ones you use in the portal |
  | Default client Region | `us-east-1` |
  | Output format | Enter |
  | Profile name | `ss-dev` |

  Your browser opens to approve the sign-in.
- **Every day**: app-v1 server's **⋯ › Fetch AWS keys**. If the SSO session expired, the browser opens for you
  to approve; the keys go to `~/.config/devdeck/secrets/aws.env` and the server restarts with them.

If the portal shows no account or role for you, the request in part 1 isn't approved yet.

### Step 9. Jira for the Desk (Desk sync)

1. On **Setup & connections**, press **Create API token** on the Jira row. The Atlassian page opens; create a
   token and copy it.
2. Open **Settings › Desk sync**, press **Fill from Hatch** (copies your Jira site and email from Hatch), paste the
   token and press **Save**. It's stored in `~/.config/devdeck/secrets/jira-api-token` (0600), never in the repo.
3. Press **Sync Desk** (tray icon) on any Desk page. It also syncs on launch and every 15 minutes.

GitHub PRs on the desk use your `gh` sign-in from step 2; nothing else to do.

### Step 10. Flock (optional)

Create a key in Flock › Settings › API keys and paste it in **Settings › Flock**. The Flock columns fill in.

### Step 11. Docker and the Org stack

**Tools › Org stack › Start** starts Postgres, Redis, DynamoDB, Cassandra, SQS, OpenSearch and ClickHouse (it
opens OrbStack if needed; the first start pulls images). Start it before app-v1 server.

### Step 12. Claude Code and the desk skill (optional)

1. Install Claude Code ([docs](https://docs.claude.com/en/docs/claude-code/setup)) and sign in.
2. On **Setup & connections**, press **Install skill** on the Claude row. It copies the desk skill into
   `~/.claude/skills/cutoff-desk` and creates `~/.config/devdeck/desk-skill.json` from the example. Fill in your
   Jira site, GitHub org and the release-calendar Slack canvas.
3. In claude.ai › Settings › Connectors, connect **Slack** and **Atlassian**, so Claude can read the release
   calendar canvas and Jira.
4. Ask Claude "sync the release calendar", "add a todo", or tell it what you're working on; it keeps the Desk
   and the daily log up to date.

### Done

**Setup & connections** should show every row green (Claude and Flock are optional). Then start services from
the sidebar or **Start All** on the Overview (⌘0).

---

## 3. Set up with Claude Code

Open Claude Code in any folder and paste this prompt. Claude runs the read-only checks, runs the installs, and
stops for you whenever a sign-in, an approval or a password is needed (it never types those for you).

```text
Set up DevDeck on this Mac for me, following SETUP.md in https://github.com/Srekaravarshan/devdeck
(clone it first with `gh repo clone Srekaravarshan/devdeck ~/Documents/personal/devdeck` once gh is signed in).

Rules:
- Go step by step (Step 1 … Step 12 in part 2). Before each step, run its check; skip the step if the check passes.
- Run installs and builds yourself. For every sign-in (gh auth login, hatch login / jira / jenkins / aio,
  aws configure sso, aws sso login, Atlassian API token, Claude connectors), tell me exactly what to run or open,
  and wait for me to say done. Never type passwords, tokens or codes yourself, and never print secrets.
- Never read files in ~/.config/devdeck/secrets/; only check that they exist.
- Ask me before changing ~/.zshrc, actions/views.json or service.env, and show the change first.
- If AWS shows no account/role in the portal, stop that step and tell me to ask my manager for access.
- When DevDeck is installed, open it and have me check Helpers › Setup & connections; fix whatever is red.
- At the end, give me a table: each step, done / skipped / waiting on me.
```

---

## Improving DevDeck

DevDeck is a developer helper, and anyone using it is welcome to change it: new helpers or automations, new ways
of tracking work, layout and UI changes, backend-side helpers. Start with [CONTRIBUTING.md](CONTRIBUTING.md) and
[CLAUDE.md](CLAUDE.md) (architecture, safety rules, gotchas; Claude Code reads it too). Work on a branch, check
with `swift build` and `swift test`, and open a PR. If you'd rather not fix something, send the issue to the owner.
