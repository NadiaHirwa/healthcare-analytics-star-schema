-- ============================================================
-- Q1 Parity Test — three assertions, each closing a hole the
-- others leave open (pattern adapted from a senior engineer's
-- reference implementation, translated from Postgres to MySQL).
--
-- Note: unlike a pg_read_file-based version that reads the actual
-- shipped .sql files off disk, this inlines both queries directly.
-- MySQL has no clean file-reading function usable inside a query,
-- so this trades that guarantee for something achievable here --
-- worth knowing this file can drift from sql/query_analysis_queries.sql
-- and sql/star_schema_queries.txt if either changes without this
-- being updated too.
-- ============================================================

USE healthcare_analytics;

DROP TEMPORARY TABLE IF EXISTS _q1_oltp;
DROP TEMPORARY TABLE IF EXISTS _q1_star;

CREATE TEMPORARY TABLE _q1_oltp AS
SELECT
    DATE_FORMAT(e.encounter_date, '%Y-%m') AS encounter_month,
    s.specialty_name,
    e.encounter_type,
    COUNT(*) AS total_encounters,
    COUNT(DISTINCT e.patient_id) AS unique_patients
FROM encounters e
JOIN providers p ON e.provider_id = p.provider_id
JOIN specialties s ON p.specialty_id = s.specialty_id
GROUP BY encounter_month, s.specialty_name, e.encounter_type;

CREATE TEMPORARY TABLE _q1_star AS
SELECT
    CONCAT(dd.year, '-', LPAD(dd.month, 2, '0')) AS encounter_month,
    ds.specialty_name,
    fe.encounter_type,
    COUNT(*) AS total_encounters,
    COUNT(DISTINCT fe.patient_key) AS unique_patients
FROM fact_encounters fe
JOIN dim_date dd ON fe.admit_date_key = dd.date_key
JOIN dim_specialty ds ON fe.specialty_key = ds.specialty_key
GROUP BY encounter_month, ds.specialty_name, fe.encounter_type;

-- Assertion 1: symmetric difference -- catches ANY row present on
-- one side but not the other, in either direction. A one-directional
-- EXCEPT alone would pass vacuously if the OLTP side were empty.
SELECT 'Q1 - symmetric difference (expect 0)' AS assertion,
       COUNT(*) AS actual,
       IF(COUNT(*) = 0, 'PASS', 'FAIL') AS status
FROM (
    SELECT * FROM _q1_oltp
    EXCEPT
    SELECT * FROM _q1_star
    UNION ALL
    SELECT * FROM _q1_star
    EXCEPT
    SELECT * FROM _q1_oltp
) AS diff;

-- Assertion 2: row counts match -- EXCEPT uses SET semantics and
-- de-duplicates, so two results differing only by a duplicate row
-- would otherwise slip through Assertion 1 undetected.
SELECT 'Q1 - row counts match' AS assertion,
       CONCAT((SELECT COUNT(*) FROM _q1_oltp), ' vs ', (SELECT COUNT(*) FROM _q1_star)) AS actual,
       IF((SELECT COUNT(*) FROM _q1_oltp) = (SELECT COUNT(*) FROM _q1_star), 'PASS', 'FAIL') AS status;

-- Assertion 3: non-vacuity -- a broken FROM/JOIN returning 0 rows
-- on BOTH sides would otherwise pass every check above.
SELECT 'Q1 - result is not empty' AS assertion,
       (SELECT COUNT(*) FROM _q1_oltp) AS actual,
       IF((SELECT COUNT(*) FROM _q1_oltp) > 0, 'PASS', 'FAIL') AS status;

DROP TEMPORARY TABLE _q1_oltp;
DROP TEMPORARY TABLE _q1_star;