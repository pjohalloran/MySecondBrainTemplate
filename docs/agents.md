# Claude Code, Codex and other agents

All the rules and skills live in `.ai/`, so every agent follows the same ones. `AGENTS.md` and `CLAUDE.md` are short pointers, not copies.

## How an agent finds the instructions
- **Claude Code** reads `CLAUDE.md`, which imports the files in `.ai/rules/` (`@.ai/rules/...`), including your `.ai/rules/owner.md`.
- **Codex and other tools** read `AGENTS.md`, which tells them to read every file in `.ai/rules/` before doing anything.
- Both files repeat the non-negotiables in case a rule file is skipped: `raw/` is immutable, never push without your say-so, commit locally only as part of a skill you invoked, no personalised financial, legal or medical advice, never invent facts or sources.

If `.ai/rules/owner.md` is missing, agents are told to ask you to create it from `.ai/owner.example.md` before the first ingest.

## Skills
Skills are folders: `.ai/skills/<name>/SKILL.md`.

| Say | Skill |
|---|---|
| `/ingest` or `$ingest`, or "ingest" | file new `raw/` files into the wiki |
| `/ask <question>` or `$ask <question>` | answer from the wiki, citing pages |
| `/daily` | pull, ingest, short brief |
| `/weekly` | lint, themes, tensions, suggestions |

Any text after the name is extra instructions for that run (for example `/ingest only the newest file`). Agents that don't list skills natively open `.ai/skills/<name>/SKILL.md` and follow it, because the pointer files say to.

### Optional: native skill listing
`./scripts/link-agents.sh` creates gitignored `.claude/skills` and `.agents/skills` symlinks to `.ai/skills`, so Claude Code and Codex list the skills natively. It is optional and safe to rerun or delete.

## What agents may and may not do
- Edit `wiki/`, and `.ai/` only when you ask (rule changes are proposed, not silently made).
- Never edit, rename or delete anything in `raw/`.
- Commit locally as the last step of a skill you invoked; never push unless you ask.

## Scheduled ingest (optional, one machine only)
`scripts/nightly-ingest.sh` is a headless version of ingest for a scheduler. It pulls, finds `raw/` files not yet listed in a source page's `raw:` frontmatter, asks the agent to ingest them, then commits and pushes **only if** all safety checks pass: no `raw/` file changed, nothing outside `wiki/` was touched, and `./scripts/check-vault.sh` is green. If a check fails it leaves the edits uncommitted for you to inspect, and later runs skip until you commit or discard them.

Try it by hand first, so your agent is logged in and any macOS prompts are approved:
```bash
DRY_RUN=1 ./scripts/nightly-ingest.sh            # shows what it would ingest; changes nothing
NO_PUSH=1 ./scripts/nightly-ingest.sh            # real ingest, commit locally, no push
AGENT=codex NO_PUSH=1 ./scripts/nightly-ingest.sh
```

### Schedule it with launchd (macOS)
The job runs at **09:00 and at login**. A sleeping Mac runs nothing; if it slept through 09:00, launchd runs the missed job once on wake. Run this from the vault folder:
```bash
NAME="$(basename "$PWD" | tr -cs 'A-Za-z0-9.-' '-' | sed 's/-$//')"
PLIST=~/Library/LaunchAgents/local.$NAME.ingest.plist
sed -e "s|__HOME__|$HOME|g" -e "s|__VAULT__|$PWD|g" -e "s|__NAME__|$NAME|g" scripts/launchd/scheduled-ingest.plist > "$PLIST"
plutil -lint "$PLIST"
launchctl bootstrap gui/$(id -u) "$PLIST"
launchctl kickstart gui/$(id -u)/local.$NAME.ingest   # optional: run once now
tail -f ~/Library/Logs/$NAME-ingest.log
```
- To change the time or the agent, edit `Hour`/`Minute` or `AGENT` in the installed plist, then `launchctl bootout gui/$(id -u)/local.$NAME.ingest` and bootstrap again.
- Check `which claude codex git` matches the plist's `PATH`.
- Pushing needs your SSH key without a prompt (`AddKeysToAgent yes` and `UseKeychain yes` in `~/.ssh/config`).
- Remove: `launchctl bootout gui/$(id -u)/local.$NAME.ingest && rm "$PLIST"`.
- Enable it on one machine only, so two machines don't race each other.

If scheduling is too unpredictable (a closed laptop runs nothing), skip it and say "ingest" when you sit down: it does the same thing. On Linux, run the script from cron or a systemd timer instead; the script itself is portable bash and python.
