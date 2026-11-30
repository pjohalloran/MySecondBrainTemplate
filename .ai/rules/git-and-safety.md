# Git and safety

## Git
- The vault is a git repo synced to a private remote (`origin`). Obsidian Git may also auto-commit on the owner's machines.
- Before editing: `git pull --rebase --autostash`. After a completed operation: commit with a clear message (`Ingest: …`, `Lint: …`, `Synthesis: …`).
- Don't push unless asked; the scheduled ingest script and Obsidian Git handle pushing.
- On a merge conflict in `wiki/`, resolve it by merging both versions' content, never by discarding one. On a conflict in `raw/`, stop and ask.
- If git cannot run in your environment (a sandbox that blocks `.git`, no network, a read-only folder), skip the git steps, leave your edits uncommitted, and say so in your report; the owner or Obsidian Git commits them. Never try to bypass or change the sandbox.

## Don'ts
- Don't edit `raw/`.
- Don't invent facts or sources. Unknown = say unknown.
- Don't give personalised financial, legal or medical advice in the wiki; record what sources say and flag decisions for the owner.
