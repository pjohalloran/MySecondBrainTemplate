# Using the vault

The loop is: **capture → ingest → ask → review**. You curate sources and ask questions; the agent does the reading, filing, linking and upkeep.

## Capture
Put sources in `raw/`:
- Articles: the Obsidian Web Clipper ([web-clipper.md](web-clipper.md)).
- Your own notes: a markdown file with a date-prefixed kebab-case name, e.g. `2026-01-31-my-notes-on-topic-a.md`.
- PDFs, transcripts and other files: drop them in. Large binaries bloat git history, so consider [Git LFS](https://git-lfs.com) for PDFs, audio and images.

## Ingest
Run your agent in the vault folder and type `/ingest` (Codex: `$ingest`), or just say "ingest". For each new file in `raw/` the agent:
1. creates a source page in `wiki/sources/` with a summary, key points and a **reliability** label;
2. creates or updates concept and entity pages (it searches for an existing page first and merges, so you don't get duplicates);
3. adds backlinks both ways and updates any synthesis pages the new source affects;
4. adds a described line to `wiki/index.md` and appends to `wiki/log.md`;
5. runs `./scripts/search.sh pending` again (the files must be gone from the queue) and `./scripts/check-vault.sh`, and leaves the edits for Obsidian Git (or you) to commit.

A raw file counts as ingested once its path is listed in the `raw:` frontmatter of a source page; `./scripts/search.sh pending` lists the ones that aren't. Nothing is committed or pushed unless you ask (or Obsidian Git or the optional scheduled job does it, see [scheduled-ingest.md](scheduled-ingest.md)).

## Ask
`/ask what do I know about <topic>?` answers from the wiki first, citing pages as wikilinks, and says plainly where the wiki has no answer. The agent reads `wiki/index.md`, then searches, then reads the best pages, and opens `raw/` only to verify a claim. It offers to save a worthwhile answer as a page in `wiki/synthesis/`.

## Daily and weekly
- `/daily`: ingests anything new and gives a short brief: what was added, one connection between something new and something older, what is due (pages whose `review_by` date is near or past, time-sensitive pages not verified for 90+ days) and the capture queue (claims waiting for a clip).
- `/weekly`: runs the lint pass (broken links, orphans, missing index lines, stale pages, never-ingested raw files), summarises the week's themes, tensions and open questions, suggests up to three sources worth clipping next, and proposes subfolders if a folder has grown large.

## Search
`./scripts/search.sh` queries a local SQLite FTS5 index of `wiki/` and `raw/`. The index lives in `.search/vault.db`, is gitignored, and rebuilds itself whenever a file changed.

```bash
./scripts/search.sh spaced repetition                    # ranked full-text search
./scripts/search.sh search "exact phrase" --layer wiki -n 5
./scripts/search.sh search memory --reliability primary analysis
./scripts/search.sh reliability                          # source pages grouped by reliability
./scripts/search.sh stale 90                             # time-sensitive pages not updated in 90+ days
./scripts/search.sh tag needs-local-context              # pages carrying a tag
./scripts/search.sh links some-page                      # backlinks
./scripts/search.sh orphans                              # pages nothing links to
./scripts/search.sh sql "SELECT type, count(*) FROM docs GROUP BY type"
./scripts/search.sh status
./scripts/search.sh search "query" --fts              # pass the query through as raw FTS5 syntax
./scripts/search.sh stale 90 --tag <tag>             # use a tag other than time-sensitive
./scripts/search.sh build                            # rebuild the index now (same as build-index.sh)
```
Use `rg` (ripgrep) for exact strings; the search script falls back to it if FTS5 is unavailable.

## Reliability labels
Every source page has a `reliability:` value for the source as a whole:

| Value | Use for |
|---|---|
| `primary` | The original or official record: legislation, a regulator page, official statistics, filings, a paper's own findings |
| `fact-based-reporting` | Journalism or reference writing reporting checkable facts from named sources |
| `analysis` | Argument built on data or research that is shown or cited |
| `opinion` | Views, experience, advice or marketing, including vendor blogs |
| `unverified` | Social posts, rumours, leaks, anonymous or unconfirmed claims |

`opinion` and `unverified` pages must have a **Claimed vs verified** section. Concept and entity pages never state those claims as fact; they say "X claims…" and link the source. Search can filter by reliability, so you can ask for answers from primary sources only.

## Status tags
Two flags live in a page's frontmatter `tags:`:
- `time-sensitive`: rules, prices, versions or dates that will go out of date. `search.sh stale` finds the ones not touched for a while.
- `needs-local-context`: the source assumes a different jurisdiction from yours (see your `.ai/rules/owner.md`) and the local equivalent isn't on the page yet.

## raw/ is immutable
Agents read `raw/` and never edit it. `./scripts/check-vault.sh` fails if any commit, or uncommitted change, edits, renames or deletes an existing file there (adding files is fine; `raw/README.md` is exempt). If you ever need to do it on purpose, add the commit's full hash, the date and the reason to `scripts/raw-allowlist.txt`, and ask the agent to log it and fix the affected `raw:` paths. Mistakes in a source (for example a wrong author) are corrected on the wiki page, not in `raw/`.

## Re-clips
The Web Clipper never edits an earlier clip: clipping the same article again creates a **new file** in `raw/`. That's fine. When a new file has the same URL as an existing source page (the clipper's `source:` property), ingest adds the file to that page's `raw:` list and re-checks the page against the new text, instead of creating a duplicate page.

## When the wiki grows
When any of `wiki/concepts/`, `wiki/entities/` or `wiki/sources/` holds more than about 30 pages, the weekly review **proposes** topic subfolders (for example `concepts/topic-a/`) as a table of current and proposed paths, and waits for your OK before moving anything. Links are by filename, so wikilinks keep working after a move; page names must stay unique across the vault. Approved moves use `git mv`, and the index and log are updated.

## Good habits
- Clip articles, not account statements or screenshots of personal documents. Never put passwords, tokens or ID numbers in the vault: `raw/` is immutable, so a secret there can only be removed by rewriting history.
- Run `./scripts/check-vault.sh` after hand edits.
- Treat the wiki as the agent's: read it freely, but ask the agent to change it so links, the index and the log stay consistent.
