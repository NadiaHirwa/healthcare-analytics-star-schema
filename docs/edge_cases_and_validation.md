# Edge Cases and Validation

This document consolidates every edge case deliberately tested against this
system, what's enforced, and where the enforcement lives. Queries for each
check are in `tests/parity_checks.sql`. Narrative detail on bugs found during
testing is in `sql/generate_volume.sql` and `sql/etl_load.sql` comments.

| Edge case | Enforced by | Result when tested |
|---|---|---|
| `discharge_date` earlier than `encounter_date` | `CHECK (discharge_date IS NULL OR discharge_date >= encounter_date)` on `encounters` | Rejected. Also caught 1,083 REAL violations already present in generated data before the constraint existed — see "Bugs found" below |
| Encounter with no billing record | `LEFT JOIN` from `encounters`/`fact_encounters` to `billing`, `COALESCE(..., 0)` on `total_allowed` | Preserved, not dropped; `total_allowed` = 0, `claim_date_key` = NULL |
| Encounter with a diagnosis but no procedure record (or vice versa) | `INNER JOIN` in Part 2's original OLTP Question 2 query | Silently excluded from that specific report — documented known limitation, not fixed (see ADR 0003) |
| Billing row referencing a non-existent encounter | `FOREIGN KEY (encounter_id)` on `billing` | Rejected |
| Encounter referencing a non-existent patient, provider, or department | `FOREIGN KEY` on `encounters` | Rejected |
| Deleting a patient/provider/department still referenced by encounters | `FOREIGN KEY` (default `RESTRICT`/`NO ACTION`) | Rejected |
| Fact table row referencing a non-existent dimension key | `FOREIGN KEY` on `fact_encounters` (8 FKs: date x3, patient, provider, specialty, department, encounter_type) | Rejected |
| Bridge table row referencing a non-existent fact or diagnosis/procedure key | `FOREIGN KEY` on `bridge_encounter_diagnoses` / `bridge_encounter_procedures` | Rejected |
| Duplicate `patient_id` insert | `UNIQUE` on `patients.patient_id` (PK) and `dim_patient.patient_id` | Rejected |
| Duplicate `mrn` (medical record number) | `UNIQUE` on `patients.mrn` | Rejected |
| `readmission_flag` set for a non-Inpatient encounter | `e.encounter_type = 'Inpatient' AND EXISTS (...)` condition in `etl_load.sql` | Corrected bug — an earlier version omitted this condition, incorrectly flagging encounter 7001 (Outpatient); fixed, verified via parity Check 5 (4,060 = 4,060) |
| Star schema totals diverging from OLTP source | `tests/parity_checks.sql`, Checks 3-6 | All pass: revenue matches to the cent, encounter counts match exactly, readmission counts match, per-row diagnosis counts match with 0 mismatches |
| `TRUNCATE` on a table referenced by a foreign key | MySQL blocks `TRUNCATE` on any table with an active FK reference, even if the referencing table is empty | Rejected with Error 1701; resolved by using `DELETE ... WHERE <col> > 0` instead |

## Bugs found during testing (documented, not silently corrected)

**1. Backwards readmission flag.** The first version of the ETL's `readmission_flag`
logic checked "did this patient have any later encounter within 30 days,"
without restricting the *triggering* encounter to `Inpatient` type. This
incorrectly flagged encounter 7001 (Outpatient) as a readmission trigger.
Caught by manually comparing output against the expected result from Part 2's
Question 3 before proceeding. Fixed by adding the missing
`e.encounter_type = 'Inpatient' AND` condition.

**2. Invalid date ordering from a derived-table optimization.** Stage 4 of
`generate_volume.sql` originally computed `encounter_date` and
`discharge_date` using two independent `RAND()` calls inside a derived
subquery. MySQL's optimizer can merge a derived table into the outer query,
silently re-evaluating `RAND()` a second time for the same logical row —
meaning there was never a real guarantee `discharge_date` would land after
`encounter_date`. Caught by adding the `chk_discharge_after_encounter` CHECK
constraint and testing it against real data: 1,083 violating rows found.
Fixed by materializing the random offset into a real `TEMPORARY TABLE`
first, guaranteeing it's computed exactly once and physically stored,
immune to derived-table re-evaluation.

**3. Zero readmissions in early data.** With only the original 4 sample rows,
and again on the first pass of purely random volume generation, `Question 3`
correctly returned 0% readmissions everywhere — making it impossible to tell
a working query from a broken one. Resolved by explicitly generating a
guaranteed-readmission batch (15% of Inpatient stays get a follow-up visit
within 30 days), confirmed via `tests/parity_checks.sql` Check 1.

## Known, documented limitations

**Question 2's OLTP query silently excludes incomplete encounters.** Because
it joins `encounter_diagnoses` and `encounter_procedures` with `INNER JOIN`,
any encounter with a diagnosis but no procedure record (or vice versa) is
dropped from that specific report entirely. This was identified during Part 2
analysis and documented (ADR 0003) as a known, accepted limitation of that
query's current form, rather than corrected within this project's scope — a
`LEFT JOIN` rewrite would resolve it, at the cost of NULL-handling complexity
on whichever side is optional.

**No uniqueness constraint on `(encounter_id, diagnosis_sequence)`.** Nothing
in the schema currently prevents two `encounter_diagnoses` rows for the same
encounter from sharing the same `diagnosis_sequence` value. Not exercised as
a real problem in this project's data (generation logic always assigns
sequences 1 and 2 deterministically), but a genuine gap if this schema were
extended for production use with less controlled input.

**No handling for a `NULL` `date_of_birth`.** `age_at_encounter` is computed
as `TIMESTAMPDIFF(YEAR, p.date_of_birth, e.encounter_date)`; if a patient's
birthdate were ever `NULL`, this would silently produce a `NULL`
`age_at_encounter` rather than an error or a flagged default. Not triggered
in this project's data (every generated and sample patient has a birthdate),
but worth flagging as unvalidated input.