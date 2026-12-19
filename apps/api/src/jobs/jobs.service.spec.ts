import { JobsService, preferredGenderFor } from './jobs.service';
import { VerificationStatus } from '@vitacare/shared-constants';

describe('JobsService', () => {
  let service: JobsService;
  let notificationsService: any;
  let db: any;
  let jobsRepo: any;
  let jobApplicationsRepo: any;
  let careReceiversRepo: any;
  let profilesRepo: any;
  let adminCaregiversRepo: any;
  let usersRepo: any;
  let jobAdminNotesRepo: any;
  let individualAdminNotesRepo: any;
  let auditService: any;
  let fcmService: any;

  const careReceiver = {
    id: 'cr-1',
    patient_name: 'Asha Rao',
    age: 72,
    gender: 'female',
    weight_kg: 58,
    feeding_type: 'oral_feeding',
    has_medical_condition: false,
    medical_conditions: [],
    toilet_assistance: ['others'],
    requires_vital_monitoring: false,
    vital_monitoring_types: [],
  };

  const job = {
    id: 'job-1',
    care_receiver_id: 'cr-1',
    city: 'bangalore',
    area: 'Indiranagar',
    description: 'Need a caregiver',
    duty_type: 'live_in',
    frequency_of_care: 'daily',
    start_time: null,
    end_time: null,
    start_date: null,
    languages: ['hindi'],
    salary_amount: '30000',
    preferred_gender: 'female',
    preferred_religion: null,
    status: 'active',
    posted_by: 'admin-1',
    posted_at: new Date(),
    created_at: new Date(),
    updated_at: new Date(),
  };

  beforeEach(() => {
    db = { withTransaction: jest.fn((fn: any) => fn({ query: jest.fn() })) };
    jobsRepo = {
      create: jest.fn().mockResolvedValue(job),
      update: jest.fn().mockResolvedValue(job),
      findById: jest.fn(),
      moveToPendingReview: jest.fn(),
      listForAdmin: jest.fn(),
      listPosters: jest.fn(),
      listActiveForCaregiver: jest.fn(),
      listAssignedForCaregiver: jest.fn(),
      close: jest.fn(),
      reopen: jest.fn().mockResolvedValue(true),
      reject: jest.fn(),
      activate: jest.fn(),
    };
    jobApplicationsRepo = {
      upsert: jest.fn(),
      findById: jest.fn(),
      findByJobAndProfile: jest.fn(),
      findAcceptedForJob: jest.fn(),
      decide: jest.fn(),
      findByJobId: jest.fn(),
      markCompleted: jest.fn(),
      countAcceptedByProfileId: jest.fn(),
      resetDutyRemindersForJob: jest.fn(),
      listApplicantUsers: jest.fn().mockResolvedValue([]),
    };
    careReceiversRepo = {
      create: jest.fn().mockResolvedValue(careReceiver),
      update: jest.fn().mockResolvedValue(careReceiver),
      findById: jest.fn().mockResolvedValue(careReceiver),
    };
    profilesRepo = { findByUserId: jest.fn(), markAvailable: jest.fn(), markAssignedUnlessPendingCall: jest.fn(), countAcceptedWork: jest.fn() };
    adminCaregiversRepo = { getDetailById: jest.fn(), updateStatus: jest.fn() };
    usersRepo = { findById: jest.fn() };
    jobAdminNotesRepo = { findByJobId: jest.fn(), upsert: jest.fn() };
    individualAdminNotesRepo = { findByUserId: jest.fn(), upsert: jest.fn() };
    auditService = { log: jest.fn() };
    fcmService = { sendToAllCaregivers: jest.fn() };
    notificationsService = {
      registerDevice: jest.fn(),
      requirementApproved: jest.fn(),
      requirementRejected: jest.fn(),
      jobApplied: jest.fn(),
      organisationRequirementApplied: jest.fn(),
      applicationDecided: jest.fn(),
      jobUpdated: jest.fn(),
      jobCancelled: jest.fn(),
      jobNoLongerOpen: jest.fn(),
      caregiverClosedEngagement: jest.fn(),
      organisationRequirementUpdated: jest.fn(),
      organisationRequirementNoLongerOpen: jest.fn(),
    };
    service = new JobsService(
      db,
      jobsRepo,
      jobApplicationsRepo,
      careReceiversRepo,
      profilesRepo,
      adminCaregiversRepo,
      usersRepo,
      jobAdminNotesRepo,
      individualAdminNotesRepo,
      auditService,
      fcmService,
      notificationsService,
    );
  });

  describe('createJob', () => {
    const dto = {
      care_receiver: {
        patient_name: 'Asha Rao',
        age: 72 as any,
        gender: 'female' as any,
        weight_kg: 58 as any,
        feeding_type: 'oral_feeding' as any,
        has_medical_condition: false,
        toilet_assistance: ['others'] as any,
        requires_vital_monitoring: false,
      },
      city: 'bangalore' as any,
      area: 'Indiranagar',
      description: 'Need a caregiver',
      duty_type: 'live_in' as any,
      frequency_of_care: 'daily' as any,
      start_date: '2026-09-01',
      languages: ['hindi'] as any,
      salary_amount: '30000',
      preferred_gender: 'female' as any,
      care_duration: 'few_weeks' as any,
    };

    it('creates the care receiver + job in one transaction, broadcasts a push, and audit-logs it', async () => {
      const result = await service.createJob('admin-1', dto, '127.0.0.1');
      expect(result).toEqual(job);
      expect(db.withTransaction).toHaveBeenCalled();
      expect(careReceiversRepo.create).toHaveBeenCalledWith(
        expect.objectContaining({
          age: 72,
          toilet_assistance: ['others'],
        }),
        expect.anything(),
      );
      expect(fcmService.sendToAllCaregivers).toHaveBeenCalledWith(
        'New Job: Live-In Care in Bangalore',
        'Indiranagar, Bangalore | IMMEDIATELY APPLY',
        { preferredGender: 'female' },
      );
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ userId: 'admin-1', action: 'job_posted', entityId: 'job-1' }),
      );
    });

    it("passes posted_by_role: 'admin' to jobsRepo.create so it advances admin_job_number, not patient_job_number", async () => {
      await service.createJob('admin-1', dto, null);
      expect(jobsRepo.create).toHaveBeenCalledWith(
        expect.objectContaining({ posted_by_role: 'admin' }),
        expect.anything(),
      );
    });

    it('derives start/end time from duty_type instead of accepting them as input', async () => {
      await service.createJob('admin-1', { ...dto, duty_type: 'day_duty' as any }, null);
      expect(jobsRepo.create).toHaveBeenCalledWith(
        expect.objectContaining({ start_time: '08:00', end_time: '20:00' }),
        expect.anything(),
      );

      await service.createJob('admin-1', { ...dto, duty_type: 'night_duty' as any }, null);
      expect(jobsRepo.create).toHaveBeenCalledWith(
        expect.objectContaining({ start_time: '20:00', end_time: '08:00' }),
        expect.anything(),
      );

      await service.createJob('admin-1', { ...dto, duty_type: 'live_in' as any }, null);
      expect(jobsRepo.create).toHaveBeenCalledWith(
        expect.objectContaining({ start_time: null, end_time: null }),
        expect.anything(),
      );
    });

    it('defaults optional medical/toilet "other" free-text fields to null when omitted', async () => {
      const minimalDto = {
        ...dto,
        care_receiver: {
          patient_name: 'Asha Rao',
          age: 72,
          gender: 'female',
          weight_kg: 58,
          feeding_type: 'oral_feeding',
          toilet_assistance: ['independent'],
        } as any,
      };
      await service.createJob('admin-1', minimalDto, null);
      expect(careReceiversRepo.create).toHaveBeenCalledWith(
        {
          patient_name: 'Asha Rao',
          age: 72,
          gender: 'female',
          weight_kg: 58,
          feeding_type: 'oral_feeding',
          has_medical_condition: false,
          medical_conditions: [],
          medical_condition_other: null,
          toilet_assistance: ['independent'],
          toilet_assistance_other: null,
          requires_vital_monitoring: false,
          vital_monitoring_types: [],
        },
        expect.anything(),
      );
    });

    it('passes through medical_condition_other and toilet_assistance_other when provided', async () => {
      await service.createJob(
        'admin-1',
        {
          ...dto,
          care_receiver: {
            ...dto.care_receiver,
            has_medical_condition: true,
            medical_conditions: ['other'] as any,
            medical_condition_other: 'Chronic back pain',
            toilet_assistance: ['others'] as any,
            toilet_assistance_other: 'Needs help transferring to commode',
          },
        },
        null,
      );
      expect(careReceiversRepo.create).toHaveBeenCalledWith(
        expect.objectContaining({
          medical_condition_other: 'Chronic back pain',
          toilet_assistance_other: 'Needs help transferring to commode',
        }),
        expect.anything(),
      );
    });
  });

  describe('updateJob', () => {
    const dto = {
      care_receiver: {
        patient_name: 'Asha Rao',
        age: 73 as any,
        gender: 'female' as any,
        weight_kg: 60 as any,
        feeding_type: 'oral_feeding' as any,
        has_medical_condition: false,
        toilet_assistance: ['others'] as any,
        requires_vital_monitoring: false,
      },
      city: 'bangalore' as any,
      area: 'Koramangala',
      description: 'Updated description',
      duty_type: 'day_duty' as any,
      frequency_of_care: 'daily' as any,
      start_date: '2026-09-01',
      languages: ['hindi', 'english'] as any,
      salary_amount: '35000',
      preferred_gender: 'female' as any,
      care_duration: 'few_weeks' as any,
    };

    it('throws GEN_002 when the job does not exist', async () => {
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.updateJob('admin-1', 'missing', dto, null)).rejects.toMatchObject({
        code: 'GEN_002',
      });
    });

    it('updates the care receiver and job in one transaction, audit-logs it, and does NOT resend a push for an already-active job', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'active' });
      jobsRepo.update.mockResolvedValue({ ...job, city: 'bangalore', duty_type: 'day_duty', area: 'Koramangala' });

      const result = await service.updateJob('admin-1', 'job-1', dto, '127.0.0.1');

      expect(db.withTransaction).toHaveBeenCalled();
      expect(careReceiversRepo.update).toHaveBeenCalledWith(
        'cr-1',
        expect.objectContaining({
          age: 73,
          toilet_assistance: ['others'],
        }),
        expect.anything(),
      );
      expect(jobsRepo.update).toHaveBeenCalledWith(
        'job-1',
        expect.objectContaining({
          city: 'bangalore',
          area: 'Koramangala',
          duty_type: 'day_duty',
          start_time: '08:00',
          end_time: '20:00',
          status: undefined,
        }),
        expect.anything(),
      );
      expect(fcmService.sendToAllCaregivers).not.toHaveBeenCalled();
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ userId: 'admin-1', action: 'job_updated', entityId: 'job-1' }),
      );
      expect(result.area).toBe('Koramangala');
    });

    it('reposts (reopens + re-broadcasts) a closed job on edit', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'closed' });
      jobsRepo.update.mockResolvedValue({ ...job, status: 'active', duty_type: 'day_duty', area: 'Koramangala' });

      await service.updateJob('admin-1', 'job-1', dto, null);

      expect(jobsRepo.update).toHaveBeenCalledWith(
        'job-1',
        expect.objectContaining({ status: 'active' }),
        expect.anything(),
      );
      expect(fcmService.sendToAllCaregivers).toHaveBeenCalledWith(
        'New Job: Day Duty in Bangalore',
        'Koramangala, Bangalore | IMMEDIATELY APPLY',
        { preferredGender: 'female' },
      );
    });

    it('approves+activates a pending_review individual requirement on edit (admin providing frequency/salary), and broadcasts the push', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'pending_review', frequency_of_care: null, salary_amount: null });
      jobsRepo.update.mockResolvedValue({ ...job, status: 'active', duty_type: 'day_duty', area: 'Koramangala' });

      await service.updateJob('admin-1', 'job-1', dto, null);

      expect(jobsRepo.update).toHaveBeenCalledWith(
        'job-1',
        expect.objectContaining({ status: 'active', frequency_of_care: 'daily', salary_amount: '35000' }),
        expect.anything(),
      );
      expect(fcmService.sendToAllCaregivers).toHaveBeenCalledWith(
        'New Job: Day Duty in Bangalore',
        'Koramangala, Bangalore | IMMEDIATELY APPLY',
        { preferredGender: 'female' },
      );
      // ...and the patient who posted it is told it is live.
      expect(notificationsService.requirementApproved).toHaveBeenCalledWith(job.posted_by, expect.any(String));
    });

    it('tells applicants when an edit changes something they care about (salary here)', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'active', salary_amount: '30000' });
      jobsRepo.update.mockResolvedValue({ ...job, status: 'active', duty_type: 'day_duty', salary_amount: '35000' });
      await service.updateJob('admin-1', 'job-1', dto, null);
      expect(notificationsService.jobUpdated).toHaveBeenCalledWith('job-1', expect.any(String));
    });

    it('stays quiet when only things applicants do not care about change (description)', async () => {
      const same = { ...job, status: 'active', duty_type: 'day_duty', city: 'bangalore', area: 'Koramangala', start_date: '2026-09-01', salary_amount: '35000', frequency_of_care: 'daily', care_duration: 'few_weeks', description: 'old' };
      jobsRepo.findById.mockResolvedValue(same);
      jobsRepo.update.mockResolvedValue({ ...same, description: 'Updated description' });
      await service.updateJob('admin-1', 'job-1', dto, null);
      expect(notificationsService.jobUpdated).not.toHaveBeenCalled();
    });

    it('does not tell applicants about a pending_review job being approved by edit — there are none', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'pending_review', salary_amount: null, frequency_of_care: null });
      jobsRepo.update.mockResolvedValue({ ...job, status: 'active', duty_type: 'day_duty' });
      await service.updateJob('admin-1', 'job-1', dto, null);
      expect(notificationsService.jobUpdated).not.toHaveBeenCalled();
    });

    it('does not tell the poster anything when an already-active (or closed) job is merely edited', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'closed' });
      jobsRepo.update.mockResolvedValue({ ...job, status: 'active', duty_type: 'day_duty', area: 'Koramangala' });

      await service.updateJob('admin-1', 'job-1', dto, null);

      expect(notificationsService.requirementApproved).not.toHaveBeenCalled();
    });
  });

  describe('moveToPendingReview', () => {
    it('throws GEN_002 when the job does not exist', async () => {
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.moveToPendingReview('admin-1', 'missing', null)).rejects.toMatchObject({
        code: 'GEN_002',
      });
    });

    it('throws JOB_021 when it is already pending_review', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'pending_review' });
      await expect(service.moveToPendingReview('admin-1', 'job-1', null)).rejects.toMatchObject({
        code: 'JOB_021',
      });
    });

    it.each(['active', 'closed'])('moves a %s job back to pending_review and audit-logs it', async (status) => {
      jobsRepo.findById.mockResolvedValue({ ...job, status });

      const result = await service.moveToPendingReview('admin-1', 'job-1', null);

      expect(jobsRepo.moveToPendingReview).toHaveBeenCalledWith('job-1');
      expect(result).toEqual({ message: 'Moved to pending review', status: 'pending_review' });
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          userId: 'admin-1',
          entityId: 'job-1',
          beforeValue: { status },
          afterValue: { status: 'pending_review' },
        }),
      );
    });
  });

  describe('approveJob', () => {
    it('throws GEN_002 when the job does not exist', async () => {
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.approveJob('admin-1', 'missing', null)).rejects.toMatchObject({
        code: 'GEN_002',
      });
    });

    it('throws JOB_019 when the job is not pending_review', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'active' });
      await expect(service.approveJob('admin-1', 'job-1', null)).rejects.toMatchObject({
        code: 'JOB_019',
      });
    });

    it('activates the job, broadcasts a New Job push, and audit-logs the transition', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'pending_review' });
      jobsRepo.activate.mockResolvedValue({ ...job, status: 'active' });

      const result = await service.approveJob('admin-1', 'job-1', '127.0.0.1');

      expect(jobsRepo.activate).toHaveBeenCalledWith('job-1');
      expect(fcmService.sendToAllCaregivers).toHaveBeenCalledWith(
        expect.stringContaining('New Job'),
        expect.any(String),
        { preferredGender: 'female' },
      );
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          userId: 'admin-1',
          action: 'job_updated',
          entityId: 'job-1',
          beforeValue: { status: 'pending_review' },
          afterValue: { status: 'active' },
        }),
      );
      expect(result).toEqual({ message: 'Requirement approved', status: 'active' });
    });
  });

  describe('rejectJob', () => {
    it('throws GEN_002 when the job does not exist', async () => {
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.rejectJob('admin-1', 'missing', 'not needed', null)).rejects.toMatchObject({
        code: 'GEN_002',
      });
    });

    it('throws JOB_011 when the job is not pending_review', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'active' });
      await expect(service.rejectJob('admin-1', 'job-1', 'not needed', null)).rejects.toMatchObject({
        code: 'JOB_011',
      });
    });

    it('closes the job with a rejection_reason and audit-logs it', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'pending_review' });
      const result = await service.rejectJob('admin-1', 'job-1', 'Salary expectations too high', '127.0.0.1');
      expect(jobsRepo.reject).toHaveBeenCalledWith('job-1', 'Salary expectations too high');
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          userId: 'admin-1',
          entityId: 'job-1',
          afterValue: expect.objectContaining({ status: 'closed', rejection_reason: 'Salary expectations too high' }),
        }),
      );
      expect(result).toEqual({ message: 'Requirement rejected', status: 'closed' });
    });
  });

  describe('listJobsForAdmin', () => {
    it('passes exclude_closed through to the repository', async () => {
      jobsRepo.listForAdmin.mockResolvedValue({ items: [], total: 0 });
      await service.listJobsForAdmin({ page: 1, limit: 20, exclude_closed: true } as any);
      expect(jobsRepo.listForAdmin).toHaveBeenCalledWith(
        expect.objectContaining({ exclude_closed: true }),
        expect.anything(),
      );
    });

    it('paginates and shapes meta correctly', async () => {
      jobsRepo.listForAdmin.mockResolvedValue({ items: [job], total: 25 });
      const result = await service.listJobsForAdmin({ page: 2, limit: 10 } as any);
      expect(result.data).toEqual([job]);
      expect(result.meta).toEqual({ page: 2, limit: 10, total: 25, totalPages: 3 });
    });

    it('passes posted_by/gender/duty_type/language/search/posted_more_than_days_ago filters through to the '
      + 'repository, alongside status/city', async () => {
      jobsRepo.listForAdmin.mockResolvedValue({ items: [], total: 0 });
      await service.listJobsForAdmin({
        page: 1,
        limit: 20,
        status: 'active',
        city: 'bangalore',
        posted_by: 'admin-1',
        gender: 'female',
        duty_type: 'live_in',
        language: 'hindi',
        posted_by_role: 'individual',
        search: 'PAT-501',
        posted_more_than_days_ago: 3,
      } as any);
      expect(jobsRepo.listForAdmin).toHaveBeenCalledWith(
        {
          status: 'active',
          city: 'bangalore',
          posted_by: 'admin-1',
          gender: 'female',
          duty_type: 'live_in',
          language: 'hindi',
          posted_by_role: 'individual',
          search: 'PAT-501',
          posted_more_than_days_ago: 3,
        },
        { page: 1, limit: 20 },
      );
    });
  });

  describe('listJobPosters', () => {
    it('returns whatever the repository resolves', async () => {
      const posters = [{ id: 'admin-1', full_name: 'Admin One', phone: '+919876500000' }];
      jobsRepo.listPosters.mockResolvedValue(posters);
      const result = await service.listJobPosters();
      expect(result).toEqual(posters);
    });
  });

  describe('getJobDetailForAdmin', () => {
    it('throws GEN_002 when the job does not exist', async () => {
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.getJobDetailForAdmin('missing')).rejects.toMatchObject({ code: 'GEN_002' });
    });

    it('returns the job with its care receiver, applications, poster info, and notes', async () => {
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.findByJobId.mockResolvedValue([{ id: 'app-1', status: 'applied' }]);
      usersRepo.findById.mockResolvedValue({ role: 'admin', full_name: 'Admin One', phone: '+919876543210' });
      jobAdminNotesRepo.findByJobId.mockResolvedValue({ notes: 'Checked in with family' });
      const result = await service.getJobDetailForAdmin('job-1');
      expect(result).toEqual({
        ...job,
        care_receiver: careReceiver,
        applications: [{ id: 'app-1', status: 'applied' }],
        posted_by_role: 'admin',
        posted_by_name: 'Admin One',
        posted_by_phone: '+919876543210',
        notes: 'Checked in with family',
      });
    });

    it("shows the patient's own note on a patient's job, ahead of any older per-job note", async () => {
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.findByJobId.mockResolvedValue([]);
      usersRepo.findById.mockResolvedValue({ role: 'individual', full_name: 'Asha', phone: '+919876543210' });
      jobAdminNotesRepo.findByJobId.mockResolvedValue({ notes: 'old per-job note' });
      individualAdminNotesRepo.findByUserId.mockResolvedValue({ notes: 'patient note' });
      const result = await service.getJobDetailForAdmin('job-1');
      expect(result.notes).toBe('patient note');
    });

    it('falls back to an older per-job note until the patient has a note of their own', async () => {
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.findByJobId.mockResolvedValue([]);
      usersRepo.findById.mockResolvedValue({ role: 'individual', full_name: 'Asha', phone: '+919876543210' });
      jobAdminNotesRepo.findByJobId.mockResolvedValue({ notes: 'old per-job note' });
      individualAdminNotesRepo.findByUserId.mockResolvedValue(null);
      const result = await service.getJobDetailForAdmin('job-1');
      expect(result.notes).toBe('old per-job note');
    });

    it('defaults notes to null when none have been saved', async () => {
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.findByJobId.mockResolvedValue([]);
      usersRepo.findById.mockResolvedValue({ role: 'admin', full_name: 'Admin One', phone: '+919876543210' });
      jobAdminNotesRepo.findByJobId.mockResolvedValue(null);
      const result = await service.getJobDetailForAdmin('job-1');
      expect(result.notes).toBeNull();
    });
  });

  describe('upsertNotes', () => {
    it('throws GEN_002 when the job does not exist', async () => {
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.upsertNotes('missing', 'admin-1', 'note', null)).rejects.toMatchObject({
        code: 'GEN_002',
      });
    });

    it('saves the note and audit-logs it against the job', async () => {
      jobsRepo.findById.mockResolvedValue(job);
      jobAdminNotesRepo.findByJobId.mockResolvedValue({ notes: 'old note' });
      const result = await service.upsertNotes('job-1', 'admin-1', 'new note', null);
      expect(jobAdminNotesRepo.upsert).toHaveBeenCalledWith('job-1', 'admin-1', 'new note');
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          userId: 'admin-1',
          action: 'admin_note_added',
          entityType: 'job_admin_notes',
          entityId: 'job-1',
          beforeValue: { notes: 'old note' },
          afterValue: { notes: 'new note' },
        }),
      );
      expect(result).toEqual({ message: 'Notes saved' });
    });

    it("saves a patient job's note on the patient and audit-logs it against them", async () => {
      jobsRepo.findById.mockResolvedValue(job);
      usersRepo.findById.mockResolvedValue({ role: 'individual' });
      individualAdminNotesRepo.findByUserId.mockResolvedValue({ notes: 'old' });
      await service.upsertNotes('job-1', 'admin-1', 'new', null);
      expect(individualAdminNotesRepo.upsert).toHaveBeenCalledWith(job.posted_by, 'admin-1', 'new');
      expect(jobAdminNotesRepo.upsert).not.toHaveBeenCalled();
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          targetUserId: job.posted_by,
          entityType: 'individual_admin_notes',
          beforeValue: { notes: 'old' },
          afterValue: { notes: 'new' },
        }),
      );
    });
  });

  describe('closeJob', () => {
    it('throws GEN_002 when the job does not exist', async () => {
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.closeJob('admin-1', 'missing', null)).rejects.toMatchObject({ code: 'GEN_002' });
    });

    it('tells caregivers still waiting on an answer that the job is no longer open', async () => {
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.listApplicantUsers.mockResolvedValue([{ user_id: 'c1', status: 'applied' }]);
      await service.closeJob('admin-1', 'job-1', null);
      expect(jobApplicationsRepo.listApplicantUsers).toHaveBeenCalledWith('job-1', ['applied']);
      expect(notificationsService.jobNoLongerOpen).toHaveBeenCalledWith([{ user_id: 'c1', status: 'applied' }], expect.any(String));
    });

    it('closes the job and audit-logs it', async () => {
      jobsRepo.findById.mockResolvedValue(job);
      const result = await service.closeJob('admin-1', 'job-1', null);
      expect(jobsRepo.close).toHaveBeenCalledWith('job-1');
      expect(result).toEqual({ message: 'Job closed', status: 'closed' });
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ action: 'job_closed', entityId: 'job-1' }),
      );
    });
  });

  describe('reopenJob', () => {
    it('throws GEN_002 when the job does not exist', async () => {
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.reopenJob('admin-1', 'missing', null)).rejects.toMatchObject({ code: 'GEN_002' });
    });

    it('refuses a job that is not closed (JOB_037)', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'active', rejection_reason: null });
      await expect(service.reopenJob('admin-1', 'job-1', null)).rejects.toMatchObject({ code: 'JOB_037' });
      expect(jobsRepo.activate).not.toHaveBeenCalled();
    });

    it('refuses a job admin rejected (JOB_036) — that goes through Edit', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'closed', rejection_reason: 'Not suitable' });
      await expect(service.reopenJob('admin-1', 'job-1', null)).rejects.toMatchObject({ code: 'JOB_036' });
      expect(jobsRepo.activate).not.toHaveBeenCalled();
    });

    it('reopens a closed job: activates it, announces it to caregivers and audit-logs it', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'closed', rejection_reason: null, cancelled_at: new Date() });
      jobsRepo.activate.mockResolvedValue({ ...job, status: 'active' });
      const result = await service.reopenJob('admin-1', 'job-1', '1.2.3.4');
      expect(jobsRepo.activate).toHaveBeenCalledWith('job-1');
      expect(fcmService.sendToAllCaregivers).toHaveBeenCalled();
      expect(result).toEqual({ message: 'Job reopened', status: 'active' });
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ entityId: 'job-1', afterValue: { status: 'active', hidden: false } }),
      );
    });
  });

  describe('sendReminder', () => {
    it('throws GEN_002 when the job does not exist', async () => {
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.sendReminder('admin-1', 'missing', null)).rejects.toMatchObject({
        code: 'GEN_002',
      });
    });

    it('throws JOB_005 when the job is closed', async () => {
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'closed' });
      await expect(service.sendReminder('admin-1', 'job-1', null)).rejects.toMatchObject({
        code: 'JOB_005',
      });
      expect(fcmService.sendToAllCaregivers).not.toHaveBeenCalled();
    });

    it('broadcasts a reminder push and audit-logs it', async () => {
      jobsRepo.findById.mockResolvedValue(job);
      const result = await service.sendReminder('admin-1', 'job-1', '127.0.0.1');
      expect(fcmService.sendToAllCaregivers).toHaveBeenCalledWith(
        'Reminder: Live-In Care in Bangalore',
        "Indiranagar, Bangalore | APPLY NOW BEFORE IT'S FILLED",
        { preferredGender: 'female' },
      );
      expect(result).toEqual({ message: 'Reminder sent' });
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          userId: 'admin-1',
          action: 'job_reminder_sent',
          entityId: 'job-1',
          ipAddress: '127.0.0.1',
        }),
      );
    });
  });

  describe('listActiveJobsForCaregiver', () => {
    it('throws PROFILE_019 when no profile exists', async () => {
      profilesRepo.findByUserId.mockResolvedValue(null);
      await expect(
        service.listActiveJobsForCaregiver('user-1', { page: 1, limit: 20 } as any),
      ).rejects.toMatchObject({ code: 'PROFILE_019' });
    });

    it('returns active jobs with pagination meta', async () => {
      profilesRepo.findByUserId.mockResolvedValue({
        id: 'profile-1',
        gender: 'female',
      });
      jobsRepo.listActiveForCaregiver.mockResolvedValue({
        items: [{ ...job, my_application: null }],
        total: 1,
      });
      const result = await service.listActiveJobsForCaregiver('user-1', { page: 1, limit: 20 } as any);
      expect(result.data).toEqual([{ ...job, my_application: null }]);
      expect(result.meta).toEqual({ page: 1, limit: 20, total: 1, totalPages: 1 });
    });

    it("passes the caregiver's own profile id and gender through to the repository, so filtering happens in one place", async () => {
      profilesRepo.findByUserId.mockResolvedValue({
        id: 'profile-1',
        gender: 'male',
      });
      jobsRepo.listActiveForCaregiver.mockResolvedValue({ items: [], total: 0 });
      await service.listActiveJobsForCaregiver('user-1', { page: 1, limit: 20 } as any);
      expect(jobsRepo.listActiveForCaregiver).toHaveBeenCalledWith('profile-1', 'male', {
        page: 1,
        limit: 20,
      });
    });
  });

  describe('listMyAssignedJobs', () => {
    it('throws PROFILE_019 when no profile exists', async () => {
      profilesRepo.findByUserId.mockResolvedValue(null);
      await expect(service.listMyAssignedJobs('user-1')).rejects.toMatchObject({ code: 'PROFILE_019' });
    });

    it('returns an empty array when the caregiver has never been accepted onto a job', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobsRepo.listAssignedForCaregiver.mockResolvedValue([]);
      const result = await service.listMyAssignedJobs('user-1');
      expect(result).toEqual([]);
    });

    it('returns every job the caregiver is accepted onto or has completed — not just one', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      const jobA = { ...job, id: 'job-1', my_application: { status: 'accepted' } };
      const jobB = { ...job, id: 'job-2', my_application: { status: 'completed' } };
      jobsRepo.listAssignedForCaregiver.mockResolvedValue([jobA, jobB]);

      const result = await service.listMyAssignedJobs('user-1');
      expect(jobsRepo.listAssignedForCaregiver).toHaveBeenCalledWith('profile-1');
      expect(result).toEqual([jobA, jobB]);
    });
  });

  describe('applyToJob', () => {
    const dto = { status: 'applied' as any };

    it('throws PROFILE_019 when no profile exists', async () => {
      profilesRepo.findByUserId.mockResolvedValue(null);
      await expect(service.applyToJob('user-1', 'job-1', dto, null)).rejects.toMatchObject({
        code: 'PROFILE_019',
      });
    });

    it.each([
      VerificationStatus.PENDING_CALL,
      VerificationStatus.UNAVAILABLE,
      VerificationStatus.REJECTED,
    ])('throws JOB_001 when caregiver status is %s', async (status) => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1', verification_status: status });
      await expect(service.applyToJob('user-1', 'job-1', dto, null)).rejects.toMatchObject({
        code: 'JOB_001',
      });
    });

    it('throws JOB_032 when the caregiver is already accepted on this job (it can be live again with accepted caregivers)', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1', verification_status: VerificationStatus.ASSIGNED });
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      await expect(service.applyToJob('user-1', 'job-1', dto, null)).rejects.toMatchObject({ code: 'JOB_032' });
      expect(jobApplicationsRepo.upsert).not.toHaveBeenCalled();
    });

    it('also stops an accepted caregiver from "declining" the job through the apply endpoint', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1', verification_status: VerificationStatus.ASSIGNED });
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      await expect(service.applyToJob('user-1', 'job-1', { status: 'rejected' as any }, null)).rejects.toMatchObject({
        code: 'JOB_032',
      });
    });

    it.each([VerificationStatus.AVAILABLE, VerificationStatus.ASSIGNED])(
      'allows applying when caregiver status is %s',
      async (status) => {
        profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1', verification_status: status });
        jobsRepo.findById.mockResolvedValue(job);
        jobApplicationsRepo.upsert.mockResolvedValue({ id: 'app-1', status: 'applied' });
        const result = await service.applyToJob('user-1', 'job-1', dto, null);
        expect(result).toEqual({ message: 'Application recorded', status: 'applied' });
      },
    );

    it('throws GEN_002 when the job does not exist', async () => {
      profilesRepo.findByUserId.mockResolvedValue({
        id: 'profile-1',
        verification_status: VerificationStatus.AVAILABLE,
      });
      jobsRepo.findById.mockResolvedValue(null);
      await expect(service.applyToJob('user-1', 'missing', dto, null)).rejects.toMatchObject({
        code: 'GEN_002',
      });
    });

    it('throws JOB_002 when the job is closed', async () => {
      profilesRepo.findByUserId.mockResolvedValue({
        id: 'profile-1',
        verification_status: VerificationStatus.AVAILABLE,
      });
      jobsRepo.findById.mockResolvedValue({ ...job, status: 'closed' });
      await expect(service.applyToJob('user-1', 'job-1', dto, null)).rejects.toMatchObject({
        code: 'JOB_002',
      });
    });

    it('upserts rejected status too (caregiver declining)', async () => {
      profilesRepo.findByUserId.mockResolvedValue({
        id: 'profile-1',
        verification_status: VerificationStatus.AVAILABLE,
      });
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.upsert.mockResolvedValue({ id: 'app-1', status: 'rejected' });
      const result = await service.applyToJob('user-1', 'job-1', { status: 'rejected' as any }, null);
      expect(jobApplicationsRepo.upsert).toHaveBeenCalledWith('job-1', 'profile-1', 'rejected');
      expect(result).toEqual({ message: 'Application recorded', status: 'rejected' });
    });

    it('audit-logs the application', async () => {
      profilesRepo.findByUserId.mockResolvedValue({
        id: 'profile-1',
        verification_status: VerificationStatus.AVAILABLE,
      });
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.upsert.mockResolvedValue({ id: 'app-1', status: 'applied' });
      await service.applyToJob('user-1', 'job-1', dto, '127.0.0.1');
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          userId: 'user-1',
          action: 'job_response',
          entityType: 'job_applications',
          entityId: 'app-1',
          ipAddress: '127.0.0.1',
        }),
      );
    });

    it.each(['rejected', 'completed'])(
      'audit-logs a fresh apply on top of a %s application as job_reapplied, not job_response',
      async (priorStatus) => {
        profilesRepo.findByUserId.mockResolvedValue({
          id: 'profile-1',
          verification_status: VerificationStatus.AVAILABLE,
        });
        jobsRepo.findById.mockResolvedValue(job);
        jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: priorStatus });
        jobApplicationsRepo.upsert.mockResolvedValue({ id: 'app-1', status: 'applied' });
        await service.applyToJob('user-1', 'job-1', dto, '127.0.0.1');
        expect(auditService.log).toHaveBeenCalledWith(
          expect.objectContaining({
            action: 'job_reapplied',
            beforeValue: { status: priorStatus },
            afterValue: { job_id: 'job-1', status: 'applied' },
          }),
        );
      },
    );

    it('does not log job_reapplied for a plain first-time decline (no prior application)', async () => {
      profilesRepo.findByUserId.mockResolvedValue({
        id: 'profile-1',
        verification_status: VerificationStatus.AVAILABLE,
      });
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue(null);
      jobApplicationsRepo.upsert.mockResolvedValue({ id: 'app-1', status: 'rejected' });
      await service.applyToJob('user-1', 'job-1', { status: 'rejected' as any }, null);
      expect(auditService.log).toHaveBeenCalledWith(expect.objectContaining({ action: 'job_response' }));
    });

    it('does not log job_reapplied when withdrawing an already-applied (not rejected/completed) application', async () => {
      profilesRepo.findByUserId.mockResolvedValue({
        id: 'profile-1',
        verification_status: VerificationStatus.AVAILABLE,
      });
      jobsRepo.findById.mockResolvedValue(job);
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'applied' });
      jobApplicationsRepo.upsert.mockResolvedValue({ id: 'app-1', status: 'rejected' });
      await service.applyToJob('user-1', 'job-1', { status: 'rejected' as any }, null);
      expect(auditService.log).toHaveBeenCalledWith(expect.objectContaining({ action: 'job_response' }));
    });
  });

  describe('completeJob', () => {
    it('throws PROFILE_019 when no profile exists', async () => {
      profilesRepo.findByUserId.mockResolvedValue(null);
      await expect(service.completeJob('user-1', 'job-1', {}, null)).rejects.toMatchObject({
        code: 'PROFILE_019',
      });
    });

    it.each([null, { status: 'applied' }, { status: 'rejected' }, { status: 'completed' }])(
      'throws JOB_008 when there is no active accepted application for this job (%s)',
      async (application) => {
        profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
        jobApplicationsRepo.findByJobAndProfile.mockResolvedValue(application);
        await expect(service.completeJob('user-1', 'job-1', {}, null)).rejects.toMatchObject({
          code: 'JOB_008',
        });
        expect(jobApplicationsRepo.markCompleted).not.toHaveBeenCalled();
      },
    );

    it('marks the application completed and drops the caregiver back to available when no other accepted jobs remain', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(0);

      const result = await service.completeJob('user-1', 'job-1', {}, null);

      expect(jobApplicationsRepo.markCompleted).toHaveBeenCalledWith('app-1', 'no_reason', expect.anything());
      expect(profilesRepo.markAvailable).toHaveBeenCalledWith('profile-1', expect.anything());
      expect(result).toEqual({ message: 'Job marked complete', still_assigned: false });
    });

    it('always reopens the job to active — a caregiver-initiated close is a self-rejection, not a statement the need is over', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(0);

      await service.completeJob('user-1', 'job-1', {}, null);

      expect(jobsRepo.reopen).toHaveBeenCalledWith('job-1', expect.anything());
    });

    it('leaves the caregiver assigned when another accepted job remains', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(1);

      const result = await service.completeJob('user-1', 'job-1', {}, null);

      expect(profilesRepo.markAvailable).not.toHaveBeenCalled();
      expect(result).toEqual({ message: 'Job marked complete', still_assigned: true });
    });

    it('defaults close_reason to no_reason when omitted, and persists a specific one when provided', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(0);

      await service.completeJob('user-1', 'job-1', { close_reason: 'duty_complete' }, null);

      expect(jobApplicationsRepo.markCompleted).toHaveBeenCalledWith('app-1', 'duty_complete', expect.anything());
    });

    it('treats a blank/whitespace-only close_reason the same as omitted — defaults to no_reason', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(0);

      await service.completeJob('user-1', 'job-1', { close_reason: '   ' }, null);

      expect(jobApplicationsRepo.markCompleted).toHaveBeenCalledWith('app-1', 'no_reason', expect.anything());
    });

    it('audit-logs the completion with the resulting verification_status', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(1);

      await service.completeJob('user-1', 'job-1', {}, '127.0.0.1');

      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          userId: 'user-1',
          action: 'job_completed',
          entityType: 'job_applications',
          entityId: 'app-1',
          beforeValue: { status: 'accepted' },
          afterValue: {
            status: 'completed',
            job_status: 'active',
            verification_status: 'assigned',
            close_reason: 'no_reason',
          },
          ipAddress: '127.0.0.1',
        }),
      );
    });

    it('targets the posting patient in the audit log when the job was posted by a NurseNow individual', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(0);
      jobsRepo.findById.mockResolvedValue({ id: 'job-1', posted_by: 'individual-user-1' });
      usersRepo.findById.mockResolvedValue({ id: 'individual-user-1', role: 'individual' });

      await service.completeJob('user-1', 'job-1', {}, null);

      expect(usersRepo.findById).toHaveBeenCalledWith('individual-user-1');
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ targetUserId: 'individual-user-1' }),
      );
    });

    it('tells the posting patient that the caregiver closed out and the job is open again', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(0);
      jobsRepo.findById.mockResolvedValue({ id: 'job-1', posted_by: 'individual-user-1', patient_job_number: 512 });
      usersRepo.findById.mockResolvedValue({ id: 'individual-user-1', role: 'individual' });

      await service.completeJob('user-1', 'job-1', {}, null);

      expect(notificationsService.caregiverClosedEngagement).toHaveBeenCalledWith('individual-user-1', 'PAT-JOB-512', true);
    });

    it('does not tell the patient the job is open again, and leaves it closed, when it was permanently cancelled', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(0);
      jobsRepo.findById.mockResolvedValue({ id: 'job-1', posted_by: 'individual-user-1', patient_job_number: 512 });
      usersRepo.findById.mockResolvedValue({ id: 'individual-user-1', role: 'individual' });
      jobsRepo.reopen.mockResolvedValue(false);

      await service.completeJob('user-1', 'job-1', {}, null);

      expect(notificationsService.caregiverClosedEngagement).toHaveBeenCalledWith('individual-user-1', 'PAT-JOB-512', false);
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ afterValue: expect.objectContaining({ job_status: 'closed' }) }),
      );
    });

    it('does not target anyone in the audit log for an admin-posted job', async () => {
      profilesRepo.findByUserId.mockResolvedValue({ id: 'profile-1' });
      jobApplicationsRepo.findByJobAndProfile.mockResolvedValue({ id: 'app-1', status: 'accepted' });
      profilesRepo.countAcceptedWork.mockResolvedValue(0);
      jobsRepo.findById.mockResolvedValue({ id: 'job-1', posted_by: 'admin-user-1' });
      usersRepo.findById.mockResolvedValue({ id: 'admin-user-1', role: 'admin' });

      await service.completeJob('user-1', 'job-1', {}, null);

      expect(auditService.log).toHaveBeenCalledWith(expect.objectContaining({ targetUserId: undefined }));
    });
  });

  describe('decideApplication', () => {
    const application = {
      id: 'app-1',
      job_id: 'job-1',
      profile_id: 'profile-1',
      status: 'applied',
      decided_by: null,
    };
    const caregiverDetail = { user_id: 'user-1' };

    it('throws JOB_006 when the application does not exist', async () => {
      jobApplicationsRepo.findById.mockResolvedValue(null);
      await expect(
        service.decideApplication('admin-1', 'job-1', 'missing', { status: 'accepted' as any }, null),
      ).rejects.toMatchObject({ code: 'JOB_006' });
    });

    it('throws JOB_006 when the application belongs to a different job', async () => {
      jobApplicationsRepo.findById.mockResolvedValue({ ...application, job_id: 'other-job' });
      await expect(
        service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'accepted' as any }, null),
      ).rejects.toMatchObject({ code: 'JOB_006' });
    });

    it('accepts an applied application: closes the job and assigns the caregiver', async () => {
      jobApplicationsRepo.findById.mockResolvedValue(application);
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);

      const result = await service.decideApplication(
        'admin-1',
        'job-1',
        'app-1',
        { status: 'accepted' as any },
        null,
      );

      expect(jobApplicationsRepo.decide).toHaveBeenCalledWith(
        'app-1',
        'accepted',
        'admin-1',
        expect.anything(),
        undefined,
      );
      expect(jobsRepo.close).toHaveBeenCalledWith('job-1', expect.anything());
      expect(profilesRepo.markAssignedUnlessPendingCall).toHaveBeenCalledWith('profile-1', expect.anything());
      expect(result).toEqual({ message: 'Application updated', status: 'accepted' });
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          action: 'job_application_decided',
          targetUserId: 'user-1',
          afterValue: expect.objectContaining({ status: 'accepted', job_status: 'closed', caregiver_status: 'assigned' }),
        }),
      );
    });

    it('rejects a still-applied application with no job/caregiver side effects', async () => {
      jobApplicationsRepo.findById.mockResolvedValue(application);
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);

      await service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'rejected' as any }, null);

      expect(jobApplicationsRepo.decide).toHaveBeenCalledWith(
        'app-1',
        'rejected',
        'admin-1',
        expect.anything(),
        undefined,
      );
      expect(jobsRepo.close).not.toHaveBeenCalled();
      expect(jobsRepo.reopen).not.toHaveBeenCalled();
      expect(adminCaregiversRepo.updateStatus).not.toHaveBeenCalled();
    });

    it('passes a supplied reason through to the repository (e.g. a NurseNow individual decline)', async () => {
      jobApplicationsRepo.findById.mockResolvedValue(application);
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);

      await service.decideApplication(
        'admin-1',
        'job-1',
        'app-1',
        { status: 'rejected' as any, reason: 'Not a good fit for the schedule' },
        null,
      );

      expect(jobApplicationsRepo.decide).toHaveBeenCalledWith(
        'app-1',
        'rejected',
        'admin-1',
        expect.anything(),
        'Not a good fit for the schedule',
      );
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({
          afterValue: expect.objectContaining({ reason: 'Not a good fit for the schedule' }),
        }),
      );
    });

    it('omits reason from the audit log entirely when none was supplied (e.g. admin\'s own reason-optional reject)', async () => {
      jobApplicationsRepo.findById.mockResolvedValue(application);
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);

      await service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'rejected' as any }, null);

      const call = auditService.log.mock.calls[0][0];
      expect(call.afterValue).not.toHaveProperty('reason');
    });

    it('rejecting a previously-accepted application reopens the job and un-assigns the caregiver', async () => {
      jobApplicationsRepo.findById.mockResolvedValue({ ...application, status: 'accepted' });
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);
      profilesRepo.countAcceptedWork.mockResolvedValue(0);

      await service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'rejected' as any }, null);

      expect(jobApplicationsRepo.decide).toHaveBeenCalledWith(
        'app-1',
        'rejected',
        'admin-1',
        expect.anything(),
        undefined,
      );
      expect(jobsRepo.reopen).toHaveBeenCalledWith('job-1', expect.anything());
      expect(profilesRepo.markAvailable).toHaveBeenCalledWith('profile-1', expect.anything());
    });

    it('rejecting one accepted application keeps the caregiver assigned while they still hold other accepted work', async () => {
      jobApplicationsRepo.findById.mockResolvedValue({ ...application, status: 'accepted' });
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);
      profilesRepo.countAcceptedWork.mockResolvedValue(1);

      await service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'rejected' as any }, null);

      expect(jobsRepo.reopen).toHaveBeenCalledWith('job-1', expect.anything());
      expect(adminCaregiversRepo.updateStatus).not.toHaveBeenCalled();
    });

    it('throws JOB_007 when accepting an already-accepted application', async () => {
      jobApplicationsRepo.findById.mockResolvedValue({ ...application, status: 'accepted' });
      await expect(
        service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'accepted' as any }, null),
      ).rejects.toMatchObject({ code: 'JOB_007' });
    });

    it('throws JOB_007 when re-rejecting an already-rejected application', async () => {
      jobApplicationsRepo.findById.mockResolvedValue({ ...application, status: 'rejected' });
      await expect(
        service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'rejected' as any }, null),
      ).rejects.toMatchObject({ code: 'JOB_007' });
    });

    it('accepts a previously-rejected application (either side can reconsider), closing the job and '
      + 'assigning the caregiver same as a fresh accept', async () => {
      jobApplicationsRepo.findById.mockResolvedValue({ ...application, status: 'rejected' });
      jobApplicationsRepo.findAcceptedForJob.mockResolvedValue(null);
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);

      const result = await service.decideApplication(
        'admin-1',
        'job-1',
        'app-1',
        { status: 'accepted' as any },
        null,
      );

      expect(jobApplicationsRepo.decide).toHaveBeenCalledWith(
        'app-1',
        'accepted',
        'admin-1',
        expect.anything(),
        undefined,
      );
      expect(jobsRepo.close).toHaveBeenCalledWith('job-1', expect.anything());
      expect(profilesRepo.markAssignedUnlessPendingCall).toHaveBeenCalledWith('profile-1', expect.anything());
      expect(result).toEqual({ message: 'Application updated', status: 'accepted' });
    });

    it('accepts a previously-completed application ("Accept Anyway" after the caregiver closed the job '
      + 'themselves), closing the job and assigning the caregiver same as a fresh accept', async () => {
      jobApplicationsRepo.findById.mockResolvedValue({ ...application, status: 'completed' });
      jobApplicationsRepo.findAcceptedForJob.mockResolvedValue(null);
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);

      const result = await service.decideApplication(
        'admin-1',
        'job-1',
        'app-1',
        { status: 'accepted' as any },
        null,
      );

      expect(jobApplicationsRepo.decide).toHaveBeenCalledWith(
        'app-1',
        'accepted',
        'admin-1',
        expect.anything(),
        undefined,
      );
      expect(jobsRepo.close).toHaveBeenCalledWith('job-1', expect.anything());
      expect(profilesRepo.markAssignedUnlessPendingCall).toHaveBeenCalledWith('profile-1', expect.anything());
      expect(result).toEqual({ message: 'Application updated', status: 'accepted' });
    });

    it.each(['applied', 'rejected', 'completed'])(
      'accepts a %s application even while a different caregiver is already accepted on the same job',
      async (status) => {
        jobApplicationsRepo.findById.mockResolvedValue({ ...application, status });
        jobApplicationsRepo.findAcceptedForJob.mockResolvedValue({ ...application, id: 'app-2', status: 'accepted' });
        adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);

        const result = await service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'accepted' as any }, null);

        expect(jobApplicationsRepo.decide).toHaveBeenCalledWith('app-1', 'accepted', 'admin-1', expect.anything(), undefined);
        expect(jobsRepo.close).toHaveBeenCalledWith('job-1', expect.anything());
        expect(result).toEqual({ message: 'Application updated', status: 'accepted' });
      },
    );

    it('rejecting the accepted caregiver of a permanently cancelled job leaves the job closed and says so in the audit log', async () => {
      jobApplicationsRepo.findById.mockResolvedValue({ ...application, status: 'accepted' });
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);
      profilesRepo.countAcceptedWork.mockResolvedValue(0);
      jobsRepo.reopen.mockResolvedValue(false);

      await service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'rejected' as any }, null);

      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ afterValue: expect.objectContaining({ job_status: 'closed' }) }),
      );
    });

    it('does not consult findAcceptedForJob at all for a reject (only accepting checks for a conflict)', async () => {
      jobApplicationsRepo.findById.mockResolvedValue(application);
      adminCaregiversRepo.getDetailById.mockResolvedValue(caregiverDetail);

      await service.decideApplication('admin-1', 'job-1', 'app-1', { status: 'rejected' as any }, null);

      expect(jobApplicationsRepo.findAcceptedForJob).not.toHaveBeenCalled();
    });
  });
});

describe('preferredGenderFor', () => {
  const base = { age: 70, gender: 'male', weight_kg: 60 } as never;
  const withConditions = (conditions: string[], has = true) =>
    ({ ...(base as object), has_medical_condition: has, medical_conditions: conditions }) as never;

  it('forces female for Pregnancy/Japa whatever was requested', () => {
    expect(preferredGenderFor(withConditions(['pregnancy_japa']), 'male' as never)).toBe('female');
    expect(preferredGenderFor(withConditions(['pregnancy_japa']), undefined)).toBe('female');
  });

  it('leaves the requested preference alone otherwise', () => {
    expect(preferredGenderFor(withConditions(['diabetes']), 'male' as never)).toBe('male');
    expect(preferredGenderFor(withConditions(['pregnancy_japa'], false), undefined)).toBeUndefined();
  });
});
