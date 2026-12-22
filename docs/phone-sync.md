# Phone sync: iPhone, Safari clipping and the document inbox

The git repo stays exactly where it is (git, your remote, scripts and Obsidian Git on the Mac are unchanged). A **mirror** keeps a plain copy of the working files in a vault folder in iCloud Drive, `Obsidian/mysecondbrainmirror`, which Obsidian on the iPhone opens. The mirror has no `.git`; the phone is for capture and reading.

```
iPhone: Safari clipper -> raw/            iPhone: Files app -> inbox/
                \                               /
          iCloud: .../iCloud~md~obsidian/Documents/mysecondbrainmirror
                              |  scripts/mirror-icloud.sh (two-way)
                        repo folder on the Mac  (git, Obsidian Git, scheduled ingest)
                              |  scripts/convert-inbox.sh: inbox/ -> raw/ markdown
```

## What is mirrored
`raw/`, `wiki/`, `inbox/`, `docs/`, `.obsidian/` and `README.md` (`MIRROR_INCLUDE`). Never mirrored: `.git`, `.search`, `scripts/`, `.ai/`, Obsidian workspace files and cache, the Obsidian Git plugin folder, `.obsidian/daily-notes.json` and `.obsidian/templates.json` (a phone can create these pointing at `raw/`, which would put daily notes there), temp files. The folder is `MIRROR_DIR` (environment or `scripts/vault.conf`).

## Rules
| Situation | What happens |
|---|---|
| New or changed on one side only | copied to the other side |
| Changed on both sides | **conflict**: the repo wins; the phone's copy is kept in `~/Library/Application Support/second-brain-mirror/conflicts/<time>/` (outside both trees), and the run exits 3 so it gets noticed |
| Deleted on one side | never propagated; reported, and the other side keeps the file |
| `raw/` | the phone may **add** files (clipper saves). An existing raw file edited on the phone is put back from the repo and reported; it is never copied into the repo |
| Risky file name | refused in both directions and reported: `: \ * " < > |`, control characters, a leading space, a trailing dot or space, names over 240 bytes. `? ( ) % @` and spaces are allowed |
| iCloud conflict copy (`note 2.md` next to `note.md`) | refused and reported; compare the two and keep one |
| Modified in the last minute, or an iCloud placeholder (`.name.icloud`) | skipped this run |
| `inbox/` file the converter moved away | the stale mirror copy is moved to `.../second-brain-mirror/trash/` (the same content is in `inbox/done/` on both sides) |

Keep the vault folder on **Keep Downloaded** in Finder, so macOS does not turn files into placeholders. Leave Obsidian's paid Sync off: two sync systems on one folder make conflicts.

## Commands
```bash
./scripts/mirror-icloud.sh            # dry run: what would be copied, conflicts, refusals (the default)
./scripts/mirror-icloud.sh --apply    # do it
./scripts/sync-cycle.sh               # one full cycle: mirror in, convert the inbox, mirror out
./scripts/schedule-mirror.sh install --dry-run    # show the automatic job; add no flag to install it
```

## Clipping from Safari on the iPhone
1. Install **Obsidian Web Clipper** (App Store). In Safari, tap the leftmost address-bar button, **Manage Extensions**, switch it on; in iOS Settings > Apps > Safari > Extensions allow it on all websites ([Obsidian help](https://obsidian.md/help/web-clipper/troubleshoot)).
2. In Obsidian's iOS settings set **Paste from other apps** to Allow.
3. Use the same template as on the Mac: export it in the Mac clipper (Settings, then Export) and import it on the phone ([templates help](https://obsidian.md/help/web-clipper/templates)). If import is awkward on iOS, enter it by hand from [web-clipper.md](web-clipper.md) (note location `raw`, a date-prefixed kebab-case name, properties `title`, `source`, `author`, `published`, `created`, `description`, `tags: clippings`).
4. Choose the vault `mysecondbrainmirror` and the folder `raw`, and check the **note name** matches the Mac template (see [web-clipper.md](web-clipper.md)). Left at the default, a file keeps the page title, with capitals and accents.
5. Test with one article: it should appear in the repo's `raw/` after the next sync cycle with a date-prefixed name.

Not verified from the Mac: how the iOS clipper names its vault and folder fields. On the phone, **Obsidian Git** should be switched off for this vault (Settings > Community plugins > Obsidian Git > Disable on this device); the mirror does not carry its folder, and the phone has no repository.

## Documents from the phone (the inbox)
1. In the Files app: iCloud Drive > Obsidian > mysecondbrainmirror > `inbox`. Save or drop the document there.
2. The next cycle brings it into the repo's `inbox/`, then `scripts/convert-inbox.sh` converts it:
   - **Converted:** `raw/YYYY-MM-DD-<name>.md` with clip-style frontmatter (`title`, `source` = the original's path, `created`, `tags: clippings, document`), a line linking the original, then the text. The original moves to `inbox/done/`.
   - **Needs review:** a scan or image, an empty or garbled result, an unsupported type or a file over 50 MB. Nothing goes to `raw/`; the original moves to `inbox/needs-review/` with a `.reason.txt`. Fix it (OCR the scan, or clip the source) and drop it in again.
   - **Waiting:** a file modified in the last minute is picked up next cycle.
3. Obsidian Git commits and pushes the new `raw/` files; the scheduled ingest then turns them into wiki pages. `inbox/` is gitignored: originals never reach the remote, only the converted text does.

Needs `brew install pandoc poppler` (`./scripts/check-tools.sh` checks). Without pandoc, macOS `textutil` handles Word, RTF and HTML as plain text; PDFs need poppler. Supported: PDF, Word, OpenDocument, RTF, HTML, EPUB, `.txt`, `.md`. Tables in PDFs come out as plain lines and images inside documents are dropped; the original is always kept. Don't drop statements, ID documents or anything with account numbers into the inbox: converted text is committed and `raw/` is immutable.

## Running it automatically from Obsidian (the plan in use)
macOS stops launchd jobs, including `/bin/bash`, from reading iCloud Drive; the repo folder is not affected, only the mirror folder. So the sync runs from **inside Obsidian on the Mac**, through a tiny plugin that ships in this vault, **Second Brain sync** (`.obsidian/plugins/second-brain-sync/`, about 100 readable lines, no third-party code, no build step). A program started by an app normally acts with that app's file permissions, so if Obsidian can read the iCloud folder, the script can. This is not verified until the first dry run: if the log says "Operation not permitted", macOS refused. Limits: it syncs only while Obsidian is open on the Mac, and it is desktop-only (`isDesktopOnly`, and it also bails out on mobile). Its folder is excluded from the mirror, and only its code is tracked in git; its settings (`data.json`) are per machine and gitignored.

What it does: 30 seconds after the vault opens and then every N minutes (default 10) it runs `scripts/sync-cycle.sh` in the vault, logging to `~/Library/Logs/<vault>-sync.log`. Commands in the command palette: **Second Brain sync: Sync now** and **Sync now: dry run**. A notice appears only when something went wrong or needs a look (a conflict, a refused file name, an inbox file needing review). It starts in **dry-run mode**: nothing is copied until you turn Dry run off in its settings.

**Enable it (you do this; the agent never changes Obsidian settings):**
1. Obsidian on the Mac, with the repo as the vault: Settings > Community plugins > turn off Restricted mode if it is on > under Installed plugins switch on **Second Brain sync**. (Reload plugins, or restart Obsidian, if it is not listed.)
2. Command palette > **Second Brain sync: Sync now: dry run**. If macOS asks to let Obsidian access iCloud Drive, click Allow (once).
3. Read `~/Library/Logs/<vault>-sync.log`. A good dry run lists what would be copied and ends with `cycle done`. `cannot read ... Operation not permitted` means macOS refused: allow Obsidian under System Settings > Privacy & Security > Files & Folders (or Full Disk Access for Obsidian only), or use the fallback.
4. When the dry-run log looks right, open Settings > Second Brain sync and turn **Dry run** off. From then on it syncs for real at start-up and on the timer.
Two runs cannot overlap: the plugin runs one at a time and `sync-cycle.sh` holds a lock (a lock older than an hour is cleared). Obsidian Git is unaffected; it commits what the cycle writes. To stop it, switch the plugin off.

**Fallback:** run `./scripts/sync-cycle.sh` yourself, or let `/daily` run it. Nothing syncs while you don't.

## Other ways to run it
- A small app plus a launchd job: `./scripts/schedule-mirror.sh install --dry-run` shows it. It runs without Obsidian but is one more app to allow. Not installed.
- Full Disk Access for `/bin/bash` is not advised: every launchd shell script would get it.
The scheduled ingest (`scripts/schedule.sh`) is separate and unaffected: it works from a clone of origin and converts the repo's inbox as its first step (`CONVERT_INBOX=0` skips that).

## Running it automatically (the launchd app option, in detail)
macOS stops launchd jobs, including `/bin/bash`, from reading iCloud Drive ("Operation not permitted"). The repo folder is not affected, only the mirror folder. So:
- **Recommended: `./scripts/schedule-mirror.sh install`.** It builds a tiny app, `~/Applications/Second Brain Mirror.app`, and a launchd job that opens it every 10 minutes and at login; the app runs `scripts/sync-cycle.sh`. Only that app needs permission, and macOS asks once for access to iCloud Drive. You can revoke it in System Settings > Privacy & Security > Files & Folders. If no prompt appears and the log (`~/Library/Logs/<vault>-mirror.log`) still says "Operation not permitted", add the app under Full Disk Access instead (broader).
- **Alternative: no job.** Run `./scripts/sync-cycle.sh` yourself, or have `/daily` run it. Nothing syncs while you don't.
- **Not advised: Full Disk Access for `/bin/bash`.** Every launchd shell script would get it.
The scheduled ingest (`scripts/schedule.sh`) is separate and unaffected: it works from a clone of origin and converts the repo's inbox as its first step (`CONVERT_INBOX=0` skips that).

## Checks
`./scripts/check-vault.sh` warns (never fails) about risky file names in `raw/`, `wiki/` and `inbox/`. A new raw file passes the immutability check; an edited, renamed or deleted one fails it, which is why the mirror never copies phone edits of existing raw files into the repo.
