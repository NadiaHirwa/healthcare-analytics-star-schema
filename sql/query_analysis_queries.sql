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