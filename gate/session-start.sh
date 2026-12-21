#!/usr/bin/env bash
# session-start.sh: context PRINTER wired as the user-global SessionStart hook
# (install.sh links it into ~/.claude/hooks/gate/ and install_user_hooks adds
# the settings.json entry). Every Claude session in every repo gets the repo's
# tracked rule floor and a live state report, mechanically:
#
#   1. <root>/.claude/process.md printed under a header, capped at 200 lines
#      with a truncation notice. The root is $1 (CLAUDE_PROJECT_DIR), so the
#      one tracked file is inherited by every clone and worktree; repos
#      without it get the state block only.
#   2. A state block: branch, ahead/behind upstream (origin/HEAD fallback),
#      dirty tracked file count, ticket id parsed from the branch name, memory
#      store source, and the armed/stale marker notices.
#
# The hook fails OPEN: set -u but NEVER set -e, every git call guarded, exit 0
# always: missing context is the status quo, a blocked session is worse.
# Local git calls only; it must stay well under ~100ms.
set -u

# Stdin (the session JSON) is drained, not read: exiting with the pipe unread
# could surface a spurious hook error (the SIGPIPE lesson from
# approval-gate.sh's opt-out comment). Never drain a TERMINAL, though: a tty
# has no EOF, and fd 0 closed under a job-control shell materializes as the
# controlling tty: cat would block in read() forever. The project dir
# arrives as $1.
if [ ! -t 0 ]; then
  cat >/dev/null 2>&1 || true
fi

ROOT="${1:-}"
if [ -z "$ROOT" ]; then
  ROOT="$(git rev-parse --show-toplevel 2>/dev/null || true)"
fi

# --- rule floor ---------------------------------------------------------------

CAP=200
PROCESS="$ROOT/.claude/process.md"
if [ -n "$ROOT" ] && [ -f "$PROCESS" ] && [ -r "$PROCESS" ]; then
  printf '## Project process (from .claude/process.md)\n\n'
  # awk counts an unterminated final line; wc -l does not.
  lines="$(awk 'END {print NR}' "$PROCESS")"
  if [ "$lines" -gt "$CAP" ] 2>/dev/null; then
    head -n "$CAP" "$PROCESS"
    bytes="$(wc -c < "$PROCESS" | tr -d ' ')"
    printf '\n[process.md truncated: %s of %s lines (%s bytes) shown; trim the floor, do not let it grow]\n' \
      "$CAP" "$lines" "$bytes"
  else
    cat "$PROCESS"
  fi
  printf '\n'
fi

# --- state block: only inside a git work tree ---------------------------------

if [ -n "$ROOT" ] && git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  printf '## Session state\n'

  branch="$(git -C "$ROOT" branch --show-current 2>/dev/null || true)"
  if [ -z "$branch" ]; then
    branch="detached ($(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || printf '?'))"
  fi
  printf 'branch: %s\n' "$branch"

  # ahead_behind REF: prints "ahead <n>, behind <n>" of HEAD against REF,
  # nothing on failure. left-right counts are <REF-only>\t<HEAD-only>.
  ahead_behind() {
    local counts
    counts="$(git -C "$ROOT" rev-list --left-right --count "$1...HEAD" 2>/dev/null || true)"
    [ -n "$counts" ] || return 0
    printf 'ahead %s, behind %s' "$(printf '%s' "$counts" | cut -f2)" "$(printf '%s' "$counts" | cut -f1)"
  }

  # No upstream configured → fall back to origin/HEAD and say so.
  drift='unavailable'
  upstream="$(git -C "$ROOT" rev-parse --abbrev-ref '@{upstream}' 2>/dev/null || true)"
  if [ -n "$upstream" ]; then
    ab="$(ahead_behind '@{upstream}')"
    [ -n "$ab" ] && drift="$ab vs $upstream"
  elif git -C "$ROOT" rev-parse --verify --quiet origin/HEAD >/dev/null 2>&1; then
    ab="$(ahead_behind 'origin/HEAD')"
    if [ -n "$ab" ]; then
      drift="no upstream; vs origin/HEAD: $ab"
    else
      drift='no upstream'
    fi
  else
    drift='no upstream'
  fi
  printf 'drift:  %s\n' "$drift"

  # Tracked dirt only: untracked (??) lines are litter, not drift.
  dirty="$(git -C "$ROOT" status --porcelain 2>/dev/null | grep -cv '^??' || true)"
  printf 'dirty:  %s tracked file(s) modified\n' "$dirty"

  ticket="$(printf '%s' "$branch" | grep -oE '[A-Z]+-[0-9]+' | head -n 1 || true)"
  [ -z "$ticket" ] && ticket='none'
  printf 'ticket: %s\n' "$ticket"

  # Memory store for this project: ~/.claude/projects/<slug>/memory, where the
  # slug is the project path with every non-alphanumeric rune replaced by '-'
  # (observed: '/' and '_' both become '-'). A symlink means the store lives
  # elsewhere (shared memory device); a real directory is per-project local.
  slug="$(printf '%s' "$ROOT" | sed 's|[^A-Za-z0-9]|-|g')"
  mem="$HOME/.claude/projects/$slug/memory"
  if [ -L "$mem" ]; then
    memsrc="symlink -> $(readlink "$mem")"
  elif [ -d "$mem" ]; then
    memsrc='local directory'
  else
    memsrc='no memory store'
  fi
  printf 'memory: %s\n' "$memsrc"

  if [ -f "$ROOT/.claude/plan-approved" ]; then
    printf 'warn:   stale .claude/plan-approved marker (old path, the gate arms on .agents/plan-approved)\n'
  fi
  if [ -f "$ROOT/.agents/plan-approved" ]; then
    printf 'armed:  .agents/plan-approved present (approval gate armed)\n'
  fi
fi

exit 0
