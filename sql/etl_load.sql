-- ============================================================
-- Healthcare Analytics Lab — ETL Load (Part 3.4)
-- Populates the star schema from OLTP source data.
-- Run order: dimensions first, then fact table, then bridges.
-- ============================================================

USE healthcare_analytics;

-- ============================================================
-- DIMENSION LOADS
-- ============================================================

INSERT INTO dim_date (date_key, full_date, year, month, month_name, quarter, day_of_week)
SELECT DISTINCT
    CAST(DATE_FORMAT(d, '%Y%m%d') AS UNSIGNED) AS date_key,
    d AS full_date,
    YEAR(d) AS year,
    MONTH(d) AS month,
    MONTHNAME(d) AS month_name,
    QUARTER(d) AS quarter,
    DAYNAME(d) AS day_of_week
FROM (
    SELECT DATE(encounter_date) AS d FROM encounters
    UNION
    SELECT DATE(discharge_date) AS d FROM encounters WHERE discharge_date IS NOT NULL
    UNION
    SELECT claim_date AS d FROM billing WHERE claim_date IS NOT NULL
) AS all_dates;

INSERT INTO dim_patient (patient_id, mrn, date_of_birth, gender)
SELECT patient_id, mrn, date_of_birth, gender
FROM patients;

INSERT INTO dim_specialty (specialty_id, specialty_name, specialty_code)
SELECT specialty_id, specialty_name, specialty_code FROM specialties;

INSERT INTO dim_department (department_id, department_name, floor, capacity)
SELECT department_id, department_name, floor, capacity FROM departments;

INSERT INTO dim_provider (provider_id, provider_name, credential, specialty_name, department_name)
SELECT
    p.provider_id,
    CONCAT(p.first_name, ' ', p.last_name) AS provider_name,
    p.credential,
    s.specialty_name,
    d.department_name
FROM providers p
JOIN specialties s ON p.specialty_id = s.specialty_id
JOIN departments d ON p.department_id = d.department_id;

INSERT INTO dim_encounter_type (type_name)
SELECT DISTINCT encounter_type FROM encounters;

INSERT INTO dim_diagnosis (diagnosis_id, icd10_code, icd10_description)
SELECT diagnosis_id, icd10_code, icd10_description FROM diagnoses;

INSERT INTO dim_procedure (procedure_id, cpt_code, cpt_description)
SELECT procedure_id, cpt_code, cpt_description FROM procedures;

-- ============================================================
-- FACT TABLE LOAD (REVISED — now includes encounter_type)
-- ============================================================

INSERT INTO fact_encounters (
    encounter_id, admit_date_key, discharge_date_key, claim_date_key,
    patient_key, provider_key, specialty_key, department_key,
    encounter_type_key, encounter_type, age_at_encounter,
    diagnosis_count, procedure_count, total_allowed, readmission_flag
)
SELECT
    e.encounter_id,
    dd_admit.date_key,
    dd_discharge.date_key,
    dd_claim.date_key,
    dp.patient_key,
    dpr.provider_key,
    ds.specialty_key,
    ddept.department_key,
    det.encounter_type_key,
    e.encounter_type,   -- degenerate dimension: copied directly onto the fact row

    TIMESTAMPDIFF(YEAR, p.date_of_birth, e.encounter_date) AS age_at_encounter,

    (SELECT COUNT(*) FROM encounter_diagnoses ed
     WHERE ed.encounter_id = e.encounter_id) AS diagnosis_count,

    (SELECT COUNT(*) FROM encounter_procedures ep
     WHERE ep.encounter_id = e.encounter_id) AS procedure_count,

    COALESCE(
        (SELECT SUM(b.allowed_amount) FROM billing b
         WHERE b.encounter_id = e.encounter_id), 0
    ) AS total_allowed,

    (e.encounter_type = 'Inpatient' AND EXISTS (
        SELECT 1 FROM encounters e2
        WHERE e2.patient_id = e.patient_id
          AND e2.encounter_id <> e.encounter_id
          AND e2.encounter_date > e.discharge_date
          AND e2.encounter_date <= DATE_ADD(e.discharge_date, INTERVAL 30 DAY)
    )) AS readmission_flag

FROM encounters e
JOIN patients p ON p.patient_id = e.patient_id
JOIN dim_date dd_admit ON dd_admit.full_date = DATE(e.encounter_date)
LEFT JOIN dim_date dd_discharge ON dd_discharge.full_date = DATE(e.discharge_date)
LEFT JOIN dim_date dd_claim ON dd_claim.full_date = (
    SELECT b.claim_date FROM billing b WHERE b.encounter_id = e.encounter_id LIMIT 1
)
JOIN dim_patient dp ON dp.patient_id = e.patient_id
JOIN dim_provider dpr ON dpr.provider_id = e.provider_id
JOIN dim_specialty ds ON ds.specialty_name = dpr.specialty_name
JOIN dim_department ddept ON ddept.department_id = e.department_id
JOIN dim_encounter_type det ON det.type_name = e.encounter_type;

-- ============================================================
-- BRIDGE TABLE LOADS
-- ============================================================

INSERT INTO bridge_encounter_diagnoses (encounter_key, diagnosis_key, diagnosis_sequence)
SELECT
    fe.encounter_key,
    dd.diagnosis_key,
    ed.diagnosis_sequence
FROM encounter_diagnoses ed
JOIN fact_encounters fe ON fe.encounter_id = ed.encounter_id
JOIN dim_diagnosis dd ON dd.diagnosis_id = ed.diagnosis_id;

INSERT INTO bridge_encounter_procedures (encounter_key, procedure_key, procedure_date)
SELECT
    fe.encounter_key,
    dp.procedure_key,
    ep.procedure_date
FROM encounter_procedures ep
JOIN fact_encounters fe ON fe.encounter_id = ep.encounter_id
JOIN dim_procedure dp ON dp.procedure_id = ep.procedure_id;