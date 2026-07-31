CREATE TABLE `patients` (
  `patient_id` int PRIMARY KEY,
  `first_name` varchar(100),
  `last_name` varchar(100),
  `date_of_birth` date,
  `gender` char(1),
  `mrn` varchar(20) UNIQUE
);

CREATE TABLE `specialties` (
  `specialty_id` int PRIMARY KEY,
  `specialty_name` varchar(100),
  `specialty_code` varchar(10)
);

CREATE TABLE `departments` (
  `department_id` int PRIMARY KEY,
  `department_name` varchar(100),
  `floor` int,
  `capacity` int
);

CREATE TABLE `providers` (
  `provider_id` int PRIMARY KEY,
  `first_name` varchar(100),
  `last_name` varchar(100),
  `credential` varchar(20),
  `specialty_id` int,
  `department_id` int
);

CREATE TABLE `encounters` (
  `encounter_id` int PRIMARY KEY,
  `patient_id` int,
  `provider_id` int,
  `encounter_type` varchar(50),
  `encounter_date` datetime,
  `discharge_date` datetime,
  `department_id` int
);

CREATE TABLE `diagnoses` (
  `diagnosis_id` int PRIMARY KEY,
  `icd10_code` varchar(10),
  `icd10_description` varchar(200)
);

CREATE TABLE `encounter_diagnoses` (
  `encounter_diagnosis_id` int PRIMARY KEY,
  `encounter_id` int,
  `diagnosis_id` int,
  `diagnosis_sequence` int
);

CREATE TABLE `procedures` (
  `procedure_id` int PRIMARY KEY,
  `cpt_code` varchar(10),
  `cpt_description` varchar(200)
);

CREATE TABLE `encounter_procedures` (
  `encounter_procedure_id` int PRIMARY KEY,
  `encounter_id` int,
  `procedure_id` int,
  `procedure_date` date
);

CREATE TABLE `billing` (
  `billing_id` int PRIMARY KEY,
  `encounter_id` int,
  `claim_amount` decimal(12,2),
  `allowed_amount` decimal(12,2),
  `claim_date` date,
  `claim_status` varchar(50)
);

ALTER TABLE `providers` ADD FOREIGN KEY (`specialty_id`) REFERENCES `specialties` (`specialty_id`);

ALTER TABLE `providers` ADD FOREIGN KEY (`department_id`) REFERENCES `departments` (`department_id`);

ALTER TABLE `encounters` ADD FOREIGN KEY (`patient_id`) REFERENCES `patients` (`patient_id`);

ALTER TABLE `encounters` ADD FOREIGN KEY (`provider_id`) REFERENCES `providers` (`provider_id`);

ALTER TABLE `encounters` ADD FOREIGN KEY (`department_id`) REFERENCES `departments` (`department_id`);

ALTER TABLE `encounter_diagnoses` ADD FOREIGN KEY (`encounter_id`) REFERENCES `encounters` (`encounter_id`);

ALTER TABLE `encounter_diagnoses` ADD FOREIGN KEY (`diagnosis_id`) REFERENCES `diagnoses` (`diagnosis_id`);

ALTER TABLE `encounter_procedures` ADD FOREIGN KEY (`encounter_id`) REFERENCES `encounters` (`encounter_id`);

ALTER TABLE `encounter_procedures` ADD FOREIGN KEY (`procedure_id`) REFERENCES `procedures` (`procedure_id`);

ALTER TABLE `billing` ADD FOREIGN KEY (`encounter_id`) REFERENCES `encounters` (`encounter_id`);
