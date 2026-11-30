---
name: weekly
description: Weekly review - lint the wiki, surface themes, tensions and open questions. Use when the user says "weekly" or types /weekly.
---
Weekly review for this vault:

1. `git pull --rebase --autostash`.
2. Run `scripts/build-index.sh`, then the **Lint** operation from `.ai/rules/operations.md`. Start from `scripts/check-vault.sh` (broken links, frontmatter, index gaps, raw/ changes), `scripts/search.sh orphans` and `scripts/search.sh stale 90`; check-vault also lists claims marked `(external, not saved: <URL>)`. Fix safe issues and list the rest, then rebuild the index if you changed pages.
3. Review `wiki/log.md` for the last 7 days and report:
   - the themes that came up
   - new tensions or contradictions between sources
   - open questions worth a `synthesis/` page
   - `raw/` files that were never ingested
   - claims still marked `(external, not saved: <URL>)`, grouped by URL, and which of those URLs now have a clip in `raw/`
4. Suggest up to 3 sources worth clipping next, based on gaps.
5. Count the pages in each `wiki/` folder. If any folder has more than about 30, follow "Organising growth" in `.ai/rules/operations.md`: propose topic subfolders with a table of which pages would move, and wait for the user's OK. Do not move anything unprompted.
6. Commit with message `Weekly review: <date>`. Do not push unless the user asks. If git cannot run or commit here (sandbox), leave the edits uncommitted and say so; never try to bypass the sandbox.

Any extra text after the skill name is additional instructions for this run.
