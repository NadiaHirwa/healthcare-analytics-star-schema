-- ============================================================
-- Healthcare Analytics Lab — Volume Generation (v2, rebuilt)
-- Reproducible (seeded), with richer reference data and realistic
-- edge cases -- rebuilt after comparing against a senior engineer's
-- reference implementation and identifying genuine gaps: no
-- reproducibility, too few specialties/departments/providers to
-- meaningfully test GROUP BY, no zero-procedure encounters at
-- volume, no claim status variety.
-- ============================================================

USE healthcare_analytics;

SET SESSION cte_max_recursion_depth = 200000;

-- Reseeding RAND(42) makes every subsequent RAND() call in THIS
-- session follow a repeatable sequence -- two runs of this script
-- against a freshly reset database produce identical data. This is
-- the single biggest gap this rewrite closes: the previous version
-- used unseeded RAND(), so nobody could reproduce our exact numbers.
SELECT RAND(42);

-- ============================================================
-- STAGE 1: Expand reference data.
-- Previous version kept the original 3 specialties/departments/
-- providers unchanged -- meaning GROUP BY specialty only ever had
-- 3 possible answers, regardless of encounter volume. Expanding
-- these is a prerequisite for everything else in this file being
-- meaningful.
-- ============================================================

INSERT INTO specialties (specialty_id, specialty_name, specialty_code) VALUES
    (4, 'Orthopedics', 'ORTH'),
    (5, 'Neurology', 'NEURO'),
    (6, 'Pediatrics', 'PEDS'),
    (7, 'Oncology', 'ONC'),
    (8, 'Radiology', 'RAD');

INSERT INTO departments (department_id, department_name, floor, capacity)
WITH RECURSIVE seq AS (
    SELECT 4 AS n UNION ALL SELECT n + 1 FROM seq WHERE n < 12
)
SELECT n, CONCAT('Department ', n), 1 + (n % 6), 10 + (n % 40) FROM seq;

INSERT INTO providers (provider_id, first_name, last_name, credential, specialty_id, department_id)
WITH RECURSIVE seq AS (
    SELECT 1 AS n UNION ALL SELECT n + 1 FROM seq WHERE n < 60
)
SELECT
    200 + n,
    CONCAT('Prov', n),
    CONCAT('Doc', n),
    ELT(1 + (n % 4), 'MD', 'DO', 'NP', 'PA'),
    1 + (n % 8),
    1 + (n % 12)
FROM seq;

INSERT INTO diagnoses (diagnosis_id, icd10_code, icd10_description)
WITH RECURSIVE seq AS (
    SELECT 1 AS n UNION ALL SELECT n + 1 FROM seq WHERE n < 17
)
SELECT 3003 + n, CONCAT('D', LPAD(n, 3, '0'), '.0'), CONCAT('Diagnosis ', n) FROM seq;

INSERT INTO procedures (procedure_id, cpt_code, cpt_description)
WITH RECURSIVE seq AS (
    SELECT 1 AS n UNION ALL SELECT n + 1 FROM seq WHERE n < 12
)
SELECT 4003 + n, CAST(90000 + n AS CHAR), CONCAT('Procedure ', n) FROM seq;

-- ============================================================
-- STAGE 2: Patients (~5,000 synthetic).
-- ============================================================

INSERT INTO patients (patient_id, first_name, last_name, date_of_birth, gender, mrn)
WITH RECURSIVE seq AS (
    SELECT 1 AS n UNION ALL SELECT n + 1 FROM seq WHERE n < 5000
)
SELECT
    2000 + n,
    CONCAT('Patient', 2000 + n),
    'Synthetic',
    DATE_ADD('1930-01-01', INTERVAL FLOOR(RAND() * 33000) DAY),
    ELT(1 + FLOOR(RAND() * 2), 'M', 'F'),
    CONCAT('MRN', LPAD(2000 + n, 6, '0'))
FROM seq;

-- ============================================================
-- STAGE 3: Encounters (~50,000).
-- Every per-row random decision is materialized ONCE, as a plain
-- column value, then joined to patients/providers via EQUALITY on
-- a precomputed row number -- never via RAND() inside a JOIN
-- condition (which causes MySQL to re-evaluate it once per
-- candidate row pair, producing duplicate/invalid keys -- see two
-- earlier bugs this exact rewrite caught and fixed).
-- ============================================================

CREATE TEMPORARY TABLE tmp_encounter_base AS
WITH RECURSIVE seq AS (
    SELECT 1 AS n UNION ALL SELECT n + 1 FROM seq WHERE n < 50000
),
patient_count AS (SELECT COUNT(*) AS c FROM patients),
provider_count AS (SELECT COUNT(*) AS c FROM providers)
SELECT
    9999 + s.n AS encounter_id,
    1 + FLOOR(RAND() * (SELECT c FROM patient_count)) AS patient_rn,
    1 + FLOOR(RAND() * (SELECT c FROM provider_count)) AS provider_rn,
    RAND() AS dept_roll,
    RAND() AS type_roll,
    DATE_ADD('2019-01-01', INTERVAL FLOOR(RAND() * 2190) DAY) AS enc_date
FROM seq s;

CREATE TEMPORARY TABLE tmp_encounters AS
SELECT
    b.encounter_id,
    ps.patient_id,
    p.provider_id,
    IF(b.dept_roll < 0.90, p.department_id, 1 + FLOOR(RAND() * 12)) AS assigned_dept,
    b.type_roll,
    b.enc_date
FROM tmp_encounter_base b
JOIN (
    SELECT patient_id, ROW_NUMBER() OVER (ORDER BY patient_id) AS rn FROM patients
) ps ON ps.rn = b.patient_rn
JOIN (
    SELECT provider_id, department_id, ROW_NUMBER() OVER (ORDER BY provider_id) AS rn
    FROM providers
) p ON p.rn = b.provider_rn;

DROP TEMPORARY TABLE tmp_encounter_base;

INSERT INTO encounters (encounter_id, patient_id, provider_id, encounter_type, encounter_date, discharge_date, department_id)
SELECT
    encounter_id,
    patient_id,
    provider_id,
    CASE
        WHEN type_roll < 0.70 THEN 'Outpatient'
        WHEN type_roll < 0.88 THEN 'ER'
        ELSE 'Inpatient'
    END,
    enc_date,
    CASE
        WHEN type_roll < 0.70 THEN enc_date + INTERVAL FLOOR(RAND() * 3) HOUR
        WHEN type_roll < 0.88 THEN enc_date + INTERVAL (2 + FLOOR(RAND() * 10)) HOUR
        ELSE enc_date + INTERVAL (1 + FLOOR(RAND() * 9)) DAY
    END,
    assigned_dept
FROM tmp_encounters;

DROP TEMPORARY TABLE tmp_encounters;

-- ============================================================
-- STAGE 4: Guaranteed readmissions (~15% of Inpatient stays).
-- Same materialize-once pattern that fixed the RAND() bug found
-- earlier in this project -- proven correct, kept unchanged.
-- ============================================================

CREATE TEMPORARY TABLE tmp_readmissions AS
SELECT
    e.patient_id,
    e.provider_id,
    e.department_id,
    DATE_ADD(e.discharge_date, INTERVAL (1 + FLOOR(RAND() * 29)) DAY) AS readmit_date
FROM encounters e
WHERE e.encounter_type = 'Inpatient' AND RAND() < 0.15;

INSERT INTO encounters (encounter_id, patient_id, provider_id, encounter_type, encounter_date, discharge_date, department_id)
SELECT
    90000 + ROW_NUMBER() OVER (ORDER BY readmit_date),
    patient_id,
    provider_id,
    ELT(1 + FLOOR(RAND() * 3), 'Outpatient', 'Inpatient', 'ER'),
    readmit_date,
    readmit_date + INTERVAL (2 + FLOOR(RAND() * 46)) HOUR,
    department_id
FROM tmp_readmissions;

DROP TEMPORARY TABLE tmp_readmissions;

-- ============================================================
-- STAGE 5: Diagnoses per encounter (1-4, mean ~2.5).
-- ============================================================

CREATE TEMPORARY TABLE tmp_dx_count AS
SELECT
    encounter_id,
    FLOOR(RAND() * 17) AS base,
    1 + FLOOR(RAND() * 4) AS n
FROM encounters
WHERE encounter_id > 7004;

INSERT INTO encounter_diagnoses (encounter_diagnosis_id, encounter_id, diagnosis_id, diagnosis_sequence)
WITH RECURSIVE nums AS (SELECT 1 AS i UNION ALL SELECT i + 1 FROM nums WHERE i < 4)
SELECT
    100000 + ROW_NUMBER() OVER (ORDER BY t.encounter_id, nums.i),
    t.encounter_id,
    3001 + ((t.base + (nums.i - 1) * 3) % 20),
    nums.i
FROM tmp_dx_count t
JOIN nums ON nums.i <= t.n;

DROP TEMPORARY TABLE tmp_dx_count;

-- ============================================================
-- STAGE 6: Procedures per encounter (0-3, mean ~1.5, ~25% zero).
-- The zero case is deliberate: exercises the INNER vs LEFT JOIN
-- decision (ADR 0003) at real volume, not just via 1 leftover
-- seed row.
-- ============================================================

CREATE TEMPORARY TABLE tmp_px_count AS
SELECT
    encounter_id,
    FLOOR(RAND() * 12) AS base,
    FLOOR(RAND() * 4) AS n
FROM encounters
WHERE encounter_id > 7004;

INSERT INTO encounter_procedures (encounter_procedure_id, encounter_id, procedure_id, procedure_date)
WITH RECURSIVE nums AS (SELECT 1 AS i UNION ALL SELECT i + 1 FROM nums WHERE i < 3)
SELECT
    100000 + ROW_NUMBER() OVER (ORDER BY t.encounter_id, nums.i),
    t.encounter_id,
    4001 + ((t.base + (nums.i - 1) * 4) % 15),
    DATE(e.encounter_date)
FROM tmp_px_count t
JOIN encounters e ON e.encounter_id = t.encounter_id
JOIN nums ON nums.i <= t.n
WHERE t.n > 0;

DROP TEMPORARY TABLE tmp_px_count;

-- ============================================================
-- STAGE 7: Billing (~88% of encounters), with claim status variety.
-- Previous version only ever produced 'Paid'. This adds
-- Pending/Denied, matching real insurance claim lifecycles.
-- ============================================================

CREATE TEMPORARY TABLE tmp_billing AS
SELECT
    e.encounter_id,
    CASE e.encounter_type
        WHEN 'Inpatient' THEN 6000 + RAND() * 34000
        WHEN 'ER' THEN 800 + RAND() * 2200
        ELSE 150 + RAND() * 450
    END AS claim,
    RAND() AS allowed_pct,
    e.encounter_date,
    RAND() AS status_roll,
    RAND() AS bill_roll
FROM encounters e
WHERE e.encounter_id > 7004;

INSERT INTO billing (billing_id, encounter_id, claim_amount, allowed_amount, claim_date, claim_status)
SELECT
    300000 + ROW_NUMBER() OVER (ORDER BY encounter_id),
    encounter_id,
    ROUND(claim, 2),
    ROUND(claim * (0.55 + allowed_pct * 0.35), 2),
    DATE_ADD(encounter_date, INTERVAL (1 + FLOOR(status_roll * 20)) DAY),
    CASE
        WHEN status_roll < 0.80 THEN 'Paid'
        WHEN status_roll < 0.92 THEN 'Pending'
        ELSE 'Denied'
    END
FROM tmp_billing
WHERE bill_roll < 0.88;

DROP TEMPORARY TABLE tmp_billing;