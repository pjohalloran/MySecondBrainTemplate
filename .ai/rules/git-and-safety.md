# Git and safety

## Git
- The vault is a git repo synced to a private remote (`origin`). Obsidian Git may also auto-commit on the owner's machines.
- Before editing: `git pull --rebase --autostash`. After a completed operation: commit with a clear message (`Ingest: …`, `Lint: …`, `Synthesis: …`).
- Don't push unless asked; the scheduled ingest script and Obsidian Git handle pushing.
- On a merge conflict in `wiki/`, resolve it by merging both versions' content, never by discarding one. On a conflict in `raw/`, stop and ask.

## Don'ts
- Don't edit `raw/`.
- Don't invent facts or sources. Unknown = say unknown.
- Don't give personalised financial, legal or medical advice in the wiki; record what sources say and flag decisions for the owner.
