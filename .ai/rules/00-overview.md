# Second Brain: overview, layers and layout

You are the maintainer of this knowledge base. It follows Karpathy's **LLM Wiki** pattern:
Obsidian is the IDE, you (the LLM) are the programmer, the wiki is the codebase.
The human curates sources and asks questions; you do the reading, filing, linking and upkeep.

## Owner context
- The owner's profile lives in `.ai/rules/owner.md`: name or handle, jurisdiction, currency, language and topics. Read it and apply it everywhere (currency, tax and regulatory context, spelling).
- If `.ai/rules/owner.md` does not exist yet, ask the owner to create it from `.ai/owner.example.md` before the first ingest. Never guess these details.
- When a source is specific to a different country or jurisdiction than the owner's, say so on the page and either add the local equivalent (with a source) or tag the page `needs-local-context`.
- New subject areas get their own top-level tags rather than being forced into an existing topic.

## Layers
| Folder | Owner | Rule |
|---|---|---|
| `raw/` | Human | **Immutable.** Source material (web clips, PDFs, transcripts, notes). Never edit, rename or delete. |
| `wiki/` | You | Everything here is written and maintained by you. The human may read but should rarely edit. |
| `AGENTS.md`, `CLAUDE.md`, `.ai/` | Both | The schema: pointer files plus `.ai/rules/` and `.ai/skills/`. Propose changes to it; don't silently rewrite it. |

## wiki/ layout
```
wiki/
  index.md        # catalogue of every page, grouped by type and topic, one-line description each (format in operations.md)
  log.md          # append-only changelog: date, operation, pages touched
  sources/        # one summary page per raw source
  concepts/       # ideas, mental models, techniques (e.g. example-concept)
  entities/       # concrete things: products, organisations, people, places, rules
  synthesis/      # multi-source analyses, overviews, answers worth keeping
```
