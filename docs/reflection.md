# Reflection: OLTP to Star Schema — Healthcare Analytics

## Methodology note (read this first)

All figures below are measured, not estimated, using `EXPLAIN ANALYZE`
in MySQL 8.0 (Docker container), against a synthetically generated
dataset of ~5,000 patients, 8 specialties, 12 departments, 63
providers, and ~51,000 encounters. Generation is seeded
(`SELECT RAND(42)`), giving reliably correct pipeline behavior on
every rebuild, though not byte-identical row counts every time (see
Section 1 for why this distinction matters).

This project went through **three full data-generation cycles**
across its life, and was measured across **multiple independent
pipeline runs** on the final dataset. Rather than reporting a single
"best" run, this document reports what was consistent across runs
and flags explicitly what genuinely varied — because the variation
itself turned out to be one of the most important findings.

---

## 1. Why Is the Star Schema Faster? (Sometimes. Not Always. Sometimes Not Reliably Either Way.)

This is the central finding of the whole project — more important
than any single speedup number, and more nuanced than "star schema
wins" or even "star schema sometimes loses."

| Query | OLTP | Star | Result |
|---|---|---|---|
| Q1 | 84.1 ms | 98.1 ms | Star ~17% SLOWER (fluctuates run to run) |
| Q2 (counts) | n/a — impossible | ~13 ms | new capability |
| Q2 (pairs) | 668 ms | 584 ms | 1.14x faster |
| Q3 | 97.4 ms | 11.4 ms | **8.5x faster** |
| Q4 | 164 ms | 61.5 ms | **2.67x faster** |

**Q1 is not just "a loss" — it's an unstable result, and that
instability is itself the finding.** Across separate full pipeline
reruns, this exact query has measured as: 102ms vs 161ms OLTP (1.6x
faster, on an earlier, smaller dataset), 91.3ms vs 68.8ms (slower,
after the dataset was enriched), 90.9ms vs 92.4ms (essentially tied,
after a query-hint fix), and 98.1ms vs 84.1ms (slower again, same
fixed query, different run). The star schema's approach here (a full
scan of the fact table plus two primary-key lookups per row) and
OLTP's approach (two joins through a small dimension table) land in
genuinely comparable total cost at this specific data shape — close
enough that ordinary run-to-run variance in caching and scheduling
can tip the result either way. **The honest conclusion is not "star
schema loses here" — it's "star schema provides no reliable
advantage here, in either direction,"** which is a more useful and
more defensible finding than picking whichever single run looked
best.

**A recurring bug pattern emerged three separate times: Q1, Q2, and
Q4 all independently hit the same Cartesian-join pathology.**
Whenever a query joins `fact_encounters` to two or more small
dimension tables (`dim_date` + `dim_specialty` in Q1/Q4;
`dim_diagnosis` + the procedures-side result in Q2), MySQL's
optimizer sometimes chooses to build the full, unconditional
cross-product of those small tables *before* touching the fact
table — a decision that gets more expensive as those dimension
tables grow (3 specialties made this invisible; 8 specialties made
it a measurable regression; Q2's version at one point produced a
1.52-million-row cross-product). The fix, `STRAIGHT_JOIN`, was found
once (Q1), then deliberately reapplied proactively to Q4, then
independently rediscovered necessary a third time for Q2 when the
same symptom reappeared. This is now documented as a general rule
for this project's star schema: **any query joining the fact table
to two or more dimensions should be checked for this exact
pathology, not assumed safe.**

**Q2's fan trap is structurally unfixable by join tuning.** Even
after `STRAIGHT_JOIN` eliminated its Cartesian-join problem, Q2
still only improved 1.14x, because the underlying cost — joining two
independent one-to-many relationships off the same parent row,
producing 189,845 intermediate rows to answer a 300-row question —
is a property of the *data relationship*, not the *join order*.
Renaming junction tables to "bridge tables" and using surrogate
keys never touches this cost. Only the pre-aggregated "counts"
version (Version A) sidesteps it entirely, by never touching the
bridge tables at all.

**Q3's advantage is the most robust result in this project,** having
improved on every single rebuild rather than fluctuating: from an
initial 5.3x, up through this final measurement's 8.5x. This is
because Q3's gain comes from precomputation, not join removal — the
entire expensive self-join was computed once, at load time, and
compressed into a single stored value. As the dataset grew richer
and more realistic, the *live* cost of that self-join genuinely
increased, while the star schema's cost (reading one pre-computed
column) stayed essentially flat.

**Q4 improved from 2.18x to 2.67x specifically because the OLTP
comparison became more honest**, not because the star schema got
faster. Fixing a real bug in the OLTP query (see Section 2) made its
comparison point slower but *correct* — and the star schema's
already-solid win widened as a direct result.

---

## 2. Three Real Bugs, Caught by Testing, Not Assumed Away

**The readmission double-count (Q3).** The original query used
`COUNT(DISTINCT e2.encounter_id)` — counting distinct *return visit
events*, not distinct *discharges with a return visit*. A patient
readmitted twice within 30 days of one discharge was counted twice.
An earlier, simpler parity check (comparing only aggregate sums)
missed this entirely; a more rigorous three-assertion suite
(symmetric difference + row counts + non-vacuity) caught it
immediately, because the exact result sets didn't match even though
summary counts happened to look plausible. The star schema's
`readmission_flag` had the correct definition all along.

**The revenue omission bug (Q4).** The original query used
`INNER JOIN billing`, silently dropping any (month, specialty)
combination where every encounter happened to be unbilled —
confirmed to occur for Pediatrics in January 2025, where the star
schema correctly showed $0.00 revenue and OLTP produced no row at
all. Found during a full clean-slate pipeline rerun specifically
because the rigorous parity suite flagged a row-count mismatch (581
vs 582) that a less thorough check would likely have missed, since
the aggregate SUM of revenue was unaffected by one missing $0.00 row.

**The RAND() double-evaluation bug (data generation).** An earlier
version of volume generation computed a discharge date using
`RAND()` inside a JOIN condition. MySQL evaluates a JOIN-condition
expression once per *candidate row pair checked*, not once per
output row — meaning a single logical row could accidentally match
zero, one, or several rows on the other side of the join, purely by
chance. Caught by adding a `CHECK (discharge_date >= encounter_date)`
constraint and testing it against real data: 1,083 violating rows
found on the first attempt. Fixed by materializing every random
decision into a temporary table exactly once before joining on
equality against a precomputed row number — a pattern now used
throughout `generate_volume.sql`.

All three bugs are left fully documented in code comments and this
reflection rather than silently corrected, because the debugging
process is itself evidence of a working verification pipeline.

---

## 3. Two Open Business Questions, Surfaced by Realistic Data

**Should Pending/Denied claims count as "revenue"?** The rebuilt
dataset gives `billing.claim_status` real variety (Paid 80%, Pending
12%, Denied 8%) instead of always "Paid." Question 4's
`SUM(allowed_amount)` currently includes all claims regardless of
status. This was invisible in the earlier all-Paid dataset and only
became a real question once the data stopped hiding it. This
project raises the question but does not resolve it — a real
hospital finance team would need to decide.

**Should a zero-revenue group appear in a revenue report at all?**
The Q4 bug fix above forces this question into the open: is a
specialty-month with zero billed encounters meaningful information
worth surfacing (e.g., a possible billing backlog), or noise that
should be filtered out of a "revenue" report? This project chose to
surface it, on the reasoning that silently hiding a complete billing
gap is a worse failure mode than showing an unglamorous $0 row — but
this is a genuine design choice, not an obviously correct one.

---

## 4. Trade-offs: What Did We Gain? What Did We Lose?

**Lost:**
- Storage roughly doubles from denormalization.
- A load process (`make etl`) now exists and can fail, drift, or
  need re-verification — evidenced directly by this project needing
  three full rebuilds and multiple bug fixes to get right.
- Derived columns freeze business definitions. `readmission_flag`
  hard-codes 30 days and "Inpatient only." Changing that requires a
  full reload, not a query edit.
- Not every design decision survives contact with realistic data.
  `encounter_type`'s dimension, Q1's Cartesian join, and Q2's
  Cartesian join were all found and fixed AFTER initial construction,
  not designed correctly the first time — and Q1's result never
  stabilized into a clean win at all.

**Gained:**
- Real, order-of-magnitude, RELIABLY GROWING gains where
  precomputation applies (Q3: 8.5x and climbing across rebuilds).
- A genuinely new capability (Q2 counts) with no OLTP equivalent.
- Two real correctness bugs and one recurring optimizer pathology
  caught specifically because building and rigorously testing this
  schema forced a level of verification the OLTP system alone would
  not have required.

**Verdict, revised one more time in light of the final measurements:**
worth it decisively for the two precomputation-driven wins (Q3,
Q2-counts) and for Q4's join-removal win, all three of which are
robust and improve or hold steady across dataset changes. **Not
worth it, and not even reliably neutral, for Q1** — this is the
result that most directly disproves any blanket claim that
denormalizing for analytics automatically pays off.

---

## 5. What This Project Actually Demonstrates

Not "star schemas are faster" — that claim didn't survive contact
with a second, more realistic dataset, and didn't even survive
contact with normal run-to-run variance on the SAME dataset. What
survived, and what this project can defend with repeated evidence:

1. Precomputing an expensive operation at load time is a decisive,
   reliably-scaling win (Q3).
2. Removing a join is a real win specifically when the removed join
   was itself expensive (Q4's billing join) — but provides no
   guaranteed benefit when the remaining joins are cheap to begin
   with and a large dimension is introduced elsewhere (Q1).
3. A specific, avoidable optimizer pathology (unconditional
   dimension cross-joins) can appear repeatedly across unrelated
   queries sharing a join pattern, and is fixable with a query hint
   — but must be actively checked for, not assumed away by "the
   schema is denormalized, so it must be fine."
4. Structural problems like the fan trap are not fixed by
   denormalization or query hints — only by pre-aggregating the
   specific answer needed.
5. Rigorous, symmetric-difference-based parity testing finds real
   bugs — a definitional error in a self-join, a silently-dropped
   report row — that simpler aggregate-only checks miss, even on
   the same data.