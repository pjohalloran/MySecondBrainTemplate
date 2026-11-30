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

Options (environment variables; combine as you like):

| Variable | Default | Meaning |
|---|---|---|
| `AGENT` | `claude` | `claude` or `codex` |
| `DRY_RUN=1` | off | update the throwaway clone and list what would be ingested; no agent, no commit, no push |
| `NO_PUSH=1` | off | ingest and commit in the throwaway clone only |
| `MAX_TURNS` | `60` | Claude only: stop after this many agent turns |
| `AGENT_TIMEOUT` | `1800` | stop the agent after this many seconds |
| `INGEST_STATE_DIR` | macOS `~/Library/Caches/second-brain-ingest/<vault>`, elsewhere `~/.cache/second-brain-ingest/<vault>` | where the throwaway clone and lock live |
| `INGEST_ORIGIN`, `BRANCH` | this vault's `origin` and current branch | remote URL and branch to ingest from |

Needs `git`, `python3` and the agent CLI on `PATH`. Exit codes: `0` done, nothing to do, or no network; `1` stopped for safety or a failure (see the log; nothing was pushed); `2` setup problem (unknown agent, missing tool, no `origin`).

Try it by hand first, so your agent is logged in and any macOS prompts are approved:
```bash
DRY_RUN=1 ./scripts/nightly-ingest.sh            # updates the throwaway clone and lists what it would ingest; no agent, no commit, no push
NO_PUSH=1 ./scripts/nightly-ingest.sh            # real ingest and commit in the throwaway clone only; nothing pushed (inspect it; the next run discards it)
AGENT=codex NO_PUSH=1 ./scripts/nightly-ingest.sh
```

### Schedule it with launchd (macOS)
`./scripts/schedule.sh` installs, removes and checks a per-user launchd job that runs the scheduled ingest once a day and at every login.

**Before you start**
- A Mac and the vault folder cloned from your remote (the job needs `origin`).
- `claude` or `codex` installed and logged in, and your SSH key usable without a prompt (`ssh -T git@<your git host>` works; `AddKeysToAgent yes` and `UseKeychain yes` in `~/.ssh/config`).
- Run the ingest by hand first, so any macOS prompts are approved and you see what it does:
  ```bash
  DRY_RUN=1 ./scripts/nightly-ingest.sh      # lists what it would ingest; no agent, no commit, no push
  NO_PUSH=1 ./scripts/nightly-ingest.sh    # real ingest and commit in the throwaway clone; nothing pushed
  ```

**Install**
```bash
./scripts/schedule.sh install --dry-run             # shows exactly what it would do, changes nothing
./scripts/schedule.sh install                       # asks to confirm, then installs; default 09:00, agent claude
./scripts/schedule.sh install --hour 13 --minute 30 --agent codex --yes
```
It writes `~/Library/LaunchAgents/local.<vault-folder-name>.ingest.plist` and loads it. The job also runs once right away when it is loaded. Running `install` again replaces the earlier install cleanly, which is how you change the time or agent.

**Check, logs, remove**
```bash
./scripts/schedule.sh status       # installed? loaded? schedule, last exit code, last log lines
tail -f ~/Library/Logs/<vault-folder-name>-ingest.log
./scripts/schedule.sh uninstall    # asks to confirm, unloads the job, deletes only its plist
```

**What it touches:** only that one plist in `~/Library/LaunchAgents` and the launchd job; the job writes its log to `~/Library/Logs` and keeps a throwaway clone in `~/Library/Caches/second-brain-ingest/`. `uninstall` removes the job and the plist and leaves the log and cache (delete them by hand if you like). It never changes your vault folder, your git settings or any other launchd job.

**Troubleshooting**
- *Nothing ran:* a sleeping Mac (lid closed) runs nothing. If it slept through the scheduled time, launchd runs the missed job once on wake; a Mac that was shut down runs it at the next login. If that is too unpredictable, skip scheduling and say "ingest" when you sit down.
- *"authentication failed" in the log:* the SSH key needs a passphrase prompt or isn't loaded under launchd. Fix `~/.ssh/config` as above (and `ssh-add --apple-use-keychain <key>` once), then run `NO_PUSH=1 ./scripts/nightly-ingest.sh` by hand to confirm.
- *"'claude' not found":* the job's `PATH` is `~/.local/bin:/opt/homebrew/bin:/usr/local/bin` plus the system folders. Check `which claude codex git`; if yours is elsewhere, link it into one of those folders.
- *Stopped for safety:* the log says why (the agent touched `raw/`, `check-vault.sh` failed, a push was rejected twice). Nothing is pushed, and the next run starts clean from origin.
- *Enable it on one Mac only,* so two machines don't race each other.

On Linux, run `scripts/nightly-ingest.sh` from cron or a systemd timer instead; the script itself is portable bash and python.
