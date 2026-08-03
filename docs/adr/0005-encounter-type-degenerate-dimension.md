# ADR 0005: encounter_type as a Degenerate Dimension

## Status
Accepted (supersedes initial design)

## Context
During initial star schema design (see ADR/design_decisions.txt,
Decision 2), encounter_type ('Outpatient', 'Inpatient', 'ER') was
given its own dimension table, dim_encounter_type, reasoned as
deserving separate treatment to allow future descriptive attributes.
This design was not challenged until Part 3.3, when Question 1's
star schema query was actually written and measured: it ran at
435ms, SLOWER than the equivalent OLTP query's 161ms. Investigation
showed the query joined three dimensions (dim_date, dim_specialty,
dim_encounter_type), producing an unnecessary Cartesian-style hash
join between the two smallest dimensions before the fact table was
even reached -- one more join than the OLTP version needed, since
OLTP already stored encounter_type as a plain column directly on
encounters.

## Decision
encounter_type is stored directly on fact_encounters as a plain
column (with its own index, idx_encounter_type), rather than being
looked up via dim_encounter_type. dim_encounter_type remains in the
schema but is no longer the default join path for queries that only
need the type label.

## Consequences

Positive:
- Question 1's star schema query improved from 435ms (slower than
  OLTP) to 102ms (1.6x faster than OLTP) once this change was applied
  -- a directly measured, confirmed improvement, not a theoretical one.
- Question 3's star schema query also benefits: its WHERE
  fe.encounter_type = 'Inpatient' filter runs directly against the
  fact table via idx_encounter_type, with no dimension join required
  for that condition either.
- Establishes a reusable design principle for this project (and
  documented as such): a categorical attribute with a small, fixed
  set of values and no other independent attributes worth storing is
  better modeled as a degenerate dimension directly on the fact table,
  not as a separate dimension table, regardless of whether it is
  conceptually "a category."

Negative:
- dim_encounter_type still exists in the schema but now serves no
  active purpose for the four required business questions -- a minor
  schema redundancy, kept specifically in case future descriptive
  attributes for encounter types are added later (e.g., an "is
  overnight stay" flag), at which point the dimension would become
  useful again.
- This was a genuine design reversal mid-project, requiring the fact
  table, its DDL, and its ETL load logic to all be revised after
  initial construction -- a cost that could have been avoided had the
  degenerate-dimension test (does this attribute have enough
  independent attributes to justify its own table?) been applied
  during the original Decision 2, rather than discovered empirically
  during performance testing.

## Alternatives Considered

Keep dim_encounter_type as the sole path and add a covering index to
reduce the join cost instead of removing the join: attempted first
(idx_specialty added to fact_encounters), reducing the query to 318ms
-- still slower than OLTP's 161ms. Rejected as insufficient; the
unnecessary three-dimension join itself was the root cause, not
merely a missing index, so no index-only fix fully resolved it.

Remove dim_encounter_type from the schema entirely, rather than
keeping it unused: rejected -- retaining the dimension costs nothing
functionally (it is simply not joined by default), and preserves the
option to add descriptive type-level attributes in the future without
a further schema migration.