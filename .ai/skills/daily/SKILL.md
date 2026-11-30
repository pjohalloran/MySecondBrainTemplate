---
name: daily
description: Daily routine - pull, ingest anything new, short brief. Use when the user says "daily" or types /daily.
---
Daily routine for this vault:

1. `git pull --rebase --autostash`.
2. Run the Ingest operation (`.ai/skills/ingest/SKILL.md`) on any new files in `raw/` (it rebuilds the search index at the end; run `scripts/build-index.sh` anyway if nothing was ingested but files changed in the pull).
3. Give a short brief (10 lines or fewer):
   - what was added since yesterday (from `wiki/log.md`)
   - one connection between a new item and something older in the wiki
   - any page tagged `time-sensitive` whose `updated` date is more than 90 days old: `scripts/search.sh stale 90`
4. Commit with message `Daily: <date>`. Do not push unless the user asks. If git cannot run or commit here (sandbox), leave the edits uncommitted and say so in the brief; never try to bypass the sandbox.

Any extra text after the skill name is additional instructions for this run.
