-- ============================================================
-- Healthcare Analytics Lab — Star Schema (Part 3.2)
-- Built from design_decisions.txt:
-- Grain = one row per encounter (Decision 1)
-- ============================================================

USE healthcare_analytics;

-- ============================================================
-- DIMENSION TABLES
-- ============================================================

-- dim_date: pre-computes date parts, fixing the DATE_FORMAT()
-- bottleneck found in Questions 1 and 4 (Part 2) by never
-- requiring a function call on encounter_date at query time.
CREATE TABLE IF NOT EXISTS dim_date (
    date_key INT PRIMARY KEY,          -- e.g. 20240510 (YYYYMMDD as int)
    full_date DATE NOT NULL,
    year INT NOT NULL,
    month INT NOT NULL,
    month_name VARCHAR(20) NOT NULL,
    quarter INT NOT NULL,
    day_of_week VARCHAR(10) NOT NULL
);

-- dim_patient: deliberately excludes first_name/last_name (Decision 2)
-- since none of the 4 business questions require patient identity,
-- only counts/rates. Least-privilege principle for PII.
CREATE TABLE IF NOT EXISTS dim_patient (
    patient_key INT PRIMARY KEY AUTO_INCREMENT,  -- surrogate key
    patient_id INT NOT NULL UNIQUE,               -- natural key from OLTP
    mrn VARCHAR(20),
    age_group VARCHAR(10),                        -- pre-computed, e.g. '50-59'
    gender CHAR(1)
);

-- dim_specialty: standalone dimension for when specialty is the
-- primary analysis lens (Decision 2).
CREATE TABLE IF NOT EXISTS dim_specialty (
    specialty_key INT PRIMARY KEY AUTO_INCREMENT,
    specialty_id INT NOT NULL UNIQUE,
    specialty_name VARCHAR(100) NOT NULL,   -- ETL must standardize naming
    specialty_code VARCHAR(10)
);

-- dim_department
CREATE TABLE IF NOT EXISTS dim_department (
    department_key INT PRIMARY KEY AUTO_INCREMENT,
    department_id INT NOT NULL UNIQUE,
    department_name VARCHAR(100) NOT NULL,
    floor INT,
    capacity INT
);

-- dim_provider: specialty_name and department_name are denormalized
-- directly onto this dimension (Decision 2) -- Star Schema rule:
-- dimensions link to the fact table, never to each other.
CREATE TABLE IF NOT EXISTS dim_provider (
    provider_key INT PRIMARY KEY AUTO_INCREMENT,
    provider_id INT NOT NULL UNIQUE,
    provider_name VARCHAR(200) NOT NULL,   -- first + last combined
    credential VARCHAR(20),
    specialty_name VARCHAR(100),           -- denormalized, not a FK
    department_name VARCHAR(100)           -- denormalized, not a FK
);

-- dim_encounter_type: small, fixed-value dimension (Decision 2)
CREATE TABLE IF NOT EXISTS dim_encounter_type (
    encounter_type_key INT PRIMARY KEY AUTO_INCREMENT,
    type_name VARCHAR(50) NOT NULL UNIQUE   -- 'Outpatient', 'Inpatient', 'ER'
);

-- dim_diagnosis: lookup dimension, connected via bridge table only
-- (Decision 2/4) -- not a direct fact table foreign key.
CREATE TABLE IF NOT EXISTS dim_diagnosis (
    diagnosis_key INT PRIMARY KEY AUTO_INCREMENT,
    diagnosis_id INT NOT NULL UNIQUE,
    icd10_code VARCHAR(10),
    icd10_description VARCHAR(200)
);

-- dim_procedure: lookup dimension, connected via bridge table only
CREATE TABLE IF NOT EXISTS dim_procedure (
    procedure_key INT PRIMARY KEY AUTO_INCREMENT,
    procedure_id INT NOT NULL UNIQUE,
    cpt_code VARCHAR(10),
    cpt_description VARCHAR(200)
);

-- ============================================================
-- FACT TABLE
-- ============================================================

-- fact_encounters: grain = one row per encounter (Decision 1).
-- Pre-aggregated metrics (Decision 3) avoid re-joining
-- encounter_diagnoses, encounter_procedures, billing, and the
-- self-join readmission logic at query time.
CREATE TABLE IF NOT EXISTS fact_encounters (
    encounter_key INT PRIMARY KEY AUTO_INCREMENT,
    encounter_id INT NOT NULL UNIQUE,             -- natural key from OLTP

    -- dimension foreign keys
    date_key INT NOT NULL,
    patient_key INT NOT NULL,
    provider_key INT NOT NULL,
    specialty_key INT NOT NULL,
    department_key INT NOT NULL,
    encounter_type_key INT NOT NULL,

    -- pre-aggregated metrics (Decision 3)
    diagnosis_count INT DEFAULT 0,
    procedure_count INT DEFAULT 0,
    total_allowed DECIMAL(12, 2) DEFAULT 0,
    readmission_flag BOOLEAN DEFAULT FALSE,

    FOREIGN KEY (date_key) REFERENCES dim_date(date_key),
    FOREIGN KEY (patient_key) REFERENCES dim_patient(patient_key),
    FOREIGN KEY (provider_key) REFERENCES dim_provider(provider_key),
    FOREIGN KEY (specialty_key) REFERENCES dim_specialty(specialty_key),
    FOREIGN KEY (department_key) REFERENCES dim_department(department_key),
    FOREIGN KEY (encounter_type_key) REFERENCES dim_encounter_type(encounter_type_key),

    -- indexes supporting the 4 business questions directly
    INDEX idx_date_specialty (date_key, specialty_key),  -- Q1, Q4
    INDEX idx_readmission (readmission_flag)              -- Q3
);

-- ============================================================
-- BRIDGE TABLES (Decision 4)
-- ============================================================

-- bridge_encounter_diagnoses: resolves the encounter<->diagnosis
-- many-to-many relationship without changing fact_encounters' grain.
CREATE TABLE IF NOT EXISTS bridge_encounter_diagnoses (
    encounter_key INT NOT NULL,
    diagnosis_key INT NOT NULL,
    diagnosis_sequence INT,
    PRIMARY KEY (encounter_key, diagnosis_key),
    FOREIGN KEY (encounter_key) REFERENCES fact_encounters(encounter_key),
    FOREIGN KEY (diagnosis_key) REFERENCES dim_diagnosis(diagnosis_key)
);

-- bridge_encounter_procedures: resolves encounter<->procedure
-- many-to-many relationship, same pattern as above.
CREATE TABLE IF NOT EXISTS bridge_encounter_procedures (
    encounter_key INT NOT NULL,
    procedure_key INT NOT NULL,
    procedure_date DATE,
    PRIMARY KEY (encounter_key, procedure_key),
    FOREIGN KEY (encounter_key) REFERENCES fact_encounters(encounter_key),
    FOREIGN KEY (procedure_key) REFERENCES dim_procedure(procedure_key)
);