-- ============================================================
-- Star Schema Queries — Part 3.3, automated version
-- Same 4 business questions, rewritten against the star schema.
-- Marked with "-- Question N:" so run_star_queries.sh can split
-- and time each one automatically, same pattern as
-- query_analysis_queries.sql / run_queries.sh.
--
-- Q2 uses the "pairs" version (full diagnosis-procedure detail),
-- matching the OLTP original directly for a fair comparison — the
-- "counts" version (13.4ms in the old dataset) has no OLTP
-- equivalent, so it isn't included here for timing purposes.
-- ============================================================

USE healthcare_analytics;

-- Question 1:
EXPLAIN ANALYZE
SELECT STRAIGHT_JOIN
    dd.year,
    dd.month,
    ds.specialty_name,
    fe.encounter_type,
    COUNT(*) AS total_encounters,
    COUNT(DISTINCT fe.patient_key) AS unique_patients
FROM fact_encounters fe
JOIN dim_date dd ON fe.admit_date_key = dd.date_key
JOIN dim_specialty ds ON fe.specialty_key = ds.specialty_key
GROUP BY dd.year, dd.month, ds.specialty_name, fe.encounter_type
ORDER BY dd.year, dd.month, ds.specialty_name, fe.encounter_type;

-- Question 2:
EXPLAIN ANALYZE
SELECT STRAIGHT_JOIN
    dd.icd10_code,
    dp.cpt_code,
    COUNT(DISTINCT fe.encounter_key) AS encounter_count
FROM fact_encounters fe
JOIN bridge_encounter_diagnoses bed ON fe.encounter_key = bed.encounter_key
JOIN dim_diagnosis dd ON bed.diagnosis_key = dd.diagnosis_key
JOIN bridge_encounter_procedures bep ON fe.encounter_key = bep.encounter_key
JOIN dim_procedure dp ON bep.procedure_key = dp.procedure_key
GROUP BY dd.icd10_code, dp.cpt_code
ORDER BY encounter_count DESC;

-- Question 3:
EXPLAIN ANALYZE
SELECT
    ds.specialty_name,
    COUNT(*) AS total_inpatient_discharges,
    SUM(fe.readmission_flag) AS readmissions_within_30_days,
    ROUND(SUM(fe.readmission_flag) / COUNT(*) * 100, 2) AS readmission_rate_pct
FROM fact_encounters fe
JOIN dim_specialty ds ON fe.specialty_key = ds.specialty_key
WHERE fe.encounter_type = 'Inpatient'
GROUP BY ds.specialty_name
ORDER BY readmission_rate_pct DESC;

-- Question 4:
EXPLAIN ANALYZE
SELECT STRAIGHT_JOIN
    dd.year,
    dd.month,
    ds.specialty_name,
    SUM(fe.total_allowed) AS total_revenue
FROM fact_encounters fe
JOIN dim_date dd ON fe.admit_date_key = dd.date_key
JOIN dim_specialty ds ON fe.specialty_key = ds.specialty_key
GROUP BY dd.year, dd.month, ds.specialty_name
ORDER BY dd.year, dd.month, total_revenue DESC;