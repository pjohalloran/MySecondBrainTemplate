#!/bin/bash
# Run as ./scripts/link-agents.sh (or bash scripts/link-agents.sh), never with `source` or `.`:
# sourcing runs its exit/set -e in your own shell and closes the Terminal window.
(return 0 2>/dev/null) && { echo "Don't source this; run it as ./scripts/link-agents.sh" >&2; return 1; }
# Expose .ai/skills to tools that only look in their own folder.
# Both symlinks are gitignored and safe to delete or recreate; the real files live in .ai/.
# Without them, agents still work: AGENTS.md / CLAUDE.md tell them to read .ai/skills/ directly.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .claude .agents
for d in .claude/skills .agents/skills; do
  if [[ -L "$d" ]]; then rm "$d"; elif [[ -e "$d" ]]; then echo "$d exists and is not a symlink, leaving it"; continue; fi
  ln -s ../.ai/skills "$d"
  echo "linked $d -> ../.ai/skills"
done
