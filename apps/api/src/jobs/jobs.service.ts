import { APPLY_ELIGIBLE_STATUSES } from '../common/apply-eligibility';
import { NotificationsService } from '../notifications/notifications.service';
import { JOB_APPLICANT_FIELDS, changedAny, jobDisplayId } from '../notifications/notification-templates';
import { Injectable } from '@nestjs/common';
import {
  AdhocHours,
  AuditAction,
  CaregiverCloseReason,
  City,
  DutyType,
  JobApplicationStatus,
  Gender,
  JobStatus,
  MedicalCondition,
  UserRole,
  VerificationStatus,
} from '@vitacare/shared-constants';
import { AppException } from '../common/exceptions/app.exception';
import { PaginationMeta } from '../common/dto/pagination.dto';
import { DatabaseService } from '../database/database.service';
import { JobsRepository } from '../database/repositories/jobs.repository';
import { JobApplicationsRepository } from '../database/repositories/job-applications.repository';
import {
  CareReceiversRepository,
  CreateCareReceiverInput,
} from '../database/repositories/care-receivers.repository';
import { CaregiverProfilesRepository } from '../database/repositories/caregiver-profiles.repository';
import { AdminCaregiversRepository } from '../database/repositories/admin-caregivers.repository';
import { UsersRepository } from '../database/repositories/users.repository';
import { JobAdminNotesRepository } from '../database/repositories/job-admin-notes.repository';
import { IndividualAdminNotesRepository } from '../database/repositories/individual-admin-notes.repository';
import { AuditService } from '../audit/audit.service';
import { FcmService } from '../fcm/fcm.service';
import { CareReceiverDto, CreateJobDto } from './dto/create-job.dto';
import { ListJobsQueryDto } from './dto/list-jobs-query.dto';
import { ListCaregiverJobsQueryDto } from './dto/list-caregiver-jobs-query.dto';
import { ApplyJobDto } from './dto/apply-job.dto';
import { DecideApplicationDto } from './dto/decide-application.dto';
import { CompleteJobDto } from './dto/complete-job.dto';

const DUTY_TYPE_LABELS: Record<DutyType, string> = {
  [DutyType.DAY_DUTY]: 'Day Duty',
  [DutyType.NIGHT_DUTY]: 'Night Duty',
  [DutyType.LIVE_IN]: 'Live-In Care',
  [DutyType.ADHOC]: 'Ad-hoc Visit',
};

// Duty Type is one of exactly 3 fixed shifts — the shift's start/end time
// is implied by which one is picked, not entered separately by the admin.
// Exported for reuse by individual.service.ts, which derives start/end
// time from duty_type the same way when a NurseNow individual posts a
// requirement.
export const DUTY_TYPE_TIMES: Record<DutyType, { start: string | null; end: string | null }> = {
  [DutyType.DAY_DUTY]: { start: '08:00', end: '20:00' },
  [DutyType.NIGHT_DUTY]: { start: '20:00', end: '08:00' },
  [DutyType.LIVE_IN]: { start: null, end: null },
  // Ad-hoc: the patient picks the time of day and the length, see resolveDutyTimes.
  [DutyType.ADHOC]: { start: null, end: null },
};

/** Start/end time and ad-hoc length for a posting. Fixed shifts come from DUTY_TYPE_TIMES; an ad-hoc duty needs
 *  `adhoc_hours` (1, 2, 4 or 8) and `adhoc_time` ("HH:MM"), its end being start + hours (past midnight wraps).
 *  `fallback` (the job's stored values) lets an edit that does not mention them, e.g. from admin-web, keep them. */
export function resolveDutyTimes(
  dutyType: DutyType,
  adhocHours?: number | null,
  adhocTime?: string | null,
  fallback?: { adhoc_hours: number | null; start_time: string | null } | null,
): { start: string | null; end: string | null; adhoc_hours: number | null } {
  if (dutyType !== DutyType.ADHOC) {
    const { start, end } = DUTY_TYPE_TIMES[dutyType];
    return { start, end, adhoc_hours: null };
  }
  const hours = adhocHours ?? fallback?.adhoc_hours ?? null;
  const time = adhocTime ?? fallback?.start_time?.slice(0, 5) ?? null;
  if (!hours || !(AdhocHours as readonly number[]).includes(hours) || !time || !/^([01]\d|2[0-3]):[0-5]\d$/.test(time)) {
    throw new AppException('GEN_001', 'An ad-hoc duty needs its length (1, 2, 4 or 8 hours) and a time of day.');
  }
  const startMinutes = Number(time.slice(0, 2)) * 60 + Number(time.slice(3, 5));
  const endMinutes = (startMinutes + hours * 60) % (24 * 60);
  const end = `${String(Math.floor(endMinutes / 60)).padStart(2, '0')}:${String(endMinutes % 60).padStart(2, '0')}`;
  return { start: time, end, adhoc_hours: hours };
}

const CITY_LABELS: Record<City, string> = {
  [City.BANGALORE]: 'Bangalore',
  [City.MUMBAI]: 'Mumbai',
  [City.HYDERABAD]: 'Hyderabad',
  [City.CHENNAI]: 'Chennai',
  [City.PUNE]: 'Pune',
  [City.DELHI]: 'Delhi',
  [City.GURGAON]: 'Gurgaon',
};

// Exported for reuse by individual.service.ts — a NurseNow individual's
// requirement gets the exact same care-receiver defaulting as an
// admin-posted job. patient_name/age/gender/weight/feeding_type/
// toilet_assistance are hard-required on a care receiver; every other
// field here uses its own inline fallback (?? false/[]/null) rather than
// a shared defaults object.
/**
 * Pregnancy/Japa care is always for a female caregiver: whatever preference
 * was submitted (or none), the posting is stored as `female`.
 */
export function preferredGenderFor(careReceiver: CareReceiverDto, requested?: Gender): Gender | undefined {
  const isPregnancyJapa =
    !!careReceiver.has_medical_condition &&
    (careReceiver.medical_conditions ?? []).includes(MedicalCondition.PREGNANCY_JAPA);
  return isPregnancyJapa ? Gender.FEMALE : requested;
}

export function applyCareReceiverDefaults(dto: CareReceiverDto): CreateCareReceiverInput {
  return {
    patient_name: dto.patient_name,
    age: dto.age,
    gender: dto.gender,
    weight_kg: dto.weight_kg,
    feeding_type: dto.feeding_type,
    has_medical_condition: dto.has_medical_condition ?? false,
    medical_conditions: dto.medical_conditions ?? [],
    medical_condition_other: dto.medical_condition_other ?? null,
    toilet_assistance: dto.toilet_assistance,
    toilet_assistance_other: dto.toilet_assistance_other ?? null,
    requires_vital_monitoring: dto.requires_vital_monitoring ?? false,
    vital_monitoring_types: dto.vital_monitoring_types ?? [],
  };
}

@Injectable()
export class JobsService {
  constructor(
    private readonly db: DatabaseService,
    private readonly jobsRepo: JobsRepository,
    private readonly jobApplicationsRepo: JobApplicationsRepository,
    private readonly careReceiversRepo: CareReceiversRepository,
    private readonly profilesRepo: CaregiverProfilesRepository,
    private readonly adminCaregiversRepo: AdminCaregiversRepository,
    private readonly usersRepo: UsersRepository,
    private readonly jobAdminNotesRepo: JobAdminNotesRepository,
    private readonly individualAdminNotesRepo: IndividualAdminNotesRepository,
    private readonly auditService: AuditService,
    private readonly fcmService: FcmService,
    private readonly notificationsService: NotificationsService,
  ) {}

  async createJob(adminId: string, dto: CreateJobDto, ipAddress: string | null) {
    const job = await this.db.withTransaction(async (client) => {
      const careReceiver = await this.careReceiversRepo.create(
        applyCareReceiverDefaults(dto.care_receiver),
        client,
      );
      const { start, end, adhoc_hours } = resolveDutyTimes(dto.duty_type, dto.adhoc_hours, dto.adhoc_time);
      return this.jobsRepo.create(
        {
          care_receiver_id: careReceiver.id,
          city: dto.city,
          area: dto.area,
          description: dto.description,
          duty_type: dto.duty_type,
          frequency_of_care: dto.frequency_of_care,
          start_time: start,
          end_time: end,
          adhoc_hours,
          start_date: dto.start_date ?? new Date().toISOString().slice(0, 10),
          languages: dto.languages,
          salary_amount: dto.salary_amount,
          preferred_gender: preferredGenderFor(dto.care_receiver, dto.preferred_gender),
          preferred_religion: dto.preferred_religion,
          care_duration: dto.care_duration,
          posted_by: adminId,
          posted_by_role: 'admin',
        },
        client,
      );
    });

    await this.fcmService.sendToAllCaregivers(
      `New Job: ${DUTY_TYPE_LABELS[job.duty_type]} in ${CITY_LABELS[job.city]}`,
      `${job.area ? `${job.area}, ` : ''}${CITY_LABELS[job.city]} | IMMEDIATELY APPLY`,
      { preferredGender: job.preferred_gender },
    );

    await this.auditService.log({
      userId: adminId,
      action: AuditAction.JOB_POSTED,
      entityType: 'jobs',
      entityId: job.id,
      afterValue: { duty_type: job.duty_type, city: job.city, status: job.status },
      ipAddress,
    });

    return job;
  }

  async listJobsForAdmin(query: ListJobsQueryDto) {
    const { items, total } = await this.jobsRepo.listForAdmin(
      {
        status: query.status,
        exclude_closed: query.exclude_closed,
        city: query.city,
        posted_by: query.posted_by,
        gender: query.gender,
        duty_type: query.duty_type,
        language: query.language,
        posted_by_role: query.posted_by_role,
        search: query.search,
        posted_more_than_days_ago: query.posted_more_than_days_ago,
      },
      { page: query.page, limit: query.limit },
    );
    const meta: PaginationMeta = {
      page: query.page,
      limit: query.limit,
      total,
      totalPages: Math.max(1, Math.ceil(total / query.limit)),
    };
    return { data: items, meta };
  }

  async listJobPosters() {
    return this.jobsRepo.listPosters();
  }

  async getJobDetailForAdmin(jobId: string) {
    const job = await this.jobsRepo.findById(jobId);
    if (!job) throw new AppException('GEN_002');
    const [careReceiver, applications, poster, jobNotes] = await Promise.all([
      this.careReceiversRepo.findById(job.care_receiver_id),
      this.jobApplicationsRepo.findByJobId(jobId),
      this.usersRepo.findById(job.posted_by),
      this.jobAdminNotesRepo.findByJobId(jobId),
    ]);
    // A patient's job and the patient are the same note (one job per
    // patient); the older per-job note only shows until the patient has one.
    const patientNotes =
      poster?.role === UserRole.INDIVIDUAL ? await this.individualAdminNotesRepo.findByUserId(job.posted_by) : null;
    const adminNotes = patientNotes ?? jobNotes;
    return {
      ...job,
      care_receiver: careReceiver,
      applications,
      posted_by_role: poster?.role ?? null,
      posted_by_name: poster?.full_name ?? null,
      posted_by_phone: poster?.phone ?? null,
      notes: adminNotes?.notes ?? null,
    };
  }

  /** Admin-only personal/internal note about this job — never exposed to
   *  the job poster or any caregiver-facing endpoint. */
  async upsertNotes(jobId: string, adminId: string, notes: string | null, ipAddress: string | null) {
    const job = await this.jobsRepo.findById(jobId);
    if (!job) throw new AppException('GEN_002');

    // Patient-posted job: the note is the patient's own (same one as on the
    // Patients/Family page), so it is saved there. Admin-posted jobs keep a
    // per-job note.
    const poster = await this.usersRepo.findById(job.posted_by);
    if (poster?.role === UserRole.INDIVIDUAL) {
      const previousPatient = await this.individualAdminNotesRepo.findByUserId(job.posted_by);
      await this.individualAdminNotesRepo.upsert(job.posted_by, adminId, notes);
      await this.auditService.log({
        userId: adminId,
        targetUserId: job.posted_by,
        action: AuditAction.ADMIN_NOTE_ADDED,
        entityType: 'individual_admin_notes',
        entityId: job.posted_by,
        beforeValue: { notes: previousPatient?.notes ?? null },
        afterValue: { notes },
        ipAddress,
      });
      return { message: 'Notes saved' };
    }

    const previous = await this.jobAdminNotesRepo.findByJobId(jobId);
    await this.jobAdminNotesRepo.upsert(jobId, adminId, notes);

    await this.auditService.log({
      userId: adminId,
      action: AuditAction.ADMIN_NOTE_ADDED,
      entityType: 'job_admin_notes',
      entityId: jobId,
      beforeValue: { notes: previous?.notes ?? null },
      afterValue: { notes },
      ipAddress,
    });

    return { message: 'Notes saved' };
  }

  /** Admin edits any field of an existing job (and its care receiver) in
   *  place — same job id, existing applications untouched. If the job was
   *  `closed`, saving the edit also reposts it: status flips back to
   *  `active` and the "New Job" push re-broadcasts to all caregivers. If
   *  the job was `pending_review` (a NurseNow individual's posting
   *  awaiting approval), saving the edit — which requires
   *  frequency_of_care/salary_amount, same validation as always — approves
   *  and activates it the same way, also broadcasting the push (this is
   *  the individual requirement's first time going live, same as any new
   *  job). An edit to an already-`active` job does NOT resend the push, to
   *  avoid spamming caregivers on every minor edit. */
  async updateJob(adminId: string, jobId: string, dto: CreateJobDto, ipAddress: string | null) {
    const existing = await this.jobsRepo.findById(jobId);
    if (!existing) throw new AppException('GEN_002');

    const shouldActivate = existing.status === 'closed' || existing.status === 'pending_review';
    const { start, end, adhoc_hours } = resolveDutyTimes(dto.duty_type, dto.adhoc_hours, dto.adhoc_time, existing);

    const job = await this.db.withTransaction(async (client) => {
      await this.careReceiversRepo.update(
        existing.care_receiver_id,
        applyCareReceiverDefaults(dto.care_receiver),
        client,
      );
      return this.jobsRepo.update(
        jobId,
        {
          city: dto.city,
          area: dto.area,
          description: dto.description,
          duty_type: dto.duty_type,
          frequency_of_care: dto.frequency_of_care,
          start_time: start,
          end_time: end,
          adhoc_hours,
          start_date: dto.start_date ?? existing.start_date,
          languages: dto.languages,
          salary_amount: dto.salary_amount,
          preferred_gender: preferredGenderFor(dto.care_receiver, dto.preferred_gender),
          preferred_religion: dto.preferred_religion,
          care_duration: dto.care_duration,
          status: shouldActivate ? JobStatus.ACTIVE : undefined,
        },
        client,
      );
    });

    if (shouldActivate) {
      await this.fcmService.sendToAllCaregivers(
        `New Job: ${DUTY_TYPE_LABELS[job.duty_type]} in ${CITY_LABELS[job.city]}`,
        `${job.area ? `${job.area}, ` : ''}${CITY_LABELS[job.city]} | IMMEDIATELY APPLY`,
        { preferredGender: job.preferred_gender },
      );
      // Admin approving a patient's pending requirement (via the edit form)
      // is the moment the poster should hear it is live.
      if (existing.status === JobStatus.PENDING_REVIEW) {
        void this.notificationsService.requirementApproved(existing.posted_by, jobDisplayId(job));
      }
    }

    // A new start date or shift means duty reminders already sent were for the
    // wrong time: let the accepted caregiver get fresh ones.
    if (existing.start_date !== job.start_date || existing.duty_type !== job.duty_type) {
      await this.jobApplicationsRepo.resetDutyRemindersForJob(job.id);
    }

    // Applicants of a live (or filled) job hear about a change that matters to
    // them. A pending_review job has none yet; its approval is announced above.
    if (existing.status !== JobStatus.PENDING_REVIEW && changedAny(existing, job, JOB_APPLICANT_FIELDS)) {
      void this.notificationsService.jobUpdated(job.id, jobDisplayId(job));
    }

    await this.auditService.log({
      userId: adminId,
      action: AuditAction.JOB_UPDATED,
      entityType: 'jobs',
      entityId: job.id,
      beforeValue: { duty_type: existing.duty_type, city: existing.city, status: existing.status },
      afterValue: { duty_type: job.duty_type, city: job.city, status: job.status },
      ipAddress,
    });

    return job;
  }

  /** Admin approves a pending_review individual-posted job as-is, without
   *  opening the full edit form first — the same legitimacy-review
   *  activation updateJob() already performs when an admin saves from
   *  pending_review, just reachable as its own one-click action rather
   *  than requiring the admin to resubmit every field unchanged. Reuses
   *  JobsRepository.activate() (the same reactivate-a-cancelled-job
   *  method — clearing cancelled_at is a no-op here since a pending_review
   *  job was never cancelled) and broadcasts the same "New Job" push
   *  every other activation does. Only valid from pending_review (JOB_019
   *  otherwise, same shape as rejectJob's own JOB_011 guard). */
  async approveJob(adminId: string, jobId: string, ipAddress: string | null) {
    const existing = await this.jobsRepo.findById(jobId);
    if (!existing) throw new AppException('GEN_002');
    if (existing.status !== JobStatus.PENDING_REVIEW) throw new AppException('JOB_019');

    const job = await this.jobsRepo.activate(jobId);
    void this.notificationsService.requirementApproved(existing.posted_by, jobDisplayId(job));

    await this.fcmService.sendToAllCaregivers(
      `New Job: ${DUTY_TYPE_LABELS[job.duty_type]} in ${CITY_LABELS[job.city]}`,
      `${job.area ? `${job.area}, ` : ''}${CITY_LABELS[job.city]} | IMMEDIATELY APPLY`,
      { preferredGender: job.preferred_gender },
    );

    await this.auditService.log({
      userId: adminId,
      action: AuditAction.JOB_UPDATED,
      entityType: 'jobs',
      entityId: job.id,
      beforeValue: { status: existing.status },
      afterValue: { status: job.status },
      ipAddress,
    });

    return { message: 'Requirement approved', status: job.status };
  }

  /** Admin sends any job — admin-, patient- or otherwise posted, in any
   *  status — back to pending_review. JOB_021 if it already is. */
  async moveToPendingReview(adminId: string, jobId: string, ipAddress: string | null) {
    const existing = await this.jobsRepo.findById(jobId);
    if (!existing) throw new AppException('GEN_002');
    if (existing.status === JobStatus.PENDING_REVIEW) throw new AppException('JOB_021');

    await this.jobsRepo.moveToPendingReview(jobId);

    await this.auditService.log({
      userId: adminId,
      action: AuditAction.JOB_UPDATED,
      entityType: 'jobs',
      entityId: jobId,
      beforeValue: { status: existing.status },
      afterValue: { status: JobStatus.PENDING_REVIEW },
      ipAddress,
    });

    return { message: 'Moved to pending review', status: JobStatus.PENDING_REVIEW };
  }

  /** Admin declines a pending_review individual-posted job — it never goes
   *  live. Only valid from pending_review; the admin-web UI shouldn't
   *  offer this once a job is already active/closed, but it's guarded
   *  server-side too (JOB_011). */
  async rejectJob(adminId: string, jobId: string, reason: string, ipAddress: string | null) {
    const job = await this.jobsRepo.findById(jobId);
    if (!job) throw new AppException('GEN_002');
    if (job.status !== JobStatus.PENDING_REVIEW) throw new AppException('JOB_011');

    await this.jobsRepo.reject(jobId, reason);
    void this.notificationsService.requirementRejected(job.posted_by, jobDisplayId(job), reason);

    await this.auditService.log({
      userId: adminId,
      action: AuditAction.JOB_UPDATED,
      entityType: 'jobs',
      entityId: jobId,
      beforeValue: { status: job.status },
      afterValue: { status: 'closed', rejection_reason: reason },
      ipAddress,
    });

    return { message: 'Requirement rejected', status: 'closed' };
  }

  async closeJob(adminId: string, jobId: string, ipAddress: string | null) {
    const job = await this.jobsRepo.findById(jobId);
    if (!job) throw new AppException('GEN_002');

    const waiting = await this.jobApplicationsRepo.listApplicantUsers(jobId, ['applied']);
    await this.jobsRepo.close(jobId);
    void this.notificationsService.jobNoLongerOpen(waiting, jobDisplayId(job));

    await this.auditService.log({
      userId: adminId,
      action: AuditAction.JOB_CLOSED,
      entityType: 'jobs',
      entityId: jobId,
      beforeValue: { status: job.status },
      afterValue: { status: 'closed' },
      ipAddress,
    });

    return { message: 'Job closed', status: 'closed' };
  }

  /** Admin reopens a closed job (visible to caregivers again) without re-saving it — the counterpart
   *  of [closeJob]. Works on any closed job — closed by admin, hidden by the family, or closed because
   *  someone was accepted (then another caregiver can apply too). A job that admin REJECTED is refused
   *  (JOB_036): approving it goes through Edit. Clears the hidden marker, bumps posted_at and sends the
   *  same "New Job" push as any other activation. */
  async reopenJob(adminId: string, jobId: string, ipAddress: string | null) {
    const existing = await this.jobsRepo.findById(jobId);
    if (!existing) throw new AppException('GEN_002');
    if (existing.status !== JobStatus.CLOSED) throw new AppException('JOB_037');
    if (existing.rejection_reason != null) throw new AppException('JOB_036');

    const job = await this.jobsRepo.activate(jobId);
    await this.fcmService.sendToAllCaregivers(
      `New Job: ${DUTY_TYPE_LABELS[job.duty_type]} in ${CITY_LABELS[job.city]}`,
      `${job.area ? `${job.area}, ` : ''}${CITY_LABELS[job.city]} | IMMEDIATELY APPLY`,
      { preferredGender: job.preferred_gender },
    );

    await this.auditService.log({
      userId: adminId,
      action: AuditAction.JOB_UPDATED,
      entityType: 'jobs',
      entityId: jobId,
      beforeValue: { status: existing.status, hidden: existing.cancelled_at != null },
      afterValue: { status: job.status, hidden: false },
      ipAddress,
    });

    return { message: 'Job reopened', status: job.status };
  }

  async sendReminder(adminId: string, jobId: string, ipAddress: string | null) {
    const job = await this.jobsRepo.findById(jobId);
    if (!job) throw new AppException('GEN_002');
    if (job.status !== 'active') throw new AppException('JOB_005');

    await this.fcmService.sendToAllCaregivers(
      `Reminder: ${DUTY_TYPE_LABELS[job.duty_type]} in ${CITY_LABELS[job.city]}`,
      `${job.area ? `${job.area}, ` : ''}${CITY_LABELS[job.city]} | APPLY NOW BEFORE IT'S FILLED`,
      { preferredGender: job.preferred_gender },
    );

    await this.auditService.log({
      userId: adminId,
      action: AuditAction.JOB_REMINDER_SENT,
      entityType: 'jobs',
      entityId: jobId,
      afterValue: { duty_type: job.duty_type, city: job.city },
      ipAddress,
    });

    return { message: 'Reminder sent' };
  }

  async listActiveJobsForCaregiver(userId: string, query: ListCaregiverJobsQueryDto) {
    const profile = await this.profilesRepo.findByUserId(userId);
    if (!profile) throw new AppException('PROFILE_019');

    const { items, total } = await this.jobsRepo.listActiveForCaregiver(
      profile.id,
      profile.gender,
      { page: query.page, limit: query.limit },
    );
    const meta: PaginationMeta = {
      page: query.page,
      limit: query.limit,
      total,
      totalPages: Math.max(1, Math.ceil(total / query.limit)),
    };
    return { data: items, meta };
  }

  /** Every job the caregiver is currently accepted onto or has completed —
   *  `GET /caregiver/jobs` only lists active jobs, and an accepted job
   *  closes immediately, so without this a caregiver would have no way to
   *  see their own job(s) again. A caregiver can hold more than one
   *  concurrent accepted job, so this returns all of them, not just the
   *  most recent — durable history, so completed ones stay listed too.
   *  Once accepted onto a job, the caregiver can see and contact whoever
   *  posted it (name + phone only — never the admin's password/code
   *  hashes or fcm_token); that's included inline per job. */
  async listMyAssignedJobs(userId: string) {
    const profile = await this.profilesRepo.findByUserId(userId);
    if (!profile) throw new AppException('PROFILE_019');

    return this.jobsRepo.listAssignedForCaregiver(profile.id);
  }

  /** Every application this caregiver has ever made, regardless of the
   *  job's current status — see JobsRepository.listHistoryForCaregiver's
   *  own doc comment for why this exists alongside listMyAssignedJobs. */
  async listMyJobHistory(userId: string) {
    const profile = await this.profilesRepo.findByUserId(userId);
    if (!profile) throw new AppException('PROFILE_019');

    return this.jobsRepo.listHistoryForCaregiver(profile.id);
  }

  async applyToJob(userId: string, jobId: string, dto: ApplyJobDto, ipAddress: string | null) {
    const profile = await this.profilesRepo.findByUserId(userId);
    if (!profile) throw new AppException('PROFILE_019');
    if (!APPLY_ELIGIBLE_STATUSES.includes(profile.verification_status)) {
      throw new AppException('JOB_001');
    }

    const job = await this.jobsRepo.findById(jobId);
    if (!job) throw new AppException('GEN_002');
    if (job.status !== 'active') throw new AppException('JOB_002');

    // Re-applying — a fresh 'applied' on top of a 'rejected' (pre-acceptance
    // decline/withdrawal) or 'completed' (self-rejected after acceptance)
    // row — is audit-logged distinctly from a first-time apply/decline, so
    // the caregiver's own history and the patient/employer's applicant view
    // can both show a real "Re-applied: <date>" entry (see
    // JobApplicationsRepository.upsert's reapplied_at handling).
    const existing = await this.jobApplicationsRepo.findByJobAndProfile(jobId, profile.id);
    // A caregiver already accepted can't apply to, or decline, the same job: since a job
    // can be live again with accepted caregivers, this would otherwise overwrite their
    // acceptance. They end their engagement with Close Duty.
    if (existing?.status === JobApplicationStatus.ACCEPTED) throw new AppException('JOB_032');
    const isReapply =
      dto.status === JobApplicationStatus.APPLIED &&
      (existing?.status === JobApplicationStatus.REJECTED || existing?.status === JobApplicationStatus.COMPLETED);

    const application = await this.jobApplicationsRepo.upsert(jobId, profile.id, dto.status);
    if (dto.status === JobApplicationStatus.APPLIED) {
      void this.notificationsService.jobApplied(job, jobDisplayId(job));
    }

    await this.auditService.log({
      userId,
      action: isReapply ? AuditAction.JOB_REAPPLIED : AuditAction.JOB_RESPONSE,
      entityType: 'job_applications',
      entityId: application.id,
      beforeValue: existing ? { status: existing.status } : undefined,
      afterValue: { job_id: jobId, status: dto.status },
      ipAddress,
    });

    return { message: 'Application recorded', status: application.status };
  }

  /** Caregiver self-service "I'm done with this job" — the only way out of
   *  `assigned` now that a caregiver can hold several accepted jobs at
   *  once (the old single global "Available for Jobs" button can't say
   *  which job it means). Marks just this application `completed`;
   *  verification_status only drops back to `available` once no other
   *  accepted applications remain — if others are still active, it stays
   *  `assigned`. JOB_008 covers every case where this doesn't apply: never
   *  applied, still `applied`, already `rejected`, or already
   *  `completed`.
   *
   *  This is effectively the caregiver rejecting the job for herself, not
   *  a statement that the underlying need is over — so the job is always
   *  reopened to `active` (mirrors decideApplication's isUndoAccept), the
   *  same way it would be if the patient/admin had un-accepted her
   *  instead. A job only ever has one accepted application at a time, so
   *  there's nothing to check before reopening — whether other `applied`
   *  candidates remain or none at all, it goes straight back to `active`
   *  and stays visible/postable again. */
  async completeJob(userId: string, jobId: string, dto: CompleteJobDto, ipAddress: string | null) {
    const profile = await this.profilesRepo.findByUserId(userId);
    if (!profile) throw new AppException('PROFILE_019');

    const application = await this.jobApplicationsRepo.findByJobAndProfile(jobId, profile.id);
    if (!application || application.status !== JobApplicationStatus.ACCEPTED) {
      throw new AppException('JOB_008');
    }

    const closeReason = dto.close_reason?.trim() || CaregiverCloseReason.NO_REASON;

    let stillAssigned = false;
    let jobReopened = false;
    await this.db.withTransaction(async (client) => {
      await this.jobApplicationsRepo.markCompleted(application.id, closeReason, client);
      // A permanently cancelled job stays closed (reopen() returns false).
      jobReopened = await this.jobsRepo.reopen(jobId, client);
      const remaining = await this.profilesRepo.countAcceptedWork(profile.id, client);
      stillAssigned = remaining > 0;
      if (!stillAssigned) {
        await this.profilesRepo.markAvailable(profile.id, client);
      }
    });

    // Surfaces this event on the posting patient's own admin-web audit
    // history too, not just the caregiver's — only when the job was
    // posted by a NurseNow individual; an admin-posted job has no such
    // "patient" account to target. jobs.posted_by_role isn't a stored
    // column (see JobsRepository.listForAdmin's own join), so it's
    // resolved here the same way — a users lookup on posted_by.
    const job = await this.jobsRepo.findById(jobId);
    const poster = job ? await this.usersRepo.findById(job.posted_by) : null;
    if (job && poster) {
      // Reopened unless the patient permanently cancelled the job.
      void this.notificationsService.caregiverClosedEngagement(poster.id, jobDisplayId(job), jobReopened);
    }

    await this.auditService.log({
      userId,
      targetUserId: poster?.role === UserRole.INDIVIDUAL ? poster.id : undefined,
      action: AuditAction.JOB_COMPLETED,
      entityType: 'job_applications',
      entityId: application.id,
      beforeValue: { status: 'accepted' },
      afterValue: {
        status: 'completed',
        job_status: jobReopened ? 'active' : 'closed',
        verification_status: stillAssigned ? 'assigned' : 'available',
        close_reason: closeReason,
      },
      ipAddress,
    });

    return { message: 'Job marked complete', still_assigned: stillAssigned };
  }

  /** Admin (or, via IndividualService, the patient/family) decision on a
   *  specific applicant. `accepted` closes the job and moves the caregiver
   *  to `assigned` (this IS the offer confirmation) — valid from `applied`
   *  (a normal accept), `rejected` (re-accepting a candidate either side
   *  had previously declined, e.g. after reconsidering), or `completed`
   *  (re-engaging a caregiver who previously closed this same job
   *  themselves via completeJob — that already reopens the job to
   *  `active`, so there's nothing extra to undo here; "Accept Anyway" on
   *  nursenow-app works identically for a closed-by-caregiver candidate as
   *  it does for a previously-rejected one). Only ever one applicant can
   *  be `accepted` on a job at a time — accepting a *different*
   *  application while one is already accepted is JOB_016; the currently-
   *  accepted one must be rejected (undone) first. `rejected` on a
   *  previously-`accepted` application reopens the job and moves the
   *  caregiver back to `available`; `rejected` on a still-`applied`
   *  application just declines it, no side effects. Anything else
   *  (double-accept of the same application, rejecting an already-rejected
   *  one) is JOB_007. */
  async decideApplication(
    adminId: string,
    jobId: string,
    applicationId: string,
    dto: DecideApplicationDto,
    ipAddress: string | null,
  ) {
    const application = await this.jobApplicationsRepo.findById(applicationId);
    if (!application || application.job_id !== jobId) throw new AppException('JOB_006');

    const isAcceptFromApplied =
      dto.status === JobApplicationStatus.ACCEPTED && application.status === JobApplicationStatus.APPLIED;
    const isAcceptFromRejected =
      dto.status === JobApplicationStatus.ACCEPTED && application.status === JobApplicationStatus.REJECTED;
    const isAcceptFromCompleted =
      dto.status === JobApplicationStatus.ACCEPTED && application.status === JobApplicationStatus.COMPLETED;
    const isUndoAccept =
      dto.status === JobApplicationStatus.REJECTED && application.status === JobApplicationStatus.ACCEPTED;
    const isRejectFromApplied =
      dto.status === JobApplicationStatus.REJECTED && application.status === JobApplicationStatus.APPLIED;
    const isAccepting = isAcceptFromApplied || isAcceptFromRejected || isAcceptFromCompleted;

    if (!isAccepting && !isUndoAccept && !isRejectFromApplied) {
      throw new AppException('JOB_007');
    }

    // Several caregivers can be accepted on the same job (the patient makes a closed job
    // live again to add another), so there is no one-accepted-at-a-time check here.

    const caregiverDetail = await this.adminCaregiversRepo.getDetailById(application.profile_id);
    if (!caregiverDetail) throw new AppException('PROFILE_019');

    let remainingAccepted = 0;
    let jobReopened = false;
    await this.db.withTransaction(async (client) => {
      await this.jobApplicationsRepo.decide(applicationId, dto.status, adminId, client, dto.reason);
      if (isAccepting) {
        await this.jobsRepo.close(jobId, client);
        await this.profilesRepo.markAssignedUnlessPendingCall(application.profile_id, client);
      } else if (isUndoAccept) {
        // Reopens the job unless it was permanently cancelled by the patient.
        jobReopened = await this.jobsRepo.reopen(jobId, client);
        // A caregiver can hold several accepted jobs/requirements at once;
        // only free them once none remain (the one just rejected is already
        // no longer 'accepted' at this point — decide() ran above).
        remainingAccepted = await this.profilesRepo.countAcceptedWork(application.profile_id, client);
        if (remainingAccepted === 0) {
          await this.profilesRepo.markAvailable(application.profile_id, client);
        }
      }
    });

    const decidedJob = await this.jobsRepo.findById(jobId);
    void this.notificationsService.applicationDecided(caregiverDetail.user_id, {
      accepted: isAccepting,
      displayId: decidedJob ? jobDisplayId(decidedJob) : 'your application',
      reason: dto.reason,
    });

    await this.auditService.log({
      userId: adminId,
      targetUserId: caregiverDetail.user_id,
      action: AuditAction.JOB_APPLICATION_DECIDED,
      entityType: 'job_applications',
      entityId: applicationId,
      beforeValue: { status: application.status },
      afterValue: {
        status: dto.status,
        ...(isAccepting ? { job_status: 'closed', caregiver_status: 'assigned' } : {}),
        ...(isUndoAccept
          ? { job_status: jobReopened ? 'active' : 'closed', caregiver_status: remainingAccepted === 0 ? 'available' : 'assigned' }
          : {}),
        // Present on a patient's/organisation's own reject (mandatory there,
        // JOB_012) — never on admin's own reject, which stays reason-optional.
        ...(dto.reason ? { reason: dto.reason } : {}),
      },
      ipAddress,
    });

    return { message: 'Application updated', status: dto.status };
  }
}
