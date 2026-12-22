#!/bin/bash
# Run as ./scripts/check-tools.sh (or bash scripts/check-tools.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/check-tools.sh" >&2; return 1; }
# Check the command-line tools this vault's scripts and agents use, and say how to install what's missing.
# Exit 0 if everything required is present (recommended tools only warn).
set -uo pipefail
ok=0
have() { command -v "$1" >/dev/null 2>&1; }
pass() { printf '  ok    %s\n' "$*"; }
warn() { printf '  WARN  %s\n' "$*"; }
miss() { printf '  MISS  %s\n' "$*"; ok=1; }
brew_hint() { if have brew; then echo "brew install $1"; else echo "install Homebrew (https://brew.sh), then: brew install $1"; fi; }

echo "Required"
have git && pass "git $(git --version | awk '{print $3}')" || miss "git: xcode-select --install"
if have python3; then
  pass "python3 $(python3 -c 'import platform;print(platform.python_version())')"
  if python3 -c "import sqlite3;sqlite3.connect(':memory:').execute('create virtual table t using fts5(x)')" 2>/dev/null; then
    pass "python3 sqlite3 module has FTS5 (SQLite $(python3 -c 'import sqlite3;print(sqlite3.sqlite_version)'))"
  else
    miss "python3 ($(command -v python3)) has a sqlite3 module without FTS5, so search falls back to ripgrep. Fix: use macOS's /usr/bin/python3, or $(brew_hint python) and put it first on PATH"
  fi
else
  miss "python3: xcode-select --install (or $(brew_hint python))"
fi

echo "Recommended"
if have rg; then pass "ripgrep $(rg --version | head -1 | awk '{print $2}')"; else warn "ripgrep (rg) missing, used for fast exact-text search and as the fallback: $(brew_hint ripgrep)"; fi
if have sqlite3; then
  if sqlite3 :memory: "create virtual table t using fts5(x);" 2>/dev/null; then
    pass "sqlite3 CLI $(sqlite3 --version | awk '{print $1}') with FTS5"
  else
    warn "sqlite3 CLI ($(command -v sqlite3)) has no FTS5. Search still works through python3; for ad-hoc SQL, $(brew_hint sqlite) and add $(have brew && brew --prefix sqlite || echo '/opt/homebrew/opt/sqlite')/bin to PATH (Homebrew's sqlite is keg-only)"
  fi
else
  warn "sqlite3 CLI not found. macOS ships it at /usr/bin/sqlite3, so check your PATH; it's only needed for ad-hoc SQL (scripts/search.sh sql works without it)"
fi
# Document inbox (scripts/convert-inbox.sh): needed only if you drop PDFs and documents into inbox/
if have pdftotext; then pass "pdftotext (PDF to text, from poppler, for the document inbox)"; else warn "pdftotext missing: PDFs in inbox/ can't be converted: $(brew_hint poppler)"; fi
if have pandoc; then pass "pandoc $(pandoc --version | head -1 | awk '{print $2}') (Word, OpenDocument, RTF, HTML, EPUB to markdown, for the document inbox)"
elif have textutil; then warn "pandoc missing: inbox/ falls back to macOS textutil (plain text only, no headings or tables): $(brew_hint pandoc)"
else warn "pandoc missing: Word, RTF and HTML files in inbox/ can't be converted: $(brew_hint pandoc)"; fi
# Needed only for some jobs: warn, never fail
if have rsync; then pass "rsync (template repo sync)"; else warn "rsync missing: only needed by scripts/update-template.sh ($(brew_hint rsync))"; fi
if have ssh; then pass "ssh (git remote and the scheduled ingest)"; else warn "ssh not found: needed to sync with an ssh remote"; fi
if have claude; then pass "claude CLI ($(command -v claude))"; else warn "claude CLI not found on PATH: needed for AGENT=claude in the scheduled ingest"; fi
if have codex; then pass "codex CLI ($(command -v codex))"; else warn "codex CLI not found on PATH: needed only for AGENT=codex"; fi
exit $ok
