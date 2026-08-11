-- ============================================================
-- Q4 Parity Test — revenue by specialty and month.
-- Variable-first pattern (see q1_parity.sql comment for why).
--
-- CORRECTED: the original OLTP query used INNER JOIN billing,
-- which silently omitted any (month, specialty) combination where
-- every encounter happened to be unbilled -- confirmed to occur
-- for Pediatrics in January 2025 (star schema correctly showed
-- $0 revenue; OLTP produced no row at all). Fixed to start from
-- encounters and LEFT JOIN billing with COALESCE, matching the
-- star schema's behavior of surfacing zero-revenue groups.
-- ============================================================

USE healthcare_analytics;

DROP TEMPORARY TABLE IF EXISTS _q4_oltp;
DROP TEMPORARY TABLE IF EXISTS _q4_star;

CREATE TEMPORARY TABLE _q4_oltp AS
SELECT
    DATE_FORMAT(e.encounter_date, '%Y-%m') AS encounter_month,
    s.specialty_name,
    COALESCE(SUM(b.allowed_amount), 0) AS total_revenue
FROM encounters e
JOIN providers p ON e.provider_id = p.provider_id
JOIN specialties s ON p.specialty_id = s.specialty_id
LEFT JOIN billing b ON b.encounter_id = e.encounter_id
GROUP BY encounter_month, s.specialty_name;

CREATE TEMPORARY TABLE _q4_star AS
SELECT
    CONCAT(dd.year, '-', LPAD(dd.month, 2, '0')) AS encounter_month,
    ds.specialty_name,
    SUM(fe.total_allowed) AS total_revenue
FROM fact_encounters fe
JOIN dim_date dd ON fe.admit_date_key = dd.date_key
JOIN dim_specialty ds ON fe.specialty_key = ds.specialty_key
GROUP BY encounter_month, ds.specialty_name;

SET @q4_diff_a := (SELECT COUNT(*) FROM (SELECT * FROM _q4_oltp EXCEPT SELECT * FROM _q4_star) x);
SET @q4_diff_b := (SELECT COUNT(*) FROM (SELECT * FROM _q4_star EXCEPT SELECT * FROM _q4_oltp) x);
SET @q4_oltp_count := (SELECT COUNT(*) FROM _q4_oltp);
SET @q4_star_count := (SELECT COUNT(*) FROM _q4_star);

SELECT 'Q4 - symmetric difference (expect 0)' AS assertion,
       (@q4_diff_a + @q4_diff_b) AS actual,
       IF((@q4_diff_a + @q4_diff_b) = 0, 'PASS', 'FAIL') AS status;

SELECT 'Q4 - row counts match' AS assertion,
       CONCAT(@q4_oltp_count, ' vs ', @q4_star_count) AS actual,
       IF(@q4_oltp_count = @q4_star_count, 'PASS', 'FAIL') AS status;

SELECT 'Q4 - result is not empty' AS assertion,
       @q4_oltp_count AS actual,
       IF(@q4_oltp_count > 0, 'PASS', 'FAIL') AS status;

DROP TEMPORARY TABLE _q4_oltp;
DROP TEMPORARY TABLE _q4_star;