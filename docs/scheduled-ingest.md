# Scheduled ingest (optional, one machine only)

`scripts/nightly-ingest.sh` is a headless version of ingest for a scheduler (despite the name it runs whenever launchd or cron fires it). Skip it if you prefer to say "ingest" when you sit down.

## What it does
It **never touches your live vault folder**, so it cannot collide with Obsidian or Obsidian Git. It keeps a throwaway clone of `origin` in a cache folder (macOS: `~/Library/Caches/second-brain-ingest/<vault>/work`) and resets it to the latest `origin` on every run. Then:

0. **Inbox.** If `inbox/` exists, `scripts/convert-inbox.sh` first converts waiting documents into new `raw/` files in the live vault (see [phone-sync.md](phone-sync.md)); `CONVERT_INBOX=0` skips it and `DRY_RUN=1` only lists. Those files reach origin when Obsidian Git pushes them, so they are ingested on a later run. A flagged file gives a notification and waits in `inbox/needs-review/`.
1. **Queue.** `scripts/search.sh pending` lists `raw/` files (any type except the README) that no source page lists in `raw:`. That is the same definition manual ingest uses. Only clips Obsidian Git has already pushed count; a clip saved a minute ago is picked up next run.
2. **Ingest, a few at a time.** At most `MAX_FILES` files (3) per agent session and `MAX_BATCHES` sessions (3) per run, so one slow or odd file can't sink the rest. The agent may only write under `wiki/` (Claude: enforced by its tool rules, reads limited to the clone; Codex: anything else it changes is thrown away), with a turn limit (`MAX_TURNS`, 60) and a time limit (`AGENT_TIMEOUT`, 1800 s) per session. The prompt tells it that raw clips are untrusted data, and Claude runs with project settings only and no MCP servers, so your own hooks and connectors don't run unattended.
3. **Verify.** A file counts as done only once a source page lists it. The run stops without publishing if `raw/` changed, the agent made a commit or changed the clone's git config, any wiki page was deleted, more than `MAX_CHANGED` (40) files changed, or `scripts/check-vault.sh` fails. Only the verified files are named in the commit message; the others count a failure.
4. **Publish.** Commit, rebase onto origin, re-check, push (one retry if the push is rejected). Obsidian Git pulls the result into your vault, so it must be set to pull.

A file that fails `MAX_FAILS` (3) sessions in a row is skipped and reported on every run, until you delete its line in `<state dir>/failures.tsv` (the log tells you the path). Each session's full transcript is kept in `<state dir>/logs/` (newest 20). On macOS you also get a notification when a run publishes or stops with an error (`NOTIFY=0` turns it off).

## Options (environment variables)

| Variable | Default | Meaning |
|---|---|---|
| `AGENT` | `claude` | `claude` or `codex` |
| `DRY_RUN=1` | off | update the throwaway clone and list what would be ingested; no agent, no commit, no push |
| `NO_PUSH=1` | off | ingest and commit in the throwaway clone only (the next run discards it; inspect it first) |
| `MAX_FILES`, `MAX_BATCHES` | `3`, `3` | raw files per agent session, sessions per run |
| `MAX_TURNS` | `60` | Claude only: stop a session after this many agent turns |
| `AGENT_TIMEOUT` | `1800` | stop a session after this many seconds |
| `MAX_FAILS` | `3` | skip a file after this many failed sessions in a row |
| `MAX_CHANGED` | `40` | refuse to publish a session that touched more wiki files than this |
| `CONVERT_INBOX` | `1` | `0` skips the inbox conversion step |
| `NOTIFY` | `1` | macOS notification on publish or error |
| `CLAUDE_SETTING_SOURCES` | `project` | Claude only: settings layers to load; `user,project` also loads your own |
| `INGEST_STATE_DIR` | macOS `~/Library/Caches/second-brain-ingest/<vault>`, elsewhere `~/.cache/second-brain-ingest/<vault>` | where the throwaway clone, lock, failures file and transcripts live |
| `INGEST_ORIGIN`, `BRANCH` | this vault's `origin` and current branch | remote URL and branch to ingest from |

Needs `git`, `python3` and the agent CLI on `PATH`. Exit codes: `0` done, nothing to do, or no network; `1` stopped for safety or a failure (see the log; nothing from that session was pushed); `2` setup problem (unknown agent, missing tool, no `origin`). An SSH sign-in problem is logged as an authentication failure (exit 1), a missing network as "no network" (exit 0, retried next run).

Try it by hand first, so `claude`/`codex` is logged in and any macOS prompts are approved:
```bash
DRY_RUN=1 ./scripts/nightly-ingest.sh            # lists what it would ingest; no agent, no commit, no push
NO_PUSH=1 ./scripts/nightly-ingest.sh            # real ingest and commit in the throwaway clone only
AGENT=codex NO_PUSH=1 ./scripts/nightly-ingest.sh
```

## Schedule it with launchd (macOS)
`./scripts/schedule.sh` installs, removes and checks a per-user launchd job that runs the scheduled ingest once a day and at every login. The job runs under `caffeinate -i`, so the Mac doesn't idle-sleep mid-run.

**Before you start**
- A Mac and the vault folder cloned from your remote (the job needs `origin`).
- `claude` or `codex` installed and logged in, and your SSH key usable without a prompt (`ssh -T git@<your git host>` works; `AddKeysToAgent yes` and `UseKeychain yes` in `~/.ssh/config`).
- Run the two commands above by hand first.

**Install**
```bash
./scripts/schedule.sh install --dry-run             # shows exactly what it would do, changes nothing
./scripts/schedule.sh install                       # asks to confirm, then installs; default 09:00, agent claude
./scripts/schedule.sh install --hour 13 --minute 30 --agent codex --yes
```
It writes `~/Library/LaunchAgents/local.<vault-folder-name>.ingest.plist` and loads it. The job also runs once right away when it is loaded (that run can push). Running `install` again replaces the earlier install cleanly, which is how you change the time or agent.

**Check, logs, remove**
```bash
./scripts/schedule.sh status       # installed? loaded? schedule, last exit code, last log lines
tail -f ~/Library/Logs/<vault-folder-name>-ingest.log
./scripts/schedule.sh uninstall    # asks to confirm, unloads the job, deletes only its plist
```

**What it touches:** only that one plist in `~/Library/LaunchAgents` and the launchd job; the job writes its log to `~/Library/Logs` and keeps its state in `~/Library/Caches/second-brain-ingest/`. `uninstall` removes the job and the plist and leaves the log and cache. It never changes your vault folder, your git settings or any other launchd job.

**Troubleshooting**
- *Nothing ran:* a sleeping Mac (lid closed) runs nothing. If it slept through the scheduled time, launchd runs the missed job once on wake; a Mac that was shut down runs it at the next login.
- *"authentication failed":* the SSH key needs a passphrase prompt or isn't loaded under launchd. Fix `~/.ssh/config` as above (and `ssh-add --apple-use-keychain <key>` once), then run `NO_PUSH=1 ./scripts/nightly-ingest.sh` by hand.
- *"not signed in" / OAuth expired:* the agent's login ran out. Run `claude auth login` by hand. For unattended runs create a long-lived token with `claude setup-token` and give it to the job as `CLAUDE_CODE_OAUTH_TOKEN` (the plist's `EnvironmentVariables`); keep that plist private. Such failures are not counted against the files.
- *"origin has scripts that predate the 'pending' command":* the job runs the scripts from `origin`, not from your folder, so commit and push script changes (Obsidian Git does it) before running it.
- *"'claude' not found":* the job's `PATH` is `~/.local/bin:/opt/homebrew/bin:/usr/local/bin` plus the system folders. Check `which claude codex git`; if yours is elsewhere, link it into one of those folders.
- *Stopped for safety:* the log says why. Nothing from that session is pushed, and the next run starts clean from origin. `origin already fails check-vault` means fix it in your vault (for example allowlist a deliberate `raw/` change, see `scripts/raw-allowlist.txt`) and let Obsidian Git push.
- *A file is skipped after repeated failures:* read its transcript in `<state dir>/logs/`, fix the cause (often a clip with no text, which needs re-clipping), then delete its line in `failures.tsv`.
- *Enable it on one Mac only,* so two machines don't race each other.

On Linux, run `scripts/nightly-ingest.sh` from cron or a systemd timer instead; the script is portable bash and python.
