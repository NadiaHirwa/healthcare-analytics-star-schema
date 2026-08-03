CREATE TABLE `dim_date` (
  `date_key` int PRIMARY KEY,
  `full_date` date,
  `year` int,
  `month` int,
  `month_name` varchar(20),
  `quarter` int,
  `day_of_week` varchar(10)
);

CREATE TABLE `dim_patient` (
  `patient_key` int PRIMARY KEY AUTO_INCREMENT,
  `patient_id` int UNIQUE,
  `mrn` varchar(20),
  `date_of_birth` date,
  `gender` char(1)
);

CREATE TABLE `dim_specialty` (
  `specialty_key` int PRIMARY KEY AUTO_INCREMENT,
  `specialty_id` int UNIQUE,
  `specialty_name` varchar(100),
  `specialty_code` varchar(10)
);

CREATE TABLE `dim_department` (
  `department_key` int PRIMARY KEY AUTO_INCREMENT,
  `department_id` int UNIQUE,
  `department_name` varchar(100),
  `floor` int,
  `capacity` int
);

CREATE TABLE `dim_provider` (
  `provider_key` int PRIMARY KEY AUTO_INCREMENT,
  `provider_id` int UNIQUE,
  `provider_name` varchar(200),
  `credential` varchar(20),
  `specialty_name` varchar(100),
  `department_name` varchar(100)
);

CREATE TABLE `dim_encounter_type` (
  `encounter_type_key` int PRIMARY KEY AUTO_INCREMENT,
  `type_name` varchar(50) UNIQUE
);

CREATE TABLE `dim_diagnosis` (
  `diagnosis_key` int PRIMARY KEY AUTO_INCREMENT,
  `diagnosis_id` int UNIQUE,
  `icd10_code` varchar(10),
  `icd10_description` varchar(200)
);

CREATE TABLE `dim_procedure` (
  `procedure_key` int PRIMARY KEY AUTO_INCREMENT,
  `procedure_id` int UNIQUE,
  `cpt_code` varchar(10),
  `cpt_description` varchar(200)
);

CREATE TABLE `fact_encounters` (
  `encounter_key` int PRIMARY KEY AUTO_INCREMENT,
  `encounter_id` int UNIQUE,
  `admit_date_key` int,
  `discharge_date_key` int,
  `claim_date_key` int,
  `patient_key` int,
  `provider_key` int,
  `specialty_key` int,
  `department_key` int,
  `encounter_type_key` int,
  `encounter_type` varchar(50),
  `age_at_encounter` int,
  `diagnosis_count` int,
  `procedure_count` int,
  `total_allowed` decimal,
  `readmission_flag` boolean
);

CREATE TABLE `bridge_encounter_diagnoses` (
  `encounter_key` int,
  `diagnosis_key` int,
  `diagnosis_sequence` int
);

CREATE TABLE `bridge_encounter_procedures` (
  `encounter_key` int,
  `procedure_key` int,
  `procedure_date` date
);

ALTER TABLE `fact_encounters` ADD FOREIGN KEY (`admit_date_key`) REFERENCES `dim_date` (`date_key`);

ALTER TABLE `fact_encounters` ADD FOREIGN KEY (`discharge_date_key`) REFERENCES `dim_date` (`date_key`);

ALTER TABLE `fact_encounters` ADD FOREIGN KEY (`claim_date_key`) REFERENCES `dim_date` (`date_key`);

ALTER TABLE `fact_encounters` ADD FOREIGN KEY (`patient_key`) REFERENCES `dim_patient` (`patient_key`);

ALTER TABLE `fact_encounters` ADD FOREIGN KEY (`provider_key`) REFERENCES `dim_provider` (`provider_key`);

ALTER TABLE `fact_encounters` ADD FOREIGN KEY (`specialty_key`) REFERENCES `dim_specialty` (`specialty_key`);

ALTER TABLE `fact_encounters` ADD FOREIGN KEY (`department_key`) REFERENCES `dim_department` (`department_key`);

ALTER TABLE `fact_encounters` ADD FOREIGN KEY (`encounter_type_key`) REFERENCES `dim_encounter_type` (`encounter_type_key`);

ALTER TABLE `bridge_encounter_diagnoses` ADD FOREIGN KEY (`encounter_key`) REFERENCES `fact_encounters` (`encounter_key`);

ALTER TABLE `bridge_encounter_diagnoses` ADD FOREIGN KEY (`diagnosis_key`) REFERENCES `dim_diagnosis` (`diagnosis_key`);

ALTER TABLE `bridge_encounter_procedures` ADD FOREIGN KEY (`encounter_key`) REFERENCES `fact_encounters` (`encounter_key`);

ALTER TABLE `bridge_encounter_procedures` ADD FOREIGN KEY (`procedure_key`) REFERENCES `dim_procedure` (`procedure_key`);
