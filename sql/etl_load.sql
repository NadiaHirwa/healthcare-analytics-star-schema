-- fact_encounters: grain = one row per encounter.
-- Looks up surrogate keys from every dimension via natural key
-- joins, and computes the four pre-aggregated metrics (Decision 3)
-- using the exact same logic as Part 2's original queries --
-- but run ONCE here, not on every future analyst query.

INSERT INTO fact_encounters (
    encounter_id, date_key, patient_key, provider_key,
    specialty_key, department_key, encounter_type_key,
    diagnosis_count, procedure_count, total_allowed, readmission_flag
)
SELECT
    e.encounter_id,
    dd.date_key,
    dp.patient_key,
    dpr.provider_key,
    ds.specialty_key,
    ddept.department_key,
    det.encounter_type_key,

    -- diagnosis_count: pre-aggregated, avoids re-joining
    -- encounter_diagnoses at query time (fixes Q2's row-explosion cost)
    (SELECT COUNT(*) FROM encounter_diagnoses ed
     WHERE ed.encounter_id = e.encounter_id) AS diagnosis_count,

    -- procedure_count: same reasoning, mirrored
    (SELECT COUNT(*) FROM encounter_procedures ep
     WHERE ep.encounter_id = e.encounter_id) AS procedure_count,

    -- total_allowed: pre-aggregated, fixes Q4's join-to-billing cost
    COALESCE(
        (SELECT SUM(b.allowed_amount) FROM billing b
         WHERE b.encounter_id = e.encounter_id), 0
    ) AS total_allowed,

-- readmission_flag: matches Part 2 Q3's definition exactly --
    -- ONLY an Inpatient discharge can trigger a readmission flag.
    -- (Corrected: an earlier version of this logic omitted the
    -- encounter_type check, incorrectly flagging Outpatient/ER
    -- encounters as readmissions if the patient had ANY later visit.)
    (e.encounter_type = 'Inpatient' AND EXISTS (
        SELECT 1 FROM encounters e2
        WHERE e2.patient_id = e.patient_id
          AND e2.encounter_id <> e.encounter_id
          AND e2.encounter_date > e.discharge_date
          AND e2.encounter_date <= DATE_ADD(e.discharge_date, INTERVAL 30 DAY)
    )) AS readmission_flag

FROM encounters e
JOIN dim_date dd ON dd.full_date = DATE(e.encounter_date)
JOIN dim_patient dp ON dp.patient_id = e.patient_id
JOIN dim_provider dpr ON dpr.provider_id = e.provider_id
JOIN dim_specialty ds ON ds.specialty_name = dpr.specialty_name
JOIN dim_department ddept ON ddept.department_id = e.department_id
JOIN dim_encounter_type det ON det.type_name = e.encounter_type;

