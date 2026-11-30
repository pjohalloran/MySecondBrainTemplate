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
`scripts/nightly-ingest.sh` is a headless version of ingest for a scheduler. It **never touches your live vault folder**, so it cannot collide with Obsidian or Obsidian Git. It keeps a throwaway clone of `origin` in a cache folder (macOS: `~/Library/Caches/second-brain-ingest/<vault>/work`), resets it to the latest `origin` on every run, finds `raw/` files on origin that no source page lists in `raw:` yet, and has the agent ingest them there. The agent may only write under `wiki/` (Claude: enforced by its tool rules; Codex: anything else it changes is thrown away), with a turn limit (`MAX_TURNS`, 60) and a time limit (`AGENT_TIMEOUT`, 1800 s). It then commits, rebases onto origin and pushes **only if** the safety checks pass: no `raw/` file changed, nothing but `wiki/` changed, and `scripts/check-vault.sh` is green. If a push is rejected it retries once; otherwise it stops and the next run starts clean from origin. Obsidian Git pulls the result into your vault, so it must be set to pull (auto pull interval, or commit-and-sync).

Only clips already pushed by Obsidian Git are ingested; a clip you saved a minute ago is picked up on the next run. Failures are reported plainly in the log: an SSH sign-in problem is logged as an authentication failure (exit 1), a missing network as "no network" (exit 0, retried next run).

Try it by hand first, so your agent is logged in and any macOS prompts are approved:
```bash
DRY_RUN=1 ./scripts/nightly-ingest.sh            # updates the throwaway clone and lists what it would ingest; no agent, no commit, no push
NO_PUSH=1 ./scripts/nightly-ingest.sh            # real ingest and commit in the throwaway clone only; nothing pushed (inspect it; the next run discards it)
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
- Cloning and pushing need your SSH key without a prompt (`AddKeysToAgent yes` and `UseKeychain yes` in `~/.ssh/config`). The script runs ssh in non-interactive mode, so a missing key shows as an authentication failure in the log instead of hanging.
- The throwaway clone is disposable: delete the `second-brain-ingest` cache folder any time and it is recreated.
- Remove: `launchctl bootout gui/$(id -u)/local.$NAME.ingest && rm "$PLIST"`.
- Enable it on one machine only, so two machines don't race each other.

If scheduling is too unpredictable (a closed laptop runs nothing), skip it and say "ingest" when you sit down: it does the same thing. On Linux, run the script from cron or a systemd timer instead; the script itself is portable bash and python.
