# ADR 0001: Fact Table Grain

## Status
Accepted

## Context
The star schema's fact table (fact_encounters) needs a defined grain
-- what one row represents -- before any dimension or metric decisions
can be made. Three options were considered based on the lab's given
choices: one row per encounter, one row per diagnosis within an
encounter, or one row per procedure within an encounter. This decision
had to be tested against all four required business questions (Q1:
monthly encounters by specialty, Q2: top diagnosis-procedure pairs,
Q3: 30-day readmission rate, Q4: revenue by specialty and month)
rather than chosen in the abstract.

## Decision
The fact table grain is one row per encounter.

## Consequences

Positive:
- Q1, Q3, and Q4 (3 of 4 required questions) map directly onto this
  grain with no further transformation needed -- a plain COUNT(*) or
  SUM() per encounter answers each correctly.
- Avoids a serious correctness bug: at a diagnosis- or procedure-level
  grain, billing.allowed_amount (which is 1:1 with encounter_id) would
  be duplicated across every diagnosis/procedure row belonging to that
  encounter, silently inflating revenue totals in Q4.
- Keeps the fact table's row count bounded to the number of real
  encounters, rather than growing with the (variable, unbounded)
  number of diagnoses or procedures per visit.

Negative:
- Q2 (diagnosis-procedure pairs) cannot be answered directly from the
  fact table at this grain, since one encounter can have multiple
  diagnoses and multiple procedures -- a genuine many-to-many
  relationship this grain does not capture on its own.
- Requires a separate mechanism (bridge tables, see the related ADR
  on that decision) to serve Q2, adding schema complexity beyond a
  single fact table.

## Alternatives Considered

Option B -- one row per diagnosis within an encounter: rejected.
Would require COUNT(DISTINCT encounter_id) to answer even simple
encounter-count questions (Q1), defeating the purpose of
pre-aggregating for speed, and would duplicate billing.allowed_amount
across diagnosis rows, causing revenue double-counting in Q4.

Option C -- one row per procedure within an encounter: rejected for
the same structural reasons as Option B, mirrored for procedures
instead of diagnoses.