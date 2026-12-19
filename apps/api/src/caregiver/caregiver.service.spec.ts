import * as bcrypt from 'bcrypt';
import { CaregiverService } from './caregiver.service';
import { VerificationStatus } from '@vitacare/shared-constants';

describe('CaregiverService', () => {
  let service: CaregiverService;
  let notificationsService: any;
  let feedbackRepo: any;
  let db: any;
  let usersRepo: any;
  let profilesRepo: any;
  let documentsRepo: any;
  let languagesRepo: any;
  let preferredCitiesRepo: any;
  let uploadService: any;
  let emailService: any;
  let auditService: any;

  const fullProfile = {
    id: 'profile-1',
    user_id: 'user-1',
    gender: 'female',
    age: 28,
    verification_status: VerificationStatus.PENDING_CALL,
    full_name: 'Test Caregiver',
    phone: '+919876543210',
    email: null,
    selfie_photo_url: null,
    highest_qualification: null,
    qualification_document_url: null,
    aadhaar_document_url: null,
    other_document_urls: [],
    religion: null,
    terms_accepted: true,
    rejection_message: null,
    has_pending_edits: false,
    verified_at: null,
    created_at: new Date(),
  };

  beforeEach(() => {
    db = {
      withTransaction: jest.fn((fn: any) => fn({ query: jest.fn() })),
    };
    usersRepo = {
      updateFullName: jest.fn(),
      updateCodeHash: jest.fn(),
      updateFcmToken: jest.fn(),
      removeFcmToken: jest.fn(),
      updatePhone: jest.fn(),
      findByPhoneAndRoles: jest.fn().mockResolvedValue(null),
      findById: jest.fn(),
      anonymizeAndDeactivate: jest.fn(),
    };
    profilesRepo = {
      findFullByUserId: jest.fn(),
      findFullById: jest.fn(),
      editFields: jest.fn(),
      flagPendingEdits: jest.fn(),
      markForReReview: jest.fn(),
      setSelfieUrl: jest.fn(),
      setQualificationDocumentUrl: jest.fn(),
      setAadhaarDocumentUrl: jest.fn(),
      getOtherDocumentUrls: jest.fn().mockResolvedValue([]),
      appendOtherDocumentUrl: jest.fn(),
      anonymizeDocuments: jest.fn(),
    };
    documentsRepo = { recordVersion: jest.fn(), listByProfileId: jest.fn().mockResolvedValue([]) };
    languagesRepo = { findByProfileId: jest.fn().mockResolvedValue([]), replaceForProfile: jest.fn() };
    preferredCitiesRepo = {
      findByProfileId: jest.fn().mockResolvedValue([]),
      replaceForProfile: jest.fn(),
    };
    uploadService = {
      uploadFile: jest.fn(),
      getSignedUrl: jest.fn().mockResolvedValue('https://signed/url'),
      getSignedUrlOrNull: jest.fn().mockResolvedValue(null),
      extractExtension: jest.fn().mockReturnValue('jpg'),
      deleteFile: jest.fn().mockResolvedValue(undefined),
    };
    emailService = { sendToAdmin: jest.fn(), send: jest.fn() };
    auditService = { log: jest.fn() };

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
    feedbackRepo = { averageRatingForCaregiver: jest.fn().mockResolvedValue(null) };
    service = new CaregiverService(
      db,
      usersRepo,
      profilesRepo,
      documentsRepo,
      languagesRepo,
      preferredCitiesRepo,
      uploadService,
      emailService,
      auditService,
      notificationsService,
      feedbackRepo,
    );
  });

  describe('getProfile', () => {
    it('throws PROFILE_019 when no profile exists for the user', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(null);
      await expect(service.getProfile('user-1')).rejects.toMatchObject({ code: 'PROFILE_019' });
    });

    it('returns the full profile shape with resolved signed URLs', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        selfie_photo_url: 'profile-1/selfie.jpg',
      });
      uploadService.getSignedUrlOrNull.mockResolvedValueOnce('https://signed/selfie');
      languagesRepo.findByProfileId.mockResolvedValue(['hindi', 'english']);
      preferredCitiesRepo.findByProfileId.mockResolvedValue(['bangalore', 'mumbai']);

      const result = await service.getProfile('user-1');
      expect(result.selfie_photo_url).toBe('https://signed/selfie');
      expect(result.languages).toEqual(['hindi', 'english']);
      expect(result.preferred_cities).toEqual(['bangalore', 'mumbai']);
      expect(result.verification_status).toBe('pending_call');
    });
  });

  describe('overall rating on the profile', () => {
    const arrange = () => {
      profilesRepo.findFullByUserId.mockResolvedValue({ ...fullProfile });
      profilesRepo.findFullById.mockResolvedValue({ ...fullProfile });
      languagesRepo.findByProfileId.mockResolvedValue([]);
      preferredCitiesRepo.findByProfileId.mockResolvedValue([]);
    };

    it('is null (nothing shown) for a caregiver nobody has rated', async () => {
      arrange();
      feedbackRepo.averageRatingForCaregiver.mockResolvedValue(null);
      expect((await service.getProfile('user-1')).overall_rating).toBeNull();
      expect((await service.getApplicantProfile('profile-1')).overall_rating).toBeNull();
    });

    it('is the average plus one and a half stars, on her own profile and on the one patients/organisations see', async () => {
      arrange();
      feedbackRepo.averageRatingForCaregiver.mockResolvedValue(2.5);
      expect((await service.getProfile('user-1')).overall_rating).toBe(4);
      expect((await service.getApplicantProfile('profile-1')).overall_rating).toBe(4);
      expect(feedbackRepo.averageRatingForCaregiver).toHaveBeenCalledWith(fullProfile.id);
    });

    it('is capped at 5, and an average that is already 5 stays 5', async () => {
      arrange();
      feedbackRepo.averageRatingForCaregiver.mockResolvedValue(4);
      expect((await service.getProfile('user-1')).overall_rating).toBe(5);
      feedbackRepo.averageRatingForCaregiver.mockResolvedValue(5);
      expect((await service.getProfile('user-1')).overall_rating).toBe(5);
    });
  });

  describe('getApplicantProfile', () => {
    it('throws GEN_002 when no profile exists for that id', async () => {
      profilesRepo.findFullById.mockResolvedValue(null);
      await expect(service.getApplicantProfile('profile-1')).rejects.toMatchObject({ code: 'GEN_002' });
    });

    it('returns the full profile — email, document URLs, preferred cities, and rejection_message all included', async () => {
      profilesRepo.findFullById.mockResolvedValue({
        ...fullProfile,
        email: 'nita@example.com',
        selfie_photo_url: 'profile-1/selfie.jpg',
        qualification_document_url: 'profile-1/qual.pdf',
        aadhaar_document_url: 'profile-1/aadhaar.pdf',
        other_document_urls: ['profile-1/other.pdf'],
        rejection_message: 'stale',
      });
      uploadService.getSignedUrlOrNull.mockImplementation(async (_bucket: string, path: string | null) =>
        path ? `https://signed/${path}` : null,
      );
      uploadService.getSignedUrl.mockImplementation(async (_bucket: string, path: string) => `https://signed/${path}`);
      languagesRepo.findByProfileId.mockResolvedValue(['hindi']);
      preferredCitiesRepo.findByProfileId.mockResolvedValue(['bangalore']);

      const result = await service.getApplicantProfile('profile-1');
      expect(result.selfie_photo_url).toBe('https://signed/profile-1/selfie.jpg');
      expect(result.languages).toEqual(['hindi']);
      expect(result.full_name).toBe('Test Caregiver');
      expect(result.email).toBe('nita@example.com');
      expect(result.qualification_document_url).toBe('https://signed/profile-1/qual.pdf');
      expect(result.aadhaar_document_url).toBe('https://signed/profile-1/aadhaar.pdf');
      expect(result.other_document_urls).toEqual(['https://signed/profile-1/other.pdf']);
      expect(result.rejection_message).toBe('stale');
      expect(result.preferred_cities).toEqual(['bangalore']);
    });
  });

  describe('editProfile', () => {
    it('throws PROFILE_019 when no profile exists', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(null);
      await expect(
        service.editProfile('user-1', { age: 30 }),
      ).rejects.toMatchObject({ code: 'PROFILE_019' });
    });

    it('writes age/highest_qualification via editFields and a qualification change sends an available caregiver back to pending_call', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        age: 28,
        highest_qualification: 'non_nursing',
        verification_status: VerificationStatus.AVAILABLE,
      });

      const result = await service.editProfile('user-1', {
        age: 31,
        highest_qualification: 'anm_student_backlog' as any,
      });

      expect(profilesRepo.editFields).toHaveBeenCalledWith('profile-1', {
        age: 31,
        highest_qualification: 'anm_student_backlog',
      });
      expect(profilesRepo.markForReReview).toHaveBeenCalledWith('profile-1');
      expect(result).toEqual({
        message: 'Profile updated',
        has_pending_edits: true,
        verification_status: 'pending_call',
      });
      expect(usersRepo.updateFullName).not.toHaveBeenCalled();
    });

    it('replaces languages when provided and different', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.AVAILABLE,
      });
      languagesRepo.findByProfileId.mockResolvedValue(['hindi']);

      await service.editProfile('user-1', { languages: ['hindi', 'tamil'] as any });

      expect(languagesRepo.replaceForProfile).toHaveBeenCalledWith(
        'profile-1',
        ['hindi', 'tamil'],
        expect.anything(),
      );
    });

    it('does not write or email/audit-log when nothing actually changed', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        highest_qualification: 'anm_student_backlog',
        verification_status: VerificationStatus.AVAILABLE,
      });

      await service.editProfile('user-1', { highest_qualification: 'anm_student_backlog' as any });

      expect(profilesRepo.editFields).not.toHaveBeenCalled();
      expect(emailService.sendToAdmin).not.toHaveBeenCalled();
      expect(auditService.log).not.toHaveBeenCalled();
    });

    it('auto-resubmits (sends back to pending_call) when a rejected caregiver changes anything', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        age: 28,
        verification_status: VerificationStatus.REJECTED,
      });

      const result = await service.editProfile('user-1', { age: 31 });

      expect(profilesRepo.markForReReview).toHaveBeenCalledWith('profile-1');
      expect(result.verification_status).toBe('pending_call');
    });

    it('does not auto-resubmit a rejected caregiver when nothing changed', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        age: 28,
        verification_status: VerificationStatus.REJECTED,
      });

      await service.editProfile('user-1', { age: 28 });

      expect(profilesRepo.markForReReview).not.toHaveBeenCalled();
    });

    it('an age edit does not re-review an available caregiver', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        age: 28,
        verification_status: VerificationStatus.AVAILABLE,
      });

      const result = await service.editProfile('user-1', { age: 31 });

      expect(profilesRepo.markForReReview).not.toHaveBeenCalled();
      expect(result.verification_status).toBe('available');
    });
  });

  describe('uploadSelfie', () => {
    it('throws UPLOAD_001 when no file is provided', async () => {
      await expect(service.uploadSelfie('user-1', undefined)).rejects.toMatchObject({
        code: 'UPLOAD_001',
      });
    });

    it('refuses a new selfie once approved (available, unavailable or assigned)', async () => {
      const file = { originalname: 'me.png', buffer: Buffer.from('x'), mimetype: 'image/png' } as any;
      for (const status of [VerificationStatus.AVAILABLE, VerificationStatus.UNAVAILABLE, VerificationStatus.ASSIGNED]) {
        profilesRepo.findFullByUserId.mockResolvedValue({ ...fullProfile, verification_status: status });
        await expect(service.uploadSelfie('user-1', file)).rejects.toMatchObject({ code: 'PROFILE_023' });
      }
      expect(profilesRepo.setSelfieUrl).not.toHaveBeenCalled();
    });

    it('uploads to a unique, versioned path (never the same as a previous upload) and updates the profile', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(fullProfile);
      const file = { originalname: 'me.png', buffer: Buffer.from('x'), mimetype: 'image/png' } as any;
      uploadService.extractExtension.mockReturnValue('png');

      const result = await service.uploadSelfie('user-1', file);
      const expectedPath = expect.stringMatching(/^profile-1\/selfie_\d+\.png$/);
      expect(uploadService.uploadFile).toHaveBeenCalledWith(
        'caregiver-documents',
        expectedPath,
        file.buffer,
        'image/png',
      );
      expect(profilesRepo.setSelfieUrl).toHaveBeenCalledWith('profile-1', expectedPath);
      expect(documentsRepo.recordVersion).toHaveBeenCalledWith(
        'profile-1',
        'selfie',
        expectedPath,
        'user-1',
        'caregiver',
      );
      expect(result.file_path).toMatch(/^caregiver-documents\/profile-1\/selfie_\d+\.png$/);
    });

    it('auto-resubmits a rejected caregiver', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.REJECTED,
      });
      const file = { originalname: 'me.png', buffer: Buffer.from('x'), mimetype: 'image/png' } as any;
      await service.uploadSelfie('user-1', file);
      expect(profilesRepo.markForReReview).toHaveBeenCalledWith('profile-1');
    });
  });

  describe('uploadDocument', () => {
    const file = { originalname: 'doc.pdf', buffer: Buffer.from('x'), mimetype: 'application/pdf' } as any;

    beforeEach(() => {
      profilesRepo.findFullByUserId.mockResolvedValue(fullProfile);
      uploadService.extractExtension.mockReturnValue('pdf');
    });

    it('throws UPLOAD_001 when no file is provided', async () => {
      await expect(
        service.uploadDocument('user-1', { document_type: 'qualification' as any }, undefined),
      ).rejects.toMatchObject({ code: 'UPLOAD_001' });
    });

    it('sets the qualification document URL to a unique versioned path, and records the version', async () => {
      await service.uploadDocument('user-1', { document_type: 'qualification' as any }, file);
      const expectedPath = expect.stringMatching(/^profile-1\/qualification_\d+\.pdf$/);
      expect(profilesRepo.setQualificationDocumentUrl).toHaveBeenCalledWith('profile-1', expectedPath);
      expect(documentsRepo.recordVersion).toHaveBeenCalledWith(
        'profile-1',
        'qualification',
        expectedPath,
        'user-1',
        'caregiver',
      );
    });

    it('sets the aadhaar document URL to a unique versioned path, and records the version', async () => {
      await service.uploadDocument('user-1', { document_type: 'aadhaar' as any }, file);
      const expectedPath = expect.stringMatching(/^profile-1\/aadhaar_\d+\.pdf$/);
      expect(profilesRepo.setAadhaarDocumentUrl).toHaveBeenCalledWith('profile-1', expectedPath);
      expect(documentsRepo.recordVersion).toHaveBeenCalledWith(
        'profile-1',
        'aadhaar',
        expectedPath,
        'user-1',
        'caregiver',
      );
    });

    it('appends an other document at the next index, at a unique versioned path, and records the version '
      + 'with its slot index', async () => {
      profilesRepo.getOtherDocumentUrls.mockResolvedValue(['profile-1/other_1_1000.pdf']);
      await service.uploadDocument('user-1', { document_type: 'other' as any }, file);
      const expectedPath = expect.stringMatching(/^profile-1\/other_2_\d+\.pdf$/);
      expect(profilesRepo.appendOtherDocumentUrl).toHaveBeenCalledWith('profile-1', expectedPath);
      expect(documentsRepo.recordVersion).toHaveBeenCalledWith(
        'profile-1',
        'other',
        expectedPath,
        'user-1',
        'caregiver',
        2,
      );
    });

    it('throws UPLOAD_003 when 3 other documents already exist', async () => {
      profilesRepo.getOtherDocumentUrls.mockResolvedValue([
        'profile-1/other_1.pdf',
        'profile-1/other_2.pdf',
        'profile-1/other_3.pdf',
      ]);
      await expect(
        service.uploadDocument('user-1', { document_type: 'other' as any }, file),
      ).rejects.toMatchObject({ code: 'UPLOAD_003' });
    });

    it('refuses a aadhaar re-upload once approved (available) — documents are frozen after approval', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.AVAILABLE,
      });
      await expect(
        service.uploadDocument('user-1', { document_type: 'aadhaar' as any }, file),
      ).rejects.toMatchObject({ code: 'PROFILE_023' });
      expect(uploadService.uploadFile).not.toHaveBeenCalled();
      expect(profilesRepo.markForReReview).not.toHaveBeenCalled();
    });

    it('re-uploading aadhaar on a pending_call profile keeps it pending_call', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(fullProfile); // pending_call
      await service.uploadDocument('user-1', { document_type: 'aadhaar' as any }, file);
      expect(profilesRepo.markForReReview).toHaveBeenCalledWith('profile-1');
    });

    it('refuses a qualification re-upload once approved (assigned) — documents are frozen after approval', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.ASSIGNED,
      });
      await expect(
        service.uploadDocument('user-1', { document_type: 'qualification' as any }, file),
      ).rejects.toMatchObject({ code: 'PROFILE_023' });
      expect(uploadService.uploadFile).not.toHaveBeenCalled();
      expect(profilesRepo.markForReReview).not.toHaveBeenCalled();
    });

    it('re-uploading aadhaar on a rejected profile auto-resubmits', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.REJECTED,
      });
      await service.uploadDocument('user-1', { document_type: 'aadhaar' as any }, file);
      expect(profilesRepo.markForReReview).toHaveBeenCalledWith('profile-1');
    });

    it('refuses a qualification re-upload once approved (available) — documents are frozen after approval', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.AVAILABLE,
      });
      await expect(
        service.uploadDocument('user-1', { document_type: 'qualification' as any }, file),
      ).rejects.toMatchObject({ code: 'PROFILE_023' });
      expect(uploadService.uploadFile).not.toHaveBeenCalled();
      expect(profilesRepo.markForReReview).not.toHaveBeenCalled();
    });

    it('re-uploading qualification auto-resubmits a rejected caregiver', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.REJECTED,
      });
      await service.uploadDocument('user-1', { document_type: 'qualification' as any }, file);
      expect(profilesRepo.markForReReview).toHaveBeenCalledWith('profile-1');
    });
  });

  describe('updatePhone', () => {
    it('throws AUTH_001 when the phone is already registered to someone else', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(fullProfile);
      usersRepo.findByPhoneAndRoles.mockResolvedValue({ id: 'someone-else' });
      await expect(
        service.updatePhone('user-1', { phone: '+919999999999' }),
      ).rejects.toMatchObject({ code: 'AUTH_001' });
      expect(usersRepo.updatePhone).not.toHaveBeenCalled();
    });

    it('no-ops (still succeeds) when the phone is unchanged', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(fullProfile);
      const result = await service.updatePhone('user-1', { phone: fullProfile.phone });
      expect(usersRepo.updatePhone).not.toHaveBeenCalled();
      expect(usersRepo.findByPhoneAndRoles).not.toHaveBeenCalled();
      expect(result.verification_status).toBe(fullProfile.verification_status);
    });

    it('updates the phone and sends an available caregiver back for review', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.AVAILABLE,
      });
      const result = await service.updatePhone('user-1', { phone: '+919999999999' });
      expect(usersRepo.updatePhone).toHaveBeenCalledWith('user-1', '+919999999999');
      expect(profilesRepo.markForReReview).toHaveBeenCalledWith('profile-1');
      expect(result.verification_status).toBe('pending_call');
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ action: 'phone_changed' }),
      );
    });

    it('changing phone also sends a rejected caregiver back for review', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.REJECTED,
      });
      const result = await service.updatePhone('user-1', { phone: '+919999999999' });
      expect(profilesRepo.markForReReview).toHaveBeenCalledWith('profile-1');
      expect(result.verification_status).toBe('pending_call');
    });

    it('keeps pending_call when the phone changes while already pending_call', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.PENDING_CALL,
      });
      const result = await service.updatePhone('user-1', { phone: '+919999999999' });
      expect(result.verification_status).toBe('pending_call');
    });
  });

  describe('updateCode', () => {
    it('hashes and stores the new code, never touching verification_status', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.AVAILABLE,
      });
      const result = await service.updateCode('user-1', { code: '9876' });
      expect(usersRepo.updateCodeHash).toHaveBeenCalledWith('user-1', expect.any(String));
      expect(profilesRepo.markForReReview).not.toHaveBeenCalled();
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ action: 'code_changed' }),
      );
      expect(result).toEqual({ message: 'Login code updated' });
    });
  });

  describe('deleteAccount', () => {
    it('throws AUTH_008 when the PIN is wrong', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(fullProfile);
      usersRepo.findById.mockResolvedValue({ code_hash: await bcrypt.hash('1234', 10) });

      await expect(service.deleteAccount('user-1', { code: '9999' })).rejects.toMatchObject({
        code: 'AUTH_008',
      });
      expect(usersRepo.anonymizeAndDeactivate).not.toHaveBeenCalled();
    });

    it('anonymizes the account, cleans up every document version, and audit-logs the deletion', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(fullProfile);
      usersRepo.findById.mockResolvedValue({ code_hash: await bcrypt.hash('1234', 10) });
      documentsRepo.listByProfileId.mockResolvedValue([
        { path: 'profile-1/selfie_1.jpg' },
        { path: 'profile-1/selfie_2.jpg' },
        { path: 'profile-1/aadhaar_1.jpg' },
      ]);

      const result = await service.deleteAccount('user-1', { code: '1234' }, '127.0.0.1');

      expect(usersRepo.anonymizeAndDeactivate).toHaveBeenCalledWith('user-1', expect.anything());
      expect(profilesRepo.anonymizeDocuments).toHaveBeenCalledWith('profile-1', expect.anything());
      expect(uploadService.deleteFile).toHaveBeenCalledTimes(3);
      expect(uploadService.deleteFile).toHaveBeenCalledWith(expect.any(String), 'profile-1/selfie_1.jpg');
      expect(auditService.log).toHaveBeenCalledWith(
        expect.objectContaining({ action: 'account_deleted', entityType: 'caregiver_profiles', entityId: 'profile-1' }),
      );
      expect(result).toEqual({ message: 'Account deleted' });
    });

    it('does not fail the request when a storage delete fails — the DB side already committed', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(fullProfile);
      usersRepo.findById.mockResolvedValue({ code_hash: await bcrypt.hash('1234', 10) });
      documentsRepo.listByProfileId.mockResolvedValue([{ path: 'profile-1/selfie_1.jpg' }]);
      uploadService.deleteFile.mockRejectedValue(new Error('storage unavailable'));

      const result = await service.deleteAccount('user-1', { code: '1234' });
      expect(result).toEqual({ message: 'Account deleted' });
      expect(auditService.log).toHaveBeenCalled();
    });
  });

  describe('getVerificationStatus', () => {
    it('throws PROFILE_019 when no profile exists', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue(null);
      await expect(service.getVerificationStatus('user-1')).rejects.toMatchObject({
        code: 'PROFILE_019',
      });
    });

    it('returns status fields', async () => {
      profilesRepo.findFullByUserId.mockResolvedValue({
        ...fullProfile,
        verification_status: VerificationStatus.REJECTED,
        rejection_message: 'Aadhaar unclear',
      });
      const result = await service.getVerificationStatus('user-1');
      expect(result).toEqual({
        verification_status: 'rejected',
        rejection_message: 'Aadhaar unclear',
        verified_at: null,
      });
    });
  });

  describe('updateFcmToken', () => {
    it('stores the token and returns a success message', async () => {
      const result = await service.updateFcmToken('user-1', { token: 'abc123' });
      expect(notificationsService.registerDevice).toHaveBeenCalledWith('user-1', 'abc123');
      expect(result).toEqual({ message: 'FCM token updated' });
    });
  });

  describe('removeFcmToken', () => {
    it('forgets only the calling account\'s copy of the token', async () => {
      const result = await service.removeFcmToken('user-1', { token: 'fcm-abc' } as any);
      expect(usersRepo.removeFcmToken).toHaveBeenCalledWith('user-1', 'fcm-abc');
      expect(result).toEqual({ message: 'FCM token removed' });
    });
  });
});
