import '../constants/enums.dart';
import 'applicant_summary.dart';
import 'care_receiver_model.dart';
import 'feedback_model.dart';
import 'salary_due.dart';

/// One entry of the agreed salary / start date history: the patient/family entered it, or
/// changed it later. Both people's activity log lists every one, so nothing is lost when it
/// is edited.
class AgreementChange {
  final int salary;
  /// 'daily' or 'monthly'.
  final String unit;
  /// YYYY-MM-DD.
  final String startDate;
  /// When it was entered or changed (ISO timestamp).
  final String at;

  const AgreementChange({required this.salary, required this.unit, required this.startDate, required this.at});

  factory AgreementChange.fromJson(Map<String, dynamic> json) => AgreementChange(
        salary: (json['salary'] as num).toInt(),
        unit: json['unit'] as String,
        startDate: json['start_date'] as String,
        at: json['at'] as String,
      );

  /// "₹30,000 per month, starts 1 Nov 2026".
  String get summary => '₹${formatRupees(salary)} per ${unit == 'daily' ? 'day' : 'month'}, starts ${formatLongDate(startDate)}';
}

/// Parses the API's `agreement_history` tolerantly (oldest first).
List<AgreementChange> parseAgreementHistory(Object? json) => json is List
    ? json.map((e) => AgreementChange.fromJson(e as Map<String, dynamic>)).toList()
    : const <AgreementChange>[];

/// The posting admin's contact info — only ever present on
/// GET /caregiver/jobs/assigned, once the caregiver has actually been
/// accepted onto the job. Never present on the browse list.
class JobPosterModel {
  final String fullName;
  final String phone;
  /// True when the job was posted by a patient/family account (so there is a family to
  /// give feedback about); false for an admin-posted job.
  final bool isFamily;

  const JobPosterModel({required this.fullName, required this.phone, this.isFamily = false});

  factory JobPosterModel.fromJson(Map<String, dynamic> json) => JobPosterModel(
        fullName: json['full_name'] as String,
        phone: json['phone'] as String,
        isFamily: json['is_family'] as bool? ?? false,
      );
}

/// The caregiver's own application to this job, if any, with the real
/// per-transition timeline — not just the current status — so the UI can
/// show what actually happened and when, e.g. "Applied: ... / Accepted:
/// ... / Declined by employer: ..." instead of a bare "You declined" that
/// can't tell a self-decline apart from an admin undoing a prior
/// acceptance. [decidedByAdmin] is true whenever an admin (not the
/// caregiver themselves) made the current status happen — covers both
/// "admin rejected a still-applied application" and "admin undid a prior
/// acceptance"; both read to the caregiver as "declined by the employer".
class MyApplicationModel {
  final String status;
  final String? appliedAt;
  final String? acceptedAt;
  final String? rejectedAt;
  final String? completedAt;
  /// Set the moment a fresh apply lands on top of a 'rejected' or
  /// 'completed' row — preserved even though rejectedAt/completedAt get
  /// cleared on that same re-apply, so the caregiver can still see "I
  /// re-applied to this on <date>" instead of the prior decline/close
  /// silently vanishing.
  final String? reappliedAt;
  final bool decidedByAdmin;
  /// Only ever set when [status] is 'rejected' — the reason text the
  /// decider gave (mandatory for a NurseNow individual's own reject/cancel
  /// flow, optional for admin's). Null for a caregiver's own self-decline,
  /// which never collects a reason.
  final String? declineReason;
  /// Only ever set once [status] is 'completed' — the caregiver's own
  /// reason for closing this job/requirement (CaregiverCloseReason),
  /// defaults to 'no_reason' server-side rather than staying null.
  final String? closeReason;
  /// What the patient/family confirmed right after accepting: rupees (per day or
  /// per month, following the job's frequency of care) and a YYYY-MM-DD start
  /// date. Null until they fill it in.
  final int? agreedSalary;
  /// 'daily' (per day) or 'monthly' (per month) — the patient's choice; null
  /// means follow the job's frequency of care.
  final String? agreedSalaryUnit;
  final String? agreedStartDate;
  /// Feedback this caregiver wrote about the family / the family wrote about them (null if none).
  final FeedbackModel? myFeedback;
  final FeedbackModel? theirFeedback;
  /// Every entry/change of the agreed salary and start date, oldest first.
  final List<AgreementChange> agreementHistory;

  const MyApplicationModel({
    required this.status,
    this.appliedAt,
    this.acceptedAt,
    this.rejectedAt,
    this.completedAt,
    this.reappliedAt,
    required this.decidedByAdmin,
    this.declineReason,
    this.closeReason,
    this.agreedSalary,
    this.agreedSalaryUnit,
    this.agreedStartDate,
    this.myFeedback,
    this.theirFeedback,
    this.agreementHistory = const [],
  });

  factory MyApplicationModel.fromJson(Map<String, dynamic> json) => MyApplicationModel(
        status: json['status'] as String,
        appliedAt: json['applied_at'] as String?,
        acceptedAt: json['accepted_at'] as String?,
        rejectedAt: json['rejected_at'] as String?,
        completedAt: json['completed_at'] as String?,
        reappliedAt: json['reapplied_at'] as String?,
        decidedByAdmin: json['decided_by_admin'] as bool,
        declineReason: json['decline_reason'] as String?,
        closeReason: json['close_reason'] as String?,
        agreedSalary: (json['agreed_salary'] as num?)?.toInt(),
        agreedSalaryUnit: json['agreed_salary_unit'] as String?,
        agreedStartDate: json['agreed_start_date'] as String?,
        myFeedback: FeedbackModel.tryParse(json['my_feedback']),
        theirFeedback: FeedbackModel.tryParse(json['their_feedback']),
        agreementHistory: parseAgreementHistory(json['agreement_history']),
      );
}

/// Mirrors a row from GET /caregiver/jobs or GET /admin/jobs.
/// `myApplication` is only ever populated on the caregiver-facing list (a
/// per-caregiver join); admin-facing applications are fetched separately
/// via the job-detail endpoint's `applications` array (see
/// JobApplicationModel). `careReceiver` is only present on the job-detail
/// response (GET /admin/jobs/:id), not the list endpoints. `jobPoster` is
/// only present on GET /caregiver/jobs/assigned.
class JobModel {
  final String id;
  /// Set only when this job was posted by an admin — backs the
  /// "ADMIN-JOB-<n>" display id (migration 047, starts at 500). Exactly
  /// one of [adminJobNumber]/[patientJobNumber] is non-null; use
  /// [jobDisplayId] rather than reading these directly.
  final int? adminJobNumber;
  /// Set only when this job was posted by a NurseNow individual — backs
  /// the "PAT-JOB-<n>" display id (migration 047, starts at 500).
  final int? patientJobNumber;
  final String city;
  /// Always set (backend NOT NULL) — nullable here only because some
  /// list-endpoint responses don't select every column.
  final String? area;
  final String? description;
  final String dutyType;
  /// Always set (backend NOT NULL) — derived/suggested from the moment a
  /// job or requirement is created, never admin-approval-gated.
  final String? frequencyOfCare;
  final String? startTime;
  final String? endTime;
  /// 1, 2, 4 or 8 — only for an ad-hoc duty, else null.
  final int? adhocHours;
  /// Always set (backend NOT NULL).
  final String? startDate;
  final List<String> languages;
  /// Always set (backend NOT NULL) — free text, not a plain number,
  /// suggested from the admin-editable Rate Card, whose cells are
  /// themselves free text, not a clean integer.
  final String? salaryAmount;
  final String? preferredGender;
  final String? preferredReligion;
  /// Always set (backend NOT NULL) — required on every job/requirement,
  /// admin-posted or individual-posted alike.
  final String? careDuration;
  final String status;
  final String postedBy;
  final String postedAt;
  final String createdAt;
  final MyApplicationModel? myApplication;
  final CareReceiverModel? careReceiver;
  final JobPosterModel? jobPoster;
  /// Only set when an admin rejects a pending_review job — null otherwise,
  /// including for a normal close.
  final String? rejectionReason;
  /// Only set when the posting NurseNow individual cancels their own
  /// requirement — distinct from [rejectionReason] (admin) and a plain
  /// close (filled). See [isCancelled].
  final String? cancelledAt;
  /// Only present on admin-facing responses (via a users join) — the
  /// poster's role/name, e.g. 'individual' for a NurseNow patient/family
  /// posting vs 'admin'/'super_admin' for admin's own. Null on
  /// caregiver-facing responses.
  final String? postedByRole;
  final String? postedByName;
  final String? postedByPhone;
  /// Total distinct caregivers who have ever applied — shown on
  /// caregiver-app's browse list as a plain "N applied" count, regardless
  /// of who posted the job. Only present on GET /caregiver/jobs's response;
  /// null everywhere else (e.g. the assigned/MyJobs list, admin-web).
  final int? applicantCount;
  /// Admin list responses only: waiting/accepted/rejected tally with who rejected.
  final ApplicantSummary? applicantSummary;
  /// Admin-only personal/internal note about this job — only present on
  /// admin-facing responses (GET /admin/jobs/:id), never on any
  /// caregiver/individual/organisation-facing endpoint.
  final String? notes;

  const JobModel({
    required this.id,
    this.adminJobNumber,
    this.patientJobNumber,
    required this.city,
    this.area,
    this.description,
    required this.dutyType,
    this.frequencyOfCare,
    this.startTime,
    this.endTime,
    this.adhocHours,
    this.startDate,
    required this.languages,
    this.salaryAmount,
    this.preferredGender,
    this.preferredReligion,
    this.careDuration,
    required this.status,
    required this.postedBy,
    required this.postedAt,
    required this.createdAt,
    this.myApplication,
    this.careReceiver,
    this.jobPoster,
    this.rejectionReason,
    this.cancelledAt,
    this.postedByRole,
    this.postedByName,
    this.postedByPhone,
    this.applicantCount,
    this.applicantSummary,
    this.notes,
  });

  factory JobModel.fromJson(Map<String, dynamic> json) => JobModel(
        id: json['id'] as String,
        adminJobNumber: json['admin_job_number'] as int?,
        patientJobNumber: json['patient_job_number'] as int?,
        city: json['city'] as String,
        area: json['area'] as String?,
        description: json['description'] as String?,
        dutyType: json['duty_type'] as String,
        frequencyOfCare: json['frequency_of_care'] as String?,
        startTime: json['start_time'] as String?,
        endTime: json['end_time'] as String?,
        adhocHours: (json['adhoc_hours'] as num?)?.toInt(),
        startDate: json['start_date'] as String?,
        languages: (json['languages'] as List).cast<String>(),
        salaryAmount: json['salary_amount'] as String?,
        preferredGender: json['preferred_gender'] as String?,
        preferredReligion: json['preferred_religion'] as String?,
        careDuration: json['care_duration'] as String?,
        status: json['status'] as String,
        postedBy: json['posted_by'] as String,
        postedAt: json['posted_at'] as String,
        createdAt: json['created_at'] as String,
        myApplication: json['my_application'] == null
            ? null
            : MyApplicationModel.fromJson(json['my_application'] as Map<String, dynamic>),
        careReceiver: json['care_receiver'] == null
            ? null
            : CareReceiverModel.fromJson(json['care_receiver'] as Map<String, dynamic>),
        jobPoster: json['job_poster'] == null
            ? null
            : JobPosterModel.fromJson(json['job_poster'] as Map<String, dynamic>),
        rejectionReason: json['rejection_reason'] as String?,
        cancelledAt: json['cancelled_at'] as String?,
        postedByRole: json['posted_by_role'] as String?,
        postedByName: json['posted_by_name'] as String?,
        postedByPhone: json['posted_by_phone'] as String?,
        applicantCount: json['applicant_count'] as int?,
        applicantSummary: json['applicant_summary'] == null
            ? null
            : ApplicantSummary.fromJson(json['applicant_summary'] as Map<String, dynamic>),
        notes: json['notes'] as String?,
      );

  /// Whether the posting individual cancelled this requirement themselves
  /// — always implies [status] is 'closed', but distinct from a plain
  /// close (filled) or an admin rejection ([rejectionReason] set).
  bool get isCancelled => cancelledAt != null;

  /// "Hours care needed" as people read it: the shift's name, or for an ad-hoc visit
  /// "AdHoc · 4 Hrs from 10:30 AM".
  String get dutyLabel => dutyTypeLabel(dutyType, adhocHours: adhocHours, startTime: startTime);
}

/// Human-friendly display id for a job — "ADMIN-JOB-<n>" or "PAT-JOB-<n>"
/// depending on which of [JobModel.adminJobNumber]/[JobModel.patientJobNumber]
/// is set (kept here, not duplicated per app, so admin-web/caregiver-app/
/// nursenow-app all render identical text — same convention as
/// [organisationScheduleLabel]). Exactly one of the two is always set —
/// enforced server-side at INSERT time (JobsRepository.create's
/// posted_by_role parameter) — so a job matching neither indicates a data
/// integrity bug, not a case to silently paper over.
String jobDisplayId(JobModel job) {
  if (job.adminJobNumber != null) return 'ADMIN-JOB-${job.adminJobNumber}';
  if (job.patientJobNumber != null) return 'PAT-JOB-${job.patientJobNumber}';
  throw StateError('Job ${job.id} has neither adminJobNumber nor patientJobNumber set');
}

/// Caregiver-facing "who is this for" label — a NurseNow individual's own
/// posting is home care for a patient/family, so it's labeled "Home Care"
/// rather than exposing the account type; an admin-posted job is labeled
/// "Posted by Admin". Same [adminJobNumber]/[patientJobNumber] branch
/// [jobDisplayId] uses, kept here (not duplicated per app) so every
/// Flutter app renders identical text.
String jobPostedByLabel(JobModel job) {
  if (job.patientJobNumber != null) return 'Home Care';
  return 'Posted by Admin';
}

/// A single caregiver's application to a job, as returned in
/// GET /admin/jobs/:id's `applications` array.
class JobApplicationModel {
  final String id;
  final String jobId;
  final String profileId;
  final String status;
  final String? decidedBy;
  final String? decidedByName;
  final String fullName;
  final String phone;
  final String? appliedAt;
  final String? acceptedAt;
  final String? rejectedAt;
  /// Set only once status reaches 'completed' — a caregiver-initiated close
  /// of an accepted job/requirement, mirroring MyApplicationModel.completedAt.
  final String? completedAt;
  /// Set the moment a fresh apply lands on top of a 'rejected' or
  /// 'completed' row — see MyApplicationModel.reappliedAt.
  final String? reappliedAt;
  final String? declineReason;
  /// Only ever set once [status] is 'completed' — the caregiver's own
  /// reason for closing this job/requirement (CaregiverCloseReason),
  /// defaults to 'no_reason' server-side rather than staying null. Visible
  /// to the job/requirement poster here, same as MyApplicationModel shows
  /// it to the caregiver themselves.
  final String? closeReason;
  /// The agreed salary / start date the patient confirmed after accepting
  /// (null until filled in) — see MyApplicationModel.agreedSalary.
  final int? agreedSalary;
  /// The caregiver's overall rating (average of patients' ratings + 1.5 stars, max 5); null when unrated.
  /// Shown as stars around her picture so a poster can recognise her at a glance.
  final double? overallRating;
  final String? agreedSalaryUnit;
  final String? agreedStartDate;
  /// Feedback the patient/family wrote about this caregiver / the caregiver wrote about them.
  final FeedbackModel? myFeedback;
  final FeedbackModel? theirFeedback;
  /// Every entry/change of the agreed salary and start date, oldest first.
  final List<AgreementChange> agreementHistory;
  final String updatedAt;

  const JobApplicationModel({
    required this.id,
    required this.jobId,
    required this.profileId,
    required this.status,
    this.decidedBy,
    this.decidedByName,
    required this.fullName,
    required this.phone,
    this.appliedAt,
    this.acceptedAt,
    this.rejectedAt,
    this.completedAt,
    this.reappliedAt,
    this.declineReason,
    this.closeReason,
    this.agreedSalary,
    this.agreedSalaryUnit,
    this.agreedStartDate,
    this.myFeedback,
    this.theirFeedback,
    this.agreementHistory = const [],
    this.overallRating,
    required this.updatedAt,
  });

  factory JobApplicationModel.fromJson(Map<String, dynamic> json) => JobApplicationModel(
        id: json['id'] as String,
        jobId: json['job_id'] as String,
        profileId: json['profile_id'] as String,
        status: json['status'] as String,
        decidedBy: json['decided_by'] as String?,
        decidedByName: json['decided_by_name'] as String?,
        fullName: json['full_name'] as String,
        phone: json['phone'] as String,
        appliedAt: json['applied_at'] as String?,
        acceptedAt: json['accepted_at'] as String?,
        rejectedAt: json['rejected_at'] as String?,
        completedAt: json['completed_at'] as String?,
        reappliedAt: json['reapplied_at'] as String?,
        declineReason: json['decline_reason'] as String?,
        closeReason: json['close_reason'] as String?,
        agreedSalary: (json['agreed_salary'] as num?)?.toInt(),
        agreedSalaryUnit: json['agreed_salary_unit'] as String?,
        agreedStartDate: json['agreed_start_date'] as String?,
        myFeedback: FeedbackModel.tryParse(json['my_feedback']),
        theirFeedback: FeedbackModel.tryParse(json['their_feedback']),
        agreementHistory: parseAgreementHistory(json['agreement_history']),
        overallRating: (json['overall_rating'] as num?)?.toDouble(),
        updatedAt: json['updated_at'] as String,
      );
}

/// "10:30" / "10:30:00" -> "10:30 AM"; null when it is not a time.
String? formatClockTime(String? hhmm) {
  if (hhmm == null || hhmm.length < 5) return null;
  final h = int.tryParse(hhmm.substring(0, 2));
  final m = int.tryParse(hhmm.substring(3, 5));
  if (h == null || m == null) return null;
  final hour12 = h % 12 == 0 ? 12 : h % 12;
  return '$hour12:${m.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
}

/// The display name of a duty type; an ad-hoc one also says how long and from when.
String dutyTypeLabel(String dutyType, {int? adhocHours, String? startTime}) {
  if (dutyType != DutyType.adhoc) return DutyType.displayNames[dutyType] ?? dutyType;
  final time = formatClockTime(startTime);
  final length = adhocHours == null ? null : '$adhocHours ${adhocHours == 1 ? 'Hr' : 'Hrs'}';
  return [
    'AdHoc',
    if (length != null || time != null) [if (length != null) length, if (time != null) 'from $time'].join(' '),
  ].join(' · ');
}
