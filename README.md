# Second Brain template

A starter for a personal knowledge base in the style of Karpathy's **LLM Wiki**. You collect sources (articles, notes, PDFs) in `raw/`. An AI coding agent (Claude Code or Codex) reads them and writes and maintains a linked wiki in `wiki/`. Obsidian is the viewer, and git is the sync and history.

This template contains the workflows, structure, AI rules, skills and scripts only. It holds no notes: `raw/` and `wiki/` start empty.

```
you clip / drop a file ──▶ raw/            immutable sources
                             │  agent: /ingest
                             ▼
                          wiki/            sources, concepts, entities, synthesis (agent-written, linked)
                             │  /ask, /daily, /weekly, search
                             ▼
                          answers, briefs, reviews
```

## What you need
| Tool | Why | Install (macOS) |
|---|---|---|
| git | history and sync | `xcode-select --install` |
| python3 | check script and search index (standard library only) | `xcode-select --install` |
| ripgrep (`rg`) | exact-text search and the search fallback | `brew install ripgrep` |
| pandoc, poppler (optional) | the document inbox: convert PDF and Word files to markdown | `brew install pandoc poppler` |
| SQLite with FTS5 | ranked search | already in macOS's `/usr/bin/sqlite3` and in python3's `sqlite3` module; nothing to install |
| [Obsidian](https://obsidian.md) | viewing and browsing the wiki | download from the site |
| Claude Code or Codex | the agent that maintains `wiki/` | see their own install docs |

On Linux, install `git`, `python3` and `ripgrep` with your package manager. `./scripts/check-tools.sh` checks everything, including FTS5, and prints a fix for anything missing (exit 0 if all required tools are present; missing recommended tools only warn). Only if it reports FTS5 missing do you need `brew install sqlite`.

## Getting started
1. **Create your own copy.** On GitHub choose **Use this template → Create a new repository** and make it **private** (agents read everything in the vault, so keep it private). Or clone this repository and point `origin` at a private repository of your own. Then clone your copy to your machine.
2. **Check the tools:** `./scripts/check-tools.sh`.
3. **Write your owner profile.** `cp .ai/owner.example.md .ai/rules/owner.md`, then fill it in (jurisdiction, currency, language, topics). Agents read every file in `.ai/rules/`, so this shapes every page they write. Commit it.
4. **Open the folder in Obsidian** (*Open folder as vault*).
5. **Set up Obsidian Git** (optional but recommended): *Settings → Community plugins → Browse → Git*, install and enable it, then set pull on startup on, auto commit-and-sync every 10 minutes, and pull before push on. It keeps your machines in sync through git. Do not also run Obsidian's paid core **Sync** on the same folder: two sync systems editing the same files cause conflicts and duplicates.
6. **Set up the Web Clipper** so clips land in `raw/` with clean names: see [docs/web-clipper.md](docs/web-clipper.md). A ready-to-import template is in `docs/`.
7. **Your first ingest.** Clip an article (or drop a markdown note into `raw/`), run `claude` or `codex` in this folder and type `/ingest` (Codex: `$ingest`), or just say "ingest". Then open `wiki/index.md` in Obsidian.

## Daily use
| Action | How |
|---|---|
| Capture | Web Clipper → `raw/`, a note in `raw/`, or a document (PDF, Word, ...) dropped in `inbox/` |
| File it | `/ingest` (Codex: `$ingest`), or say "ingest", or let the scheduled job do it |
| Ask | `/ask what do I know about <topic>?` |
| Daily brief | `/daily` |
| Weekly review | `/weekly` |
| Search | `./scripts/search.sh <words>` |
| Health check | `./scripts/check-vault.sh` |

## Guides
- [docs/phone-sync.md](docs/phone-sync.md): optional: mirror the vault to iCloud for Obsidian on the iPhone, clip from Safari, drop documents in `inbox/` for the Mac to convert, and run it automatically.
- [docs/usage.md](docs/usage.md): the daily and weekly workflow, search, reliability labels, how `raw/` stays immutable, how re-clips work, how the wiki is organised as it grows.
- [docs/web-clipper.md](docs/web-clipper.md): install, import the template, and every setting.
- [docs/agents.md](docs/agents.md): how Claude Code and Codex find the rules and skills, and the triggers.
- [docs/scheduled-ingest.md](docs/scheduled-ingest.md): the optional headless ingest and its launchd schedule.
- [docs/customising.md](docs/customising.md): adapting the rules to another country, domain or language.
- [CONTRIBUTING.md](CONTRIBUTING.md): changing the template itself.

## What's in the repo
```
raw/                 your sources (immutable once committed)
wiki/                agent-written pages: index.md, log.md, sources/, concepts/, entities/, synthesis/
.ai/rules/           the rules agents follow (overview, page conventions, operations, git and safety, your owner.md)
.ai/skills/          ingest, ask, daily, weekly
AGENTS.md, CLAUDE.md short pointers to .ai/ for Codex and Claude Code
scripts/             check-vault, search, build-index, check-tools, nightly-ingest, schedule (launchd install/uninstall), link-agents, lock-raw, vault.conf, launchd/, lib/ (search index, timeout helper)
docs/                guides and the Web Clipper template
.obsidian/           shared Obsidian settings (no per-device state)
.github/workflows/   runs the vault check on every push and pull request
```

## Checks
`./scripts/check-vault.sh` is read-only and fails if a `raw/` file was modified, deleted or renamed (`raw/README.md` is exempt), a `[[wikilink]]` in `wiki/` points nowhere, a page lacks frontmatter (`type`, `tags`, `updated`; source pages also `raw:` and `reliability:`), or a page has no described line in `wiki/index.md`. It also lists, without failing, any claim marked `(external, not saved: <URL>)`. Exit code 0 means clean. The ingest skill runs it before committing; run it yourself after hand edits. `.github/workflows/check-vault.yml` runs it on every push and pull request when the repository is on GitHub; delete that file if you don't want it.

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
