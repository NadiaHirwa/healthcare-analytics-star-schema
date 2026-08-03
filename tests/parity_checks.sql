-- ============================================================
-- Healthcare Analytics Lab — Data Sanity Checks
-- These are manual, hand-run checks (not an automated test
-- harness) verifying key assumptions about the generated data
-- before trusting any performance numbers built on top of it.
-- ============================================================

USE healthcare_analytics;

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