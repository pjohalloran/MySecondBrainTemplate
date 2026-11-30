# Page conventions

- Filenames: `kebab-case.md`. Link with Obsidian wikilinks by filename: `[[example-concept]]`.
- Every page starts with YAML frontmatter:
  ```yaml
  ---
  type: source | concept | entity | synthesis
  tags: [topic-a, topic-b]
  sources: ["[[source-page-name]]"]   # wiki/sources pages this draws on
  raw: ["raw/file-name.md"]           # source pages only: the raw file(s) this page summarises
  reliability: analysis               # source pages only, required: see "Source reliability" below
  verified_on: YYYY-MM-DD             # optional, time-sensitive pages: when the facts were last checked against a source
  review_by: YYYY-MM-DD               # optional, time-sensitive pages: re-check by this date (a deadline, or when a rate may change)
  updated: YYYY-MM-DD
  ---
  ```
- Status flags are real Obsidian tags, so they must live in frontmatter `tags:` (e.g. `tags: [topic-a, time-sensitive]`, `tags: [topic-b, needs-local-context]`). Don't write them as inline `#tag` in backticks, because Obsidian ignores those. Remove a flag once resolved.
- Pages tagged `time-sensitive` should carry `review_by` (a deadline or the next date a figure may change) and `verified_on` (set only when you actually re-checked the facts; `updated` changes on any edit, even a typo, so it can't say that). `scripts/search.sh due` and `stale` use them, and `/daily` reports what is due.
  - `time-sensitive`: rules, prices, versions or dates that will go out of date.
  - `needs-local-context`: the source assumes another jurisdiction than the owner's (see `.ai/rules/owner.md`) and the local equivalent isn't on the page yet.
- Then: `# Title`, a one-paragraph **Summary**, then body sections.
- Every factual claim should trace to a source page. Use `(see [[source-x]])` inline for anything non-obvious.
- A claim that rests on an external web page that is **not saved in `raw/`** (looked at, never clipped) must say so inline, right after the claim: `(external, not saved: <URL>)`. Use it in prose and in **Claimed vs verified** cells alike, never list such a page in `sources:`, and never present the claim as verified without the marker. The marker is not an error: `scripts/check-vault.sh` lists every one so the page can be clipped into `raw/` later. Use the page's canonical URL (the one the Web Clipper records as `source:`, not a short alias or redirect), so the lint can match it to a later clip. When a clip with that URL is ingested, the marker is replaced by `(see [[new-source-page]])`; if the clip has no page text, keep the marker and ask the owner to re-clip.
- Write in your own words. Short quotes only (< 15 words), never long passages from sources.
- End concept/entity pages with a `## Related` list of wikilinks.
- Mark opinions/marketing clearly, e.g. "author's view".
- Contradictions between sources: keep both, add a `## Tensions` section, never silently pick one.

### Source page template
```
# <Article title>
**Author / outlet:** … · **Date:** … · **URL:** … · **Raw file:** see frontmatter `raw:` (the only place raw paths are listed)

**Reliability:** <value>. <One line on why: who wrote it, what it rests on.>
## Summary
## Key points
## Concepts touched
## Claimed vs verified   (required when reliability is opinion or unverified)
## Caveats (bias, jurisdiction, marketing)
```

### Source reliability
Every source page has a `reliability:` frontmatter value, chosen for the source as a whole:

| Value | Use for |
|---|---|
| `primary` | The original or official record: legislation, a government or regulator page, official statistics, a company's own filings, a research paper's own findings. |
| `fact-based-reporting` | Journalism or reference writing that reports checkable facts from named sources, with editorial standards. |
| `analysis` | Argument built on data or research that's shown or cited (e.g. a data-driven blog post, a worked numerical example), even if the author has a view. |
| `opinion` | Views, experience, advice or marketing: newsletters, essays, vendor and company blogs about their own products. |
| `unverified` | Social-media posts, rumours, leaks, anonymous claims, or speculative claims nobody else has confirmed yet. |

- Social-media posts, vendor blogs and speculative claims default to `opinion` or `unverified`. Raise the level only when the page shows why.
- For `opinion` and `unverified` sources, the page's **Claimed vs verified** section lists the main claims and, for each, whether the wiki has independent support (link it) or not. Concept and entity pages must not state such claims as fact; write "X claims…" and link the source.
- If the reliability is a judgement call, say so on the Reliability line so the owner can review it.
