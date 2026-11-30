# Customising the rules

The rules are plain markdown in `.ai/rules/`. Agents read every file there, so adapting the vault means editing text.

## Start with your owner profile
`cp .ai/owner.example.md .ai/rules/owner.md` and fill it in: jurisdiction, currency, language and spelling, your topics, and the foreign schemes or rules sources often assume. This is the main switch; most adaptation needs nothing else.

## Another country or jurisdiction
- State your jurisdiction and currency in `owner.md`. Agents then add local context where a source is about somewhere else.
- The `needs-local-context` tag marks pages whose source assumes another jurisdiction and where the local equivalent isn't on the page yet. `time-sensitive` marks rules, prices and versions that go stale. Rename or add tags in `.ai/rules/page-conventions.md`, and use the same names in `.ai/rules/operations.md` (index flags) and `scripts/check-vault.sh` (the inline-tag check) and `scripts/search.sh`'s help text.
- Put the legislation or regulator pages you rely on in `raw/` and ingest them as `primary` sources, so local rules are cited, not recalled.

## Another domain
- Topics are just tags and index subheadings (`### Topic A`). Add new ones as you clip; the agent adds an index subheading when a page fits none.
- Adjust the examples and wording in `.ai/rules/operations.md` and `page-conventions.md` if your domain needs different caution. For example, a medical vault might add "no clinical advice" next to the existing no-advice line in `git-and-safety.md`.
- Add page kinds by extending the `type:` values in `page-conventions.md`; `check-vault.sh` requires `type`, `tags` and `updated` but does not restrict the values.

## Changing a rule or a skill
1. Edit the file in `.ai/rules/` or `.ai/skills/<name>/SKILL.md`. These are the single source of truth: `AGENTS.md` and `CLAUDE.md` only point to them.
2. Keep skills short and numbered; say what to run and what to report.
3. If you add a skill, add a row to the skills table in both `AGENTS.md` and `CLAUDE.md`.
4. If you change what counts as a valid page (frontmatter, reliability values), update `scripts/check-vault.sh` and `scripts/lib/vault_index.py` to match, then run `./scripts/check-vault.sh`.

## Reliability labels
The five values (`primary`, `fact-based-reporting`, `analysis`, `opinion`, `unverified`) are defined in `.ai/rules/page-conventions.md` and enforced by `check-vault.sh`. If you change them, change both.

## Safe-guards worth keeping
`raw/` immutability, no pushing without your say-so, and "never invent facts or sources" are what make an agent-maintained vault trustworthy. Loosen them deliberately, not by accident.
