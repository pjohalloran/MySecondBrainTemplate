#!/bin/bash
# Run as ./scripts/check-vault.sh (or bash scripts/check-vault.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/check-vault.sh" >&2; return 1; }
# Light vault health check. Exits non-zero if any of these fail:
#   1. raw/ immutability: no commit (or uncommitted change) modifies, deletes or renames a raw/ file
#   2. every [[wikilink]] in wiki/ resolves to a file in the vault
#   3. every wiki page has frontmatter with type, tags and updated (source pages also need raw:, whose files must exist,
#      a valid reliability:, and a "Claimed vs verified" section when it is opinion or unverified); review_by and
#      verified_on, when present, must be YYYY-MM-DD; page names are unique across wiki/
#   4. every page in wiki/{sources,concepts,entities,synthesis} has exactly one described line in wiki/index.md
# It also LISTS (never fails on) raw/ files no source page lists yet (`scripts/search.sh pending`), and claims marked
# `(external, not saved: <URL>)`, i.e. resting on a web page not saved in raw/ (empty clips first: re-clip those).
# Settings (the status tags) come from scripts/vault.conf.
# Usage: scripts/check-vault.sh        (run from anywhere; needs git and python3)
# Read-only: it never changes a file. Used by the scheduled ingest script and the GitHub Actions check.
set -euo pipefail
cd "$(dirname "$0")/.."

FAIL=0

# --- 1. raw/ immutability -------------------------------------------------
# Adding new raw files is fine; anything else (M/D/R/T) in history or the working tree is not.
# raw/README.md is documentation, not a source, so it is exempt.
# One-off, deliberate replacements by the owner are listed by full commit hash in
# scripts/raw-allowlist.txt (with the reason, and a matching wiki/log.md entry). Those commits are skipped.
ALLOW="scripts/raw-allowlist.txt"
hist=""
for c in $(git log --diff-filter=MDRT --format='%H' -- raw ':!raw/README.md' 2>/dev/null || true); do
  if [[ -f "$ALLOW" ]] && grep -qE "^$c([[:space:]]|$)" "$ALLOW"; then continue; fi
  hist="$hist$(git show --name-status --diff-filter=MDRT --format='commit %h %s' "$c" -- raw ':!raw/README.md')"$'\n'
done
if [[ -n "$hist" ]]; then
  echo "FAIL raw/: these commits modify, delete or rename raw files:"; echo "$hist" | grep -v '^$' | sed 's/^/  /'; FAIL=1
fi
wt="$(git status --porcelain -- raw ':!raw/README.md' | grep -vE '^(\?\?|A)' || true)"
if [[ -n "$wt" ]]; then
  echo "FAIL raw/: uncommitted changes to existing raw files:"; echo "$wt" | sed 's/^/  /'; FAIL=1
fi

# --- 2-4. wiki checks (python3 ships with Xcode Command Line Tools on macOS) --
python3 - <<'PY' || FAIL=1
import os, re, sys

sys.dont_write_bytecode = True    # importing must not leave scripts/lib/__pycache__ in the vault
sys.path.insert(0, os.path.join("scripts", "lib"))
import vault_index as vi          # shared frontmatter parser and the "pending raw files" definition

ROOT = "."
WIKI = "wiki"
PAGE_DIRS = ("sources", "concepts", "entities", "synthesis")
# Allowed source reliability values; definitions in .ai/rules/page-conventions.md ("Source reliability")
RELIABILITY = ("primary", "fact-based-reporting", "analysis", "opinion", "unverified")
problems = []

def conf(key, default=""):
    try:
        for line in open(os.path.join("scripts", "vault.conf"), encoding="utf-8"):
            m = re.match(r"^\s*" + key + r"\s*=\s*(.*?)\s*$", line)
            if m:
                return m.group(1)
    except OSError:
        pass
    return default
STATUS_TAGS = conf("STATUS_TAGS", "time-sensitive").split()

def strip_code(text):
    text = re.sub(r"```.*?```", "", text, flags=re.S)      # fenced blocks
    return re.sub(r"`[^`\n]*`", "", text)                   # inline code

def frontmatter(text):
    if not text.startswith("---\n"):
        return None
    end = text.find("\n---", 4)
    if end == -1:
        return None
    fm = {}
    for line in text[4:end].splitlines():
        m = re.match(r"^([A-Za-z_][\w-]*):\s*(.*)$", line)
        if m:
            fm[m.group(1)] = m.group(2).strip()
    return fm

# Every file name in the vault (Obsidian resolves links by file name, extension optional for .md)
names = set()
for d, dirs, files in os.walk(ROOT):
    dirs[:] = [x for x in dirs if not x.startswith(".")]
    for f in files:
        names.add(f.lower())
        if f.lower().endswith(".md"):
            names.add(f[:-3].lower())

pages = []
for d, dirs, files in os.walk(WIKI):
    for f in sorted(files):
        if f.endswith(".md"):
            pages.append(os.path.join(d, f))

# Page names must be unique (Obsidian links by file name; subfolders would hide a clash)
seen_names = {}
for p in pages:
    seen_names.setdefault(os.path.basename(p).lower(), []).append(p)
for n, ps in sorted(seen_names.items()):
    if len(ps) > 1:
        problems.append("duplicate page name %s: %s" % (n, ", ".join(ps)))

link_re = re.compile(r"\[\[([^\]\|#\^]*)(?:[#\^][^\]\|]*)?(?:\|[^\]]*)?\]\]")
for p in pages:
    text = open(p, encoding="utf-8").read()
    # 2. links
    for m in link_re.finditer(strip_code(text)):
        target = m.group(1).strip()
        if not target:
            continue  # [[#heading]] link within the same page
        base = target.split("/")[-1].lower()
        if base not in names:
            problems.append(f"broken link [[{target}]] in {p}")
    # 3. frontmatter
    rel = os.path.relpath(p, WIKI)
    fm = frontmatter(text)
    if fm is None:
        problems.append(f"missing frontmatter: {p}")
        continue
    if rel in ("index.md", "log.md"):
        continue
    for key in ("type", "tags", "updated"):
        if key not in fm:
            problems.append(f"frontmatter missing '{key}': {p}")
    for key in ("updated", "review_by", "verified_on"):
        if key in fm and not re.match(r"^\d{4}-\d{2}-\d{2}$", fm[key].strip("\"'")):
            problems.append(f"frontmatter '{key}' is not YYYY-MM-DD: {p}")
    if rel.startswith("sources" + os.sep):
        rel_v = fm.get("reliability", "").strip("\"'")
        if not rel_v:
            problems.append(f"source page has no reliability: {p}")
        elif rel_v not in RELIABILITY:
            problems.append(f"reliability '{rel_v}' not one of {', '.join(RELIABILITY)}: {p}")
        raws = vi.as_list(vi.parse_frontmatter(text)[0].get("raw"))
        if rel_v in ("opinion", "unverified") and not re.search(r"^#+\s*Claimed vs verified", text, re.M | re.I):
            problems.append(f"{rel_v} source has no 'Claimed vs verified' section: {p}")
        if not raws:
            problems.append(f"source page has no raw: list: {p}")
        for r in raws:
            if not os.path.isfile(r):
                problems.append(f"raw: path does not exist: {r} (in {p})")
    # flag tags written inline instead of in frontmatter (Obsidian ignores `#tag` in backticks)
    for flag in STATUS_TAGS:
        if f"`#{flag}`" in text:
            problems.append(f"inline `#{flag}` should be in frontmatter tags: {p}")

# 4. index
index_path = os.path.join(WIKI, "index.md")
index = open(index_path, encoding="utf-8").read() if os.path.isfile(index_path) else ""
entries = {}
for line in strip_code(index).splitlines():
    m = re.match(r"^\s*-\s*\[\[([^\]\|#]+)(?:\|[^\]]*)?\]\]\s*(.*)$", line)
    if m:
        entries.setdefault(m.group(1).strip().lower(), []).append(m.group(2).strip())
for p in pages:
    rel = os.path.relpath(p, WIKI)
    if rel.split(os.sep)[0] not in PAGE_DIRS:
        continue
    name = os.path.basename(p)[:-3].lower()
    found = entries.get(name, [])
    if not found:
        problems.append(f"not in index.md: {p}")
    elif len(found) > 1:
        problems.append(f"listed {len(found)} times in index.md: {name}")
    elif not re.match(r"^:\s*\S.{5,}", found[0]):
        problems.append(f"index.md line has no description: [[{name}]]")

# 5. Claims that rest on external pages not saved in raw/ (information only, never a failure).
#    Marker, written after the claim: (external, not saved: <URL>). See .ai/rules/page-conventions.md.
ext_re = re.compile(r"\(external, not saved: (https?://[^\s)]+)\)")
def norm_url(u):
    # compare URLs ignoring scheme, "www.", query, fragment and a trailing slash
    u = re.sub(r"^https?://(www\.)?", "", u.strip().strip("\"'"), flags=re.I)
    return re.split(r"[?#]", u)[0].rstrip("/").lower()
ext = {}
for p in pages:
    for m in ext_re.finditer(open(p, encoding="utf-8").read()):
        ext.setdefault(m.group(1).rstrip("/"), []).append(os.path.basename(p))
if ext:
    clips = {}
    for d, dirs, files in os.walk("raw"):
        for f in files:
            if f.endswith(".md"):
                full = open(os.path.join(d, f), encoding="utf-8", errors="replace").read()
                fm5 = frontmatter(full[:4000]) or {}
                u = norm_url(fm5.get("source") or fm5.get("url") or "")
                if u:
                    end = full.find("\n---", 4)
                    body = full[end + 4:] if end != -1 else full
                    clips[u] = (os.path.join(d, f), len(body.strip()) < 100)
    n = sum(len(v) for v in ext.values())
    print(f"note external: {n} claim(s) rest on {len(ext)} page(s) not saved in raw/ (clip them to upgrade; not an error):")
    def empty_first(u):
        c = clips.get(norm_url(u))
        return (0 if (c and c[1]) else 1 if c else 2, u)     # empty clip, full clip (re-ingest), not clipped
    for u in sorted(ext, key=empty_first):
        where = ", ".join(sorted(set(ext[u])))
        print(f"  {u}  x{len(ext[u])}  in {where}")
        c = clips.get(norm_url(u))
        if c and c[1]:
            print(f"    -> clipped as {c[0]}, but the clip has no page text: re-clip it")
        elif c:
            print(f"    -> already clipped as {c[0]}: run ingest to replace the marker(s) with a link")

# 6. raw/ files no source page lists yet (information only; ingest them)
queue = vi.pending_raw()
if queue:
    print(f"note pending: {len(queue)} raw file(s) not listed in any source page's raw: (run ingest):")
    for q in queue:
        print("  " + q)

# 8. File names that break iCloud or other sync (information only): : \ * " < > | control characters, a trailing dot
#    or space, over 240 bytes. ? ( ) % @ are allowed. scripts/mirror-icloud.sh refuses to copy such files.
risky = []
for top in ("raw", "wiki", "inbox"):
    for d, dirs, files in os.walk(top):
        for n in dirs + files:
            why = vi.bad_filename(n)
            if why:
                risky.append("%s  (%s)" % (os.path.join(d, n), why))
if risky:
    print(f"note filename: {len(risky)} name(s) that can break iCloud or sync (rename in wiki/; for raw/ ask the owner, it is immutable):")
    for x in risky:
        print("  " + x)

if problems:
    print("FAIL wiki:")
    for x in problems:
        print("  " + x)
    sys.exit(1)
print(f"ok wiki: {len(pages)} pages, links, frontmatter and index all good")
PY

if [[ "$FAIL" -ne 0 ]]; then echo "check-vault: FAILED"; exit 1; fi
echo "check-vault: ok"
