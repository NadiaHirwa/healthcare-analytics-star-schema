-- ============================================================
-- Healthcare Analytics Lab — Test Runner
-- Section 1: run ALL checks in one query, one result set.
-- Section 2: the same checks, run individually, with full
-- narrative on what each one found (including two real bugs
-- caught during testing). Use Section 1 for a quick pass/fail
-- pass; use Section 2 when you need the story behind a result.
-- ============================================================

USE healthcare_analytics;

-- ============================================================
-- SECTION 1: Unified runner — all 6 checks, one result set
-- ============================================================

SELECT 'Check 1: Real readmissions exist' AS check_name,
       '> 0' AS expected,
       CAST((SELECT COUNT(*) FROM encounters e1
             WHERE e1.encounter_type = 'Inpatient'
               AND EXISTS (SELECT 1 FROM encounters e2
                           WHERE e2.patient_id = e1.patient_id
                             AND e2.encounter_id <> e1.encounter_id
                             AND e2.encounter_date > e1.discharge_date
                             AND e2.encounter_date <= DATE_ADD(e1.discharge_date, INTERVAL 30 DAY)))
            AS CHAR) AS actual,
       IF((SELECT COUNT(*) FROM encounters e1
           WHERE e1.encounter_type = 'Inpatient'
             AND EXISTS (SELECT 1 FROM encounters e2
                         WHERE e2.patient_id = e1.patient_id
                           AND e2.encounter_id <> e1.encounter_id
                           AND e2.encounter_date > e1.discharge_date
                           AND e2.encounter_date <= DATE_ADD(e1.discharge_date, INTERVAL 30 DAY))) > 0,
          'PASS', 'FAIL') AS status

UNION ALL

SELECT 'Check 2: No discharge before encounter',
       '0',
       CAST((SELECT COUNT(*) FROM encounters
             WHERE discharge_date IS NOT NULL AND discharge_date < encounter_date) AS CHAR),
       IF((SELECT COUNT(*) FROM encounters
           WHERE discharge_date IS NOT NULL AND discharge_date < encounter_date) = 0,
          'PASS', 'FAIL')

UNION ALL

SELECT 'Check 3: Revenue matches OLTP exactly',
       CAST((SELECT SUM(allowed_amount) FROM billing) AS CHAR),
       CAST((SELECT SUM(total_allowed) FROM fact_encounters) AS CHAR),
       IF((SELECT SUM(allowed_amount) FROM billing) = (SELECT SUM(total_allowed) FROM fact_encounters),
          'PASS', 'FAIL')

UNION ALL

SELECT 'Check 4: Encounter counts match exactly',
       CAST((SELECT COUNT(*) FROM encounters) AS CHAR),
       CAST((SELECT COUNT(*) FROM fact_encounters) AS CHAR),
       IF((SELECT COUNT(*) FROM encounters) = (SELECT COUNT(*) FROM fact_encounters),
          'PASS', 'FAIL')

UNION ALL

SELECT 'Check 5: readmission_flag matches live self-join',
       CAST((SELECT COUNT(DISTINCT e1.encounter_id) FROM encounters e1
             WHERE e1.encounter_type = 'Inpatient'
               AND EXISTS (SELECT 1 FROM encounters e2
                           WHERE e2.patient_id = e1.patient_id
                             AND e2.encounter_id <> e1.encounter_id
                             AND e2.encounter_date > e1.discharge_date
                             AND e2.encounter_date <= DATE_ADD(e1.discharge_date, INTERVAL 30 DAY))) AS CHAR),
       CAST((SELECT SUM(readmission_flag) FROM fact_encounters) AS CHAR),
       IF((SELECT COUNT(DISTINCT e1.encounter_id) FROM encounters e1
           WHERE e1.encounter_type = 'Inpatient'
             AND EXISTS (SELECT 1 FROM encounters e2
                         WHERE e2.patient_id = e1.patient_id
                           AND e2.encounter_id <> e1.encounter_id
                           AND e2.encounter_date > e1.discharge_date
                           AND e2.encounter_date <= DATE_ADD(e1.discharge_date, INTERVAL 30 DAY)))
          = (SELECT SUM(readmission_flag) FROM fact_encounters),
          'PASS', 'FAIL')

UNION ALL

SELECT 'Check 6: Per-row diagnosis_count matches OLTP',
       '0 mismatches',
       CONCAT((SELECT COUNT(*) FROM fact_encounters fe
               JOIN (SELECT encounter_id, COUNT(*) AS actual_count
                     FROM encounter_diagnoses GROUP BY encounter_id) actual
                 ON actual.encounter_id = fe.encounter_id
               WHERE fe.diagnosis_count <> actual.actual_count), ' mismatches'),
       IF((SELECT COUNT(*) FROM fact_encounters fe
           JOIN (SELECT encounter_id, COUNT(*) AS actual_count
                 FROM encounter_diagnoses GROUP BY encounter_id) actual
             ON actual.encounter_id = fe.encounter_id
           WHERE fe.diagnosis_count <> actual.actual_count) = 0,
          'PASS', 'FAIL');


-- ============================================================
-- SECTION 2: Individual checks with full narrative
-- (same 6 checks, run one at a time, with the story behind
-- what each one found during development)
-- ============================================================

-- ------------------------------------------------------------
-- Check 1: Real readmissions exist after volume generation.
-- Senior's flagged issue (Trap #2): with only the original 4
-- sample rows, this same query correctly returned 0 readmissions
-- everywhere, making it impossible to tell a working Question 3
-- query from a broken one. After generating realistic volume
-- (Stage 4's guaranteed-readmission batch), this must return a
-- nonzero, plausible rate to confirm the fix actually worked.
--
-- Result (confirmed): 15,602 total inpatient discharges,
-- 4,370 readmissions within 30 days (~28%). Nonzero -- check passes.
-- Note: 28% is higher than typical real-world hospital readmission
-- rates (usually 10-20%) -- expected, since this is a designed
-- feature of the synthetic data (15% guaranteed-readmission batch
-- plus natural overlap from random date generation), not a real
-- epidemiological finding. Documented honestly, not presented as
-- a real clinical statistic.
--
-- NOTE: this result (4,370) was captured BEFORE the Stage 4 RAND()
-- bug fix (see generate_volume.sql Stage 4 comments, and Check 5
-- below). Check 5 shows 4,060 readmissions, measured AFTER that
-- fix -- the two numbers differ because the underlying dataset
-- changed (buggy rows were deleted and regenerated), not because
-- of any inconsistency in the checks themselves.
-- ------------------------------------------------------------
SELECT
    e1.encounter_type,
    COUNT(DISTINCT e1.encounter_id) AS total_inpatient_discharges,
    COUNT(DISTINCT e2.encounter_id) AS readmissions_within_30_days
FROM encounters e1
LEFT JOIN encounters e2
    ON e2.patient_id = e1.patient_id
    AND e2.encounter_id <> e1.encounter_id
    AND e2.encounter_date > e1.discharge_date
    AND e2.encounter_date <= DATE_ADD(e1.discharge_date, INTERVAL 30 DAY)
WHERE e1.encounter_type = 'Inpatient'
GROUP BY e1.encounter_type;


-- ------------------------------------------------------------
-- Check 2: discharge_date must never precede encounter_date.
-- This check LED to a real, caught bug: Stage 4 of volume
-- generation originally computed encounter_date and
-- discharge_date via two independent RAND() calls, which MySQL's
-- optimizer could silently re-evaluate separately, breaking the
-- intended ordering. 1,083 violating rows were found and fixed
-- (see generate_volume.sql Stage 4 comments for the full story).
-- A CHECK constraint (chk_discharge_after_encounter) now enforces
-- this permanently at the database level going forward.
-- ------------------------------------------------------------
SELECT COUNT(*) AS still_broken
FROM encounters
WHERE discharge_date IS NOT NULL AND discharge_date < encounter_date;
-- Expect 0.


-- ------------------------------------------------------------
-- Check 3: Star schema total revenue matches OLTP exactly.
-- Result (confirmed): 144,387,699.85 = 144,387,699.85. PASS.
-- ------------------------------------------------------------
SELECT
    (SELECT SUM(allowed_amount) FROM billing) AS oltp_total,
    (SELECT SUM(total_allowed) FROM fact_encounters) AS star_total,
    (SELECT SUM(allowed_amount) FROM billing) =
    (SELECT SUM(total_allowed) FROM fact_encounters) AS totals_match;

-- ------------------------------------------------------------
-- Check 4: Encounter counts match exactly (no dropped/duplicated
-- rows during ETL load).
-- Result (confirmed): 52,289 = 52,289. PASS.
-- ------------------------------------------------------------
SELECT
    (SELECT COUNT(*) FROM encounters) AS oltp_count,
    (SELECT COUNT(*) FROM fact_encounters) AS star_count,
    (SELECT COUNT(*) FROM encounters) =
    (SELECT COUNT(*) FROM fact_encounters) AS counts_match;

-- ------------------------------------------------------------
-- Check 5: Pre-computed readmission_flag matches live self-join
-- logic exactly.
-- Result (confirmed): 4,060 = 4,060. PASS.
-- ------------------------------------------------------------
SELECT
    (SELECT COUNT(DISTINCT e1.encounter_id)
     FROM encounters e1
     WHERE e1.encounter_type = 'Inpatient'
       AND EXISTS (
           SELECT 1 FROM encounters e2
           WHERE e2.patient_id = e1.patient_id
             AND e2.encounter_id <> e1.encounter_id
             AND e2.encounter_date > e1.discharge_date
             AND e2.encounter_date <= DATE_ADD(e1.discharge_date, INTERVAL 30 DAY)
       )) AS oltp_readmit_count,
    (SELECT SUM(readmission_flag) FROM fact_encounters) AS star_readmit_count;

-- ------------------------------------------------------------
-- Check 6: Per-row diagnosis_count matches actual OLTP count for
-- every single encounter (not just in aggregate).
-- Result (confirmed): 0 mismatches. PASS.
-- ------------------------------------------------------------
SELECT COUNT(*) AS mismatched_diagnosis_counts
FROM fact_encounters fe
JOIN (
    SELECT encounter_id, COUNT(*) AS actual_count
    FROM encounter_diagnoses
    GROUP BY encounter_id
) actual ON actual.encounter_id = fe.encounter_id
WHERE fe.diagnosis_count <> actual.actual_count;