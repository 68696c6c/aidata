# aidata: process floor

Tracked rule floor for this repo, printed into every session by the global
SessionStart hook (`gate/session-start.sh`, capped at 200 lines). Keep it
short: every line costs context in every session. Distilled from the
2026-08-31 quote-blind gate findings, the 2026-12-21 pipeline-inversion,
live-checkout, and gate-orchestration findings in todo.md, and the
2026-12-21 session.

## The gate scanner is quote-blind

Named in todo.md as the 2026-08-31 quote-blind command-splitter and
quote-naive flag-guard findings:

- Prefer the grep/read tools over shell text search. The splitter breaks on
  `|`, `;`, `&&` inside quotes, and the redirect pre-check fires on `>` and
  backticks inside quotes: alternation grep and jq format strings get
  denied while disarmed.
- No redirection while disarmed.
- `git rev-list` and `git ls-tree` are blocked while disarmed; use
  `git show` / `git cat-file` instead.

## Pipeline and tracker

Named in todo.md as the 2026-12-21 pipeline-inversion finding and the
2026-12-21 gate-orchestration work item:

- The deterministic pipeline state machine is omp-only. Claude sessions
  follow plan → executor → verifier → reviewer by convention, not mechanism.
- The tracker is `todo.md`, never Linear.

## Live-checkout hygiene

Named in todo.md as the 2026-12-21 live-checkout finding (Aaron, 2026-12-21):

- The live gate follows THIS checkout: hooks, roles, and review doctrine are
  symlinked or generated from it, so whatever it holds is the live behavior
  in every repo.
- A stalled PR chain or a dirty live checkout is a BLOCKER to surface, not
  status to file. Session-end hygiene: commit or discard; name any open PRs
  touching linked files.
- Stay on main in this checkout unless a plan says otherwise.

## Plans and memory

- Plans live in `~/.agents/plans/aidata/`; `/approved` arms the gate.
- Hindsight memory server at localhost:8888; retain durable facts at session
  end.
