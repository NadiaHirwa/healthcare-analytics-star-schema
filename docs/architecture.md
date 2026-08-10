# Architecture

## Overview

This project has two parallel data layers connected by an ETL
process, all running inside a single containerized MySQL instance,
orchestrated end-to-end by a Makefile.

![Architecture diagram](healthcare_analytics_architecture.png)

## Components

**Makefile** — the single entry point for the whole project. Wraps
Docker Compose and MySQL client commands so the full pipeline can be
reproduced with a handful of commands (`make up`, `make oltp`,
`make volume`, `make star`, `make etl`, `make test`, `make parity`),
rather than requiring manual, one-off commands typed by hand. See
`docs/adr/0006-makefile-orchestration.md` for why this was adopted
partway through the project, and `docs/adr/0004` for the boundary
this stayed within (no CI, no streaming, no build-automation beyond
this).

**OLTP layer** (`sql/oltp_schema.sql`, `sql/generate_volume.sql`)
The normalized (3NF) source of truth, mirroring how the hospital's
real operational system would be structured. All business facts
originate here. Enforces referential integrity and a `CHECK`
constraint (`chk_discharge_after_encounter`) preventing invalid date
ordering — added specifically after that exact bug was found in
generated data. Volume generation is fully reproducible: `SELECT
RAND(42)` seeds the session, so a fresh reset-and-rebuild produces
identical data every time.

**ETL process** (`sql/etl_load.sql`) A one-directional
transformation: reads from the OLTP layer, writes into the star
schema layer. Never writes back to OLTP. Computes pre-aggregated
metrics (diagnosis/procedure counts, revenue, readmission flag) once
here, rather than at query time.

**Star schema layer** (`sql/star_schema.sql`) A denormalized,
analytics-optimized structure built specifically to answer this
project's four business questions fast. Derived entirely from the
OLTP layer — it holds no information that doesn't originate there,
and can be fully rebuilt from OLTP at any time via `make reset &&
make oltp && make volume && make star && make etl`.

**Verification layer** (`tests/`) — two tiers, kept deliberately
separate:
- `tests/parity_checks.sql` — a single-query, one-result-grid runner
  covering 6 sanity checks (revenue totals, encounter counts,
  readmission counts, per-row diagnosis counts). Fast to run, good
  for a quick confidence check.
- `tests/parity/q1_parity.sql` through `q4_parity.sql` — a more
  rigorous, three-assertion pattern per business question (symmetric
  difference, row counts, non-vacuity), adapted from a senior
  engineer's reference implementation. This suite is what actually
  caught a real bug: the original Question 3 double-counted
  readmissions by counting return-visit events instead of discharges
  (see `docs/adr/` and the git history for the full story). Run via
  `make parity`.

**Adminer / MySQL clients** — the database is reachable at
`127.0.0.1:3307` from any standard MySQL client (Workbench, VS Code
extensions, the `mysql` CLI), or via Adminer's web interface at
`localhost:8080`. Neither is required over the other; both connect
to the same underlying data.

## Why one database, not two

Both layers live in the SAME MySQL database (`healthcare_analytics`),
not two separate database instances. At this project's scale, running
two separate database servers would add operational complexity (two
connections, two sets of credentials, cross-database queries for the
ETL step) without real benefit — the ETL script reads OLTP tables and
writes star schema tables in one connection, no network hop between
them. In a real production system at much larger scale, these would
likely be genuinely separate systems (OLTP on a transactional
database, the star schema in a dedicated warehouse), specifically to
stop heavy analytical queries from competing with live operational
traffic for the same resources — but that separation wasn't necessary
to demonstrate the actual concepts this lab tests.

## What "unified" means in this project

The Makefile unifies the WORKFLOW: one tool (`make <target>`) runs
every stage of the pipeline, in the correct dependency order, without
requiring anyone to remember the underlying `docker exec`/`mysql`
commands by hand. Docker unifies the DATA ENVIRONMENT: any developer
connecting to this project reaches the exact same database, because
it's defined by `docker-compose.yml` rather than depending on local
machine state. Neither unifies the development TOOLING itself (a code
editor, a database client, git are still three separate tools) — that
isn't how database projects are normally built, and no single tool
reasonably covers all three roles.

## Data flow, step by step

1. `make up` starts the Docker containers (MySQL + Adminer) and waits
   for MySQL to actually be ready to accept connections.
2. `make oltp` creates the OLTP schema and loads the original 4-row
   sample data.
3. `make volume` generates ~51,000 realistic encounters across 8
   specialties, 63 providers, and 5,000 patients — reproducibly.
4. `make star` creates the (empty) star schema tables.
5. `make etl` reads the OLTP layer and populates the star schema.
6. `make test` and `make parity` verify the two layers agree exactly
   — 6 sanity checks and 12 rigorous parity assertions respectively.
7. `make queries` and `make star-queries` run the four business
   questions against each layer, timing each and saving results plus
   `EXPLAIN ANALYZE` plans to `output/`.
8. Analysts connect via Adminer or any MySQL client to explore either
   layer directly.

This full sequence rebuilds the project from a completely empty state
in a few minutes — used twice during development to validate that
volume-generation changes were genuinely reproducible and correct,
not artifacts of a database that had accumulated state over time.