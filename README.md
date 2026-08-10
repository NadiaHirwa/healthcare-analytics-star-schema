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

The whole project runs in Docker: MySQL 8.0 plus [Adminer](https://www.adminer.org/)
(a lightweight web DB client), via Docker Compose. A `Makefile` wraps the
Docker/MySQL commands so the workflow below is the only thing you need to
remember — no local MySQL install or separate build tool required.

```bash
make help
```

```
Usage: make <target>

  help          Show this help
  env           Create .env from .env.example if it doesn't exist yet
  up            Start MySQL + Adminer containers
  oltp          Load the normalized OLTP schema + 4-row sample data
  volume        Generate ~52,000 synthetic encounters on top of the sample data
  queries       Run the 4 business questions against the OLTP schema ("before")
  star          Create the star schema tables
  etl           Populate the star schema from the OLTP layer
  test          Run parity checks: star schema vs OLTP source
  load-all      Run the full pipeline in order: schema, volume, queries, star schema, ETL, parity checks
  mysql-shell   Open an interactive MySQL client shell
  shell         Open a bash shell inside the MySQL container
  ps            Show container status
  logs          Tail container logs
  restart       Restart containers
  down          Stop containers, keep the data volume
  down-v        Stop containers and delete the data volume
  reset         Wipe the data volume and start fresh containers
```

### 1. Start the containers

```bash
make up
```

Creates `.env` from `.env.example` on first run (edit it to set your own
passwords), then starts:
- `healthcare_analytics_db` — MySQL 8.0, reachable at `127.0.0.1:3307` (any
  client, e.g. MySQL Workbench, can connect here too)
- `healthcare_analytics_adminer` — a web DB client, at http://localhost:8080

### 2. Load the schema and data

Run the whole pipeline, in the order it depends on:

```bash
make load-all
```

This runs `oltp` → `volume` → `queries` → `star` → `etl` → `test` in sequence
— see `make help` for what each step does. Each step is also its own target,
so you can run them individually, e.g. `make etl` to just re-run the ETL, or
`make test` to just re-check parity.

`make queries` (or `make load-all`) runs [`scripts/run_queries.sh`](scripts/run_queries.sh),
which executes each of the 4 business questions individually, times each one
in milliseconds, and writes its timing plus its `EXPLAIN ANALYZE` plan to its
own file — `output/q1.txt` through `output/q4.txt` — for the OLTP "before"
numbers:

```
$ cat output/q1.txt
Q1: 362 ms

-> Group aggregate: count(0), count(distinct encounters.patient_id)  (actual time=86.8..106 rows=656 loops=1)
    -> Sort: encounter_month, s.specialty_name, e.encounter_type  (actual time=86.7..89.9 rows=52322 loops=1)
    ...
```

The same timings are also printed to the terminal as the script runs.
`output/` is git-ignored since it's regenerated on every run.

### 3. Explore interactively

```bash
make mysql-shell
```

Opens an interactive MySQL client shell. Run ad-hoc queries, or load a file:

```sql
source /workspace/sql/star_schema.sql;
```

Exit the shell:

```sql
exit;
```

(`quit;` or `\q` also work.) `docs/star_schema_queries.txt` has the four
questions rewritten for the star schema, "after" — run individually with
`EXPLAIN ANALYZE` from this shell.

For a plain OS shell inside the container instead, use `make shell` — it
drops you into `bash`; leave it the same way, with `exit`.

### 4. Browse the database in Adminer

Go to http://localhost:8080 and log in with the credentials from `.env`:

| Field | Value |
|---|---|
| System | MySQL |
| Server | mysql |
| Username | `MYSQL_USER` (or `root`) |
| Password | `MYSQL_PASSWORD` (or `MYSQL_ROOT_PASSWORD`) |
| Database | `MYSQL_DATABASE` (`healthcare_analytics`) |

### 5. Stop everything

```bash
make down       # stop containers, keep the data volume
make down-v     # stop containers and delete the data volume
make reset      # down-v + up in one step, for a clean re-run of make load-all
```

### Without Make

Everything above is a thin wrapper around Docker Compose and the MySQL
client, in case `make` isn't available:

```bash
cp .env.example .env
docker compose up -d
docker exec -i healthcare_analytics_db mysql -u root -p healthcare_analytics < sql/oltp_schema.sql
# ...repeat for generate_volume.sql, query_analysis_queries.sql, star_schema.sql,
# etl_load.sql, and tests/parity_checks.sql, in that order
docker exec -it healthcare_analytics_db mysql -u root -p healthcare_analytics   # interactive shell, exit with exit;
docker compose down
```

> **Windows PowerShell** users running the raw Docker commands (not `make`,
> which already handles this): `<` redirection doesn't work the same way —
> use `Get-Content sql\oltp_schema.sql | docker exec -i healthcare_analytics_db mysql -u root -p healthcare_analytics`
> instead, once per file.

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