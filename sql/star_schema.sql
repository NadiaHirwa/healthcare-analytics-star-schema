-- ============================================================
-- Healthcare Analytics Lab — Star Schema (Part 3.2, revised)
-- Grain = one row per encounter (Decision 1)
-- Revision fixes: role-playing dates (Trap #7), age drift (Trap #8)
-- ============================================================

USE healthcare_analytics;

-- ============================================================
-- DIMENSION TABLES
-- ============================================================

-- dim_date: pre-computes date parts, fixing the DATE_FORMAT()
-- bottleneck found in Questions 1 and 4 (Part 2). Also now serves
-- as a ROLE-PLAYING DIMENSION: fact_encounters references this
-- one table three times (admit, discharge, claim dates) -- Trap #7.
CREATE TABLE IF NOT EXISTS dim_date (
    date_key INT PRIMARY KEY,          -- e.g. 20240510 (YYYYMMDD as int)
    full_date DATE NOT NULL,
    year INT NOT NULL,
    month INT NOT NULL,
    month_name VARCHAR(20) NOT NULL,
    quarter INT NOT NULL,
    day_of_week VARCHAR(10) NOT NULL
);

-- dim_patient (REVISED): date_of_birth replaces age_group.
-- A birthdate never changes; an age bucket computed from "today"
-- would silently drift every time the ETL re-runs (Trap #8).
-- Still excludes first_name/last_name (Decision 2, PII).
CREATE TABLE IF NOT EXISTS dim_patient (
    patient_key INT PRIMARY KEY AUTO_INCREMENT,
    patient_id INT NOT NULL UNIQUE,
    mrn VARCHAR(20),
    date_of_birth DATE,
    gender CHAR(1)
);

-- dim_specialty: standalone dimension for when specialty is the
-- primary analysis lens (Decision 2). Unchanged.
CREATE TABLE IF NOT EXISTS dim_specialty (
    specialty_key INT PRIMARY KEY AUTO_INCREMENT,
    specialty_id INT NOT NULL UNIQUE,
    specialty_name VARCHAR(100) NOT NULL,
    specialty_code VARCHAR(10)
);

-- dim_department: unchanged.
CREATE TABLE IF NOT EXISTS dim_department (
    department_key INT PRIMARY KEY AUTO_INCREMENT,
    department_id INT NOT NULL UNIQUE,
    department_name VARCHAR(100) NOT NULL,
    floor INT,
    capacity INT
);

-- dim_provider: unchanged. specialty_name/department_name
-- denormalized directly onto this dimension (Decision 2).
CREATE TABLE IF NOT EXISTS dim_provider (
    provider_key INT PRIMARY KEY AUTO_INCREMENT,
    provider_id INT NOT NULL UNIQUE,
    provider_name VARCHAR(200) NOT NULL,
    credential VARCHAR(20),
    specialty_name VARCHAR(100),
    department_name VARCHAR(100)
);

-- dim_encounter_type: unchanged.
CREATE TABLE IF NOT EXISTS dim_encounter_type (
    encounter_type_key INT PRIMARY KEY AUTO_INCREMENT,
    type_name VARCHAR(50) NOT NULL UNIQUE
);

-- dim_diagnosis: unchanged.
CREATE TABLE IF NOT EXISTS dim_diagnosis (
    diagnosis_key INT PRIMARY KEY AUTO_INCREMENT,
    diagnosis_id INT NOT NULL UNIQUE,
    icd10_code VARCHAR(10),
    icd10_description VARCHAR(200)
);

-- dim_procedure: unchanged.
CREATE TABLE IF NOT EXISTS dim_procedure (
    procedure_key INT PRIMARY KEY AUTO_INCREMENT,
    procedure_id INT NOT NULL UNIQUE,
    cpt_code VARCHAR(10),
    cpt_description VARCHAR(200)
);

-- ============================================================
-- FACT TABLE (REVISED)
-- ============================================================

-- fact_encounters: grain = one row per encounter (Decision 1).
-- REVISED: three separate date foreign keys instead of one,
-- all referencing the SAME dim_date table (role-playing
-- dimension, Trap #7). age_at_encounter added here instead of
-- dim_patient (Trap #8 fix) since age-at-time-of-event is a
-- fixed historical fact that never needs to change.
CREATE TABLE IF NOT EXISTS fact_encounters (
    encounter_key INT PRIMARY KEY AUTO_INCREMENT,
    encounter_id INT NOT NULL UNIQUE,

    -- role-playing date dimension: three FKs, one physical dim_date
    admit_date_key INT NOT NULL,
    discharge_date_key INT,          -- nullable: encounter may still be active
    claim_date_key INT,              -- nullable: not every encounter is billed (7003, 7004)

    patient_key INT NOT NULL,
    provider_key INT NOT NULL,
    specialty_key INT NOT NULL,
    department_key INT NOT NULL,
    encounter_type_key INT NOT NULL,

    age_at_encounter INT,            -- computed once at load time; never drifts

    -- pre-aggregated metrics (Decision 3)
    diagnosis_count INT DEFAULT 0,
    procedure_count INT DEFAULT 0,
    total_allowed DECIMAL(12, 2) DEFAULT 0,
    readmission_flag BOOLEAN DEFAULT FALSE,

    FOREIGN KEY (admit_date_key) REFERENCES dim_date(date_key),
    FOREIGN KEY (discharge_date_key) REFERENCES dim_date(date_key),
    FOREIGN KEY (claim_date_key) REFERENCES dim_date(date_key),
    FOREIGN KEY (patient_key) REFERENCES dim_patient(patient_key),
    FOREIGN KEY (provider_key) REFERENCES dim_provider(provider_key),
    FOREIGN KEY (specialty_key) REFERENCES dim_specialty(specialty_key),
    FOREIGN KEY (department_key) REFERENCES dim_department(department_key),
    FOREIGN KEY (encounter_type_key) REFERENCES dim_encounter_type(encounter_type_key),

    INDEX idx_admit_specialty (admit_date_key, specialty_key),  -- Q1, Q4
    INDEX idx_readmission (readmission_flag)                     -- Q3
);

-- ============================================================
-- BRIDGE TABLES (Decision 4) — unchanged structurally
-- ============================================================

CREATE TABLE IF NOT EXISTS bridge_encounter_diagnoses (
    encounter_key INT NOT NULL,
    diagnosis_key INT NOT NULL,
    diagnosis_sequence INT,
    PRIMARY KEY (encounter_key, diagnosis_key),
    FOREIGN KEY (encounter_key) REFERENCES fact_encounters(encounter_key),
    FOREIGN KEY (diagnosis_key) REFERENCES dim_diagnosis(diagnosis_key)
);

CREATE TABLE IF NOT EXISTS bridge_encounter_procedures (
    encounter_key INT NOT NULL,
    procedure_key INT NOT NULL,
    procedure_date DATE,
    PRIMARY KEY (encounter_key, procedure_key),
    FOREIGN KEY (encounter_key) REFERENCES fact_encounters(encounter_key),
    FOREIGN KEY (procedure_key) REFERENCES dim_procedure(procedure_key)
);