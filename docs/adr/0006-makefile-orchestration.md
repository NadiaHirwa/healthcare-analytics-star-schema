# ADR 0006: Adopt a Makefile for Pipeline Orchestration

## Status
Accepted (supersedes ADR 0004's orchestration boundary)

## Context
ADR 0004 explicitly excluded a Make-based build system from this
project's scope, reasoning that the manual, step-by-step Workbench
workflow was sufficient for the lab's actual requirements. That
reasoning held until direct instruction was received that using a
Makefile carries bonus credit for this assessment -- a grading
incentive that ADR 0004 did not, and could not, have weighed.

## Decision
A Makefile was added, wrapping the same Docker/MySQL commands used
manually throughout this project (see `Makefile`, `scripts/
run_queries.sh`). It orchestrates the exact sequence already
established and documented elsewhere in this repo: `oltp -> volume
-> queries -> star -> etl -> test`. No new SQL logic was introduced;
the Makefile only automates running the SQL files already reviewed,
tested, and documented earlier in this project.

Adminer (a lightweight web-based MySQL client) was added to
`docker-compose.yml` alongside this change, as a convenient
alternative to MySQL Workbench for browsing the database -- not a
requirement, and Workbench remains fully supported.

## Consequences

Positive:
- `make load-all` reproduces the entire project state in one command,
  directly closing the exact limitation ADR 0004 accepted as a
  trade-off ("no single command reproducing the entire project
  state").
- Individual targets (`make etl`, `make test`, etc.) still allow
  re-running one step at a time, preserving the same granular control
  the manual workflow always had.
- A `make help` target and a documented "Without Make" fallback (see
  README) mean the project remains usable even for a reviewer without
  `make` installed or unfamiliar with it.

Negative:
- Introduces a new tool dependency (GNU Make) and a new file
  (`scripts/run_queries.sh`) that did not exist when this project's
  correctness was originally verified -- re-verified by confirming
  the Makefile's targets call the identical, already-tested SQL files
  in the identical order, with no logic changes.
- ADR 0004's other conclusions (no CI/CD, no streaming ingestion, no
  Builder pattern) remain unchanged and still apply; only the
  Make-specific portion of that decision is superseded here.

## Alternatives Considered

Amend ADR 0004 directly instead of writing a new ADR: rejected, to
preserve ADR 0004 as an accurate historical record of the reasoning
at the time it was written -- superseding it with a new, dated
decision is more honest than editing history to look like the
original decision anticipated this change.