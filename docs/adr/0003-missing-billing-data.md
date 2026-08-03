# ADR 0003: Handling Missing Billing and Procedure Data

## Status
Accepted

## Context
The original lab sample data included two encounters (7003, 7004)
with no corresponding row in billing -- a real, given data condition,
not an artifact of this project's own generation. When realistic
volume was later generated (see generate_volume.sql, Stage 6), this
same pattern was deliberately preserved: roughly 10% of synthetic
encounters were left without a billing record, on the reasoning that
real hospital data plausibly has unbilled encounters (e.g., a claim
not yet submitted, a visit under review) and a robust ETL design
should handle this condition correctly rather than assume complete
data. Question 2 (diagnosis-procedure pairs) and Question 4 (revenue
by specialty) both directly surface this gap: an encounter with a
diagnosis but no procedure, or no billing row at all, changes which
join type is correct.

## Decision
All joins from encounters to billing (both in Part 2's original OLTP
analysis and in the ETL load populating fact_encounters.total_allowed
and claim_date_key) use LEFT JOIN, never INNER JOIN. Encounters
without a billing row are preserved in the fact table, with
total_allowed defaulting to 0 (via COALESCE) and claim_date_key left
NULL, rather than being silently dropped.

## Consequences

Positive:
- No encounter is silently excluded from the fact table merely
  because its billing has not yet been processed -- an encounter
  count query against fact_encounters matches the true encounter
  count in OLTP exactly (verified in parity_checks.sql, Check 4:
  52,289 = 52,289).
- Revenue totals (SUM(total_allowed)) are not artificially inflated
  or deflated by how missing billing rows are handled -- COALESCE to
  0 means an unbilled encounter contributes nothing to revenue, which
  is the factually correct contribution for a bill that does not yet
  exist, rather than NULL propagating into an aggregate and requiring
  special-case handling in every downstream query.

Negative:
- Any report grouping or filtering by claim_date will need to account
  for encounters with a NULL claim_date_key (i.e., decide whether to
  include or exclude unbilled encounters from that specific view) --
  this is an explicit modeling choice each such query must make, not
  something the schema resolves automatically.
- Question 2's original OLTP query (joining through both
  encounter_diagnoses and encounter_procedures with INNER JOIN)
  retains an unresolved version of this same issue: an encounter with
  a diagnosis but no procedure record is silently excluded from that
  specific report. This was identified during Part 2 analysis and
  documented as a known limitation of that query's current form,
  rather than corrected within this project's scope (a LEFT JOIN
  rewrite would resolve it, at the cost of NULL-handling complexity
  in the procedure-side columns).

## Alternatives Considered

Exclude unbilled/incomplete encounters from the fact table entirely
(i.e., use INNER JOIN throughout): rejected, since this would make
fact_encounters' row count diverge from the true OLTP encounter
count, breaking the parity guarantee that the star schema's numbers
must match its source (see parity_checks.sql) and understating true
encounter volume in Q1's monthly counts.

Fabricate a placeholder billing/claim record for unbilled encounters
(e.g., a $0 claim with a synthetic claim_date): rejected as actively
misleading -- a fabricated claim_date would misrepresent when (or
whether) billing actually occurred, and could distort claim-date-based
reporting in ways that are harder to detect than an honest NULL.