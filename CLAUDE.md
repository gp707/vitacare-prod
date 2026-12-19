# VitaCare — AI Development Context

## Project Overview

VitaCare is an in-home caregiver onboarding platform by VitaCasaHealth (vitacasahealth.in).
- **V1 scope:** Caregiver registration + admin verification. No booking, payments, or family features.
- **Monorepo:** All apps and shared packages in one repository.

## Architecture

| App | Path | Tech |
|-----|------|------|
| Backend API | `apps/api/` | NestJS 10.x, Node.js 20 LTS, TypeScript |
| Caregiver Mobile ("NurseJobs") | `apps/justheal-app/lib/caregiver/` | Flutter 3.19+, Dart, Riverpod |
| Patient/Hospital Mobile ("NurseNow" internally, published as **JustHeal**) | `apps/justheal-app/lib/patient_hospital/` | Flutter 3.19+, Dart, Riverpod |
| Admin Web | `apps/admin-web/` | Flutter Web 3.19+, Dart, Riverpod |
| Shared Constants (TS) | `packages/shared-constants/` | TypeScript |
| Shared Models (Dart) | `packages/vitacare_shared/` | Pure Dart (no Flutter imports) |
| Shared UI Tokens | `packages/vitacare_ui/` | Flutter (colors, spacing, micro-widgets only) |

**Both mobile rows above are one single published binary** (`apps/justheal-app`, published
to the app stores as **JustHeal** — see "NurseNow" below for the merge history). The old
standalone `apps/caregiver-app` has been deleted (it was a now-superseded duplicate of
`apps/justheal-app/lib/caregiver/`, kept around only until the merged flow was verified).
Elsewhere in this doc, **"caregiver-app"/"NurseJobs"** and **"nursenow-app"/"NurseNow"**
continue to be used as prose shorthand for these two internal code trees
(`apps/justheal-app/lib/caregiver/` and `apps/justheal-app/lib/patient_hospital/`
respectively) — treat them as names for "the caregiver-facing part" / "the patient/hospital-
facing part" of the one JustHeal app, not as references to separate directories or binaries.

## Key Decisions

- **Auth:** Custom JWT for everyone. No Supabase Auth. bcrypt + jsonwebtoken. Access token TTL differs by app: caregiver-app tokens never expire (no `exp` claim — the mobile app has no re-login flow), admin-web tokens expire after `JWT_ACCESS_TOKEN_TTL` (default 6 months). Neither app currently uses the refresh-token flow (`POST /auth/refresh` exists server-side but no Dio interceptor calls it) — the access token alone governs session length.
- **Phone number is now globally unique across every registration-facing role** (caregiver, individual, organisation) — a reversal of the original migration-045 design (below), driven by JustHeal merging NurseJobs (caregiver) and NurseNow (individual/organisation) into a single binary with one shared login screen (see "NurseNow"/JustHeal merge notes): since that one login screen now has to try both account kinds for the same phone number, a phone can no longer legitimately belong to more than one. `UsersRepository.findByPhoneAnyRole(phone)` (no role filter, unlike `findByPhoneAndRoles`) is called in `register`/`registerIndividual`/`registerOrganisation` immediately after the existing same-bucket `findByPhoneAndRoles` check passes — any row it finds is therefore guaranteed to be a different role, and registration 409s with the new `AUTH_016` (distinct from `AUTH_001`, which still covers a second registration attempt *within* the same bucket, e.g. a second caregiver account), with a message naming the existing role (e.g. "This phone number is already registered as a patient/family account. Each phone number can only be used for one account."). This is a forward-only validation added at registration time — any pre-existing dual-registered accounts from before this change are left alone, not retroactively merged or deleted. **The original "unique per app bucket, not globally" design is still what's documented below and still governs *login* routing** (migration 045, `users_phone_app_bucket_key`, the `findByPhoneAndRoles`/`LoginApp`-scoped lookup, and the bucket concept itself) — only the *registration* dedup policy changed; nothing about how an already-existing dual-bucket account logs in was touched. NurseJobs (`role = caregiver`), NurseNow (`role IN (individual, organisation)`), and admin (`role IN (admin, super_admin)`) are three independent buckets. Historically the same phone number could hold one account in each bucket at once — e.g. a person could register as a NurseJobs caregiver AND, separately, as a NurseNow individual with the same phone number — fully independent, unlinked accounts (separate `users` rows, separate profile rows, separate login PINs) that merely happened to share a phone number, no data shared or merged between them; new registrations can no longer create this situation, but the index itself (and any rows it already permitted) remain. Registering a second account within the SAME bucket (e.g. a second caregiver account, or an organisation account when that phone already has an individual account — individual and organisation share the NurseNow bucket) still 409s with `AUTH_001`, unchanged. `UsersRepository.findByPhoneAndRoles(phone, roles)` is the role-scoped lookup used everywhere a phone is checked (registration dedup, self-service phone-change dedup, admin phone-change dedup) — the old global `findByPhone` was removed. `POST /auth/login/code` (`LoginCodeDto`) gained a required `app` field (`'nursejobs'` | `'nursenow'`, the `LoginApp` enum) so the backend knows which bucket to search — caregiver-app always sends `nursejobs`, nursenow-app always sends `nursenow` (it doesn't know ahead of login whether the phone registered as individual or organisation — that's still decoded from the JWT afterward, same as before). Login can never accidentally authenticate into the wrong bucket's account even if both accounts happen to share the same 4-digit PIN, since the role-scoped lookup runs before the PIN is even compared. **JustHeal's own login screen now tries both buckets in sequence** — see the merge/unified-login notes under "NurseNow" — relying on the new global registration uniqueness to guarantee at most one of the two attempts can ever succeed. **Known gap**: the fallback (`_tryCaregiverLogin` in `lib/patient_hospital/features/auth/screens/login_screen.dart`) only covers the PIN-based path — if NurseNow's OTP mode is on (PIN fields hidden) while NurseJobs stays on PIN mode, a caregiver landing on this shared screen has no fallback into caregiver's own PIN login from the OTP flow; they'd still need to reach `/caregiver/login` directly (e.g. via "Caregivers Registration" → "Already registered? Login"). Not fixed — flagged as a known limitation rather than built out, since it's an edge case only reachable if an admin deliberately sets the two apps' OTP modes differently (see "Login Settings (OTP mode) is the one exception that stayed per-app" above).
- **Human-friendly sequential display IDs** for organisations (`ORG-<n>`), NurseNow individuals/patients (`PAT-<n>`), and caregivers (`NUR-<n>`) — migration 046, one dedicated Postgres sequence per table (`organisation_profiles.org_number`, `individual_profiles.patient_number`, `caregiver_profiles.caregiver_number`), each starting at 500 (not 1). Same convention as `jobs.admin_job_number`/`jobs.patient_job_number`/`organisation_requirements.requirement_number`: the raw integer is what's stored and returned over the API (`org_number`/`patient_number`/`caregiver_number`, all nullable in API schemas only because older/edge-case responses may omit them, never actually null once a profile row exists); the `ORG-`/`PAT-`/`NUR-` prefix is applied purely at display time via `organisationDisplayId()`/`patientDisplayId()`/`caregiverDisplayId()` in `packages/vitacare_shared/lib/models/display_id.dart`, so all three Flutter apps render identical text. Shown in admin-web's Caregivers/Patients-Family/Rehab-Hospitals list tables (a leading "ID" column) and detail views, on a caregiver's own Profile screen (caregiver-app) and an individual/organisation's own Profile screen (nursenow-app), and on the applicant-profile view an individual/organisation sees when reviewing a caregiver's application (nursenow-app's `CaregiverProfileViewScreen`).
- **admin-web list-screen filters:** every admin-web list screen (Caregivers, Jobs — which also
  surfaces organisation requirements, merged into the same list, see "NurseNow" below —
  Patients/Family, Rehab/Hospitals) has a filter panel with a free-text `search` box
  that matches (via `ILIKE`) the entity's name/phone and its display id — e.g. searching "NUR-500"
  or just "500" on Caregivers matches via `('NUR-' || cp.caregiver_number::text) ILIKE '%...%'`,
  same pattern for jobs (`ADMIN-JOB-<n>`/`PAT-JOB-<n>`), organisation requirements
  (`ORG-JOB-<n>`), individuals (`PAT-<n>`), and organisations (`ORG-<n>`). Caregivers adds Gender
  (`cp.gender`) and Preferred City (`EXISTS` against `caregiver_preferred_cities`) dropdowns; Jobs
  already had Job Poster/City/Patient's Gender/Duty Time/Status/Language, `search` was the one gap.
  **Jobs' `search` additionally matches the posting individual's own display id** (`PAT-<n>`, via a
  `LEFT JOIN individual_profiles ip ON ip.user_id = j.posted_by` — `ip.patient_number` is null for
  admin-posted jobs, so has no effect on those) — this is deliberately the *poster's* identity, not
  the job's own id, letting admin find every job a specific patient/family account has ever posted
  (e.g. searching "PAT-501") in one search, not just one job by its own `PAT-JOB-<n>`.
  The merged Jobs screen's "Posted By" dropdown (All jobs/Hospital/Clinic/Rehab/Patients) narrows
  to organisation requirements of one organisation type (via `organisation_type`) or to individual-
  posted jobs (via `posted_by_role=individual`) — see "NurseNow" below. Patients/Family and Rehab/Hospitals had zero filter
  infrastructure at any layer (DTO/service/repository) before this — both now support `search` and
  a `block_status` filter (`active`/`job_posting_blocked`/`blocked`, derived from
  `users.is_active` + `is_job_posting_blocked`, not a stored column); Rehab/Hospitals also adds
  Organisation Type and City. Every new backend filter follows the existing
  `buildXWhereClause(filters): { clause, params }` convention (`admin-caregivers.repository.ts`,
  `jobs.repository.ts`) — for organisation-requirements/individuals/organisations, remember any
  filter referencing a joined table's columns (e.g. `op.organisation_type`) must be included in
  BOTH the list query's `JOIN` and the count query's `JOIN` — the count query was written as a
  separate SQL string in each of these repositories, and it's easy to add a join-dependent filter
  condition to the shared `WHERE` clause while only updating the list query's `FROM`/`JOIN`,
  which then 500s the count query at runtime (caught by e2e testing, not by unit tests, since unit
  tests mock the repository layer entirely).
- **Audit Logs target/entity display ids:** `AuditLogsRepository` resolves display-id-backing
  numbers for both sides of an entry, not just the job-resolution described above. For the
  **target** (`audit_logs.target_user_id`) it joins `users` (for `target.role`) plus all three of
  `caregiver_profiles`/`individual_profiles`/`organisation_profiles` on `user_id = target_user_id`
  — since a user has exactly one role, at most one of `target_caregiver_number`/
  `target_patient_number`/`target_org_number` is ever non-null, and `target_user_role` says which
  (or is null/`'admin'`/`'super_admin'` when there's no caregiver/individual/organisation display
  id to show). **`entity_type` is NOT a reliable signal for the target's role** — e.g. a caregiver
  applying to an organisation requirement logs `entity_type: 'organisation_requirement_applications'`
  with the caregiver as `target_user_id`, and `admin_notes`/`job_applications` entries have the
  same mismatch — always resolve via `target_user_id → users.role`, never via `entity_type`. For
  the **entity itself**, `organisation_requirements`/`organisation_requirement_applications`
  entries resolve to `requirement_number`/`requirement_id` the same two-hop way jobs resolve to
  `admin_job_number`/`patient_job_number`/`job_id` (direct for `organisation_requirements`, one hop via
  `.requirement_id` for `organisation_requirement_applications`) — note the FK column there is
  `requirement_id`, not `job_id` like `job_applications` uses. admin-web's Audit Logs screen
  renders the target's display id (`NUR-`/`PAT-`/`ORG-<n>`) above their name in the Target column,
  and the requirement's `ORG-JOB-<n>` in the (renamed) "Job / Requirement" column — unlike the job
  case, there's no click-to-open dialog for the requirement row yet, since no admin-web dialog
  currently opens an organisation requirement's detail from outside its own list screen.
- **Database:** Supabase PostgreSQL (used as a standard Postgres, no RLS for app tables).
- **Storage:** Supabase Storage with signed URLs (1hr expiry). Files at `{profile_id}/filename.ext`.
- **Realtime:** Supabase Realtime for admin dashboard only. Caregivers use FCM push — as of the
  Admin Push Notifications feature (see its own section below), individual/organisation accounts
  now register an FCM token too, so they can receive an admin-composed push same as caregivers.
- **Email:** Nodemailer + Gmail SMTP (vitacasahealthindia@gmail.com). Plain text only in V1.
- **No OTP:** Phone login has no OTP. Phone verified via office call.
- **Caregiver login:** Phone + 4-digit code, always. The code is set at registration and is required for every login from the first session onward. There is no phone-only login endpoint.
- **There is no separate "Advanced Details" step.** Everything is collected in one registration (`POST /auth/register`): basic info, religion, highest qualification, and terms acceptance, plus documents uploaded via their own endpoints immediately after (selfie and Aadhaar are mandatory; qualification document and up to 3 "other" documents are optional). Religion is required at registration and locked from self-edit afterward; highest_qualification, preferred_cities (optional at registration), preferred_duty_types, min_salary_per_day, min_salary_per_month, and documents all remain editable afterward via the single self-edit endpoint (`PATCH /caregiver/profile`) or document re-upload endpoints.
- **father_name, father_phone, current_address, and notes have been removed from the product entirely** — no longer collected, stored, or displayed anywhere (caregiver-app, admin-web, or the database).
- **Admin-assigned work types, service modes, and salary have been removed from the product entirely**, along with the two admin-notes rate fields (Rate — 24Hrs Live-In, Rate — 12Hrs PG) — no longer collected, stored, or displayed anywhere. `admin_notes` still has `internal_notes` and `availability_remarks`. `WorkType`/`ServiceMode`/`SalaryRanges` are gone too — a job posting is no longer built around a single "work type" category (see "Job/Application Flow" below).
- **Job/Application Flow:** Admin posts a job describing the care receiver's needs, grouped in the admin-web posting/edit form into two clearly labeled sections (the underlying `care_receivers` table/model keeps its original name — only these are UI display labels). **Only `age`/`gender`/`weight_kg` are hard-required on the care receiver** (plus `city`/`area`/`start_date` on the job itself — `area` was previously optional free text, now required; `start_date`, labeled "Preferred Start Date", was previously optional, now required — while the free-text `description` field moved the other way, from required to optional, see below); every other care-receiver field — `feeding_type`, `has_medical_condition`, `toilet_assistance`, `requires_vital_monitoring` — is optional on the form and, left unselected (or submitted empty), is defaulted server-side to a real, explicit value: `feeding_type` → `oral_independent`, `has_medical_condition` → `false`, `toilet_assistance` → `[independent]`, `requires_vital_monitoring` → `false`. These defaults are persisted (not left null), so they show up identically to an explicit selection everywhere — caregiver-app's job card and admin-web's edit-prefill both just render whatever is stored, with no special "defaulted" handling needed. **"About Patient"** (age, gender, weight, feeding, has-medical-condition + conditions, toilet assistance — multi-select, admin can pick more than one: `uses_diapers`/`uses_bed_pan`/`uses_catheter`/`complete_toileting_assistance`/`others`/`independent` — and vital monitoring: Yes/No, if Yes multi-select which vitals: blood pressure/blood sugar/oxygen-SpO₂/temperature/pulse/other — this was previously split into a separate "About Patient Condition" section; that section no longer exists, everything lives under "About Patient" now — `mobility` has since been removed from the product entirely, see the Mobility enum entry below), and **"About Nurse/Caregiver Requirement"** (salary, "Hours Care Needed" — one of exactly 3 fixed shifts, see "Duty Type" below, no separately admin-entered start/end time — Frequency of Care (`daily`/`monthly`, required), "Preferred Start Date" (required), and soft caregiver preferences: language preference is **multi-select** (`languages`, a non-empty array — not a single value), gender and religion are single-select; preferred religion offers `hindu`/`muslim`/`christian` only — **`others` is excluded**, it remains valid for a caregiver's own religion at registration, just not offered as a job preference; preferred religion (and language) stay purely informational tags never used as a filter, but **preferred gender is enforced server-side** — `GET /caregiver/jobs` only returns jobs whose `preferred_gender` is unset (no preference) or matches the requesting caregiver's own `caregiver_profiles.gender`, so a caregiver never sees a job posted for the other gender; this filtering happens in `JobsRepository.listActiveForCaregiver`, not in the caregiver-app UI). Job Location (city, area — both required) is its own section above these two; the free-text `description` field (label shortened to "More details you want to share about patient" — previously required, now optional) sits below them. **This "Job Location"/"About Patient"/"About Nurse/Caregiver Requirement" three-section layout, with Vital Monitoring/description present, describes admin-web's create/edit form as originally built and still describes caregiver-app's own job card labels/fields (caregiver-app was not touched by the later change below) — except Communication, which caregiver-app's job card no longer shows either, now that it's been removed from the product entirely. admin-web's own create/edit UI (`_JobFormDialog`) has since been unified with nursenow-app's field set/order instead — see the "universally applicable" `_JobFormDialog` bullet under "NurseNow" below — dropping Communication/Vital Monitoring/description from admin-web's form entirely and renaming its sections to Patient Details/Care Preferences/Nurse Fee Guidance; `requires_vital_monitoring`/`vital_monitoring_types`/`description` still exist as fields (still shown on caregiver-app's job card, and are still defaulted server-side), admin just no longer has a UI to set them — `communication` was later removed from the product entirely (see its own enum entry above), so unlike these it no longer exists as a field anywhere at all.** A `care_receivers` row is created 1:1 with each job (not an independently reusable/searchable entity yet — a future "Patient" app will eventually supply real care-receiver identity data; this only captures the care-needs description). **Every one of these details is visible to caregivers too** — `GET /caregiver/jobs` joins in the full `care_receiver` (not just `GET /admin/jobs/:id`), and caregiver-app's job card renders it under the same two section labels, so a caregiver sees the full patient/condition/requirement picture directly on the jobs list, no separate detail screen needed. Caregivers **apply** or **reject** (`POST /caregiver/jobs/:id/apply`) — there's no "ask for more details" option. Admin reviews applicants, contacts them outside the app, then **accepts** one via `PATCH /admin/jobs/:jobId/applications/:applicationId` — this is the offer confirmation, not a separate in-app caregiver acceptance step. Accepting closes the job (`status = 'closed'`, no more applications) and sets that caregiver's `verification_status` to `assigned`. Admin can later reject that same accepted application to reopen the job and set the caregiver back to `available`. Other still-`applied` applications on a job are left untouched when one gets accepted — not auto-rejected. Admin can view a job's full details and edit any field (via `PATCH /admin/jobs/:id`, same shape/validation as create) — same job id, existing applications untouched regardless of status (including one with an accepted/assigned applicant). If the job was `closed` when edited, saving the edit also **reposts** it: status flips back to `active` and the "New Job" push re-broadcasts to all caregivers; editing an already-`active` job does not resend that push. **Once accepted, the caregiver can see and contact whoever posted the job** — `GET /caregiver/jobs/assigned` includes `job_poster: { full_name, phone }`, the posting admin's contact info, per job. This is deliberately scoped to that one endpoint only — never on the browse list (`GET /caregiver/jobs`) — since admin contact info is only shared once there's an actual accepted engagement, not to every caregiver browsing jobs. Shown in two places in caregiver-app: always on the MyJobs tab (the durable historical record — one contact card per job), and also on the Profile tab but only while `verification_status` is currently `assigned` (Profile fetches `GET /caregiver/jobs/assigned` itself, gated on that status, so it doesn't keep showing a past job's poster(s) once the caregiver is available again). **A caregiver can be accepted onto more than one job at once** — nothing in the eligibility check (`available`/`assigned` are both apply-eligible) or in `decideApplication` prevents a second acceptance while already `assigned`. `GET /caregiver/jobs/assigned` therefore returns an **array**, not a single job/null — every job the caregiver currently holds an `accepted` or `completed` `job_applications` row for, oldest-decision-first by `updated_at`; this is the durable history the MyJobs tab renders (one card per job), so a completed job stays listed rather than disappearing. Each accepted job in MyJobs gets its own **"Mark Complete"** button, calling `POST /caregiver/jobs/:id/complete` (caregiver-only, no body) — this flips just that one `job_applications` row to a fourth status, `completed` (with a `completed_at` timestamp, mirroring `applied_at`/`accepted_at`/`rejected_at`), and only drops `caregiver_profiles.verification_status` back to `available` once **no other `accepted` applications remain**; if the caregiver still holds another active job, `verification_status` stays `assigned`. `JOB_008` covers every case where completion doesn't apply — never applied to that job, still `applied`, already `rejected`, or already `completed`. The job itself is never reopened by completion (stays `closed`). **The caregiver's own application (`GET /caregiver/jobs`'s `my_application`) carries the real per-transition timeline** (`applied_at`/`accepted_at`/`rejected_at`, each null until that transition happens), not just the bare current `status` — a caregiver's own self-decline and an admin un-accepting them both land on `status = 'rejected'` in the DB, and `decided_by_admin` (derived from `decided_by IS NOT NULL`) is what tells them apart; caregiver-app shows "Declined: <date>" for the former and "Declined by employer: <date>" for the latter, alongside "Applied: <date>" and "Accepted: <date>" (if it happened) — never a bare unqualified "You declined". **Admin-web gets the same timeline, plus who decided it**: each row in `GET /admin/jobs/:id`'s `applications` array carries `applied_at`/`accepted_at`/`rejected_at` and `decided_by_name` (the deciding admin's `full_name`, resolved via a `LEFT JOIN users` on `decided_by` — `null` while `status = 'applied'` or on a caregiver self-decline). The Job Applicants dialog renders this under each applicant as "Applied: <date>", "Accepted: <date> by <admin>", and/or "Declined by <admin>: <date>".
- **Closing an accepted job/requirement is labeled "Close", never "Reject", in caregiver-app's MyJobs** — the button (`_completeJob`/`_completeRequirement` in `my_assignment_screen.dart`), confirmation dialog, and status line ("You closed this job — work completed") were previously labeled "Reject"/"rejected" even though the resulting status is `completed` (work done), which read as though the caregiver had declined the engagement rather than finished it. "Reject" stays the correct label everywhere else a caregiver can land on the real `rejected` status — declining a job outright from the browse list, or withdrawing a still-`applied` (not yet accepted) application (`jobs_screen.dart`'s `_rejectJob`/`_withdrawJob`) — since those genuinely produce `status = 'rejected'`, a different outcome from a post-acceptance close. Same server call as before (`POST /caregiver/jobs/:id/complete`); only the UI wording changed. **The caregiver can always apply again afterward** if the job reopens (unchanged existing behavior — see `assigned → available` in the status-transition notes below). nursenow-app's own `_ApplicantTile` already said "Closed by Caregiver" for this same event before this change — the two apps' terminology is now consistent.
- **Both sides now see the full action timeline (who did what, and exactly when) for a job/requirement, not just the latest transition or a bare status word.** caregiver-app's `ApplicationTimeline` widget (`job_detail_card.dart`, shared between the Jobs browse list and MyJobs — previously private to `jobs_screen.dart` and only shown pre-acceptance) renders every entry newest-first: "Applied by you", "Re-applied by you", "Accepted by employer", "Closed by you" (new — added for the `completed` status this session), "Declined by you"/"Declined by employer" (+ reason). Embedding it in `_AssignedJobCard`/`_AssignedRequirementCard` too means MyJobs now shows this same history, not just a bare "You were accepted"/"You closed this job" line. nursenow-app's `_ApplicantTile` (`jobs_posted_screen.dart`) got the equivalent upgrade — previously showed only the single latest transition's timestamp (via `updated_at`, mislabeled "Closed"/"Rejected" with no "Applied"/"Accepted" line at all); now a `_ApplicantTimeline` sub-widget renders the full history newest-first (same convention as caregiver-app's `ApplicationTimeline`) — "Applied", "Accepted" + `decided_by_name` when set, "Closed by Caregiver", "Rejected by <decided_by_name or 'Caregiver'>" + reason, "Re-applied" — naming exactly who decided (the patient/family themselves, or an admin who intervened via admin-web) rather than a vague "you"/"the employer". This surfaced a real gap in the shared Dart model: `JobApplicationModel` (the admin/patient-facing shape, distinct from the caregiver's own `MyApplicationModel` which already had it) was missing a `completedAt` field even though the backend already returns `completed_at` in every `job_applications` row (`ja.*` in `JobApplicationsRepository.findByJobId`, used by both admin's and the individual's own applications endpoints) — purely a client-side parsing gap, no backend change needed. Organisation's own equivalent screen (`requirements_posted_screen.dart`) was **not** touched — it uses a different, older model (`OrganisationRequirementApplicationModel`) with no timeline at all; left as a known, deliberate scope gap (matching the established "NurseNow individual-specific, not extended to Organisation without an explicit ask" precedent elsewhere in this doc) rather than assumed in-scope.
- **admin-web's Jobs list opens read-only by default, not straight into an editable form.** Tapping a job row (anywhere except its action buttons) opens `JobReadOnlyDetailDialog` — every field as plain text, grouped Patient Details / Care Preferences / Nurse Fee Guidance, in the exact same field set and order as `_JobFormDialog` (see the "universally applicable" bullet under "NurseNow" below — this is what admin actually reviews before approving via Edit or rejecting, so it deliberately shows nothing beyond what the create/edit form itself collects: no Communication, Vital Monitoring, or free-text description row, even for an older job that has non-default values stored for them) — with its own **Edit** button that hands off to the existing `_JobFormDialog` edit flow. The row's own explicit **Edit** `TextButton` still jumps straight into the editable form as a shortcut, unchanged; the read-only view is an additional entry point, not a replacement for it.
- **Job display id and salary:** Every job has a display id shown at the top of the job card/row on admin-web, caregiver-app, and nursenow-app — `ADMIN-JOB-<n>` for an admin-posted job or `PAT-JOB-<n>` for a NurseNow individual/patient-posted job (migration 047), each a dedicated sequence starting at 500, backed by the nullable `jobs.admin_job_number`/`jobs.patient_job_number` columns (exactly one is set per row, mutually exclusive by who posted it — set at INSERT time via `JobsRepository.create`'s `posted_by_role` parameter). **The original single shared `jobs.job_number` column (SERIAL from 1, used for both posters alike before `admin_job_number`/`patient_job_number` existed) has been dropped entirely** — it had already stopped being displayed anywhere once the two newer sequences took over, and was kept for a while afterward only as an internal fallback/audit-log-resolution aid; once every table's data was wiped for a fresh start, that fallback had no remaining legacy rows to be compatible with, so the column (and its owned sequence, `jobs_job_number_seq`, dropped automatically along with it) was removed along with every reference to it — `JobsRepository`/`AuditLogsRepository`/`AdminReportsRepository`/`admin.service.ts` on the backend, `JobModel`/`AuditLogEntry` and admin-web's audit-logs/reports screens on the frontend. `jobDisplayId(JobModel)` (`packages/vitacare_shared/lib/models/job_model.dart`) now throws if neither `adminJobNumber` nor `patientJobNumber` is set, rather than falling back to the removed field — a job matching neither is a data-integrity bug, not a case to silently paper over, since exactly one is always set at INSERT time. The shared helper picks the right prefix so all three Flutter apps render identical text; an analogous `organisationJobDisplayId(OrganisationRequirementModel)` formats an organisation-posted requirement as `ORG-JOB-<n>` (reusing `organisation_requirements.requirement_number`, whose sequence was rebased to start at 500 in the same migration — no new column needed there since that table has only one possible poster type). Admin sets a single required `salary_amount` when posting or editing a job; its unit follows the job's `frequency_of_care` (₹/day for `daily`, ₹/month for `monthly`), and this dynamic unit is shown everywhere the figure appears — admin-web's form label and job list row, and caregiver-app's job card, which shows it highlighted prominently at the top. Every job also carries `posted_at` (starts equal to `created_at`, but is bumped to "now" only when a `closed` job is edited-and-reposted — a plain edit of an already-`active` job leaves it untouched), shown as "Posted: <date>" on caregiver-app's job card. **The caregiver-facing "apply-by" urgency badge this used to also drive (`posted_at + Validation.applyByWindowDays`, "X days left to apply" / "Application window closed") has been removed from the product entirely** — `JobModel.applyByDate`/`daysLeftToApply` (`packages/vitacare_shared`), the `urgencyLabel`/`urgencyColor` helpers and their rendering in `_JobHeaderContent` (`job_detail_card.dart`), the `applyByWindowDaysProvider`/`jobSettingsRepositoryProvider` providers, `JobSettingsRepository` (`lib/caregiver/core/job_settings/`, deleted), and the eager fetch of this setting from `caregiver_bottom_nav.dart`/`login_screen.dart`/`registration_screen.dart` are all gone. **`Validation.applyByWindowDays` itself (shared-constants) was NOT removed** — admin-web's own Jobs filter ("Posted more than __ days ago", a backend-queried `postedMoreThanDaysAgo` filter, unrelated to the removed client-side badge) still uses it as a hint-text suggestion, and the admin "Job Settings" screen (`GET`/`PATCH /job-settings`) that configures the underlying `apply_by_window_days` DB value is untouched — only the caregiver-facing consumption of that value was removed.
- **`jobs.area`/`start_date`/`frequency_of_care`/`salary_amount`/`care_duration` and `caregiver_profiles.religion` are all DB-level `NOT NULL`** — each used to be nullable purely to accommodate rows that predated the field becoming application-required (documented at the time as e.g. "nullable... because admin-posted jobs and every row that predates this column leave it null"); once every table's data was wiped for a fresh start, those legacy-compatibility reasons no longer applied, so each column was tightened with `ALTER TABLE ... SET NOT NULL` and the corresponding backend TypeScript types (`JobRecord`/`CreateJobInput`/`UpdateJobInput` in `jobs.repository.ts`, `CaregiverProfileFullRecord.religion` in `caregiver-profiles.repository.ts`) were narrowed to drop the `| null`. This is safe precisely because every current code path already always supplies these fields (`CreateJobDto`/`UpdateJobInput`/`CreateIndividualRequirementDto` require `area`/`start_date`/`frequency_of_care`/`salary_amount`/`care_duration` unconditionally now — see the Frequency of Care/Salary derivation and Duration Care is Needed sections above — and `RegisterDto.religion` has always been required at registration). The Dart-side `JobModel` fields for these same columns are deliberately left nullable (`String?`) as a defensive superset rather than tightened to match — safe either way, just a looser type — to avoid a much larger, riskier sweep through every UI consumer's null-handling across three apps.
- **Caregiver job search preferences — removed from the product entirely (NurseJobs only).** A caregiver
  could previously set `preferred_cities`, `preferred_duty_types` (backed by a `caregiver_preferred_duty_types`
  junction table), `min_salary_per_day`, and `min_salary_per_month` (both columns on `caregiver_profiles`),
  which dynamically filtered `GET /caregiver/jobs` down to matching jobs. All of this — the whole filtering
  feature, caregiver-app's `JobPreferencesScreen` (reached via a gear icon on the Jobs tab), the self-edit
  endpoint's acceptance of any of these fields, and `preferred_duty_types`/`min_salary_per_day`/
  `min_salary_per_month` themselves (`caregiver_preferred_duty_types` table dropped, the two columns
  dropped, migration 054) — is gone. Every caregiver now sees every active job (still narrowed by a job's
  own `preferred_gender` vs the caregiver's own gender — that's the employer's stated preference, not a
  caregiver "search preference", and was never part of this feature). **`preferred_cities` itself is NOT
  fully removed** — only the caregiver's own ability to set it (registration's Preferred City section and
  self-edit both dropped it; `EditProfileDto`/`RegisterDto` no longer accept it, whitelist-rejects with
  `GEN_001` if sent) and its use in job filtering. `caregiver_preferred_cities` the table, and admin's own
  ability to set it (`PUT /admin/caregivers/:id`) plus admin-web's Caregivers list filter/display, are
  untouched — an admin can still set a caregiver's preferred city, it's just informational now (never used
  to filter what jobs that caregiver sees), and it still shows on nursenow-app's `CaregiverProfileViewScreen`
  (relabeled from "Job Search Preferences" to "Preferred Cities" there, since duty type/salary no longer
  apply) since NurseNow's applicant-review flow is out of NurseJobs' scope.
- **Any caregiver self-edit sends them back to `pending_call` (changed 2026-11-29; was: only phone/Aadhaar).** Changing highest_qualification or phone, or re-uploading Aadhaar/qualification/other documents, calls `markForReReview` (status `pending_call` + `has_pending_edits`) for **every** status — available, unavailable, **assigned** and rejected. **Selfie, age and language edits do NOT trigger it** (age/languages only flag `has_pending_edits`; a selfie changes nothing) — except a `rejected` caregiver, for whom any edit still auto-resubmits. The PIN change is exempt. While `pending_call` the caregiver cannot apply to anything new (`APPLY_ELIGIBLE_STATUSES`) nor receive "new job" pushes. **Jobs/requirements they already applied to or hold stay exactly as they are**: the poster can still accept or reject them. A poster accepting a caregiver who is `pending_call` records the acceptance but leaves her profile status alone (`markAssignedUnlessPendingCall`); completing/un-accepting never flips `pending_call` to `available` (`markAvailable` skips it). Admin approval (`pending_call → available`) does not auto-restore `assigned` for someone who still holds accepted work.
- **Documents are frozen after approval (2026-11-29).** Once a caregiver is `available`, `unavailable` or `assigned`, `POST /caregiver/profile/selfie` and `/profile/documents` (Aadhaar, qualification, other) are refused with `PROFILE_023` (403) — they can add or replace documents only while `pending_call` (waiting for approval, including after an edit sent them back) or `rejected` (to fix what was flagged). The app greys out every Upload/Replace button and shows a "documents are locked — tap Help" note (`_documentsLocked` in `profile_view_screen.dart`). A change after approval has to go through support/admin (the admin upload/override paths are unchanged). The qualification dropdown and phone number remain editable and still send an approved caregiver back to `pending_call`; document re-uploads therefore only trigger review for a pending/rejected caregiver.
- **Caregiver Jobs / MyJobs stay fresh on their own (2026-12).** An admin edit (e.g. a new salary) is saved immediately and is returned by the next `GET /caregiver/jobs` — there is no server cache, and the salary change does not depend on whether anyone applied. The app used to load each tab once on open (pull-to-refresh only), so a caregiver already on the screen saw the old figure. `JobsScreen` and `MyAssignmentScreen` now use the `AutoRefresh` mixin (`lib/caregiver/core/utils/auto_refresh.dart`): a silent reload (no spinner, errors ignored) every 45 s while open and whenever the app returns to the foreground, skipped while a load or apply/close action is in flight. Only applicants (applied/accepted) additionally get the "job updated" push when salary/city/shift etc. change.
- **Admin can Close and Reopen jobs and organisation requirements (2026-12).** Close already existed for jobs (`PATCH /admin/jobs/:id/close`: stops new applications, applicants untouched, waiting ones are told). Added the counterpart **Reopen**: `PATCH /admin/jobs/:id/reopen` (`JobsService.reopenJob`) puts any closed job back to `active` via `activate()` (clears the hidden marker, bumps `posted_at`, "New Job" push, audit `job_updated`); `JOB_037` if it is not closed, `JOB_036` if admin REJECTED it (rejected jobs are approved through Edit). Organisation requirements got both: `PATCH /admin/organisation-requirements/:id/close` (same effect as the organisation's own cancel; `JOB_015` if rejected) and `/reopen` (`JOB_037`/`JOB_036`, "New Organisation Opening" push). admin-web: **Close** on an active row and **Reopen** (green) on a closed, non-rejected row, with confirmations, hidden for `read_only_admin` (the API refuses their writes anyway). A reopened job returns to caregivers' Find Jobs as "live again" (see below).
- **A job that goes live AGAIN returns to the caregiver's Find Jobs (2026-12).** Find Jobs used to list only never-touched postings; anything she had declined ("not interested"), been rejected from or closed duty on sat under MyJobs → Past (with a "Reapply" button) even once the job reopened. Now `isLiveAgain` (`lib/caregiver/features/jobs/utils/live_again.dart`) decides, for a rejected/closed-duty application on a posting that is live right now: it is back on Find Jobs when (a) she had been accepted and it ended (she closed duty, or the family un-accepted her — the job was reopened then), or (b) the job's `posted_at` is later than her last action on it (it was reposted: patient unhid it, admin approved/reposted it). A job she declined or was rejected from that has simply STAYED live is not "again" and remains under Past (its Reapply button still works). Past excludes whatever Find Jobs now shows. Applies to jobs and organisation requirements. Note `posted_at` is bumped by `activate()`/repost but NOT by `reopen()`, hence rule (a).
- **The patient's card shows the salary saved on the job (2026-12).** `_RequirementCardState._loadRateCards` used to overwrite the card's salary with the Rate Card suggestion on every open, so a salary an admin set in admin-web never reached the patient (they saw the suggestion instead). Now the saved `salary_amount` always wins: the Rate Card only fills an EMPTY field, and a salary that equals the suggestion stays re-derivable when the patient changes care needs (`_lastAutoSuggestedSalary`). `JobsPostedScreen` also uses `AutoRefresh` (silent reload every 45 s / on resume) and the card follows a changed saved salary via `didUpdateWidget`, so an admin's edit appears without leaving the screen. **Raising rule:** a saved salary that is NOT the Rate Card's own suggestion (e.g. an admin set it) becomes a *floor* (`_customSalaryFloor`, `_classifySavedSalary`): when the patient changes toilet assistance / feeding / medical condition / duration so the suggested rate is HIGHER (first number in the text, `_salaryAmount`), the card shows the higher suggestion; when the needs drop again it returns to the floor — never below what the admin set. If the care duration changes the unit (per day vs per month) the floor no longer applies and the suggestion is used. A saved salary that equals the suggestion is the system's own and is re-derived up and down as before. Other fields on the card are still filled once; only the salary follows live changes.
- **Caregivers cannot edit their own full_name or gender.** Both are locked from self-edit past registration — only admins can change them (via the admin edit endpoint). **Religion** follows the same rule: set once at registration, it's locked from the self-edit endpoint (`PATCH /caregiver/profile`) — only admins can change it from that point on. Every other field remains caregiver-editable via self-edit.
- **Force-upgrade:** admin-web has an "App Versions" screen (any admin, not just super_admin) where an admin sets a `min_version` (and optional `store_url`/`update_message`) per platform (`android`/`ios`) in the `app_min_versions` table — **one row per platform**, full stop (two rows total). The single JustHeal binary (`apps/justheal-app`, covering both the caregiver and patient/hospital flows — see "Merged into one binary with NurseJobs" below) checks `GET /app-versions/check?platform=&version=` (public, no auth) once on every cold launch, via the host's own `AppVersionRepository.checkForUpdate()` (`lib/patient_hospital/core/version/`) — and if its own build (`PackageInfo.version`) is below `min_version`, shows a full-screen, non-dismissible `UpdateRequiredScreen` with the admin's `update_message` (or a generic default) and an "Update Now" button linking to `store_url`; nothing else in the app loads until the user updates. Platform is determined via `defaultTargetPlatform` (not `dart:io Platform`, which doesn't compile for the web dev target this app is also tested against) — anything other than iOS is treated as `android`. The version check is deliberately **fail-open**: any error (network down, backend unreachable, malformed response) is caught and treated as "no update needed," since a broken check must never be able to lock every user out. admin-web itself has no equivalent gate — it's a web app that just needs a browser reload to pick up a new deploy (see Firebase Hosting cache note), not a store-distributed binary.
  **Who it applies to (migration 099 — written and validated in a rolled-back transaction, NOT yet applied; apply it BEFORE deploying this backend):** each platform row now has an
  audience — `audience_mode` `all` (everyone; the default, so nothing changes until an admin picks otherwise) or `selected`, with `audience_categories` (`individual` = patients/families,
  `caregiver`, and the organisation types `hospital`/`rehab`/`clinic`/`agency` — constants `AppVersionAudienceCategory`/`AppVersionAudienceMode` in both shared packages) and/or
  `audience_user_ids` (specific accounts); categories and accounts add up (either is enough). admin-web's Settings → App Versions edit dialog has a "Who must update" control
  (Everyone / Selected only → category chips + an "Add account" picker backed by `GET /admin/accounts/search`, which is blocked for `read_only_admin` like the rest of Settings); the card shows
  "Applies to: …". `PATCH /admin/app-versions/:platform` takes `audience_mode`/`audience_categories`/`audience_user_ids` (omitting `audience_mode` leaves the audience untouched, so an
  older admin-web cannot reset it; `selected` needs at least one category or account and every account must exist, else `GEN_001`); audit-logged before/after.
  **How a selected audience is enforced** — the launch check is public and happens before anyone is known, so: `GET /app-versions/check` now uses `OptionalJwtAuthGuard` and, when the
  caller sends a valid token, `AppConfigService.checkVersion` works out its category (`AppMinVersionsRepository.categoryOfUser`) and returns `update_required` only if the caller is in the
  audience; an **anonymous caller is never blocked by a selected audience** (only by an `all` one). To close that gap the app's `VersionGate` (`patient_hospital/app/version_gate.dart`, in
  `MaterialApp.builder` above everything) **re-runs the check every time either session becomes signed in** (login, registration, or a restored session) through that session's own API client
  (host client for patient/organisation, caregiver client for caregivers — each attaches its own token), and covers the app with the undismissable `UpdateRequiredScreen` when it says so.
  **Choosing only categories and no specific accounts binds EVERY account in those categories** (e.g. only "Agencies" = every agency account; the accounts list is an extra on top, never a requirement). Fail-open like the launch check; only the newest answer counts; a status refresh while already signed in does not re-check. A minimum set for selected people therefore bites at the
  next sign-in/launch, not on a screen they already have open.
  **History**: this briefly carried an `app` dimension (`nursejobs`/`nursenow`, migration 068) so NurseJobs and NurseNow could be force-upgraded independently, back when they shipped as two separate binaries each with their own version number. Once they merged into the single JustHeal binary, that independence became fictional — there's only one real installed app version to check, and only the host's own splash screen actually ran the check post-merge (the ported caregiver flow's own copy of the same check, in `lib/caregiver/core/version/`, became unreachable dead code — nothing navigates to its route anymore, see below). **Migration 074 collapsed both `app_min_versions` and `app_maintenance` back to platform-only / a single global row** and deleted the now-pointless caregiver-side copies of these two repositories; admin-web's "App Versions" and "Maintenance Mode" settings tabs each show one control (per platform, and one overall, respectively) instead of two independent NurseJobs/NurseNow sections.
- **Maintenance Mode:** admin-web's "Maintenance Mode" settings tab lets an admin take the whole JustHeal app down with a custom message, via a **singleton** `app_maintenance` row (`id` fixed to 1, same convention as `rate_card`/`scope_of_work`/`duty_requirements`). Checked by the host's own `AppMaintenanceRepository.checkForMaintenance()` (`GET /app-maintenance/check`, public, no params) alongside the version check on every cold launch — same fail-open contract. Also collapsed from a per-app design by migration 074 (see "Force-upgrade" above) — there is no longer a way to take down just the caregiver or just the patient/hospital side; enabling it blocks everyone, since they're one binary now.
- **Login Settings (OTP mode) is the one exception that stayed per-app** (`otp_auth_settings`, keyed by `nursejobs`/`nursenow`) — unlike Force-upgrade/Maintenance, this is a genuine product choice (PIN vs OTP) that can still legitimately differ between the caregiver and patient/hospital screens even inside one binary, so migration 074 left it untouched. The subtlety: it can no longer be fetched once at a shared cold-launch splash the way it used to be, since the merge means only ONE splash screen (the host's own, `lib/patient_hospital/.../splash_screen.dart`) is a real entry point — the ported caregiver splash (`lib/caregiver/features/auth/screens/splash_screen.dart`, registered at the bare `/caregiver` route) is unreachable; nothing navigates to it (`/caregiver/register` and `/caregiver/login` are reached directly from the host's own screens). So each app's `otpModeProvider` is set independently, by whichever of its own screens actually needs it: the host's splash fetches `nursenow`'s setting for its own login/registration screens, while caregiver's own `registration_screen.dart` and `login_screen.dart` each fetch `nursejobs`'s setting themselves in their own `initState` (rather than depending on the now-unreachable caregiver splash to have done it first). Getting this wrong would be a real outage, not just a display bug: the backend's `AuthService.resolveCredential` enforces OTP mode server-side regardless of what the client sends (`AUTH_010` if a PIN is sent while OTP is required) — if a caregiver-facing screen didn't know OTP mode was on, it would keep showing the PIN field while the backend keeps rejecting it, with no way for a user to self-recover.

## NurseNow (Patient/Family + Hospital/Rehab) — published as JustHeal

**Naming (2026-10):** this app/codebase is still referred to as "NurseNow" throughout this
doc and in Dart code (package name `nursenow_app`, class names like `NurseNowApp`/
`NurseNowBottomNav`) — that internal name was never changed. What *did* change is the
public identity: the app is published to the app stores as **JustHeal** (Android
`applicationId`/iOS bundle id `in.vitacasahealth.justheal`, `MaterialApp.title` and every
on-screen brand string), and — per the next paragraph — it is no longer a standalone
binary. The company/legal entity remains **VitaCasaHealth Services**, deliberately distinct
from the consumer-facing app name.

**Merged into one binary with NurseJobs (2026-10):** `apps/justheal-app` is the **host
app** for a single published binary that also contains NurseJobs' entire caregiver flow,
ported into `apps/justheal-app/lib/caregiver/` (own `core/`, own route table, every route
prefixed `/caregiver/...` to avoid colliding with this app's own `/login`, `/register`,
`/profile`, etc. — see the "caregiver-app" mentions elsewhere in this doc for why the two
flows stay internally separate rather than being redesigned into one UX). A caregiver
reaches that flow via a **"Caregivers Registration"** button in the top-right of this app's
`LoginScreen`, which pushes `/caregiver/register`. The app's own non-caregiver code
(individual/organisation) lives in `apps/justheal-app/lib/patient_hospital/`, sitting
alongside `lib/caregiver/` — the two trees stay internally separate on disk as well as in
routing. **The old standalone `apps/caregiver-app`** (kept in place, unpublished, as the
source of truth for the ported code until the merged flow was fully verified) **has since
been deleted** — the merge was verified end-to-end (unit/widget tests, live Chrome
smoke-testing of registration/login/the unified-login fallback) and the directory was a
pure duplicate at that point, so it was removed rather than left to drift out of sync.

A separate companion app, **NurseNow**, lets patients/families and
hospitals/rehabs/clinics post care requirements and get matched against the same caregiver
pool NurseJobs already serves, sharing the same backend (`apps/api`) and Postgres DB.
**Both account types are now built:
Individual (patient/family), covered first below, and Organisation (hospital/rehab/clinic),
covered in its own subsection further down.** Organisation was deliberately built on
brand-new dedicated tables/codepath rather than reusing `jobs`/`care_receivers` — a
fundamentally different posting shape (no `care_receiver`, a "type of nurse" enum instead of
a qualification enum, accommodation/food/special-skills fields, many simultaneous postings
per org, no per-requirement city/area since it's inherited from the org's own registered
location) that didn't fit the Individual/admin jobs-table model.

### Individual (Patient/Family)

- **Individual accounts reuse the existing `jobs`/`care_receivers`/`job_applications` tables and
  the existing caregiver-app browse-and-apply flow.** A patient/family's approved requirement is
  a real row in `jobs` (`posted_by` = the individual's `user_id`, no role restriction there).
  Caregivers see and apply to it via the exact same `GET /caregiver/jobs` /
  `POST /caregiver/jobs/:id/apply` endpoints used for admin-posted jobs — no caregiver-app
  changes were needed. Matching reuses the same `caregiver_profiles.verification_status` state
  machine (acceptance flips a caregiver to `assigned`), identical to any other job.
- **Auth:** `individual` is a new `users.role` value, authenticating exactly like a caregiver —
  phone + 4-digit PIN (bcrypt `code_hash`), non-expiring JWT (no `exp` claim, same as
  caregiver-app). `POST /auth/register/individual` (`phone`, `code`) creates the `users` row plus
  a 1:1 `individual_profiles` row; `POST /auth/login/code` is shared with caregiver login
  (role-generalized check). No account-level admin approval gate — an individual can post a
  requirement immediately after registering. **`full_name` is no longer collected on the
  registration form at all** (`RegisterIndividualDto.full_name` is optional; the JustHeal
  registration screen's Individual branch has no name field — only Organisation still has one,
  labeled "Contact person name") — `AuthService.registerIndividual` defaults `users.full_name` to
  the phone number itself when omitted, so `users.full_name` stays `NOT NULL` with no schema
  change, and every existing display spot (admin-web's Patients/Family list/search, the job-poster
  contact card shown to an accepted caregiver, audit logs, etc.) still has something identifiable
  to show rather than a blank. The individual's own Profile screen already has a self-edit "Full
  Name" field (`updateName`, pre-existing, unaffected by this change) — an individual can still set
  a real name anytime after registering, it's just no longer required up front. **That phone-number
  default is superseded the moment the account posts (or edits) its one requirement**: since Care
  Receiver's own `patient_name` is mandatory (see "Patient's Name" below) and the Individual account
  IS the patient/family in the common case, `IndividualService.createRequirement`/`editRequirement`
  both sync `users.full_name` to the submitted `care_receiver.patient_name` in the same transaction
  as the care-receiver write — so the account's profile name (and every display spot that reads it:
  admin-web's Patients/Family list, the job-poster contact card, audit logs) shows the real patient
  name, not the bare phone number, as soon as the patient's name is known. This resyncs on every
  edit too, not just at creation — if the patient later corrects the name on the card, the profile
  name follows it. A deliberate, separate name set via the Profile screen's own self-edit field gets
  overwritten the next time the requirement is saved; this was a conscious choice (the two names are
  kept in lockstep, not independently tracked) rather than an oversight.
- **Registration IS posting, for Individual accounts.** The old standalone "Post a Requirement"
  screen (`PostRequirementScreen`) has been deleted entirely — every field it used to collect
  (About Patient / Care Preferences / the Salary guidance bar / the derived-tier line) is now
  merged directly into `RegistrationScreen`'s Individual branch (Organisation's own registration
  fields — contact name, org name/type/city/area — are untouched; Organisation still posts
  separately via its own `PostOrganisationRequirementScreen`, unaffected). The Terms & Conditions
  checkbox sits at the very bottom of the form, after every requirement field, right above the
  submit button — which reads **"Post Requirement"** for Individual (still "Register" for
  Organisation). Submitting calls `POST /auth/register/individual` followed immediately by
  `POST /individual/requirements` in the same action — registering the account and creating its
  one requirement together. **Since a phone number can only ever register once** (`AUTH_001`/
  `AUTH_016`), this means an individual can post **at most one requirement in the lifetime of that
  phone number** — there is no "post a new one later" entry point anywhere else in the app:
  `JobsPostedScreen` no longer has a "Post a Requirement" CTA (not even once the one requirement
  closes/is rejected — the old "no live requirement" gating that allowed reposting is gone), and
  its per-card "More options" menu dropped "Post Similar Requirement" (now just Edit/Cancel,
  2 actions instead of 3). `EditRequirementScreen` is untouched — editing the one requirement
  already posted is not the same as posting a new one, and remains available at any point in its
  lifecycle exactly as before. If `POST /individual/requirements` fails right after a successful
  registration (e.g. a transient network error), the user is left on the registration screen with
  the error shown and can simply tap "Post Requirement" again — `RegistrationScreen._submit()`
  checks `sessionProvider` first and skips straight to the create-requirement call if the account
  is already authenticated, rather than attempting to re-register (which would just 409).
- **Patients are no longer asked for a start date** (registration and the requirement card). `start_date` is optional on `POST /individual/requirements` and
  `PATCH .../:jobId`: create stores today's date as a placeholder (the column is NOT NULL), edit keeps the stored date, and an older app that still sends one is honoured.
  Duty-start reminders skip patient-posted jobs (their date is not real); admin-posted jobs keep them. The caregiver job card no longer shows a start date either.
- **Posting flow:** `POST /individual/requirements` takes the same shape as admin's job-posting
  form (About Patient + city/area/duty_type/start_date/languages/preferred_gender/
  preferred_religion), created with `status: 'pending_review'` (admin still reviews for
  legitimacy before it goes live). It also collects `care_duration` ("Duration Care is Needed" —
  `few_days`/`few_weeks`/`few_months`/`long_term`, see "Care Duration" below), shown right below
  "Preferred Start Date" in nursenow-app's Post/Edit Requirement forms and in
  `JobsPostedScreen`'s read-only detail — required, like every other hard-required field on this
  form. **`frequency_of_care` and `salary_amount` are no longer admin-set on approval — they're
  client-derived and included in the POST body from the moment of creation**, and freely
  overwritable on every subsequent edit; there is no `pending_review`-gated waiting period for
  pricing at all any more (the old `JOB_013` error code, which used to block setting them before
  admin's first approval, was removed as unused once the gate was removed). `frequency_of_care`
  is derived from `care_duration` via `frequencyForCareDuration()` (few days/weeks → `daily`, few
  months/long term → `monthly`, `packages/vitacare_shared/lib/models/rate_suggestion.dart`) and
  rendered as a read-only `InputDecorator`, never a manual dropdown, anywhere a job/requirement is
  created or edited. `salary_amount` is pre-filled from the public Rate Card's suggested figure
  for the tier derived by `deriveCareTier()` (see "Scope of Work" above) and that same frequency,
  via `suggestedRate()` in the same file — but stays a normal free-text field the patient (or
  admin) can always type over. Both nursenow-app's `PostRequirementScreen`/`EditRequirementScreen`
  reactively recompute the suggestion as Toilet Assistance/Feeding Type/Medical Condition/Duration
  Care is Needed change (`_refreshSuggestedSalary()`, guarded so it never overwrites something the
  patient already typed — only refills while the field is still empty or still holds the system's
  own last suggestion), fetching the Rate Card once via `_loadRateCards()` in `initState`.
  `EditRequirementScreen` additionally has to handle the case where Salary is pre-filled from the
  requirement's *existing* `salary_amount` before the Rate Card fetch resolves: `_loadRateCards()`
  unconditionally overwrites with the first resolved suggestion regardless of what's already in
  the field (mirroring what happens when the requirement is first created), while
  `_refreshSuggestedSalary()` is the guarded version used for every later reactive recomputation —
  getting this backwards (a single guarded refresh from `initState`) incorrectly treats the
  pre-existing salary as patient-protected and never applies the fresh suggestion. **An Individual
  account may have at most one "live" requirement at a time**, where "live" includes a
  not-yet-approved `pending_review` one — enforced server-side (`JOB_009`) via
  `JobsRepository.findLiveByPostedBy`. Admin's own approval is now just a legitimacy review — the
  same `PATCH /admin/jobs/:id` edit dialog transitions `pending_review → active` and stamps
  `posted_at` (reusing the repost/push-broadcast path that already reactivates a `closed` job on
  edit) without touching pricing, since the individual already set it. Admin can instead **reject**
  a `pending_review` job via `PATCH /admin/jobs/:id/reject` (`{ reason }`, admin/super_admin only)
  — sets `status: 'closed'` and `jobs.rejection_reason`, visible to the individual on their own
  requirement view; only valid from `pending_review` (`JOB_011` otherwise).
- **Individual-side endpoints** (`@Roles(UserRole.INDIVIDUAL)`, `src/individual/`):
  `GET /individual/me`, `POST /individual/requirements`, `GET /individual/requirements`,
  `GET /individual/requirements/:id/applications`,
  `GET /individual/requirements/:jobId/applications/:applicationId/profile` (an applicant's full
  profile — ownership-checked both ways, the job must be this individual's own AND the
  application must actually belong to it — delegates to
  `CaregiverService.getApplicantProfile(profileId)`, which returns the caregiver's complete
  profile: email, signed Aadhaar/qualification/other-document URLs, and job-search preferences
  are all included, same as the caregiver's own self-view. An individual/organisation reviewing
  a caregiver who applied is meant to see their full details, including identity documents, before
  deciding. Exact same JSON shape as `GET /caregiver/profile`, so nursenow-app parses either one
  with the same `CaregiverProfileModel`.),
  `PATCH /individual/requirements/:jobId/applications/:applicationId` (accept/reject an
  applicant — ownership-checked, then delegates to the same `JobsService.decideApplication` admin
  uses), `PATCH /individual/profile/phone` / `PATCH /individual/profile/code` (self-service phone
  and 4-digit PIN change, reusing caregiver's `UpdatePhoneDto`/`UpdateCodeDto` — no re-review
  logic, since an individual account has no verification pipeline to send back for review).
  **Viewing a candidate's profile is scoped to the single candidate currently under forced
  one-at-a-time review** (`_ReviewingApplicantTile`'s "View Profile" button in
  `JobsPostedScreen` — see the applicant-review flow described further below); already-decided
  candidates in the read-only history below it don't get a profile link. "View Profile" (both
  here and on Organisation's equivalent) pushes `nursenow-app`'s shared
  `CaregiverProfileViewScreen` (`lib/features/caregiver_profile/`) — a read-only page showing the
  caregiver's full profile (photo, name, a "VitaCare-verified" badge if `available`/`assigned`,
  phone, email, age, gender, qualification, religion, languages as chips, Aadhaar/qualification/
  other-document links each opened via `url_launcher`, and job-search preferences — preferred
  cities, hours-care-needed, min. salary — when set), matching everything
  `CaregiverService.getApplicantProfile` sends over the wire.
  `GET /individual/requirements` returns the account's full requirement history (not just the
  current one), each with its `care_receiver` joined in, so a past requirement's full detail and
  its applicants (including who was accepted) stay visible after it closes — not just while live.
  **nursenow-app has a 2-tab bottom nav for Organisation and a 3-tab one for Individual**
  (`NurseNowBottomNav`, mirroring NurseJobs' `CaregiverBottomNav`): **Profile** (`/profile` —
  identity, phone/PIN self-edit, Logout, shared route for both account types) and, Individual only,
  **Messages** (`/messages` — `MessagesScreen`, see below) in between, then **Requirement Posted**
  (`/home` — `JobsPostedScreen`'s AppBar title and bottom-nav label, both renamed from "Jobs
  Posted"/"Jobs Posted" — the class/file name itself is unchanged — reflecting that there is now
  only ever one requirement, never a plural list of separately-posted jobs; the full requirement
  history described above, each card showing the full About Patient / About Nurse-Caregiver
  Requirement detail inline, an always-visible applicants list once a requirement leaves
  `pending_review` [so an accepted caregiver's name/phone stay visible after the job closes].
  **No "Post a Requirement" CTA** — posting only ever happens once, as part of registration itself
  (see "Registration IS posting" above), so this screen's history list holds exactly one
  requirement per account, full stop. **No "Show Closed/Cancelled Requirements" toggle either** —
  that only ever made sense when an account could accumulate multiple past postings; now every
  requirement in history (0 or 1 in practice) is shown directly. A cancelled requirement is not a
  dead end: it can be made live again at any time (see "Job lifecycle for a patient/family" below — **"Make it live again"**, which replaced "Make Active Again").
- **`JobsPostedScreen`'s requirement card is the only place a requirement is ever edited — every
  field is always shown, pre-filled, and directly editable right there.** The old "Show Full
  Details" collapse/expand toggle and the separate, full-screen `EditRequirementScreen` (reached
  via a now-deleted "Edit the Job" menu action) are both gone — deleted entirely, not just hidden.
  `_RequirementCardState` carries the same field set/validation/Rate-Card-salary-suggestion logic
  `EditRequirementScreen` used to (ported verbatim: `SectionBox`-grouped "Patient Details"/"Care
  Preferences", the amber Salary block with its derived-tier line, the same mandatory-field
  highlight-and-scroll), initialized from the requirement in `initState`/`_populateFromRequirement`
  and submitted via the same `IndividualRepository.editRequirement` call. **Editing is never
  locked, even once a candidate has applied/been accepted** — `IndividualService.editRequirement`'s
  old `JOB_014` check (block editing while there's an active application) was removed on explicit
  request; Organisation's own `editRequirement` (`OrganisationRequirementsService`) still enforces
  its own separate `JOB_014` lock, this relaxation is Individual-specific. Instead: **tapping Save
  while an active (applied/accepted) application exists shows a confirmation dialog first**
  ("Modify this requirement? ... We recommend discussing any changes with the candidates directly
  before saving.", `_confirmModifyWithActiveApplicants` — only shown once the edit is otherwise
  valid, and only for an active application, not a rejected/completed one) — saving only proceeds
  if confirmed. **Save/discard controls are a tick/cross `IconButton` pair shown inline, right next
  to whichever field was actually touched** (as each field's own `suffixIcon`, or alongside its
  label for the two fields with no `InputDecoration` — Medical Condition's chips, Preferred Start
  Date's button) — not one consolidated pair at the bottom of the card, which on a form this long
  landed below the fold and wasn't visible without scrolling. Each field has its own dirty getter
  (`_isAgeDirty`/`_isGenderDirty`/etc., each comparing just that field against
  `widget.requirement`/its `care_receiver`, set-based for the multi-value ones) and its own revert
  method (`_revertAge`/etc., resetting only that field) — `_fieldControls(fieldName, dirty,
  onRevert)` renders the pair (`Key('$fieldName-save')`/`Key('$fieldName-discard')`) only when that
  one field differs from what's saved. **Every field's tick runs the exact same action** — there's
  no partial-field save endpoint, so whichever tick is tapped re-runs the full mandatory-field
  validation, then the active-application confirmation if applicable, then saves the form's entire
  current state (every pending edit across every field at once) via one `editRequirement` call;
  each field's own cross only reverts that one field, leaving any other still-pending edits
  untouched. No form-wide "discard everything" action exists any more. The per-card "More options" menu
  dropped its "Edit the Job" action entirely, now offering only Cancel and Make it live again (see
  above). **Unlike every other field in this card, Salary is deliberately read-only — never a
  text field, no tick/cross controls of its own, on either this card or the registration form's
  own salary bar (`_buildSalaryBar()` in `registration_screen.dart`, "Registration IS posting"
  above)** — this was explicitly confirmed on request after a brief detour where both were made
  editable to work around a real bug (see below), then reverted: a human never types a salary
  figure directly, it only ever changes automatically, purely derived from the Rate Card
  suggestion for the current tier/frequency and re-derived live as Toilet Assistance/Feeding
  Type/Medical Condition/Duration Care is Needed change. A fixed guidance line sits above it —
  "This is just a guidance, you must discuss it directly with caregivers. Fees are paid directly
  to the Nurse/Caregivers." — and the derived-tier line (tap the tier name for the Scope of Work
  popup) sits below it. Still what gets submitted as `salary_amount` on Save, and still mandatory
  (`_isSalaryValid`) for the highlight-and-scroll validation, just with no `FocusNode`/dirty-state
  of its own (there's no field to focus or revert on a `Text` widget).
  **The real bug this surfaced**: if the Rate Card fetch failed, or no suggestion matched the
  derived tier/frequency, the field stayed permanently empty forever with no way to proceed —
  silently blocking every save, with nothing on screen explaining why. The fix is NOT making the
  field editable — it's the `ConnectivityBanner` reachability probe (see its own section above),
  which now warns the patient up front whenever the backend is actually unreachable, before they
  ever reach this dead end. A genuinely missing Rate Card row for some tier/frequency combination
  remains an admin content gap to fix in `/rate-card`, not something the patient should patch
  over by typing an arbitrary number in themselves.
- **Messages** (`/messages` — `MessagesScreen`, Individual-only) is a purely **client-computed**
  tab — no new backend endpoint, no persistence, no read/unread state. It re-fetches the account's
  own requirements via the same `GET /individual/requirements` call `JobsPostedScreen` makes, then
  runs each one through `messagesForRequirement(JobModel)`
  (`features/individual/data/requirement_messages.dart`), which returns a `List<String>` of every
  tip that currently applies — always reflecting whatever the requirement's current status/care
  needs are right now, recomputed fresh on every load, nothing dismissible or marked-seen. Returns
  nothing at all once the requirement is no longer live (`pending_review`/`active` — the same
  `isLive` concept `JobsPostedScreen`/`JOB_009` use elsewhere). While live, up to 4 messages apply,
  always in this fixed order (not a real timeline — none of these are one-off events with their
  own timestamp):
  1. "You can edit this job and change salary. Typically it takes 3 to 5 days for caregivers to
     reach out. If urgent, do not hesitate to click on the red button at the top of the app for
     help." (the "red button" is the existing `WhatsAppHelpButton`, styled `AppColors.error`) —
     always shown while live.
  2. "Based on the patient's condition we see you need `<tier>`..." — only once the requirement
     has a `care_receiver` (always true once actually posted; a defensive `null`-check purely for
     robustness). The tier names `deriveCareTier(careReceiver)` derives (`CareTier.displayNames`),
     the same derivation `ScopeOfWorkButton`/the Post/Edit form's own clickable tier line use —
     points the patient at the Rate Card and Scope of Work features for that tier.
  3. "You can post one requirement at a time…" — a static explainer of the one-live-requirement
     rule (`JOB_009`) and that cancelling is always available, shown while live regardless of any
     other field.
  4. "If you are not getting applicants, consider widening your scope…" (monthly/long-term,
     religion, and caregiver-gender preference) — shown unconditionally while live, **not**
     gated on the requirement's actual current preferences or how long it's been posted; "everyday
     there should be a message if a job is live" was interpreted as "keeps appearing every day the
     job stays live" given the deliberately-computed-not-persisted architecture (see below), not a
     literal once-per-calendar-day dedup, which would need state to track.

  **Before the account has ever posted a requirement at all** (not merely "no *live* one right
  now"), `welcomeMessages(List<JobModel>)` (same file) supplies a 2-message first-time
  welcome/orientation instead — explains what each of the 3 tabs is for, then prompts posting a
  first requirement via Jobs Posted. Same non-persisted, non-dismissible architecture as
  `messagesForRequirement`: it needs no "already seen" flag because posting a first requirement is
  itself a real, permanent state change (`requirements.isNotEmpty`) — the welcome message simply
  stops applying forever at that point, nothing to track. `MessagesScreen.build()` just prepends
  `welcomeMessages(_requirements)` to the per-requirement list; each function independently
  returns empty in the other's domain, so there's no special-casing needed to combine them.

  This was a deliberate architecture choice on request: **computed live from data already fetched,
  no backend changes** — the simpler of two options considered, the other being a real
  backend-tracked message table with read/unread state and permanent history; that was explicitly
  turned down in favor of this one. `NurseNowBottomNav`'s tab-index mapping is **different per
  account type** — Individual is `[Profile, Messages, Jobs Posted]` (0/1/2), Organisation stays
  `[Profile, Requirements]` (0/1) — every screen's own `bottomNavigationBar` passes its own fixed
  `currentIndex` matching its position in whichever list applies to its account type.
- **Applicant review is a free list — every candidate's profile and phone number stay visible,
  regardless of who rejected whom, and a previously-rejected candidate can always be reconsidered.**
  The patient/family sees the total count up front ("N candidates applied in total") plus every
  applicant, whichever status they're in (`applied`/`accepted`/`rejected`/`completed`) — nothing is
  hidden or dropped from view once decided, including a candidate this account itself rejected, one
  the caregiver self-withdrew from (`rejected` with `decided_by IS NULL`), or one whose engagement
  the caregiver marked complete. **(SUPERSEDED: several candidates can now be `accepted` on one job — the one-at-a-time rule below, `JOB_016`, was removed; see "Several accepted caregivers per job" further down.)** **Only one candidate can be `accepted` at a time** —
  `JobsService.decideApplication` enforces this server-side (`JOB_016`, `apps/api/src/jobs/
  jobs.service.ts`, via `JobApplicationsRepository.findAcceptedForJob`) by blocking an accept on
  any application other than the currently-accepted one; while someone is accepted, every other
  candidate (including a previously-rejected one) loses its Accept action but keeps View Profile.
  Rejecting (undoing) the current acceptance reopens the job and frees the slot, at which point any
  other candidate — including one already `rejected` — can be accepted ("Accept Anyway" in
  nursenow-app's UI, `_ApplicantTile` in `jobs_posted_screen.dart`). This same accept-from-rejected
  path is also how a candidate the caregiver self-withdrew from can be accepted after all. **The
  same "Accept Anyway" action also works on a `completed` application** — a caregiver who closed
  this job themselves (`POST /caregiver/jobs/:id/complete`, see "Closing an accepted job" above)
  can be re-engaged by the same patient/family: `completeJob` already reopens the job to `active`
  server-side, so `decideApplication`'s accept path just needed a 3rd eligibility case
  (`isAcceptFromCompleted`, alongside the existing `isAcceptFromApplied`/`isAcceptFromRejected`) to
  allow it — no other side effect differs from a fresh accept (closes the job again, sets the
  caregiver back to `assigned`). `_ApplicantTile` shows "Accept Anyway" (not plain "Accept") for
  this case too (`_isRejected || _isCompleted`), and `canAccept` no longer excludes a `completed`
  application the way it originally did (that exclusion was a deliberate initial design choice,
  later reversed on explicit request). The `JOB_016` guard lives in the shared `decideApplication`
  method, so it applies equally if admin's own accept-an-applicant flow is ever used the same way.
  **Rejecting an applicant requires a
  reason** — `job_applications.decline_reason` (added by
  migration 040), enforced server-side by `IndividualService.decideMyApplication` (`JOB_012` if
  missing/blank) rather than in the shared `DecideApplicationDto`/`JobsService.decideApplication`,
  so admin's own reject-an-applicant flow (admin-web) stays reason-optional — this rule is
  NurseNow-individual-specific, not a change to the admin flow. `DecideApplicationDto.reason` is
  optional at the DTO level for exactly that reason; nursenow-app's reject dialog keeps its own
  Confirm button disabled until non-empty text is entered, so the mandatory-reason rule is also
  enforced client-side before the request is even made.
- **Agreed salary + start date after accepting (patients only, migration 091).** Right after a patient/family accepts a
  caregiver (which closes the job), nursenow-app's `JobsPostedScreen._accept` opens `showAgreementDialog` (a "Confirm salary and
  start date" popup with the care-staff-not-house-maids message and exactly 2 fields, Agreed Salary and Start date). Saving calls
  `PUT /individual/requirements/:jobId/applications/:applicationId/agreement` (`SetAgreementDto`: integer rupees 1-1,000,000 + a
  YYYY-MM-DD date; `IndividualService.setAgreement`), stored on `job_applications.agreed_salary/agreed_start_date/agreed_at`. The
  **salary unit is the patient's choice**: a Per day / Per month selector on the Salary field (`agreed_salary_unit` `daily`/`monthly`,
  migration 092), preselected from the job's `frequency_of_care`; an older app build that omits it gets the job's frequency, and a
  row without a unit shows the job's frequency too. Only while the application is still
  `accepted` (`JOB_022`, the guard is in the `UPDATE` itself) and the date is today or later in IST (`JOB_023`). It is audit-logged
  (`AuditAction.JOB_AGREEMENT_SET`, migration 091 widens the `audit_logs.action` CHECK) and pushed to the caregiver
  (`agreementSet` template, opens MyJobs). **"Fill later"** closes the popup; the accepted candidate's tile then shows an
  "Add agreed salary & start date" button (and "Edit" once set). Every new decision on an application (`JobApplicationsRepository.decide`
  - accept or reject) clears the agreement; a `completed` row keeps it. Caregiver side: `my_application` carries `agreed_salary` /
  `agreed_start_date` and caregiver-app's Selected card shows an "Agreed with the family" box (`AgreedTermsBox`). Admin accepts and
  organisation requirements are deliberately unchanged (no popup, no fields). Migrations 091 and 092 must be applied before this backend.
- **Calling the caregiver from nursenow-app (patients).** On `JobsPostedScreen`'s applicant tile the caregiver's **name** and **phone number**
  are tappable (`CallTap`, `features/individual/widgets/call_tap.dart`, `tel:` via `url_launcher`, launcher injectable through
  `phoneLauncherProvider` for tests); every tile has it, including rejected/closed candidates (their phone stays visible). On
  `CaregiverProfileViewScreen` (the "View Profile" page, shared with organisations) a **Call** button (`tel:`) and a **WhatsApp**
  button (`https://wa.me/<digits incl. country code>`, no prefilled text) sit right under the name, same URLs as caregiver-app's
  `JobPosterContactCard`. If the device can't open the dialer/WhatsApp, an error banner shows the number to dial by hand.
  Organisation's own applicant tile (`requirements_posted_screen.dart`) was not given tappable name/number (not asked for).
- **Patient screen UX (nursenow-app `JobsPostedScreen`).** (1) **Rejected candidates are collapsed** behind one "Rejected candidates (n)" row
  (`Key('rejected-toggle')`) until tapped; applied, accepted and *completed* (closed by caregiver) candidates always show, and the total
  count still includes everyone. (2) There is **no explanatory banner** above the candidates (the old "You have accepted a candidate. Reject
  them to be able to make the job live again." note was removed). (3) The yellow Rate-Card guidance block ("This is just a guidance…", the Rate Card figure and the care-tier line) **always** sits at the bottom of the requirement card — it was hidden once a salary was agreed, and that was reversed on request (2026-11-21); rejected tiles are grey (red stays on the ✕ and
  label), Reject is a tonal button, Patient Details / Care Preferences have a neutral outline, activity-log times read "14 Nov 2026, 6:32 PM".
  `dart format` must NOT be run on this file (hand-formatted at ~120 columns; formatting rewrites ~800 lines).
- **Accepted caregivers are cards at the top of the "n candidates applied in total" list on `JobsPostedScreen`.** A patient can have several accepted caregivers, each with their
  own salary and start date, so there is no banner at the top and no separate "Your caregivers" section. Each accepted caregiver is a roomy `CaregiverSummaryCard`
  (`widgets/caregiver_summary_card.dart`), listed earliest-accepted first, followed by candidates waiting, closed-duty candidates and the collapsed "Rejected candidates (n)" row.
  The card shows name/status, phone (call + WhatsApp), the agreed salary and "Starts <date>" (or "Salary not set yet"), the Enter/Edit salary and start date button, the activity log
  (`widgets/applicant_timeline.dart`), feedback, View Profile and Reject. "No other candidates waiting." shows when only accepted ones exist.
- **The agreed-salary popup is a bottom sheet, not a centred dialog.** `showAgreementDialog` uses `showModalBottomSheet(isScrollControlled: true)` with the
  sheet padded by `MediaQuery.viewInsets.bottom` and scrollable, so the on-screen (number) keyboard never covers the salary field or Save. The card's
  button reads "Enter salary and start date" (or "Edit salary and start date" once set).
- **Salary is only the agreed salary + start date (2026-11-21) — leaves, salary-due/payment tracking, cycles and pause were REMOVED.** (SUPERSEDES every earlier mention of
  leave days, pause/resume, next-salary-due banners, the per-caregiver salary page / "Salary & leaves", salary cycles, "Mark as paid" and the "cycle start date" wording.)
  What remains: after a patient accepts a caregiver, **one popup** (`showAgreementDialog`, a keyboard-safe bottom sheet) takes the **Agreed Salary** (Per day / Per month) and the
  **Start date** (may be in the past, up to 30 days back — `JOB_023` beyond that); saved with `PUT .../applications/:applicationId/agreement` (`IndividualService.setAgreement`),
  pushed to the caregiver, and shown as "Agreed with the family" (`AgreedTermsBox`: salary + "Start date: …") on the caregiver's Selected card. Patient side
  (`CaregiverSummaryCard`): a caregiver with nothing agreed shows "Salary not set yet" + the button **Enter salary and start date**; one with an agreement shows the salary,
  "Starts <date>" and **Edit salary and start date** (opens the same popup, filled in). Removed code: patient `CaregiverSalaryScreen`, `leave_days_dialog`, `salary_history_card`,
  `salary_cycle_tile`, `salary_due_banner` (both trees), caregiver `SalaryHistory`; API leave/cycle/pay endpoints, `SalaryCyclesService`, `common/salary-cycles.ts`,
  `JobApplicationLeavesRepository`/`SalaryCyclePaymentsRepository`, the `leaveChanged`/`salaryCyclePaid` pushes; shared Dart `nextSalaryDue`, `SalaryCycleModel`, `PausePeriod`, leave
  fields (`salary_due.dart` now only holds `formatRupees`/`formatLongDate`/`toIsoDate`). **Left in place on purpose:** the DB tables `job_application_leaves`, `job_application_pauses`
  and `salary_cycle_payments` (migrations 093/095, with their old rows — drop them in a later migration if you want), the unused error codes `JOB_024`–`JOB_028`/`JOB_033`–`JOB_035`
  and the audit actions `job_leave_updated`/`job_salary_paid` (old audit rows still use them). Migration 095 is applied in production but now unused. An accepted caregiver's agreement is
  kept through rejection/closed duty (feedback eligibility relies on it) and cleared only on a fresh re-accept.
- **Changing an agreed salary / start date (patient side) — pushes.** Only a currently `accepted` caregiver can be changed (`JOB_022` otherwise — rejected and closed-duty are refused server-side, and the app shows no button for them). `IndividualService.setAgreement` compares the new values with the stored ones: the **first** entry sends the existing `agreementSet` push; a **change** (salary, unit or start date differs) sends, immediately and to just that caregiver, `agreementChanged` ("Salary or start date changed … Now ₹X per day, starting D", opens MyJobs) **and** sends the patient/family `agreementChangeCallReminder` ("Please call <caregiver> to let them know about the change", opens `/home`); saving identical values again sends nothing. Both are fire-and-forget (`void`), after the write succeeds, so a lost race with a rejection notifies nobody.
- **Activity log of salary / start date changes (migration 097 — written and validated in a rolled-back transaction, NOT yet applied; apply it BEFORE deploying this backend).** Every time the
  patient enters or changes the agreed salary/start date, `JobApplicationsRepository.setAgreement` appends a row to `job_application_agreement_log` in the same statement as the update (a
  concurrent reject writes neither); the migration backfills one starting row for each agreement that exists. The caregiver's own activity log shows them all, in the patient app
  (`ApplicantTimeline`: "Salary and start date entered/changed: <time>" + "₹X per day|month, starts <date>") and in caregiver-app (`ApplicationTimeline`: "... by the family"): the first entry is
  "entered", later ones "changed", newest first alongside accepted/rejected/etc. The payloads carry `agreement_history` (`agreementHistorySql`, both the patient's applicant list and the
  caregiver's `my_application`); `AgreementChange` is in `vitacare_shared`. A re-acceptance clears the current agreement but keeps its history.
- **Patient colours:** an accepted caregiver's card/tile is tinted with the green of the "Accepted" text (`AppColors.success` at 10%) and a rejected candidate's tile with the red of the Reject
  button (`AppColors.error` at 10%, same tint as the button itself); a waiting candidate keeps its amber.
- **WhatsApp next to every caregiver phone number (patient and organisation flows).** `PhoneContactRow` (`widgets/call_tap.dart`) shows the number (tap =
  `tel:` dialer) and a green **WhatsApp** chip (`WhatsAppTap`, opens `https://wa.me/<digits with country code>` through `phoneLauncherProvider`; if it can't
  open, a banner shows the number to message by hand). Used on the patient's accepted-caregiver card, candidate tiles, the caregiver salary page header,
  and the organisation's applicant tile; the profile page already had Call + WhatsApp buttons.
- **Job lifecycle for a patient/family (2026-11-21) — cancel and make-live work at any time; "Permanently cancel" was REMOVED.** (SUPERSEDES the older cancel/"Make Active Again"/
  one-accepted-at-a-time/permanent-cancel notes, including the "cancelling rejects everyone and hides applicants" text above.) A posting goes live after admin approval. Rules:
  - **Cancel the Job** (`POST /individual/requirements/:jobId/cancel`, `IndividualService.cancelRequirement`) is allowed at any time — in review, live, or closed by an acceptance — except
    once already cancelled or admin-rejected (`JOB_015`). It closes the job (`cancelled_at` set) and **rejects only the candidates still `applied`** (reason "This requirement was cancelled.",
    pushed to them); **an accepted caregiver keeps their status and stays assigned** (no `markAvailable`, no push). Response: `{rejected_applications, accepted_kept}`.
  - **Make it live again** (`POST .../make-live`, `IndividualService.makeLiveAgain`) works on ANY closed job — closed by an acceptance or cancelled — except an admin-rejected one (`JOB_015`);
    `JOB_031` if it is already live or still in review, `JOB_010` while posting is blocked. It clears `cancelled_at`, bumps `posted_at`, pushes "New Job" and **rejects nobody**; candidates
    rejected by an earlier cancel can apply again. The old `POST .../reactivate` endpoint still exists server-side for older app builds; the app no longer calls it.
  - **Accepting a candidate closes the job automatically**; the patient can make it live again without rejecting anyone, so a job (and patient) can hold **several accepted caregivers** (no
    `JOB_016` limit; `JOB_032` stops an already-accepted caregiver applying/declining). A caregiver's Close Duty or an un-accept reopens the job (`JobsRepository.reopen`).
  - A **cancelled job still returns and shows its applications** (accepted caregivers stay visible with their cards; earlier-rejected ones sit under "Rejected candidates"); nobody can be
    accepted while it is cancelled (the app hides Accept; the server does not enforce this).
  - Patient card menu (`_RequirementCard`): admin-rejected -> disabled "Cancel the Job (Unavailable)"; closed -> **Make it live again**; not cancelled -> **Cancel the Job**. Status pill:
    "Pending admin review" / "Live — visible to caregivers" / "Closed — caregiver assigned" / "Cancelled" / "Cancelled — caregiver assigned" / "Rejected". The cancel dialog says waiting candidates are
    rejected, accepted ones stay, and the job can be made live again at any time.
  - Removed: `POST .../permanent-cancel`, `JobsRepository.permanentlyCancel`, the `reopen()` guard, `JobModel.permanentlyCancelledAt`. The `jobs.permanently_cancelled_at` column (migration 094)
    stays but nothing sets it and `activate()` clears it; error codes `JOB_029`/`JOB_030` are unused.

- **Post a Requirement / Register forms use the same "always-tappable submit, highlight-and-scroll
  on invalid" pattern as admin-web's job-posting form** (see "Naming Conventions"/admin-web's
  `AdminJobsScreen` for the original): the submit button is never disabled; tapping it with a
  mandatory field empty flags every missing field red (with an inline message) and scrolls/focuses
  straight to the first invalid one, instead of showing one generic top-of-form error string.
  **On nursenow-app's Post/Edit Requirement screens, focus is requested *before* the scroll, with a
  300ms wait in between when the target has a `FocusNode` (a text field, not a dropdown)** — this
  order matters specifically on an actual mobile device: `requestFocus()` opens the on-screen
  keyboard, which shrinks the viewport; computing the scroll position beforehand (the original
  order) meant the keyboard's later resize could cover the field right after the scroll had placed
  it in view, so the fix worked on desktop/web (no on-screen keyboard) but not on a phone. Fixed by
  reordering to focus-then-wait-then-`Scrollable.ensureVisible` — re-fetching `target.key.
  currentContext` fresh after the delay (with a `ctx.mounted` check) rather than reusing a context
  captured before the async gap.
  **caregiver-app's own `RegistrationScreen` (NurseJobs) uses the same pattern** — every mandatory
  field (full name, phone, 4-digit login code, age, languages, religion, highest qualification,
  selfie, Aadhaar, terms acceptance) gets a red border/label + inline error message simultaneously
  once Register is tapped with something missing, and the view scrolls/focuses to the first one in
  on-form order. Gender (has a default), preferred cities, qualification document, and other
  documents are optional and never flagged.
- **NurseNow Individual's Post/Edit Requirement forms are grouped into two clearly headed, boxed
  sections** (`PostRequirementScreen`/`EditRequirementScreen`, sharing a small `SectionBox` widget
  — a bordered `Container` with a bold, slightly-larger heading above its fields; every other
  field/label on the form keeps the same default text size/style, only the section heading differs)
  — replacing the old flat "About Patient"/"Care Location" heading pair with no visual grouping.
  **"Patient Details"**: Patient's Age, Patient's Gender, Patient's Weight, City, Area, Medical
  Condition (Care Location's fields — city/area — moved into this section rather than staying
  separate). **"Care Preferences"**: Hours Care Needed, Preferred Start Date, Toilet Assistance,
  Feeding/Medicine Assistance (the Feeding Type field, relabeled for this form only — admin-web's
  own form still labels it "Feeding"), Preferred Caregiver Gender, Language Preference, Preferred
  Caregiver Religion — this exact field order, matching the mandatory-field scroll-to-first-invalid
  order too. `EditRequirementScreen` additionally keeps its existing conditional **"Nurse Fee
  Guidance"** section (renamed from "Frequency & Salary"; only shown once the requirement has been
  approved at least once) as its own third `SectionBox`, opening with a fixed helper line — "You
  can always negotiate with nurse staff." — above the Frequency of Care/Salary fields. **Frequency
  of Care is no longer a manual dropdown here** — it's derived from the patient's own Duration Care
  is Needed selection (`frequencyForCareDuration()`, `packages/vitacare_shared/lib/models/
  rate_suggestion.dart`): `few_days`/`few_weeks` → `daily`, `few_months`/`long_term` → `monthly`.
  Rendered as a plain read-only `InputDecorator` (no dropdown arrow, nothing to pick) rather than a
  `DropdownButtonFormField`. **Salary is pre-filled with a suggested rate looked up from the Rate
  Card** — `suggestedRate()` (same file) takes the tier derived by the existing `deriveCareTier()`
  (reusing the toilet-assistance/feeding-type/medical-condition fields already live-edited on this
  same screen, not a stale snapshot from when the requirement was first posted) and the frequency
  above, and returns the matching Rate Card cell text for that tier's column (Companion/Bedside/
  Critical, index-matched to `CareTier.all`) from whichever frequency's single "Care" row. Fetched
  once via `rateCardRepositoryProvider` in `initState` (`_loadSuggestedRate`) and fails open — a
  network error, or the Rate Card simply not resolving to a suggestion, just leaves whatever was
  already in the field (the requirement's existing `salary_amount`) untouched. The field stays a
  normal editable `TextField` either way — admin/the patient can always type over the suggestion,
  matching the helper text above it. Because a suggested rate can be a whole sentence (a range with
  a note, e.g. "26000 pm/867 per day\nTo\n30000 pm/1000 per day depending on experience"), **
  `jobs.salary_amount` is now `TEXT`, not `INTEGER`** (migration 060; `jobs_salary_amount_check`
  numeric constraint dropped) — this is a schema change shared with admin's own job-posting/editing
  form (`CreateJobDto.salary_amount`, `apps/admin-web`'s `_JobFormDialog`), which is otherwise
  unaffected: admin still types a plain number in a numeric-keyboard `TextField` with the same
  1–1,000,000 client-side range check, just converted to a string (`.toString()`) at submission
  time rather than sent as a number. **`organisation_requirements.salary_amount` is a separate
  column on a separate table and was NOT changed** — Rate Card guidance has never applied to
  Organisation postings, so there's no derivation to feed it; it stays a plain admin-entered
  `INTEGER`. The free-text "More details you want to share about
  patient" field is removed from both forms entirely (NurseNow-specific — admin-web's own job
  posting form still has its own equivalent `description` field, untouched). **`JobsPostedScreen`'s
  own read-only "Show Full Details" expander mirrors this same grouping** — a `_DetailRow`
  label-above-value line per field (label small/secondary, value default body text), under the
  same "Patient Details"/"Care Preferences" headings in the same field order, replacing the old
  "About Patient"/"Patient Care Requirement" headings and their undifferentiated `Wrap` of bare
  `_Tag` chips (which made e.g. a lone "Male" chip ambiguous — patient's own gender, or a
  caregiver preference?). `_Tag` was removed as dead code once nothing referenced it anymore. It
  also has a third **"Nurse Fee Guidance"** section (Frequency of Care, Salary), matching the
  Post/Edit form's own final section — added once Frequency/Salary stopped being admin-approval-
  gated (see the individual-requirement Frequency/Salary bullet above): the requirement card's own
  collapsed salary line (`₹<amount>/day` or `/month`, shown above the primary action button) used
  to only render `if (requirement.status == JobStatus.active ...)`, since `salary_amount` used to
  be null until admin approved; now that it's always set from creation, that condition just checks
  `salary_amount != null`, so a `pending_review` requirement's own figure is visible to the patient
  immediately, not just once it goes live.
- **nursenow-app's `PostRequirementScreen`/`EditRequirementScreen` no longer have a "Nurse Fee
  Guidance" `SectionBox` at all — Salary now lives in a sticky bar pinned below the AppBar
  (`_buildSalaryBar`, a `Column`'s non-scrolling first child, sibling to the `Expanded`
  `ListView` holding "Patient Details"/"Care Preferences" — not inside the scrollable content),
  and Frequency of Care is no longer displayed anywhere on either screen.** This is
  NurseNow-Individual-specific — admin-web's `_JobFormDialog` and `JobsPostedScreen`'s own
  read-only "Show Full Details" expander (see below) are both untouched, still showing Frequency
  of Care and Salary inline in their own "Nurse Fee Guidance" section. Frequency of Care is still
  derived internally exactly as before (`_derivedFrequencyOfCare`/`frequencyForCareDuration()`) —
  it just drives the Salary bar's `₹/day` vs `₹/month` unit and what's submitted as
  `frequency_of_care`, rather than being shown as its own field; before any Duration Care is Needed
  selection, the unit defaults to `₹/month` (`_derivedFrequencyOfCare == FrequencyOfCare.daily ?
  'day' : 'month'`, unchanged ternary from before — null read as "not daily"). The "You can always
  negotiate with nurse staff." helper line moved into the same bar, directly under the Salary
  field. **`PostRequirementScreen` also no longer shows the "An admin reviews every new requirement
  before it goes live and caregivers can see it." info banner** that used to sit above "Patient
  Details" — removed outright, not relocated. **The Salary input itself only appears once Duration
  Care is Needed, Toilet Assistance, and Feeding/Medicine Assistance are all filled in** — exactly
  the 3 fields the derived tier/frequency (and therefore the Rate Card suggestion) depend on;
  until then the bar shows a placeholder hint ("Salary will appear here once...") in the same spot
  instead of an input with nothing meaningful to suggest yet. This is a pure UI gate — `_salaryKey`
  is still positioned after `_toiletAssistanceKey`/`_feedingTypeKey` in `_mandatoryFieldsInOrder`,
  so Submit's highlight-and-scroll never targets a Salary field that isn't in the tree yet (those 3
  fields are already guaranteed valid by the time the mandatory-field loop would reach Salary).
  When editing an existing requirement (`EditRequirementScreen`), these 3 fields are normally
  already pre-filled from it in `initState`, so the Salary input appears immediately in practice.
  **The bar itself is styled as a bold yellow ribbon** — `Colors.amber` solid fill, rounded bottom
  corners, a drop shadow lifting it off the page — rather than a plain white bordered box, so the
  single most important figure on the form reads as a banner rather than just another field; the
  Salary `TextField` itself keeps a white `filled` background so it still reads as editable against
  the colored ribbon. No icon or "SALARY" heading sits above the input (the field's own label
  already says "Salary") — text placed directly on the ribbon (the placeholder hint before the
  field is ready, and the "You can always negotiate with nurse staff." caption below it) uses
  `AppColors.textPrimary` (dark), not white, for readable contrast against yellow. **The field's
  label reads "Salary (₹/day) (Negotiable)" / "Salary (₹/month) (Negotiable)"** — "(Mandatory)" was
  renamed to "(Negotiable)" purely as a wording choice matching the negotiate caption below it; the
  field is still validation-mandatory for submission (`_isSalaryValid` still gates Submit and the
  mandatory-field highlight-and-scroll), only the displayed label text changed.
- **admin-web's job form (`_JobFormDialog` in
  `apps/admin-web/lib/features/jobs/screens/admin_jobs_screen.dart`, used for both admin's own
  from-scratch job posting AND creating/editing any job via `POST`/`PATCH /admin/jobs`) has one
  unified field set and order for every case — no more branching between "admin's own posting" and
  "editing an individual's requirement".** It matches nursenow-app's own Post/Edit Requirement
  screens exactly: **Patient Details** (age/gender/weight/city/area, then Medical Condition) →
  **Care Preferences** (Hours Care Needed, Preferred Start Date, Duration Care is Needed, Toilet
  Assistance, Feeding/Medicine Assistance, Preferred Caregiver Gender, Language Preference,
  Preferred Caregiver Religion) → **Nurse Fee Guidance** (Frequency of Care, Salary). Vital
  Monitoring (the toggle + monitoring-types multi-select) and the free-text "more details"
  description field are **not offered in admin-web's form at all any more** — removed entirely,
  not just hidden; the backend still accepts and defaults them server-side (`description` staying
  optional in `CreateJobDto`), so a job created or re-edited via admin-web simply freezes those
  fields at their defaults rather than admin ever setting them. Communication used to follow the
  same pattern but has since been removed from the product entirely (see its own enum entry) — it
  no longer exists to freeze at a default. **Duration Care is Needed is now collected on admin's own from-scratch postings
  too** (`CreateJobDto.care_duration` is unconditionally required — this was a real functional gap
  before this field existed in admin-web's UI, since the backend already required it and
  admin-web's create/update calls had no way to supply it). **Medical Condition switched from a
  toggle-then-reveal `SwitchListTile` to nursenow-app's always-visible mandatory multi-select with
  a "None" sentinel** (`_noneMedicalCondition`/`_applyMedicalConditionSelection`, mirroring
  `_noPreferenceLanguage`'s own mutual-exclusivity pattern) — defaults to "None", picking any real
  condition clears it, and it can never be truly empty so it needs no separate red-highlight
  validation. **Frequency of Care is always derived from Duration Care is Needed
  (`_derivedFrequencyOfCare`, same `frequencyForCareDuration()` helper) and rendered as a
  read-only `InputDecorator`, never a manual dropdown — for every job admin creates or edits, not
  only a NurseNow individual's.** Salary is always a free-text field pre-filled from the Rate
  Card's suggestion for the derived tier/frequency (`_loadRateCards()`/`_refreshSuggestedSalary()`)
  and reactively recomputed as Toilet Assistance/Feeding Type/Medical Condition/Duration Care is
  Needed change — never a numeric-validated manual entry; the old 1–1,000,000 numeric range check
  is gone along with the numeric keyboard. **Unlike nursenow-app's own `EditRequirementScreen`
  (which unconditionally overwrites Salary with the first resolved suggestion on load, even over a
  pre-filled existing value — correct there since the patient is editing their own posting),
  admin-web's `_loadRateCards()` uses the same *guarded* fill `_refreshSuggestedSalary()` always
  has: only into an empty field, never overwriting a pre-filled existing job's real
  `salary_amount`.** This matters specifically because admin is often approving/editing a job that
  already carries a real salary — set by the NurseNow patient themselves, or a previous admin edit
  — and that value must never be silently replaced the instant the Rate Card resolves; a brand-new
  job (Salary starts empty) still gets the initial suggestion exactly as before.
  `AdminJobsRepository.create()`/`.update()` both gained a required `careDuration` parameter to
  match.
- **Admin's job form has no Preferred Start Date, and offers the same "None" options as the patient form.** `_JobFormDialog` dropped the start-date field (and the
  Preferred Start row in `JobReadOnlyDetailDialog`/the Jobs PDF); `CreateJobDto.start_date` is optional — a new admin posting stores today's date as a placeholder
  (NOT NULL column), an edit keeps the stored one, a client that sends a date is honoured (same rule as patient postings). **Duty-start reminders therefore only fire when
  `start_date` is later than the job's creation day (IST)** (`listAcceptedStartingBetween`) — a date on or before it is the placeholder; older admin jobs with a real date
  keep their reminders. Toilet Assistance and Feeding/Medicine Assistance in the admin form also offer **None** first (UI-only sentinel, saved as `independent` /
  `oral_feeding`, a stored value of either reads back as None) — identical to nursenow-app's edit card; both fields stay mandatory (unselected ≠ None). The caregiver
  detail screen's "Currently accepted by" start date can still show a placeholder for a new admin job.
- **Admin blocking** (`individual_profiles.is_job_posting_blocked` + `block_reason`, or full
  lockout via the existing `users.is_active` + `AUTH_004`, both admin-entered-reason): admin-web's
  **"Patients/Family"** sidebar tab (`/patients-family`, any admin) lists every individual account
  via `GET /admin/individuals` and can block/unblock at either level
  (`PATCH /admin/individuals/:id/block` `{ level: 'job_posting' | 'full', reason }` /
  `.../unblock`). `job_posting` blocked (`JOB_010`) only stops *new* postings — an existing live
  requirement/its applications keep working, and login still succeeds. Full block (`is_active =
  false`) is a total login lockout (`AUTH_004`), same behavior as a deactivated admin/caregiver.
- Admin's own Jobs screen (`AdminJobsScreen`) surfaces NurseNow postings inline: a "Pending
  Review" badge on `pending_review` jobs, a "Posted by patient/family — <name>" label (via
  `GET /admin/jobs`'s joined `posted_by_role`/`posted_by_name`), an optional `posted_by_role`
  filter, and an **Approve** button right next to Reject (both only shown on a `pending_review`
  row) — admin never needs a separate queue/screen to triage individual postings. Approve is a
  direct one-click action (a confirm dialog warning the push goes out immediately, then
  `PATCH /admin/jobs/:id/approve`, `JobsService.approveJob`) rather than requiring the admin to
  open the full edit form and re-save every field unchanged just to trigger the same activation
  `updateJob()` already performs when saving from `pending_review` — it reuses
  `JobsRepository.activate()` (the same reactivate-a-cancelled-job method; clearing
  `cancelled_at` is a no-op here) and broadcasts the identical "New Job" push every other
  activation does. `JOB_019` guards it server-side (only valid from `pending_review`, same shape
  as Reject's own `JOB_011`). Organisation requirements don't have an equivalent dedicated
  button — their own admin edit endpoint already accepts a bare/empty body as "a pure approve"
  (see "Organisation" above), and the existing Edit action already covers that case.
- **Admin edit + per-account audit history, both Patients/Family and Rehab/Hospitals**: tapping a
  row in either list screen (previously flat, no per-row navigation) opens a new single-page
  detail screen (`IndividualDetailScreen` / `OrganisationDetailScreen` — deliberately no tabs,
  unlike `CaregiverDetailScreen`, since neither `individual_profiles` nor `organisation_profiles`
  has document depth — `IndividualDetailScreen` does have its own Notes section now, see below,
  just as a plain boxed section rather than a tab) showing identity + status, an **Edit** toggle,
  and a scoped audit-history preview (`GET /admin/audit-logs?target_user_id=...`, same pattern as
  `CaregiverDetailScreen`'s Audit History tab) with a "View full audit log" link into the full
  `AuditLogsScreen` (`/audit-logs`, `initialTargetUserId` route argument — already generic, no
  router change needed for that part). `PUT /admin/individuals/:id`
  (`AdminEditIndividualDto`, `full_name` only — `individual_profiles` has no other editable
  columns) and `PUT /admin/organisations/:id` (`AdminEditOrganisationDto` — `full_name` [the
  contact person], `organisation_name`, `organisation_type`, `city`, `area`) both follow the exact
  same diff-only-what-changed-then-audit-log pattern as the caregiver `PUT /admin/caregivers/:id`
  (`AdminService.editProfile`), reusing `AuditAction.ADMIN_EDIT_PROFILE` and entity types
  `'individual_profiles'`/`'organisation_profiles'`. **For organisations, editing the contact
  person's name updates BOTH `users.full_name` (what the admin list/detail reads) AND
  `organisation_profiles.contact_person_name` (what the org's own `GET /organisation/me` self-view
  reads) — the two columns are otherwise independent copies of the same logical value, set together
  only once at registration; letting them drift apart on an admin edit would be a real bug, not
  just a display inconsistency.**
- **Admin-initiated PIN/login-code reset — caregiver, individual, and organisation accounts
  alike.** Previously the only way to change a login PIN was self-service (`PATCH .../profile/code`
  on each of `CaregiverService`/`IndividualService`/`OrganisationService`, all hashing via
  `bcrypt`/`UsersRepository.updateCodeHash` with no old-code check). Admin now has the identical
  capability over any account: `POST /admin/caregivers/:id/reset-code`,
  `POST /admin/individuals/:id/reset-code`, `POST /admin/organisations/:id/reset-code` (same
  `:id` convention as each role's other admin endpoints — `caregiver_profiles.id` for caregivers,
  `users.id` directly for individuals/organisations), all reusing caregiver's own `UpdateCodeDto`
  (`{ code }`, `Validation.CODE_REGEX` — exactly 4 digits) and audit-logged via the new
  `AuditAction.ADMIN_CODE_RESET` (entity type `'caregiver_profiles'`/`'individual_profiles'`/
  `'organisation_profiles'`) — kept distinct from `CODE_CHANGED` precisely so audit logs show
  *who* reset it. Admin types the new PIN directly (no old-PIN check, no system-generated
  random code) — `apps/admin-web/lib/shared/widgets/reset_pin_dialog.dart`'s
  `showResetPinDialog()` is the one shared dialog all three detail screens
  (`CaregiverDetailScreen`/`IndividualDetailScreen`/`OrganisationDetailScreen`) call via their own
  "Reset PIN" button, each then calling their own repository's `resetCode(id, code)`.
- **Admin-only personal/internal notes on jobs, individual (patient/family), and organisation
  accounts** — distinct from the caregiver-only `admin_notes` table (which stays hard-FK'd to
  `caregiver_profiles`, see "Admin Notes" elsewhere in this doc). Three new tables: migration 075
  added `job_admin_notes` (`job_id` FK → `jobs`, `UNIQUE(job_id)`) and `individual_admin_notes`
  (`user_id` FK → `users`, `UNIQUE(user_id)`); migration 076 added `organisation_admin_notes`
  (`user_id` FK → `users`, `UNIQUE(user_id)`) once the organisation case was explicitly asked for
  too (initially scoped out as "not asked for" — see git history — then added on request, same
  shape as the other two). All three are the same one-row-per-entity upsert shape as `admin_notes`,
  just a single free-text `notes` column each (no `availability_remarks`/rate fields, which are
  caregiver-specific concepts). `JobsService.upsertNotes`/`AdminIndividualsService.upsertNotes`/
  `AdminOrganisationsService.upsertNotes` all reuse the shared `UpsertNotesDto` (`{ notes }`) and
  audit-log via the existing `AuditAction.ADMIN_NOTE_ADDED` (entity type
  `'job_admin_notes'`/`'individual_admin_notes'`/`'organisation_admin_notes'`) — no new audit
  action needed since this is the same *kind* of event as the caregiver notes case, just a
  different entity. `notes` is merged into `GET /admin/jobs/:id`'s, `GET /admin/individuals/:id`'s,
  and `GET /admin/organisations/:id`'s existing response shape (`jobs.service.ts`'s
  `getJobDetailForAdmin`, `admin-individuals.service.ts`'s `getIndividualDetail`,
  `admin-organisations.service.ts`'s `getOrganisationDetail`) rather than a separate fetch — never
  present on any caregiver/individual/organisation-facing endpoint (`JobModel.notes` in
  `vitacare_shared` is admin-response-only, same convention as
  `postedByRole`/`postedByName`/`postedByPhone` on the same model). admin-web:
  `IndividualDetailScreen`/`OrganisationDetailScreen` each get their own boxed "Notes" section
  (editable, independent Save/Cancel, same edit-toggle pattern as the "Profile" section above it)
  between Profile and Audit History; `JobReadOnlyDetailDialog` gets a small `_JobNotesSection` (its
  own tiny `ConsumerStatefulWidget`, since the rest of that dialog is a plain `StatelessWidget`)
  appended after Nurse Fee Guidance/Scope of Work. All three follow the same "No notes yet." empty
  state plus Edit/Save/Cancel controls.
- **Admin-initiated phone-number change — caregiver, individual, and organisation accounts
  alike.** Folded into each role's existing single admin-edit endpoint/dialog rather than a new
  one: `phone` is now an optional field on `AdminEditCaregiverDto`/`AdminEditIndividualDto`/
  `AdminEditOrganisationDto` (`Validation.PHONE_REGEX`), diffed and written the same way every
  other tracked field already is, so it shows up in the same `AuditAction.ADMIN_EDIT_PROFILE`
  entry alongside whatever else changed in the same edit. It's a plain in-place
  `UsersRepository.updatePhone(userId, phone, client)` on the existing `users` row — **the
  profile, every job/requirement posted, and every application are completely untouched**, since
  all of them key on `user_id`, never on `phone`; this was the explicit point of the request, and
  it's just a natural consequence of not creating a new account. Still dedup-checked exactly like
  each role's own self-service `updatePhone` — caregiver checks `findByPhoneAndRoles(phone,
  [CAREGIVER])`, individual/organisation check `findByPhoneAndRoles(phone, [INDIVIDUAL,
  ORGANISATION])` (not the global `findByPhoneAnyRole` — same same-bucket-only scope self-service
  already uses, not expanded here) — `AUTH_001` if another account in that bucket already holds
  it. **Deliberately does NOT trigger a caregiver's re-review/`pending_call` reset** the way the
  caregiver's own self-service phone change does (see "Phone is identity-sensitive" elsewhere in
  this doc) — admin edits are already treated as trusted everywhere else in `AdminService
  .editProfile` (verification_status is left alone for every other field too), so phone follows
  that same precedent rather than the self-service one. admin-web: each of
  `CaregiverDetailScreen`/`IndividualDetailScreen`/`OrganisationDetailScreen`'s existing Profile
  edit form gained a Phone `TextField` right next to Full Name, with a helper line making the
  "same account" guarantee explicit in the UI — no new endpoint, button, or dialog, since this
  reuses the Edit toggle + Save Changes flow each screen already had.

- **Patient wording matches organisation (2026-11-22):** the patient card menu/dialogs/status say **Hide Job for New Applications** / **Unhide and Make it Live** / status **Hidden** (and "Hidden — caregiver assigned") instead of Cancel the Job / Make it live again / Cancelled. Wording only: behaviour is unchanged (hiding still rejects candidates who are only waiting, accepted caregivers stay), the API and `cancelRequirement`/`makeLive` names are unchanged.
- **Profile rating is always drawn (2026-11-22):** `CaregiverProfileViewScreen` (what a patient/organisation opens) always shows the star arc over the picture — five empty stars and "Not rated yet" until she has a rating, then the filled stars and "Overall rating: x / 5". Elsewhere (her own profile, accepted card) the arc still appears only once rated. The Per day / Per month toggles (organisation salary range, agreed-salary popup) show the active option in green.
- **Organisation edit form includes the salary range (2026-11-22):** `EditOrganisationRequirementScreen` shows the same `SalaryRangeInput` as posting, pre-filled. Save calls `editRequirement` and then, only if the range changed, `setSalaryRange` (its own endpoint). A range that already exists can be changed but not removed (no endpoint clears it), so both boxes are then required; with no range yet, both empty is fine and one box alone is refused.
- **Patient applicant list has no initial circle or star arc (2026-11-22):** the accepted caregiver card and the candidate tiles on `JobsPostedScreen` show the name (tap = profile) with no avatar; the rating is on the profile page only, same as the organisation tiles.
- **Patient card menu (2026-11-22):** **Hide Job for New Applications** is offered only while the job is live or in review; a closed job (accepted caregiver, or already hidden) shows only **Unhide and Make it Live**; an admin-rejected one shows a disabled Hide. UI-only: the server still accepts the cancel call on a closed job.
- **Patient flow changes (2026-11-22):** (1) the accepted caregiver card starts **unfolded when newly accepted** (within the last 24 h, by `acceptedAt`) **or while salary or start date is not entered, or until today is past the agreed start date**; otherwise it starts folded (tap the header to open). (2) **Feedback moved off the card onto the caregiver's profile page**: `CaregiverProfileViewScreen` takes an optional `feedbackBuilder`; the patient flow passes `ProfileFeedback` (`individual/widgets/profile_feedback.dart`), where the patient writes, views and edits their own feedback about that caregiver (before the work starts it says "You can leave feedback once the work has started."). Organisations pass no builder, so they see none. (3) **Edit this job** is the first item in the card's three-dots menu (no separate button); it unfolds Patient Details and Care Preferences together and scrolls to them.
- **Agreed salary / start date text is full size on the patient screen (2026-11-22):** on the accepted caregiver card the "Agreed salary: ₹X per day · Starts <date>" line is a `Wrap` at the normal 16 pt (it used to sit in a `FittedBox` that shrank it on a phone), and on a candidate tile the "Starts <date>" line is the same size as the salary line above it (was 12 pt).
- **Accepted caregiver card uses black text (2026-11-22, trial):** white on the light green read poorly, so the card's text, check, chevron, buttons and activity log are black (`kOnAcceptedText/Muted/Faint` in `individual/widgets/accepted_card_colors.dart`; the phone/WhatsApp pills stay white, Reject stays white-on-red). **To roll back, change those three constants back to white/white70/white38** — nothing else needs touching.
- **Organisation requirement edit lock (JOB_014) — unlocks when every candidate is rejected (2026-11-22).** `OrganisationRequirementsService.editRequirement` refuses only while some application is NOT `rejected`
  (applied, accepted or completed — `hasNonRejectedApplicationForRequirement`); with no applicants, or all of them rejected, the organisation can edit again. It used to lock on ANY application ever. The app mirrors it
  (`_hasAnyApplication` in `requirements_posted_screen.dart`). Applicant tile layout (same session): name on row 1 (tap = profile, with the status beside it), phone + WhatsApp on row 2, no picture/star arc (rating lives on the profile).
- **Organisation salary range and final salary / start date (migration 098 — written and validated in a rolled-back transaction, NOT yet applied; apply it BEFORE deploying this backend).**
  - **Salary range (optional):** `organisation_requirements.salary_min/salary_max/salary_unit` (all three or none, max >= min, per `daily`/`monthly`; DB CHECK + `OrganisationRequirementsService.validateSalaryRange`, `GEN_001`). Given in the posting form (`SalaryRangeInput`, `POST /organisation/requirements`), shown to caregivers on the organisation card / full-detail page / MyJobs summary (`SalaryRangeLine`), to the organisation on its card (row with Add/Edit) and to admin in the read-only requirement view. **Editable at any time** via its own `PUT /organisation/requirements/:id/salary-range` — deliberately NOT part of the regular self-edit, which is locked by `JOB_014` once anyone has applied. A real change on a live posting pushes the waiting/accepted caregivers (`salary_*` are in `REQUIREMENT_APPLICANT_FIELDS`).
  - **Final (agreed) salary + start date after hiring**, same as the patient flow: `organisation_requirement_applications.agreed_salary/_unit/_start_date/_at` plus the log table `organisation_application_agreement_log`. `PUT /organisation/requirements/:requirementId/applications/:applicationId/agreement` (`OrganisationRequirementsService.setAgreement`, reuses the patient's `SetAgreementDto`): only while `accepted` (`JOB_022`), start date up to a month back (`JOB_023`), unit defaults to the posting's range unit else monthly. The organisation app opens the agreement popup right after Accept (`showAgreementDialog(forOrganisation: true)`, which drops the paragraph addressed to a family; "Fill later" skips it) and the accepted tile shows `Agreed salary: ₹X per month · Starts D` on one line with Enter/Edit. A re-acceptance clears the agreement (history stays in the log). Caregiver sees "Agreed with the organisation" (`AgreedTermsBox(title:)`) and log entries "…by the organisation" (`ApplicationTimeline(agreedBy:)`); admin's Accepted screen now shows organisation agreements too.
  - **Pushes (same rules as the patient flow):** the first entry sends `agreementSet` to that caregiver; a CHANGE (salary, unit or start date differs) sends `agreementChanged` to just that caregiver at once with the new figures AND `agreementChangeCallReminder` to the organisation ("Please call <caregiver> to let them know", opens `/org-home`); saving identical values sends nothing; a rejected/closed caregiver is refused. The patient-side `IndividualService.setAgreement` has the same change detection (reminder opens `/home`).
  - Both organisation activity logs (organisation app, caregiver app) now have very thin separators between entries; the caregiver's log is collapsed under "Show Activity Log" and shows every entry in full.
- **Admin sees who a caregiver is working for.** `GET /admin/caregivers/:id` now returns `engagements`
  (`AdminCaregiversRepository.listEngagements`): every `accepted` or `completed` job application and
  organisation-requirement application of that caregiver, active first, then by start date — display id
  (`ADMIN-JOB-n`/`PAT-JOB-n`/`ORG-JOB-n`), the poster's name/phone/display id, shift, location, `start_date`
  (null for organisation requirements, which have none), and who accepted it and when. admin-web's caregiver
  detail screen shows it as a green "Currently accepted by (n)" box at the top of the Profile tab (completed
  ones greyed as history); hidden when the caregiver has never been accepted.

- **Organisation notes also show on each of that organisation's jobs.** An organisation posts many requirements, so there is no
  per-requirement note: admin-web's `RequirementReadOnlyDialog` embeds the organisation account's own note
  (`organisation_admin_notes`, loaded via `GET /admin/organisations/:id`, saved via `POST /admin/organisations/:id/notes`) — the
  same single value as on the Rehab/Hospitals detail screen, editable from either. No new field or endpoint. Patient-posted jobs do the
  same with the *patient's* note (`individual_admin_notes`, same one as on Patients/Family — one job per patient): `GET /admin/jobs/:id`
  returns it and `POST /admin/jobs/:id/notes` saves it there (an older per-job note only shows until the patient has one). Only
  admin-posted jobs keep a per-job note (`job_admin_notes`).
- **Sorting on the account lists.** Caregivers, Patients/Family and Rehab/Hospitals accept `sort` + `order` (`asc`/`desc`, default `created_at` desc), whitelisted per list
  in the repository (never interpolated from input) with an id tiebreaker. admin-web: sort by clicking a column header (the arrow shows direction); only the narrow card layout, which has no
  headers, shows a "Sort by" control (`SortBar`). Sorting is server-side, so it orders all pages, not just the visible one.
- **Jobs list default view.** admin-web's Jobs list shows **Pending Review first**, then the rest, each group **newest posted first** (`posted_at`; the API orders the
  same way before its 100-row limit, the screen re-sorts the merged jobs + organisation requirements). **Closed jobs are hidden by default**: both list endpoints
  take `exclude_closed=true` (ignored when an explicit `status` is given), and a "Show closed jobs / Hide closed jobs" button toggles it; choosing Status = Closed
  shows them regardless (the button is then disabled).
- **Notes on the job list.** `GET /admin/jobs` and `GET /admin/organisation-requirements` rows carry `notes` (patient's note for patient jobs, the organisation's for
  its requirements, the per-job note for admin-posted jobs). admin-web shows it in `InlineNotesPanel` in each row's right-hand column (below the content on
  narrow rows): editable in place, Save asks for confirmation, then the list reloads.
- **Notes in the account lists.** `GET /admin/individuals` and `GET /admin/organisations` rows also carry `notes` (the account's own note, same as on its detail
  screen); admin-web's Patients/Family and Rehab/Hospitals tables have the same inline Notes column. **Registered is the first column in all three account tables.**
- **Who an assigned caregiver is assigned to (Caregivers list).** `GET /admin/caregivers` rows carry `assignments` — only for a caregiver whose status is `assigned`, else `[]` — every job / organisation requirement she is currently `accepted` onto, oldest first (`kind`, `job_id`, `label` ADMIN-/PAT-/ORG-JOB-n, poster name/role/number, city, shift). In admin-web's Caregivers table, **hovering the Status badge** of an assigned caregiver lists them, and **clicking it opens the job** (straight away when it is one; a short chooser dialog when it is several; a status of `assigned` with nothing behind it — set by the admin override — just opens the profile). **The admin-web model distinguishes "not sent" from "sent, empty"**: `AdminCaregiverListItem.assignments` is `null` when the API predates the field (the hover then says only "Assigned — click to open the profile" and claims nothing about jobs) and `[]` only when the server explicitly says there is none (only then does the hover say "not accepted onto any job or requirement right now"); deploy the API before relying on the job lists. A non-assigned caregiver's status click still opens the profile. The open-a-job logic is shared with the Accepted screen (`shared/widgets/open_job.dart`, `openJobOrRequirement`). The narrow card layout has no hover and is unchanged.
- **Assigned status click-through (2026-11-22) — replaces "click opens the job".** For an assigned caregiver in the Caregivers list, **hover** on the Status badge lists each patient (or organisation) she is assigned to as
  "Name · PAT-n" / "Name · ORG-n" (an admin-posted job reads "Admin-posted job (ADMIN-JOB-n)"); **click** opens the **Patients/Family** list narrowed to exactly those accounts, or **Rehab/Hospitals** for organisations
  (a small dialog asks which, if she works for both). The list shows a banner "Showing the N patients/families <caregiver> is assigned to — Show all". Mechanism: `GET /admin/caregivers` assignments now carry `poster_id`;
  `GET /admin/individuals` and `GET /admin/organisations` accept `user_ids` (comma-separated account ids, max 100, UUIDs); admin-web passes an `AssignedAccountsFilter` as the route argument (`shared/widgets/assigned_accounts_filter.dart`).
  Only an assignment with no patient/organisation account (admin-posted jobs) still opens the job itself, with the old chooser. No migration. Deploy the API before admin-web.
- **Caregiver notes in the list.** `GET /admin/caregivers` rows carry `notes` (= `admin_notes.internal_notes`). admin-web's Caregivers table has a Notes column
  (not sortable) with `InlineNotesPanel` (compact): edit in place, Save confirms, then the list reloads. It saves via `POST /admin/caregivers/:id/notes` with only
  `internal_notes`; `AdminService.upsertNotes` keeps `availability_remarks` when the field is omitted (an explicit null clears it).
- **Wrong-PIN lockout (`LoginThrottleService`, `auth/login-throttle.service.ts`).** After 7 wrong PINs within 15 minutes an account
  refuses PIN login (`AUTH_017`, 429, message names the minutes left) until 5 minutes after its latest wrong guess — a correct PIN is
  refused too while paused, and each further wrong guess restarts the pause. A correct PIN clears the count. In memory, keyed by
  `users.id` (only existing accounts, so it cannot be bloated by random phones); resets on API restart and is not shared across
  instances — fine for one Render instance, move to the database before scaling out. Existing app builds show the server message
  as-is, so no app change is needed. This is the one exception to "no rate limiting in V1"; OTP has its own limit (`AUTH_013`).
- **Applicant tally on every admin job/requirement row.** `GET /admin/jobs` and `GET /admin/organisation-requirements` each row
  carries `applicant_summary` (`applicantSummarySql` in `database/repositories/applicant-summary.sql.ts`): total, awaiting,
  accepted, closed-by-caregiver, rejected by the caregiver themselves, and rejected by named employers (patient/organisation/
  admin, from `decided_by`). admin-web's `ApplicantSummaryLine` shows it next to the Applicants button. Same stale-`decided_by`
  limitation as the Rejections tab.
- **Admin sees every "no" and why (Rejections tab).** `GET /admin/rejections` (`direction=caregiver|poster`, `search`) lists
  three event kinds across jobs and organisation requirements: `caregiver_declined` (caregiver rejected/withdrew —
  **no reason is collected by the app**, shown as such), `caregiver_closed` (the fixed `close_reason`), and
  `poster_rejected` (patient/organisation/admin rejected the caregiver, free-text `decline_reason`; `decided_by` role tells
  admin from patient). Read-only, no new table. Known limitation: a caregiver who declines after an earlier poster
  rejection keeps the old `decided_by`, so that case reads as a poster rejection. Adding a reason prompt to the caregiver's
  decline would be an app + API change.

- **Admin sees every "yes" too (Accepted screen).** admin-web sidebar **Accepted** (`/accepted`, in `_restorableRoutes`; sits right above Rejections) lists every caregiver ever
  accepted onto a job or organisation requirement (`GET /admin/accepted`, `AdminAcceptedRepository`; `status` = the application's CURRENT status: `accepted` shown as
  "Working", `completed` "Closed duty", `rejected` "Later rejected", `applied` "Re-applied"; `search` matches name/phone and NUR-/PAT-/ORG- ids and job ids). Based on `accepted_at IS NOT NULL`
  (kept through rejection and completion), so a re-acceptance shows once with its latest date. Shows poster, who accepted (only while still accepted/closed duty — a later
  rejection overwrites `decided_by`), and for patient jobs the agreed salary + start date. Read-only, readable by `read_only_admin`. No migration.
  **Hover + click-through (desktop table):** hovering the **Caregiver** cell shows their details (NUR id, phone, age/gender, qualification, status; click opens their profile), hovering the **Job** cell shows the job's details (poster, city/area, shift or type of nurse, offered salary) and **clicking it opens that job in place** (`JobDetailDialog`; an organisation requirement opens `RequirementReadOnlyDialog`, whose Edit goes to the Jobs screen), and hovering **Accepted by** shows who it is (name, PAT-/ORG- id, role, phone) and **clicking opens the patient's / organisation's profile** (`/individual-detail` / `/organisation-detail` with `accepted_by_id`; an admin who accepted has a hover card but no link). The API row carries `job_id`, `job_*`, `caregiver_*` and `accepted_by_id/phone/number` for this. The narrow card layout has no hover and is unchanged.

### Organisation (Hospital/Rehab/Clinic)

- **Registration / licence / proof document (migration 104 — NOT yet applied; apply it BEFORE deploying this backend).** Every new organisation (hospital, clinic, rehab, agency) must add one document at registration:
  `organisation_profiles.registration_document_url` (nullable — older accounts have none). The app's organisation form has a mandatory "Registration / licence / proof" box (camera or gallery/files via `pickDocument`,
  images compressed, 10 MB max); submitting registers the account and then uploads it with `POST /organisation/registration-document` (multipart `file`, organisation role; stored under `org_<profile id>/registration_<ts>.<ext>`
  in the `caregiver-documents` bucket, old versions kept; audit `profile_updated`). If the upload fails after the account was created, the user stays on the form and tapping Register retries just the upload. The server
  does NOT refuse an account without a document (registration is JSON, the file comes after) — the app enforces it; `GET /organisation/me` returns `has_registration_document`. admin-web's organisation detail screen shows
  a "Registration / licence / proof" box with a **View document** button (`registration_document_signed_url`, 1 h signed link; the raw path is never returned). Account deletion removes the file. Existing organisations are not asked to upload.

Entirely separate tables/codepath from Individual — `organisation_profiles`,
`organisation_requirements`, `organisation_requirement_applications` (migration 041) — mirroring
the *shape* of the jobs pipeline (same `pending_review → active → closed` status values, same
`applied/rejected/accepted/completed` application states, `decline_reason` from day one) without
reusing any of its tables.

- **Auth:** `organisation` is a new `users.role` value, authenticating exactly like caregiver/
  individual — phone + 4-digit PIN, non-expiring JWT. `POST /auth/register/organisation`
  (`phone`, `code`, `organisation_name`, `contact_person_name`, `organisation_type`, `city`,
  `area`) creates the `users` row plus a 1:1 `organisation_profiles` row. `city`/`area` are
  collected **once, at registration** — there is no per-requirement city/area, every requirement
  the org posts implicitly uses its own registered location (`city` here accepts the existing 7
  cities plus `'others'`, a separate org-scoped list validated at the DTO layer, not an
  extension of the shared `City` enum). No account-level approval gate, same as Individual.
- **Posting flow:** `POST /organisation/requirements` (`CreateOrganisationRequirementDto`) takes
  `type_of_nurse` (plus conditional `type_of_nurse_other` when `type_of_nurse === 'others'`),
  `accommodation_provided`, `food_provided`, optional `special_skills`, optional
  `number_of_vacancies` (1–49, defaults to 1 server-side), optional `preferred_gender`
  (`male`/`female` only — no preference if omitted), and `duration_type` (see "Requirement
  Duration" below) — no care_receiver, no city/area/duty_type/start_date (inherited from the
  org's own registered location), and **no `frequency_of_care`/`salary_amount`/scheduling fields
  at all** — Rate Card guidance has never applied to organisation postings (see "Rate Card"
  above), and there is no admin-set pricing/scheduling step for an organisation requirement to
  wait on. Created with `status: 'pending_review'`. **Unlike Individual, there is no
  one-live-requirement limit** — an org can have many simultaneous postings, since a
  hospital/rehab genuinely needs to fill several openings at once; this was a deliberate scope
  difference, not an oversight.
- **Admin's own edit mirrors exactly what the org itself can set, nothing more.**
  `PATCH /admin/organisation-requirements/:id` (`AdminEditOrganisationRequirementDto`) accepts the
  same field set as the org's own self-edit (`UpdateMyOrganisationRequirementDto` —
  `type_of_nurse`/`type_of_nurse_other`/`accommodation_provided`/`food_provided`/
  `special_skills`/`number_of_vacancies`/`preferred_gender`/`duration_type`), but every field is
  optional here, merged field-by-field over the existing row
  (`OrganisationRequirementsService.adminEditRequirement`) — **a bare/empty body is a valid
  request and works as a pure approve**, transitioning `pending_review` (or a `closed`
  requirement) to `active` and stamping `posted_at`, with no pricing or scheduling fields for
  admin to fill in along the way. This reverses an earlier design where admin owned none of these
  fields at all (a pure approve/reject click); it was changed on explicit request so admin can
  now also correct any org-owned field while approving, rather than rejecting and asking the org
  to re-submit. Admin can instead **reject** via
  `PATCH /admin/organisation-requirements/:id/reject` (`{ reason }`, reusing the same
  `RejectJobDto` Individual uses) — sets `status: 'closed'` + `rejection_reason`, only valid from
  `pending_review`.
- **Organisation-side endpoints** (`@Roles(UserRole.ORGANISATION)`, `src/organisation/`):
  `GET /organisation/me`, `POST /organisation/requirements`, `GET /organisation/requirements`
  (full history, not just current), `GET /organisation/requirements/:id/applications`,
  `GET /organisation/requirements/:requirementId/applications/:applicationId/profile` (an
  applicant's full profile — same ownership-check-both-ways pattern and same
  `CaregiverService.getApplicantProfile` full-profile shape as Individual's equivalent above).
  Since Organisation's review is a free list, not forced one-at-a-time, **every** applicant
  gets a "View Profile" button in `RequirementsPostedScreen`'s `_ApplicantTile` — decided or
  not, unlike Individual which only exposes it for the one candidate currently under review.
  `PATCH /organisation/requirements/:requirementId/applications/:applicationId` (accept/reject,
  ownership-checked, delegates to `OrganisationRequirementsService.decideApplication` — the same
  method admin's own decide-application endpoint calls), plus
  `PATCH /organisation/profile/phone` / `PATCH /organisation/profile/code` self-service
  (reusing caregiver's `UpdatePhoneDto`/`UpdateCodeDto`, no re-review logic — same as
  Individual).
- **Applicant review is a free list with an optional reason, NOT the forced one-at-a-time/
  mandatory-reason flow Individual has.** That rule was requested specifically for the
  patient/family side; generalizing it to Organisation without being asked would have been
  scope creep, so `OrganisationRequirementsService`'s reject path stays reason-optional,
  matching admin's own applicant-decision UX. Documented here so the asymmetry between the two
  NurseNow account types reads as intentional, not inconsistent.
- **Caregiver-facing:** organisation requirements are shown **merged into the same Jobs / MyJobs
  tabs as admin/individual jobs** — `apps/caregiver-app`'s bottom nav stays at 3 tabs (Profile,
  Jobs, MyJobs), not 4. (An earlier iteration gave organisation requirements their own 4th
  "Organisation Openings" tab as a deliberate separate-section decision; that was reversed on
  explicit follow-up request — a caregiver should only have to check one place.) `JobsScreen`
  fetches both `GET /caregiver/jobs` and `GET /caregiver/organisation-requirements` and renders
  them in one list sorted by post date (newest first), each with its own card
  (`_JobCard`/`_RequirementCard` in `jobs_screen.dart`) — a job and a requirement have too
  little in common to unify into one card, so only the sort/merge wrapper (`_Listing`) is shared.
  `MyAssignmentScreen` (the MyJobs tab) does the same merge for
  `GET /caregiver/jobs/assigned` and `GET /caregiver/organisation-requirements/assigned`, sorted
  oldest-accepted-first, so an accepted organisation requirement is still visible and completable
  (`POST /caregiver/organisation-requirements/:id/complete`) without a dedicated screen. To make
  this merge possible, `GET /caregiver/organisation-requirements` gained a per-caregiver
  `my_application` join (previously absent — the tab existed but never showed "already applied"
  state) and `GET /caregiver/organisation-requirements/assigned` was reshaped from bare
  `organisation_requirement_applications` rows into full requirement records with an embedded
  `my_application` (mirroring `GET /caregiver/jobs`/`.../assigned`'s existing `JobModel`/
  `MyApplicationModel` shape exactly, via a new `OrganisationRequirementWithMyApplication`
  /`OrganisationRequirementAssignedRecord` repository return type) — this is a real backend
  response-shape change, not just a frontend rearrangement. Applying, accepting, and completing
  still hit the exact same organisation-specific endpoints and state machine as before (accepting
  an org requirement flips `caregiver_profiles.verification_status` to `assigned`, sharing the
  field with regular jobs — a caregiver already `assigned` to one can still be accepted onto the
  other, same as being accepted onto two regular jobs at once); only the caregiver-app UI and the
  two GET endpoints' response shapes changed.
- **nursenow-app:** registration branches on account type (Individual vs Organisation) on the
  same `RegistrationScreen`, revealing `organisation_name`/`organisation_type` (dropdown)/
  `city` (dropdown, incl. `others`)/`area` fields only for the Organisation branch, submitting
  via `AuthRepository.registerOrganisation(...)` instead of `register(...)`. Post-login, role is
  decoded client-side from the JWT (`core/jwt_decode.dart`'s `decodeJwtPayload()`, base64url
  decode of the JWT's middle segment — no signature verification, purely to pick a home route)
  since the shared `POST /auth/login/code` endpoint doesn't indicate role in its response body;
  decode failure falls back to Individual for backward compatibility. An Organisation session
  gets its own home route (`/org-home` → `RequirementsPostedScreen`, an always-postable list —
  no live-limit banner, unlike Individual's `JobsPostedScreen`) and posting screen
  (`/org-post-requirement` → `PostOrganisationRequirementScreen`, the "exclusive" org form:
  Type of Nurse dropdown, Accommodation/Food Yes-No toggles, optional Special Skills — no
  About Patient / Job Location sections at all, since those don't apply). Applicant review on
  this screen is the simple non-forced Accept/Reject described above, not Individual's forced
  one-at-a-time flow.
- **admin-web:** one new sidebar tab, **"Rehab/Hospitals"** (`/rehab-hospitals` →
  `OrganisationsListScreen`, mirrors `IndividualsListScreen` exactly: lists every organisation
  account via `GET /admin/organisations` with the same two block levers,
  `PATCH /admin/organisations/:id/block` `{ level: 'job_posting' | 'full', reason }` /
  `.../unblock`). **Organisation requirements themselves have no separate sidebar tab** — an
  earlier iteration gave them their own screen (`AdminOrganisationRequirementsScreen`,
  `/rehab-requirements`), deliberately not folded into `AdminJobsScreen` since
  organisation_requirements is a wholly separate table/model from jobs; that separation was
  reversed on explicit follow-up request — admin now has a **single "Jobs" tab** that fetches and
  merges `GET /admin/jobs` and `GET /admin/organisation-requirements` into one list, sorted by
  post date, each with its own row type (`_JobRow`/`RequirementRow` — too different in shape to
  render as one row, only the sort/merge wrapper is shared, same pattern as caregiver-app's own
  merged Jobs tab, see "Job/Application Flow" above). A **"Posted By"** dropdown (All jobs /
  Hospital / Clinic / Rehab / Patients) narrows the list to one poster type at a time: Hospital/
  Clinic/Rehab fetches only organisation requirements (filtered by `organisation_type`), skipping
  the jobs endpoint entirely; Patients fetches only jobs (filtered by `posted_by_role=individual`),
  skipping organisation requirements entirely; All jobs fetches and merges both, unfiltered by
  poster type. The two data shapes still keep separate dialogs — admin never *creates* an
  organisation requirement (the org posts its own), so "Post New Job" only ever produces a `jobs`
  row; a requirement row's own actions (Applicants — each applicant row gets its own **Profile**
  button, `Navigator.pushNamed('/caregiver-detail', arguments: application.profileId)`, the same
  admin-only full-detail screen a job's Applicants dialog links to — Reject, reason-required,
  pending_review only, and **Edit**, doubling as "Approve" from `pending_review`, editing the same
  Type of Nurse/Number of Vacancies/Duration Type/Preferred Gender/Accommodation/Food/Special
  Skills fields the org itself can set, nothing more — no pricing or scheduling fields, see
  "Organisation" above) are extracted into `apps/admin-web/lib/features/organisation_requirements/widgets/
  requirement_widgets.dart` (`RequirementRow`, `EditRequirementDialog`,
  `RequirementApplicantsDialog`, `RequirementReadOnlyDialog`) and reused by the Jobs screen
  alongside its own job-specific dialogs (`_JobFormDialog`, `JobDetailDialog`,
  `JobReadOnlyDetailDialog`). Tapping a requirement row opens the same read-only-detail-first,
  Edit-button-inside pattern as a job row.
- **Page refresh restores the actual page, not the app's home tab**: all three Flutter apps
  (admin-web, caregiver-app/NurseJobs, nursenow-app) capture
  `WidgetsBinding.instance.platformDispatcher.defaultRouteName` in `main()` **before** `runApp` —
  this reflects the real browser URL/hash (e.g. `#/jobs`) at load time, which `MaterialApp`'s own
  hardcoded `initialRoute: '/'` would otherwise silently discard (the app always enters via a
  fixed root/splash screen first, to run the auth check, and that splash screen used to always
  redirect to a fixed default — `/dashboard`, `routeForStatus()`, or `homeRoute` — once auth
  resolved, with zero awareness of what page the browser was actually on). The captured value is
  threaded down (`AdminWebApp`/`CaregiverApp`/`NurseNowApp` → `buildRoutes()` → `RootScreen`/
  `SplashScreen`, all via a plain `initialDeepLinkRoute` constructor parameter, not a Riverpod
  provider) and, once the session resolves to authenticated, is restored **instead of** the fixed
  default — but only if it's in that app's own hardcoded `_restorableRoutes` safe-list (kept in
  sync with `router.dart` by hand). Routes requiring an argument this bare URL can't supply
  (admin-web's `/caregiver-detail`, `/audit-logs`, `/individual-detail`, `/organisation-detail`,
  all needing a real id) are deliberately excluded from the safe-list and fall back to the fixed
  default, same as before this fix — there's no way to reconstruct a required argument from a
  hash-only URL with this simple named-route setup (no real deep-linking/path-parameter parsing).
  nursenow-app additionally guards against restoring an organisation-only route
  (`/org-home`/`/org-post-requirement`) for an individual session or vice versa. No URL strategy
  change was needed (`usePathUrlStrategy()` is still never called anywhere — all three apps stay
  on Flutter's default hash-based routing, e.g. `#/jobs`) — the fix is purely about not discarding
  the hash Flutter already had access to.

## Rate Card (Salary Guidance)

Two admin-editable salary-guidance grids, one per frequency of care (`rate_card` table, migration
058 — "one row per key" like `app_min_versions`/`otp_auth_settings`, `frequency_of_care VARCHAR(10)
PRIMARY KEY CHECK (frequency_of_care IN ('daily', 'monthly'))`, reusing the existing
`FrequencyOfCare` enum values as the key), shown behind a persistent green "Rate Card" pill button
(icon + visible text label — a bare `currency_rupee` icon alone read as unclear/ambiguous) in the
AppBar of every caregiver-app (NurseJobs) screen and every nursenow-app **Individual**
(patient/family) screen — **deliberately never shown to Organisation (hospital/rehab/clinic)
accounts**, since these guidelines are for individual hiring, not institutional bulk hiring.
Concretely, in nursenow-app the icon appears on `profile_screen.dart`/`jobs_posted_screen.dart`/
`post_requirement_screen.dart`/`edit_requirement_screen.dart` only — it's absent from
`post_organisation_requirement_screen.dart`/`requirements_posted_screen.dart` (Organisation-only)
and from the shared `caregiver_profile_view_screen.dart` (reachable by both account types when
reviewing an applicant) and from `login_screen.dart`/`registration_screen.dart`/`splash_screen.dart`
(role not yet known/no chrome). In caregiver-app it appears on every screen that has an AppBar
except `login_screen.dart` (which has no AppBar at all — a deliberately chrome-less auth screen,
same reason `WhatsAppHelpButton` skips it too), `splash_screen.dart`, and
`update_required_screen.dart` (a non-dismissible blocking screen). This replaced an earlier
single-grid design (migration 052, a strict `id=1` singleton) whose cells manually mixed both
figures per box (e.g. "26000 pm/867 per day") — admin now maintains the two frequencies as fully
independent grids, each with its own title/labels/cells, and both caregiver-app and nursenow-app
show both to the caregiver/individual at once (stacked in the same dialog, not a toggle/tab),
since a caregiver may be weighing either a daily or a monthly engagement.

- **Shape is fixed per grid (3 columns x 1 row), only the text is admin-editable.**
  `column_labels` is always exactly 3 entries, `row_labels` always exactly 1 (the single "Care"
  row); `cells[row][col]` a matching 1x3 grid — every label, cell, and the title are free-text
  strings, not structured amount+unit fields, since the source data mixes plain rates, a range
  with a note ("35000-42000 pm (depending on years of experience)"), and a plain refusal
  ("Caregivers are not suggested") — forcing a rigid numeric shape would lose that. There's no
  add/remove-row/column UI, and no way to add a third frequency — not requested. Originally a 3x3
  grid (3 caregiver tiers: Care / Nursing students-backlogs / Nurses) — migration 059 dropped the
  "Nursing students/Nursing with backlogs" and "Nurses (Nursing completed/Registered/Unregistered)"
  rows from both the daily and monthly grids, keeping only "Care", since the tiering wasn't needed.
  `column_labels` (Companion/Bedside/Critical Care) is untouched.
- **Backend** (`apps/api/src/rate-card/`): `GET /rate-card` is public (no auth), always returns
  both rows as an array — both apps fetch fresh on every icon tap, no caching/global state.
  `GET /admin/rate-card` (both rows, each with `updated_by_name`) and
  `PATCH /admin/rate-card/:frequency` (frequency in the URL path, not the body — the body is just
  `{title, column_labels, row_labels, cells}`) are `ADMIN`/`SUPER_ADMIN`-only; an unrecognized
  `:frequency` 404s with `GEN_002` (mirroring `AppConfigService.adminUpdate`'s handling of an
  invalid platform param), checked before `RATE_001`'s shape validation so a bad frequency never
  masks itself as a shape error. Each update is audit-logged via `AuditAction.RATE_CARD_UPDATED`
  (entityType `'rate_card'`, no `entityId` — `frequency_of_care` is a `VARCHAR`, not a `UUID`, so
  it can't be put in `audit_logs.entity_id`; same pattern as `otp_auth_settings`, which also has a
  non-UUID PK). `RATE_001` covers a malformed `cells` shape (not exactly 1 row of exactly 3
  strings) — checked in `RateCardService`, not via class-validator decorators, since there's
  no clean built-in decorator for a nested `string[][]`; `UpdateRateCardDto.row_labels` also has a
  matching `@ArrayMinSize(1)/@ArrayMaxSize(1)`. Updating one frequency never touches the
  other row.
- **admin-web**: `/rate-card` screen (`features/rate_card/`) renders two independently-editable,
  independently-saveable sections stacked on one page — one per frequency, each its own bordered
  box with its own title field, 3x1 `Table` of label/cell `TextField`s, "last updated by" line, and
  **own Save button** (a separate `PATCH .../:frequency` call per section, not one combined save) —
  not the list-of-dialogs pattern App Versions uses, since a grid doesn't fit well in a cramped
  dialog. `RateCardRepository.get()` returns `List<RateCardWithUpdater>` (always 2, one per
  frequency); `.update(frequency, model)` takes the frequency explicitly since it's no longer part
  of the request body. Reuses the shared `RateCardModel` (`packages/vitacare_shared`, now carrying
  a `frequencyOfCare` field alongside title/labels/cells — excluded from `toJson()` since it's a
  URL path param, not a body field).
- **Mobile apps**: `RateCardButton` (`apps/*/lib/app/rate_card_button.dart`) is duplicated per app
  (not shared via `vitacare_ui`, which is restricted to colors/spacing/micro-widgets only, not
  full dialogs with network calls) — same duplication precedent as `WhatsAppHelpButton`.
  `RateCardRepository.get()` returns `List<RateCardModel>` (always both frequencies); tapping opens
  an `AlertDialog` rendering both grids read-only, stacked with each one's own title as a heading
  and a divider between them; a failed fetch shows a friendly inline error rather than crashing or
  blocking anything, since this is purely informational. Both `RateCardButton` and
  `WhatsAppHelpButton` (both apps) are wrapped in a `Padding(right: 6)` — without it, whichever of
  the two rendered last in an AppBar's `actions` list sat flush against the screen's right edge,
  since both buttons' own internal padding was already trimmed to near zero to fit 3-action AppBars
  (RateCard + WhatsApp + Logout) without overflowing.
- **The mobile Rate Card dialog is responsive to the device's actual width, not a fixed 400px box**
  — `_RateCardDialogState.build()` sizes its content to `(MediaQuery width - 32).clamp(280, 560)`
  and tightens `AlertDialog.insetPadding` to 16px horizontal (from the Material default 40px), and
  `_RateCardTable` uses `FlexColumnWidth` (row-label column at 0.7, each data column at 1) instead
  of the old fixed pixel widths (140px label / 150px per cell) — together this means both the daily
  and monthly cards' full 4-column tables fit within the dialog's own width without ever needing
  the horizontal scroll the old fixed-width table required; long cell text (e.g. a Rate Card range
  with a note) wraps onto multiple lines instead. The outer vertical `SingleChildScrollView` stays
  as a defensive fallback (in case of an unusually long admin-typed value on a very short screen)
  but is not expected to engage on a typical phone, since each card is just a title + a 2-row
  table. This is identical duplicated code in both `apps/justheal-app/lib/caregiver/` and
  `apps/justheal-app/lib/patient_hospital/`'s own `rate_card_button.dart`, same duplication
  precedent as the rest of this button.

## Scope of Work

A single, admin-editable set of 3 cumulative bullet lists — **Companion Care**, **Bedside Care**
("Everything in Companion Care, plus…"), **Critical Care** ("Everything in Bedside Care,
plus…") — stored in the `scope_of_work` table (migration 055, a singleton row like `rate_card`).
Shown to caregivers (NurseJobs) via a per-job **"Scope of Work"** button on `JobDetailCard`
(`apps/justheal-app/lib/caregiver/features/jobs/widgets/job_detail_card.dart`, next to "Show details" —
shared by both the Jobs list and MyJobs, and only rendered when `job.careReceiver != null`), never
shown on Organisation-posted requirements (`_RequirementCard`), which have no `care_receiver` to
derive a tier from — same exclusion `RateCardButton` already applies to Organisation accounts, for
the same "these guidelines are for individual hiring, not institutional bulk hiring" reason.

- **The tier is derived, never manually picked.** `deriveCareTier(CareReceiverModel)`
  (`packages/vitacare_shared/lib/models/care_tier.dart`) reads only `toilet_assistance` and
  `feeding_type` and picks exactly one of `CareTier.companionCare`/`bedsideCare`/`criticalCare`,
  checked highest-tier-first: **Critical Care** if `toilet_assistance` includes `uses_catheter` or
  `others`, or `feeding_type` is `tube_feeding`/`others` ("Others (Cannula etc.)") — any single one
  of these four is enough on its own, regardless of what's selected on the other axis; else
  **Bedside Care** if `toilet_assistance` includes `diapers_bedside_support`; else **Companion
  Care** (the baseline case — `independent` toileting + `oral_feeding`). **`requires_vital_monitoring` and, with one exception, `has_medical_condition`/
  `medical_conditions` do NOT factor into tier derivation — the exception is `pregnancy_japa`, which is always Critical Care (see Medical Condition below)** — both fields are still collected and shown everywhere they were before, they simply no
  longer move the tier or the suggested rate (previously, several specific medical conditions and
  vital monitoring each independently triggered Critical, and any medical condition triggered
  Bedside; that was removed in favor of this Toilet-Assistance/Feeding-Type-only rule, and
  `others` toileting moved from a Bedside trigger to a Critical trigger in the same change). This
  mapping is a product judgment call documented in code comments right at the function, not
  something the backend enforces — reviewable in one place if the intended tiering changes.
  Neither `communication` nor `mobility` (both removed from the product entirely, see their own
  enum entries above) factor into the rule either. The popup shows only the derived tier's bullets, stacked cumulatively with
  every tier below it via `ScopeOfWorkModel.bulletsFor(tier)` — never the full 3-tier table.
- **Backend** (`apps/api/src/scope-of-work/`): mirrors `rate-card`'s exact shape — `GET
  /scope-of-work` is public (no auth, fetched fresh on every button tap); `GET
  /admin/scope-of-work` (adds `updated_by_name`) and `PATCH /admin/scope-of-work` are
  `ADMIN`/`SUPER_ADMIN`-only, audit-logged via `AuditAction.SCOPE_OF_WORK_UPDATED` (entityType
  `'scope_of_work'`, no `entityId`, same non-UUID-PK reasoning as `rate_card`). `SCOPE_001` covers
  an empty tier or a tier containing a blank/whitespace-only bullet — checked in
  `ScopeOfWorkService`, not via class-validator, since `@IsString({each: true})` alone doesn't
  reject blank strings.
- **admin-web**: `/scope-of-work` screen (`features/scope_of_work/`) — unlike Rate Card's fixed
  3x3 grid, each tier here is a **free-length bullet list**: every bullet is its own `TextField`
  with a delete button, plus an "Add bullet" button per tier section, since the 3 tiers have no
  fixed bullet count.
- **Visible in 3 places — caregiver-app, nursenow-app (Individual only), and admin-web — always
  the same derived tier for the same job**, since all 3 read the same `care_receiver` fields
  through the same `deriveCareTier` function and the same admin-editable content. Unlike
  `RateCardButton`/`WhatsAppHelpButton`, `ScopeOfWorkButton` is NOT an AppBar action in any app —
  it takes a `CareReceiverModel` constructor param and lives inline wherever a specific job's
  detail is shown, since which tier it opens depends on that one job:
  - **caregiver-app** (`apps/justheal-app/lib/caregiver/app/scope_of_work_button.dart`): inline on
    `JobDetailCard`, next to "Show details" — shared by the Jobs list and MyJobs.
  - **nursenow-app** (`apps/justheal-app/lib/patient_hospital/app/scope_of_work_button.dart`, own
    `ScopeOfWorkRepository`/`scopeOfWorkRepositoryProvider`, hitting the same public
    `GET /scope-of-work`): inline on `JobsPostedScreen`'s `_RequirementCard`, shown up front
    (not gated behind "Show Full Details") whenever the individual's own posted requirement has a
    `care_receiver` — which it always does once posted, `pending_review` or `active` alike. This
    is what lets "both sides see the same scope of work": an Individual's own posting reuses the
    exact same `jobs`/`care_receivers` rows a caregiver later sees, so the derivation input is
    byte-for-byte identical. Not shown on Organisation's `RequirementsPostedScreen` — organisation
    requirements have no `care_receiver` at all (see "Organisation" above).
  - **admin-web** (`apps/admin-web/lib/features/jobs/widgets/scope_of_work_button.dart` — a
    *separate* file from the mobile apps', since admin-web's own `ScopeOfWorkRepository`
    (`features/scope_of_work/data/`) hits the authenticated `GET /admin/scope-of-work` and returns
    a `ScopeOfWorkWithUpdater` wrapper, not a bare `ScopeOfWorkModel` — the button unwraps
    `.scopeOfWork` before calling `.bulletsFor(tier)`): a labeled row (matching every other
    `_DetailRow` in the dialog) at the bottom of `JobReadOnlyDetailDialog`'s "About Patient"
    section, read-only — an admin can see which tier a job derives to, never override it, since
    the tier is always computed from that job's own care_receiver, exactly like the other two apps.
- **nursenow-app's Post/Edit Requirement screens surface the derived tier directly under the
  Salary ribbon, as a clickable line** — "Based on the requirements you entered, this appears to
  be a `<tier>`." with the tier name itself tappable, opening the exact same Scope of Work dialog
  the standalone `ScopeOfWorkButton` uses. To make this reusable, `apps/justheal-app/lib/
  patient_hospital/app/scope_of_work_button.dart`'s dialog widget was renamed from private `_ScopeOfWorkDialog` to
  public `ScopeOfWorkDialog` (and its `State` class to `ScopeOfWorkDialogState`) — both
  `ScopeOfWorkButton` and `PostRequirementScreen`/`EditRequirementScreen`'s own
  `_buildDerivedTierLine()` construct it directly (`showDialog(builder: (_) => ScopeOfWorkDialog(
  tier: ..., repository: ref.read(scopeOfWorkRepositoryProvider)))`), rather than duplicating the
  fetch/loading/error logic. This replaced the old "You can always negotiate with nurse staff."
  static caption that used to sit in the same spot on the Salary ribbon — removed outright, not
  kept alongside the new line.

## Duty Requirements

A single admin-editable set of 3 independent bullet lists — **24Hrs - Live In**, **12Hrs Day
Shift (8am to 8pm)**, **12Hrs Night Shift (8pm to 8am)** — stored in the `duty_requirements` table
(migration/psql-applied directly like `scope_of_work`/`rate_card`; a singleton row, `id` fixed to
1 by a DB CHECK). Describes what the patient/family must **arrange for the nurse** under each
shift (bedding/meals/supplies, no cooking or household chores, etc.) — a wholly separate concept
from Scope of Work (which describes caregiving **tasks** by care tier, not what the family must
arrange by shift) and from Rate Card (salary guidance). **Unlike Scope of Work's tiers, these 3
lists are NOT cumulative** — each shift stands alone; `DutyRequirementsModel.bulletsFor(dutyType)`
just returns that one shift's own list, no stacking.

- **Backend** (`apps/api/src/duty-requirements/`): mirrors `scope-of-work`'s exact shape — `GET
  /duty-requirements` is public (no auth); `GET /admin/duty-requirements` (adds
  `updated_by_name`) and `PATCH /admin/duty-requirements` are `ADMIN`/`SUPER_ADMIN`-only, audit-
  logged via `AuditAction.DUTY_REQUIREMENTS_UPDATED` (entityType `'duty_requirements'`, no
  `entityId`, same non-UUID-PK reasoning as `rate_card`/`scope_of_work`). `DUTY_001` covers an
  empty list or a list containing a blank/whitespace-only bullet — checked in
  `DutyRequirementsService`, not via class-validator, since `@IsString({each: true})` alone
  doesn't reject blank strings (identical reasoning to `SCOPE_001`). `audit_logs.action`'s DB-level
  CHECK constraint had to be widened (dropped and re-added with `duty_requirements_updated`
  appended) to accept the new action value — the TypeScript/Dart enum additions alone aren't
  enough, since the column itself is constrained.
- **nursenow-app**: `DutyRequirementsInfoButton` (`features/individual/widgets/
  duty_requirements_button.dart`) — a small ⓘ icon button next to "Hours Care Needed" on
  `PostRequirementScreen`/`EditRequirementScreen`, disabled until a shift is actually selected
  (the content is entirely shift-specific, no sensible default to show beforehand). Tapping it
  opens `DutyRequirementsDialog`, which fetches `GET /duty-requirements` fresh on every tap (own
  `DutyRequirementsRepository`/`dutyRequirementsRepositoryProvider`, not cached) and renders
  `dutyRequirements.bulletsFor(selectedDutyType)`. Not shown anywhere else (not on admin-web's job
  form or Organisation's posting screen) — this is patient/family-facing operational guidance for
  a NurseNow Individual posting specifically.
- **admin-web**: `/duty-requirements` screen (`features/duty_requirements/`) — same free-length-
  bullet-list editing pattern as `/scope-of-work` (every bullet its own `TextField` with a delete
  button, plus an "Add bullet" button per shift section), just 3 independent sections instead of
  3 cumulative tiers. `DutyRequirementsRepository.get()` returns a `DutyRequirementsWithUpdater`
  wrapper (hits authenticated `GET /admin/duty-requirements`); `.update()` sends a bare
  `DutyRequirementsModel` to `PATCH /admin/duty-requirements`. Reachable via a "Duty Requirements"
  sidebar nav item (any admin, unconditional — same placement convention as Rate Card/Scope of
  Work) and registered in `root_screen.dart`'s `_restorableRoutes` safe-list (the page-refresh-
  stays-on-page fix — every new static admin-web route needs this).

## Admin Push Notifications

Admin can select any mix of caregiver/individual/organisation accounts and send them a custom
FCM push notification, immediately or scheduled for a future date/time — "admin to many,"
reusing each account type's existing admin-web list screen (with its own existing search/filter)
as the selection UI rather than building a new one.

- **A prerequisite this surfaced: individual/organisation accounts never registered an FCM
  token at all before this feature.** Only caregivers had `PUT /caregiver/fcm-token` +
  caregiver-app's own `FcmService` (`lib/caregiver/core/fcm/fcm_service.dart`, called from
  `SessionNotifier.loadSession()` and the registration screen). Added the same capability for
  the other two roles: `PUT /individual/profile/fcm-token` / `PUT /organisation/profile/fcm-token`
  (both reuse the existing `UpdateFcmTokenDto`, both go through `NotificationsService.registerDevice`
  with no audit log, same as caregiver's own `updateFcmToken` — devices now live in
  `user_fcm_tokens`, see "Push Notifications (who gets what)" below), and a patient_hospital-side
  `FcmService` (`lib/patient_hospital/core/fcm/fcm_service.dart`) that mirrors caregiver's
  exactly except `register({required bool isOrganisation})` takes the role explicitly (patient_
  hospital's `SessionNotifier` already decodes it from the JWT via `_isOrganisationToken` to pick
  which `getMe()` to call — the same boolean is now also passed to `_fcmService.register()` right
  before `loadSession()` returns, mirroring caregiver's `unawaited(_fcmService.register())`).
  `RegistrationScreen._submit()` needed no separate wiring since both its Individual and
  Organisation branches already call `sessionProvider.notifier.loadSession()` immediately after
  registering, which now does this transitively.
- **Backend** (`apps/api/src/admin-push-notifications/`): two new tables, migration 077 —
  `admin_push_notifications` (`created_by`, `title`, `body`, `scheduled_at`, `sent_at`, `status`
  — `pending`/`sent`/`failed`/`cancelled`, `PushNotificationStatus` enum — `recipient_count`) and
  `admin_push_notification_recipients` (`notification_id` FK, plain `user_id` — role-agnostic, no
  FK to any one profile table, since one notification can target a mix of all three account
  types at once). `POST /admin/push-notifications` (`CreatePushNotificationDto` — `title`, `body`,
  optional `scheduled_at` ISO 8601, `recipient_user_ids` array capped at
  `Validation.PUSH_NOTIFICATION_MAX_RECIPIENTS` [5000], same bulk-safety-cap convention as
  `BULK_DELETE_MAX_ITEMS`) creates the row and, if `scheduled_at` is omitted or already in the
  past, sends it in the same request — the response's own `status` reflects whether it actually
  went out (`sent`) or not (`failed`), never an optimistic claim regardless of outcome (`
  AdminPushNotificationsService.create` uses `send()`'s own boolean return to decide which).
  Otherwise it's left `pending` for `AdminPushNotificationsService.processDueNotifications` — a
  `@Cron('* * * * *')` minute-poll (same `@nestjs/schedule` infra `FcmService`'s own daily
  reminder already uses) that finds every `pending` row whose `scheduled_at` has arrived and sends
  it; low enough volume (admin-composed, not a per-user trigger) that a simple poll is plenty, no
  overlap guard needed. Sending resolves the notification's recipient user ids, looks up their
  device tokens (every device each account has registered, via the role-agnostic
  `UsersRepository.listFcmTokensByUserIds`), and calls the
  new generic `FcmService.sendToTokens(tokens, title, body)` (unlike every other `FcmService`
  method, which is always caregiver-only and swallows+logs its own errors, this one throws so the
  caller can mark the notification `failed` rather than silently losing that signal). `GET
  /admin/push-notifications` lists history (paginated, newest first, joined with the creating
  admin's name). `PATCH /admin/push-notifications/:id/cancel` only succeeds on a still-`pending`
  row (`PUSH_001` otherwise) — `AdminPushNotificationsRepository.cancel` does the `status='pending'`
  guard as part of the `UPDATE ... WHERE` clause itself, atomically. Both create and cancel
  audit-log (`AuditAction.PUSH_NOTIFICATION_CREATED`/`PUSH_NOTIFICATION_CANCELLED`, entity type
  `'admin_push_notifications'`) — nothing is audit-logged for the cron's own send/fail transition,
  since that's a system action with no admin attributable to it beyond the original create.
- **admin-web — recipient selection cart**: a plain Riverpod `StateNotifierProvider`
  (`shared/state/recipient_selection_cart.dart`, `recipientSelectionCartProvider`) holding
  `Map<String, SelectedRecipient>` (`userId`, `role`, `displayName`) — deliberately just a provider,
  not tied to any one screen's widget tree, so it persists as admin navigates between the
  Caregivers/Patients-Family/Rehab-Hospitals list screens. Each of those three screens' existing
  `DataTable`/mobile `VitaListCard` rows gained a `Checkbox` (plus a header "select all on this
  page" checkbox for the `DataTable` case, additive via `addAll`/`removeAll` — never replaces
  a selection made on a different page or a different screen) toggling membership — no new
  search/filter UI, reusing each screen's own existing one entirely as asked. `AppShell` gained an
  optional `bottomBar` slot (threaded through to `Scaffold.bottomNavigationBar` on both the
  permanent-sidebar and compact/Drawer layouts) so `RecipientCartBar`
  (`shared/widgets/recipient_cart_bar.dart`) can float pinned below any screen's content without
  each screen having to restructure its own layout — collapses to nothing when the cart is empty.
  When non-empty, it shows a role breakdown ("3 caregivers, 2 patients, 1 organisation selected")
  plus Clear and "Notify Selected" (opens `ComposeNotificationDialog`).
- **admin-web — compose/schedule** (`features/push_notifications/widgets/compose_notification_dialog.dart`):
  title/body fields (capped at `Validation.pushNotificationTitleMaxLength`/`BodyMaxLength`), a
  `SegmentedButton<bool>` for Send Now vs Schedule for later (not `RadioListTile` — deprecated in
  the Flutter version this app is on), and for the latter a date+time picker pair combined into
  one `DateTime`; Send/Schedule stays disabled until title+body are non-empty and (if scheduling)
  a future date/time is picked. On success, clears the cart (starting a new compose should start
  from an empty selection, not silently resend to the same group) and shows a snackbar reflecting
  the actual returned `status` — "sent to N recipient(s)," "could not be delivered — see Push
  Notifications history," or "scheduled for \<date\>," never a blanket "sent."
- **admin-web — history** (`features/push_notifications/screens/push_notifications_screen.dart`,
  `/push-notifications`, new "Push Notifications" sidebar nav item + `root_screen.dart`
  `_restorableRoutes` entry, same conventions as every other static admin-web route): lists every
  past/pending notification (title, message, recipient count, scheduled date/time, status chip,
  who composed it) with pagination; a pending row gets a Cancel action, nothing else is ever
  editable after composing. This screen is read/cancel-only — composing a new notification only
  ever happens via `RecipientCartBar` from one of the three list screens, never from here.

## Push Notifications (who gets what)

One binary, three kinds of person (caregiver, patient/family, organisation), so every push is addressed to an
**account**, never a screen or a device. Admin-composed pushes are described above ("Admin Push Notifications");
this section is the automatic, event-driven ones. English only. Each push is also kept under the person's bell for up to 2 days
(see "Alerts under the bell" at the end of this section). Built in `apps/api/src/notifications/` (`NotificationsService`,
`DutyRemindersService`, `NoApplicantsNudgeService`, and `notification-templates.ts` — all wording, routes and
timing rules live in that one file, pure functions, unit-tested).

- **Devices, not one token per user (migration 087).** `user_fcm_tokens(token PK, user_id → users ON DELETE
  CASCADE)`. A token belongs to exactly **one account at a time**: registering it for another account moves it
  (`UsersRepository.updateFcmToken` upserts), so a phone handed to someone else stops receiving the previous
  account's pushes. An account may have many devices. `users.fcm_token` is **still dual-written** so the previous
  backend release can be rolled back; a later migration drops it. `listFcmTokensByUserIds` /
  `listCaregiverFcmTokens` only return tokens of `is_active` accounts. `DELETE /caregiver/fcm-token`,
  `DELETE /individual/profile/fcm-token`, `DELETE /organisation/profile/fcm-token` (body `{token}`) forget the
  caller's own copy only — the updated app calls it on logout (`FcmService.unregister`, 3 s time-box,
  failures ignored). Old installs never call it; the move-on-register rule covers them once another account
  logs in on that phone.
- **Every automatic push is fire-and-forget.** `void notificationsService.x(...)` — a push failing or being slow
  must never fail or delay the action behind it (`NotificationsService.safe` logs and swallows). The two
  exceptions are deliberate: `registerDevice` awaits the token save (the caller must know it failed), and a
  **full account block awaits `accountBlocked` BEFORE `setActive(false)`** (a deactivated account receives
  nothing, so it must be told first). Tests must wait for in-flight pushes (`settled()` in
  `notifications.e2e-spec.ts`).
- **Payload = notification + `data.route`.** The app (`lib/push/push_handler.dart`) follows a route only if it is
  on its allow-list **and** the matching role is signed in: `/caregiver/jobs|my-jobs|profile` need a caregiver
  session; `/home` an individual; `/org-home` an organisation. Anything else just opens the app. Caregiver
  routes are pushed on top of the current screen; `/home`/`/org-home` replace the stack. A tap while the app is
  closed is held until the splash has restored the session (2-minute lifetime). A push arriving while the app
  is open shows an in-app SnackBar (with "View" when it has a route) — Android shows nothing itself. The
  allow-list is mirrored by `PushRoutes` in `notification-templates.ts`; change both together.
- **Events → who → opens** (`welcome*`, `requirementApproved`, … are the template names):

  | Event | Recipient | Opens |
  |---|---|---|
  | First device of a **just-created** account registers (≤ 10 min old, no device before) | that account (welcome) | Profile / `/home` / `/org-home` |
  | Admin approves/rejects a caregiver | the caregiver (rejection carries the reason) | Profile |
  | Admin approves/rejects a patient's job or an organisation requirement | the poster | `/home` / `/org-home` |
  | Job/requirement goes live (admin posted, admin approved, reactivated) | caregivers, **gender-filtered** (below) | Jobs |
  | Caregiver applies | the poster (patient/organisation only; admin-posted jobs have no app) — first applicant of a 10-min burst, text carries the running total | `/home` / `/org-home` |
  | Poster/admin accepts or declines | the caregiver (decline carries the reason) | MyJobs / Jobs |
  | Caregiver closes their accepted engagement | the poster ("open again" only for jobs; a requirement does not reopen) | `/home` / `/org-home` |
  | Job edited in a way applicants care about (`JOB_APPLICANT_FIELDS`: city, area, duty_type, start_date, salary, frequency, care_duration; requirements: `REQUIREMENT_APPLICANT_FIELDS`) | applicants with status applied/accepted (accepted → MyJobs, applied → Jobs) | MyJobs / Jobs |
  | Patient cancels | applied + accepted caregivers (looked up **before** the cancel rejects them) | Jobs |
  | Admin closes a job / organisation cancels (applications untouched) | caregivers still `applied` ("no longer accepting applications") | Jobs |
  | Admin blocks/unblocks posting or the whole account (patient/organisation) | that account | `/home` / `/org-home` |
  | Live 3 days, nobody ever applied | the poster, **once** | `/home` / `/org-home` |
  | Accepted job starts in ≤ 48 h / ≤ 24 h / ≤ 12 h | the caregiver | MyJobs |
  | Every day 10:00 IST (`DailyCaregiverUpdateService`, migration 090) | **every** active patient/family and organisation device — "N new caregivers joined in the last 24 hours" | `/home` / `/org-home` |
  | Every day 10:30 IST (`DailyPatientUpdateService`, same migration 090 claim table) | ALL active caregivers, whatever their status — "N new patients joined in the last 24 hours" (the **true** count; **no push on a day with 0**) | Jobs |
  | Every day 11:00 IST (`DailyOrganisationJobsUpdateService`, same claim table) | ALL active caregivers — "N new jobs from hospitals, clinics and rehabs" = organisation requirements that went live (`posted_at`, still `active`) in the last 24 h (the **true** count; **no push on a day with 0**; separate from the instant "New Organisation Opening" push) | Jobs |

  The daily number is the real count of caregiver accounts registered in the last 24 h **plus `NEW_CAREGIVERS_DISPLAY_BONUS` (4)** — a deliberate product decision, so the shown figure is not the true count; set the constant to 0 to show the truth. Both numbers are stored in `daily_push_claims.detail`. The day is claimed in SQL before sending (once per IST day across instances; a failed send is not retried that day). Migration 090 must be applied before the backend that uses it.

  A pending_review job being approved by an admin **edit** announces approval only (it has no applicants).
- **Who gets the "new job" push.** `FcmService.sendToAllCaregivers(title, body, { preferredGender })` →
  `UsersRepository.listCaregiverFcmTokens(gender)`: every caregiver who **can actually apply**
  (`APPLY_ELIGIBLE_STATUSES` in `common/apply-eligibility.ts` — `available` or `assigned`, so a caregiver already
  working is included; `unavailable`, `pending_call` and `rejected` are not), whose account is not deactivated or
  deleted. **How recently they used the app does not matter.** The same constant gates the apply endpoints, so the
  push can never reach someone who couldn't apply. **Gender:** a job asking for female goes only to
  `caregiver_profiles.gender = 'female'` (likewise male); no preference → everyone eligible; a caregiver whose
  gender is `other` is excluded by any preference. Same rule as `GET /caregiver/jobs`.
- **Duty-start reminders (`DutyRemindersService`, `*/15 * * * *`, migration 088).** Start = job `start_date` at
  08:00 IST (day/live-in) or 20:00 IST (night). Bands by time left: ≤ 48 h "2 days", ≤ 24 h "1 day", ≤ 12 h
  "You need to go on duty soon. Do not forget!". Each stage is **claimed in SQL before sending**
  (`claimDutyReminder`, `duty_reminder_{2d,1d,12h}_at IS NULL`), so several API instances can't double-send
  (a failed send is therefore not retried); sending a stage also uses up the less urgent ones, so a late
  acceptance gets only the reminder that is true now. Routine stages are held outside **08:00–21:00 IST**
  (`inSendWindow`); the final one still goes out at night if waiting would make it arrive < 1 h before the
  shift (`shouldDefer`). The columns are cleared on (re-)acceptance (`JobApplicationsRepository.decide`) and when
  the job's `start_date`/`duty_type` changes (`resetDutyRemindersForJob`). Organisation requirements have no
  start date, so no duty reminders.
- **No-applicants nudge (`NoApplicantsNudgeService`, `*/30 * * * *`, migration 088).** `NO_APPLICANTS_NUDGE_DAYS`
  = 3 days since `posted_at`, status active, **zero applications ever**, poster is an individual/organisation.
  Claimed via `no_applicants_nudge_at` (set once; cleared by `activate()` so a reposted requirement waits another
  3 days). Only inside the 08:00–21:00 IST window.
- **Migrations.** 087 (`user_fcm_tokens`) and 088 (reminder/nudge columns + index) are additive and idempotent.
  Both are **applied to production** (2026-11-01). Because the deploy order was migration-first, re-run 087 once
  after the new backend is live to pick up tokens the previous release wrote to `users.fcm_token` meanwhile.
  The new backend writes to 088's columns when a poster accepts a caregiver, so 088 must always precede it.
- **Known limits.** The bell keeps alerts only 2 days (no longer history); no per-user opt-out; a claimed reminder whose send fails is lost; the
  pre-existing daily-reminder and admin scheduled-push cron jobs still have no multi-instance guard; dead
  tokens (uninstalled apps) are not pruned; iOS untested; none of this has been exercised on a physical phone.

### Alerts under the bell (2026-11-22, migration 101 — validated in a rolled-back transaction, NOT yet applied; apply it BEFORE deploying this backend)

Every push the backend sends is also stored for each recipient in `user_notifications` (`user_id`, `title`, `body`, `route`, `created_at`, `read_at`) and shown under that person's **bell** — caregiver, patient/family and
organisation alike. An alert stays there until it is **read or 2 days old, whichever comes first** (`USER_NOTIFICATION_LIFETIME_HOURS = 48`): the API only returns unread rows under 48 h, and a nightly job (03:45 IST) deletes
read/expired rows. Stored in `FcmService` (the one place all pushes go through): `sendToUser` stores for the account even if it has no device registered; `broadcastToTokens`, `sendToAllCaregivers` and the 08:00 availability reminder
store for the accounts that own those device tokens (a recipient with no token is not covered for those); admin-composed pushes are stored for every selected recipient in `AdminPushNotificationsService`. Storing is best-effort
and never blocks or fails a push. API (any signed-in role, `JwtAuthGuard` only): `GET /notifications`, `PATCH /notifications/:id/read` (`GEN_002` if not yours / already read). App: `InboxRepository` + `inboxRepositoryProvider` per tree,
merged into `MessagesBellButton` (patient/caregiver: alerts first, then the existing computed messages; badge counts both; polled every 60 s; opening an alert and closing it marks it read on the server and drops it). The
**organisation** now has a bell too (`MessagesBellButton(inboxOnly: true)` on Requirements Posted and Profile): it shows only its alerts, since an organisation has no computed messages.

## Copy and paste in admin-web (2026-11-22)

Flutter web text is not selectable by default. `AppShell` (`shared/widgets/app_shell.dart`) now wraps the content area (both the wide layout and the compact/Drawer one) in a `SelectionArea`, so on every screen that uses it
(all of them except Login) the admin can drag-select and copy text from tables, details and cards. Clicking a row/button still works as before. Not covered: text inside dialogs and bottom sheets (they sit above the
shell), and text fields have always been copyable. Gotcha for tests: `SelectionArea` sorts its selectables using laid-out boxes, so a test that starts a `MaterialApp` on a nested `initialRoute` (Navigator stacks the parent
route underneath, which is never laid out) must give `onGenerateInitialRoutes` a single route — see `settings_screen_test.dart`.

## Admin Insights (activity, usage, drop-off)

admin-web's **Insights** screen (`/insights`, sidebar item right after Error Logs, any admin) answers
"who is using the app and where do people drop off": summary cards plus five tabs — **Active users**
(name/phone/display id/last active, windows 24 h / 48 h / 7 d, optional role filter), **Most used
buttons** (also screens; Today / 7 d / 30 d, optional flow filter), **Never came back** (registered
≥ 24/48/168 h ago and not seen since), **No candidate accepted** (patients/families and
organisations whose postings received applicants but none was ever accepted), and **Caregivers not
applied** (registered, never applied to a job or organisation requirement). Every account row opens
that account's own detail screen (same per-role routing as Tickets/Error Logs).

- **Two new data sources, migration 084** (purely additive, safe to apply before the backend deploy):
  `users.last_seen_at` and an `app_events` table. **Why `last_seen_at` exists:** caregiver/individual/
  organisation tokens never expire, so a user who logged in once and uses the app daily never produces
  another `login` audit row — audit logs can't answer "who was active in the last 24 h". `JwtAuthGuard`
  stamps it fire-and-forget, throttled to once per 5 min per user (`touchLastSeen`; a failed stamp never
  fails the request and is retried on the next one). It was **backfilled from each user's latest audit
  row, falling back to `created_at`**, so "Never came back" is meaningful from day one — but an account
  that uses the app without ever triggering an audited action looks idle until its next request after
  the backend deploy. "Never came back" = `last_seen_at <= created_at + 10 min`.
- **Button/screen telemetry.** `POST /events` (`EventsController`, `OptionalJwtAuthGuard`: works before
  login too, so the login/registration funnel is visible; a bad/missing token is anonymous, never an
  error) takes up to 25 events `{kind: 'screen'|'tap', flow, screen, action?, occurred_at?}` with strictly
  pattern-validated identifiers (nothing a user typed can ride along). Device timestamps are clamped to
  "last 24 h, never future" by `InsightsService`. Rows older than 90 days are purged daily (3:30 AM IST).
  `app_events.user_id` is `ON DELETE CASCADE`.
- **App side** (`lib/analytics/analytics.dart`, one facade for both trees): `Analytics.tap(flow, screen,
  action)` for screen-specific buttons, `Analytics.tapHere(action)` for widgets shared across screens
  (Rate Card, Help, A+, messages bell, Scope of Work, logout, Forgot PIN…) which are attributed to the
  current location kept by `AnalyticsNavigatorObserver`. Events are buffered and sent every 15 s, when 25
  accumulate, and on app pause; bounded to 200 per channel (oldest dropped while offline); every failure
  swallowed; **a complete no-op until `Analytics.init`** (so no widget test needs setup). There are **two
  channels** because the merged binary has two independent sessions — `flow == 'caregiver'` goes through
  the caregiver tree's own API client/token, everything else through the host's. Flows: `auth`,
  `individual`, `organisation`, `caregiver` (`analyticsFlowForRoute` in `patient_hospital/app/app.dart`;
  the shared `/profile` route follows the logged-in role). The observer counts only named **`PageRoute`s**
  (opening/closing a dropdown, dialog or bottom sheet is not a screen view) and de-duplicates the same
  screen within 2 s (the splash screen and `SessionWatcher` can both redirect to `/login`). Unnamed pushed
  screens aren't reported as screens; their buttons still report taps.
- **Known limits.** Activity/button numbers only exist from the first release that ships the tracker —
  older app builds report nothing (a 404/old backend is swallowed, verified). Pre-login taps have no
  countable people, so the report shows a dash. "No candidate accepted" lists posters who *received*
  applicants; a posting nobody applied to is deliberately not listed.
- **Deploy order:** apply migration 084 (done on the shared DB) → deploy the backend → deploy admin-web →
  ship the app build. The admin screen works (with empty usage tabs) before the app ships.
- **App versions tab — who is on which app version (migration 100 — written and validated in a rolled-back transaction, NOT yet applied; apply it BEFORE deploying this backend).**
  `users.app_platform` / `app_version` / `app_version_seen_at` are filled by the **server**, not sent as a header: `AppConfigService.checkVersion` (the app's version check) calls
  `UsersRepository.recordAppVersion` whenever the caller is identified (valid token via `OptionalJwtAuthGuard`) — whatever the audience and whether or not an update is required, fire-and-forget,
  one write at most per hour unless the version changed. Who identifies themselves: any build's **launch** check for patients/organisations (the host API client attaches its token), and the new
  `VersionGate` for **everyone at every sign-in/restore** (including caregivers, whose launch check is anonymous). So an old caregiver build reports nothing until it is updated; an old
  patient/organisation build reports at its next launch once the API is deployed. Accounts with no version known are "Not reported yet". Admins are never counted.
  Insights → **App versions** tab (any admin, incl. read-only): version tiles per platform+version (counts by caregivers / patients-families / organisations, flagged **Below the minimum** against that
  platform's current minimum — a short version like "1.2" counts as 1.2.0, compared numerically), the minimums set, a **Not reported yet** tile, tap a tile to list who is on that version, filters
  Everyone / Below the minimum / Not reported yet plus account type, each row Call/WhatsApp + opens the account. API: `GET /admin/insights/app-versions/summary` and `/accounts`
  (`InsightsRepository.appVersionSummary`/`listAccountsByAppVersion`; the version-compare SQL `versionParts()` mirrors `common/app-version.ts#isBelowMinVersion`, which Force-upgrade also uses).
  Note: "below the minimum" is against the platform's minimum, regardless of who that minimum is aimed at.
- **Login problems tab ("Can't log in", migration 086).** Every *failed* phone login is recorded in
  `login_attempts` (`phone` as typed, `user_id` when the number has an account, `app`, `method`, `reason`,
  ip, user agent; **the PIN/OTP tried is never stored**; purged after 30 days; `ON DELETE CASCADE`).
  Reasons (`LoginFailureReason`, TS + Dart): `wrong_pin`, `unknown_account`, `wrong_app` (a patient/
  organisation number used on the caregiver login — shown with what the account actually is),
  `account_deactivated`, `otp_invalid`/`otp_wrong`/`otp_locked` (login OTPs only; a failed *registration*
  OTP is not a login failure). Recorded by `AuthService.loginCode`/`loginOtp` and `OtpService.verify` through
  `LoginAttemptsService.recordFailure` — fire-and-forget and swallow-all so recording can never change or
  delay a login's own result. **The unified login's first leg is deliberately not counted:** JustHeal's one
  login screen tries the patient/organisation bucket first and falls back to the caregiver bucket on
  "no account", so a caregiver's normal login always produces one bucket miss before succeeding
  (`AuthService.recordMissingAccount` skips a `nursenow` miss when a caregiver account exists on that
  phone; the caregiver attempt that follows is judged on its own). The report
  (`GET /admin/insights/login-problems`, default `status=locked_out`, window ≤ 30 d) is one row per phone
  with attempt counts, last reason, and the account behind it if any; **a person is "recovered" once they
  have any activity or a successful login after their last failure, or — for a number that had no
  account — registered afterwards**, so the default list is only people still stuck. Every account report
  in Insights (not just this one) now has **Call/WhatsApp** buttons (`ContactButtons`). Summary card:
  "Can't log in" (still stuck, last 7 days).

## Actionable Error Logs (who it hit, what they were doing, follow-up)

admin-web's **Error Logs** screen is now a follow-up tool, not just a log: two tabs under the daily
request/error counters. **Errors** — Open/Resolved/All filter (defaults to **Open**), search on path or
message, each row showing the customer (display id · name), their phone, a **Call** (`tel:`) and
**WhatsApp** (`wa.me`) button, and **Resolve**; the detail dialog adds the *real request data*, client
(user agent), IP and stack, with the person's name linking to their own detail screen. **Affected users**
— one row per signed-in person who hit an error (most recent first): phone + Call/WhatsApp, open/total
error counts, last error; **View errors** jumps to the Errors tab narrowed to that person, **Mark
contacted** resolves all their open errors in one go ("I called them", optional note). A person drops off
the default "With open errors" view once everything of theirs is resolved.

- **Migration 085** adds to `error_logs`: `request_context` (JSONB), `user_agent`, `status`
  (`open`/`resolved`, existing rows start open), `resolved_at/by`, `resolution_note`, and extends the
  `audit_logs.action` CHECK with `error_log_resolved` (`AuditAction.ERROR_LOG_RESOLVED`, TS + Dart).
- **Request data is sanitized before it is stored** (`sanitizeRequestContext`, applied in
  `GlobalExceptionFilter`): `{query, params, body}` with anything secret-shaped replaced by `[redacted]`.
  A key is secret if **any of its snake/kebab/camel-case words** is `pin`, `code`, `password`, `passcode`,
  `token`, `secret`, `authorization`, `otp`, `aadhaar`, `cvv` or `signature` (so `current_code`,
  `access_token`, `newCode` are redacted but `shipping_area`/`medical_conditions` are not — word match,
  not substring). It is also bounded (depth 4, 40 keys, 20 array items, 300-char strings, 8 KB total,
  falling back to a small preview) so one hostile request can't bloat the table. Phone numbers and the
  rest of the business payload are kept on purpose — that is the "real data" an admin needs. Rows are
  still purged after **7 days** (resolved or not) by `ErrorLogsService.purgeExpiredLogs`.
- **Endpoints** (admin/super_admin): `GET /admin/error-logs` gained `status`/`user_id`/`search` (default
  `status=all`, so existing callers are unchanged); `GET /admin/error-logs/affected-users`;
  `PATCH /admin/error-logs/:id/resolve` (idempotent: an already-resolved error is a no-op with no second
  audit entry and the first note kept — the `status = 'open'` guard is in the `UPDATE` itself);
  `PATCH /admin/error-logs/users/:userId/resolve`. Both resolves are audit-logged against the affected
  person.
- **What it deliberately does not capture**: only *unexpected* server errors land here (see migration 082) —
  not ordinary coded 4xx outcomes such as a wrong PIN (`AUTH_008`) or an unknown account. A person who can't
  log in therefore won't appear; that would be a separate "failed attempts" report.
- Call/WhatsApp go through `shared/widgets/contact_actions.dart` (`uriLauncher` is swappable so tests
  capture the URI instead of leaving the app).

## Read-only Admin role (`read_only_admin`)

A third back-office role beside `admin`/`super_admin`, created by a super admin from Admin Management ("Role" dropdown in Create Admin; `POST /admin/users` takes an
optional `role`, default `admin` — omitted for a plain admin, so that request is unchanged). **It is additive: `admin` and `super_admin` behave exactly as before.**
Migration 089 only widens `users_role_check`; the role falls into the `admin` bucket of `users_phone_app_bucket_key` (the CASE's ELSE) and logs in through the same
email/password endpoint (`isAdminAccountRole`, `common/admin-roles.ts`).

- **What it can do.** View everything an admin can **except** Settings (rate card, scope of work, duty requirements, app versions, maintenance, login/OTP settings,
  audit-log retention, job settings), NurseNow/NurseJobs Messages and Push Notifications. Writes are limited to an allow-list: internal notes (caregiver/patient/
  organisation/job), PIN reset (all three account types), resolve tickets, **approve** jobs (`PATCH /admin/jobs/:id/approve`) and approve an organisation requirement
  (a **bare/empty** `PATCH /admin/organisation-requirements/:id`), and reports/Rejections/Error Logs/Insights/Audit Logs reads. It cannot post, edit, reject or close
  jobs, accept/reject applicants, edit profiles, change caregiver status, block accounts, resolve error logs or send pushes.
- **Enforcement is one place on the API**: `RolesGuard` lets it through wherever `admin` would pass, then `isAllowedForReadOnlyAdmin(method, routePattern, body)`
  (`common/guards/read-only-admin.policy.ts`) decides — admin GETs allowed except the blocked-prefix list, writes refused (`AUTH_018`, 403) unless on the allow-list.
  Routes that list only `super_admin` stay closed (`AUTH_007`). A **new admin GET is readable by default**; add a settings-like GET to `BLOCKED_READ_PREFIXES`, and a new
  write it needs to `ALLOWED_WRITES`. The org-requirement approve is a bare PATCH because the guard runs before validation and sees the raw body — the client's usual
  Approve sends every field, so `AdminOrganisationRequirementsRepository.approveWithoutChanges` (empty PATCH) is used when `isReadOnlyAdminProvider` is true.
  The service narrows the two "approve" writes further, since the guard can't see current state: a caregiver may only go `pending_call → available`
  (`AdminService.updateStatus`) and an organisation requirement may only be approved while `pending_review` (`adminEditRequirement`) — never reopening a closed one —
  both `AUTH_018` otherwise.
- **admin-web** only hides what would be refused: `isReadOnlyAdminProvider` / `HideForReadOnly` (buttons), `BlockedForReadOnly` (route wrapper for Settings, messages,
  push, Admin Management in `router.dart`), sidebar items in `AppShell`. The API is the real gate; a missed button just shows the `AUTH_018` message.
- **Session length: 4 hours, no renewal.** A read-only admin's access token expires after `READ_ONLY_ADMIN_TOKEN_TTL` seconds (default 14400); its refresh token is capped
  to the same time and `AuthService.refresh` refuses them (`AUTH_006`), so the session can never be extended — they log in again. admin-web now handles a mid-session
  expiry for every admin role: `AuthInterceptor` calls `onSessionEnded` on a 401 `AUTH_005`/`AUTH_004`, which clears the session, shows "Your session has ended" and
  navigates to `/login` via `adminNavigatorKey` (`core/navigation.dart`). Plain admins' 6-month tokens are unchanged, they just get the same redirect if one ever expires.
- **Applied to production already:** migration 089 (2026-11-14). Deploy order for the rest: API → admin-web.

## Feedback (patient/family <-> caregiver)

Overall feedback — 1-5 stars plus an optional comment of at most 200 characters (`Validation.FEEDBACK_COMMENT_MAX_LENGTH`, both shared packages) — that a patient/family
and a caregiver leave each other. **Per engagement** (one caregiver on one job = one `job_applications` row), never per salary cycle. One feedback per person per
engagement. **Both sides can change the feedback they wrote** (`PUT .../feedback`, any time, even after the caregiver was rejected or closed duty — it was eligible when first
written; one feedback each, replaced in place, no history kept). Nobody can delete. Patients/families and caregivers only; organisations are not included yet.

- **Who may write (server-side only, `FeedbackService` + `canLeaveFeedback` in `apps/api/src/feedback/`):** the caregiver was accepted (`accepted_at` set) AND the work
  has started — the agreed **start date has arrived** (<= today IST). Never-accepted, accepted-but-not-started and
  accepted-then-instantly-rejected do not qualify; a caregiver rejected or closed out AFTER the work started still does (feedback stays possible). `FEEDBACK_001` = not
  eligible yet (also: an admin-posted job has no family to rate), `FEEDBACK_002` = already written. The apps only decide whether to SHOW the button
  (`feedbackEligible` in `vitacare_shared`), from `accepted_at` + `agreed_start_date` already in their payloads.
- **Storage (migration 096):** `engagement_feedback` (`application_id` FK cascade, `author_role` `individual`|`caregiver`, `author_user_id`, `about_user_id`, `rating`,
  `comment`), `UNIQUE (application_id, author_role)`. Also adds `feedback_submitted` to the `audit_logs.action` CHECK (`AuditAction.FEEDBACK_SUBMITTED`).
  **Apply 096 BEFORE deploying this backend**: the caregiver `assigned`/`history` payloads and the patient applicant list now select from this table, so they 500 without it.
- **Visibility (changed 2026-11-21):** (1) a **caregiver's feedback about a patient/family is private** — the patient never sees it and is never pushed about it
  (`FeedbackService.stateFor` returns `received: null` for the patient; the patient's applicant list sends `their_feedback: NULL`; no push on submit; the patient app ignores it too).
  (2) A **caregiver sees the family's STAR RATING about them but never the written comment** (`stateFor` nulls the comment for the caregiver; `feedbackSql(alias, 'individual', false)`
  puts `comment: NULL` into the caregiver's `my_application.their_feedback`; the app's "Feedback about you" block renders stars only). A caregiver still sees their OWN feedback in full,
  and a patient still sees (and can change) their own rating + comment. (3) **Only admin sees both rating and comment of everything, and only a full admin can modify**:
  `PATCH /admin/feedback/:id` (`FeedbackService.updateForAdmin`, any feedback either direction, rating + comment, empty comment clears it, audit-logged with the old rating, nobody
  notified); a `read_only_admin` can read `GET /admin/feedback` but the write is refused by the policy. admin-web's Feedback screen has an Edit button per row (hidden for read-only).
  No public ratings or averages. Nothing is shown on profiles.
- **API:** patient `GET`/`POST`/`PUT /individual/requirements/:jobId/applications/:applicationId/feedback` (PUT = change your own: `FEEDBACK_003` if you have none, audit-logged with the
  old and new rating, **no second push**, no "edited" marker or timestamp is stored), caregiver `GET`/`POST`/`PUT /caregiver/jobs/:id/feedback`
  (`{can_give, can_edit, reason, mine, received}`; body `{rating 1-5, comment?}`), admin `GET /admin/feedback` (`author_role`, `rating`, `search` incl. `NUR-`/`PAT-` ids;
  read-only, so a `read_only_admin` can read it). The apps get `my_feedback`/`their_feedback` inside the caregiver's `my_application` and the patient's applicant rows
  (`feedbackSql` in `database/repositories/engagement-feedback.sql.ts`); the caregiver's `job_poster` carries `is_family` so the app knows a family exists to rate.
- **Side effects:** audit `feedback_submitted` (rating only, not the comment) and, for the PATIENT's feedback only, a push to the caregiver ("You received feedback", no text in the push; opens MyJobs). A caregiver's feedback sends no push to the patient. The push to the caregiver is immediate and carries the star count ("the family rated you 4 stars out of 5", `feedbackReceived(displayId, rating)`), never the comment; it is sent on the first rating only (a later change by the patient sends no second push).
  A caregiver deleting their account also deletes the feedback they authored (`CaregiverService.deleteAccount`); patient deletion removes it via the cascade.
- **Apps:** `FeedbackSection` + `showFeedbackSheet` (bottom sheet, keyboard-safe) duplicated per tree (`lib/patient_hospital/features/individual/widgets/feedback_widgets.dart`,
  `lib/caregiver/features/jobs/widgets/feedback_widgets.dart`). Patient: "Rate this caregiver" on the accepted caregiver card and on the salary page. Caregiver: "Rate this
  family" on Selected and Past cards of family-posted jobs. admin-web: sidebar **Feedback** (`/feedback`, in `_restorableRoutes`), read-only list with filters.
- **Caregiver overall rating (2026-11-21) — reverses the earlier "no ratings on profiles".** A caregiver who has been rated by patients/families shows an **overall rating = the average of those stars + 1.5 stars, never above 5** (so an average of 3.5 or more shows as 5, and an average already at 5 stays 5), one decimal; **nothing is shown until she has at least one rating**. Only the patients' ratings count (never a caregiver's feedback about a family). Rule in one place per layer: `overallRating()` (`apps/api/src/feedback/overall-rating.ts`, `OVERALL_RATING_BONUS = 1.5`) for the profile payloads, and the identical SQL fragment `overallRatingSql(profileIdExpr)` (`engagement-feedback.sql.ts`) for the applicant lists — change both together. Sent as `overall_rating` on `GET /caregiver/profile`, the applicant profile patients/organisations open (`CaregiverService.getApplicantProfile`), `GET /admin/caregivers/:id`, and on every applicant row of the patient's and the organisation's applicant lists (`JobApplicationModel`/`OrganisationRequirementApplicationModel.overallRating`, `CaregiverProfileModel.overallRating`). Shown as **five stars in a half-circle arc over her picture** (`VitaRatingArcAvatar`, `packages/vitacare_ui`; fills left to right in half-star steps) plus "Overall rating: 4.5 / 5" on: her own profile (header with picture), the profile patients/organisations open, admin-web's caregiver detail, the accepted-caregiver card and the candidate tiles (patient and organisation) — so a well-rated caregiver is recognisable at a glance. Individual comments stay private (see Visibility above).
- **Not built (deliberately):** delete, an "edited" marker/history, admin hide/moderation, public averages, organisations, double-blind reveal, profanity filter. Admin hide is the first follow-up if abuse appears.

## Sharing the app (invite a friend)

Anyone with the app can invite others in two taps. No backend, no database, no account change; one new dependency (`share_plus`, `apps/justheal-app/pubspec.yaml`).

- **Code (`apps/justheal-app/lib/share/`, used by both trees):** `share_messages.dart` (pure: `appInviteMessage(ShareAudience)`, `jobShareMessage(JobModel)`, `appStoreLink`),
  `share_service.dart` (`shareViaWhatsApp` = `https://wa.me/?text=<message>` via `shareUrlLauncherProvider`, falling back to the OS share sheet via `shareSheetProvider`
  when WhatsApp can't open; `shareViaSheet`; both providers are overridable in tests), `share_app_card.dart` (`ShareAppCard`, `ShareJobButton`).
- **Message wording** depends on who shares (caregiver / patient-family / organisation), English only. The text never contains a name, phone number, address or patient detail.
  A job share carries only the shift, city and the salary when it is a plain number (a sentence-style salary is left out).
- **The link** is the plain Play Store page, `https://play.google.com/store/apps/details?id=in.vitacasahealth.justheal` (Android only for now; iOS untested) — no `referrer`/UTM
  parameters, so it is as short as that page's address can be and looks clean in a chat (it used to carry `&referrer=utm_...`; removed on request). The Play Console therefore cannot tell
  installs from shares apart from other installs, and nobody can be credited with an install. A shorter link would need our own domain redirect (e.g. `vitacasahealth.in/app`).
- **Where it appears:** a full `ShareAppCard` on each Profile screen (caregiver: top of the profile; patient/organisation: below the PIN); a compact one on caregiver My Jobs ->
  Selected once they hold a job, and on the patient's Requirement Posted screen once someone has applied; a **Share this job on WhatsApp** link on caregiver job cards in the
  browse list only (`JobDetailCard(showShare: true)`); and after sending feedback the thank-you snackbar has a "Share JustHeal" action. Taps are counted by `Analytics.tap`
  (`share_app_whatsapp`, `share_job_whatsapp`, `share_app_after_feedback`, `*_fallback`).
- **Not built:** short link on our own domain (+ iOS/App Store redirect and a WhatsApp preview card), per-person referral codes and an admin "who brought whom" view, QR code, rewards.

## Support Tickets ("Forgot PIN")

There's no OTP/email PIN reset (see "No OTP" above — phone login has no OTP, and this doesn't
add one). Instead, a "Forgot PIN?" link on any login screen (caregiver, individual/organisation's
shared login screen) creates a support ticket; admin reviews it in a new admin-web "Tickets"
screen, verifies the requester's identity out of band (a phone call, same as every other identity
check in this product), then resets their PIN using the existing admin Reset PIN action on that
account's own detail screen (see "Admin-initiated phone-number change"/PIN-reset bullets
elsewhere in this doc).

- **Backend** (`apps/api/src/tickets/`): one new table, migration 078 — `support_tickets`
  (`user_id` FK → `users`, deliberately role-agnostic since a ticket can come from a caregiver,
  individual, or organisation account; `type` — a `TicketType` enum, currently only
  `forgot_pin`, kept as its own enum rather than a hardcoded string so a future ticket type never
  needs a migration to the CHECK constraint's shape; `status` — `TicketStatus.open`/`resolved`;
  `phone`; `notes`; `created_at`/`resolved_at`/`resolved_by`). `POST /auth/forgot-pin`
  (`TicketsController`, no `JwtAuthGuard` — reachable before the user can authenticate at all;
  `ForgotPinDto { phone }`) resolves the account via the existing `UsersRepository
  .findByPhoneAnyRole` (phone is globally unique across every registration-facing role — see
  "Phone number is now globally unique" above — so this never needs an `app`/bucket parameter the
  way login does), 404s with the existing `AUTH_002` ("no account found with this phone number")
  if nothing matches — same error login already surfaces for this exact case, so this never
  confirms or denies an account's existence any more precisely than login already does. If the
  resolved account already has an open `forgot_pin` ticket, that one is reused (returns a
  slightly different message) rather than accumulating duplicates from repeated taps.
  `GET /admin/tickets` (`AdminTicketsController`, paginated, optional `status` filter) and
  `PATCH /admin/tickets/:id/resolve` (`ResolveTicketDto { notes? }`, only succeeds on a still-open
  ticket — `TICKET_001` otherwise, same "guard baked into the `UPDATE ... WHERE`" convention as
  `AdminPushNotificationsRepository.cancel`) are admin-only. Both ticket creation and resolution
  are audit-logged (`AuditAction.SUPPORT_TICKET_CREATED`/`SUPPORT_TICKET_RESOLVED`, entity type
  `'support_tickets'`) — creation logs `userId` as the *resolved account's* own user id (same
  "self-service event, logged against the account it happened to" convention as `registration`/
  `login`), resolution logs `userId` as the admin and `targetUserId` as the ticket's requester.
  `TicketsRepository.list`'s query resolves the requester's display id the same way
  `AuditLogsRepository`'s target resolution does (see "Audit Logs target/entity display ids"
  above) — `LEFT JOIN` all three of `caregiver_profiles`/`individual_profiles`/
  `organisation_profiles` on `user_id`, since a ticket's user has exactly one role and therefore
  at most one of `caregiver_number`/`patient_number`/`org_number` is ever non-null.
- **admin-web** (`features/tickets/`): new "Tickets" sidebar nav item + `/tickets` route (+
  `root_screen.dart` `_restorableRoutes` entry, same convention as every other static route) —
  lists tickets (requester name/role/display id/phone, type, status, opened date, who resolved
  it), defaulting to the Open filter, with a Resolve action (optional notes, via a dialog) on each
  open row. Tapping a row's requester opens that account's own detail screen
  (`CaregiverDetailScreen`/`IndividualDetailScreen`/`OrganisationDetailScreen` depending on role —
  same per-role routing as `openAuditTargetDetail` in `audit_entry_cells.dart`), so admin can jump
  straight from the ticket to resetting that account's PIN.
- **Mobile**: `ApiRoutes.forgotPin`, and a `forgotPin(phone)` method on each app's own
  `AuthRepository` (caregiver's and patient_hospital's — both just POST and return the backend's
  own message string, shown as-is). A small `showForgotPinDialog()` helper is duplicated per app
  (`lib/caregiver/app/forgot_pin_dialog.dart` / `lib/patient_hospital/app/forgot_pin_dialog.dart`
  — same duplication precedent as `RateCardButton`/`WhatsAppHelpButton`) — pre-fills the phone
  field from whatever's already typed into the login screen's own phone field, and on submit
  shows the returned message via a `SnackBar`. A "Forgot PIN?" `TextButton` sits right below the
  PIN field on both login screens (PIN-mode only — OTP mode has no PIN to forget).
- **Welcome screen + separate log-in screen (patient_hospital only, explicit request).** The shared login screen used
  to carry both the "New here? Register as:" rows and the phone/PIN form. They are now two screens:
  `WelcomeScreen` at **`/login`** (logo, the three register-as rows, and a small "Already registered? Click here"
  button pinned at the bottom) and `LoginScreen` at **`/sign-in`** (the unchanged log-in form — PIN or OTP mode,
  Forgot PIN, caregiver fallback — with a bare back arrow). `/login` deliberately stays the welcome screen's route
  because the splash redirect, every logout and `SessionWatcher` already navigate there. Both live in
  `features/auth/screens/login_screen.dart` and share `_AuthHeader`. Register-row analytics are reported as screen
  `welcome`, the new button as `already_registered`. Caregiver's own `/caregiver/login` is untouched.
- **Sessions are permanent on a device.** Caregiver/individual/organisation access tokens have no `exp`; the app only
  logs out on an explicit Logout (Profile button or the hidden triple-tap on the title), or when the server answers
  `AUTH_004` (account deactivated/deleted) or `AUTH_005` (invalid token / account gone). Network and 5xx errors never
  clear the token (`SessionNotifier.loadSession` retries, then shows a retry state). Uninstalling clears app storage,
  so a reinstall needs a fresh login.

## Account Deletion

**Hidden in the app for now (2026-11):** the "Delete My Account" button is not shown on any Profile screen (`kShowDeleteAccount = false` in each tree's
`delete_account_dialog.dart`; set it to `true` to bring it back). The dialog, the three `DELETE .../account` endpoints and the anonymize-in-place logic below are all
still in place. **Google Play requires an in-app way to delete an account (plus a web link in the Data safety form) for any app that lets users create one**, so
check this before the next store review.

A self-service "Delete My Account" option on the Profile screen of all three account types
(caregiver, individual, organisation) — built for Play Store's account-deletion requirement
(an app that allows account creation must also let users delete their account and data, either
in-app or via a documented web process). Deletion requires re-entering the login PIN first (the
only re-auth step anywhere in this product's self-service flows), since it's irreversible.

- **Anonymize-in-place, never a hard delete.** `UsersRepository.anonymizeAndDeactivate(userId,
  client?)` overwrites `phone` (tombstoned to `del_<first 16 hex chars of the user's own id>` —
  always unique with no DB round-trip, and short enough for the `VARCHAR(20)` column),
  `full_name` ('Deleted User'), `email`, `code_hash`, and `fcm_token` (all `NULL`; its rows in
  `user_fcm_tokens` are deleted too), and sets
  `is_active = false` plus a new `deleted_at` timestamp (migration 079) — it never removes the
  `users` row. A hard delete was ruled out: `job_applications`, `audit_logs`, `support_tickets`,
  and the admin-notes tables all carry FK references to `users.id` that belong to *other*
  people's own records (e.g. a patient's accepted-applicant history), so deleting the row would
  either orphan those or cascade-destroy data that isn't the deleting account's to remove.
  `is_active = false` immediately locks the account out of every further authenticated request
  via the existing `JwtAuthGuard` (same mechanism as an admin-initiated full block/deactivation —
  non-expiring caregiver/individual/organisation JWTs are re-checked against the DB on every
  request, within a 30s cache window), so there's no separate token-revocation step needed.
- **Role-specific PII is each service's own responsibility** — `UsersRepository` only ever
  touches `users`. `CaregiverService.deleteAccount` additionally calls
  `CaregiverProfilesRepository.anonymizeDocuments` (nulls `selfie_photo_url`/
  `qualification_document_url`/`aadhaar_document_url`, resets `other_document_urls` to `'[]'`)
  inside the same `withTransaction` as the users-row update, then — **after** the transaction
  commits, since the DB side already satisfies the deletion and a storage failure must never
  block it — reads every version ever uploaded for that profile via
  `CaregiverDocumentsRepository.listByProfileId` (the full history, not just the current
  selfie/Aadhaar/qualification/other URLs) and removes each one from Supabase Storage via
  `UploadService.deleteFile`, best-effort (`.catch(() => {})` per file — a storage cleanup
  failure is swallowed, never surfaced to the caller).
  `OrganisationService.deleteAccount` additionally calls
  `OrganisationProfilesRepository.anonymizeContactPerson` (the contact person is an individual,
  so their name is anonymized same as `users.full_name`) — `organisation_name`/
  `organisation_type`/`city`/`area` describe the business entity itself, not a person, and are
  left intact as a business record. `individual_profiles` carries no PII beyond what's already on `users`.
  **Both `IndividualService.deleteAccount` and `OrganisationService.deleteAccount` also permanently
  delete the requirements the account posted**, in the same `withTransaction` as the anonymize:
  `JobsRepository.deleteAllByPostedBy` (jobs + their `care_receivers` — the patient's name and
  medical details — with applications/admin-notes cascading) and
  `OrganisationRequirementsRepository.deleteAllByPostedBy`. Both return the caregiver profile ids
  that held an `accepted` application, and `CaregiverProfilesRepository.releaseIfNoAcceptedWork`
  puts those back from `assigned` to `available` unless they still hold another accepted
  job/requirement. A hard delete of *content the account posted* (every FK to
  jobs/requirements/care_receivers cascades); the `users` row itself stays anonymized.
- **Backend**: `DELETE /caregiver/account` / `/individual/account` / `/organisation/account`,
  each role's own controller, all taking the same `DeleteAccountDto { code }` (in
  `caregiver/dto/`, reused by individual/organisation same as `UpdatePhoneDto`/`UpdateCodeDto`).
  The PIN is checked in the service layer (`bcrypt.compare` against the stored `code_hash`),
  throwing the existing `AUTH_008` ("Invalid code") on a mismatch — the same code login uses, not
  a new one, since it's the same kind of failure. Audit-logged via the new
  `AuditAction.ACCOUNT_DELETED` (entity type `caregiver_profiles`/`individual_profiles`/
  `organisation_profiles`, matching whichever account was deleted) — this is the one case where
  the audit log entry survives the very account it's about, since audit rows are an internal
  VitaCasaHealth record of what happened, not data collected from the user that deletion is
  expected to remove (see the Privacy Policy's retention wording).
- **Mobile**: each repository (`ProfileRepository`/`IndividualRepository`/
  `OrganisationRepository`) gained a `deleteAccount(code)` method (`ApiRoutes.caregiverAccount`/
  `.individualAccount`/`.organisationAccount`). `showDeleteAccountDialog()` is duplicated per app
  (`lib/caregiver/app/delete_account_dialog.dart` / `lib/patient_hospital/app/
  delete_account_dialog.dart`, the latter taking `isOrganisation` to pick the right repository —
  same duplication precedent as `RateCardButton`/`WhatsAppHelpButton`/`ForgotPinDialog`) — a
  dialog collecting the PIN with a bold warning, calling the delete itself and showing a wrong-
  PIN error inline (same retry-without-closing pattern as `ForgotPinDialog`), returning `true`
  only once the account is actually gone. The caller (`ProfileViewScreen`/`ProfileScreen`) is
  what then calls `sessionProvider.notifier.logout()` (purely local — clears stored tokens, no
  backend call, so it's safe to run after the account is already deleted server-side) and
  navigates to `/login` — the dialog itself never does either. A "Delete My Account" `TextButton`
  sits below the existing "Logout" button on both apps' Profile screens, styled muted/secondary
  rather than alarming red (unlike Logout) — the warning lives inside the dialog, not the
  button's own color.

## Connectivity Banner

A "You're offline" banner (`VitaOfflineBanner` from `vitacare_ui`) pinned above every screen of
the single JustHeal binary — Splash, Login, Registration, Jobs Posted, Profile, all of it — via
`ConnectivityBanner` wrapping `MaterialApp.builder` in `lib/patient_hospital/app/app.dart` (the
host app; the identical copy at `lib/caregiver/core/connectivity/connectivity_banner.dart` is
unreachable dead code post-merge, same reason the caregiver splash screen is — kept in sync
anyway, same duplication precedent as `RateCardButton`/`WhatsAppHelpButton`). Purely
informational — per the "Do NOT queue offline writes" rule, mutations already require internet;
this just tells the account *why* an action might be failing, surfaced proactively rather than
only after they hit a confusing dead end.

- **Interface-level connectivity alone is not enough.** `connectivity_plus`'s
  `Connectivity().checkConnectivity()`/`onConnectivityChanged` only reports whether a network
  *interface* is up (Wi-Fi/cellular/none) — a device can report "Wi-Fi connected" while DNS/the
  internet is actually completely broken. This is a real failure mode that was silently breaking
  the product: an Android emulator whose Wi-Fi adapter was fine but could resolve no hostname at
  all (not just the API's — `google.com` failed too) produced exactly two confusing symptoms with
  no visible cause — the Individual registration form's Salary suggestion never populated
  (`RateCardRepository.get()` fails open, by design, so a failed fetch shows nothing rather than
  an error) and tapping "Post Requirement"/"Register" failed with a raw connection error, with no
  up-front warning that the device had no real internet access at all.
- **Fix: a real reachability probe runs alongside the interface listener, not instead of it.**
  `ConnectivityBanner` assumes the app is online until a probe fails — the interface listener no
  longer shows the banner by itself (right after a cold start `connectivity_plus` can briefly
  report "no network" on a good connection, which used to flash a false "You're offline"); an
  interface change just triggers an immediate re-probe. `_defaultReachabilityProbe()` makes a cheap request to the API's own public
  `GET /rate-card` endpoint (the same one every registration/Jobs screen already fetches) —
  `validateStatus: (_) => true` means ANY HTTP response, even an error status, counts as
  "reachable" (we only care whether the network path to our backend works, not what it says
  back); only a genuine connection/DNS/timeout failure (a thrown `DioException`) counts as
  offline. This runs once on mount, on a 15-second timer for the life of the screen, and
  immediately whenever the interface reconnects (rather than waiting for the next tick) — but
  clearing the banner always goes through this probe, never just "the Wi-Fi interface came back,"
  since reconnecting the adapter doesn't mean DNS/the backend is actually reachable yet. A
  dedicated plain `Dio()` instance is constructed inline for this (not the app's authenticated
  `ApiClient`), duplicating `_productionBaseUrl`/`_developmentBaseUrl` from
  `core/network/api_client.dart` rather than importing it — this widget sits above the whole app,
  including before login, and must never depend on a session existing.
- **Fully testable without touching the real plugin**: `ConnectivityBanner` takes optional
  `initialConnectivity`/`connectivityStream`/`checkReachable`/`probeInterval` constructor
  parameters, all defaulting to the real `connectivity_plus` plugin / real network probe in
  production — same "injectable for widget tests" precedent as `_termsUrl`'s launcher in the
  registration screens. `test/connectivity_banner_test.dart` covers the interface-down case, the
  interface-up-but-unreachable case (the actual bug), and that reconnecting the interface alone
  does *not* clear the banner unless the probe also succeeds.

## E2E Tests (read before running them)

- **Never point the e2e suite at production.** `apps/api/.env` has the live `DATABASE_URL`, and the suites
  toggle global singletons (maintenance mode, forced-upgrade version, audit-log retention, rate card, …) and
  create real rows; a crash mid-run could leave production in maintenance mode. Run them against a throwaway
  local Postgres: build it from `supabase/migrations/*.sql` in order, then override only the connection string
  (`DATABASE_URL=postgresql://postgres@127.0.0.1:<port>/<db> npx jest --config ./test/jest-e2e.json --runInBand`).
  The URL must **not** contain `sslmode=require` (a self-signed local cert then fails verification; the tests
  set their own `ssl: { rejectUnauthorized: false }`). macOS has no `timeout`; use the Bash tool's background mode.
- **Production schema has drifted from the migration files.** These exist in production but in no migration:
  tables `duty_requirements`, `job_settings`, `otp_auth_settings`, `otp_verifications`; the `NOT NULL`
  tightening of `caregiver_profiles.religion` and `jobs.area/care_duration/frequency_of_care/salary_amount/
  start_date`; and the dropped `jobs.job_number`. Reproduce them locally (read production's definitions, read-only)
  before running the suites, or they fail for the wrong reasons.
- **Uploads still go to the real Supabase bucket** (`caregiver-documents`) even with a local DB — the suites that
  register caregivers upload selfie/Aadhaar files under random profile ids and never delete them. After a run,
  list the bucket's top-level folders and delete any whose id is not a live `caregiver_profiles.id`
  (verify none is referenced by `caregiver_documents` first). Email and push are mocked in the suites that
  trigger them; there are no SMS credentials configured.
- **Each suite owns a phone prefix** (`+91700000` … `+91700016`; the next free one is `+91700017`) and cleans up
  only that prefix, deleting child rows before the rows they reference (audit_logs, applications, profiles, then
  users). Suites run fine in `--runInBand`. Every suite calls `await app.listen(0)` right after `app.init()`: left unstarted, supertest
  opens a fresh temporary port per request and a recycled port can be answered by a leftover connection, which
  showed up as random `socket hang up` / `Parse Error: Expected HTTP/` / stray 404s. Keep that line in any new suite.
- A care-receiver fixture needs `patient_name` (letters/spaces, ≤ 24 chars) — the API rejects a job without it.

## Naming Conventions (STRICT)

| Context | Convention | Example |
|---------|-----------|---------|
| Database tables | snake_case | `caregiver_profiles` |
| Database columns | snake_case | `verification_status` |
| API endpoints | kebab-case | `/admin/caregivers/:id/status` |
| API request/response fields | snake_case | `full_name` |
| NestJS files | kebab-case | `caregiver.controller.ts` |
| NestJS classes | PascalCase | `CaregiverController` |
| Flutter files | snake_case | `caregiver_profile_screen.dart` |
| Flutter classes | PascalCase | `CaregiverProfileScreen` |
| Flutter routes | kebab-case | `/pending-call` |
| Enums (DB values) | snake_case | `pending_call`, `24hrs_live_in` |
| Error codes | UPPER_SNAKE | `AUTH_001`, `PROFILE_005` |
| Shared widgets | Vita prefix | `VitaStatusBadge` |

## API Response Format (ALL endpoints)

```json
// Success
{ "success": true, "data": { ... }, "meta": { "page": 1, "limit": 20, "total": 45, "totalPages": 3 } }

// Error
{ "success": false, "error": { "code": "AUTH_001", "message": "Phone number is already registered" } }
```

## DO NOT Rules

### Backend (NestJS)
- Do NOT use Supabase Auth. All auth is custom JWT.
- Do NOT create database triggers or stored procedures. All logic in NestJS.
- Do NOT return raw database errors to clients.
- Do NOT include stack traces in production responses.
- Do NOT store Aadhaar numbers as text. Only store file paths.
- Do NOT expose admin notes to caregiver-facing endpoints.
- Do NOT hardcode env values. Always use ConfigService.
- Do NOT store refresh tokens or codes in plain text. Store bcrypt hash.
- Do NOT validate file MIME types. Accept any file type, enforce 10MB max only.
- Do NOT use the Supabase service role key in client apps.
- Do NOT auto-reset verification status on the PIN change. Qualification, phone and Aadhaar/qualification/other document changes reset ANY status to `pending_call` (selfie/age/languages do not) — see "Any caregiver self-edit" above.
- Do NOT allow status transitions not in the transition matrix — EXCEPT via the admin status-override endpoint (`PATCH /admin/caregivers/:id/status`), which is deliberately unrestricted: admin can set any caregiver to any status from any current status. Caregiver-initiated and system-triggered transitions (phone/Aadhaar change, edit-while-rejected) still must follow the matrix below.
- Do NOT return more than 100 items per page.

### Flutter (Both Apps)
- Do NOT import Flutter in `packages/vitacare_shared`. Pure Dart only.
- Do NOT put layout widgets, buttons, or text fields in `packages/vitacare_ui`.
- Do NOT use `ImageSource.gallery` for selfie capture. Camera only.
- Do NOT build a full ThemeData in the shared UI package.
- Do NOT queue offline writes. All mutations require internet.
- Show bottom navigation at all times after registration. Caregivers can browse jobs even before approval (motivates onboarding). 3 tabs: Profile, Jobs (browse/apply), MyJobs (every job the caregiver currently holds or has completed, from `GET /caregiver/jobs/assigned` — a caregiver can be accepted onto more than one job at once, see "Job/Application Flow" below).
- There is no "Advanced Details" screen. All fields (including documents) are collected on the Registration screen itself; the caregiver's own profile is always reachable and editable at any status via one Edit Profile screen (`/profile/edit`) — a rejected caregiver edits the same way as anyone else, and the backend auto-resubmits them.

### General
- Do NOT add features beyond V1 scope (no booking, payments, messaging, AI).
- Do NOT add dark mode, i18n, general rate limiting, HTML emails in V1 (the wrong-PIN lockout and OTP limits are the deliberate exceptions).
- Do NOT use code generation (build_runner, json_serializable) in shared packages.
- Do NOT commit .env files.
- Do NOT run the e2e suites against the production database — see "E2E Tests" below.

## Verification Status Transitions

Only **5 statuses** exist: `pending_call`, `available`, `unavailable`, `assigned`, `rejected`. There is no `call_verified`, `pending_verification`, or `in_process` — those existed only to track progress through a multi-stage onboarding funnel (phone verification, then a separate "Advanced Details" submission, then document review) that no longer exists. Since every field (including documents) is collected in one registration, the office call and document review both happen while the caregiver sits in `pending_call`, and admin decides directly.

Admin has an unrestricted override (`PATCH /admin/caregivers/:id/status` accepts any of the 5 statuses below as a target, from any current status — no transition-matrix check). The matrix below documents the *normal* flow — what caregiver actions, system triggers, and admin-web's quick-action buttons (Approve/Reject) actually produce day to day:

```
pending_call → available                         (admin: approve — sets verified_at, green icon)
pending_call → rejected                           (admin: reject)
available → unavailable                           (caregiver OR admin: "not taking work right now")
unavailable → available                           (admin only: "ready for work again" — self-service removed, see notes)
available → assigned                              (admin: assign — ONLY from available, NOT unavailable)
assigned → available                              (caregiver: per-job "Mark Complete" in MyJobs, only once no other accepted jobs remain; or admin: unassign — work completed)
available → pending_call                          (admin: manual reset for re-review; OR system: caregiver changed phone / re-uploaded Aadhaar)
unavailable → pending_call                        (admin: manual reset for re-review; OR system: caregiver changed phone / re-uploaded Aadhaar)
rejected → pending_call                           (system: any caregiver edit at all — auto-resubmit, no separate "resubmit" action)
```

**Notes:**
- `available` = verified + taking work. Green icon. Can respond to jobs.
- `unavailable` = verified but NOT taking work. Green icon (still verified) but greyed out. Cannot respond to jobs, cannot be assigned.
- `assigned` = currently working at least one job — a caregiver can hold more than one accepted job at once (nothing blocks a second acceptance while already `assigned`). Caregiver self-unassigns per job, not globally: MyJobs' "Mark Complete" button on each accepted job (`POST /caregiver/jobs/:id/complete`, caregiver-only, no body) flips that one `job_applications` row to a new `completed` status (with a `completed_at` timestamp) and drops `verification_status` back to `available` only once no `accepted` applications remain — if others are still active, it stays `assigned`. `JOB_008` if there's no active accepted application for that job (never applied, still `applied`, already `rejected`, or already `completed`). Like the old global button, this deliberately does NOT touch the job itself (stays `closed`) — the application row becomes the historical record, now distinguishing `accepted` (active) from `completed` (finished) rather than leaving everything as `accepted` forever. Admin can still unassign directly via the status-override endpoint regardless of per-job state.
- **The caregiver-facing "Available for Jobs" button and its backend endpoint (`POST /caregiver/mark-available`)
  have been removed from the product entirely** (`PROFILE_022`, the `MarkAvailable`-related repository/service
  methods and route, and the button on caregiver-app's Profile tab are all gone — `CaregiverProfilesRepository.
  markAvailable` the *repository* method survives, since it's shared internal plumbing other flows still call,
  e.g. undoing a job acceptance or completing a job; only the caregiver-self-service HTTP surface is gone).
  `unavailable → available` is now admin-only, via the unrestricted status-override endpoint. This is
  unrelated to `assigned → available`, which was already a separate mechanism (MyJobs' per-job "Mark
  Complete", `POST /caregiver/jobs/:id/complete`) and is untouched by this removal.
- Daily push at 8 AM IST reminds `available`/`unavailable` caregivers to confirm status. No response = no change.

## Enum Values (Source of Truth)

### Languages
hindi, english, kannada, tamil, telugu, malayalam, bengali, gujarati, marathi

### Religion
hindu, muslim, christian, others

### Cities (preferred city for availability)
bangalore, mumbai, hyderabad, chennai, pune, delhi, gurgaon

### Qualifications
rn_above_2_years ("Registered Nurse above 2 years of experience"), rn_below_2_years ("Registered Nurse below 2 years experience"), registered_recently ("Registered Recently"), bsc_gnm_unregistered ("BSC / GNM Completed - Unregistered"), anm_student_backlog ("ANM/Nursing Student/ Backlog"), gda_non_nursing ("GDA" — key kept from when it was "GDA / Non Nursing"), technician_mlt_others ("Technicians (MLT and Others)"), only_schooling_none ("Only Schooling/None")

### Gender
male, female, other

### User Roles
super_admin, admin, caregiver, individual (NurseNow patient/family account — see "NurseNow" above), organisation (NurseNow hospital/rehab/clinic account — see "NurseNow" above)

### Job Status
pending_review (NurseNow individual posting awaiting admin approval — never set by admin's own postings, which go straight to `active`), active, closed. `organisation_requirements.status` reuses this exact same 3-value set independently (see "NurseNow" above) — it is not a foreign key into `jobs`, just the same enum shape.

### Organisation Type
hospital, rehab, clinic — set once at organisation registration (`POST /auth/register/organisation`), shown alongside the org's name everywhere admin-web lists it.

### Type of Nurse/Caregiver (organisation requirements only)
registered_nurse ("Registered Nurse"), nursing_completed ("Nursing Completed Nurses"), nursing_student ("Nursing Students"), auxiliary_nurse ("Auxiliary Nurses"), non_nursing_staff ("Non Nursing Staff"), paramedical_staff ("Paramedical Staff"), others ("Others"). Validated at the DTO layer (`@IsIn`), not a DB `CHECK`, so the list can be adjusted without a migration. Distinct from `Qualification` (a caregiver's own self-reported credential) — this is the category an organisation requests when posting a requirement.

### Requirement Duration (organisation requirements only)
`short_term` ("Short Term"), `long_term` ("Long Term") — `organisation_requirements.duration_type`, org-set at creation (`CreateOrganisationRequirementDto.duration_type`, required) and editable afterward by both the org itself (`UpdateMyOrganisationRequirementDto`) and admin (`AdminEditOrganisationRequirementDto`). Distinct from Individual's 4-value `Care Duration` enum above — organisation requirements have no per-requirement city/area/start-date at all (inherited from the org's own registered location), so this is the only scheduling-adjacent field they carry.

### Job Application Status
applied, rejected, accepted, completed — `accepted` is admin-only (see "Job/Application Flow" below); a caregiver can only ever set `applied`/`rejected` on their own application via apply, and `completed` via the separate per-job complete endpoint (`accepted` → `completed` only, see "Job/Application Flow").

### Duty Type
Field labeled "Hours Care Needed" in the admin-web UI (underlying field/column name unchanged: `duty_type`). Exactly 3 fixed shifts — no "other", and no separately admin-entered start/end time; the shift's timing is implied by which one is picked (the backend derives and stores `start_time`/`end_time` from `duty_type`):
- `live_in` — "24Hrs - Live In" (no fixed start/end time)
- `day_duty` — "12Hrs Day Shift (8am to 8pm)"
- `night_duty` — "12Hrs Night Shift (8pm to 8am)"

**nursenow-app's Individual Post/Edit Requirement forms show a ⓘ info button next to "Hours Care
Needed"** (`DutyRequirementsInfoButton`, `apps/justheal-app/lib/patient_hospital/features/
individual/widgets/duty_requirements_button.dart`) — tapping it opens a dialog listing what the patient/family must
arrange for the nurse under whichever shift is currently selected (bedding/meals for Live-In,
meals for Day/Night shift, gloves/masks/supplies, no cooking or household chores, etc. — a fixed
per-shift bullet list). Disabled (greyed out) until a shift is actually picked, since the content
is entirely shift-specific. **This content is static, hardcoded client-side, and NOT
admin-editable** — unlike Rate Card/Scope of Work, there's no backend model or admin screen behind
it, since it wasn't requested and the content is fixed operational policy, not care-need guidance.
NurseNow-Individual-specific — not shown on admin-web's job form or Organisation's posting screen.

**Ad-hoc visit (migration 102 — written and validated in a rolled-back transaction, NOT yet applied; apply it BEFORE deploying this backend).** A fourth duty type, `adhoc` ("AdHoc (1Hrs/2Hrs/4Hrs/8Hrs)"), offered to **patients** next to the 12/24-hour shifts (registration form and the requirement card's edit form). Picking it reveals `AdhocDutyFields` (`individual/widgets/adhoc_duty_fields.dart`): **how many hours** (1, 2, 4 or 8 — `DutyType.adhocHours`, `AdhocHours` in shared-constants) and the **time of day** it starts (a time picker); both mandatory, highlighted red until chosen. The API takes `adhoc_hours` and `adhoc_time` ("HH:MM") on the individual create/update DTOs (and admin `CreateJobDto`); `resolveDutyTimes()` (`jobs.service.ts`) stores the chosen time in `jobs.start_time`, start + hours in `jobs.end_time` (wraps past midnight) and the length in the new `jobs.adhoc_hours` (DB CHECKs: adhoc needs hours and a start time; any other duty type has no hours). An edit that omits them (admin-web) keeps the stored values. `JobModel.dutyLabel` / `dutyTypeLabel()` read "AdHoc · 4 Hrs from 10:30 AM" on the caregiver job card, share message and admin-web. The "What You Provide" link on the requirement card is shown for an ad-hoc visit too (its dialog says there is no standing list and to agree details with the caregiver); the ⓘ next to Hours Care Needed on the form stays disabled for it. admin-web's job form does not offer AdHoc for new admin jobs (only keeps it on an existing one). `adhoc_hours`/`start_time` changes notify applicants (`JOB_APPLICANT_FIELDS`). Duty-start reminders are unaffected (patient jobs have no real start date).

### Frequency of Care
Required single-select on a job, alongside Duty Type/Hours Care Needed: `daily` ("Daily"), `monthly` ("Monthly"). Visible to caregivers on the job card same as every other requirement field.

### Care Duration
`few_days` ("Need for few Days"), `few_weeks` ("Need for Few Weeks"), `few_months` ("Need for Minimum a Month"), `long_term` ("Need for Long Term") — `jobs.care_duration` (migration 056). Required single-select, "Duration Care is Needed", shown directly below "Preferred Start Date" in nursenow-app's Individual Post/Edit Requirement forms — only the posting individual ever sets it, never admin (see "NurseNow" above). Nullable at the DB level (admin-posted jobs and every row that predates this column leave it `null`); visible read-only wherever a job's other requirement fields are shown once set (caregiver-app's `JobDetailCard`, admin-web's `JobReadOnlyDetailDialog`, nursenow-app's own `JobsPostedScreen`). **Picking `few_days`/`few_weeks` shows a purely-advisory warning right below the dropdown** (`_showShortTermDurationWarning`, same amber warning-container styling and never-blocks-submission convention as the gender/language/religion preference warnings on the same form) — "Short-term requirement / Many nurses do not accept short-term assignments...", suggesting the family edit to `few_months` ("Need for Minimum a Month") later if they get few/no applicants. `few_months`/`long_term` show no warning.

### Mobility — removed from the product entirely
The old `walks_independently`/`walks_with_assistance`/`uses_walker`/`uses_wheelchair`/`bedridden`
enum and its backing `care_receivers.mobility` column (migration 053) no longer exist — not
collected, stored, or displayed anywhere (admin-web's job posting/edit form and read-only detail
view, caregiver-app's job card, nursenow-app's Post/Edit Requirement forms, or the API). Removed
alongside NurseNow's Post/Edit Requirement restructure into "Patient Details"/"Care Preferences"
sections (see "NurseNow" above) — CARE_RECEIVER_DEFAULTS in `jobs.service.ts` no longer has a
mobility entry.

### Communication — removed from the product entirely
The old `verbal`/`difficulty_communicating`/`sign_language` enum (labels "Can Speak/Communicate"/
"Can NOT Speak"/"Communicate via Sign Languages") and its backing `care_receivers.communication`
column (migration 062) no longer exist — not collected, stored, or displayed anywhere (admin-web's
job posting/edit form and read-only detail view, caregiver-app's job card, nursenow-app's Post/Edit
Requirement forms, or the API). It had already been dropped from admin-web's form earlier (silently
defaulted server-side to `verbal` via `CARE_RECEIVER_DEFAULTS` in `jobs.service.ts`, which no longer
exists either now that this was its only remaining entry), so removing it outright was simply
finishing a removal that had already started — caregiver-app's job card no longer shows the
resulting "Can Speak/Communicate" tag, which had become meaningless once nothing could ever set it
to anything else.

### Feeding Type
`oral_feeding` ("Oral feeding"), `tube_feeding` ("Tube feeding"), `others` ("Others (Cannula etc.)")
— migration 057. Previously 4 values (`oral_independent`/`oral_needs_assistance`/`tube_feeding`/
`oral_and_tube`); `oral_independent` and `oral_needs_assistance` were merged into the single
`oral_feeding` (the independent-vs-needs-assistance distinction is no longer tracked), and
`oral_and_tube` was replaced by `others` — a different meaning (any non-oral/non-tube feeding
need, e.g. cannula), not a rename. `feeding_type` is a single required VARCHAR CHECK column on
`care_receivers` (unlike `toilet_assistance`, which has no DB-level CHECK), so the migration both
updates the constraint and backfills every existing row (`oral_independent`/`oral_needs_assistance`
→ `oral_feeding`, `oral_and_tube` → `others`) in the same statement — verified no production data
existed on any of the removed values at migration time. **Mandatory on every form that collects
it** (admin-web's job posting/edit form and nursenow-app's Post/Edit Requirement screens, labeled
"Feeding/Medicine Assistance (Mandatory)") — `CareReceiverDto.feeding_type` is hard-required at the
DTO layer (`@IsIn`, no `@IsOptional()`), a real change from the old "optional, defaults to
`oral_feeding` when omitted" behavior; `CARE_RECEIVER_DEFAULTS` no longer has a `feeding_type`
entry since every request is now guaranteed to supply it.

### Medical Assistance — removed from the product entirely
The old "Medicine" multi-select (medication_reminders/medication_administration/insulin_administration/other_injections/other) and its backing `care_receivers.medical_assistance` column (migration 050) no longer exist — not collected, stored, or displayed anywhere (admin-web's job posting form, caregiver-app's job card, nursenow-app's requirement form, or the API). Superseded by the expanded Medical Condition list below, which now covers most of the same ground (BP, Oxygen support, Insulin administration support, Injection support, Cannula care, Catheter care, Nebulisation support).

### Medical Condition (multi-select)
cancer, stroke, brain_injury, dementia_alzheimers, parkinsons, heart_condition, kidney_disease_dialysis, diabetes, colostomy, paralysis, tb, bp, oxygen_support, insulin_administration_support, injection_support, cannula_care, catheter_care, nebulisation_support, pregnancy_japa ("Pregnancy/Japa"), other. **`pregnancy_japa` is special: it always derives to Critical Care (`deriveCareTier`, regardless of Toilet Assistance/Feeding Type, including "None") and always forces `preferred_gender` to `female`** — the Preferred Caregiver Gender dropdown is locked to Female in nursenow-app's registration/edit card and admin-web's job form, and `preferredGenderFor()` (`jobs.service.ts`, used by admin and individual create/edit) enforces it server-side whatever a client sends. When `other` is selected, admin-web reveals an optional free-text field ("Please describe the other condition") stored as `care_receivers.medical_condition_other`; sent alongside — not instead of — the selected values. Unconditionally optional server-side (no cross-field validation tying it to `other` being selected). Visible to caregivers on the job card as "Other condition: <text>". **nursenow-app's individual posting/edit forms make this field mandatory**, via a UI-only `none` sentinel (never sent to the backend — mutually exclusive with every real condition, same pattern as the Language Preference "No Preference" sentinel): it's the first chip, checked by default, and picking it clears `has_medical_condition`/`medical_conditions` entirely rather than sending an actual `none` value. Admin-web's own job posting form is unchanged — still an optional toggle, not mandatory.

### Toilet Assistance (single-select)
`independent` ("Independent/minimal support"), `diapers_bedside_support` ("Diapers/bedside
support"), `uses_catheter` ("Catheter support"), `others` ("Others") — migration 057. Previously 6
values (`uses_diapers`/`uses_bed_pan`/`uses_catheter`/`complete_toileting_assistance`/`others`/
`independent`); `uses_diapers` and `uses_bed_pan` were merged into the single
`diapers_bedside_support`, and `complete_toileting_assistance` was dropped entirely with no
replacement. `independent`/`uses_catheter`/`others` keep their original keys (only `uses_catheter`
and `independent` picked up new display labels — "Catheter support" and "Independent/minimal
support" respectively). **Now a mandatory single-select dropdown, not an optional multi-select
chip group** (admin-web's job posting/edit form and nursenow-app's Post/Edit Requirement screens,
labeled "Toilet Assistance (Mandatory)") — `care_receivers.toilet_assistance` is still a JSONB
array column with no DB-level CHECK (unchanged storage shape, so a single choice is submitted as a
1-element array), but `CareReceiverDto.toilet_assistance` is now hard-required and capped at
exactly one element (`@ArrayNotEmpty()` + `@ArrayMaxSize(1)`, no `@IsOptional()`) — a real change
from the old "optional multi-select, defaults to `[independent]` when omitted" behavior;
`CARE_RECEIVER_DEFAULTS` no longer has a `toilet_assistance` entry since every request is now
guaranteed to supply exactly one value. **Behavior of "Others" is unchanged**: selecting it still
reveals the same optional free-text field ("Please describe the other toilet assistance") stored
as `care_receivers.toilet_assistance_other`; same pattern as `medical_condition_other` above (sent
alongside the selected value, unconditionally optional, visible to caregivers as "Other toilet
assistance: <text>"). Both this and Feeding Type are shared enums — admin-web's own job
posting/edit form and caregiver-app's job card pick up every change automatically (they iterate
`ToiletAssistance.all`/`FeedingType.all` and `.displayNames`, no per-app hardcoded option list) —
the mandatory-single-select change described here applies identically everywhere a job is posted
or edited, not just nursenow-app's Post/Edit Requirement forms; caregiver-app's job card is
read-only display only and needed no changes.

### Vital Monitoring Type (multi-select)
blood_pressure, blood_sugar, oxygen_spo2, temperature, pulse, other

## File References

- Full requirements: `PRD.md`
- Technical spec: `SPEC.md`
- API contract: `docs/api-contract.yaml`
- Database ERD: `docs/database-erd.md`
- Test plan: `docs/test-plan.md`
- Environment setup: `docs/environment-setup.md`

## Sync Rule

Enums and validation constants exist in BOTH `packages/shared-constants` (TypeScript) and `packages/vitacare_shared` (Dart). When modifying an enum or constant, update BOTH packages in the same commit.

- **Change 1 — green text on the job requirement page (2026-11-23, user-labelled "1"; "roll back 1" = set `kGreenTextChange1 = false` in `individual/widgets/accepted_card_colors.dart`).** Default text on `JobsPostedScreen`'s body is dark green (`kGreenText`, `DefaultTextStyle.merge`), grey/near-black texts there use `kPageText`/`kPageMutedText`, and the accepted card's text/activity log use dark green (`kOnAccepted*`). Untouched on purpose: the app bar (A+, Rate Card, Help, bell), Reject, Accept / Accept Anyway, the job status pill colours, red/amber warning texts, and the blue links (phone, View Profile, Edit salary, Show Activity Log).
