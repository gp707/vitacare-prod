-- Proof of registration / licence an organisation uploads when it registers (hospital, clinic, rehab, agency).
-- Stored as a path in the caregiver-documents bucket under org_<profile id>/. Mandatory for new
-- registrations in the app; older accounts have none, so the column stays nullable.
ALTER TABLE organisation_profiles ADD COLUMN IF NOT EXISTS registration_document_url TEXT;
