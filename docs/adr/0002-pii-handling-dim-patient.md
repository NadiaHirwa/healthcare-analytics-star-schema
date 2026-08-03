# ADR 0002: PII Handling in dim_patient

## Status
Accepted

## Context
patients (the OLTP source table) stores first_name, last_name,
date_of_birth, gender, and mrn. When designing dim_patient for the
star schema, a decision was needed on which of these attributes to
carry into the analytics dimension that every business question and
report would query against. None of the four required business
questions (monthly encounters, diagnosis-procedure pairs, readmission
rate, revenue by specialty) require identifying an individual patient
by name -- they only need counts, rates, and aggregate patient
identifiers.

## Decision
dim_patient excludes first_name and last_name entirely. It retains
patient_id (natural key), mrn, date_of_birth, and gender.

## Consequences

Positive:
- Follows the principle of least privilege: an analytics dimension
  queried broadly across an organization does not carry patient names
  by default, reducing the surface area for accidental exposure of
  identifying information in reports, dashboards, or query results.
- If a future report genuinely needs patient names (e.g., a
  case-management tool for direct patient care), that becomes a
  separate, deliberately access-controlled lookup against the
  patients table itself, rather than a field silently available to
  every analyst querying the shared star schema.
- No business question in this project's scope is impaired by this
  exclusion -- verified against all four required questions before
  finalizing the decision.

Negative:
- Any future business question that genuinely requires displaying a
  patient's name (e.g., a specific patient-lookup report) cannot be
  served directly from dim_patient and would require a join back to
  the OLTP patients table, or a separate, explicitly access-controlled
  view.
- mrn (Medical Record Number) is retained and is itself a form of
  identifying information, even without a name attached -- this
  decision reduces but does not eliminate the dimension's sensitivity.
  A production system would need explicit access controls on
  dim_patient regardless of this exclusion.

## Alternatives Considered

Include first_name/last_name in dim_patient, relying on downstream
access controls (e.g., column-level permissions) to restrict who can
see them: rejected for this project's scope. While a valid production
pattern (see AWS Lake Formation's fine-grained access control, covered
in Section 5 of this apprenticeship's coursework), implementing real
column-level security was judged out of scope for a lab-scale MySQL
project with no actual analyst-role separation to enforce against --
excluding the columns entirely is the simpler, equally effective
control at this scale.

Mask or pseudonymize names instead of excluding them (e.g., store a
hashed or partial name): rejected as unnecessary complexity -- since
no business question needs a name in any form, exclusion is simpler
and achieves the same practical outcome as masking, without requiring
a masking/hashing implementation to build and maintain.