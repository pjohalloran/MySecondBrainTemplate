# Second Brain template

An empty personal knowledge base in the style of Karpathy's **LLM Wiki**. You clip sources into `raw/`, an AI coding agent (Claude Code or Codex) reads them and writes and maintains a linked wiki in `wiki/`, Obsidian is the viewer, and git is the sync and history.

This template contains the workflows, structure, AI rules, skills and scripts only. It holds no notes: `raw/` and `wiki/` start empty.

- `raw/`: sources you clip (immutable once committed)
- `wiki/`: pages the agent writes and maintains. Start at `wiki/index.md`.
- `.ai/`: the agent-neutral rules (`.ai/rules/`) and skills (`.ai/skills/`). `AGENTS.md` and `CLAUDE.md` are short pointers to it.
- `scripts/`: vault checks, local search, and an optional scheduled ingest.

## Setup
1. **Make your own copy.** Use this repository as a template (or clone it), then point `origin` at a **private** repository of your own. Agents read everything in the vault, so keep it private.
2. **Install the tools** (macOS):
   ```bash
   xcode-select --install        # git and python3, if not already there
   brew install ripgrep          # rg, for exact-text search and the search fallback
   ./scripts/check-tools.sh      # checks everything, including FTS5 in macOS's sqlite3, and prints fixes
   ```
   SQLite comes with macOS (`/usr/bin/sqlite3`, plus the `sqlite3` module inside python3), and both normally include FTS5, so nothing else is needed. Only if `check-tools.sh` reports FTS5 missing do you need `brew install sqlite`. On Linux, install `git`, `python3` and `ripgrep` with your package manager.
3. **Fill in your profile:** `cp .ai/owner.example.md .ai/rules/owner.md` and edit it (jurisdiction, currency, topics). Agents apply it to every page.
4. **Optional:** `./scripts/link-agents.sh` creates gitignored `.claude/skills` and `.agents/skills` symlinks to `.ai/skills`, so Claude Code and Codex list the skills natively. The pointer files tell agents to read `.ai/skills/` anyway.
5. **Open it in Obsidian:** *Open folder as vault*. To sync automatically, install the **Obsidian Git** community plugin and set: pull on startup on, auto commit-and-sync every 10 minutes, pull before push on.

## Daily use
| Action | How |
|---|---|
| Capture | Obsidian Web Clipper → `raw/`, or drop a note or PDF in `raw/` |
| File it | Run `claude` or `codex` in this folder, then `/ingest` (Codex: `$ingest`), or just say "ingest" (or let the scheduled job do it) |
| Ask | `/ask what do I know about <topic>?` |
| Daily brief | `/daily` |
| Weekly review | `/weekly` |

## Web Clipper settings
In the Obsidian Web Clipper extension, edit the template you use for articles:
- **Note location:** `raw`
- **Note name:** `{{date|date:"YYYY-MM-DD"}}-{{title|lower|replace:" ":"-"|replace:"/[^a-z0-9-]/g":""|safe_name}}`. This aims for date-prefixed kebab-case names with no spaces or `%`; if the filter syntax differs in your clipper version, the goal is simply a date-prefixed slug.
- **Properties:** set `author` to `{{author}}` as plain text. Remove the default `[[ ]]` wrapping, which creates junk graph nodes. Keep `source`, `published`, `created` and `tags: clippings`.

The Web Clipper always saves a **new** file; it never edits an earlier clip. That's fine: when a new clip has the same URL as an existing source page, ingest adds the new file to that page's `raw:` list instead of creating a duplicate.

## raw/ is immutable
`scripts/check-vault.sh` fails if any commit (or uncommitted change) edits, renames or deletes a file in `raw/`. If you ever do that on purpose, add the commit's full hash, the date and the reason to `scripts/raw-allowlist.txt` and ask the agent to log it and fix the `raw:` paths.

## Checks
`scripts/check-vault.sh` is read-only and fails if a `raw/` file was modified, deleted or renamed (`raw/README.md` is exempt), a `[[wikilink]]` in `wiki/` points nowhere, a page lacks frontmatter (`type`, `tags`, `updated`; source pages also `raw:` and `reliability:`), or a page has no described line in `wiki/index.md`. The ingest skill and the scheduled job run it before committing; run it yourself after hand edits.

`.github/workflows/check-vault.yml` runs the same check on every push and pull request when the repository is on GitHub. Delete it if you don't want it.

## Search
Agents look things up in this order: `wiki/index.md`, then the local search index, then the pages themselves, and `raw/` only to verify a claim (rules in `.ai/rules/operations.md`, "Search tools").

- `./scripts/search.sh <words>`: ranked full-text search (SQLite FTS5) over `wiki/` and `raw/`. Add `--layer wiki`, `--type concept`, `--reliability primary analysis` or `-n 5` to narrow it. `./scripts/search.sh reliability` lists sources by reliability.
- `./scripts/search.sh stale 90`: time-sensitive pages not updated in 90+ days. Also `tag <tag>`, `links <page>` (backlinks), `orphans`, `sql "SELECT …"`, `status`.
- The index lives in `.search/vault.db`. It is gitignored, rebuilt automatically whenever a file changed, and safe to delete. `./scripts/build-index.sh` rebuilds it by hand.
- `rg` (ripgrep) handles exact strings, and is the fallback if SQLite FTS5 isn't available.

## Scheduled ingest (optional, one machine only)
`scripts/nightly-ingest.sh` pulls, asks the agent to ingest any `raw/` file not yet listed in a source page's `raw:` frontmatter, then commits and pushes only if all safety checks pass: no `raw/` file changed, nothing outside `wiki/` touched, and `scripts/check-vault.sh` is green. If a check fails it leaves the edits uncommitted, and later runs skip until you sort them out.

Try it by hand first, so `claude` or `codex` is logged in and any macOS prompts are approved:
```bash
DRY_RUN=1 ./scripts/nightly-ingest.sh            # shows what it would ingest; changes nothing
NO_PUSH=1 ./scripts/nightly-ingest.sh            # real ingest, commit locally, no push
AGENT=codex NO_PUSH=1 ./scripts/nightly-ingest.sh
```

Schedule it with launchd (macOS). The job runs at **09:00 and at login**. A sleeping Mac runs nothing; if it slept through 09:00, launchd runs the missed job once on wake. Run this from the vault folder:
```bash
NAME="$(basename "$PWD" | tr -cs 'A-Za-z0-9.-' '-' | sed 's/-$//')"
PLIST=~/Library/LaunchAgents/local.$NAME.ingest.plist
sed -e "s|__HOME__|$HOME|g" -e "s|__VAULT__|$PWD|g" -e "s|__NAME__|$NAME|g" scripts/launchd/scheduled-ingest.plist > "$PLIST"
plutil -lint "$PLIST"
launchctl bootstrap gui/$(id -u) "$PLIST"
launchctl kickstart gui/$(id -u)/local.$NAME.ingest   # optional: run once now
tail -f ~/Library/Logs/$NAME-ingest.log
```
- To change the time, edit `Hour`/`Minute` (or `AGENT`) in the installed plist, then `launchctl bootout gui/$(id -u)/local.$NAME.ingest` and bootstrap again.
- Check `which claude codex git` matches the plist's `PATH`.
- Pushing needs your SSH key without a prompt (`AddKeysToAgent yes` and `UseKeychain yes` in `~/.ssh/config`).
- Remove: `launchctl bootout gui/$(id -u)/local.$NAME.ingest && rm "$PLIST"`.
- Enable it on one machine only, so two machines don't race each other.

If that's too unpredictable, skip scheduling and just say "ingest" in Claude Code or Codex when you sit down: it does the same thing.

## Running the scripts
Run them from the vault folder as `./scripts/<name>.sh` (or `bash scripts/<name>.sh`). Never `source` them or start them with `.`: that runs their `exit` inside your own shell and closes the Terminal window, so they refuse to run that way.

## Privacy
- Keep your vault repository **private**.
- Never put passwords, API tokens, ID numbers or account numbers in `raw/` or `wiki/`. `raw/` is immutable, so removing a secret later means rewriting git history.
- Clip articles, not statements or screenshots of personal documents.

## Growing past keyword search
If the vault outgrows keyword search (thousands of pages, fuzzy "what's similar to this" questions), [qmd](https://github.com/tobi/qmd) adds local vector search on top of the same files.

## License
MIT, see `LICENSE`.
