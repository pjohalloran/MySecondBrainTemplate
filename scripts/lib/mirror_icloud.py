#!/usr/bin/env python3
"""Two-way mirror between this vault (the repo folder) and a vault folder in iCloud Drive, for Obsidian on the phone.
Standard library only. Called by scripts/mirror-icloud.sh (run it with --help).

The repo stays the master: git, Obsidian Git and the scripts only ever work in the repo folder. The iCloud folder is a
plain copy of the working files (no .git) that the phone opens. DRY RUN is the default: nothing changes without --apply.

Rules, per file (compared by content hash against what the last run left in sync):
  new on one side only            copied to the other side
  changed on one side only        copied to the other side
  changed on both sides           CONFLICT: the repo version wins; the phone's version is kept in the conflicts folder
                                  (outside both trees) and listed, so nothing is lost and no conflict file lands in git
  inbox/ files the converter moved away
                                  the stale mirror copy is moved to a trash folder (state dir), because the same
                                  content now sits in inbox/done or inbox/needs-review on both sides
  deleted on one side             NEVER propagated: reported, the other side keeps the file and is not re-copied
  raw/ (immutable)                the phone may ADD new files (clipper saves); an existing raw file edited on the phone
                                  is put back from the repo and reported, and is never copied into the repo
  first run (no record yet)       identical files are recorded; files that differ count as a conflict (repo wins)
  risky file name                 a name with : \ * " < > | or a control character, a trailing dot or space, or over 240
                                  bytes is REFUSED (never copied either way) and reported; ? ( ) % @ are fine
  settling                        a file modified in the last SETTLE seconds, or an iCloud placeholder, is skipped
Excluded: .git, .search, Obsidian workspace files and cache, .trash, the Obsidian Git plugin folder, OS noise, temp files.
Only the folders in MIRROR_INCLUDE are mirrored (default: raw wiki inbox docs .obsidian README.md).

Exit codes: 0 done (or dry run), 2 setup problem, 3 done, but at least one conflict or raw edit needs a look.
"""
import argparse, datetime, fnmatch, hashlib, json, os, re, shutil, sys, time

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vault_index as vi          # shared filename rule

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DEFAULT_MIRROR = os.path.join(os.path.expanduser("~"), "Library", "Mobile Documents", "iCloud~md~obsidian",
                              "Documents", "mysecondbrainmirror")
DEFAULT_INCLUDE = "raw wiki inbox docs .obsidian README.md"
EXCLUDE_NAMES = [".git", ".search", ".DS_Store", ".trash", ".Trash", "Thumbs.db", "workspace.json",
                 "workspace-mobile.json", "*.icloud", "*.tmp", ".converting-*"]
# The phone can create Obsidian settings of its own (a daily-notes or templates folder pointing at raw/ landed here once).
# Those two stay out of the mirror in both directions; other .obsidian files travel.
EXCLUDE_PATHS = [".obsidian/cache", ".obsidian/plugins/obsidian-git", ".obsidian/daily-notes.json",
                 ".obsidian/templates.json", ".obsidian/plugins/obsidian-shellcommands", ".obsidian/plugins/second-brain-sync"]
SETTLE = 60


def conf(key, default=""):
    """KEY=value from the environment, else scripts/vault.conf."""
    if os.environ.get(key):
        return os.environ[key]
    try:
        for line in open(os.path.join(ROOT, "scripts", "vault.conf"), encoding="utf-8"):
            if line.startswith(key + "="):
                return line.split("=", 1)[1].strip()
    except OSError:
        pass
    return default


def excluded(rel):
    parts = rel.split("/")
    if any(rel == p or rel.startswith(p + "/") for p in EXCLUDE_PATHS):
        return True
    return any(fnmatch.fnmatch(part, pat) for part in parts for pat in EXCLUDE_NAMES)


def scan(base, include):
    """{rel: abs path} of the mirrored files under base; also the iCloud placeholders found."""
    files, placeholders = {}, []
    if not os.path.isdir(base):
        return files, placeholders
    for top in include:
        p = os.path.join(base, top)
        if os.path.isfile(p):
            if not excluded(top):
                files[top] = p
            continue
        for d, dirs, names in os.walk(p):
            reld = os.path.relpath(d, base).replace(os.sep, "/")
            dirs[:] = [x for x in dirs if not excluded(reld + "/" + x)]
            for f in names:
                rel = reld + "/" + f
                if f.startswith(".") and f.endswith(".icloud"):
                    placeholders.append(rel)
                elif not excluded(rel):
                    files[rel] = os.path.join(d, f)
    return files, placeholders


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def copy(src, dst):
    """Copy contents and mtime (not permissions: a read-only raw file must not become read-only in iCloud)."""
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    tmp = os.path.join(os.path.dirname(dst), ".converting-mirror-%d.tmp" % os.getpid())
    shutil.copyfile(src, tmp)
    st = os.stat(src)
    os.utime(tmp, (st.st_atime, st.st_mtime))
    if os.path.exists(dst) and not os.access(dst, os.W_OK):
        os.chmod(dst, 0o644)
    os.replace(tmp, dst)


def main():
    ap = argparse.ArgumentParser(description="Two-way mirror of the vault to an iCloud vault folder.")
    ap.add_argument("--apply", action="store_true", help="really copy files (default is a dry run)")
    ap.add_argument("--mirror", help="the iCloud vault folder (default: MIRROR_DIR setting, else Obsidian/mysecondbrainmirror)")
    ap.add_argument("-v", "--verbose", action="store_true", help="list every file, not just the first 25 of each kind")
    args = ap.parse_args()

    mirror = os.path.abspath(os.path.expanduser(args.mirror or conf("MIRROR_DIR", DEFAULT_MIRROR)))
    include = conf("MIRROR_INCLUDE", DEFAULT_INCLUDE).split()
    if mirror == ROOT or mirror.startswith(ROOT + os.sep) or ROOT.startswith(mirror + os.sep):
        print("mirror-icloud: the mirror folder must be a separate folder, outside the repo and not containing it: " + mirror, file=sys.stderr)
        return 2
    if not os.path.isdir(os.path.dirname(mirror)):
        print("mirror-icloud: %s does not exist, so the mirror folder cannot be created" % os.path.dirname(mirror), file=sys.stderr)
        return 2

    if os.path.isdir(mirror):
        try:
            os.listdir(mirror)
            if os.path.isdir(os.path.join(mirror, ".obsidian")):
                os.listdir(os.path.join(mirror, ".obsidian"))
        except OSError as e:
            print("mirror-icloud: cannot read %s (%s).\n  macOS blocks this program from iCloud Drive. Run the sync from an app that has access "
                  "(Obsidian via the Shell commands plugin, Terminal, Claude Code) or allow this one; see docs/phone-sync.md." % (mirror, e), file=sys.stderr)
            return 2
    state_dir = os.environ.get("MIRROR_STATE_DIR") or os.path.join(os.path.expanduser("~"), "Library", "Application Support", "second-brain-mirror")
    state_file = os.path.join(state_dir, os.path.basename(ROOT) + ".json")
    try:
        state = json.load(open(state_file))
    except (OSError, ValueError):
        state = {}
    first_run = not state
    if state and not os.path.isdir(mirror):
        print("mirror-icloud: %s is missing or unreadable, but it was synced before. Refusing to treat that as 'everything deleted'.\n"
              "  If macOS blocked access, run this from an app that has iCloud access (see docs/phone-sync.md). If you removed the folder on purpose, delete %s and run again."
              % (mirror, state_file), file=sys.stderr)
        return 2

    repo, repo_ph = scan(ROOT, include)
    mir, mir_ph = scan(mirror, include)
    now = time.time()
    _ih = {}
    def inbox_hashes():
        if not _ih:
            _ih["h"] = {sha(p) for q, p in repo.items() if q.startswith("inbox/")} | {"-"}
        return _ih["h"]
    plan = {k: [] for k in ("to_mirror", "to_repo", "conflict", "raw_reverted", "gone_phone", "gone_mac", "same", "settling", "refused", "inbox_moved")}
    new_state = dict(state)

    for rel in sorted(set(repo) | set(mir)):
        r, m, s = repo.get(rel), mir.get(rel), state.get(rel)
        why = next((w for c in rel.split("/") for w in [vi.bad_filename(c)] if w), "")
        stem_ext = os.path.splitext(rel.split("/")[-1])
        m2 = re.match(r"^(.+?) ([2-9]|[1-9]\d+)$", stem_ext[0])
        if not why and m2 and not s:
            sib = rel.rsplit("/", 1)[0] + "/" if "/" in rel else ""
            if (sib + m2.group(1) + stem_ext[1]) in (set(repo) | set(mir)):
                why = "looks like an iCloud conflict copy of %s%s (compare them, keep one)" % (m2.group(1), stem_ext[1])
        if why:
            plan["refused"].append("%s  (%s)" % (rel, why))
            continue
        if any(now - os.path.getmtime(x) < SETTLE for x in (r, m) if x):
            plan["settling"].append(rel)
            continue
        if r and m:
            hr, hm = sha(r), sha(m)
            if hr == hm:
                plan["same"].append(rel); new_state[rel] = hr; continue
            ch_r, ch_m = (s is None or hr != s), (s is None or hm != s)
            if ch_r and not ch_m:
                plan["to_mirror"].append((rel, hr))
            elif ch_m and not ch_r and not rel.startswith("raw/"):
                plan["to_repo"].append((rel, hm))
            elif ch_m and not ch_r:
                plan["raw_reverted"].append((rel, hr))
            else:
                plan["conflict"].append((rel, hr))
        elif r:
            if s is not None:
                plan["gone_phone"].append(rel)
            else:
                plan["to_mirror"].append((rel, sha(r)))
        else:
            if s is not None and rel.startswith("inbox/") and sha(m) == s and s in inbox_hashes():
                plan["inbox_moved"].append((rel, s))      # the converter moved it to inbox/done or needs-review
            elif s is not None:
                plan["gone_mac"].append(rel)
            else:
                plan["to_repo"].append((rel, sha(m)))

    def show(title, items, note=""):
        if not items:
            return
        print("%s (%d)%s" % (title, len(items), (": " + note) if note else ""))
        names = [i[0] if isinstance(i, tuple) else i for i in items]
        for n in (names if args.verbose else names[:25]):
            print("    " + n)
        if not args.verbose and len(names) > 25:
            print("    ... and %d more (-v lists all)" % (len(names) - 25))

    print("repo:   %s\nmirror: %s%s\nmirrored folders: %s\n" % (ROOT, mirror, "" if os.path.isdir(mirror) else " (does not exist yet)", " ".join(include)))
    if first_run:
        print("first run: no earlier record, so differing files count as conflicts (the repo wins)\n")
    show("repo -> mirror", plan["to_mirror"])
    show("mirror -> repo (new or changed on the phone)", plan["to_repo"])
    show("CONFLICT, changed on both sides: repo wins, the phone's copy is kept in the conflicts folder", plan["conflict"])
    show("RAW EDITED ON THE PHONE: put back from the repo, never copied into it", plan["raw_reverted"])
    show("inbox files the converter has moved (the mirror copy is set aside in the trash folder; the same content is in inbox/done or needs-review)", plan["inbox_moved"])
    show("deleted in the mirror: not propagated, the repo keeps it", plan["gone_phone"])
    show("deleted in the repo: not propagated, the mirror keeps it", plan["gone_mac"])
    show("REFUSED, risky file name (not copied either way; rename it in the repo)", plan["refused"])
    show("skipped, still settling (modified in the last %d s)" % SETTLE, plan["settling"])
    show("iCloud placeholders not downloaded (skipped)", mir_ph + repo_ph)
    print("\nin sync: %d file(s)" % len(plan["same"]))

    needs_look = bool(plan["conflict"] or plan["raw_reverted"] or plan["refused"])
    if not args.apply:
        print("\nDRY RUN: nothing was changed. Run with --apply to do the above.")
        return 3 if needs_look else 0

    os.makedirs(mirror, exist_ok=True)
    os.makedirs(state_dir, exist_ok=True)
    lock = os.path.join(state_dir, "lock")
    try:
        os.mkdir(lock)
    except FileExistsError:
        if time.time() - os.path.getmtime(lock) > 3600:
            os.rmdir(lock); os.mkdir(lock)
        else:
            print("mirror-icloud: another run is in progress (lock %s)" % lock, file=sys.stderr)
            return 2
    try:
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        for rel, h in plan["to_mirror"]:
            copy(repo[rel], os.path.join(mirror, rel)); new_state[rel] = h
        for rel, h in plan["to_repo"]:
            copy(mir[rel], os.path.join(ROOT, rel)); new_state[rel] = h
        for rel, h in plan["inbox_moved"]:
            kept = os.path.join(state_dir, "trash", stamp, rel)
            copy(mir[rel], kept); os.remove(mir[rel]); new_state.pop(rel, None)
        for rel, h in plan["conflict"] + plan["raw_reverted"]:
            kept = os.path.join(state_dir, "conflicts", stamp, rel)
            copy(mir[rel], kept)                       # keep the phone's version before it is replaced
            copy(repo[rel], os.path.join(mirror, rel)); new_state[rel] = h
        with open(state_file + ".new", "w") as f:
            json.dump(new_state, f, indent=0, sort_keys=True)
        os.replace(state_file + ".new", state_file)
    finally:
        os.rmdir(lock)
    if plan["conflict"] or plan["raw_reverted"]:
        print("\nthe phone's versions of the conflicting files are in %s" % os.path.join(state_dir, "conflicts", stamp))
    print("\nmirror done: %d to mirror, %d to repo, %d conflict(s), %d raw edit(s) reverted"
          % (len(plan["to_mirror"]), len(plan["to_repo"]), len(plan["conflict"]), len(plan["raw_reverted"])))
    return 3 if needs_look else 0


if __name__ == "__main__":
    sys.exit(main())
