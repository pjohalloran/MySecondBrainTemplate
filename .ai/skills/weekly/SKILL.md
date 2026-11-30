---
name: weekly
description: Weekly review - lint the wiki, surface themes, tensions and open questions. Use when the user says "weekly" or types /weekly.
---
Weekly review for this vault:

1. Run the **Lint** operation from `.ai/rules/operations.md`. Start from `scripts/check-vault.sh` (broken links, frontmatter, duplicate names, index gaps, raw/ changes, pending files, external claims), `scripts/search.sh orphans`, `scripts/search.sh due 30` and `scripts/search.sh stale 90`. Fix safe issues and list the rest. (Don't pull in the owner's Obsidian folder: Obsidian Git does.)
2. Review `wiki/log.md` for the last 7 days and report:
   - the themes that came up
   - new tensions or contradictions between sources
   - open questions worth a `synthesis/` page
   - `raw/` files never ingested (`scripts/search.sh pending`)
   - the capture queue: claims still marked `(external, not saved: <URL>)`, grouped by URL, with clips that have no page text first (they need re-clipping), then URLs that already have a full clip (ingest will link them), then URLs never clipped
   - pages past or near their `review_by` date
3. Suggest up to 3 sources worth clipping next, based on gaps and the capture queue.
4. Count the pages in each `wiki/` folder. If any folder has more than about 30, follow "Organising growth" in `.ai/rules/operations.md`: propose topic subfolders with a table of which pages would move, and wait for the user's OK. Do not move anything unprompted.
5. Leave the edits uncommitted for Obsidian Git unless the user asks you to commit (message `Weekly review: <date>`). Never push unless asked.

Any extra text after the skill name is additional instructions for this run.
