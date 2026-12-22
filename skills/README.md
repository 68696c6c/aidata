# Linear Structure
- BitStorm engineers work solo on projects for one or more clients simultaneously.
- A Linear Team represents a BitStorm client.
- Each Team should have a single active Linear Project so that the engineer only needs to keep track of a single backlog.
- Use project-level labels to group issues by product (e.g. git repo or monorepo package/app) and feature (e.g. "Intake", "Case Management")
- Use Milestones to group issues into completion-oriented phases (e.g. alpha test deliverable, production release, client handoff).
- The Project Overview page should include:
  - a short set of overall goals that describe what the client wants to accomplish at the top.
  - a Milestones section with a single-sentence goal and deadline for each Milestone.

# Process
- Work is delivered in 1-week cycles and presented to the client at a weekly demo
  - Each demo call is recorded and parsed by an agent that creates Linear Issues for any action items
- Backlog Grooming is done after the demo call once the action item tickets land: load the `linear-refinement` skill, which turns the action item tickets and engineer notes into prioritized, estimated issues (written with the `linear-issue-writing` skill) and cleans out stale ones.
- Sprint planning:
  - Done immediately after Backlog Grooming.
  - Search the backlog for at least one demo-able feature from the current milestone, a long-term blocker (if available, e.g. Twilio setup), and a tech debt task / bug fix stories.  If capacity allows, add more demo-able feature Issues.
  - The selection estimates should fit with historical velocity.
- Implementation: load the `implementation-planning` skill to turn the highest priority ticket from the sprint into an implementation plan.
  - If the ticket does not conform to the "What a good issue looks like" criteria or lacks an estimate, abort the planning and inform the user that the ticket needs refinement first.
  - Each decision in the plan must be approved by the human.
