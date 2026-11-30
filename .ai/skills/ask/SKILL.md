---
name: ask
description: Answer a question from the wiki, citing pages. Use when the user says "ask" or types /ask followed by a question.
---
Run the **Query** operation from `.ai/rules/operations.md` for the question the user typed after the skill name.

1. Read `wiki/index.md`.
2. Run `scripts/search.sh <key words from the question>` (add `--layer wiki` first if results are noisy). It rebuilds its index automatically. Use `rg` for exact strings, or if the search script reports the index is unavailable.
3. Read the most relevant wiki pages in full; open `raw/` only to verify a claim.
4. Answer, citing pages as wikilinks, and say clearly where the wiki has no answer. At the end, ask whether to save the answer as a `wiki/synthesis/` page.
