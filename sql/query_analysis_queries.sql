USE healthcare_analytics;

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
-- showing ICD code, CPT code, and how many encounters had that pair.COUNT(DISTINCT CASE WHEN e2.encounter_id IS NOT NULL THEN e1.encounter_id END) AS readmissions_within_30_days,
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

-- Question 3: 30-Day Readmission Rate
-- Business need: which specialty has the highest 30-day readmission rate?
-- Definition: inpatient discharge, then patient returns (any encounter)
-- within 30 days of that discharge.
--
-- Self-join required: encounters joined to ITSELF, to compare each
-- inpatient discharge against that same patient's OTHER encounters.

EXPLAIN ANALYZE
SELECT
    s.specialty_name,
    COUNT(DISTINCT e1.encounter_id) AS total_inpatient_discharges,
    COUNT(DISTINCT CASE WHEN e2.encounter_id IS NOT NULL THEN e1.encounter_id END) AS readmissions_within_30_days,
    ROUND(COUNT(DISTINCT e2.encounter_id) / COUNT(DISTINCT e1.encounter_id) * 100, 2) AS readmission_rate_pct
FROM encounters e1
JOIN providers p ON e1.provider_id = p.provider_id
JOIN specialties s ON p.specialty_id = s.specialty_id
LEFT JOIN encounters e2
    ON e2.patient_id = e1.patient_id
    AND e2.encounter_id <> e1.encounter_id
    AND e2.encounter_date > e1.discharge_date
    AND e2.encounter_date <= DATE_ADD(e1.discharge_date, INTERVAL 30 DAY)
WHERE e1.encounter_type = 'Inpatient'
GROUP BY s.specialty_name
ORDER BY readmission_rate_pct DESC;


-- Question 4: Revenue by Specialty & Month
-- Business need: total allowed amounts by specialty and month.
-- Which specialties generate the most revenue?
--
-- Join chain: billing -> encounters -> providers -> specialties

EXPLAIN ANALYZE
SELECT
    DATE_FORMAT(e.encounter_date, '%Y-%m') AS encounter_month,
    s.specialty_name,
    COALESCE(SUM(b.allowed_amount), 0) AS total_revenue
FROM encounters e
JOIN providers p ON e.provider_id = p.provider_id
JOIN specialties s ON p.specialty_id = s.specialty_id
LEFT JOIN billing b ON b.encounter_id = e.encounter_id
GROUP BY encounter_month, s.specialty_name
ORDER BY encounter_month, total_revenue DESC;