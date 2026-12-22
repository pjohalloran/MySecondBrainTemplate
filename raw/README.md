# raw/

Drop source material here: Obsidian Web Clipper output, transcripts, your own rough notes. Documents (PDF, Word, ...) go in `inbox/`, and `scripts/convert-inbox.sh` writes their markdown here.
Files here are **immutable**. The agent reads them but never edits them, and `scripts/check-vault.sh`
fails if an existing file here is modified, renamed or deleted (this README is exempt).

- Clip articles as markdown with the Obsidian Web Clipper (settings in the top-level README).
- A note you write yourself is fine too: give it a date-prefixed kebab-case name, e.g. `2026-01-31-my-notes-on-topic-a.md`.
- If the vault is mirrored to a phone, the phone only adds new clipper files here; an edit to an existing file is put back by the mirror, never copied into the repo.
- Never save passwords, tokens, account numbers or ID documents here. Removing them later means rewriting git history.
