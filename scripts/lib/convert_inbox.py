#!/usr/bin/env python3
"""Convert documents dropped in inbox/ into markdown files in raw/. Standard library only.

Called by scripts/convert-inbox.sh (run it with --help). For each file in inbox/ it:
  1. extracts the text (PDF: pdftotext; Word, OpenDocument, RTF, HTML, EPUB: pandoc, or macOS textutil as a
     fallback; .txt and .md are copied as they are),
  2. checks that the result looks like real text (a scan or an empty extraction does not),
  3. on success writes raw/YYYY-MM-DD-<slug>.md with the same frontmatter shape as a Web Clipper clip and a link
     back to the original, then moves the original to inbox/done/,
  4. on a poor or failed conversion writes nothing to raw/, moves the original to inbox/needs-review/ and puts
     the reason next to it, so nothing half-converted is ever ingested.

Safety: it only ever ADDS files to raw/ (never overwrites or edits one, so scripts/check-vault.sh stays green),
never deletes anything (originals are moved), and treats every document as untrusted data: it only extracts
text, runs no macros or scripts, and follows no instructions inside a file. It leaves a file alone while it is
still syncing (iCloud placeholder, or modified in the last minute).

Exit codes: 0 done (or nothing to do), 2 setup problem, 3 done, but at least one file needs review.
"""
import argparse, datetime, os, re, shutil, subprocess, sys, unicodedata

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
INBOX = os.path.join(ROOT, "inbox")
RAW = os.path.join(ROOT, "raw")
DONE = os.path.join(INBOX, "done")
REVIEW = os.path.join(INBOX, "needs-review")

SETTLE_SECONDS = 60            # a file modified more recently than this may still be syncing
MAX_BYTES = 50 * 1024 * 1024
MIN_CHARS = 200                # fewer non-space characters than this is not a real document
MIN_CHARS_PER_PAGE = 100       # PDFs: fewer than this per page on average looks like a scan
MIN_ALNUM_RATIO = 0.5          # share of letters and digits among non-space characters; low means garbled text
TIMEOUT = 120                  # seconds per converter call

PANDOC_FORMATS = {".docx": "docx", ".odt": "odt", ".rtf": "rtf", ".html": "html", ".htm": "html", ".epub": "epub"}
TEXTUTIL_TYPES = {".docx", ".doc", ".odt", ".rtf", ".html", ".htm"}
TEXT_TYPES = {".txt", ".md", ".markdown"}
IMAGE_TYPES = {".png", ".jpg", ".jpeg", ".heic", ".tif", ".tiff", ".gif", ".webp"}


class Poor(Exception):
    """The file cannot be converted into usable text; the message says why."""


def have(cmd):
    return shutil.which(cmd) is not None


def run(cmd):
    try:
        r = subprocess.run(cmd, capture_output=True, timeout=TIMEOUT)
    except subprocess.TimeoutExpired:
        raise Poor("the converter timed out after %d seconds" % TIMEOUT)
    if r.returncode != 0:
        err = r.stderr.decode("utf-8", "replace").strip().splitlines()
        raise Poor("%s failed: %s" % (cmd[0], err[-1] if err else "exit %d" % r.returncode))
    return r.stdout.decode("utf-8", "replace")


def pdf_pages(path):
    if not have("pdfinfo"):
        return None
    try:
        for line in run(["pdfinfo", path]).splitlines():
            m = re.match(r"^Pages:\s*(\d+)", line)
            if m:
                return int(m.group(1))
    except Poor:
        pass
    return None


def convert(path, ext):
    """Return (markdown text, tool name, page count or None). Raise Poor when it cannot be done."""
    if ext in TEXT_TYPES:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read(), "copy", None
    if ext == ".pdf":
        if not have("pdftotext"):
            raise Poor("pdftotext is not installed (brew install poppler); run scripts/check-tools.sh")
        return run(["pdftotext", "-enc", "UTF-8", path, "-"]), "pdftotext", pdf_pages(path)
    if ext in IMAGE_TYPES:
        raise Poor("an image: it needs OCR first (for example scan it to a searchable PDF), then drop it in again")
    if ext in PANDOC_FORMATS and have("pandoc"):
        return run(["pandoc", "--sandbox", "-f", PANDOC_FORMATS[ext], "-t", "gfm", "--wrap=none", path]), "pandoc", None
    if ext in TEXTUTIL_TYPES and have("textutil"):
        # macOS built-in: plain text only (no headings or tables), but nothing to install
        return run(["textutil", "-convert", "txt", "-stdout", path]), "textutil", None
    if ext in PANDOC_FORMATS or ext in TEXTUTIL_TYPES:
        raise Poor("pandoc is not installed (brew install pandoc); run scripts/check-tools.sh")
    raise Poor("unsupported file type %s (supported: PDF, Word, OpenDocument, RTF, HTML, EPUB, text, markdown)" % (ext or "(none)"))


def check_quality(text, pages):
    stripped = re.sub(r"\s+", "", text)
    if len(stripped) < MIN_CHARS:
        raise Poor("almost no text came out (%d characters): probably a scan or an image-only file; OCR it first" % len(stripped))
    if pages and len(stripped) / pages < MIN_CHARS_PER_PAGE:
        raise Poor("only %d characters per page over %d pages: probably a scan or mostly images; OCR it first"
                   % (len(stripped) / pages, pages))
    alnum = sum(c.isalnum() for c in stripped)
    if alnum / len(stripped) < MIN_ALNUM_RATIO:
        raise Poor("the extracted text is mostly symbols (%d%% letters and digits): garbled encoding or a scan" % (100 * alnum / len(stripped)))
    if text.count("\ufffd") / max(len(text), 1) > 0.02:
        raise Poor("the extracted text has many unreadable characters: garbled encoding or a scan")


def slugify(s):
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode("ascii").lower()
    s = re.sub(r"[^a-z0-9]+", "-", s).strip("-")
    return s[:80].strip("-") or "document"


def yq(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def unique(directory, name):
    """A path in directory for name that does not exist yet (adds -2, -3, ... before the extension)."""
    stem, ext = os.path.splitext(name)
    p, n = os.path.join(directory, name), 1
    while os.path.lexists(p):
        n += 1
        p = os.path.join(directory, "%s-%d%s" % (stem, n, ext))
    return p


def candidates():
    """(path, settled?) for every file waiting in inbox/, outside done/ and needs-review/, oldest first."""
    out = []
    for d, dirs, files in os.walk(INBOX):
        dirs[:] = sorted(x for x in dirs if not x.startswith(".") and os.path.join(d, x) not in (DONE, REVIEW))
        for f in sorted(files):
            p = os.path.join(d, f)
            if f.startswith(".") or f.startswith("~$") or f.lower() in ("readme.md", "thumbs.db"):
                if f.startswith(".") and f.endswith(".icloud"):
                    out.append((p, "not downloaded from iCloud yet"))
                continue
            if f.lower().endswith((".crdownload", ".part", ".tmp")):
                out.append((p, "still downloading"))
                continue
            age = datetime.datetime.now().timestamp() - os.path.getmtime(p)
            out.append((p, "modified %d seconds ago, still syncing?" % age if age < SETTLE_SECONDS else None))
    return out


def humanise(stem):
    return re.sub(r"\s+", " ", re.sub(r"[_]+", " ", stem)).strip() or stem


def main():
    ap = argparse.ArgumentParser(description="Convert documents in inbox/ to markdown in raw/.")
    ap.add_argument("--dry-run", action="store_true", help="say what would happen; change nothing")
    args = ap.parse_args()

    if not os.path.isdir(INBOX):
        print("convert-inbox: no inbox/ folder, nothing to do")
        return 0
    if not os.path.isdir(RAW):
        print("convert-inbox: no raw/ folder; is this the vault?", file=sys.stderr)
        return 2

    today = datetime.date.today().isoformat()
    converted, flagged, waiting = [], [], []
    for path, wait in candidates():
        rel = os.path.relpath(path, INBOX)
        if wait:
            waiting.append((rel, wait))
            continue
        name, ext = os.path.basename(path), os.path.splitext(path)[1].lower()
        stem = os.path.splitext(name)[0]
        try:
            if os.path.getsize(path) > MAX_BYTES:
                raise Poor("larger than %d MB" % (MAX_BYTES // 1024 // 1024))
            text, tool, pages = convert(path, ext)
            check_quality(text, pages)
        except Poor as e:
            flagged.append((rel, str(e)))
            if not args.dry_run:
                os.makedirs(REVIEW, exist_ok=True)
                dest = unique(REVIEW, name)
                shutil.move(path, dest)
                with open(dest + ".reason.txt", "w", encoding="utf-8") as f:
                    f.write("%s\n\nNot converted on %s. Fix the cause and drop the file into inbox/ again "
                            "(or clip the source with the Web Clipper instead).\n" % (e, today))
            continue

        title = humanise(stem)
        raw_path = unique(RAW, "%s-%s.md" % (today, slugify(stem)))
        if args.dry_run:
            converted.append((rel, os.path.relpath(raw_path, ROOT), tool))
            continue
        os.makedirs(DONE, exist_ok=True)
        done_path = unique(DONE, name)
        shutil.move(path, done_path)              # move first: if writing raw/ fails the original goes back
        link = os.path.relpath(done_path, ROOT).replace(os.sep, "/")
        front = ("---\ntitle: %s\nsource: %s\nauthor:\npublished:\ncreated: %s\ndescription:\ntags:\n"
                 "  - \"clippings\"\n  - \"document\"\n---\n" % (yq(title), yq(link), today))
        note = ("> Converted from [[%s]] on %s with %s. The original is kept in inbox/done/ and is not stored in git.\n\n"
                % (link, today, tool))
        tmp = os.path.join(RAW, ".converting-%d.tmp" % os.getpid())
        try:
            with open(tmp, "w", encoding="utf-8") as f:
                f.write(front + note + text.strip() + "\n")
            os.link(tmp, raw_path)                # fails if the name appeared meanwhile: never overwrite a raw file
        except OSError as e:
            shutil.move(done_path, path)
            print("convert-inbox: could not write %s (%s); the original was put back" % (raw_path, e), file=sys.stderr)
            return 2
        finally:
            if os.path.exists(tmp):
                os.remove(tmp)
        converted.append((rel, os.path.relpath(raw_path, ROOT), tool))

    verb = "would convert" if args.dry_run else "converted"
    for rel, out, tool in converted:
        print("  %s: inbox/%s -> %s (%s)" % (verb, rel, out, tool))
    for rel, why in flagged:
        print("  NEEDS REVIEW: inbox/%s: %s" % (rel, why))
    for rel, why in waiting:
        print("  waiting: inbox/%s: %s" % (rel, why))
    print("convert-inbox: %s %d, needs review %d, waiting %d%s" % (verb, len(converted), len(flagged), len(waiting),
          " (dry run, nothing changed)" if args.dry_run else ""))
    if converted and not args.dry_run:
        print("convert-inbox: the new raw/ files are ingested after Obsidian Git has committed and pushed them (the next scheduled run)")
    return 3 if flagged else 0


if __name__ == "__main__":
    sys.exit(main())
