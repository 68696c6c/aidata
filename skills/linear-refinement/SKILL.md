---
name: linear-refinement
description: >-
  Groom the Linear backlog so the board accurately reflects the scope and
  priority of outstanding work. Use after the weekly demo to turn action items
  and engineer notes into deliverable issues, prioritize and estimate the
  backlog, split oversized work into epics, and clean out stale issues.
---

# Linear refinement

## Purpose

Make the Linear board accurately reflect the scope and priority of outstanding work.

- Backlog Grooming:
    - done after the demo call once the action item tickets land
    - take the action item tickets and any engineer notes from weekly demo and turn them into deliverable Issues
        - An issue should describe a concrete task with a defined outcome. If it is not a task, it does not belong in the issue tracker.
        - If the work is exploratory, label it as a Research Spike and define the deliverable as a spec, design, or investigation report.
        - If the work is a feature idea or vague goal, push it up to a project doc or PRD, then create issues from that plan.
        - Titles should be easy to scan on lists and boards. State the task directly.
        - Descriptions should include only what is needed to do the work.  An optional single-sentence summary at the top.  A checklist of acceptance criteria is always required.  An optional notes section at the bottom for useful context or developer suggestions (libraries to use, existing code to reference, etc.), but keep it short.  Every issue should be glanceable.
        - Customer requests are input, not instructions. Translate them into the underlying need.
        - don't create duplicate issues.  if the action item already has an issue in the backlog, update it to include any new information.  the duplicate is already in progress, create a new issue and mark it as related
        - set the blocking/blocked by fields on issues to record dependencies
    - prioritize the backlog based on the Project and Milestone goals, user impact, risk, and blockers
        - Urgent: blocking users, security, data loss
        - High: core functionality, key user needs
        - Medium: improvements, enhancements
        - Low: nice-to-have, minor improvements
    - assign estimates to the issues, starting from the top (highest priority) of the backlog
        - First consider whether the issue has enough information to be estimated.  if not, identify what is missing and add the detail to the issue.  if the issue is still too vague to estimate, create a sub-issue labeled as a Research Spike to answer the outstanding questions
        - An issue with sub-issues represents an epic and should not have an estimate of its own; its estimate is the sum of its sub-issue estimates.
        - estimates larger than an 8 are broken into sub-issues
            - If you cannot describe the deliverable in one sentence or the acceptance criteria in a handful of bullets, it is probably too big.
        - an estimated issue must be deliverable within a 1 week cycle.  If not, it should converted into an epic and sub-issues
        - a human must approve the content and estimate of each new ticket
    - Clean out stale issues, starting from bottom of the backlog
        - propose stale, low ranked issues to the human and ask if they should be canceled, re-scoped, re-prioritized, or left as-is
