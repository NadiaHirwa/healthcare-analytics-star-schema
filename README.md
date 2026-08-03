# Healthcare Analytics: OLTP to Star Schema

A data engineering mini-project transforming a normalized (3NF)
healthcare transactional database into an optimized star schema —
built as a lab project for AmaliTech's Module DEM04.

## Overview

HealthTech Analytics' clinical team runs a normalized OLTP database
that is safe and consistent for daily operations, but slow for
analytical reporting. This project:

1. Analyzes 4 real business questions against the normalized schema,
   measuring and documenting the performance bottlenecks.
2. Generates realistic data volume (~52,000 encounters), since the
   original 4-row sample data cannot demonstrate a real performance
   problem or a real speedup.
3. Designs and builds a star schema optimized for the same 4 questions.
4. Documents the ETL logic needed to populate it, and verifies the
   star schema's numbers match the OLTP source exactly (parity checks).
5. Reflects on the trade-offs between the two designs, with measured
   before/after performance for every query.

## Assumptions and Notes

- **Database engine:** MySQL 8.0, run via Docker (see Setup below).
  Kept intentionally MySQL rather than migrating to PostgreSQL,
  per direct guidance received during the project.
- **Synthetic data:** the project's realistic-volume dataset (~5,000
  patients, ~52,000 encounters) is entirely synthetic, generated to
  demonstrate real query performance at scale. It is not real patient
  data. A ~28% readmission rate was deliberately engineered into the
  synthetic data (see `sql/generate_volume.sql`, Stage 4) specifically
  so Question 3 has real, testable readmissions to detect — random
  dates alone produced zero readmissions, same as the original 4-row
  sample.
- **A minor lab-spec ambiguity** was identified and documented: the
  lab states "8 normalized tables," while the given DDL defines 10
  (likely counting only core entities, excluding the two junction
  tables). See `docs/design_decisions.txt` for the full note.
- **Two real bugs were found and fixed during this project**,
  documented rather than silently corrected: an initial
  `readmission_flag` calculation that omitted an Inpatient-only
  filter, and a data-generation bug where two independent `RAND()`
  calls could produce a `discharge_date` earlier than `encounter_date`
  (caught by a `CHECK` constraint added specifically to guard against
  this). Both are detailed in `sql/generate_volume.sql` and
  `sql/etl_load.sql` comments.

## Project Structure

**`sql/`**
- `oltp_schema.sql` — The normalized (3NF) OLTP schema, sample data,
  and a `CHECK` constraint guarding against invalid date ordering
- `generate_volume.sql` — Generates realistic data volume (~5,000
  patients, ~52,000 encounters) on top of the original sample data
- `query_analysis_queries.sql` — The 4 OLTP business questions as
  runnable, commented SQL (paired with `docs/query_analysis.txt`)
- `star_schema.sql` — Dimension, fact, and bridge table DDL
- `etl_load.sql` — Populates the star schema from the OLTP source

**`docs/`**
- `query_analysis.txt` — The 4 OLTP queries + performance analysis,
  measured at both the original sample size and realistic volume
- `design_decisions.txt` — Star schema design choices (grain,
  dimensions, pre-aggregation, bridge tables) and rationale, including
  documented corrections made after initial testing
- `star_schema_queries.txt` — The 4 queries rewritten for the star
  schema, with before/after performance comparison
- `etl_design.txt` — ETL narrative describing dimension/fact/bridge
  load logic, missing-data handling, and refresh strategy
- `reflection.md` — Analysis of trade-offs and performance gains,
  with quantified before/after numbers for every query
- `oltp_erd.sql` / `oltp_erd.png` — ERD of the given normalized OLTP
  schema, drawn to trace JOIN chains before writing analysis queries
- `star_schema_erd.sql` / `star_schema_erd.png` — ERD of the final
  star schema design
- `adr/` — Architecture Decision Records for the five most significant
  design decisions made during this project (fact table grain, PII
  handling, missing-data handling, project scope boundaries, and the
  encounter_type design correction)

**`tests/`**
- `parity_checks.sql` — Manual, hand-run checks verifying the star
  schema's numbers match the OLTP source exactly (revenue, encounter
  counts, readmission counts, per-row diagnosis counts), plus data
  sanity checks that led to catching the two bugs noted above

**Root**
- `docker-compose.yml` / `.env.example` — Containerized MySQL setup

## Setup

1. Copy `.env.example` to `.env` and set a password.
2. Run `docker compose up -d` to start the containerized MySQL
   instance (host port 3307 by default, to avoid conflicting with any
   existing local MySQL installation).
3. Connect via MySQL Workbench (or any MySQL client) to
   `127.0.0.1:3307`.
4. Run `sql/oltp_schema.sql` to create the normalized OLTP database
   and its sample data.
5. Run `sql/generate_volume.sql` to generate realistic data volume on
   top of the sample data.
6. Run `sql/star_schema.sql` to create the star schema tables.
7. Run `sql/etl_load.sql` to populate the star schema from the OLTP
   source.
8. Run `tests/parity_checks.sql` to verify the star schema's numbers
   match the OLTP source.
9. See `docs/query_analysis.txt` and `docs/star_schema_queries.txt`
   for the query pairs and their measured performance, and
   `docs/reflection.md` for the full analysis.