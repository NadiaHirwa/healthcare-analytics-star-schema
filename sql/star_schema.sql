-- ============================================================
-- Healthcare Analytics Lab — Star Schema (Part 3.2, revised)
-- Grain = one row per encounter (Decision 1)
-- Revision fixes: role-playing dates (Trap #7), age drift (Trap #8),
-- encounter_type as a degenerate dimension (Decision 2 correction,
-- found during Part 3.3 performance testing)
-- ============================================================

USE healthcare_analytics;

-- ============================================================
-- DIMENSION TABLES
-- ============================================================

CREATE TABLE IF NOT EXISTS dim_date (
    date_key INT PRIMARY KEY,
    full_date DATE NOT NULL,
    year INT NOT NULL,
    month INT NOT NULL,
    month_name VARCHAR(20) NOT NULL,
    quarter INT NOT NULL,
    day_of_week VARCHAR(10) NOT NULL
);

CREATE TABLE IF NOT EXISTS dim_patient (
    patient_key INT PRIMARY KEY AUTO_INCREMENT,
    patient_id INT NOT NULL UNIQUE,
    mrn VARCHAR(20),
    date_of_birth DATE,
    gender CHAR(1)
);

CREATE TABLE IF NOT EXISTS dim_specialty (
    specialty_key INT PRIMARY KEY AUTO_INCREMENT,
    specialty_id INT NOT NULL UNIQUE,
    specialty_name VARCHAR(100) NOT NULL,
    specialty_code VARCHAR(10)
);

CREATE TABLE IF NOT EXISTS dim_department (
    department_key INT PRIMARY KEY AUTO_INCREMENT,
    department_id INT NOT NULL UNIQUE,
    department_name VARCHAR(100) NOT NULL,
    floor INT,
    capacity INT
);

CREATE TABLE IF NOT EXISTS dim_provider (
    provider_key INT PRIMARY KEY AUTO_INCREMENT,
    provider_id INT NOT NULL UNIQUE,
    provider_name VARCHAR(200) NOT NULL,
    credential VARCHAR(20),
    specialty_name VARCHAR(100),
    department_name VARCHAR(100)
);

-- dim_encounter_type: kept in the schema for potential future
-- descriptive attributes, but NO LONGER the default join path --
-- see the degenerate dimension correction below.
CREATE TABLE IF NOT EXISTS dim_encounter_type (
    encounter_type_key INT PRIMARY KEY AUTO_INCREMENT,
    type_name VARCHAR(50) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS dim_diagnosis (
    diagnosis_key INT PRIMARY KEY AUTO_INCREMENT,
    diagnosis_id INT NOT NULL UNIQUE,
    icd10_code VARCHAR(10),
    icd10_description VARCHAR(200)
);

CREATE TABLE IF NOT EXISTS dim_procedure (
    procedure_key INT PRIMARY KEY AUTO_INCREMENT,
    procedure_id INT NOT NULL UNIQUE,
    cpt_code VARCHAR(10),
    cpt_description VARCHAR(200)
);

-- ============================================================
-- FACT TABLE (REVISED)
-- ============================================================

CREATE TABLE IF NOT EXISTS fact_encounters (
    encounter_key INT PRIMARY KEY AUTO_INCREMENT,
    encounter_id INT NOT NULL UNIQUE,

    admit_date_key INT NOT NULL,
    discharge_date_key INT,
    claim_date_key INT,

    patient_key INT NOT NULL,
    provider_key INT NOT NULL,
    specialty_key INT NOT NULL,
    department_key INT NOT NULL,
    encounter_type_key INT NOT NULL,

    -- encounter_type (DEGENERATE DIMENSION — Decision 2 correction):
    -- kept directly on the fact row, since it's just 3 fixed values
    -- ('Outpatient', 'Inpatient', 'ER') with no other attributes
    -- worth a separate table. Added after Part 3.3 testing showed
    -- joining dim_encounter_type made Q1 SLOWER (435ms) than OLTP
    -- (161ms). This column lets queries filter/group by type
    -- directly on the fact table, with no dimension join required.
    encounter_type VARCHAR(50),

    age_at_encounter INT,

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

    INDEX idx_admit_specialty (admit_date_key, specialty_key),
    INDEX idx_readmission (readmission_flag),
    INDEX idx_encounter_type (encounter_type)
);

-- ============================================================
-- BRIDGE TABLES (Decision 4)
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