-- Question 1: Monthly Encounters by Specialty
-- Business need: for each month + specialty, total encounters and
-- unique patients, broken down by encounter type.
--
-- Join chain: encounters -> providers -> specialties
-- (encounters only stores provider_id, not specialty directly,
-- so providers is the necessary bridge to reach specialty_name)

EXPLAIN ANALYZE
SELECT
    DATE_FORMAT(e.encounter_date, '%Y-%m') AS encounter_month,  -- groups by calendar month
    s.specialty_name,
    e.encounter_type,
    COUNT(*) AS total_encounters,               -- one row per encounter
    COUNT(DISTINCT e.patient_id) AS unique_patients  -- dedupe repeat visits by same patient
FROM encounters e
JOIN providers p ON e.provider_id = p.provider_id
JOIN specialties s ON p.specialty_id = s.specialty_id
GROUP BY encounter_month, s.specialty_name, e.encounter_type
ORDER BY encounter_month, s.specialty_name, e.encounter_type;


-- Question 2: Top Diagnosis-Procedure Pairs
-- Business need: most common diagnosis+procedure combinations,
-- showing ICD code, CPT code, and how many encounters had that pair.
--
-- Join chain: encounters -> encounter_diagnoses -> diagnoses
--                        -> encounter_procedures -> procedures
-- (two SEPARATE junction tables joined off the same encounters table)

EXPLAIN ANALYZE
SELECT
    d.icd10_code,
    pr.cpt_code,
    COUNT(DISTINCT e.encounter_id) AS encounter_count
FROM encounters e
JOIN encounter_diagnoses ed ON e.encounter_id = ed.encounter_id
JOIN diagnoses d ON ed.diagnosis_id = d.diagnosis_id
JOIN encounter_procedures ep ON e.encounter_id = ep.encounter_id
JOIN procedures pr ON ep.procedure_id = pr.procedure_id
GROUP BY d.icd10_code, pr.cpt_code
ORDER BY encounter_count DESC;