import { EngagementFeedbackRepository } from '../database/repositories/engagement-feedback.repository';
import { overallRating } from '../feedback/overall-rating';
import { NotificationsService } from '../notifications/notifications.service';
import { Injectable } from '@nestjs/common';
import * as bcrypt from 'bcrypt';
import { AuditAction, Config, DocumentType, UserRole, Validation } from '@vitacare/shared-constants';
import { AppException } from '../common/exceptions/app.exception';
import {
  CaregiverProfilesRepository,
  CaregiverProfileFullRecord,
} from '../database/repositories/caregiver-profiles.repository';
import { CaregiverDocumentsRepository } from '../database/repositories/caregiver-documents.repository';
import { CaregiverLanguagesRepository } from '../database/repositories/caregiver-languages.repository';
import { CaregiverPreferredCitiesRepository } from '../database/repositories/caregiver-preferred-cities.repository';
import { UsersRepository } from '../database/repositories/users.repository';
import { DatabaseService } from '../database/database.service';
import { EmailService } from '../email/email.service';
import { AuditService } from '../audit/audit.service';
import { UploadService } from '../upload/upload.service';
import { EditProfileDto } from './dto/edit-profile.dto';
import { UpdatePhoneDto } from './dto/update-phone.dto';
import { UpdateCodeDto } from './dto/update-code.dto';
import { UploadDocumentDto } from './dto/upload-document.dto';
import { UpdateFcmTokenDto } from './dto/update-fcm-token.dto';
import { DeleteAccountDto } from './dto/delete-account.dto';

// Once an admin has approved a caregiver, their selfie and documents are frozen: they can only be
// replaced while waiting for approval (pending_call) or after a rejection (to fix what was flagged).
const DOCUMENTS_LOCKED_STATUSES = ['available', 'unavailable', 'assigned'];

@Injectable()
export class CaregiverService {
  constructor(
    private readonly db: DatabaseService,
    private readonly usersRepo: UsersRepository,
    private readonly profilesRepo: CaregiverProfilesRepository,
    private readonly documentsRepo: CaregiverDocumentsRepository,
    private readonly languagesRepo: CaregiverLanguagesRepository,
    private readonly preferredCitiesRepo: CaregiverPreferredCitiesRepository,
    private readonly uploadService: UploadService,
    private readonly emailService: EmailService,
    private readonly auditService: AuditService,
    private readonly notificationsService: NotificationsService,
    private readonly feedbackRepo: EngagementFeedbackRepository,
  ) {}

  async getProfile(userId: string) {
    const profile = await this.requireFullProfile(userId);
    const [languages, preferredCities] = await Promise.all([
      this.languagesRepo.findByProfileId(profile.id),
      this.preferredCitiesRepo.findByProfileId(profile.id),
    ]);

    const [selfieUrl, qualificationUrl, aadhaarUrl, otherUrls] = await Promise.all([
      this.uploadService.getSignedUrlOrNull(Config.STORAGE_BUCKET, profile.selfie_photo_url),
      this.uploadService.getSignedUrlOrNull(
        Config.STORAGE_BUCKET,
        profile.qualification_document_url,
      ),
      this.uploadService.getSignedUrlOrNull(Config.STORAGE_BUCKET, profile.aadhaar_document_url),
      Promise.all(
        (profile.other_document_urls ?? []).map((path) =>
          this.uploadService.getSignedUrl(Config.STORAGE_BUCKET, path),
        ),
      ),
    ]);

    return {
      user_id: profile.user_id,
      profile_id: profile.id,
      caregiver_number: profile.caregiver_number,
      full_name: profile.full_name,
      phone: profile.phone,
      email: profile.email,
      gender: profile.gender,
      age: profile.age,
      selfie_photo_url: selfieUrl,
      languages,
      highest_qualification: profile.highest_qualification,
      qualification_document_url: qualificationUrl,
      aadhaar_document_url: aadhaarUrl,
      other_document_urls: otherUrls,
      religion: profile.religion,
      terms_accepted: profile.terms_accepted,
      verification_status: profile.verification_status,
      rejection_message: profile.rejection_message,
      preferred_cities: preferredCities,
      overall_rating: overallRating(await this.feedbackRepo.averageRatingForCaregiver(profile.id)),
      created_at: profile.created_at,
    };
  }

  /** The profile shown to an individual/organisation reviewing a caregiver
   *  who applied to their job/requirement — the full profile, same shape
   *  as getProfile()/admin's own caregiver detail, including email,
   *  signed Aadhaar/qualification/other-document URLs, and preferred
   *  cities. Callers (IndividualService/OrganisationRequirementsService)
   *  do their own job/requirement + application ownership check before
   *  calling this — this method itself doesn't know who's asking, but
   *  every caller is already scoped to "this caregiver applied to my own
   *  posting", not an arbitrary lookup. */
  async getApplicantProfile(profileId: string) {
    const profile = await this.profilesRepo.findFullById(profileId);
    if (!profile) throw new AppException('GEN_002');
    const [languages, preferredCities] = await Promise.all([
      this.languagesRepo.findByProfileId(profile.id),
      this.preferredCitiesRepo.findByProfileId(profile.id),
    ]);

    const [selfieUrl, qualificationUrl, aadhaarUrl, otherUrls] = await Promise.all([
      this.uploadService.getSignedUrlOrNull(Config.STORAGE_BUCKET, profile.selfie_photo_url),
      this.uploadService.getSignedUrlOrNull(
        Config.STORAGE_BUCKET,
        profile.qualification_document_url,
      ),
      this.uploadService.getSignedUrlOrNull(Config.STORAGE_BUCKET, profile.aadhaar_document_url),
      Promise.all(
        (profile.other_document_urls ?? []).map((path) =>
          this.uploadService.getSignedUrl(Config.STORAGE_BUCKET, path),
        ),
      ),
    ]);

    return {
      user_id: profile.user_id,
      profile_id: profile.id,
      caregiver_number: profile.caregiver_number,
      full_name: profile.full_name,
      phone: profile.phone,
      email: profile.email,
      gender: profile.gender,
      age: profile.age,
      selfie_photo_url: selfieUrl,
      languages,
      highest_qualification: profile.highest_qualification,
      qualification_document_url: qualificationUrl,
      aadhaar_document_url: aadhaarUrl,
      other_document_urls: otherUrls,
      religion: profile.religion,
      terms_accepted: profile.terms_accepted,
      verification_status: profile.verification_status,
      rejection_message: profile.rejection_message,
      preferred_cities: preferredCities,
      overall_rating: overallRating(await this.feedbackRepo.averageRatingForCaregiver(profile.id)),
      created_at: profile.created_at,
    };
  }

  /** Single self-edit endpoint for every caregiver-editable field — age,
   *  languages, highest_qualification. full_name, gender, and religion are
   *  intentionally absent — locked from self-edit once set at registration;
   *  only admins can change them (see update-phone.dto.ts and
   *  update-code.dto.ts for the identity-sensitive fields that live on
   *  their own endpoints, each with different review-trigger semantics).
   *  Any subset of fields — only what's provided gets written/diffed.
   *  While rejected, any actual change here auto-resubmits (sends the
   *  caregiver back to pending_call) instead of just flagging
   *  has_pending_edits — no separate "resubmit" action needed. */
  async editProfile(userId: string, dto: EditProfileDto, ipAddress: string | null = null) {
    const profile = await this.requireFullProfile(userId);

    const before: Record<string, unknown> = {};
    const after: Record<string, unknown> = {};

    if (dto.age !== undefined && dto.age !== profile.age) {
      before.age = profile.age;
      after.age = dto.age;
    }
    if (
      dto.highest_qualification !== undefined &&
      dto.highest_qualification !== profile.highest_qualification
    ) {
      before.highest_qualification = profile.highest_qualification;
      after.highest_qualification = dto.highest_qualification;
    }

    let languagesChanged = false;
    if (dto.languages !== undefined) {
      const previousLanguages = await this.languagesRepo.findByProfileId(profile.id);
      const prevSorted = [...previousLanguages].sort();
      const nextSorted = [...dto.languages].sort();
      if (prevSorted.join(',') !== nextSorted.join(',')) {
        before.languages = prevSorted;
        after.languages = nextSorted;
        languagesChanged = true;
      }
    }

    const scalarFieldsChanged = Object.keys(after).some((field) => field !== 'languages');
    const anyChanged = scalarFieldsChanged || languagesChanged;

    await this.db.withTransaction(async (client) => {
      if (scalarFieldsChanged) {
        await this.profilesRepo.editFields(profile.id, {
          age: dto.age,
          highest_qualification: dto.highest_qualification,
        });
      } else if (anyChanged) {
        // languages-only change — editFields would be a no-op for an
        // all-undefined input, so flag explicitly instead.
        await this.profilesRepo.flagPendingEdits(profile.id);
      }
      if (languagesChanged) {
        await this.languagesRepo.replaceForProfile(profile.id, dto.languages!, client);
      }
    });

    // Qualification is review-worthy; age/languages only flag pending edits (unless rejected).
    const wasResubmitted =
      anyChanged &&
      (after.highest_qualification !== undefined
        ? await this.triggerReReview(profile)
        : await this.triggerResubmitIfRejected(profile));

    if (anyChanged) {
      void this.emailService.sendToAdmin(
        'Caregiver profile updated (pending review)',
        `${profile.full_name} updated their profile:\n` +
          Object.keys(after)
            .map((field) => `${field}: "${before[field]}" -> "${after[field]}"`)
            .join('\n'),
      );
      await this.auditService.log({
        userId,
        action: AuditAction.PROFILE_UPDATED,
        entityType: 'caregiver_profiles',
        entityId: profile.id,
        beforeValue: before,
        afterValue: after,
        ipAddress,
      });
    }

    return {
      message: 'Profile updated',
      has_pending_edits: true,
      verification_status: wasResubmitted ? 'pending_call' : profile.verification_status,
    };
  }

  /** Phone is identity-sensitive: changing it re-sends a verified/available/
   *  rejected caregiver for review (unlike every other self-editable field). */
  async updatePhone(userId: string, dto: UpdatePhoneDto, ipAddress: string | null = null) {
    const profile = await this.requireFullProfile(userId);
    if (dto.phone === profile.phone) {
      return { message: 'Phone number updated', verification_status: profile.verification_status };
    }

    const existing = await this.usersRepo.findByPhoneAndRoles(dto.phone, [UserRole.CAREGIVER]);
    if (existing) throw new AppException('AUTH_001');

    await this.usersRepo.updatePhone(userId, dto.phone);
    const wasReReviewed = await this.triggerReReview(profile);

    void this.emailService.sendToAdmin(
      'Caregiver phone number changed',
      `${profile.full_name} changed their phone number from ${profile.phone} to ${dto.phone}.` +
        (wasReReviewed ? ' Their profile has been sent back for re-review.' : ''),
    );
    await this.auditService.log({
      userId,
      action: AuditAction.PHONE_CHANGED,
      entityType: 'caregiver_profiles',
      entityId: profile.id,
      beforeValue: { phone: profile.phone },
      afterValue: { phone: dto.phone },
      ipAddress,
    });

    return {
      message: 'Phone number updated',
      verification_status: wasReReviewed ? 'pending_call' : profile.verification_status,
    };
  }

  /** PIN change never triggers re-review (unlike phone/Aadhaar) — it's
   *  purely an account-security action, not an identity change. */
  async updateCode(userId: string, dto: UpdateCodeDto, ipAddress: string | null = null) {
    const profile = await this.requireFullProfile(userId);
    const codeHash = await bcrypt.hash(dto.code, Config.BCRYPT_SALT_ROUNDS);
    await this.usersRepo.updateCodeHash(userId, codeHash);

    await this.auditService.log({
      userId,
      action: AuditAction.CODE_CHANGED,
      entityType: 'caregiver_profiles',
      entityId: profile.id,
      ipAddress,
    });

    return { message: 'Login code updated' };
  }

  /** A review-worthy change (qualification, phone, Aadhaar, qualification or other documents) sends her back to `pending_call` for admin
   *  re-review, whatever her status — available, unavailable, assigned or rejected.
   *  Jobs she already applied to or holds are untouched: the poster can still accept or
   *  reject her there. While `pending_call` she cannot apply to anything new
   *  (APPLY_ELIGIBLE_STATUSES). Returns whether the status actually changed. */
  private async triggerReReview(profile: { id: string; verification_status: string }): Promise<boolean> {
    await this.profilesRepo.markForReReview(profile.id);
    return profile.verification_status !== 'pending_call';
  }

  /** Selfie, age and language edits don't need a fresh review — only a rejected caregiver
   *  is resubmitted by them (any edit fixes what was flagged). */
  private async triggerResubmitIfRejected(profile: { id: string; verification_status: string }): Promise<boolean> {
    if (profile.verification_status !== 'rejected') return false;
    await this.profilesRepo.markForReReview(profile.id);
    return true;
  }

  async uploadSelfie(userId: string, file: Express.Multer.File | undefined) {
    if (!file) throw new AppException('UPLOAD_001');
    const profile = await this.requireFullProfile(userId);
    if (DOCUMENTS_LOCKED_STATUSES.includes(profile.verification_status)) throw new AppException('PROFILE_023');

    const ext = this.uploadService.extractExtension(file.originalname);
    // Every version gets its own path (timestamp suffix) instead of a
    // fixed filename, so a replace never overwrites the previous file in
    // storage — see CLAUDE.md's document-versioning note. The old path
    // stays exactly as recorded on its own caregiver_documents row.
    const path = `${profile.id}/selfie_${Date.now()}${ext ? `.${ext}` : ''}`;
    await this.uploadService.uploadFile(Config.STORAGE_BUCKET, path, file.buffer, file.mimetype);
    await this.profilesRepo.setSelfieUrl(profile.id, path);
    await this.documentsRepo.recordVersion(profile.id, 'selfie', path, userId, 'caregiver');
    await this.triggerResubmitIfRejected(profile);

    return { message: 'Selfie uploaded', file_path: `${Config.STORAGE_BUCKET}/${path}` };
  }

  async uploadDocument(
    userId: string,
    dto: UploadDocumentDto,
    file: Express.Multer.File | undefined,
  ) {
    if (!file) throw new AppException('UPLOAD_001');
    const profile = await this.requireFullProfile(userId);
    if (DOCUMENTS_LOCKED_STATUSES.includes(profile.verification_status)) throw new AppException('PROFILE_023');
    const ext = this.uploadService.extractExtension(file.originalname);

    let path: string;
    if (dto.document_type === DocumentType.QUALIFICATION) {
      path = `${profile.id}/qualification_${Date.now()}${ext ? `.${ext}` : ''}`;
      await this.uploadService.uploadFile(Config.STORAGE_BUCKET, path, file.buffer, file.mimetype);
      await this.profilesRepo.setQualificationDocumentUrl(profile.id, path);
      await this.documentsRepo.recordVersion(profile.id, 'qualification', path, userId, 'caregiver');
      await this.triggerReReview(profile);
    } else if (dto.document_type === DocumentType.AADHAAR) {
      path = `${profile.id}/aadhaar_${Date.now()}${ext ? `.${ext}` : ''}`;
      await this.uploadService.uploadFile(Config.STORAGE_BUCKET, path, file.buffer, file.mimetype);
      await this.profilesRepo.setAadhaarDocumentUrl(profile.id, path);
      await this.documentsRepo.recordVersion(profile.id, 'aadhaar', path, userId, 'caregiver');
      // Re-uploading Aadhaar on an already-verified profile is identity-
      // sensitive — send it back for review, same rule as phone changes.
      await this.triggerReReview(profile);
    } else {
      const existing = await this.profilesRepo.getOtherDocumentUrls(profile.id);
      if (existing.length >= Validation.MAX_OTHER_DOCUMENTS) {
        throw new AppException('UPLOAD_003');
      }
      const index = existing.length + 1;
      path = `${profile.id}/other_${index}_${Date.now()}${ext ? `.${ext}` : ''}`;
      await this.uploadService.uploadFile(Config.STORAGE_BUCKET, path, file.buffer, file.mimetype);
      await this.profilesRepo.appendOtherDocumentUrl(profile.id, path);
      await this.documentsRepo.recordVersion(profile.id, 'other', path, userId, 'caregiver', index);
      await this.triggerReReview(profile);
    }

    return {
      message: 'Document uploaded',
      document_type: dto.document_type,
      file_path: `${Config.STORAGE_BUCKET}/${path}`,
    };
  }

  async getVerificationStatus(userId: string) {
    const profile = await this.requireFullProfile(userId);
    return {
      verification_status: profile.verification_status,
      rejection_message: profile.rejection_message,
      verified_at: profile.verified_at,
    };
  }

  async updateFcmToken(userId: string, dto: UpdateFcmTokenDto) {
    await this.notificationsService.registerDevice(userId, dto.token);
    return { message: 'FCM token updated' };
  }

  /** Logout: forget this device only. Idempotent; scoped to this account. */
  async removeFcmToken(userId: string, dto: UpdateFcmTokenDto) {
    await this.usersRepo.removeFcmToken(userId, dto.token);
    return { message: 'FCM token removed' };
  }

  /** Self-service account deletion. Requires re-entering the PIN (AUTH_008
   *  on mismatch) since this is irreversible. Document storage paths are
   *  captured from the full upload history — not just the current
   *  selfie/Aadhaar/qualification/other URLs — before the DB rows that
   *  reference them are anonymized, then removed from storage best-effort:
   *  a storage failure must never block the deletion itself, since the DB
   *  side (which already anonymized and deactivated the account) is what
   *  actually satisfies the request. */
  async deleteAccount(userId: string, dto: DeleteAccountDto, ipAddress: string | null = null) {
    const profile = await this.requireFullProfile(userId);
    const user = await this.usersRepo.findById(userId);
    if (!user?.code_hash || !(await bcrypt.compare(dto.code, user.code_hash))) {
      throw new AppException('AUTH_008');
    }

    const documentVersions = await this.documentsRepo.listByProfileId(profile.id);

    await this.db.withTransaction(async (client) => {
      await this.usersRepo.anonymizeAndDeactivate(userId, client);
      await this.profilesRepo.anonymizeDocuments(profile.id, client);
      // Feedback the caregiver wrote about families is their own content: it goes with the account.
      await client.query('DELETE FROM engagement_feedback WHERE author_user_id = $1', [userId]);
    });

    await Promise.all(
      documentVersions.map((version) =>
        this.uploadService.deleteFile(Config.STORAGE_BUCKET, version.path).catch(() => {
          // Best-effort cleanup — see method doc above.
        }),
      ),
    );

    await this.auditService.log({
      userId,
      action: AuditAction.ACCOUNT_DELETED,
      entityType: 'caregiver_profiles',
      entityId: profile.id,
      ipAddress,
    });

    return { message: 'Account deleted' };
  }

  private async requireFullProfile(userId: string): Promise<CaregiverProfileFullRecord> {
    const profile = await this.profilesRepo.findFullByUserId(userId);
    if (!profile) throw new AppException('PROFILE_019');
    return profile;
  }
}
