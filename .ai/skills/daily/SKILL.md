---
name: daily
description: Daily routine - ingest anything new, short brief with what is due. Use when the user says "daily" or types /daily.
---
Daily routine for this vault:

0. If `inbox/` holds files, run `./scripts/sync-cycle.sh` (or at least `./scripts/convert-inbox.sh`) first; it is safe to repeat and never overwrites. Obsidian Git has to push the new raw files before the scheduled ingest sees them, but an interactive ingest can use them straight away.
1. Run the Ingest operation (`.ai/skills/ingest/SKILL.md`) on whatever `scripts/search.sh pending` lists. (Don't pull in the owner's Obsidian folder: Obsidian Git does.)
2. Give a short brief (12 lines or fewer):
   - what was added since yesterday (from `wiki/log.md`)
   - one connection between a new item and something older in the wiki
   - what is due: `scripts/search.sh due 14` (pages whose `review_by` date is within 14 days or past; lead with the nearest deadline) and `scripts/search.sh stale 90`
   - the document inbox: files waiting in `inbox/` or `inbox/needs-review/`, and anything the mirror refused or flagged
   - the capture queue: how many claims still rest on unsaved web pages, and any clip that has no page text and needs re-clipping (both are in the `note external` lines of `scripts/check-vault.sh`)
3. Leave the edits uncommitted for Obsidian Git unless the user asks you to commit (message `Daily: <date>`). Never push unless asked.

Any extra text after the skill name is additional instructions for this run.
