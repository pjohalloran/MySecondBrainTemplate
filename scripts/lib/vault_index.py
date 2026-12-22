#!/usr/bin/env python3
"""Local search index for an LLM-Wiki vault: SQLite FTS5 over wiki/ and raw/.

Standard library only. Called by scripts/build-index.sh and scripts/search.sh;
run either with --help. The index lives in .search/vault.db (gitignored) and is
a disposable cache: delete it any time and it is rebuilt from the markdown files.
"""
import argparse, os, re, sqlite3, subprocess, sys, time

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DB = os.environ.get("VAULT_INDEX_DB") or os.path.join(ROOT, ".search", "vault.db")
LAYERS = ("wiki", "raw")
SCHEMA_VERSION = "3"

SCHEMA = """
CREATE TABLE docs(
  path TEXT PRIMARY KEY,      -- relative to the vault root, e.g. wiki/concepts/example-concept.md
  name TEXT,                  -- file name without .md (what [[wikilinks]] use)
  layer TEXT,                 -- wiki | raw
  type TEXT,                  -- frontmatter type (source, concept, entity, synthesis, ...)
  title TEXT,
  tags TEXT,                  -- space-separated, padded: ' topic-a time-sensitive '
  description TEXT,           -- wiki: its wiki/index.md line; raw: frontmatter description
  updated TEXT,               -- wiki: frontmatter updated; raw: published or created
  url TEXT,                   -- frontmatter url or source
  raw_refs TEXT,              -- source pages: their raw: list, one path per line
  reliability TEXT,           -- source pages: primary | fact-based-reporting | analysis | opinion | unverified
  review_by TEXT,             -- frontmatter review_by (YYYY-MM-DD): when a time-sensitive fact must be re-checked
  verified_on TEXT,           -- frontmatter verified_on (YYYY-MM-DD): when its facts were last checked against a source
  mtime REAL, size INTEGER);
CREATE TABLE links(src TEXT, dst TEXT);          -- [[wikilinks]] between files, by name
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
CREATE VIRTUAL TABLE docs_fts USING fts5(
  path UNINDEXED, title, tags, description, body,
  tokenize = 'porter unicode61');
"""

FM_RE = re.compile(r"\A---\n(.*?)\n---\n?", re.S)
LINK_RE = re.compile(r"\[\[([^\]\|#\^]+)")


NO_FTS5 = 3   # exit code scripts/search.sh treats as "fall back to ripgrep"


BAD_NAME_CHARS = set(':\\*"<>|')   # break iCloud, Windows or sync tools; ? ( ) % @ & ' # and spaces are fine


def bad_filename(name):
    """Why a file or folder name (one path component) is risky for iCloud and other sync, or "" if it is fine.
    Allowed on purpose: ? ( ) % @ and spaces inside a name, since clips already use them."""
    bad = sorted({c for c in name if c in BAD_NAME_CHARS})
    if bad:
        return "contains " + " ".join(bad)
    if any(ord(c) < 32 or ord(c) == 127 for c in name):
        return "contains a control character"
    if name.endswith((".", " ")):
        return "ends with a dot or a space"
    if name.startswith(" "):
        return "starts with a space"
    if len(name.encode("utf-8")) > 240:
        return "is longer than 240 bytes"
    return ""


def fail(msg, code=2):
    print(msg, file=sys.stderr)
    sys.exit(code)


def check_fts5():
    try:
        c = sqlite3.connect(":memory:")
        c.execute("CREATE VIRTUAL TABLE t USING fts5(x)")
    except sqlite3.OperationalError:
        fail("python3's sqlite3 has no FTS5 support (SQLite %s). Run scripts/check-tools.sh for fixes; "
             "until then search.sh falls back to ripgrep (rg -i -n '<term>' wiki raw)" % sqlite3.sqlite_version, NO_FTS5)


def parse_frontmatter(text):
    m = FM_RE.match(text)
    if not m:
        return {}, text
    fm, key = {}, None
    for line in m.group(1).splitlines():
        km = re.match(r"^([A-Za-z_][\w-]*):\s*(.*)$", line)
        if km:
            key, val = km.group(1), km.group(2).strip()
            if val.startswith("[") and val.endswith("]"):
                fm[key] = [v.strip().strip("\"'") for v in val[1:-1].split(",") if v.strip()]
            else:
                fm[key] = val.strip("\"'")
        elif key and re.match(r"^\s+-\s*", line):          # block list item
            item = re.sub(r"^\s+-\s*", "", line).strip().strip("\"'")
            fm[key] = (fm[key] if isinstance(fm.get(key), list) else []) + [item]
    return fm, text[m.end():]


def as_list(v):
    if v is None or v == "":
        return []
    return v if isinstance(v, list) else [v]


def index_descriptions():
    p = os.path.join(ROOT, "wiki", "index.md")
    out = {}
    if os.path.isfile(p):
        for line in open(p, encoding="utf-8"):
            m = re.match(r"^\s*-\s*\[\[([^\]\|#]+)(?:\|[^\]]*)?\]\]\s*:?\s*(.*)$", line)
            if m:
                out[m.group(1).strip().lower()] = m.group(2).strip()
    return out


def iter_files():
    for layer in LAYERS:
        base = os.path.join(ROOT, layer)
        for d, dirs, files in os.walk(base):
            dirs[:] = sorted(x for x in dirs if not x.startswith("."))
            for f in sorted(files):
                if f.endswith(".md"):
                    yield layer, os.path.join(d, f)


def listed_raw_paths():
    """Every path listed in the raw: frontmatter of the wiki/sources pages (block or inline lists)."""
    listed = set()
    base = os.path.join(ROOT, "wiki", "sources")
    for d, _dirs, files in os.walk(base):
        for f in files:
            if f.endswith(".md"):
                fm, _ = parse_frontmatter(open(os.path.join(d, f), encoding="utf-8", errors="replace").read())
                listed.update(as_list(fm.get("raw")))
    return listed


def pending_raw():
    """Sorted raw/ files (any type except README.md and hidden files) that no source page lists."""
    listed = listed_raw_paths()
    out = []
    for d, dirs, files in os.walk(os.path.join(ROOT, "raw")):
        dirs[:] = [x for x in dirs if not x.startswith(".")]
        for f in files:
            if f.startswith(".") or (f == "README.md" and d == os.path.join(ROOT, "raw")):
                continue
            rel = os.path.relpath(os.path.join(d, f), ROOT)
            if rel not in listed:
                out.append(rel)
    return sorted(out)


def build(quiet=False):
    check_fts5()
    os.makedirs(os.path.dirname(DB), exist_ok=True)
    tmp = DB + ".tmp"
    for leftover in (tmp, tmp + "-journal"):      # from an interrupted build
        if os.path.exists(leftover):
            os.remove(leftover)
    t0 = time.time()
    con = sqlite3.connect(tmp)
    con.executescript(SCHEMA)
    descs = index_descriptions()
    n = 0
    for layer, full in iter_files():
        rel = os.path.relpath(full, ROOT)
        text = open(full, encoding="utf-8", errors="replace").read()
        fm, body = parse_frontmatter(text)
        name = os.path.basename(full)[:-3]
        h1 = re.search(r"^#\s+(.+)$", body, re.M)
        title = fm.get("title") or (h1.group(1).strip() if h1 else name)
        tags = " ".join(t.lstrip("#") for t in as_list(fm.get("tags")))
        if layer == "wiki":
            desc = descs.get(name.lower(), "")
            updated = fm.get("updated", "")
        else:
            desc = fm.get("description", "")
            updated = fm.get("published") or fm.get("created") or ""
        url = fm.get("url") or fm.get("source") or ""
        raw_refs = "\n".join(as_list(fm.get("raw")))
        st = os.stat(full)
        con.execute("INSERT INTO docs VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                    (rel, name, layer, fm.get("type", "raw" if layer == "raw" else ""), title,
                     " %s " % tags if tags else "", desc, str(updated), url, raw_refs, fm.get("reliability", ""),
                     str(fm.get("review_by", "")), str(fm.get("verified_on", "")), st.st_mtime, st.st_size))
        con.execute("INSERT INTO docs_fts(path, title, tags, description, body) VALUES (?,?,?,?,?)",
                    (rel, title, tags, desc, body))
        for m in LINK_RE.finditer(text):
            con.execute("INSERT INTO links VALUES (?,?)", (name, m.group(1).strip().split("/")[-1]))
        n += 1
    try:
        head = subprocess.run(["git", "-C", ROOT, "rev-parse", "--short", "HEAD"],
                              capture_output=True, text=True).stdout.strip()
    except OSError:
        head = ""
    con.executemany("INSERT INTO meta VALUES (?,?)", [
        ("schema_version", SCHEMA_VERSION), ("built_at", time.strftime("%Y-%m-%d %H:%M:%S")),
        ("git_head", head), ("files", str(n))])
    con.commit()
    con.close()
    os.replace(tmp, DB)
    if not quiet:
        print("indexed %d files into %s in %.2fs" % (n, os.path.relpath(DB, ROOT), time.time() - t0))


def is_stale():
    """True if the index is missing, from an old schema, or older than any wiki/raw file (or index.md)."""
    if not os.path.isfile(DB):
        return True
    try:
        con = sqlite3.connect("file:%s?mode=ro" % DB, uri=True)
        ver = con.execute("SELECT value FROM meta WHERE key='schema_version'").fetchone()
        count = con.execute("SELECT count(*) FROM docs").fetchone()[0]
        con.close()
    except sqlite3.Error:
        return True
    if not ver or ver[0] != SCHEMA_VERSION:
        return True
    built = os.path.getmtime(DB)
    seen = 0
    for _, full in iter_files():
        seen += 1
        if os.path.getmtime(full) > built:
            return True
    return seen != count          # files added or deleted


def connect():
    check_fts5()
    if is_stale():
        build(quiet=True)
        print("(index rebuilt)", file=sys.stderr)
    return sqlite3.connect("file:%s?mode=ro" % DB, uri=True)


def fts_query(q, raw_syntax):
    if raw_syntax:
        return q
    words = re.findall(r"[\w'-]+", q, re.UNICODE)
    words = [w.strip("'-") for w in words if len(w.strip("'-")) > 1]
    if not words:
        fail("empty query")
    return " OR ".join('"%s"' % w.replace('"', "") for w in words)


def print_rows(rows, header):
    if not rows:
        print("(no results)")
        return
    print("\t".join(header))
    for r in rows:
        print("\t".join("" if v is None else str(v).replace("\n", " ") for v in r))


def cmd_search(a):
    con = connect()
    where, params = "docs_fts MATCH ?", [fts_query(" ".join(a.query), a.fts)]
    if a.layer:
        where += " AND d.layer = ?"; params.append(a.layer)
    if a.type:
        where += " AND d.type = ?"; params.append(a.type)
    if a.reliability:
        where += " AND d.reliability IN (%s)" % ",".join("?" * len(a.reliability)); params += a.reliability
    sql = ("SELECT d.path, d.type, d.reliability, d.updated, round(bm25(docs_fts, 0, 10, 5, 3, 1), 2) AS score, "
           "snippet(docs_fts, 4, '«', '»', ' … ', 12) "
           "FROM docs_fts JOIN docs d ON d.path = docs_fts.path WHERE " + where +
           " ORDER BY score LIMIT ?")
    try:
        rows = con.execute(sql, params + [a.limit]).fetchall()
    except sqlite3.OperationalError as e:
        fail("bad query (%s). Plain words work; use --fts only for FTS5 syntax like \"exact phrase\" or NEAR()." % e)
    print_rows(rows, ["path", "type", "reliability", "updated", "score", "snippet"])


def cmd_stale(a):
    """Pages with a status tag not verified for N days. Uses verified_on when a page has it, else updated
    (any edit, even a typo fix, bumps updated, so verified_on is the honest date)."""
    con = connect()
    rows = con.execute(
        "SELECT path, CASE WHEN verified_on != '' THEN verified_on ELSE updated END AS checked, "
        "CASE WHEN verified_on != '' THEN 'verified_on' ELSE 'updated' END AS basis, "
        "CAST(julianday('now') - julianday(CASE WHEN verified_on != '' THEN verified_on ELSE updated END) AS INT) AS days_old "
        "FROM docs WHERE layer='wiki' AND tags LIKE ? "
        "AND (checked = '' OR julianday(checked) < julianday('now', ?)) ORDER BY checked",
        ("%% %s %%" % a.tag, "-%d days" % a.days)).fetchall()
    print_rows(rows, ["path", "checked", "basis", "days_old"])


def cmd_due(a):
    """Pages whose review_by date is within N days (or already past). Overdue first."""
    con = connect()
    rows = con.execute(
        "SELECT path, review_by, CAST(julianday(review_by) - julianday('now') AS INT) + 1 AS days_left, description FROM docs "
        "WHERE layer='wiki' AND review_by != '' AND julianday(review_by) <= julianday('now', ?) ORDER BY review_by",
        ("+%d days" % a.days,)).fetchall()
    print_rows(rows, ["path", "review_by", "days_left", "description"])


def cmd_pending(a):
    """Files in raw/ that no wiki/sources page lists in its raw: frontmatter. Needs no SQLite: just reads the pages.
    The single definition of "not ingested yet", used by ingest, the scheduled job and check-vault."""
    for p in pending_raw():
        print(p)


def cmd_reliability(a):
    con = connect()
    rows = con.execute("SELECT CASE reliability WHEN '' THEN '(missing)' ELSE reliability END, path FROM docs "
                       "WHERE layer='wiki' AND type='source' ORDER BY 1, path").fetchall()
    print_rows(rows, ["reliability", "path"])


def cmd_tag(a):
    con = connect()
    rows = con.execute("SELECT path, type, updated, description FROM docs WHERE tags LIKE ? ORDER BY path",
                       ("%% %s %%" % a.tag,)).fetchall()
    print_rows(rows, ["path", "type", "updated", "description"])


def cmd_links(a):
    con = connect()
    name = os.path.basename(a.page)
    name = name[:-3] if name.endswith(".md") else name
    rows = con.execute("SELECT DISTINCT d.path FROM links l JOIN docs d ON d.name = l.src "
                       "WHERE lower(l.dst) = lower(?) ORDER BY d.path", (name,)).fetchall()
    print_rows(rows, ["links_to_%s" % name])


def cmd_orphans(a):
    con = connect()
    rows = con.execute(
        "SELECT path FROM docs d WHERE layer='wiki' AND name NOT IN ('index','log') AND NOT EXISTS "
        "(SELECT 1 FROM links l WHERE lower(l.dst) = lower(d.name) AND l.src NOT IN ('index','log', d.name)) "
        "ORDER BY path").fetchall()
    print_rows(rows, ["orphan (no inbound links except index/log)"])


def cmd_sql(a):
    con = connect()
    try:
        cur = con.execute(a.sql)
    except sqlite3.Error as e:
        fail("SQL error: %s" % e)
    print_rows(cur.fetchall(), [c[0] for c in cur.description or []])


def cmd_status(a):
    if not os.path.isfile(DB):
        print("no index yet (%s); it is built on first search" % os.path.relpath(DB, ROOT)); return
    con = sqlite3.connect("file:%s?mode=ro" % DB, uri=True)
    for k, v in con.execute("SELECT key, value FROM meta ORDER BY key"):
        print("%s: %s" % (k, v))
    print("stale: %s" % ("yes (rebuilt on next search)" if is_stale() else "no"))


def main():
    p = argparse.ArgumentParser(prog="search.sh", description="Search the vault's local SQLite FTS5 index. "
                                "The index rebuilds itself when any wiki/ or raw/ file changed.")
    sub = p.add_subparsers(dest="cmd")
    s = sub.add_parser("search", help="ranked full-text search (default when the first argument isn't a command)")
    s.add_argument("query", nargs="+"); s.add_argument("-n", "--limit", type=int, default=10)
    s.add_argument("--layer", choices=LAYERS); s.add_argument("--type", help="source, concept, entity, synthesis")
    s.add_argument("--reliability", nargs="+", metavar="LEVEL",
                   help="only sources with these reliability values, e.g. --reliability primary analysis")
    s.add_argument("--fts", action="store_true", help="pass the query through as FTS5 syntax")
    s.set_defaults(fn=cmd_search)
    s = sub.add_parser("stale", help="wiki pages with a status tag not verified for N days (verified_on, else updated)")
    s.add_argument("days", nargs="?", type=int, default=90)
    s.add_argument("--tag", default="time-sensitive"); s.set_defaults(fn=cmd_stale)
    s = sub.add_parser("due", help="pages whose review_by date is within N days (default 14), overdue first")
    s.add_argument("days", nargs="?", type=int, default=14); s.set_defaults(fn=cmd_due)
    s = sub.add_parser("pending", help="raw/ files no source page lists in raw: yet (the ingest queue)")
    s.set_defaults(fn=cmd_pending)
    s = sub.add_parser("reliability", help="source pages grouped by reliability")
    s.set_defaults(fn=cmd_reliability)
    s = sub.add_parser("tag", help="files carrying a frontmatter tag"); s.add_argument("tag"); s.set_defaults(fn=cmd_tag)
    s = sub.add_parser("links", help="pages that link to a page (backlinks)"); s.add_argument("page"); s.set_defaults(fn=cmd_links)
    s = sub.add_parser("orphans", help="wiki pages nothing links to"); s.set_defaults(fn=cmd_orphans)
    s = sub.add_parser("sql", help="read-only SQL against tables docs, links, docs_fts, meta"); s.add_argument("sql"); s.set_defaults(fn=cmd_sql)
    s = sub.add_parser("status", help="when the index was built and whether it is stale"); s.set_defaults(fn=cmd_status)
    s = sub.add_parser("build", help="rebuild the index now"); s.set_defaults(fn=lambda a: build())
    argv = sys.argv[1:]
    if argv and argv[0] not in sub.choices and argv[0] not in ("-h", "--help"):
        argv = ["search"] + argv
    a = p.parse_args(argv)
    if not a.cmd:
        p.print_help(); sys.exit(1)
    a.fn(a)


if __name__ == "__main__":
    main()
