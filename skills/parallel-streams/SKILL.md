---
name: parallel-streams
description: Parallel streams, the central-and-stream process for building several tickets of one project at once in separate worktrees. Load FIRST when resuming or acting as the central session; setting up a stream or writing its kickoff; starting as a stream from a kickoff; sending or answering any `lanes` message; naming a base, a push order or a migration version across streams.
---

# Parallel streams

Aaron's process (2026-09-10, restarted 2026-12-07). This file is its single record: follow it as written.
A change to it is Aaron's decision. Propose the edit to him, apply nothing until he approves, and record the
approved change here and nowhere else.

## Roles

- **Central**: one session in the project's main clone. It owns stream setups and kickoffs, the slot and its
  queue, push order and bases, the chain, the migration registry, ticket sequencing, staging deploy order,
  memory and handoffs, and any file two streams both change. It writes to Aaron only for one of those, or when
  he asks. What Aaron and a stream discussed stays between them.
- **Stream**: one session per ticket, in its own worktree, named after its branch. It owns its plan,
  executors, reviewer, verifier, gates and pull request. It takes its rulings from Aaron in its own
  conversation and records each one as an acceptance criterion on its ticket.

## The slot

One slot exists. It covers what every worktree shares: the compose project `ops`, host ports 8000, 9000 and
9001, the `app:built` image, and Aaron's dev app on those same ports.

- **Needs the slot:** any `make -C ops` target, `make e2e`, `make e2e-up`, and `git push` (the push hook runs
  the gate). Aaron's dev app is down for the length of the slot.
- **Runs freely, in parallel, at any time, including while another stream holds the slot:** everything inside
  a stream's own worktree: `make test`, `make lint`, `make test-gates`, single packages, vitest, typecheck,
  web builds. Each worktree has its own compose project and its own database port.
- **Inside one worktree:** one suite at a time against its test database, so a reviewer and a verifier take turns.

The handshake, in these words:

1. Stream to central: `lanes request <branch>`, with the head, the base, what will run, and whether it is a
   push.
2. Central confirms `docker ps -a` shows only worktree databases and nothing listens on 8000, 9000 or 9001,
   then sends `lanes go <branch>`. A request that arrives while the slot is taken waits in central's queue,
   and central tells that stream it is queued.
3. The stream's executor runs the lane in the foreground, logging `date -u` before and after each step. A
   lane that uses `make e2e-up` starts with `make -C ops image-ci`. It ends with the teardown.
4. Stream to central: `lanes done <branch>`, with the stamps, the result, the log directory, and for a push
   the pushed head and the pull request number.
5. Central confirms `docker ps -a` is clear and gives the slot to the next request in the queue.

Done when `docker ps -a` shows no `ops` container and every queued request has its `lanes go`.

- A slot that has waited on Aaron for about 10 minutes is released and requested again.
- A push slot is requested on the head that will ship, after the reviewer and the verifier have reported and
  their fixes are committed. The verifier's lane claims run inside that slot, before the push.
- A push that dies on a dropped connection with the gate green is reported; one retry on a fresh arm.

## Central: resuming

1. Read "RESUME HERE" in the newest handoff.
2. Read the live state: `date -u`, `docker ps -a`, ListAgents, the open pull requests, each stream worktree's
   head and tree.
3. Report to Aaron once: heads, the chain, who holds the slot, what is owed.

Done when every fact in the report was read in this turn.

## Central: starting a stream

1. Name the branch (the ticket's Linear `gitBranchName`), the base (the chain top) and the env overrides the
   worktree needs (at least a `HOST_DB_PORT` no other worktree uses).
2. In an armed turn, from the main clone, run one command with the stream's facts in its environment:
   `STREAM_TICKET=<ticket> STREAM_CENTRAL="<your name as ListAgents shows it>" STREAM_WORDS="<Aaron's words
   that started the stream; omit the variable when there are none>" bash <this skill's folder>/setup.sh
   <branch> <base> <KEY=VALUE ...>`. The script fills `KICKOFF.md` from those facts and writes it into the
   worktree; central writes nothing.
3. Tell Aaron one line: the stream's name and its worktree path. He starts `claude` there and says go.

Done when the stream's first message to central names itself, its branch and its base.

## Chain, bases and migrations

- The open pull requests form one linear chain from main. A stream is cut from the chain top, and its pull
  request targets its neighbor. Central states the chain in every kickoff and every handoff.
- When two streams start from the same commit, central names the push order. The second rebases onto the first
  after the first's push; that rebase is the stream's own work, and nothing below it moves.
- A stream asks central for its base before its push slot request and again before `gh pr create`, sets
  `GITHUB_BASE_REF` to it, and runs `make test-gates` against it.
- A migration is minted by the goose generator inside the stream's armed run and registered with central
  before any slot request. The stream stacked later sorts above the earlier one, and above its base's newest.
- When two streams change the same file, central compares both diffs and tells each stream which hunks meet.
  The second to rebase re-runs the tests of every function both changed.
- Merging is Aaron's. Central gives him the order.

## Messages

A stream writes to central for: a `lanes` message; a base, push-order or migration question; a file another
stream also changes; `ready to merge <PR>` with the gate summary; a blocker Aaron has left unanswered. Suite
stamps ride along with the next of those. The first line of every message states its point.

## Worktree rules

- `HOST_DB_PORT` is exported for every root make target and for the push.
- Root compose in a worktree means the `--no-deps` targets (`make test`, `make lint`). The dev app,
  `make env-update` and `gitnexus analyze` belong to the main clone.
- Central writes memory. A stream records on its ticket and in its pull request body.
- A stream writes its plan in `_plans/` in its worktree.
- A finished stream (pushed, pull request open, nothing more of its own to run) runs `make local-down` in its
  worktree as its last step and tells central.

## Hands off to

`implementation-planning` for a stream's plan; `linear-issue-writing` for tickets.
