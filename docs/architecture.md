# Architecture

## Overview

This project has two parallel data layers connected by an ETL
process, all running inside a single containerized MySQL instance.

![Architecture diagram](healthcare_analytics_architecture.png)

## Components

**OLTP layer** (`sql/oltp_schema.sql`, `sql/generate_volume.sql`)
The normalized (3NF) source of truth, mirroring how the hospital's
real operational system would be structured. All business facts
originate here. Enforces referential integrity and a `CHECK`
constraint preventing invalid date ordering.

**ETL process** (`sql/etl_load.sql`)
A one-directional transformation: reads from the OLTP layer, writes
into the star schema layer. Never writes back to OLTP. Computes
pre-aggregated metrics (diagnosis/procedure counts, revenue,
readmission flag) once here, rather than at query time.

**Star schema layer** (`sql/star_schema.sql`)
A denormalized, analytics-optimized structure built specifically to
answer the project's four business questions fast. Derived entirely
from the OLTP layer -- it holds no information that doesn't
originate there, and can be fully rebuilt from OLTP at any time.

**Verification layer** (`tests/parity_checks.sql`)
Confirms the star schema's numbers exactly match the OLTP source
(revenue totals, encounter counts, readmission counts, per-row
diagnosis counts) -- proof the fast layer is also a correct layer,
not just a fast one.

## Why one database, not two

Both layers live in the SAME MySQL database (`healthcare_analytics`),
not two separate database instances. This was a deliberate choice:
at this project's scale, running two separate database servers would
add operational complexity (two connections, two sets of credentials,
cross-database queries for the ETL step) without any real benefit --
the ETL script can read OLTP tables and write star schema tables in
one connection, one transaction context, with no network hop between
them. In a real production system at much larger scale, these would
likely be genuinely separate systems (e.g., OLTP on a transactional
database, the star schema in a dedicated data warehouse), specifically
to stop heavy analytical queries from competing with live operational
traffic for the same resources -- but that separation was not
necessary to demonstrate the actual concepts this lab is testing.

## What "unified" means in this project

Docker unifies the DATA layer: any developer connecting to this
project's database, from any client (MySQL Workbench, a CLI, a
different machine entirely), reaches the exact same environment and
data, because it's defined by `docker-compose.yml` rather than
depending on whatever happens to be installed locally. This project
does not unify TOOLING (Workbench for SQL execution, a text editor
for files, git for version control) into one single application --
that is not how database projects are normally built, and no single
tool reasonably covers all three roles. What matters is that there is
one authoritative, reproducible data environment, reached consistently
regardless of which client connects to it -- that guarantee is what
Docker actually provides here.

## Data flow, step by step

1. `sql/oltp_schema.sql` creates the database and loads the original
   4-row sample data.
2. `sql/generate_volume.sql` adds ~52,000 realistic encounters on top
   of the sample data, needed because 4 rows cannot demonstrate a
   real performance problem.
3. `sql/star_schema.sql` creates the (empty) star schema tables.
4. `sql/etl_load.sql` reads the OLTP layer and populates the star
   schema layer.
5. `tests/parity_checks.sql` verifies the two layers agree exactly.
6. Analysts query either layer directly via MySQL Workbench; the four
   business questions are answered from both layers for comparison
   (see `docs/query_analysis.txt` and `docs/star_schema_queries.txt`).