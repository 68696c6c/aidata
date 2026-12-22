#!/usr/bin/env bash
#
# install.sh: link aidata-managed files into place, generate per-harness agent
# roles, and seed the pilotfish CLAUDE.md block.
#
# Idempotent: re-running is a no-op. Never clobbers a divergent local edit —
# a regular file whose content differs from the repo copy is left alone and
# reported loudly, because silently overwriting hand-tuned doctrine is worse
# than an unfinished install.
#
# Ownership:
#   aidata-owned  — symlinked into the repo; edit either path, it is one file
#   agent roles   — single-sourced in agents/ (body + shared frontmatter) and
#                   GENERATED per harness from agents/<role>.<harness>.fm
#   pilotfish     — only the CLAUDE.md block is still seeded (copy when absent);
#                   the agent roles stopped being pilotfish's on 2026-10-08
#   omp           - config.yml is aidata-owned and symlinked into ~/.omp/agent

set -euo pipefail

# jq is not optional: the user-settings merge below is jq-based, and the
# approval-gate hooks parse their stdin with jq at every tool call.
if ! command -v jq >/dev/null 2>&1; then
  printf '!! jq is not installed. It is required by the hook scripts and by the\n' >&2
  printf '   settings.json merge. Install it (brew install jq) and re-run.\n' >&2
  exit 1
fi

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CODE="$(dirname "$REPO")"
CLAUDE_HOME="$HOME/.claude"
AGENTS_HOME="$HOME/.agents"
CLAUDE_MD="$CLAUDE_HOME/CLAUDE.md"
SETTINGS="$CLAUDE_HOME/settings.json"

PILOTFISH_BEGIN='<!-- pilotfish:begin -->'
PILOTFISH_END='<!-- pilotfish:end -->'

# Any fragment's begin marker, first line of each claude-md.d/*.md file.
AIDATA_MARKER_RE='^<!-- aidata:[a-z0-9-]+:begin -->$'

PILOTFISH_BLOCK="$REPO/pilotfish/claude-md-block.md"

# External skill roots, as harness|root pairs consumed by
# install_external_skills below: skills that live in checkouts aidata does
# not own, linked into the harness skill dirs in place. A root either IS one
# skill (SKILL.md at its top) or CONTAINS skills (one per child directory).
EXTERNAL_SKILL_ROOTS=(
  "claude|$HOME/Code/mattpocock-skills/skills/engineering"
  "claude|$HOME/Code/mattpocock-skills/skills/productivity"
  "claude|$HOME/Code/pm/contrib/ticket-ledger"
  "omp|$HOME/Code/pm/contrib/ticket-ledger"
)

n_linked=0; n_seeded=0; n_skipped=0; n_warned=0

say()  { printf '  %s\n' "$*"; }
warn() { printf '\n!! %s\n' "$*" >&2; n_warned=$((n_warned + 1)); }

# head_upto N FILE — the first N lines, and NOTHING for N<=0. BSD/macOS `head`
# errors on `-n 0` ("illegal line count"), which under `set -e` aborts the whole
# install; that case is real whenever a managed marker sits on line 1 (e.g. a
# CLAUDE.md hand-reduced to just an aidata block, then re-seeded).
head_upto() {
  [ "$1" -le 0 ] && return 0
  head -n "$1" "$2"
}

# --- aidata-owned files: symlink, never clobber ------------------------------

link_managed() {
  local src="$1" dest="$2"

  if [ -L "$dest" ]; then
    if [ "$(readlink "$dest")" = "$src" ]; then
      n_skipped=$((n_skipped + 1)); return 0
    fi
    warn "$dest is a symlink to $(readlink "$dest"), not to $src.
   Not touching it. Remove it by hand if you want aidata to manage this path."
    return 0
  fi

  if [ -e "$dest" ] && [ ! -f "$dest" ]; then
    warn "$dest exists and is not a regular file. Skipping."
    return 0
  fi

  if [ -f "$dest" ]; then
    if cmp -s "$dest" "$src"; then
      rm "$dest"; ln -s "$src" "$dest"
      say "linked   $dest (was an identical copy)"
      n_linked=$((n_linked + 1))
    else
      warn "$dest differs from the repo copy — NOT replaced.
   diff:               diff '$dest' '$src'
   keep repo version:  rm '$dest' && ./install.sh
   keep local version: cp '$dest' '$src' && ./install.sh"
    fi
    return 0
  fi

  ln -s "$src" "$dest"
  say "linked   $dest"
  n_linked=$((n_linked + 1))
}

# link_managed_dir SRC DEST — link_managed for directories: symlink, never
# clobber. A real directory at DEST is treated as a hand-created install and
# is reported, never merged or replaced.
link_managed_dir() {
  local src="$1" dest="$2"

  if [ -L "$dest" ]; then
    if [ "$(readlink "$dest")" = "$src" ]; then
      n_skipped=$((n_skipped + 1)); return 0
    fi
    warn "$dest is a symlink to $(readlink "$dest"), not to $src.
   Not touching it. Remove it by hand if you want aidata to manage this path."
    return 0
  fi

  if [ -e "$dest" ]; then
    warn "$dest exists and is not an aidata symlink — NOT replaced.
   inspect:  ls '$dest'
   replace:  rm -rf '$dest' && ./install.sh"
    return 0
  fi

  ln -s "$src" "$dest"
  say "linked   $dest"
  n_linked=$((n_linked + 1))
}

# --- shared gate scripts -------------------------------------------------------
#
# aidata/gate/ holds the single-source scanners both harnesses execute
# (extracted from approval-gate.sh 2026-09-18; corpus: gate/test.sh). They are
# linked into each harness's home rather than run in place: approval-gate.sh
# resolves them relative to its own symlink with ~/.claude/hooks/gate/ as
# fallback, and omp/hooks/write-gate.ts execs ~/.omp/agent/gate/ because the
# hook cannot know where the aidata checkout lives. Symlinks are fine here —
# bash reads through them; it is omp's TS module loader that does not (see
# the stub below).

install_gate_scripts() {
  mkdir -p "$CLAUDE_HOME/hooks/gate"
  link_managed "$REPO/gate/scan-bash.sh"  "$CLAUDE_HOME/hooks/gate/scan-bash.sh"
  link_managed "$REPO/gate/check-plan.sh" "$CLAUDE_HOME/hooks/gate/check-plan.sh"
  # Claude-only: wired by install_user_hooks' SessionStart entry, and omp does
  # not read Claude hooks, so there is deliberately no omp-side link.
  link_managed "$REPO/gate/session-start.sh" "$CLAUDE_HOME/hooks/gate/session-start.sh"

  local omp_home="$HOME/.omp/agent"
  if [ -d "$omp_home" ]; then
    mkdir -p "$omp_home/gate"
    link_managed "$REPO/gate/scan-bash.sh"  "$omp_home/gate/scan-bash.sh"
    link_managed "$REPO/gate/check-plan.sh" "$omp_home/gate/check-plan.sh"
  fi
}

# --- agents home (~/.agents): harness-neutral conventions ----------------------
#
# aidata-owned conventions that are not Claude's live under ~/.agents: the
# plans root (with TEMPLATE.md) and the review doctrine dir. Both gates read
# the new locations; the old ~/.claude/plans and ~/.claude/review survive as
# permanent compat symlinks pointing into ~/.agents, so anything still
# hardcoding the old path keeps working. These links point AWAY from the
# repo, so link_managed does not apply; the small inline logic below is
# idempotent instead.
#
# Migration of pre-existing content is deliberately conservative: a real
# ~/.claude/<name> dir moves wholesale into an EMPTY target (mv preserves
# dotfiles); an empty real dir is just removed; if BOTH sides hold content
# the pair is reported loudly and left untouched: user data is never merged
# silently, and no compat symlink is created for that pair until a human
# resolves it.

install_agents_home() {
  local name src dst
  mkdir -p "$AGENTS_HOME/plans" "$AGENTS_HOME/review"

  for name in plans review; do
    src="$CLAUDE_HOME/$name"
    dst="$AGENTS_HOME/$name"

    if [ -L "$src" ]; then
      if [ "$(readlink "$src")" = "$dst" ]; then
        n_skipped=$((n_skipped + 1)); continue
      fi
      warn "$src is a symlink to $(readlink "$src"), not to $dst.
   Not touching it. Remove it by hand if the compat link should point into ~/.agents."
      continue
    fi

    if [ -d "$src" ]; then
      # mkdir -p follows a symlinked $dst silently, so a hand-made
      # ~/.agents/<name> symlink reaches here; ls -A would read through it
      # and the rmdir below would then abort the whole install under set -e.
      # Warn and skip the pair instead, like every other unexpected state.
      if [ -L "$dst" ]; then
        warn "$dst is an unexpected symlink (to $(readlink "$dst")) while $src holds content; refusing to migrate this pair, resolve by hand"
        continue
      fi
      if [ -z "$(ls -A "$dst")" ]; then
        rmdir "$dst"
        mv "$src" "$dst"
        say "migrated $src -> $dst"
        n_linked=$((n_linked + 1))
      elif [ -z "$(ls -A "$src")" ]; then
        rmdir "$src"
        say "removed empty $src (content already lives at $dst)"
        n_linked=$((n_linked + 1))
      else
        warn "both $src and $dst hold content; refusing to merge: migrate by hand"
        continue
      fi
    fi

    if [ -e "$src" ]; then
      warn "$src exists and is neither a symlink nor a directory. Skipping."
      continue
    fi

    ln -s "$dst" "$src"
    say "linked   $src -> $dst (compat)"
    n_linked=$((n_linked + 1))
  done

  # The per-repo gate markers (<repo>/.agents/plan-approved and the no-
  # approval-gate opt-out) must never be committed, in ANY repo, including
  # repos that track a .agents/ directory of their own. A user-global
  # excludesfile entry covers every repo at once; per-repo .gitignore edits
  # would not.
  local git_excludes="$HOME/.config/git/ignore" entry
  mkdir -p "$(dirname "$git_excludes")"
  for entry in '**/.agents/plan-approved' '**/.agents/no-approval-gate'; do
    if [ -f "$git_excludes" ] && grep -qxF "$entry" "$git_excludes"; then
      n_skipped=$((n_skipped + 1))
    else
      printf '%s\n' "$entry" >> "$git_excludes"
      say "git excludes: added '$entry' to $git_excludes"
      n_linked=$((n_linked + 1))
    fi
  done
}

# --- omp write-gate hook: generated loader stub --------------------------------
#
# omp hook discovery IGNORES symlinked files (verified live 2026-09-18: a
# symlinked hook never loads, and an absent hook means an absent gate —
# silent allow), so the usual link_managed doctrine cannot apply. Install
# writes a real two-line stub that re-exports the canonical implementation by
# absolute path. A stub whose first line carries the marker is ours to
# rewrite (the checkout may move); anything else at that path is a hand edit
# and is reported, never clobbered.

OMP_HOOK_STUB_MARKER='// GENERATED by aidata/install.sh'

install_omp_hook_stub() {
  local omp_home="$HOME/.omp/agent"
  if [ ! -d "$omp_home" ]; then
    say "skipped  $omp_home absent (omp not initialized here); install omp, run it once, and re-run"
    n_skipped=$((n_skipped + 1))
    return 0
  fi
  local dest="$omp_home/hooks/pre/write-gate.ts" want
  mkdir -p "$(dirname "$dest")"
  want="$(printf '%s — loader stub. OMP hook discovery skips\n// symlinked files (verified 2026-09-18), so this real file re-exports the\n// canonical, aidata-owned implementation. Do not edit here.\nexport { default } from "%s/omp/hooks/write-gate.ts";' "$OMP_HOOK_STUB_MARKER" "$REPO")"
  if [ -f "$dest" ] && [ ! -L "$dest" ]; then
    if [ "$(cat "$dest")" = "$want" ]; then
      n_skipped=$((n_skipped + 1)); return 0
    fi
    if ! head -1 "$dest" | grep -qF "$OMP_HOOK_STUB_MARKER"; then
      warn "$dest exists and is not an aidata-generated stub — NOT replaced.
   inspect:  cat '$dest'
   replace:  rm '$dest' && ./install.sh"
      return 0
    fi
  fi
  printf '%s\n' "$want" > "$dest"
  say "wrote    $dest (generated stub -> omp/hooks/write-gate.ts)"
  n_linked=$((n_linked + 1))
}

# --- omp config: aidata-owned, linked -------------------------------------------
#
# config.yml has two writers (omp's runtime and the user), which is why it was
# seeded key-by-key until 2026-09-25; the link replaces the seed, adopting the
# agents/unpack guard pattern: the runtime writes through the symlink
# (setupVersion, dev.*, /settings edits) and git in the aidata checkout is the
# drift alarm — review unexpected diffs, then commit or restore. If omp ever
# writes the file atomically (temp + rename), the link is silently replaced by
# a regular file; link_managed then reports a divergent regular file loudly on
# the next install run instead of relinking.

# --- omp harness ---------------------------------------------------------------
#
# omp (oh-my-pi) discovers user-level task agents from ~/.omp/agent/agents/*.md
# and deliberately ignores ~/.claude/agents, whose frontmatter schema differs.
# The role files are therefore not linked but GENERATED by install_agents
# (below) from the shared bodies in agents/ plus per-harness frontmatter stubs.
# The two `reviewer` roles cite the same ~/.agents/review/ layers, so the
# doctrine itself stays single-sourced; the two `verifier` roles share a body
# and contract, not a doctrine, and load no review layer.
#
# Extension modules come from a second directory: omp discovers user-level
# extensions from ~/.omp/agent/extensions/.
#
# ~/.omp/agent/config.yml IS managed here now, as a link into the repo; the
# two-writer problem is absorbed by the git-drift guard described above.
#
# `omp agents unpack --force` writes into ~/.omp/agent/agents/ and would
# overwrite a generated role file; the file carries the GENERATED marker, so
# the next install run rewrites it back, and the canonical sources in agents/
# are never touched by omp.

install_omp() {
  local omp_home="$HOME/.omp/agent"

  if [ ! -d "$omp_home" ]; then
    say "skipped  $omp_home absent (omp not initialized here); install omp, run it once, and re-run"
    n_skipped=$((n_skipped + 1))
    return 0
  fi

  mkdir -p "$omp_home/extensions"
  link_managed "$REPO/omp/extensions/arm-gate.ts" "$omp_home/extensions/arm-gate.ts"
  link_managed "$REPO/omp/extensions/bell.ts" "$omp_home/extensions/bell.ts"
  link_managed "$REPO/omp/extensions/hindsight.ts" "$omp_home/extensions/hindsight.ts"

  link_managed "$REPO/omp/config.yml" "$omp_home/config.yml"
}

# --- agent roles: one canonical source, generated per harness -------------------
#
# agents/<role>.md holds the shared frontmatter (name, description) and the
# single canonical body; agents/<role>.<harness>.fm holds only the
# harness-specific frontmatter keys (Claude: model/effort/tools-or-
# disallowedTools; omp: model alias + lowercase tools allowlist). The two
# harnesses cannot share one file — the schemas differ — so install GENERATES
# each harness's file instead of linking (same doctrine as the omp write-gate
# stub): a generated file carries the marker and is ours to rewrite on every
# run; a file without it is a hand edit and is reported, never clobbered.
# A role with no .omp.fm is Claude-only (Explore, scout): omp ships its own
# bundled scout, which we deliberately do not shadow.
#
# Legacy aidata symlinks into the repo (the pre-2026-10-08 link regime) are
# replaced in place; any other symlink is hand-made and reported.

AGENT_GEN_MARKER='<!-- GENERATED by aidata/install.sh'

install_agents() {
  local src name harness fm dest want
  local omp_home="$HOME/.omp/agent"
  mkdir -p "$CLAUDE_HOME/agents"

  for src in "$REPO"/agents/*.md; do
    [ -f "$src" ] || continue
    name="$(basename "$src" .md)"
    for harness in claude omp; do
      fm="$REPO/agents/$name.$harness.fm"
      [ -f "$fm" ] || continue
      if [ "$harness" = claude ]; then
        dest="$CLAUDE_HOME/agents/$name.md"
      else
        [ -d "$omp_home" ] || continue
        mkdir -p "$omp_home/agents"
        dest="$omp_home/agents/$name.md"
      fi

      want="$(
        printf -- '---\n'
        awk '/^---$/{n++; next} n==1' "$src"
        cat "$fm"
        printf -- '---\n%s — from agents/%s.md + agents/%s.%s.fm.\n     Edit those and re-run install.sh; do not edit here. -->\n' \
          "$AGENT_GEN_MARKER" "$name" "$name" "$harness"
        awk '/^---$/{n++; next} n==2' "$src"
      )"

      if [ -L "$dest" ]; then
        case "$(readlink "$dest")" in
          "$REPO"/agents/*|"$REPO"/omp/agents/*|"$REPO"/claude/agents/*) rm "$dest" ;;
          *) warn "$dest is a symlink to $(readlink "$dest") — NOT replaced.
   Remove it by hand if you want aidata to manage this path."
             continue ;;
        esac
      elif [ -e "$dest" ]; then
        if ! head -15 "$dest" | grep -qF "$AGENT_GEN_MARKER"; then
          warn "$dest exists and is not aidata-generated — NOT replaced.
   inspect:  cat '$dest'
   replace:  rm '$dest' && ./install.sh"
          continue
        fi
        if [ "$(cat "$dest")" = "$want" ]; then
          n_skipped=$((n_skipped + 1)); continue
        fi
      fi
      printf '%s\n' "$want" > "$dest"
      say "wrote    $dest (generated: agents/$name.md + $name.$harness.fm)"
      n_linked=$((n_linked + 1))
    done
  done
}

# --- hindsight memory server: pipx-installed, omp-autostarted ------------------
#
# omp's native `memory.backend: hindsight` (omp/config.yml) points every omp
# session at a Hindsight API, and omp/extensions/hindsight.ts boots that server
# on session start when it is not already running. The extension sources its
# own config at boot: hindsight.apiUrl via `omp config get` (omp-resolved, so
# env/project overrides apply), hindsight.llmProvider/llmModel from the
# hindsight: block of the user config.yml (omp's schema-closed registry ignores
# them), and the API key from .env at this repo's root (gitignored, mode 600),
# falling back to the session's FIREWORKS_API_KEY. What install owns here is
# the server package itself: hindsight-api, installed with pipx (pip, per
# upstream docs; brew's python is PEP 668 externally-managed, so pipx is the
# sanctioned per-app pip wrapper — dotfiles/brew.sh owns the formula).
# Data lives in ~/.hindsight/data (embedded pg0 PostgreSQL); embedding and
# reranker models download from HuggingFace on the server's first run.
# Upgrade by hand: pipx upgrade hindsight-api.

install_hindsight() {
  local bin="$HOME/.local/bin/hindsight-api"
  if [ -x "$bin" ]; then
    n_skipped=$((n_skipped + 1)); return 0
  fi
  if ! command -v pipx >/dev/null 2>&1; then
    warn "pipx is not installed — skipping hindsight-api.
   It is in dotfiles/brew.sh; install it (brew install pipx) and re-run."
    return 0
  fi
  pipx install hindsight-api
  say "installed hindsight-api (pipx) -> $bin"
  n_seeded=$((n_seeded + 1))
}

# --- skills: one source, linked into both harnesses ---------------------------
#
# skills/<name>/SKILL.md follows the agentskills layout (name + description
# frontmatter; omp's native skill provider requires the description). Each
# skill DIRECTORY is linked — into ~/.claude/skills/ for Claude Code and
# ~/.omp/agent/skills/ for omp — rather than the file, so skill-relative
# assets keep resolving (omp serves them as skill://<name>/<path>). Both links
# point at the repo, so the two harnesses read one file on disk. Adding a
# skill is dropping a directory in skills/ and re-running install.sh.
# Exception: skills/approved links into ~/.claude/skills/ only (omp arming is
# the arm-gate extension's /approved command; see the skip in install_skills).

install_skills() {
  local skill name
  local claude_skills="$CLAUDE_HOME/skills"
  local omp_home="$HOME/.omp/agent"

  for skill in "$REPO"/skills/*/; do
    [ -f "$skill/SKILL.md" ] || continue
    name="$(basename "$skill")"

    mkdir -p "$claude_skills"
    link_managed_dir "${skill%/}" "$claude_skills/$name"

    # approved is Claude-only: omp gets /approved from the arm-gate
    # extension, and omp's skill loader neither runs the bang-injection
    # marker line nor honors kebab-case disable-model-invocation, so linked
    # in, the skill would sit model-visible with a false "Gate armed" body.
    [ "$name" = approved ] && continue

    if [ -d "$omp_home" ]; then
      mkdir -p "$omp_home/skills"
      link_managed_dir "${skill%/}" "$omp_home/skills/$name"
    fi
  done
}

# --- external skill roots: linked in place, never vendored --------------------
#
# Skills that live in checkouts aidata does not own (EXTERNAL_SKILL_ROOTS at
# the top, harness|root pairs). Two root shapes, one loop: a root that IS a
# skill (SKILL.md at its top: pm's contrib/ticket-ledger) and a root whose
# CHILDREN are skills (the mattpocock category dirs). A missing or skill-less
# root warns and skips rather than failing: a fresh machine without those
# clones must still install everything else, and the warning is the drift
# alarm.
#
# The mattpocock skills reach omp through PR #7's skills.customDirectories in
# omp/config.yml, so only Claude gets symlinks for them: linking them into
# ~/.omp/agent/skills too would double-load every one. ticket-ledger takes
# the opposite path, symlinked into BOTH harnesses rather than added to
# customDirectories, so one mechanism covers it and the omp config stays
# trial-scoped to mattpocock. Linking reuses link_managed_dir, so a real
# directory or a foreign symlink at the destination is reported loudly and
# never clobbered.

install_external_skills() {
  local entry harness root dest_root skill name found
  local claude_skills="$CLAUDE_HOME/skills"
  local omp_home="$HOME/.omp/agent"

  for entry in "${EXTERNAL_SKILL_ROOTS[@]}"; do
    harness="${entry%%|*}"
    root="${entry#*|}"

    case "$harness" in
      claude)
        dest_root="$claude_skills" ;;
      omp)
        # Same doctrine as install_skills: no omp home, no warning.
        [ -d "$omp_home" ] || continue
        dest_root="$omp_home/skills" ;;
      *)
        warn "external skill root '$entry' names unknown harness '$harness'. Skipping."
        continue ;;
    esac

    if [ ! -d "$root" ]; then
      warn "external skill root $root is missing ($harness), skipping.
   Clone or check out that repo, then re-run ./install.sh."
      continue
    fi

    if [ -f "$root/SKILL.md" ]; then
      # Root IS one skill.
      mkdir -p "$dest_root"
      link_managed_dir "$root" "$dest_root/$(basename "$root")"
      continue
    fi

    # Root CONTAINS skills, one per child directory.
    found=0
    for skill in "$root"/*/; do
      [ -f "$skill/SKILL.md" ] || continue
      found=1
      name="$(basename "$skill")"
      mkdir -p "$dest_root"
      link_managed_dir "${skill%/}" "$dest_root/$name"
    done
    if [ "$found" -eq 0 ]; then
      warn "external skill root $root has no SKILL.md at its top or one level down ($harness), skipping."
    fi
  done
}

# --- CLAUDE.md managed blocks --------------------------------------------------
#
# Every claude/claude-md.d/*.md file is a self-describing fragment: its first
# line is its own '<!-- aidata:<slug>:begin -->' marker and its last line the
# matching end marker, and fragments apply in lexical filename order (which is
# why the files carry number prefixes — later blocks may refer to earlier
# ones). Each install owns ONLY the span between its fragment's markers.
# Anything between the pilotfish markers is off limits — the guard below makes
# that a checked property rather than an accident of heading names.

install_md_blocks() {
  local frag

  # Fresh machine: seed the pilotfish snapshot, then let every fragment append
  # through the normal path below.
  if [ ! -f "$CLAUDE_MD" ]; then
    cat "$PILOTFISH_BLOCK" > "$CLAUDE_MD"
    say "created  $CLAUDE_MD (pilotfish snapshot)"
    n_seeded=$((n_seeded + 1))
  fi

  for frag in "$REPO"/claude/claude-md.d/*.md; do
    [ -f "$frag" ] || continue
    install_md_fragment "$frag"
  done
}

install_md_fragment() {
  local frag="$1"
  local begin_marker end_marker heading h_line tmp total begin end next_h stop
  local pf_begin pf_end

  begin_marker="$(head -1 "$frag")"
  end_marker="$(tail -1 "$frag")"
  case "$begin_marker" in '<!-- aidata:'*':begin -->') : ;;
    *) warn "$frag does not begin with an aidata marker — skipping."; return 0 ;;
  esac
  case "$end_marker" in '<!-- aidata:'*':end -->') : ;;
    *) warn "$frag does not end with an aidata marker — skipping."; return 0 ;;
  esac

  tmp="$(mktemp)"
  total="$(wc -l < "$CLAUDE_MD" | tr -d ' ')"
  begin="$(grep -n -F -x "$begin_marker" "$CLAUDE_MD" | head -1 | cut -d: -f1 || true)"
  end="$(grep -n -F -x "$end_marker" "$CLAUDE_MD" | head -1 | cut -d: -f1 || true)"

  # Already marked: replace the span in place, inclusive of both markers.
  if [ -n "$begin" ]; then
    if [ -z "$end" ] || [ "$end" -lt "$begin" ]; then
      warn "$CLAUDE_MD has $begin_marker with no matching end marker.
   Refusing to guess where the block stops. Fix the markers by hand."
      rm -f "$tmp"; return 0
    fi
    head_upto "$((begin - 1))" "$CLAUDE_MD" > "$tmp"
    cat "$frag" >> "$tmp"
    tail -n +"$((end + 1))" "$CLAUDE_MD" >> "$tmp"
    if cmp -s "$tmp" "$CLAUDE_MD"; then
      rm -f "$tmp"; n_skipped=$((n_skipped + 1)); return 0
    fi
    cat "$tmp" > "$CLAUDE_MD"; rm -f "$tmp"
    say "updated  $(basename "$frag" .md) block in $CLAUDE_MD"
    n_linked=$((n_linked + 1))
    return 0
  fi

  # MIGRATION: the section predates the markers. Its heading is the fragment's
  # first '## ' line; cut the unmarked section out before appending, or the
  # append would duplicate it.
  heading="$(grep -m1 '^## ' "$frag" || true)"
  h_line=''
  [ -n "$heading" ] && h_line="$(grep -n -F -x "$heading" "$CLAUDE_MD" | head -1 | cut -d: -f1 || true)"

  # Never migrate a heading living inside the pilotfish span — upstream-owned.
  # Without this, a fragment headed like one of pilotfish's own sections would
  # cut upstream's text out of the file.
  pf_begin="$(grep -n -F -x "$PILOTFISH_BEGIN" "$CLAUDE_MD" | head -1 | cut -d: -f1 || true)"
  pf_end="$(grep -n -F -x "$PILOTFISH_END" "$CLAUDE_MD" | head -1 | cut -d: -f1 || true)"
  if [ -n "$h_line" ] && [ -n "$pf_begin" ] && [ -n "$pf_end" ] \
     && [ "$h_line" -ge "$pf_begin" ] && [ "$h_line" -le "$pf_end" ]; then
    h_line=''
  fi

  if [ -n "$h_line" ]; then
    next_h="$(tail -n +"$((h_line + 1))" "$CLAUDE_MD" | grep -n '^## ' | head -1 | cut -d: -f1 || true)"
    if [ -n "$next_h" ]; then stop="$((h_line + next_h - 1))"; else stop="$total"; fi
    head_upto "$((h_line - 1))" "$CLAUDE_MD" > "$tmp"
    tail -n +"$((stop + 1))" "$CLAUDE_MD" >> "$tmp"
    # Trim trailing blank lines so the appended block sits exactly one clear.
    printf '%s\n' "$(cat "$tmp")" > "$tmp.trim" && mv "$tmp.trim" "$tmp"
    printf '\n' >> "$tmp"
    cat "$frag" >> "$tmp"
    cat "$tmp" > "$CLAUDE_MD"; rm -f "$tmp"
    say "migrated unmarked $(basename "$frag" .md) section into a marked block"
    n_linked=$((n_linked + 1))
    return 0
  fi

  # Absent entirely: append.
  cp "$CLAUDE_MD" "$tmp"
  printf '\n' >> "$tmp"
  cat "$frag" >> "$tmp"
  cat "$tmp" > "$CLAUDE_MD"; rm -f "$tmp"
  say "appended $(basename "$frag" .md) block to $CLAUDE_MD"
  n_linked=$((n_linked + 1))
}

# --- pilotfish bootstrap: seed only when absent -------------------------------
#
# The agent roles are no longer pilotfish's: since 2026-10-08 they are
# aidata-owned single sources in agents/ and generated per harness by
# install_agents above. Only the pilotfish CLAUDE.md block is still seeded.

seed_pilotfish_block() {
  [ -f "$CLAUDE_MD" ] || return 0
  if grep -q -F "$PILOTFISH_BEGIN" "$CLAUDE_MD"; then
    n_skipped=$((n_skipped + 1)); return 0
  fi

  local tmp begin; tmp="$(mktemp)"
  begin="$(grep -n -E "$AIDATA_MARKER_RE" "$CLAUDE_MD" | head -1 | cut -d: -f1 || true)"

  # The snapshot goes BEFORE the first aidata block, whichever fragment that
  # is — the aidata blocks read as its sequel.
  if [ -n "$begin" ]; then
    head_upto "$((begin - 1))" "$CLAUDE_MD" > "$tmp"
    cat "$PILOTFISH_BLOCK" >> "$tmp"
    printf '\n' >> "$tmp"
    tail -n +"$begin" "$CLAUDE_MD" >> "$tmp"
  else
    cat "$PILOTFISH_BLOCK" > "$tmp"
    printf '\n' >> "$tmp"
    cat "$CLAUDE_MD" >> "$tmp"
  fi

  cat "$tmp" > "$CLAUDE_MD"; rm -f "$tmp"
  say "seeded   pilotfish block into $CLAUDE_MD — run pilotfish's installer to upgrade"
  n_seeded=$((n_seeded + 1))
}

# --- user settings hooks: surgical jq merge ------------------------------------
#
# Owns nothing in settings.json. It ADDS five hook entries and never modifies or
# removes anything already there: an entry is added only when no hook anywhere
# in the file already carries its exact command string, which is what makes a
# re-run a no-op.
#
# The three gate entries (approval, disarm, session-start) use the hooks EXEC
# form: because "args" is present the command is executed directly and each
# args element is passed as one argument with no shell quoting, so
# ${CLAUDE_PROJECT_DIR} (the project root where the session started) reaches
# the script as $1 whatever the path contains.

install_user_hooks() {
  local bell_stop bell_notify gate_pre gate_stop session_start specs base tmp

  # omp/extensions/bell.ts hand-copies these two sound paths; change both.
  bell_stop='afplay /System/Library/Sounds/Glass.aiff 2>/dev/null || true'
  bell_notify='afplay /System/Library/Sounds/Ping.aiff 2>/dev/null || true'
  gate_pre="$CLAUDE_HOME/hooks/approval-gate.sh"
  gate_stop="$CLAUDE_HOME/hooks/disarm-gate.sh"
  session_start="$CLAUDE_HOME/hooks/gate/session-start.sh"

  specs="$(jq -n \
    --arg bell_stop "$bell_stop" \
    --arg bell_notify "$bell_notify" \
    --arg gate_pre "$gate_pre" \
    --arg gate_stop "$gate_stop" \
    --arg session_start "$session_start" \
    '[
      { event: "Stop", cmd: $bell_stop, entry: {
          hooks: [ { type: "command", command: $bell_stop, async: true } ] } },
      { event: "Notification", cmd: $bell_notify, entry: {
          hooks: [ { type: "command", command: $bell_notify, async: true } ] } },
      { event: "PreToolUse", cmd: $gate_pre, entry: {
          matcher: "Agent|Workflow|Write|Edit|NotebookEdit|Bash",
          hooks: [ { type: "command", command: $gate_pre,
                     args: ["${CLAUDE_PROJECT_DIR}"], timeout: 15,
                     statusMessage: "approval gate" } ] } },
      { event: "Stop", cmd: $gate_stop, entry: {
          hooks: [ { type: "command", command: $gate_stop,
                     args: ["${CLAUDE_PROJECT_DIR}"] } ] } },
      { event: "SessionStart", cmd: $session_start, entry: {
          hooks: [ { type: "command", command: $session_start,
                     args: ["${CLAUDE_PROJECT_DIR}"] } ] } }
    ]')"

  if [ -e "$SETTINGS" ] && [ ! -f "$SETTINGS" ]; then
    warn "$SETTINGS exists and is not a regular file. Skipping the hooks merge."
    return 0
  fi

  if [ -f "$SETTINGS" ]; then
    if ! jq -e . "$SETTINGS" >/dev/null 2>&1; then
      warn "$SETTINGS is not valid JSON — NOT touched. Fix it by hand and re-run.
   check: jq . '$SETTINGS'"
      return 0
    fi
    base="$SETTINGS"
  else
    base='/dev/null'
  fi

  tmp="$(mktemp "$SETTINGS.aidata.XXXXXX")"

  if ! jq --indent 2 -n --argjson specs "$specs" --slurpfile doc "$base" '
    def hascmd($c): [ .. | objects | select(.command? == $c) ] | length > 0;
    ($doc[0] // {})
    | reduce $specs[] as $s (.;
        if hascmd($s.cmd) then .
        else .hooks[$s.event] = ((.hooks[$s.event] // []) + [$s.entry])
        end)
  ' > "$tmp" 2>/dev/null || ! jq -e . "$tmp" >/dev/null 2>&1; then
    rm -f "$tmp"
    warn "the hooks merge for $SETTINGS did not produce valid JSON — file untouched."
    return 0
  fi

  if [ -f "$SETTINGS" ] && cmp -s "$tmp" "$SETTINGS"; then
    rm -f "$tmp"; n_skipped=$((n_skipped + 1)); return 0
  fi

  # mktemp makes the file 0600; carry the live file's mode across so the merge
  # does not quietly retighten a config the user reads with other tools.
  local existed='no' mode
  if [ -f "$SETTINGS" ]; then
    existed='yes'
    mode="$(stat -f '%OLp' "$SETTINGS" 2>/dev/null || echo 644)"
  else
    mode=644
  fi
  chmod "$mode" "$tmp"
  mv "$tmp" "$SETTINGS"
  if [ "$existed" = 'yes' ]; then
    say "merged   bell + gate hooks into $SETTINGS"
    n_linked=$((n_linked + 1))
  else
    say "created  $SETTINGS (bell + gate hooks)"
    n_seeded=$((n_seeded + 1))
  fi
}

# --- run ----------------------------------------------------------------------

printf 'aidata install — repo: %s\n\n' "$REPO"

mkdir -p "$CODE/.claude" "$CLAUDE_HOME/agents" "$CLAUDE_HOME/hooks"

printf 'project doctrine\n'
link_managed "$REPO/CLAUDE.md"            "$CODE/CLAUDE.md"
link_managed "$REPO/settings.local.json"  "$CODE/.claude/settings.local.json"

printf '\nagents home (~/.agents)\n'
install_agents_home

printf '\nreview system\n'
link_managed "$REPO/claude/review/global.md"   "$AGENTS_HOME/review/global.md"
link_managed "$REPO/claude/review/go.md"       "$AGENTS_HOME/review/go.md"
link_managed "$REPO/claude/review/review.sh"   "$AGENTS_HOME/review/review.sh"

printf '\nhooks\n'
link_managed "$REPO/claude/hooks/approval-gate.sh" "$CLAUDE_HOME/hooks/approval-gate.sh"
link_managed "$REPO/claude/hooks/disarm-gate.sh"   "$CLAUDE_HOME/hooks/disarm-gate.sh"
install_user_hooks

printf '\ngate scripts (shared)\n'
install_gate_scripts

printf '\nomp harness\n'
install_omp
install_omp_hook_stub

printf '\nhindsight memory server\n'
install_hindsight

printf '\nskills\n'
install_skills

printf '\nexternal skills\n'
install_external_skills

printf '\nagent roles\n'
install_agents

printf '\npilotfish bootstrap\n'
seed_pilotfish_block

printf '\nglobal CLAUDE.md\n'
install_md_blocks

printf '\n%s\n' '----------------------------------------'
printf 'linked/updated %d · seeded %d · skipped %d · warned %d\n' \
  "$n_linked" "$n_seeded" "$n_skipped" "$n_warned"

if [ "$n_warned" -gt 0 ]; then
  printf '\nInstall finished with warnings — see above. Nothing was overwritten.\n' >&2
  exit 1
fi
