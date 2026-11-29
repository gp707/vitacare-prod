class VerificationStatus {
  static const pendingCall = 'pending_call';
  static const available = 'available'; // Verified & available (green icon)
  static const unavailable = 'unavailable'; // Verified but not available (toggled off)
  static const assigned = 'assigned'; // Currently assigned to work
  static const rejected = 'rejected';

  static const all = [
    pendingCall,
    available,
    unavailable,
    assigned,
    rejected,
  ];
}

class JobStatus {
  // A NurseNow individual-posted job sits here until an admin approves
  // (-> active) or rejects (-> closed) it. Admin's own postings skip this
  // entirely — created straight into active.
  static const pendingReview = 'pending_review';
  static const active = 'active';
  static const closed = 'closed';

  static const all = [pendingReview, active, closed];
  static const displayNames = {
    pendingReview: 'Pending Review',
    active: 'Active',
    closed: 'Closed',
  };
}

class AppPlatform {
  static const android = 'android';
  static const ios = 'ios';

  static const all = [android, ios];
}

/// Who a forced minimum app version applies to: everyone, or only the selected categories/accounts.
class AppVersionAudienceMode {
  static const all = 'all';
  static const selected = 'selected';
}

/// The categories an admin can target: patients/families, caregivers and each organisation type.
/// Same keys as the user roles (caregiver/individual) and [OrganisationType] (hospital/rehab/clinic/agency).
class AppVersionAudienceCategory {
  static const caregiver = 'caregiver';
  static const individual = 'individual';
  static const hospital = 'hospital';
  static const rehab = 'rehab';
  static const clinic = 'clinic';
  static const agency = 'agency';

  static const all = [individual, caregiver, hospital, rehab, clinic, agency];
  static const displayNames = {
    individual: 'Patients / Families',
    caregiver: 'Caregivers',
    hospital: 'Hospitals',
    rehab: 'Rehabs',
    clinic: 'Clinics',
    agency: 'Agencies',
  };
}

class JobApplicationStatus {
  static const applied = 'applied';
  static const rejected = 'rejected';
  static const accepted = 'accepted';
  static const completed = 'completed';

  static const all = [applied, rejected, accepted, completed];
}

class Gender {
  static const male = 'male';
  static const female = 'female';
  static const other = 'other';

  static const all = [male, female, other];
  static const displayNames = {male: 'Male', female: 'Female', other: 'Other'};
}

class Language {
  static const hindi = 'hindi';
  static const english = 'english';
  static const kannada = 'kannada';
  static const tamil = 'tamil';
  static const telugu = 'telugu';
  static const malayalam = 'malayalam';
  static const bengali = 'bengali';
  static const gujarati = 'gujarati';
  static const marathi = 'marathi';

  static const all = [
    hindi,
    english,
    kannada,
    tamil,
    telugu,
    malayalam,
    bengali,
    gujarati,
    marathi,
  ];

  static const displayNames = {
    hindi: 'Hindi',
    english: 'English',
    kannada: 'Kannada',
    tamil: 'Tamil',
    telugu: 'Telugu',
    malayalam: 'Malayalam',
    bengali: 'Bengali',
    gujarati: 'Gujarati',
    marathi: 'Marathi',
  };
}

class Religion {
  static const hindu = 'hindu';
  static const muslim = 'muslim';
  static const christian = 'christian';
  static const others = 'others';

  static const all = [hindu, muslim, christian, others];

  static const displayNames = {
    hindu: 'Hindu',
    muslim: 'Muslim',
    christian: 'Christian',
    others: 'Others',
  };
}

class DutyType {
  static const dayDuty = 'day_duty';
  static const nightDuty = 'night_duty';
  static const liveIn = 'live_in';
  /// A short visit of [adhocHours] hours at a time of day the patient picks (migration 102).
  static const adhoc = 'adhoc';

  /// The lengths a patient can pick for an ad-hoc visit.
  static const adhocHours = [1, 2, 4, 8];

  static const all = [liveIn, dayDuty, nightDuty, adhoc];

  static const displayNames = {
    liveIn: '24Hrs - Live In',
    dayDuty: '12Hrs Day Shift (8am to 8pm)',
    nightDuty: '12Hrs Night Shift (8pm to 8am)',
    adhoc: 'AdHoc (1Hrs/2Hrs/4Hrs/8Hrs)',
  };
}

/// When an admin-editable individual_messages row is shown on NurseNow's
/// Messages tab — picked by admin per message, evaluated client-side
/// against the individual's own already-fetched requirement data (see
/// resolveMessages() in apps/justheal-app/lib/patient_hospital/features/individual/data/
/// requirement_messages.dart).
class MessageEvent {
  static const welcome = 'welcome';
  static const requirementLive = 'requirement_live';
  static const requirementCareTier = 'requirement_care_tier';
  // Evaluated against the account's most recently posted requirement's
  // applications (any status present on it, regardless of the
  // requirement's own status — acceptance closes the requirement, so
  // caregiverAccepted/caregiverClosed can never coincide with a still-
  // "live" requirement). Fires once per matching applicant, not once per
  // requirement — message text may contain the literal token
  // "{caregiver_name}", substituted with that specific applicant's name.
  // Not mutually exclusive with each other or with
  // requirementLive/requirementCareTier — e.g. a still-live requirement
  // can simultaneously have other applied-but-undecided candidates.
  static const caregiverApplied = 'caregiver_applied';
  static const caregiverAccepted = 'caregiver_accepted';
  static const caregiverRejected = 'caregiver_rejected';
  static const caregiverClosed = 'caregiver_closed';

  static const all = [
    welcome,
    requirementLive,
    requirementCareTier,
    caregiverApplied,
    caregiverAccepted,
    caregiverRejected,
    caregiverClosed,
  ];

  static const displayNames = {
    welcome: 'Welcome (before any requirement ever posted)',
    requirementLive: 'Requirement is live',
    requirementCareTier: 'Requirement is live + has a care tier (supports {tier})',
    caregiverApplied: 'A caregiver applied (supports {caregiver_name}, most recent requirement)',
    caregiverAccepted: 'A caregiver was accepted (supports {caregiver_name}, most recent requirement)',
    caregiverRejected: 'A caregiver was rejected (supports {caregiver_name}, most recent requirement)',
    caregiverClosed: 'A caregiver closed the engagement (supports {caregiver_name}, most recent requirement)',
  };
}

/// A curated, bounded set of icon keys an admin can pick per message —
/// never free text, so a bad value can't crash the client. Keys match
/// their corresponding Flutter Icons.* constant name.
class MessageIcon {
  static const editNote = 'edit_note';
  static const rule = 'rule';
  static const travelExplore = 'travel_explore';
  static const wavingHand = 'waving_hand';
  static const rocketLaunch = 'rocket_launch';
  static const favorite = 'favorite';
  static const medicalServices = 'medical_services';
  static const emergency = 'emergency';
  static const info = 'info';
  static const celebration = 'celebration';
  static const personAdd = 'person_add';
  static const checkCircle = 'check_circle';
  static const cancel = 'cancel';
  static const taskAlt = 'task_alt';

  static const all = [
    editNote,
    rule,
    travelExplore,
    wavingHand,
    rocketLaunch,
    favorite,
    medicalServices,
    emergency,
    info,
    celebration,
    personAdd,
    checkCircle,
    cancel,
    taskAlt,
  ];
}

/// When an admin-editable caregiver_messages row is shown on NurseJobs
/// (caregiver-app)'s Messages bell — the caregiver-side counterpart to
/// MessageEvent, evaluated against the caregiver's own application
/// lifecycle instead of an Individual's posted requirement (see
/// resolveCaregiverMessages() in apps/justheal-app/lib/caregiver/features/jobs/data/
/// caregiver_messages_logic.dart). Reuses MessageIcon for icon selection —
/// no separate icon enum needed.
class CaregiverMessageEvent {
  // Caregiver has never applied to any job yet.
  static const welcome = 'welcome';
  // A currently-active job (GET /caregiver/jobs) has
  // myApplication.status == 'applied'.
  static const jobApplied = 'job_applied';
  // An assigned job (GET /caregiver/jobs/assigned, durable regardless of
  // the job's own status) has myApplication.status == 'accepted'.
  static const jobAccepted = 'job_accepted';
  // A currently-active job has myApplication.status == 'rejected'.
  static const jobRejected = 'job_rejected';
  // An assigned job has myApplication.status == 'completed' — a
  // caregiver-initiated close of an accepted job (matches the "Close"
  // terminology already used in caregiver-app's own MyJobs UI).
  static const jobClosed = 'job_closed';

  static const all = [welcome, jobApplied, jobAccepted, jobRejected, jobClosed];

  static const displayNames = {
    welcome: 'Welcome (before any application ever made)',
    jobApplied: 'Applied to a job (supports {job_id})',
    jobAccepted: 'Accepted by patient/employer (supports {job_id})',
    jobRejected: 'Rejected by patient/employer (supports {job_id})',
    jobClosed: 'Caregiver closed the job (supports {job_id})',
  };
}

class FrequencyOfCare {
  static const daily = 'daily';
  static const monthly = 'monthly';

  static const all = [daily, monthly];

  static const displayNames = {
    daily: 'Daily',
    monthly: 'Monthly',
  };
}

/// How long the engagement is expected to last — collected on NurseNow
/// individual postings only; nullable on a job since admin-posted jobs and
/// pre-existing rows never set it.
class CareDuration {
  static const fewDays = 'few_days';
  static const fewWeeks = 'few_weeks';
  static const fewMonths = 'few_months';
  static const longTerm = 'long_term';

  static const all = [fewDays, fewWeeks, fewMonths, longTerm];

  static const displayNames = {
    fewDays: 'Need for few Days',
    fewWeeks: 'Need for Few Weeks',
    fewMonths: 'Need for Minimum a Month',
    longTerm: 'Need for Long Term',
  };
}

class FeedingType {
  static const oralFeeding = 'oral_feeding';
  static const tubeFeeding = 'tube_feeding';
  static const others = 'others';

  static const all = [oralFeeding, tubeFeeding, others];

  static const displayNames = {
    oralFeeding: 'Oral feeding',
    tubeFeeding: 'Tube feeding',
    others: 'Others (Cannula etc.)',
  };
}

class MedicalCondition {
  static const cancer = 'cancer';
  static const stroke = 'stroke';
  static const brainInjury = 'brain_injury';
  static const dementiaAlzheimers = 'dementia_alzheimers';
  static const parkinsons = 'parkinsons';
  static const heartCondition = 'heart_condition';
  static const kidneyDiseaseDialysis = 'kidney_disease_dialysis';
  static const diabetes = 'diabetes';
  static const colostomy = 'colostomy';
  static const paralysis = 'paralysis';
  static const tb = 'tb';
  static const bp = 'bp';
  static const oxygenSupport = 'oxygen_support';
  static const insulinAdministrationSupport = 'insulin_administration_support';
  static const injectionSupport = 'injection_support';
  static const cannulaCare = 'cannula_care';
  static const catheterCare = 'catheter_care';
  static const nebulisationSupport = 'nebulisation_support';
  static const pregnancyJapa = 'pregnancy_japa';
  static const other = 'other';

  static const all = [
    cancer,
    stroke,
    brainInjury,
    dementiaAlzheimers,
    parkinsons,
    heartCondition,
    kidneyDiseaseDialysis,
    diabetes,
    colostomy,
    paralysis,
    tb,
    bp,
    oxygenSupport,
    insulinAdministrationSupport,
    injectionSupport,
    cannulaCare,
    catheterCare,
    nebulisationSupport,
    pregnancyJapa,
    other,
  ];

  static const displayNames = {
    cancer: 'Cancer',
    stroke: 'Stroke',
    brainInjury: 'Brain injury',
    dementiaAlzheimers: "Dementia / Alzheimer's",
    parkinsons: "Parkinson's",
    heartCondition: 'Heart condition / Cardiac condition',
    kidneyDiseaseDialysis: 'Kidney disease / Dialysis',
    diabetes: 'Diabetes',
    colostomy: 'Colostomy',
    paralysis: 'Paralysis',
    tb: 'TB',
    bp: 'BP',
    oxygenSupport: 'Oxygen support',
    insulinAdministrationSupport: 'Insulin administration support',
    injectionSupport: 'Injection support',
    cannulaCare: 'Cannula care',
    catheterCare: 'Catheter care',
    nebulisationSupport: 'Nebulisation support',
    pregnancyJapa: 'Pregnancy/Japa',
    other: 'Other',
  };
}

class ToiletAssistance {
  static const independent = 'independent';
  static const diapersBedsideSupport = 'diapers_bedside_support';
  static const usesCatheter = 'uses_catheter';
  static const others = 'others';

  static const all = [independent, diapersBedsideSupport, usesCatheter, others];

  static const displayNames = {
    independent: 'Independent/minimal support',
    diapersBedsideSupport: 'Diapers/bedside support',
    usesCatheter: 'Catheter support',
    others: 'Others',
  };
}

/// A caregiver's own reason for closing an accepted job/requirement
/// (POST .../complete) — a fixed dropdown, visible to both the caregiver
/// themselves and the job/requirement poster. Defaults to noReason when
/// the caregiver submits without picking anything else.
class CaregiverCloseReason {
  static const dutyComplete = 'duty_complete';
  static const noReason = 'no_reason';
  static const didNotLikeWork = 'did_not_like_work';
  static const temporarilyNotAvailable = 'temporarily_not_available';
  static const familyProblems = 'family_problems';
  static const needToGoHometown = 'need_to_go_hometown';

  static const all = [
    dutyComplete,
    noReason,
    didNotLikeWork,
    temporarilyNotAvailable,
    familyProblems,
    needToGoHometown,
  ];

  static const displayNames = {
    dutyComplete: 'Duty Complete',
    noReason: 'No Reason',
    didNotLikeWork: 'Did Not Like the Work',
    temporarilyNotAvailable: 'Temporarily Not Available',
    familyProblems: 'Self Family Problems',
    needToGoHometown: 'Need to Go to Hometown',
  };
}

class VitalMonitoringType {
  static const bloodPressure = 'blood_pressure';
  static const bloodSugar = 'blood_sugar';
  static const oxygenSpo2 = 'oxygen_spo2';
  static const temperature = 'temperature';
  static const pulse = 'pulse';
  static const other = 'other';

  static const all = [bloodPressure, bloodSugar, oxygenSpo2, temperature, pulse, other];

  static const displayNames = {
    bloodPressure: 'Blood pressure',
    bloodSugar: 'Blood sugar',
    oxygenSpo2: 'Oxygen / SpO₂',
    temperature: 'Temperature',
    pulse: 'Pulse',
    other: 'Other',
  };
}

class City {
  static const bangalore = 'bangalore';
  static const mumbai = 'mumbai';
  static const hyderabad = 'hyderabad';
  static const chennai = 'chennai';
  static const pune = 'pune';
  static const delhi = 'delhi';
  static const gurgaon = 'gurgaon';

  static const all = [bangalore, mumbai, hyderabad, chennai, pune, delhi, gurgaon];

  static const displayNames = {
    bangalore: 'Bangalore',
    mumbai: 'Mumbai',
    hyderabad: 'Hyderabad',
    chennai: 'Chennai',
    pune: 'Pune',
    delhi: 'Delhi',
    gurgaon: 'Gurgaon',
  };
}

class Qualification {
  static const rnAbove2Years = 'rn_above_2_years';
  static const rnBelow2Years = 'rn_below_2_years';
  static const registeredRecently = 'registered_recently';
  static const bscGnmUnregistered = 'bsc_gnm_unregistered';
  static const anmStudentBacklog = 'anm_student_backlog';
  static const gdaNonNursing = 'gda_non_nursing';
  static const technicianMltOthers = 'technician_mlt_others';
  static const onlySchoolingNone = 'only_schooling_none';

  static const all = [
    rnAbove2Years,
    rnBelow2Years,
    registeredRecently,
    bscGnmUnregistered,
    anmStudentBacklog,
    gdaNonNursing,
    technicianMltOthers,
    onlySchoolingNone,
  ];

  static const displayNames = {
    rnAbove2Years: 'Registered Nurse above 2 years of experience',
    rnBelow2Years: 'Registered Nurse below 2 years experience',
    registeredRecently: 'Registered Recently',
    bscGnmUnregistered: 'BSC / GNM Completed - Unregistered',
    anmStudentBacklog: 'ANM/Nursing Student/ Backlog',
    gdaNonNursing: 'GDA',
    technicianMltOthers: 'Technicians (MLT and Others)',
    onlySchoolingNone: 'Only Schooling/None',
  };
}

class AuditAction {
  static const registration = 'registration';
  static const login = 'login';
  static const profileUpdated = 'profile_updated';
  static const statusChanged = 'status_changed';
  static const codeChanged = 'code_changed';
  static const adminEditProfile = 'admin_edit_profile';
  static const adminNoteAdded = 'admin_note_added';
  static const adminCreated = 'admin_created';
  static const adminDeactivated = 'admin_deactivated';
  static const phoneChanged = 'phone_changed';
  static const editsAcknowledged = 'edits_acknowledged';
  static const jobPosted = 'job_posted';
  static const jobClosed = 'job_closed';
  static const jobResponse = 'job_response';
  static const jobApplicationDecided = 'job_application_decided';
  static const adminDocumentUploaded = 'admin_document_uploaded';
  static const adminRoleChanged = 'admin_role_changed';
  static const adminActivated = 'admin_activated';
  static const jobReminderSent = 'job_reminder_sent';
  static const jobUpdated = 'job_updated';
  static const jobCompleted = 'job_completed';
  static const jobReapplied = 'job_reapplied';
  static const appVersionUpdated = 'app_version_updated';
  static const orgRequirementPosted = 'org_requirement_posted';
  static const orgRequirementUpdated = 'org_requirement_updated';
  static const orgRequirementRejected = 'org_requirement_rejected';
  static const orgRequirementApplicationDecided = 'org_requirement_application_decided';
  static const rateCardUpdated = 'rate_card_updated';
  static const scopeOfWorkUpdated = 'scope_of_work_updated';
  static const dutyRequirementsUpdated = 'duty_requirements_updated';
  static const jobSettingsUpdated = 'job_settings_updated';
  static const adminPasswordChanged = 'admin_password_changed';
  static const individualMessageCreated = 'individual_message_created';
  static const individualMessageUpdated = 'individual_message_updated';
  static const individualMessageDeleted = 'individual_message_deleted';
  static const caregiverMessageCreated = 'caregiver_message_created';
  static const caregiverMessageUpdated = 'caregiver_message_updated';
  static const caregiverMessageDeleted = 'caregiver_message_deleted';
  static const auditLogRetentionUpdated = 'audit_log_retention_updated';
  static const auditLogsPurged = 'audit_logs_purged';
  static const appMaintenanceUpdated = 'app_maintenance_updated';
  static const jobsBulkDeleted = 'jobs_bulk_deleted';
  static const adminDocumentVersionDeleted = 'admin_document_version_deleted';
  // Admin-initiated PIN/code reset — distinct from a caregiver/individual/
  // organisation's own self-service codeChanged.
  static const adminCodeReset = 'admin_code_reset';
  static const pushNotificationCreated = 'push_notification_created';
  static const pushNotificationCancelled = 'push_notification_cancelled';
  static const supportTicketCreated = 'support_ticket_created';
  static const supportTicketResolved = 'support_ticket_resolved';
  static const accountDeleted = 'account_deleted';
  static const errorLogResolved = 'error_log_resolved';
  static const jobAgreementSet = 'job_agreement_set';
  static const jobLeaveUpdated = 'job_leave_updated';
  static const jobSalaryPaid = 'job_salary_paid';
  static const feedbackSubmitted = 'feedback_submitted';

  static const all = [
    registration,
    login,
    profileUpdated,
    statusChanged,
    codeChanged,
    adminEditProfile,
    adminNoteAdded,
    adminCreated,
    adminDeactivated,
    phoneChanged,
    editsAcknowledged,
    jobPosted,
    jobClosed,
    jobResponse,
    jobApplicationDecided,
    adminDocumentUploaded,
    adminRoleChanged,
    adminActivated,
    jobReminderSent,
    jobUpdated,
    jobCompleted,
    jobReapplied,
    appVersionUpdated,
    orgRequirementPosted,
    orgRequirementUpdated,
    orgRequirementRejected,
    orgRequirementApplicationDecided,
    rateCardUpdated,
    scopeOfWorkUpdated,
    dutyRequirementsUpdated,
    jobSettingsUpdated,
    adminPasswordChanged,
    individualMessageCreated,
    individualMessageUpdated,
    individualMessageDeleted,
    caregiverMessageCreated,
    caregiverMessageUpdated,
    caregiverMessageDeleted,
    auditLogRetentionUpdated,
    auditLogsPurged,
    appMaintenanceUpdated,
    jobsBulkDeleted,
    adminDocumentVersionDeleted,
    adminCodeReset,
    pushNotificationCreated,
    pushNotificationCancelled,
    supportTicketCreated,
    supportTicketResolved,
    accountDeleted,
    errorLogResolved,
    jobAgreementSet,
    jobLeaveUpdated,
    jobSalaryPaid,
    feedbackSubmitted,
  ];
}

class TicketType {
  static const forgotPin = 'forgot_pin';

  static const all = [forgotPin];
}

class TicketStatus {
  static const open = 'open';
  static const resolved = 'resolved';

  static const all = [open, resolved];
}

class PushNotificationStatus {
  static const pending = 'pending';
  static const sent = 'sent';
  static const failed = 'failed';
  static const cancelled = 'cancelled';

  static const all = [pending, sent, failed, cancelled];
}

class UserRole {
  static const superAdmin = 'super_admin';
  static const admin = 'admin';
  static const readOnlyAdmin = 'read_only_admin';
  static const caregiver = 'caregiver';
  // NurseNow patient/family account.
  static const individual = 'individual';
  // NurseNow hospital/rehab/clinic account.
  static const organisation = 'organisation';

  static const all = [superAdmin, admin, caregiver, individual, organisation];
}

class OrganisationType {
  static const hospital = 'hospital';
  static const rehab = 'rehab';
  static const clinic = 'clinic';
  static const agency = 'agency';

  static const all = [hospital, rehab, clinic, agency];
  static const displayNames = {
    hospital: 'Hospital',
    rehab: 'Rehab',
    clinic: 'Clinic',
    agency: 'Agency',
  };
}

/// How much caregiving experience an organisation requirement calls for —
/// org-set, optional, at creation or edit.
class ExperienceRequired {
  static const fresher = 'fresher';
  static const oneToTwoYears = '1_2_years';
  static const threeToFiveYears = '3_5_years';
  static const fiveToTenYears = '5_10_years';
  static const tenPlusYears = '10_plus_years';

  static const all = [fresher, oneToTwoYears, threeToFiveYears, fiveToTenYears, tenPlusYears];
  static const displayNames = {
    fresher: 'Fresher',
    oneToTwoYears: '1-2 Years',
    threeToFiveYears: '3-5 Years',
    fiveToTenYears: '5-10 Years',
    tenPlusYears: '10+ Years',
  };
}

/// The employment arrangement an organisation requirement is offering —
/// org-set, optional, at creation or edit.
class EmploymentType {
  static const fullTime = 'full_time';
  static const partTime = 'part_time';
  static const temporary = 'temporary';

  static const all = [fullTime, partTime, temporary];
  static const displayNames = {
    fullTime: 'Full Time',
    partTime: 'Part Time',
    temporary: 'Temporary',
  };
}

/// Distinct from Qualification (a caregiver's own self-reported credential)
/// — this is the category an organisation requests when posting a
/// requirement. Replaced wholesale (2026-08-19) with the hospital-facing
/// category list actually used by admin — validated at the DTO layer
/// (@IsIn) on the backend, not a DB CHECK, so this can change without a
/// migration.
class TypeOfNurse {
  static const registeredNurse = 'registered_nurse';
  static const nursingCompleted = 'nursing_completed';
  static const nursingStudent = 'nursing_student';
  static const auxiliaryNurse = 'auxiliary_nurse';
  static const nonNursingStaff = 'non_nursing_staff';
  static const paramedicalStaff = 'paramedical_staff';
  static const others = 'others';

  static const all = [
    registeredNurse,
    nursingCompleted,
    nursingStudent,
    auxiliaryNurse,
    nonNursingStaff,
    paramedicalStaff,
    others,
  ];

  static const displayNames = {
    registeredNurse: 'Registered Nurse',
    nursingCompleted: 'Nursing Completed Nurse',
    nursingStudent: 'Nursing Student',
    auxiliaryNurse: 'Auxiliary Nurse',
    nonNursingStaff: 'Non Nursing Staff',
    paramedicalStaff: 'Paramedical Staff',
    others: 'Others',
  };
}


/// Which app is calling POST /auth/login/code — phone is unique per app
/// bucket, not globally: NURSEJOBS -> role=caregiver only, NURSENOW ->
/// role IN (individual, organisation).
class LoginApp {
  static const nursejobs = 'nursejobs';
  static const nursenow = 'nursenow';
}

// Why a phone login failed — recorded in login_attempts (migration 086) and
// shown on admin-web's Insights "Login problems" tab. The attempted PIN/OTP
// itself is never stored, only which of these happened.
class LoginFailureReason {
  static const wrongPin = 'wrong_pin';
  static const unknownAccount = 'unknown_account';
  static const wrongApp = 'wrong_app';
  static const accountDeactivated = 'account_deactivated';
  static const otpInvalid = 'otp_invalid';
  static const otpWrong = 'otp_wrong';
  static const otpLocked = 'otp_locked';

  static const all = [wrongPin, unknownAccount, wrongApp, accountDeactivated, otpInvalid, otpWrong, otpLocked];
  static const displayNames = {
    wrongPin: 'Wrong PIN',
    unknownAccount: 'No account with this number',
    wrongApp: 'Tried the wrong login type',
    accountDeactivated: 'Account deactivated',
    otpInvalid: 'Phone verification expired/invalid',
    otpWrong: 'Wrong OTP code',
    otpLocked: 'Too many wrong OTP attempts',
  };
}

// Scopes an OTP send/verify to what it's proving — a register OTP can never
// be replayed to satisfy a login, and vice versa.
class OtpPurpose {
  static const register = 'register';
  static const login = 'login';
}

/// organisation_profiles.city is validated against City.all plus this one
/// extra sentinel — a separate org-scoped list, not an extension of the
/// shared City enum.
const organisationCityOthers = 'others';

class DocumentType {
  static const qualification = 'qualification';
  static const aadhaar = 'aadhaar';
  static const other = 'other';

  static const all = [qualification, aadhaar, other];
}
