# ADR 0004: Scope Boundary - No CI/CD, Streaming, or Pipeline Orchestration

## Status
Accepted

## Context
Background research for this project included a video on production
healthcare data pipelines (covering CI/CD, a Builder design pattern
for modular pipeline construction, and multi-hospital HIPAA-compliant
orchestration via a platform called Ascend) and a senior engineer's
detailed build guide, which specified a full Docker + Make + GitHub
Actions CI + automated test harness architecture for this same lab.
A decision was needed on how much of that tooling to actually
implement, versus treat as background context, given the lab itself
is explicitly scoped as a SQL analysis and star schema design
exercise (4 business questions, schema DDL, ETL narrative,
reflection) with no explicit requirement for build automation, CI,
or orchestration.

## Decision
This project implements: Docker Compose (containerizing the MySQL
database only, per direct guidance received mid-project), and manual,
hand-run SQL test/parity checks (tests/parity_checks.sql). This
project does NOT implement: a Make-based build system, GitHub Actions
CI, an automated test-running harness/script layer, a Builder design
pattern for pipeline construction, or any streaming/real-time
ingestion mechanism.

## Consequences

Positive:
- Effort stayed concentrated on the actual graded substance of the
  lab -- query analysis, schema design, ETL correctness, and
  measured performance comparison -- rather than being spent on
  infrastructure scaffolding with no required deliverable attached to
  it.
- Docker containerization was still adopted, providing genuine
  reproducibility benefit (any reviewer can run docker compose up and
  get an identical MySQL environment) without requiring the full
  orchestration layer around it.
- The manual parity checks (tests/parity_checks.sql) still deliver
  the core value an automated test suite would provide -- proof that
  the star schema's numbers match the OLTP source -- just executed
  by hand rather than via a script or CI pipeline.

Negative:
- Re-running the full pipeline (OLTP schema -> volume generation ->
  ETL load -> parity checks) requires manually executing each SQL
  file in the correct order, rather than a single command
  (e.g., make all) reproducing the entire project state.
- There is no automated regression protection -- if a future change
  to any schema or ETL file introduced a correctness bug, nothing
  would flag it automatically; the parity checks would need to be
  re-run manually to catch it (as happened during this project's own
  Stage 4 date-generation bug, found only because the checks were run
  deliberately, not because a test suite failed).
- This project's data volume (~52,000 encounters) and single-analyst
  workflow do not exercise or demonstrate any of the operational
  concerns (deployment automation, CI-driven correctness gating,
  multi-environment consistency) that CI/CD and orchestration
  tooling exist to solve -- those remain unvalidated in this context.

## Alternatives Considered

Implement the full senior-recommended stack (Make, GitHub Actions CI,
automated test harness, Builder pattern): rejected as
over-engineering for this project's actual scope. The senior's own
guide explicitly frames this tooling as demonstrating professional
practice rather than being required by the lab itself, and building
it would have consumed effort disproportionate to its relevance for
a single-analyst, non-recurring SQL analysis exercise.

Implement CI/CD but skip Make (e.g., GitHub Actions running raw SQL
files directly): rejected as a partial, inconsistent middle ground --
CI without a reliable local orchestration layer to mirror would create
two divergent ways of running the project, more confusing than either
full automation or the manual approach chosen here.

Skip Docker as well, running MySQL locally with no containerization:
rejected once direct guidance was received to containerize the
database specifically; genuinely useful even standalone (environment
reproducibility, isolation from other local projects), independent of
whether the broader orchestration layer is built.