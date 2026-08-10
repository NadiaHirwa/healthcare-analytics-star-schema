-- ============================================================
-- Q3 Parity Test — 30-day readmission rate by specialty.
-- Variable-first pattern (see q1_parity.sql comment for why).
--
-- CORRECTED: the original readmissions_within_30_days used
-- COUNT(DISTINCT e2.encounter_id) -- counting distinct RETURN
-- VISIT EVENTS, not distinct DISCHARGES with a return visit. A
-- discharge readmitted twice within 30 days was counted twice,
-- inflating OLTP totals above the star schema's readmission_flag
-- count. Found via this exact parity test failing (6 symmetric
-- differences) despite matching row counts. Fixed to count
-- distinct e1 (discharges), matching readmission_flag's actual
-- definition. See docs/query_analysis.txt for the full correction
-- note applied to the original Question 3 query too.
-- ============================================================

USE healthcare_analytics;

DROP TEMPORARY TABLE IF EXISTS _q3_oltp;
DROP TEMPORARY TABLE IF EXISTS _q3_star;

CREATE TEMPORARY TABLE _q3_oltp AS
SELECT
    s.specialty_name,
    COUNT(DISTINCT e1.encounter_id) AS total_inpatient_discharges,
    COUNT(DISTINCT CASE WHEN e2.encounter_id IS NOT NULL THEN e1.encounter_id END) AS readmissions_within_30_days
FROM encounters e1
JOIN providers p ON e1.provider_id = p.provider_id
JOIN specialties s ON p.specialty_id = s.specialty_id
LEFT JOIN encounters e2
    ON e2.patient_id = e1.patient_id
    AND e2.encounter_id <> e1.encounter_id
    AND e2.encounter_date > e1.discharge_date
    AND e2.encounter_date <= DATE_ADD(e1.discharge_date, INTERVAL 30 DAY)
WHERE e1.encounter_type = 'Inpatient'
GROUP BY s.specialty_name;

CREATE TEMPORARY TABLE _q3_star AS
SELECT
    ds.specialty_name,
    COUNT(*) AS total_inpatient_discharges,
    SUM(fe.readmission_flag) AS readmissions_within_30_days
FROM fact_encounters fe
JOIN dim_specialty ds ON fe.specialty_key = ds.specialty_key
WHERE fe.encounter_type = 'Inpatient'
GROUP BY ds.specialty_name;

SET @q3_diff_a := (SELECT COUNT(*) FROM (SELECT * FROM _q3_oltp EXCEPT SELECT * FROM _q3_star) x);
SET @q3_diff_b := (SELECT COUNT(*) FROM (SELECT * FROM _q3_star EXCEPT SELECT * FROM _q3_oltp) x);
SET @q3_oltp_count := (SELECT COUNT(*) FROM _q3_oltp);
SET @q3_star_count := (SELECT COUNT(*) FROM _q3_star);

SELECT 'Q3 - symmetric difference (expect 0)' AS assertion,
       (@q3_diff_a + @q3_diff_b) AS actual,
       IF((@q3_diff_a + @q3_diff_b) = 0, 'PASS', 'FAIL') AS status;

SELECT 'Q3 - row counts match' AS assertion,
       CONCAT(@q3_oltp_count, ' vs ', @q3_star_count) AS actual,
       IF(@q3_oltp_count = @q3_star_count, 'PASS', 'FAIL') AS status;

SELECT 'Q3 - result is not empty' AS assertion,
       @q3_oltp_count AS actual,
       IF(@q3_oltp_count > 0, 'PASS', 'FAIL') AS status;

DROP TEMPORARY TABLE _q3_oltp;
DROP TEMPORARY TABLE _q3_star;