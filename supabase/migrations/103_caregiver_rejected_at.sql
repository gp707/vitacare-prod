-- When an admin last rejected a caregiver. Kept while they resubmit (pending_call) so admin can see
-- "Rejected - Pending Call"; cleared again when an admin approves them.
ALTER TABLE caregiver_profiles ADD COLUMN IF NOT EXISTS rejected_at TIMESTAMPTZ;
UPDATE caregiver_profiles SET rejected_at = updated_at
 WHERE verification_status = 'rejected' AND rejected_at IS NULL;
