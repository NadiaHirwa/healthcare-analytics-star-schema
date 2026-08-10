# Healthcare Analytics: OLTP to Star Schema

A normalized (3NF) hospital database is re-modelled as a Kimball star schema,
and the difference is measured rather than assumed — including the times it
didn't work as expected. Four business questions are run against both
schemas, timed with `EXPLAIN ANALYZE`, and verified to return identical
answers before any speedup is claimed.

| Query | OLTP | Star | Result |
|---|---|---|---|
| Q1 Monthly encounters by specialty | 68.8 ms | 75.2 ms | Star is **9% slower** |
| Q2 Diagnosis-procedure pairs (counts) | n/a — no fast path exists in OLTP | ~13 ms | new capability |
| Q2 Diagnosis-procedure pairs (full detail) | 494 ms | 383 ms | 1.29x faster |
| Q3 30-day readmission rate | 67.9 ms | 10.3 ms | **6.6x faster** |
| Q4 Revenue by specialty & month | 118 ms | 54.2 ms | 2.18x faster |

Measured on a reproducible, seeded dataset (~51,000 encounters, 8
specialties, 63 providers — see *Notes on the data* below). Q1 is the most
important row in this table, not the least: the star schema rewrite is
genuinely *slower* than OLTP here, even after fixing a real bug in it (a
Cartesian join between two dimensions) — a direct, measured counterexample
to "denormalizing always makes things faster." Full story in
`docs/star_schema_queries.txt` and `docs/reflection.md`.

## Correctness

A fast query returning the wrong number is worse than a slow correct one.
This project uses two layers of verification:

- `tests/parity_checks.sql` — 6 quick sanity checks (revenue, counts,
  readmissions, per-row diagnosis counts), run via `make test`.
- `tests/parity/q1_parity.sql`–`q4_parity.sql` — a more rigorous
  three-assertion pattern per query (symmetric difference, row counts,
  non-vacuity), run via `make parity`. This suite caught a real bug: the
  original Question 3 was double-counting readmissions by counting return
  *visits* instead of *discharges* — found and fixed, documented in
  `docs/adr/`.

## Schema

| OLTP (3NF) | Star schema |
|---|---|
| ![OLTP ERD](docs/oltp_erd.png) | ![Star schema ERD](docs/star_schema_erd.png) |

See `docs/architecture.md` for how the two layers, the ETL process, and the
Makefile fit together inside the Docker container.

## Running it

MySQL 8.0 + Adminer, via Docker Compose, orchestrated by a Makefile.

```bash
cp .env.example .env
make up
```

Then run the full pipeline, in dependency order:

```bash
make oltp             # normalized schema + 4-row sample data
make volume            # ~51,000 realistic encounters (reproducible)
make queries            # 4 OLTP questions, timed, saved to output/q1-4.txt
make star                # star schema DDL
make etl                  # populate star schema from OLTP
make star-queries          # 4 star schema questions, timed, saved to output/sq1-4.txt
make test                    # 6 sanity checks
make parity                    # 12 rigorous parity assertions
```

Or run everything above in one command with `make help` to see all targets,
including `make reset` (wipe and start clean) and `make mysql-shell` /
`make shell` for interactive access.

### Without Make

```bash
docker compose up -d
docker exec -i healthcare_analytics_db mysql -u root -p healthcare_analytics < sql/oltp_schema.sql
# repeat for generate_volume.sql, query_analysis_queries.sql, star_schema.sql,
# etl_load.sql, tests/parity_checks.sql, and tests/parity/*.sql, in that order
```

> **Windows PowerShell:** `<` redirection needs `Get-Content sql\oltp_schema.sql |
> docker exec -i healthcare_analytics_db mysql -u root -p healthcare_analytics`
> instead, once per file.

## Deliverables

| File | What it is |
|---|---|
| [`docs/query_analysis.txt`](docs/query_analysis.txt) | The 4 OLTP queries, measured timings, and bottleneck analysis |
| [`docs/design_decisions.txt`](docs/design_decisions.txt) | Grain, dimensions, pre-aggregated measures, bridge tables — each decision, its rationale, and corrections made after testing |
| [`sql/star_schema.sql`](sql/star_schema.sql) | Complete DDL for the star schema |
| [`docs/star_schema_queries.txt`](docs/star_schema_queries.txt) | The 4 rewrites, with before/after performance and honest explanations of *why*, including one that lost |
| [`docs/etl_design.txt`](docs/etl_design.txt) | Load order, missing-data handling, refresh strategy |
| [`docs/reflection.md`](docs/reflection.md) | Trade-offs and final analysis — start here if you only read one file |
| [`docs/architecture.md`](docs/architecture.md) | How the OLTP layer, ETL, star schema, and Makefile fit together |
| [`docs/adr/`](docs/adr/) | Standalone records for the six most significant decisions, including three design corrections made mid-project |
| [`tests/parity/`](tests/parity/) | Rigorous 3-assertion-per-query correctness tests, including the one that caught a real bug |

## Layout

```
sql/       both schemas, the ETL, and the four business questions as runnable SQL
docs/      analysis, design decisions, reflection, architecture, ERDs, ADRs
tests/     parity_checks.sql (quick) and parity/ (rigorous, per-query)
scripts/   run_queries.sh, run_star_queries.sh — time each query, save EXPLAIN ANALYZE plans
output/    generated timings and plans (gitignored, regenerated on each run)
Makefile   orchestrates the full pipeline (see docs/adr/0006)
```

## Notes on the data

Volume generation is fully reproducible (`SELECT RAND(42)` seeds the
session) and was rebuilt once during development after comparing against a
senior engineer's reference implementation and finding real gaps: too few
specialties/providers to meaningfully test `GROUP BY` (3 of each,
expanded to 8/63), no zero-procedure encounters at volume (added, now
~25% of generated encounters), and no claim status variety (added:
Paid/Pending/Denied instead of always Paid).

Two real bugs were found and fixed during this process, documented rather
than silently corrected: an initial `readmission_flag`/Question 3
calculation that double-counted return visits instead of discharges, and
a data-generation bug where `RAND()` used inside a JOIN condition let
MySQL re-evaluate it per candidate row pair rather than per output row,
producing duplicate keys. Both are detailed in `sql/generate_volume.sql`
comments and `docs/adr/`.

MySQL 8.0 is used, kept intentionally rather than migrating to PostgreSQL,
per direct guidance received during the project. See `docs/adr/0004` and
`docs/adr/0006` for the reasoning on what was and wasn't automated.