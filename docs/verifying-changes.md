# Verifying a DevDeck change

DevDeck has no test target. Check every change with a build, then with screenshots the app renders of itself (no Screen Recording permission needed). Test behaviour with fake actions. Never start or stop real dev services, the Docker stack, or mutating `hatch` commands to test something.

## 1. Build

```bash
swift build 2>&1 | grep -E "error|warning|Build comp"     # must be clean
scripts/build-app.sh 2>&1 | grep -E "error|Built"
```

## 2. Screenshot a page

```bash
S=$(mktemp -d)
DEVDECK_SNAPSHOT=$S/shot.png DEVDECK_SNAPSHOT_SELECT=__overview DEVDECK_SNAPSHOT_DELAY=6 \
  timeout 15 build/DevDeck.app/Contents/MacOS/DevDeck -ApplePersistenceIgnoreState YES 2>&1 | grep -o 'snapshot: \["[^ ]*'
```

Open `$S/shot.png`. To look at a region: `sips -c <height> <width> --cropOffset <y> <x> in.png --out out.png`.

- If a run prints nothing, run it once more; a launch is occasionally too slow for the timeout.
- `snapshot: ["<Page title>` means it captured the page you asked for. If the first entry is `Item-0 35x33` and no PNG appears, you left out `-ApplePersistenceIgnoreState YES` (the app restored a closed window).
- The sidebar is always blank in screenshots. Check the same UI on the Overview (it uses the same row play buttons), or ask someone to look in the running app.
- Page ids: `__overview`, a view id from `actions/views.json`, a standalone action folder name, `hatch:home`, `hatch:squad`, `hatch:staging`, `hatch:workspaces`, `hatch:account`, `hatch:ticket:<KEY>`.
- Hatch pages run real read-only `hatch` calls; use `DEVDECK_SNAPSHOT_DELAY=10` or more.

## 3. Test behaviour with fake actions

`DEVDECK_ACTIONS_DIR` replaces the whole actions folder, and `DEVDECK_SNAPSHOT_RUN=<action id>/<command id>` runs a command 3 s after launch. A fake service whose status flips 6 s after Start:

```bash
A=$S/actions; F=$S/fake.up; mkdir -p $A/fake; rm -f $F
cat > $A/fake/action.json <<EOF
{ "name": "Fake service", "icon": "server.rack",
  "status": { "run": "[ -f $F ] && echo up || { echo stopped; exit 1; }", "intervalSeconds": 5 },
  "commands": [
    { "id": "start", "title": "Start", "icon": "play.fill", "follow": true, "run": "sleep 6; touch $F; echo started; sleep 60" },
    { "id": "stop", "title": "Stop", "icon": "stop.fill", "run": "rm -f $F" } ] }
EOF
for d in 6 16; do   # mid-start ("Starting…" + spinner), then settled ("Running")
  rm -f $F
  DEVDECK_ACTIONS_DIR=$A DEVDECK_SNAPSHOT=$S/fake_$d.png DEVDECK_SNAPSHOT_SELECT=fake \
  DEVDECK_SNAPSHOT_RUN=fake/start DEVDECK_SNAPSHOT_DELAY=$d \
    timeout $((d+8)) build/DevDeck.app/Contents/MacOS/DevDeck -ApplePersistenceIgnoreState YES 2>&1 | grep -o 'snapshot: \["[^ ]*'
  pkill -f "touch $F"
done
```

Other useful fakes:

- **Log flood** (the UI must stay responsive): a command that prints a few million lines, e.g. `for i in {1..3000000}; do print "line $i"; done`. While it runs, `sample $(pgrep -x DevDeck) 3` and check the main thread isn't busy in `CommandRun`. The screenshot should still be taken on time.
- **Partial status**: a probe that prints a detail line and exits 2.
- **tmux logic** (`actions/_tmux/svc.sh`): use a private tmux server, never the real session `ss`:

  ```bash
  printf '#!/bin/zsh\nexec /opt/homebrew/bin/tmux -S %s/sock "$@"\n' $S > $S/tm; chmod +x $S/tm
  TMUX_BIN=$S/tm SVC_SESSION=t1 SVC_LOG_DIR=$S/logs actions/_tmux/svc.sh start-all <fake service dir>
  $S/tm kill-server
  ```

  A fake service dir holds a `service.env` with `SVC_NAME`, `SVC_DIR` and `SVC_CMD` (e.g. `sleep 30`). Use `start-all` in tests: `svc.sh start` follows the log forever.

Delete the scratch folder and any leftover fake processes afterwards.

## 4. Report

Say what you saw in which screenshot, and what you couldn't check (the sidebar, real services, mutating Hatch flows). To relaunch someone's running DevDeck afterwards, follow CLAUDE.md: check it isn't running commands first.
