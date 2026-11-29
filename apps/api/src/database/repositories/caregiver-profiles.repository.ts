import { Injectable } from '@nestjs/common';
import { PoolClient } from 'pg';
import { Gender, Qualification, Religion, VerificationStatus } from '@vitacare/shared-constants';
import { DatabaseService, QueryRunner } from '../database.service';

export interface CaregiverProfileRecord {
  id: string;
  user_id: string;
  caregiver_number: number;
  gender: Gender;
  age: number;
  verification_status: VerificationStatus;
}

export interface CaregiverProfileFullRecord {
  id: string;
  user_id: string;
  /** Human-friendly sequential id, e.g. caregiver_number 500 displays as
   *  "NUR-500" — see caregiverDisplayId() in packages/vitacare_shared. */
  caregiver_number: number;
  full_name: string;
  phone: string;
  email: string | null;
  gender: Gender;
  age: number;
  selfie_photo_url: string | null;
  highest_qualification: Qualification | null;
  qualification_document_url: string | null;
  aadhaar_document_url: string | null;
  other_document_urls: string[];
  religion: Religion;
  terms_accepted: boolean;
  verification_status: VerificationStatus;
  rejection_message: string | null;
  has_pending_edits: boolean;
  verified_at: Date | null;
  created_at: Date;
}

export interface CreateCaregiverProfileInput {
  user_id: string;
  gender: Gender;
  age: number;
  religion: Religion;
  highest_qualification: Qualification;
  terms_accepted: boolean;
}

/** Admin partial-edit — only the keys present (not undefined) are written. */
export interface AdminUpdateProfileInput {
  gender?: Gender;
  age?: number;
  highest_qualification?: Qualification;
  religion?: Religion;
}

/** Caregiver self-edit, any subset — same partial-write semantics as
 *  AdminUpdateProfileInput, but always flags has_pending_edits and never
 *  touches verification_status directly (callers handle the
 *  rejected -> pending_call auto-resubmit transition separately).
 *  full_name, gender, and religion are intentionally absent — locked from
 *  self-edit once set at registration; only admins can change them. */
export interface EditProfileInput {
  age?: number;
  highest_qualification?: Qualification;
}

const FULL_PROFILE_COLUMNS = `
  cp.id, cp.user_id, cp.caregiver_number, u.full_name, u.phone, u.email, cp.gender, cp.age,
  cp.selfie_photo_url, cp.highest_qualification, cp.qualification_document_url,
  cp.aadhaar_document_url, cp.other_document_urls, cp.religion,
  cp.terms_accepted,
  cp.verification_status, cp.rejection_message,
  cp.has_pending_edits, cp.verified_at, cp.created_at
`;

@Injectable()
export class CaregiverProfilesRepository {
  constructor(private readonly db: DatabaseService) {}

  async create(
    input: CreateCaregiverProfileInput,
    client?: PoolClient,
  ): Promise<CaregiverProfileRecord> {
    const runner: QueryRunner = client ?? this.db;
    const result = await runner.query<CaregiverProfileRecord>(
      `INSERT INTO caregiver_profiles (user_id, gender, age, religion, highest_qualification, terms_accepted)
       VALUES ($1, $2, $3, $4, $5, $6)
       RETURNING id, user_id, caregiver_number, gender, age, verification_status`,
      [
        input.user_id,
        input.gender,
        input.age,
        input.religion,
        input.highest_qualification,
        input.terms_accepted,
      ],
    );
    return result.rows[0];
  }

  async findByUserId(userId: string): Promise<CaregiverProfileRecord | null> {
    const result = await this.db.query<CaregiverProfileRecord>(
      `SELECT id, user_id, caregiver_number, gender, age, verification_status
       FROM caregiver_profiles WHERE user_id = $1`,
      [userId],
    );
    return result.rows[0] ?? null;
  }

  async findFullByUserId(userId: string): Promise<CaregiverProfileFullRecord | null> {
    const result = await this.db.query<CaregiverProfileFullRecord>(
      `SELECT ${FULL_PROFILE_COLUMNS}
       FROM caregiver_profiles cp
       JOIN users u ON u.id = cp.user_id
       WHERE cp.user_id = $1`,
      [userId],
    );
    return result.rows[0] ?? null;
  }

  /** Keyed by profile id (not user id) — used when the caller only has a
   *  job_applications/organisation_requirement_applications row's
   *  profile_id in hand, e.g. an individual/organisation viewing an
   *  applicant's profile. */
  async findFullById(profileId: string): Promise<CaregiverProfileFullRecord | null> {
    const result = await this.db.query<CaregiverProfileFullRecord>(
      `SELECT ${FULL_PROFILE_COLUMNS}
       FROM caregiver_profiles cp
       JOIN users u ON u.id = cp.user_id
       WHERE cp.id = $1`,
      [profileId],
    );
    return result.rows[0] ?? null;
  }

  /** Partial update — only fields present (not undefined) on `input` are written.
   *  preferred_cities is NOT one of these fields — see CaregiverPreferredCitiesRepository. */
  async adminUpdate(
    profileId: string,
    input: AdminUpdateProfileInput,
    client?: PoolClient,
  ): Promise<void> {
    const entries = Object.entries(input).filter(([, value]) => value !== undefined);
    if (entries.length === 0) return;

    const runner: QueryRunner = client ?? this.db;
    const setClauses = entries.map(([key], i) => `${key} = $${i + 2}`);
    const values = entries.map(([, value]) => value);
    await runner.query(
      `UPDATE caregiver_profiles SET ${setClauses.join(', ')}, updated_at = NOW() WHERE id = $1`,
      [profileId, ...values],
    );
  }

  /** Partial update — only fields present (not undefined) on `input` are written.
   *  Always flags has_pending_edits; never touches verification_status. */
  async editFields(profileId: string, input: EditProfileInput): Promise<void> {
    const entries = Object.entries(input).filter(([, value]) => value !== undefined);
    if (entries.length === 0) return;

    const setClauses = entries.map(([key], i) => `${key} = $${i + 2}`);
    const values = entries.map(([, value]) => value);
    await this.db.query(
      `UPDATE caregiver_profiles
       SET ${setClauses.join(', ')}, has_pending_edits = true, updated_at = NOW()
       WHERE id = $1`,
      [profileId, ...values],
    );
  }

  /** Used when a self-edit only touches a non-column field (e.g.
   *  preferred_cities or languages, both separate junction tables) —
   *  editFields is a no-op for an all-undefined input, so this is the
   *  fallback that still flags the edit for admin visibility. */
  async flagPendingEdits(profileId: string): Promise<void> {
    await this.db.query(
      'UPDATE caregiver_profiles SET has_pending_edits = true, updated_at = NOW() WHERE id = $1',
      [profileId],
    );
  }

  /** Sends a caregiver back to pending_call for re-review: either after an
   *  identity-sensitive change (phone number, Aadhaar re-upload) while
   *  available/unavailable, or any edit at all while rejected (auto-
   *  resubmit — see CaregiverService). Callers are responsible for only
   *  invoking this when eligible — this method itself doesn't check the
   *  current status. */
  async markForReReview(profileId: string): Promise<void> {
    await this.db.query(
      `UPDATE caregiver_profiles
       SET verification_status = 'pending_call',
           rejection_message = NULL,
           has_pending_edits = true,
           updated_at = NOW()
       WHERE id = $1`,
      [profileId],
    );
  }

  /** Caregiver self-service "mark myself available" — from unavailable or
   *  assigned only (callers enforce this). Deliberately narrow: only flips
   *  verification_status, unlike the admin override which also (re-)stamps
   *  verified_at/verified_by when moving to available — this isn't a
   *  re-verification event, so those are left untouched. */
  async markAvailable(profileId: string, client?: PoolClient): Promise<void> {
    const runner: QueryRunner = client ?? this.db;
    await runner.query(
      `UPDATE caregiver_profiles SET verification_status = 'available', updated_at = NOW()
       WHERE id = $1 AND verification_status <> 'pending_call'`,
      [profileId],
    );
  }

  /** A poster accepted this caregiver: mark her `assigned` — unless she is waiting for
   *  admin re-review (`pending_call`), which an acceptance must never skip. Her
   *  application still becomes `accepted`; only her profile status is left alone. */
  async markAssignedUnlessPendingCall(profileId: string, client?: PoolClient): Promise<void> {
    const runner: QueryRunner = client ?? this.db;
    await runner.query(
      `UPDATE caregiver_profiles SET verification_status = 'assigned', updated_at = NOW()
       WHERE id = $1 AND verification_status <> 'pending_call'`,
      [profileId],
    );
  }

  /** How many jobs AND organisation requirements this caregiver is still
   *  actively accepted onto. A caregiver stays `assigned` while this is > 0
   *  and may only drop back to `available` once it reaches 0 — whichever
   *  single engagement just ended (rejected, undone, completed). */
  async countAcceptedWork(profileId: string, client?: PoolClient): Promise<number> {
    const runner: QueryRunner = client ?? this.db;
    const result = await runner.query<{ count: string }>(
      `SELECT (SELECT COUNT(*) FROM job_applications WHERE profile_id = $1 AND status = 'accepted')
            + (SELECT COUNT(*) FROM organisation_requirement_applications WHERE profile_id = $1 AND status = 'accepted') AS count`,
      [profileId],
    );
    return Number(result.rows[0].count);
  }

  /** After a poster's account (and its jobs) is deleted: puts caregivers
   *  that were `assigned` back to `available` unless they still hold an
   *  accepted job or organisation requirement elsewhere. */
  async releaseIfNoAcceptedWork(profileIds: string[], client?: PoolClient): Promise<void> {
    if (profileIds.length === 0) return;
    const runner: QueryRunner = client ?? this.db;
    await runner.query(
      `UPDATE caregiver_profiles cp SET verification_status = 'available', updated_at = NOW()
       WHERE cp.id = ANY($1::uuid[]) AND cp.verification_status = 'assigned'
         AND NOT EXISTS (SELECT 1 FROM job_applications WHERE profile_id = cp.id AND status = 'accepted')
         AND NOT EXISTS (SELECT 1 FROM organisation_requirement_applications WHERE profile_id = cp.id AND status = 'accepted')`,
      [profileIds],
    );
  }

  async setSelfieUrl(profileId: string, path: string): Promise<void> {
    await this.db.query(
      'UPDATE caregiver_profiles SET selfie_photo_url = $2, updated_at = NOW() WHERE id = $1',
      [profileId, path],
    );
  }

  async setQualificationDocumentUrl(profileId: string, path: string): Promise<void> {
    await this.db.query(
      'UPDATE caregiver_profiles SET qualification_document_url = $2, updated_at = NOW() WHERE id = $1',
      [profileId, path],
    );
  }

  async setAadhaarDocumentUrl(profileId: string, path: string): Promise<void> {
    await this.db.query(
      'UPDATE caregiver_profiles SET aadhaar_document_url = $2, updated_at = NOW() WHERE id = $1',
      [profileId, path],
    );
  }

  /** Self-service account deletion — clears every document column this
   *  profile has. Callers are expected to have already read
   *  CaregiverDocumentsRepository.listByProfileId() (every version ever
   *  uploaded, not just the current one per slot) so they can remove the
   *  underlying storage objects too; this only clears the DB pointers. */
  async anonymizeDocuments(profileId: string, client?: PoolClient): Promise<void> {
    const runner: QueryRunner = client ?? this.db;
    await runner.query(
      `UPDATE caregiver_profiles
       SET selfie_photo_url = NULL, qualification_document_url = NULL,
           aadhaar_document_url = NULL, other_document_urls = '[]', updated_at = NOW()
       WHERE id = $1`,
      [profileId],
    );
  }

  async getOtherDocumentUrls(profileId: string): Promise<string[]> {
    const result = await this.db.query<{ other_document_urls: string[] }>(
      'SELECT other_document_urls FROM caregiver_profiles WHERE id = $1',
      [profileId],
    );
    return result.rows[0]?.other_document_urls ?? [];
  }

  async appendOtherDocumentUrl(profileId: string, path: string): Promise<void> {
    await this.db.query(
      `UPDATE caregiver_profiles
       SET other_document_urls = other_document_urls || to_jsonb($2::text), updated_at = NOW()
       WHERE id = $1`,
      [profileId, path],
    );
  }
}
