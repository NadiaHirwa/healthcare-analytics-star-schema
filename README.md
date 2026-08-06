# Healthcare Analytics: OLTP to Star Schema

A normalized (3NF) hospital database is re-modelled as a Kimball star schema,
and the difference is measured rather than assumed. Four business questions are
run against both schemas, timed with `EXPLAIN ANALYZE`, and verified to return
identical answers before any speedup is claimed.

| Query | OLTP | Star | Speedup |
|---|---|---|---|
| Q1 Monthly encounters by specialty | 161 ms | 102 ms | 1.6x |
| Q2 Diagnosis-procedure pairs (counts) | n/a — no fast path exists in OLTP | 13.4 ms | new capability |
| Q2 Diagnosis-procedure pairs (full detail) | 381 ms | 218 ms | 1.75x |
| Q3 30-day readmission rate | 212 ms | 39.7 ms | 5.3x |
| Q4 Revenue by specialty & month | 166 ms | 74.8 ms | 2.2x |

Measured on ~52,000 synthetic encounters (see *Notes on the data* below). Two of
these numbers are the real finding, not the averages: Q2's two rows show that
denormalization alone does **not** fix a fan trap — only precomputing the
specific answer does. Q1's first attempt was actually *slower* than OLTP (435ms)
until an over-normalized dimension was corrected; see `docs/adr/0005`.

## Correctness

A fast query returning the wrong number is worse than a slow correct one, so
`tests/parity_checks.sql` checks the star schema against the OLTP source
directly: total revenue matches to the cent, encounter counts match exactly,
the pre-computed readmission flag matches a live self-join, and per-row
diagnosis counts match for every one of the ~52,000 encounters. All four pass.

## Schema

| OLTP (3NF) | Star schema |
|---|---|
| ![OLTP ERD](docs/oltp_erd.png) | ![Star schema ERD](docs/star_schema_erd.png) |

See `docs/architecture.md` for how the two layers and the ETL process between
them fit together inside the Docker container.

## Running it

MySQL 8.0, via Docker Compose — no separate build tool required.

```bash
cp .env.example .env
docker compose up -d
```

Connect (MySQL Workbench or any client) to `127.0.0.1:3307`, then run these
files in order:

```bash
sql/oltp_schema.sql        # normalized source schema + 4-row sample data
sql/generate_volume.sql    # adds ~52,000 realistic encounters on top
sql/query_analysis_queries.sql   # the four questions, "before"
sql/star_schema.sql        # dimensional model DDL
sql/etl_load.sql           # populates the star schema from OLTP
tests/parity_checks.sql    # verifies the two schemas agree exactly
```

`docs/star_schema_queries.txt` has the four questions rewritten for the star
schema, "after" — run individually with `EXPLAIN ANALYZE` in Workbench.

## Deliverables

| File | What it is |
|---|---|
| [`docs/query_analysis.txt`](docs/query_analysis.txt) | The 4 OLTP queries, measured timings, and bottleneck analysis |
| [`docs/design_decisions.txt`](docs/design_decisions.txt) | Grain, dimensions, pre-aggregated measures, bridge tables — each decision, its rationale, and any correction made after testing |
| [`sql/star_schema.sql`](sql/star_schema.sql) | Complete DDL for the star schema |
| [`docs/star_schema_queries.txt`](docs/star_schema_queries.txt) | The 4 rewrites, with before/after performance and honest explanations of *why* |
| [`docs/etl_design.txt`](docs/etl_design.txt) | Load order, missing-data handling, refresh strategy |
| [`docs/reflection.md`](docs/reflection.md) | Trade-offs and quantified analysis — start here if you only read one file |
| [`docs/architecture.md`](docs/architecture.md) | How the OLTP layer, ETL, and star schema fit together |
| [`docs/adr/`](docs/adr/) | Standalone records for the five most significant decisions, including two design corrections made mid-project |

## Layout

```
sql/       both schemas, the ETL, and the four business questions as runnable SQL
docs/      analysis, design decisions, reflection, architecture, ERDs, ADRs
tests/     parity checks proving the star schema matches the OLTP source
```

## Notes on the data

There is no external dataset. The lab supplies four sample encounters, which
every query answers in under a millisecond — no bottleneck to observe, and
zero readmissions, so Q3 would return 0% whether the query worked or not.
`sql/generate_volume.sql` therefore generates ~52,000 encounters across ~5,000
synthetic patients, with a ~28% readmission rate deliberately engineered in
(15% of Inpatient stays get a guaranteed follow-up visit), since random dates
alone produced zero readmissions on the first attempt — same failure mode as
the original 4-row sample.

Two real bugs were found and fixed during generation, not silently corrected:
an initial `readmission_flag` calculation missing an Inpatient-only filter,
and a data-generation bug where two independent `RAND()` calls inside a
merged derived subquery could produce a `discharge_date` earlier than
`encounter_date` — caught by a `CHECK` constraint added specifically to guard
against it. Both are detailed in `sql/generate_volume.sql` comments.

MySQL 8.0 is used, kept intentionally rather than migrating to PostgreSQL, per
direct guidance received during the project. The database is fully
containerized via Docker Compose for environment reproducibility (see
`docs/adr/0004` for the reasoning on what was and wasn't automated).