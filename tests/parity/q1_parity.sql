-- ============================================================
-- Q1 Parity Test — three assertions, each closing a hole the
-- others leave open (pattern adapted from a senior engineer's
-- reference implementation, translated from Postgres to MySQL).
--
-- MySQL-specific note: MySQL does not allow a TEMPORARY TABLE to
-- be referenced more than once within a single statement (Error
-- 1137, "Can't reopen table"). Every count/comparison below is
-- therefore computed into a session variable FIRST, in its own
-- statement, then reused -- never referencing a temp table twice
-- in the same statement.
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

-- Every value pulled from a temp table gets its OWN statement,
-- referencing that temp table exactly once, stored into a variable.
SET @q1_diff_a := (SELECT COUNT(*) FROM (SELECT * FROM _q1_oltp EXCEPT SELECT * FROM _q1_star) x);
SET @q1_diff_b := (SELECT COUNT(*) FROM (SELECT * FROM _q1_star EXCEPT SELECT * FROM _q1_oltp) x);
SET @q1_oltp_count := (SELECT COUNT(*) FROM _q1_oltp);
SET @q1_star_count := (SELECT COUNT(*) FROM _q1_star);

-- Assertion 1: symmetric difference -- catches ANY row present on
-- one side but not the other, in either direction.
SELECT 'Q1 - symmetric difference (expect 0)' AS assertion,
       (@q1_diff_a + @q1_diff_b) AS actual,
       IF((@q1_diff_a + @q1_diff_b) = 0, 'PASS', 'FAIL') AS status;

-- Assertion 2: row counts match -- EXCEPT uses SET semantics and
-- de-duplicates, so two results differing only by a duplicate row
-- would otherwise slip through Assertion 1 undetected.
SELECT 'Q1 - row counts match' AS assertion,
       CONCAT(@q1_oltp_count, ' vs ', @q1_star_count) AS actual,
       IF(@q1_oltp_count = @q1_star_count, 'PASS', 'FAIL') AS status;

-- Assertion 3: non-vacuity -- a broken FROM/JOIN returning 0 rows
-- on BOTH sides would otherwise pass every check above.
SELECT 'Q1 - result is not empty' AS assertion,
       @q1_oltp_count AS actual,
       IF(@q1_oltp_count > 0, 'PASS', 'FAIL') AS status;

DROP TEMPORARY TABLE _q1_oltp;
DROP TEMPORARY TABLE _q1_star;