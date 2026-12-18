# Contributing

1. Set up your Mac with the [README](README.md#set-up-a-new-mac).
2. Read [CLAUDE.md](CLAUDE.md): architecture, safety rules and the gotchas we've already hit. Claude Code loads it automatically, so Claude follows the same rules you do.
3. Work on a branch, not `main`:

   ```bash
   git switch -c <your-name>/<short-topic>
   ```

4. Check your change before opening a PR, following [docs/verifying-changes.md](docs/verifying-changes.md): a clean `swift build`, screenshots of the pages you changed, and fake actions for start/stop/log behaviour. Never test against the real dev services or with mutating `hatch` commands.
5. Update the docs in the same PR: [README.md](README.md) for anything a user sees, [CLAUDE.md](CLAUDE.md) for anything the next developer (or Claude) needs to know.
6. Open a PR with `gh pr create`. Describe what changed, how you checked it, and what you couldn't check.

## Ground rules

- No new dependencies without discussing it first. DevDeck is SwiftPM with no packages.
- Keep it native macOS: system controls and SF Symbols.
- The repo is private (it holds copyrighted theme art; don't make it public). Never commit secrets, tokens, personal data or new internal hostnames.
- Machine-specific paths belong in `actions/views.json` and `actions/svc-*/service.env`. If yours differ, change them on your branch only, or make the path configurable.
