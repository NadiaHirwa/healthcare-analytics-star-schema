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
2. Designs and builds a star schema optimized for the same 4 questions.
3. Documents the ETL logic needed to populate it.
4. Reflects on the trade-offs between the two designs.

## Project Structure

**`sql/`**
- `oltp_schema.sql` — The original normalized (3NF) schema + sample data
- `star_schema.sql` — Dimension, fact, and bridge table DDL

**`docs/`**
- `query_analysis.txt` — The 4 OLTP queries + performance analysis
- `design_decisions.txt` — Star schema design choices (grain, dimensions,
  pre-aggregation, bridge tables) and rationale
- `star_schema_queries.txt` — The 4 queries rewritten for the star
  schema, with before/after performance comparison
- `etl_design.txt` — ETL pseudocode/narrative for loading dimensions,
  facts, and bridge tables
- `reflection.md` — Analysis of trade-offs and performance gains
- `erd/oltp_erd.png` — ERD of the given normalized OLTP schema, drawn
  to trace JOIN chains before writing performance-analysis queries
- `erd/star_schema_erd.png` — ERD of the designed star schema,
  sketched conceptually (grain + dimensions) before writing DDL

## Setup

1. Run `sql/oltp_schema.sql` to create the normalized OLTP database.
2. Run `sql/star_schema.sql` to create the star schema alongside it.
3. See `docs/query_analysis.txt` and `docs/star_schema_queries.txt`
   for the query pairs and their measured performance.