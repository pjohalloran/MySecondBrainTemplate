# inbox/

Drop documents here that you want in the wiki: PDFs, Word or OpenDocument files, RTF, HTML, EPUB, plain text. On the iPhone, use the Files app (iCloud Drive > Obsidian > mysecondbrainmirror > inbox) or Share > Save to Files.

The mirror brings the file to the Mac, and `scripts/convert-inbox.sh` turns it into markdown in `raw/`, then moves the original to `inbox/done/`. Scans and other poor conversions go to `inbox/needs-review/` with a `.reason.txt` and are not ingested.

Files in here stay out of git; only the converted text in `raw/` is committed. Don't put passwords, account numbers or ID documents here.
