#!/usr/bin/env bash
# test.sh: run the bypass corpus (cases.tsv) against a gate and report
# expected-vs-actual verdicts.
#
# Two harnesses:
#   (default)   the Claude approval-gate hook, exercised end-to-end through its
#               real contract: Claude-format JSON on stdin, project dir as $1.
#   --direct    scan-bash.sh itself, one mode per case (unit level).
#
# After the corpus, a third section exercises session-start.sh (the
# SessionStart context printer) against fixture repos built in $WORK; those
# cases run under either harness flag and fold into the same pass/fail count.
#
# Usage:
#   ./test.sh                 # end-to-end against ${GATE_HOOK:-../claude/hooks/approval-gate.sh}
#   ./test.sh --direct        # unit against ${SCAN_BASH:-./scan-bash.sh}
#
# Exit 0 when every case matches its expected verdict, 1 otherwise.
# Lines whose expected column says allow must print NOTHING to stdout in
# end-to-end mode; anything containing "deny" is a denial. That mirrors how the
# harness itself reads the hook's output.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CASES="${CASES:-$DIR/cases.tsv}"
GATE_HOOK="${GATE_HOOK:-$DIR/../claude/hooks/approval-gate.sh}"
SCAN_BASH="${SCAN_BASH:-$DIR/scan-bash.sh}"

DIRECT=0
[ "${1:-}" = "--direct" ] && DIRECT=1

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0

verdict_e2e() {
  # $1 mode, $2 raw command (with \n escapes)
  local mode="$1" raw="$2" proj out
  proj="$WORK/proj"
  rm -rf "$proj"
  mkdir -p "$proj/.agents"
  [ "$mode" = "armed" ] && touch "$proj/.agents/plan-approved"
  out="$(jq -cn --arg c "$(printf '%b' "$raw")" '{tool_name:"Bash",tool_input:{command:$c}}' \
    | bash "$GATE_HOOK" "$proj" 2>/dev/null || true)"
  if printf '%s' "$out" | grep -q '"deny"'; then
    printf 'deny'
  else
    printf 'allow'
  fi
}

verdict_direct() {
  # $1 mode, $2 raw command
  local mode="$1" raw="$2" scan_mode
  # corpus "armed" exercises the orchestrator scan (what an armed gate still
  # refuses); "disarmed" exercises the read-only allowlist.
  scan_mode="--orchestrator"
  [ "$mode" = "disarmed" ] && scan_mode="--disarmed"
  if printf '%b' "$raw" | bash "$SCAN_BASH" "$scan_mode" >/dev/null 2>&1; then
    printf 'allow'
  else
    printf 'deny'
  fi
}

while IFS=$'\t' read -r mode raw expected _rest; do
  case "$mode" in '' | \#*) continue ;; esac
  # "both" runs the case once per mode; an explicit mode runs it there only.
  modes="$mode"
  [ "$mode" = "both" ] && modes="disarmed armed"
  for m in $modes; do
    if [ "$DIRECT" -eq 1 ]; then
      actual="$(verdict_direct "$m" "$raw")"
    else
      actual="$(verdict_e2e "$m" "$raw")"
    fi
    if [ "$actual" = "$expected" ]; then
      pass=$((pass + 1))
    else
      fail=$((fail + 1))
      printf 'FAIL [%s] %-46s expected=%s actual=%s\n' "$m" "$(printf '%b' "$raw" | tr '\n' '~')" "$expected" "$actual"
    fi
  done
done < "$CASES"

# --- session-start.sh: context-printer cases ---------------------------------
#
# session-start.sh (the user-global SessionStart hook) is a context printer,
# not a verdict gate, so its cases cannot live in the TSV corpus: they build
# fixture repos under $WORK and assert on printed output. Every invocation
# feeds a fake hook JSON payload on stdin: draining it without breaking is
# part of the contract, exercised by each case rather than forced into the
# corpus format.

SESSION_START="${SESSION_START:-$DIR/session-start.sh}"
HOOK_JSON='{"session_id":"test","hook_event_name":"SessionStart","cwd":"/tmp"}'

# ss_repo DIR: make DIR a git repo with one empty commit (setup only).
ss_repo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" -c user.email=test@test -c user.name=test commit -q --allow-empty -m init
}

# Case 1: process.md passthrough prints the floor under its header, followed
# by the state block; the stdin JSON payload does not break it.
ss1="$WORK/ss1"
ss_repo "$ss1"
mkdir -p "$ss1/.claude"
printf 'PROCESS-FLOOR-SENTINEL: quote-blind gate rules live here\n' > "$ss1/.claude/process.md"
rc=0
out="$(printf '%s' "$HOOK_JSON" | bash "$SESSION_START" "$ss1" 2>/dev/null)" || rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s' "$out" | grep -q '^## Project process (from .claude/process.md)$' \
  && printf '%s' "$out" | grep -q 'PROCESS-FLOOR-SENTINEL' \
  && printf '%s' "$out" | grep -q '^## Session state$'; then
  pass=$((pass + 1))
else
  fail=$((fail + 1))
  printf 'FAIL [session-start] process.md passthrough (rc=%d)\n' "$rc"
fi

# Case 2: a repo without process.md prints the state block only.
ss2="$WORK/ss2"
ss_repo "$ss2"
rc=0
out="$(printf '%s' "$HOOK_JSON" | bash "$SESSION_START" "$ss2" 2>/dev/null)" || rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s' "$out" | grep -q '^## Session state$' \
  && printf '%s' "$out" | grep -q '^branch: main$' \
  && ! printf '%s' "$out" | grep -q 'Project process'; then
  pass=$((pass + 1))
else
  fail=$((fail + 1))
  printf 'FAIL [session-start] state-block-only without process.md (rc=%d)\n' "$rc"
fi

# Case 3: outside any git repo the hook exits 0 with no output, both with the
# dir as $1 and with no argument from that cwd.
ss3="$WORK/ss3"
mkdir -p "$ss3"
rc=0
out="$(printf '%s' "$HOOK_JSON" | bash "$SESSION_START" "$ss3" 2>/dev/null)" || rc=$?
rc2=0
out2="$(cd "$ss3" && printf '%s' "$HOOK_JSON" | bash "$SESSION_START" 2>/dev/null)" || rc2=$?
if [ "$rc" -eq 0 ] && [ "$rc2" -eq 0 ] && [ -z "$out" ] && [ -z "$out2" ]; then
  pass=$((pass + 1))
else
  fail=$((fail + 1))
  printf 'FAIL [session-start] outside-git-repo minimal output (rc=%d/%d, %d/%d bytes)\n' \
    "$rc" "$rc2" "${#out}" "${#out2}"
fi

# Case 4: the 200-line cap truncates the floor and prints the notice with the
# byte size; content past the cap never reaches the session.
ss4="$WORK/ss4"
ss_repo "$ss4"
mkdir -p "$ss4/.claude"
{
  printf 'EARLY-LINE-SENTINEL\n'
  for i in $(seq 2 250); do
    if [ "$i" -eq 250 ]; then
      printf 'LATE-LINE-SENTINEL\n'
    else
      printf 'rule line %d\n' "$i"
    fi
  done
} > "$ss4/.claude/process.md"
rc=0
out="$(printf '%s' "$HOOK_JSON" | bash "$SESSION_START" "$ss4" 2>/dev/null)" || rc=$?
if [ "$rc" -eq 0 ] \
  && printf '%s' "$out" | grep -q 'EARLY-LINE-SENTINEL' \
  && ! printf '%s' "$out" | grep -q 'LATE-LINE-SENTINEL' \
  && printf '%s' "$out" | grep -qE '\[process.md truncated: 200 of 250 lines \([0-9]+ bytes\) shown'; then
  pass=$((pass + 1))
else
  fail=$((fail + 1))
  printf 'FAIL [session-start] 200-line cap truncation notice (rc=%d)\n' "$rc"
fi

# Cases 5-6: the stdin drain must not hang on a TERMINAL. A tty never sends
# EOF, so the unfixed hook's `cat` blocked in read() forever (verifier: lsof
# showed cat on /dev/tty after `bash gate/session-start.sh /tmp <&-` from a
# job-control shell, where closed fd 0 materializes as the controlling tty).
# The repro needs a pty held EOF-free, impossible to express reliably in pure
# shell (script(1) forwards or dies on its own stdin EOF depending on the
# caller's context), so python3's pty.fork supplies it: the child is a
# session leader on the pty, the master stays open and silent, and a 5s
# deadline turns a hang into kill -9 (rc 137) instead of a stuck test run.
ss_pty="$WORK/ss-pty.py"
cat > "$ss_pty" <<'EOF'
import os, pty, signal, sys, time

script, mode, root, out = sys.argv[1:5]
pid, fd = pty.fork()
if pid == 0:  # child: session leader, fds 0,1,2 = pty slave
    if mode == "closed":
        os.close(0)
    o = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
    os.dup2(o, 1)
    os.dup2(o, 2)
    os.execvp("bash", ["bash", script, root])
deadline = time.time() + 5
while time.time() < deadline:
    wpid, status = os.waitpid(pid, os.WNOHANG)
    if wpid:
        sys.exit(os.waitstatus_to_exitcode(status))
    time.sleep(0.05)
os.kill(pid, signal.SIGKILL)
os.waitpid(pid, 0)
sys.exit(137)
EOF

ss5="$WORK/ss5"
ss_repo "$ss5"
if command -v python3 >/dev/null 2>&1; then
  # Case 5: stdin is a terminal outright: the reliable repro of the hang
  # (the unfixed hook fails this: killed at the deadline, rc 137).
  rc=0
  python3 "$ss_pty" "$SESSION_START" tty "$ss5" "$WORK/ss5-tty.out" || rc=$?
  if [ "$rc" -eq 0 ] && grep -q '^## Session state$' "$WORK/ss5-tty.out"; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL [session-start] tty stdin returns promptly (rc=%d)\n' "$rc"
  fi

  # Case 6: fd 0 closed pre-exec, but the fixture's os.open(out) immediately
  # retakes fd 0, so at exec fd 0 is the write-only output file, not the pty:
  # `[ ! -t 0 ]` passes and cat's read fails at once (|| true). What this pins
  # is the exit-0 contract; it discriminates against the unfixed hang only
  # where a closed fd 0 materializes as the controlling tty (a real
  # job-control terminal, not this fixture).
  rc=0
  python3 "$ss_pty" "$SESSION_START" closed "$ss5" "$WORK/ss5-closed.out" || rc=$?
  if [ "$rc" -eq 0 ] && grep -q '^## Session state$' "$WORK/ss5-closed.out"; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL [session-start] closed-stdin fixture returns promptly (rc=%d)\n' "$rc"
  fi
else
  printf 'SKIP [session-start] tty/closed-stdin drain cases (python3 not found)\n'
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
