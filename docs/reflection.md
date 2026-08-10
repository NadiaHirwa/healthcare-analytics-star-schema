# Reflection: OLTP to Star Schema — Healthcare Analytics

## Methodology note (read this first)

All figures below are measured, not estimated, using `EXPLAIN ANALYZE`
in MySQL 8.0 (Docker container), against a synthetically generated
dataset of ~5,000 patients, 8 specialties, 12 departments, 63
providers, and ~51,000 encounters. Generation is fully reproducible
(`SELECT RAND(42)` seeds the session), so a fresh `make reset && make
oltp && make volume` produces an identical dataset every time — a
genuine gap in an earlier version of this project, closed after
comparing our approach against a senior engineer's reference
implementation and finding it unseeded.

This project went through **two full data-generation cycles**, not
one. The first (3 specialties, 3 providers, always-Paid billing, no
zero-procedure encounters at volume) produced results that looked
clean but under-tested several real code paths. The second — this
one — deliberately expanded reference data and reintroduced the edge
cases the first cycle had accidentally smoothed over. Both cycles'
numbers appear in `query_analysis.txt` and `star_schema_queries.txt`
where relevant, clearly labeled, because the differences between them
are themselves part of the finding, not noise to discard.

---

## 1. Why Is the Star Schema Faster? (It Isn't Always.)

This is the central, most important finding of the whole project —
more important than any single speedup number.

| Query | OLTP | Star | Result |
|---|---|---|---|
| Q1 | 68.8 ms | 75.2 ms | Star is **9% SLOWER** |
| Q2 (counts) | n/a — impossible | ~13 ms | new capability |
| Q2 (pairs) | 494 ms | 383 ms | 1.29x faster |
| Q3 | 67.9 ms | 10.3 ms | **6.6x faster** |
| Q4 | 118 ms | 54.2 ms | 2.18x faster |

**Q1 losing to OLTP, even after optimization, is the single most
valuable result in this table.** Its story, in full:

- Round 1 (first dataset, 3 specialties): 102ms vs 161ms OLTP — a
  clean 1.6x win, after fixing an earlier mistake (giving
  `encounter_type` its own dimension table when it should have stayed
  on the fact row — see ADR 0005).
- Round 2 (rebuilt dataset, 8 specialties): **regressed to 91.3ms vs
  68.8ms — star schema now slower.** Cause: joining `dim_date`
  (2,213 rows) and `dim_specialty` (8 rows) built an unconditional
  17,704-row Cartesian product before the fact table was even
  touched. This cost scales with specialty count — 3 specialties
  made it cheap; 8 made it expensive enough to flip the result.
- Round 3 (fix): `STRAIGHT_JOIN` forced MySQL to start from
  `fact_encounters` and look up matching dimension rows one at a
  time via primary key, eliminating the Cartesian product. Result:
  75.2ms — the pathological behavior is gone, but the query is
  **still ~9% slower than OLTP**, honestly reported rather than
  massaged into a win.

The reason it's still slower is structural, not a missed
optimization: OLTP's Q1 touches a tiny `specialties` table (8 rows)
via 2 cheap joins. The star schema's Q1 does a full scan of 50,962
fact rows with 2 primary-key lookups **per row** — comparable total
work, at this specific data shape. **A star schema with a large date
dimension and a fact table with no other advantage can genuinely lose
to a well-indexed OLTP query.** This is not how the pattern is
usually presented, and it's a more honest — and more useful —
conclusion than "star schema wins."

**Q2's fan trap got *worse*, not better, as the data got more
realistic** — 78,370 intermediate rows (first dataset) grew to
190,905 (second dataset), because the richer diagnosis catalog gave
encounters more diagnoses on average. The bridge tables never fixed
this; they only made the surrogate-key joins slightly cheaper (1.75x
→ 1.29x, a shrinking margin). Only the pre-aggregated "counts"
version sidesteps the fan trap entirely, because it never touches the
bridge tables.

**Q3's advantage grew** from 5.3x to 6.6x on the same rebuild that
hurt Q1 — because Q3's win comes from precomputation, not join count.
The OLTP self-join got cheaper on the new dataset (a more realistic
~12% Inpatient rate meant fewer discharges to check), but the star
schema's cost — reading one pre-computed boolean column — barely
changes regardless. Precomputation-based gains and join-removal gains
respond completely differently to the same change in data shape.

---

## 2. Two Real Bugs, Caught by Testing, Not Assumed Away

**The readmission double-count.** The original Question 3 query used
`COUNT(DISTINCT e2.encounter_id)` — counting distinct *return visit
events*, not distinct *discharges with a return visit*. A patient
readmitted twice within 30 days of one discharge was counted twice.
This went undetected by an earlier, simpler set of parity checks,
and was only caught when a more rigorous three-assertion test suite
(symmetric difference + row counts + non-vacuity, adapted from a
senior engineer's reference pattern) was built and applied to Q3
specifically. The star schema's `readmission_flag` had the *correct*
definition all along; the OLTP query was fixed to match it. See
`tests/parity/q3_parity.sql` and `docs/adr/`.

**The RAND() double-evaluation bug.** An earlier version of volume
generation computed a discharge date using `RAND()` inside a JOIN
condition. MySQL evaluates a JOIN-condition expression once per
*candidate row pair checked*, not once per output row — so a single
`encounter_id` could match zero, one, or several providers depending
on chance, producing duplicate primary keys. Caught by adding a
`CHECK (discharge_date >= encounter_date)` constraint and testing it
against real data (1,083 violations on the first attempt). Fixed by
materializing every random decision into a temporary table exactly
once, then joining on equality against a precomputed row number —
the pattern now used everywhere in `generate_volume.sql`.

Both bugs are left fully documented in code comments rather than
silently corrected, because the debugging process is itself evidence
of a working verification pipeline, not something to hide.

---

## 3. A New Question, Surfaced by Realistic Data

The rebuilt dataset gives `billing.claim_status` real variety —
Paid (80%), Pending (12%), Denied (8%) — instead of always "Paid."
Question 4's `SUM(allowed_amount)` currently includes **all** claims
regardless of status, meaning "total revenue" technically counts
Pending and Denied claims alongside Paid ones. This was invisible in
the earlier all-Paid dataset and only became a real question once
the data stopped hiding it. Whether Pending/Denied claims should
count toward "revenue" is a genuine business decision this project
doesn't resolve — flagged here rather than silently decided either
way, since real hospital finance teams would need to weigh in on
that definition.

---

## 4. Trade-offs: What Did We Gain? What Did We Lose?

**Lost:**
- Storage roughly doubles from denormalization.
- A load process (`make etl`) now exists and can fail, drift, or run
  stale — evidenced directly by this project needing two full
  rebuilds to get the underlying data right.
- Derived columns freeze business definitions. `readmission_flag`
  hard-codes 30 days and "Inpatient only." Changing that requires a
  full reload, not a query edit.
- Not every design decision survives contact with realistic data —
  `encounter_type`'s dimension (Round 1→2, ADR 0005) and Q1's
  Cartesian join (this rebuild) both had to be found and fixed after
  the fact, not designed correctly the first time.

**Gained:**
- Real, order-of-magnitude gains where precomputation applies (Q3:
  6.6x), and the gain *grows* as data becomes more realistic, not
  shrinks.
- A genuinely new capability (Q2 counts) with no OLTP equivalent at
  all.
- Two real correctness bugs caught specifically because building and
  testing this schema forced a more rigorous verification process
  than the OLTP system alone would have required.

**Verdict, honestly revised from an earlier, more confident draft:**
worth it for the two precomputation-driven wins (Q3, Q2-counts), which
are decisive and scale well. Worth it more marginally for Q4 (join
removal, real but modest at this data shape). **Not clearly worth it
for Q1** as measured here — a reminder that "denormalize for speed"
is a hypothesis to test per query, not a rule to apply uniformly.

---

## 5. What This Project Actually Demonstrates

Not "star schemas are faster" — that claim didn't survive contact
with a second, more realistic dataset. What survived, and what this
project can actually defend with evidence:

1. Precomputing an expensive operation (a self-join, a count) at
   load time is a decisive, scaling win.
2. Removing a join is a real but data-shape-dependent win — it can
   flip to a loss if the remaining joins hit a large dimension with
   no matching benefit.
3. Structural problems (the fan trap) are not fixed by
   denormalization alone, and can get *worse* as reference data
   becomes richer.
4. Rigorous testing — reproducible data generation, three-assertion
   parity checks, deliberately re-running the full pipeline on
   changed data — finds real bugs that a single, unchanging dataset
   and a simpler test suite would never surface.