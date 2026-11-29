-- Ad-hoc duty: a short visit of 1, 2, 4 or 8 hours at a time of day the patient chooses.
-- The chosen time of day is stored in jobs.start_time and (start + hours) in jobs.end_time; adhoc_hours holds the length.
ALTER TABLE jobs DROP CONSTRAINT IF EXISTS jobs_duty_type_check;
ALTER TABLE jobs ADD CONSTRAINT jobs_duty_type_check
  CHECK (duty_type IN ('day_duty', 'night_duty', 'live_in', 'adhoc'));

ALTER TABLE jobs ADD COLUMN IF NOT EXISTS adhoc_hours SMALLINT;
ALTER TABLE jobs DROP CONSTRAINT IF EXISTS jobs_adhoc_hours_check;
ALTER TABLE jobs ADD CONSTRAINT jobs_adhoc_hours_check
  CHECK (adhoc_hours IS NULL OR adhoc_hours IN (1, 2, 4, 8));
-- An ad-hoc job always has its length and its time of day; any other kind has no length.
ALTER TABLE jobs DROP CONSTRAINT IF EXISTS jobs_adhoc_fields_check;
ALTER TABLE jobs ADD CONSTRAINT jobs_adhoc_fields_check
  CHECK ((duty_type = 'adhoc' AND adhoc_hours IS NOT NULL AND start_time IS NOT NULL)
      OR (duty_type <> 'adhoc' AND adhoc_hours IS NULL));
