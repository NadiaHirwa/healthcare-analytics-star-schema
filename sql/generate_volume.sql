-- ============================================================
-- Healthcare Analytics Lab — Volume Generation
-- Generates realistic data volume so Part 2's queries show real
-- bottlenecks and Part 3.3's comparison shows a real speedup.
-- Senior's flagged issue (Trap #3): "4 rows cannot be slow."
-- Scale chosen: ~5,000 patients / ~50,000+ encounters -- large
-- enough for EXPLAIN to show real scans, small enough to run
-- and reason about locally.
-- ============================================================

USE healthcare_analytics;

-- MySQL's default recursion limit is too low for generating
-- 5,000+ or 50,000+ rows via a recursive CTE (Stage 2/3 below).
SET SESSION cte_max_recursion_depth = 200000;

-- ============================================================
-- STAGE 1: Expand the diagnosis/procedure catalog.
-- With only 3 codes each (from the original lab data), Question 2
-- (top diagnosis-procedure pairs) stays trivial even at high
-- encounter volume, since there'd only be 3x3=9 possible pairs.
-- Adding more codes gives that question genuine variety to analyze.
-- ============================================================

INSERT INTO diagnoses VALUES
    (3004, 'J45.909', 'Asthma, unspecified'),
    (3005, 'M54.5', 'Low back pain'),
    (3006, 'N39.0', 'Urinary tract infection'),
    (3007, 'F41.1', 'Generalized anxiety disorder'),
    (3008, 'K21.9', 'GERD');

INSERT INTO procedures VALUES
    (4004, '80053', 'Comprehensive metabolic panel'),
    (4005, '85025', 'Complete blood count'),
    (4006, '36415', 'Venipuncture');

-- ============================================================
-- STAGE 2: Generate 5,000 synthetic patients (ids 2001-7000).
-- Names are clearly synthetic placeholders ('PatientNNNN' /
-- 'Synthetic'), never real-looking data, since this is fake data
-- generated purely to reach realistic volume, not real patients.
-- ============================================================

INSERT INTO patients (patient_id, first_name, last_name, date_of_birth, gender, mrn)
WITH RECURSIVE seq AS (
    SELECT 1 AS n
    UNION ALL SELECT n + 1 FROM seq WHERE n < 5000
)
SELECT
    2000 + n,
    CONCAT('Patient', 2000 + n),   -- synthetic placeholder, not a real name
    'Synthetic',
    DATE_ADD('1940-01-01', INTERVAL FLOOR(RAND() * 24000) DAY),  -- random birthdate, 1940-2005ish
    ELT(1 + FLOOR(RAND() * 2), 'M', 'F'),
    CONCAT('MRN', LPAD(2000 + n, 6, '0'))
FROM seq;

-- ============================================================
-- STAGE 3: Generate ~50,000 encounters, spread randomly across
-- the 5,000 patients and the 3 existing providers.
-- Encounter type distribution: 55% Outpatient, 30% Inpatient,
-- 15% ER -- roughly matches typical real hospital case mix.
-- Discharge date is derived from encounter_date based on type
-- (Outpatient = same day, Inpatient = 1-10 day stay, ER = hours).
-- ============================================================

INSERT INTO encounters (encounter_id, patient_id, provider_id, encounter_type, encounter_date, discharge_date, department_id)
WITH RECURSIVE seq AS (
    SELECT 1 AS n
    UNION ALL SELECT n + 1 FROM seq WHERE n < 50000
),
patient_seq AS (
    SELECT patient_id, ROW_NUMBER() OVER (ORDER BY patient_id) AS rn FROM patients
),
patient_count AS (SELECT COUNT(*) AS c FROM patients),
gen AS (
    SELECT
        7999 + s.n AS encounter_id,               -- continues after original seed IDs (7001-7004)
        FLOOR(RAND() * (SELECT c FROM patient_count)) + 1 AS patient_rn,
        ELT(1 + FLOOR(RAND() * 3), 101, 102, 103) AS provider_id,
        RAND() AS type_roll,                       -- drives the 55/30/15 split below
        DATE_ADD('2019-01-01', INTERVAL FLOOR(RAND() * 2190) DAY) AS enc_date  -- spread across ~6 years
    FROM seq s
)
SELECT
    g.encounter_id,
    ps.patient_id,
    g.provider_id,
    CASE WHEN g.type_roll < 0.55 THEN 'Outpatient'
         WHEN g.type_roll < 0.85 THEN 'Inpatient'
         ELSE 'ER' END,
    g.enc_date,
    CASE WHEN g.type_roll < 0.55 THEN g.enc_date + INTERVAL FLOOR(RAND() * 3) HOUR       -- same-day
         WHEN g.type_roll < 0.85 THEN g.enc_date + INTERVAL (1 + FLOOR(RAND() * 10)) DAY  -- multi-day stay
         ELSE g.enc_date + INTERVAL (2 + FLOOR(RAND() * 10)) HOUR END,                    -- ER, same day
    CASE g.provider_id WHEN 101 THEN 1 WHEN 102 THEN 2 ELSE 3 END  -- matches provider's department
FROM gen g
JOIN patient_seq ps ON ps.rn = g.patient_rn;

-- ============================================================
-- STAGE 4: Guarantee real readmissions.
-- Senior's flagged issue (Trap #2): random dates alone might
-- produce ZERO readmissions by pure chance. This explicitly
-- creates a follow-up encounter, within 30 days of discharge,
-- for ~15% of all Inpatient stays.
--
-- BUG FOUND AND FIXED: an earlier version computed encounter_date
-- and discharge_date using two INDEPENDENT RAND() calls inside a
-- derived subquery. MySQL's optimizer can merge a derived table
-- into the outer query, silently re-evaluating RAND() a second
-- time for the same logical row -- meaning there was never a
-- guarantee discharge_date would land after encounter_date. This
-- was caught by adding a `discharge_date >= encounter_date` CHECK
-- constraint and testing it against real data (1,083 violations
-- found). Fixed by materializing the random offset into a REAL
-- temporary table first, guaranteeing it's computed exactly once
-- and physically stored, immune to derived-table re-evaluation.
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
-- STAGE 5: Attach diagnoses (1-2 per new encounter) and
-- procedures (1 per new encounter) to every synthetic encounter.
-- Uses encounter_id modulo diagnosis/procedure count to
-- deterministically cycle through the full expanded catalog
-- from Stage 1, rather than always picking the same few codes.
-- ============================================================

-- Primary diagnosis (sequence 1) for every synthetic encounter
INSERT INTO encounter_diagnoses (encounter_diagnosis_id, encounter_id, diagnosis_id, diagnosis_sequence)
WITH diag_seq AS (SELECT diagnosis_id, ROW_NUMBER() OVER (ORDER BY diagnosis_id) AS rn FROM diagnoses),
     diag_count AS (SELECT COUNT(*) AS c FROM diagnoses)
SELECT 100000 + ROW_NUMBER() OVER (ORDER BY e.encounter_id), e.encounter_id, ds.diagnosis_id, 1
FROM encounters e JOIN diag_count dc JOIN diag_seq ds ON ds.rn = 1 + (e.encounter_id % dc.c)
WHERE e.encounter_id > 7004;

-- Secondary diagnosis (sequence 2) for roughly half of synthetic
-- encounters, so diagnosis_count varies (1 or 2) like real data would.
INSERT INTO encounter_diagnoses (encounter_diagnosis_id, encounter_id, diagnosis_id, diagnosis_sequence)
WITH diag_seq AS (SELECT diagnosis_id, ROW_NUMBER() OVER (ORDER BY diagnosis_id) AS rn FROM diagnoses),
     diag_count AS (SELECT COUNT(*) AS c FROM diagnoses)
SELECT 200000 + ROW_NUMBER() OVER (ORDER BY e.encounter_id), e.encounter_id, ds.diagnosis_id, 2
FROM encounters e JOIN diag_count dc JOIN diag_seq ds ON ds.rn = 1 + ((e.encounter_id + 1) % dc.c)
WHERE e.encounter_id > 7004 AND e.encounter_id % 2 = 0;

-- One procedure per synthetic encounter
INSERT INTO encounter_procedures (encounter_procedure_id, encounter_id, procedure_id, procedure_date)
WITH proc_seq AS (SELECT procedure_id, ROW_NUMBER() OVER (ORDER BY procedure_id) AS rn FROM procedures),
     proc_count AS (SELECT COUNT(*) AS c FROM procedures)
SELECT 100000 + ROW_NUMBER() OVER (ORDER BY e.encounter_id), e.encounter_id, ps.procedure_id, DATE(e.encounter_date)
FROM encounters e JOIN proc_count pc JOIN proc_seq ps ON ps.rn = 1 + (e.encounter_id % pc.c)
WHERE e.encounter_id > 7004;

-- ============================================================
-- STAGE 6: Billing for ~90% of synthetic encounters.
-- Deliberately leaves ~10% unbilled, mirroring the original
-- seed data's pattern (encounters 7003/7004 had no billing row)
-- -- keeps the INNER vs LEFT JOIN decision genuinely relevant
-- at scale too, not just an artifact of the tiny original sample.
-- claim_amount varies by encounter_type (Inpatient costs most,
-- Outpatient least); allowed_amount is 75-90% of the claim,
-- mirroring real insurance partial-approval patterns.
-- ============================================================

INSERT INTO billing (billing_id, encounter_id, claim_amount, allowed_amount, claim_date, claim_status)
SELECT
    100000 + ROW_NUMBER() OVER (ORDER BY e.encounter_id),
    e.encounter_id,
    e.claim_amt,
    ROUND(e.claim_amt * (0.75 + (e.encounter_id % 15) / 100), 2),  -- allowed = 75-90% of claim
    DATE_ADD(e.discharge_date, INTERVAL 1 DAY),
    'Paid'
FROM (
    SELECT e.*, CASE e.encounter_type
        WHEN 'Inpatient' THEN 8000 + (e.encounter_id % 5000)
        WHEN 'ER' THEN 1500 + (e.encounter_id % 2000)
        ELSE 200 + (e.encounter_id % 400) END AS claim_amt
    FROM encounters e WHERE e.encounter_id > 7004
) e
WHERE e.encounter_id % 10 <> 0;  -- ~90% get billed, ~10% stay unbilled (intentional)