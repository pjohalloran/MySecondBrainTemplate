# Obsidian Web Clipper

The [Obsidian Web Clipper](https://obsidian.md/clipper) is a browser extension that saves a web page as a markdown note. For this vault it should save clips into `raw/` with a date-prefixed, kebab-case file name and plain-text properties. Ingest then turns each clip into wiki pages.

> **What is verified and what isn't.** The filter syntax and variable names below come from Obsidian's Web Clipper documentation (`obsidian.md/help/web-clipper`). The exact layout of an exported template `.json` file, and the names of the vault and location fields in the extension's UI, are not described there. The ready-to-import file in this folder is written from the format as generally exported and has **not** been verified against a current extension. If importing fails or fields look wrong, set the template up by hand with the settings below, which takes a couple of minutes.

## Install
Install the extension for your browser from the link above (Chrome, Firefox, Safari, Edge and others are supported), pin it, and open its settings (click the extension, then the cog).

## Import the ready-made template
1. In the extension, open **Settings** (the cog) and open any template in the list.
2. Click **Import** (top right), or drag [`clipper-template.json`](clipper-template.json) onto the template area.
3. Check the result against the settings below, and choose your vault (see **Vault and location**).

## Settings, by hand
Create a new template (or edit your default one) with these settings.

**Behavior:** create a new note.

**Note name:**
```
{{date|date:"YYYY-MM-DD"}}-{{title|lower|kebab|replace:"/[^a-z0-9-]/g":""|safe_name}}
```
This gives names like `2026-01-31-an-example-article-title.md`: the clip date, then the title in lowercase kebab-case with any leftover punctuation removed. The date prefix keeps `raw/` in capture order. `safe_name` makes the name safe for the file system. If your clipper version handles a filter differently, the aim is simply a date-prefixed slug with only `a-z`, `0-9` and `-`.

**Vault and location:** choose your vault, and set the note location (folder) to `raw`. Do not use the default `Clippings` folder: ingest only looks in `raw/`. Where these two fields live in the settings screen depends on the extension version.

**Properties** (property name on the left, value on the right):

| Property | Value | Notes |
|---|---|---|
| `title` | `{{title}}` | |
| `source` | `{{url}}` | the page URL; ingest matches re-clips on it |
| `author` | `{{author}}` | **plain text**: no `[[ ]]` wrapping and no wikilink-style filter, which would create junk nodes in Obsidian's graph (job titles, names) |
| `published` | `{{published}}` | the page's publication date, when the page has one |
| `created` | `{{date}}` | the day you clipped it |
| `description` | `{{description}}` | |
| `tags` | `clippings` | a fixed tag so clips are easy to find |

The clipper has no `source` or `created` variable: they are the property **names**, filled with the `url` and `date` variables.

**Note content:** `{{content}}`. The page converted to markdown; images stay as links to the original site rather than being downloaded, so clips stay small.

**File names and iCloud.** If the vault is mirrored to iCloud for the phone (`scripts/mirror-icloud.sh`), the note name must avoid characters that break iCloud and sync tools: `: \ * " < > |`, control characters, a trailing dot or space, and names over 240 bytes. `? ( ) % @` and spaces are allowed (existing clips use them). The note name above already reduces a title to `a-z`, `0-9` and `-`, which is the safest choice, and the Safari clipper on iOS should use the same template. `./scripts/check-vault.sh` prints `note filename` for any risky name in `raw/`, `wiki/` or `inbox/`, and the mirror refuses to copy such files (it reports them). Rename a risky `wiki/` file; for `raw/`, ask the owner, because it is immutable.

## Clipping a page
Open the page, click the extension, check the title, properties and content, and click **Add to Obsidian**. The note appears in `raw/`. To capture only part of a page, select the text first, or use the highlighter.

## Check one clip
After the first clip, look at it in `raw/` and confirm:
- the file name is date-prefixed kebab-case with no spaces, `?`, `(`, `)` or `%`;
- the frontmatter has `title`, `source`, `author`, `published`, `created`, `description` and `tags`;
- `author` is plain text, not `[[Name]]`.

If the name still has odd characters, adjust the `replace` step in the note name. Existing files can stay as they are: `raw/` is immutable.

## Re-clips
The clipper always saves a **new** file; it never updates an earlier clip, even for the same URL. That's expected. Ingest recognises the same `source:` URL and enriches the existing source page instead of creating a duplicate ([usage.md](usage.md#re-clips)).

## Tips
- The first template in the clipper's list whose trigger matches the page is used. Triggers are optional; with one template you can leave them empty.
- You can keep extra templates (for example one for videos) as long as they also save to `raw/` with the same properties.
- Clip articles, not pages showing personal accounts or documents: everything in `raw/` is permanent in git history.
