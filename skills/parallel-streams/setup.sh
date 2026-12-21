#!/bin/bash
# Usage: STREAM_TICKET=<ticket> STREAM_CENTRAL="<central's name>" [STREAM_WORDS="<Aaron's words>"] bash setup.sh <branch> <base> [KEY=VALUE ...]
#   <branch>   the ticket's Linear gitBranchName; also the worktree's folder name
#   <base>     the ref the stream stands on, for example origin/main
#   KEY=VALUE  overrides set in the worktree's .env, for example HOST_DB_PORT=5544
# Run from the project's main clone. Creates the worktree on <branch> at <base>, or fast-forwards it when it
# exists, and prepares it for a stream.
set -euo pipefail

if [ "$#" -lt 2 ]; then echo "usage: bash setup.sh <branch> <base> [KEY=VALUE ...]"; exit 2; fi
branch=$1
base=$2
shift 2

if [ -z "${STREAM_TICKET:-}" ] || [ -z "${STREAM_CENTRAL:-}" ]; then
  echo "STREAM_TICKET and STREAM_CENTRAL are required: the script writes the worktree's KICKOFF.md"; exit 2
fi

ROOT=$(git rev-parse --show-toplevel)
WT="${STREAM_WORKTREES:-$(dirname "$ROOT")/$(basename "$ROOT")-worktrees}"
w="$WT/$branch"

git -C "$ROOT" fetch origin --prune
sha=$(git -C "$ROOT" rev-parse "$base")

if [ -d "$w" ]; then
  current=$(git -C "$w" rev-parse --abbrev-ref HEAD)
  if [ "$current" != "$branch" ]; then echo "worktree is on $current, not $branch: stop"; exit 1; fi
  if [ -n "$(git -C "$w" status --porcelain --untracked-files=no)" ]; then echo "worktree has tracked changes: stop"; exit 1; fi
  git -C "$w" merge --ff-only "$base"
else
  git -C "$ROOT" worktree add --no-track "$w" -b "$branch" "$base"
fi

# .app.env carries the app's config and is copied. aws.env and ops.env stay empty until an
# environment-specific make target (env-staging, ...) fills them. Overrides go in .env.
if [ -e "$w/.app.env" ]; then :; elif [ -e "$ROOT/.app.env" ]; then cp "$ROOT/.app.env" "$w/.app.env"; else touch "$w/.app.env"; fi
[ -e "$w/aws.env" ] || touch "$w/aws.env"
[ -e "$w/ops.env" ] || touch "$w/ops.env"
for kv in "$@"; do
  key=${kv%%=*}
  if [ "$key" = "$kv" ]; then echo "not a KEY=VALUE pair: $kv"; exit 2; fi
  if [ -e "$w/.env" ] && grep -q "^$key=" "$w/.env"; then
    esc=${kv//\\/\\\\}
    esc=${esc//|/\\|}
    esc=${esc//&/\\&}
    sed -i '' "s|^$key=.*|$esc|" "$w/.env"
  else
    echo "$kv" >> "$w/.env"
  fi
done
chmod 600 "$w/.app.env" "$w/aws.env" "$w/ops.env"
[ ! -e "$w/.env" ] || chmod 600 "$w/.env"
mkdir -p "$w/_plans"

# A fresh session in this worktree starts from its kickoff without a paste.
if [ ! -e "$w/CLAUDE.local.md" ]; then
  printf '%s\n' "This directory is a parallel-streams worktree. If a KICKOFF.md file exists here, read it and follow it as your first act; delete it in your first armed turn." > "$w/CLAUDE.local.md"
fi

# The filled kickoff waits in the worktree. Central is an orchestrator and writes nothing itself, so this
# script fills the skill's KICKOFF.md template from the stream's facts.
tmpl="$(dirname "$0")/KICKOFF.md"
if [ ! -f "$tmpl" ]; then echo "kickoff template $tmpl is missing: stop"; exit 1; fi
if [ "$#" -gt 0 ]; then overrides=", ${*// /, }"; else overrides=""; fi
kickoff=$(cat "$tmpl")
kickoff=${kickoff//<TICKET>/$STREAM_TICKET}
kickoff=${kickoff//<branch>/$branch}
kickoff=${kickoff//<base>/$base}
kickoff=${kickoff//<sha>/$sha}
kickoff=${kickoff//<env overrides>/$overrides}
kickoff=${kickoff//<name as ListAgents shows it>/$STREAM_CENTRAL}
if [ -n "${STREAM_WORDS:-}" ]; then
  kickoff=$(printf '%s\n' "$kickoff" | STREAM_WORDS="$STREAM_WORDS" awk '{if ($0 ~ /^<Aaron.s words/) print "\"" ENVIRON["STREAM_WORDS"] "\""; else print}')
else
  kickoff=$(printf '%s\n' "$kickoff" | grep -v "^<Aaron's words")
fi
printf '%s\n' "$kickoff" > "$w/KICKOFF.md"

# The stream's Claude session sees the main clone's memory.
main_proj="$HOME/.claude/projects/$(echo "$ROOT" | tr '/' '-')"
wt_proj="$HOME/.claude/projects/$(echo "$w" | tr '/' '-')"
if [ -d "$main_proj/memory" ]; then
  mkdir -p "$wt_proj"
  [ -e "$wt_proj/memory" ] || ln -s "$main_proj/memory" "$wt_proj/memory"
fi

# A project whose full setup is not worktree-safe owns a setup-worktree target in its own Makefile;
# everything else gets the standardized setup.
if grep -q '^setup-worktree:' "$w/Makefile" 2>/dev/null; then
  make -C "$w" setup-worktree
else
  make -C "$w" setup
fi

git -C "$w" log --oneline -1
echo "$branch stands on $base ($sha)."
echo "Next: tell Aaron the stream's name and its worktree path ($w); he starts claude there and says go."
