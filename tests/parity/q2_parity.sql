-- ============================================================
-- Q2 Parity Test — pairs version only (the "counts" version has
-- no OLTP equivalent to compare against -- see star_schema_queries.txt,
-- Q2 Version A -- so it isn't a candidate for parity testing).
-- Variable-first pattern (see q1_parity.sql comment for why).
-- ============================================================

USE healthcare_analytics;

DROP TEMPORARY TABLE IF EXISTS _q2_oltp;
DROP TEMPORARY TABLE IF EXISTS _q2_star;

CREATE TEMPORARY TABLE _q2_oltp AS
SELECT
    d.icd10_code,
    pr.cpt_code,
    COUNT(DISTINCT e.encounter_id) AS encounter_count
FROM encounters e
JOIN encounter_diagnoses ed ON e.encounter_id = ed.encounter_id
JOIN diagnoses d ON ed.diagnosis_id = d.diagnosis_id
JOIN encounter_procedures ep ON e.encounter_id = ep.encounter_id
JOIN procedures pr ON ep.procedure_id = pr.procedure_id
GROUP BY d.icd10_code, pr.cpt_code;

CREATE TEMPORARY TABLE _q2_star AS
SELECT
    dd.icd10_code,
    dp.cpt_code,
    COUNT(DISTINCT fe.encounter_key) AS encounter_count
FROM fact_encounters fe
JOIN bridge_encounter_diagnoses bed ON fe.encounter_key = bed.encounter_key
JOIN dim_diagnosis dd ON bed.diagnosis_key = dd.diagnosis_key
JOIN bridge_encounter_procedures bep ON fe.encounter_key = bep.encounter_key
JOIN dim_procedure dp ON bep.procedure_key = dp.procedure_key
GROUP BY dd.icd10_code, dp.cpt_code;

SET @q2_diff_a := (SELECT COUNT(*) FROM (SELECT * FROM _q2_oltp EXCEPT SELECT * FROM _q2_star) x);
SET @q2_diff_b := (SELECT COUNT(*) FROM (SELECT * FROM _q2_star EXCEPT SELECT * FROM _q2_oltp) x);
SET @q2_oltp_count := (SELECT COUNT(*) FROM _q2_oltp);
SET @q2_star_count := (SELECT COUNT(*) FROM _q2_star);

SELECT 'Q2 - symmetric difference (expect 0)' AS assertion,
       (@q2_diff_a + @q2_diff_b) AS actual,
       IF((@q2_diff_a + @q2_diff_b) = 0, 'PASS', 'FAIL') AS status;

SELECT 'Q2 - row counts match' AS assertion,
       CONCAT(@q2_oltp_count, ' vs ', @q2_star_count) AS actual,
       IF(@q2_oltp_count = @q2_star_count, 'PASS', 'FAIL') AS status;

SELECT 'Q2 - result is not empty' AS assertion,
       @q2_oltp_count AS actual,
       IF(@q2_oltp_count > 0, 'PASS', 'FAIL') AS status;

DROP TEMPORARY TABLE _q2_oltp;
DROP TEMPORARY TABLE _q2_star;