---
name: implementation-planning
description: >-
  Write the implementation plan for a Linear ticket before any code changes.
  Use when planning how a ticket will be implemented; produces a plan in the
  repo's _plans folder covering design fit, decisions, ordered steps,
  verification, and fallback.
---

## What a good implementation plan looks like
A good implementation plan describes the process for completing a Linear ticket, including the necessary steps, decisions, verification process, and any relevant technical details.
It should include a link to the Linear Issue at the very top and does not restate what is already in the Issue.
Plans are written to the repo's local `_plans` folder (which should be .gitignored).  Never write plans to a hidden directory or outside the repo they are changing.
The plan should list each file to be touched, a short summary of what the change should include, and the method for making the change (code generation, copy/paste+modify, hand coding from scratch as a last resort, etc.)
The plan should also call out any risks associated with the changes

### Template
```md
# Implementation Plan: <Linear Issue ID> (<YYYY-MM-DD>)

<link to the Linear Issue>

## Design fit
The closest existing sibling this follows and why, where the code lives, and which consumers read or call it. Name every recorded pattern this change touches, each with its closest sibling as file:line (for example the service-boundary error split, repo-owned validation, controllers bind and format only); write "none" only when the change touches no service boundary, repo write, controller, enum, or config surface.

## Decisions
Every decision as a concise question on its own line, followed by an `Options:` line, then each proposed option on its own line with the rule that settles it; at least one option line is required.

## Steps
The ordered work, one step per coherent change, each small enough that a reviewer can tell when it is done.

## Verification
The exact commands or checks that prove it works, with the observable result each one has to produce.

## Fallback
How to undo this if it turns out wrong, and what the system does in the meantime.
```

The executor must not make mistakes.  It is expected to produce code that complies with all conventions and instructions on the first try.  Clarification and correction must be handled at the planning stage, not the review stage.
The executor should be doing TDD.  Writing/editing a test first, making sure it fails, then implementing the change and making sure the test passes.  This process should be followed for each commit.
The executor needs to follow conventions and best-practices from the beginning, not rely on reviewer/verifier/human testing to enforce them after the fact.
The executor must not write useless comments.  Code must be readable enough that it does not need prose explanations.  Code should be structured in such a way to communicate its intent instead of requiring documentation to explain its purpose or structure.
