---
name: ingest
description: Ingest new files in raw/ into the wiki (source page, concept/entity updates, backlinks, index, log). Use when the user says "ingest" or types /ingest.
---
Run the **Ingest** operation from `.ai/rules/operations.md`. Read `.ai/rules/` first if you haven't.

1. Run `git pull --rebase --autostash` first. If git cannot run here (sandbox, no network), skip it and say so in your report; never try to bypass the sandbox.
2. Find files in `raw/` whose path is not listed in the `raw:` frontmatter of any `wiki/sources/` page. Apply the stub/enrichment rule for same-URL files.
3. Ingest each one: source page, concept/entity updates, backlinks, synthesis updates, index, log.
   - Every source page gets a `reliability:` value and a **Reliability:** line (definitions in "Source reliability", `.ai/rules/page-conventions.md`). Social posts, vendor blogs and speculative claims default to `opinion` or `unverified` and need a **Claimed vs verified** section.
   - Index: every new page gets a `- [[page]]: one-line description. (flags)` line under the right type and topic subheading, and every updated page gets its line rewritten if its scope, conclusion or flags changed. Follow **Index entries** in `.ai/rules/operations.md`. No bare `[[page]]` entries.
   - If the new source's URL matches an `(external, not saved: <URL>)` marker in `wiki/`, replace each marker with `(see [[this-source-page]])` and re-check the claim against the clip. In your own pages, mark any claim you verified from a page that is not in `raw/` with that marker (see `.ai/rules/page-conventions.md`).
   - Before creating a concept or entity page, check for an existing one with `scripts/search.sh <terms> --layer wiki`.
4. Run `scripts/check-vault.sh` and fix any wiki problems it reports, then `scripts/build-index.sh` so search sees the new pages.
5. Report what was created or updated and any tensions found.
6. Commit with message `Ingest: <short list of sources>`. Do not push unless the user asks. If git cannot commit here (for example a sandbox blocks writes to `.git`), leave the edits uncommitted, say so clearly in the report, and never try to bypass or change the sandbox.

Any extra text the user typed after the skill name is additional instructions for this run (for example, a single file to ingest).
