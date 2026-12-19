import { Injectable } from '@nestjs/common';
import { PoolClient } from 'pg';
import { DatabaseService, QueryRunner } from '../database.service';

export interface OrganisationProfileRecord {
  id: string;
  user_id: string;
  /** Human-friendly sequential id, e.g. org_number 500 displays as
   *  "ORG-500" — see organisationDisplayId() in packages/vitacare_shared. */
  org_number: number;
  organisation_name: string;
  contact_person_name: string;
  organisation_type: string;
  city: string;
  area: string | null;
  is_job_posting_blocked: boolean;
  block_reason: string | null;
  terms_accepted: boolean;
  /** Path of the registration / licence / proof document (null for accounts that predate it). */
  registration_document_url: string | null;
  created_at: Date;
  updated_at: Date;
}

export interface CreateOrganisationProfileInput {
  organisation_name: string;
  contact_person_name: string;
  organisation_type: string;
  city: string;
  area: string | null;
  terms_accepted: boolean;
}

/** Self-service side of an organisation account — mirrors
 *  IndividualProfilesRepository's shape. Admin's listing/block/unblock
 *  actions live in AdminOrganisationsRepository instead, same split as the
 *  individual side. */
@Injectable()
export class OrganisationProfilesRepository {
  constructor(private readonly db: DatabaseService) {}

  async create(
    userId: string,
    input: CreateOrganisationProfileInput,
    client?: PoolClient,
  ): Promise<OrganisationProfileRecord> {
    const runner: QueryRunner = client ?? this.db;
    const result = await runner.query<OrganisationProfileRecord>(
      `INSERT INTO organisation_profiles
         (user_id, organisation_name, contact_person_name, organisation_type, city, area, terms_accepted)
       VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING *`,
      [
        userId,
        input.organisation_name,
        input.contact_person_name,
        input.organisation_type,
        input.city,
        input.area,
        input.terms_accepted,
      ],
    );
    return result.rows[0];
  }

  async setRegistrationDocumentUrl(profileId: string, path: string): Promise<void> {
    await this.db.query(
      'UPDATE organisation_profiles SET registration_document_url = $2, updated_at = NOW() WHERE id = $1',
      [profileId, path],
    );
  }

  async findByUserId(userId: string): Promise<OrganisationProfileRecord | null> {
    const result = await this.db.query<OrganisationProfileRecord>(
      'SELECT * FROM organisation_profiles WHERE user_id = $1',
      [userId],
    );
    return result.rows[0] ?? null;
  }

  /** Self-service account deletion — the contact person is an individual,
   *  so their name is anonymized same as users.full_name. organisation_name/
   *  organisation_type/city/area describe the business entity itself, not
   *  a person, and are left intact as a business record. */
  async anonymizeContactPerson(profileId: string, client?: PoolClient): Promise<void> {
    const runner: QueryRunner = client ?? this.db;
    await runner.query(
      `UPDATE organisation_profiles SET contact_person_name = 'Deleted User', registration_document_url = NULL, updated_at = NOW() WHERE id = $1`,
      [profileId],
    );
  }

  /** Same as findByUserId, plus the org's own phone (users.phone — not a
   *  column on this table) — used only where the caller needs to surface a
   *  callable contact number for the org (e.g. admin's requirement detail
   *  view), so the plain findByUserId above stays untouched for every
   *  other caller. */
  async findByUserIdWithPhone(userId: string): Promise<(OrganisationProfileRecord & { phone: string }) | null> {
    const result = await this.db.query<OrganisationProfileRecord & { phone: string }>(
      `SELECT op.*, u.phone
       FROM organisation_profiles op
       JOIN users u ON u.id = op.user_id
       WHERE op.user_id = $1`,
      [userId],
    );
    return result.rows[0] ?? null;
  }

  /** Org's own self-edit of its profile fields — mirrors
   *  AdminOrganisationsRepository.adminUpdate exactly (same dynamic
   *  set-only-what's-provided shape), just scoped to the self-service
   *  repository instead of the admin one. */
  async update(
    userId: string,
    input: {
      organisation_name?: string;
      contact_person_name?: string;
      organisation_type?: string;
      city?: string;
      area?: string;
    },
  ): Promise<void> {
    const entries = Object.entries(input).filter(([, value]) => value !== undefined);
    if (entries.length === 0) return;

    const setClauses = entries.map(([key], i) => `${key} = $${i + 2}`);
    const values = entries.map(([, value]) => value);
    await this.db.query(
      `UPDATE organisation_profiles SET ${setClauses.join(', ')}, updated_at = NOW() WHERE user_id = $1`,
      [userId, ...values],
    );
  }
}
