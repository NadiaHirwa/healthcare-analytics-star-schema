# Reflection: OLTP to Star Schema — Healthcare Analytics

## Methodology note (read this first)

All figures below are measured, not estimated, using `EXPLAIN ANALYZE`
in MySQL 8.0 (Docker container), against a synthetically generated
dataset of ~5,000 patients and ~52,246 encounters, scaled up
deliberately from the lab's original 4-row sample, because at 4 rows
every query completed in under half a millisecond regardless of
design, making it impossible to observe any real bottleneck or any
real improvement. The 4-row analysis (Part 2, initial pass) correctly
predicted every bottleneck mechanism; the volume re-run confirmed
those predictions with real timings.

This is a single-machine, single-run measurement on synthetic data,
not a production benchmark. Absolute milliseconds are specific to
this machine and this data shape; the *relative* differences and the
*mechanisms* behind them are the actual finding.

---

## 1. Why Is the Star Schema Faster?

Not uniformly, and not automatically, this is the central, honest
finding of this project.

| Query | OLTP joins | OLTP time | Star joins | Star time | Speedup | Source of gain |
|---|---|---|---|---|---|---|
| Q1 | 2 | 161 ms | 2 (after fix) | 102 ms | 1.6x | Fewer joins + no DATE_FORMAT() |
| Q2 (counts) | n/a (impossible) | n/a | 0 | 13.4 ms | new capability | Precomputation |
| Q2 (pairs) | 4 | 381 ms | 4 (bridges) | 218 ms | 1.75x | Cheaper keys only, fan trap persists |
| Q3 | 3 (self-join) | 212 ms | 1 | 39.7 ms | 5.3x | Precomputation (readmission_flag) |
| Q4 | 3 | 166 ms | 2 | 74.8 ms | 2.2x | Fewer joins (billing eliminated) |

Two genuinely different mechanisms are doing the work here, and
conflating them would be the less sophisticated answer:

**Removed joins** (Q1, Q4): fewer tables to touch per query, because
attributes were denormalized onto the fact table or its dimensions.

**Precomputation** (Q2-counts, Q3): expensive *logic* not just
joins computed once at ETL load time and stored as a value, so the
query itself becomes a trivial read. Q3's self-join (a genuinely
expensive operation type, independent of join *count*) disappeared
entirely this way.

Q2's pair-level version is the exception that proves the rule: bridge
tables are still junction tables. Renaming them and using integer
surrogate keys bought a modest 1.75x from cheaper key comparisons, but
the structural fan trap, two independent one-to-many relationships
joined off the same parent, multiplying rows before aggregation can
reduce them, was **not** solved by denormalization. It can only be
solved by *also* precomputing that specific answer, which is exactly
what the fast "counts" version does for the sub-question it actually
answers.

**A real correction made along the way, worth stating plainly:** the
first version of Q1's star schema query was *slower* than the OLTP
original (435ms vs. 161ms), because `encounter_type` had been modeled
as its own dimension table when it should have stayed on the fact row
as a degenerate dimension (3 fixed values, no other attributes). Fixing
that turned a loss into a 1.6x win. This is itself evidence for the
central claim: star schema performance depends entirely on getting the
*specific* denormalization decisions right, not on the pattern in the
abstract.

---

## 2. Trade-offs: What Did We Gain? What Did We Lose?

**Lost:**
- Storage roughly doubles — every fact row duplicates provider,
  specialty, and department names that live once in OLTP.
- A nightly (or whatever-cadence) ETL job now exists, and can fail,
  drift, or run late. It's one more system to build, monitor, and test.
- Data is only as fresh as the last load — same-day changes in OLTP
  won't appear in the star schema until the next refresh.
- **Derived columns freeze business definitions.** `readmission_flag`
  hard-codes "30 days" and "Inpatient only." Changing that definition
  to 45 days requires a full reload, not a `WHERE` clause edit — a
  real, ongoing cost of precomputation that's easy to forget once the
  speed gain is in hand.
- We found and fixed two genuine design mistakes during this project
  (encounter_type over-normalized as its own dimension; age_group
  computed as a value that would silently drift on every reload rather
  than being computed per-encounter) — a reminder that a star schema
  isn't "safer by default"; it just moves where the risk lives.

**Gained:**
- Real, order-of-magnitude gains where precomputation applies (Q3:
  5.3x) — not marginal.
- Analysts write simpler queries: Q3's rewrite has one join and no
  self-join logic at all, versus a query almost nobody outside data
  engineering could safely write correctly from scratch.
- Correctness centralized: the readmission definition and the
  diagnosis/procedure counts are computed once, in the ETL, instead of
  by every analyst who might each write the self-join logic slightly
  differently (and get the "only Inpatient discharges count" condition
  wrong the way our own first draft did).
- The OLTP system is insulated from analytical query load — heavy
  reporting queries no longer compete with the live transactional
  system for the same resources.
- `dim_specialty` is a conformed dimension: "Cardiology" means the
  same thing wherever it's joined, rather than however each analyst's
  ad hoc query happens to spell or join it.

**Verdict:** worth it for this specific workload, a small number of
repeated, aggregate-heavy business questions run regularly against
data where a day's staleness is acceptable. It would **not** be worth
it for: genuinely ad hoc, unpredictable exploratory queries (the grain
and precomputed metrics would keep being wrong for the next question
nobody anticipated); hard real-time requirements (a nightly ETL
directly conflicts with "I need this number right now"); or a dataset
small enough that OLTP queries are already fast (this project's
original 4-row sample, ironically, is exactly such a case, no star
schema was needed to make 4 rows fast).

---

## 3. Bridge Tables: Worth It?

Yes, but with an honestly documented limitation. `bridge_encounter_
diagnoses` and `bridge_encounter_procedures` let the fact table stay
at a clean, one-row-per-encounter grain (Decision 1) while still
supporting full diagnosis/procedure detail when genuinely needed,
without that, we'd have faced an impossible choice between an
unbounded number of `diagnosis_N` columns or simply dropping Question
2 from what the schema could answer at all.

The trade-off, now measured rather than assumed: bridge tables do
**not** eliminate the fan trap (Q2-pairs only improved 1.75x, far
below every other query's gain). What they *do* provide is
flexibility — the raw pair-level detail remains queryable when someone
asks a genuinely new question we didn't anticipate.

**Production answer:** keep the bridges *and* add a precomputed
top-N-pairs summary table alongside them, refreshed on the same ETL
cadence — mirroring exactly what we already did for `diagnosis_count`
and `total_allowed`. Bridges give flexibility for the long tail of
possible questions; a summary table gives speed for the specific,
known, frequently-asked one (the literal Question 2). We didn't build
that summary table here, since it was beyond this lab's explicit
scope, but the pattern is identical to Decision 3's existing metrics
and would be the natural next step in production.

---

## 4. Performance Quantification

Two queries, in detail, isolating cause from effect:

```
Q3  (30-day readmission by specialty)
  OLTP  : 212 ms   self-join, ~181,000 row examinations
                    (15,602 discharges x ~11.6 candidates each),
                    aided only by an incidental FK-backed index on
                    patient_id that we never explicitly created.
  STAR  :  39.7 ms  no join at all; boolean flag pre-computed by ETL
  Gain  : 5.3x
  Cause : precomputation, not a better join. The work moved from
          query time to load time. Separated deliberately from Q1/Q4's
          gains, which come from removing joins rather than
          precomputing logic.

Q4  (revenue by specialty & month)
  OLTP  : 166 ms   3 joins (billing -> encounters -> providers ->
                    specialties); "Aggregate using temporary table"
                    from ORDER BY total_revenue not matching GROUP BY.
  STAR  :  74.8 ms  2 joins; billing join eliminated via pre-computed
                    total_allowed. Same temporary-table pattern
                    CONFIRMED to reappear here too -- proving it's
                    caused by the ORDER BY structure, independent of
                    schema design.
  Gain  : 2.2x
  Cause : precomputation (billing join removed) partially offset by
          an unrelated, unfixed ORDER BY inefficiency present in
          both versions.
```

Separating these three sources of gain, fewer joins, precomputation,
and (unrelated to schema choice) query-structure issues like the
`ORDER BY`/temp-table pattern, is more informative than a single
blended "denormalization made it faster" claim, since it's the
difference between knowing *what to fix next* and just knowing *that
something got better*.

**Honest caveats:** this is synthetic data with a deliberately
engineered 28% readmission rate (needed to make Question 3 testable
at all, random dates alone produced zero readmissions, as the
original 4-row sample also did); a single-node, non-production
container; and absolute milliseconds are specific to this machine.
The *ratios*, the *mechanisms*, and the two real design corrections we
made along the way (encounter_type, age_at_encounter, role-playing
dates) are the actual, transferable findings.