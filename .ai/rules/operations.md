# Operations

## 1. Ingest (default when new files appear in `raw/`)
0. If `inbox/` has files waiting, `scripts/convert-inbox.sh` (also run by `scripts/sync-cycle.sh` and the scheduled ingest) converts them into new `raw/` files; run it when the owner asks or in a daily run, and report what ended up in `inbox/needs-review/` (its `.reason.txt` says why). Never ingest from `inbox/`; ingest the resulting `raw/` file. A converted file's `source:` is the original's path, not a URL, and its first body line links the original.
1. Find the queue with `scripts/search.sh pending`: every file in `raw/` (any type except README) that no `wiki/sources/` page lists in `raw:`. The `raw:` list is the index of record; the log is only history. Read the new raw file(s). When you are done, run `scripts/search.sh pending` again: every file you worked on must be gone from it.
   - If a raw file has the same URL as an existing source page (hand-written stubs call it `url:`, Web Clipper output calls it `source:`), treat it as an **enrichment**: update that page, add the new path to its `raw:` list, and re-check its claims against the full text. Do not create a second source page.
   - The Web Clipper always creates a new file; it never updates an earlier clip. Re-clipping an article is therefore an enrichment of the existing source page (match by URL), never a new page.
   - If the owner deliberately renames or removes raw files, they record the commit in `scripts/raw-allowlist.txt` and `wiki/log.md`; update the affected `raw:` lists to the new paths. Never do this yourself.
   - Clipper output may have authors as wikilinks or job titles. Fix this on the wiki page only (never edit `raw/`) and use the real author name.
2. Create `wiki/sources/<slug>.md` from the template. Before creating any concept or entity page, `scripts/search.sh <key terms> --layer wiki` to find an existing page to merge into.
3. For each concept/entity mentioned: update the existing page (merge, don't duplicate) or create a new one.
4. Add backlinks both ways; update affected `synthesis/` pages if the new source changes their conclusions.
   - If the new source's URL matches an `(external, not saved: <URL>)` marker anywhere in `wiki/` (`rg -F "external, not saved: <URL>" wiki/`), replace each such marker with `(see [[this-source-page]])` and re-check that claim against the clip; correct the claim if the clip differs.
5. Update `wiki/index.md` (see **Index entries** below) and append to `wiki/log.md`: the sources ingested (by page name, not raw path: `raw:` frontmatter is the record) and every page created or updated.
6. Report: pages created, pages updated, any tensions found.

### Index entries
Every page in `wiki/` has exactly one line in `wiki/index.md`, in this format:
```
- [[page-name]]: One-line description. (status-flag, status-flag)
```
- The description is one sentence, roughly 8 to 20 words, saying what the page covers or concludes, written from the page's own Summary. A reader should be able to decide from it alone whether to open the page.
- Sources: start with the author or outlet, then the topic. Note the jurisdiction where it matters.
- Status flags in brackets mirror the page's frontmatter status tags (`time-sensitive`, `needs-local-context`). Omit the brackets if there are none.
- Group under the type headings (`Synthesis`, `Sources`, `Concepts`, `Entities`), then under `###` topic subheadings (e.g. Topic A, Topic B). Add a new topic subheading when a page fits none of the existing ones. Keep entries alphabetical within a subheading.
- On every ingest: add a line for each new page, and rewrite the line for each updated page if its scope, conclusion or flags changed. Bump the index's `updated:` date.

## 2. Query
Answer questions from the wiki first, citing pages. Look things up in this order (see **Search tools** below):
1. Read `wiki/index.md`; it is short and names every page with a one-line description.
2. Search the local index: `scripts/search.sh <words>` (ranked, wiki and raw), narrowing with `--layer wiki`, `--type concept`, `--reliability primary analysis` and so on. Weigh answers by source reliability and say when a point rests only on `opinion` or `unverified` sources. Use the structured commands (`tag`, `links`, `stale`, `sql`) for questions about the vault itself.
3. Read the top wiki pages in full. Open `raw/` files only to verify or quote a specific claim.
4. Use `rg` for exact strings (a figure, a name, a filename) or if `search.sh` reports the index is unavailable.

If the answer is worth keeping, offer to save it as a `synthesis/` page. If the wiki lacks the answer, say so and suggest sources to clip.

## Search tools
- `scripts/search.sh` queries a local SQLite FTS5 index of `wiki/` and `raw/` (`.search/vault.db`, gitignored). It rebuilds the index itself whenever any file changed, so it is never stale; `scripts/build-index.sh` rebuilds it explicitly. Results are tab-separated (path, type, reliability, updated, score, snippet); lower scores rank better, and matched words in the snippet are marked «like this». Run `scripts/search.sh --help` for every command.
- Tables for `scripts/search.sh sql "…"` (read-only): `docs(path, name, layer, type, title, tags, description, updated, url, raw_refs, reliability, mtime, size)`, `links(src, dst)` (wikilinks by page name), `docs_fts` (full text), `meta`. `tags` is space-padded, so match with `tags LIKE '% time-sensitive %'`.
- Vault questions: `scripts/search.sh pending` (the ingest queue), `due 14` (pages whose `review_by` date is near or past), `stale 90` (time-sensitive pages not verified for 90+ days: `verified_on`, else `updated`), `reliability`, `orphans`.
- `rg` (ripgrep) for exact text: `rg -n -i "some phrase" wiki/`, `rg -l -F "raw/…" wiki/sources/`.
- If `search.sh` says FTS5 or python3 is missing, it falls back to ripgrep; tell the user to run `scripts/check-tools.sh`. Never install software yourself.

## 3. Lint (on request, or weekly)
Check for: broken wikilinks, orphan pages (no inbound links), pages missing from `wiki/index.md` or listed without a description, index flags out of sync with page tags, pages missing frontmatter, source pages without a valid `reliability:` (or, for `opinion`/`unverified`, without a **Claimed vs verified** section), time-sensitive facts overdue for review (`scripts/search.sh due 30`, `scripts/search.sh stale 90`), duplicated concepts or duplicate page names, raw files never ingested (`scripts/search.sh pending`). Also report anything waiting in `inbox/needs-review/` and any `note filename` lines from `scripts/check-vault.sh`. Also list every claim still marked `(external, not saved: <URL>)` (`scripts/check-vault.sh` prints them, and says which URLs already have a clip in `raw/`); these are not errors, but they are the to-do list for what to clip next. Fix what's safe; list the rest.

### Organising growth (part of Lint)
When any `wiki/` folder (`concepts/`, `entities/`, `sources/`) holds more than about 30 pages, **propose** topic subfolders instead of moving anything (for example `concepts/topic-a/`, `concepts/topic-b/`), using the pages' `tags:` as the guide.
- Give the owner a table: current path -> proposed path, plus the proposed folder names. Wait for explicit approval before moving any file.
- Obsidian links by filename, so `[[wikilinks]]` keep working after a move. Page names must stay unique across the whole vault.
- After approved moves, update `wiki/index.md` and any explicit path references (including `raw:` frontmatter, which points at `raw/`, not `wiki/`, so should be unchanged; check anyway). Use `git mv` so history follows. Then run the broken-link check and log the move in `wiki/log.md`.
- Never move anything in `raw/`.
- Growth of the two hot files: when `wiki/log.md` passes about 300 lines, or `wiki/index.md` about 150 entries, **propose** (don't do) archiving older log months or splitting the index into per-topic pages, and wait for approval.
