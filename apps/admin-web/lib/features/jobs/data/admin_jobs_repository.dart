import 'package:dio/dio.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import '../../../core/network/api_exception.dart';

/// Only [age]/[gender]/[weightKg] are hard-required — every other field is
/// optional and, if left unselected, is defaulted server-side to a real,
/// explicit value (see CARE_RECEIVER_DEFAULTS in the backend's
/// jobs.service.ts) so the persisted value is never silently null/empty.
class CareReceiverInput {
  final String patientName;
  final int age;
  final String gender;
  final int weightKg;
  final String? feedingType;
  final bool hasMedicalCondition;
  final List<String>? medicalConditions;
  final String? medicalConditionOther;
  final List<String> toiletAssistance;
  final String? toiletAssistanceOther;
  final bool requiresVitalMonitoring;
  final List<String>? vitalMonitoringTypes;

  const CareReceiverInput({
    required this.patientName,
    required this.age,
    required this.gender,
    required this.weightKg,
    this.feedingType,
    required this.hasMedicalCondition,
    this.medicalConditions,
    this.medicalConditionOther,
    required this.toiletAssistance,
    this.toiletAssistanceOther,
    required this.requiresVitalMonitoring,
    this.vitalMonitoringTypes,
  });

  Map<String, dynamic> toJson() => {
        'patient_name': patientName,
        'age': age,
        'gender': gender,
        'weight_kg': weightKg,
        if (feedingType != null) 'feeding_type': feedingType,
        'has_medical_condition': hasMedicalCondition,
        if (medicalConditions != null) 'medical_conditions': medicalConditions,
        if (medicalConditionOther != null && medicalConditionOther!.isNotEmpty)
          'medical_condition_other': medicalConditionOther,
        'toilet_assistance': toiletAssistance,
        if (toiletAssistanceOther != null && toiletAssistanceOther!.isNotEmpty)
          'toilet_assistance_other': toiletAssistanceOther,
        'requires_vital_monitoring': requiresVitalMonitoring,
        if (vitalMonitoringTypes != null)
          'vital_monitoring_types': vitalMonitoringTypes,
      };
}

/// All fields optional/null = no filter applied for that field. `postedBy`
/// is a user id (from [JobPosterOption.id]/the poster dropdown), not a name.
/// `postedByRole` is one level up — filters to every job posted by any user
/// of that role (e.g. 'individual' for the merged Jobs screen's "Patients"
/// poster-type filter), not a specific person.
class JobListFilters {
  final String? postedBy;
  final String? postedByRole;
  final String? city;
  final String? gender;
  final String? dutyType;
  final String? status;
  final String? language;
  final String? search;
  /// Finds jobs posted more than this many days ago — e.g. ones that have
  /// fallen out of their caregiver-facing apply-by urgency window
  /// (Validation.applyByWindowDays) and may need manual attention.
  /// Orthogonal to [status], same as every other filter here.
  final int? postedMoreThanDaysAgo;

  /// Leaves closed jobs out; the server ignores it when [status] is given.
  final bool excludeClosed;

  const JobListFilters({
    this.postedBy,
    this.postedByRole,
    this.city,
    this.gender,
    this.dutyType,
    this.status,
    this.language,
    this.search,
    this.postedMoreThanDaysAgo,
    this.excludeClosed = false,
  });

  Map<String, dynamic> toQueryParameters() => {
        'limit': 100,
        if (postedBy != null) 'posted_by': postedBy,
        if (postedByRole != null) 'posted_by_role': postedByRole,
        if (city != null) 'city': city,
        if (gender != null) 'gender': gender,
        if (dutyType != null) 'duty_type': dutyType,
        if (status != null) 'status': status,
        if (excludeClosed) 'exclude_closed': true,
        if (language != null) 'language': language,
        if (search != null && search!.isNotEmpty) 'search': search,
        if (postedMoreThanDaysAgo != null) 'posted_more_than_days_ago': postedMoreThanDaysAgo,
      };
}

/// An admin who has posted at least one job — powers the "Job Poster" filter
/// dropdown. Shown as name + phone since names can collide.
class JobPosterOption {
  final String id;
  final String fullName;
  final String phone;

  const JobPosterOption(
      {required this.id, required this.fullName, required this.phone});

  factory JobPosterOption.fromJson(Map<String, dynamic> json) =>
      JobPosterOption(
        id: json['id'] as String,
        fullName: json['full_name'] as String,
        phone: json['phone'] as String,
      );
}

/// One row selected for bulk delete — [type] says which table/delete-path
/// it takes server-side, since the merged Jobs screen shows rows from two
/// entirely separate tables (jobs vs organisation_requirements).
class BulkDeleteItem {
  final String id;
  final String type;

  const BulkDeleteItem({required this.id, required this.type});

  Map<String, dynamic> toJson() => {'id': id, 'type': type};
}

class BulkDeleteResult {
  final int jobsDeleted;
  final int requirementsDeleted;
  final int applicationsDeleted;

  const BulkDeleteResult({
    required this.jobsDeleted,
    required this.requirementsDeleted,
    required this.applicationsDeleted,
  });

  factory BulkDeleteResult.fromJson(Map<String, dynamic> json) => BulkDeleteResult(
        jobsDeleted: json['jobs_deleted'] as int,
        requirementsDeleted: json['requirements_deleted'] as int,
        applicationsDeleted: json['applications_deleted'] as int,
      );
}

class AdminJobsRepository {
  final Dio _dio;

  AdminJobsRepository(this._dio);

  Future<List<JobModel>> list(
      {JobListFilters filters = const JobListFilters()}) async {
    try {
      final res = await _dio.get('/admin/jobs',
          queryParameters: filters.toQueryParameters());
      final items = res.data['data'] as List;
      return items
          .map((item) => JobModel.fromJson(item as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<List<JobPosterOption>> listPosters() async {
    try {
      final res = await _dio.get('/admin/jobs/posters');
      final items = res.data['data'] as List;
      return items
          .map((item) => JobPosterOption.fromJson(item as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<(JobModel, List<JobApplicationModel>)> getDetail(String jobId) async {
    try {
      final res = await _dio.get('/admin/jobs/$jobId');
      final data = res.data['data'] as Map<String, dynamic>;
      final job = JobModel.fromJson(data);
      final applications = (data['applications'] as List)
          .map((item) =>
              JobApplicationModel.fromJson(item as Map<String, dynamic>))
          .toList();
      return (job, applications);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Super-admin-only permanent delete — [items] can mix both row types
  /// the merged Jobs screen shows (jobs and organisation_requirements),
  /// since a single selection spans both. Cascades server-side to each
  /// item's applications (and, for a job, its care_receiver) — see
  /// AdminBulkDeleteService. [confirm] must be the literal string
  /// 'DELETE', matching admin-web's own type-to-confirm dialog gate.
  Future<BulkDeleteResult> bulkDelete(List<BulkDeleteItem> items) async {
    try {
      final res = await _dio.post('/admin/jobs/bulk-delete', data: {
        'items': items.map((item) => item.toJson()).toList(),
        'confirm': 'DELETE',
      });
      return BulkDeleteResult.fromJson(res.data['data'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Map<String, dynamic> _jobPayload({
    required CareReceiverInput careReceiver,
    required String city,
    String? area,
    String? description,
    required String dutyType,
    required String frequencyOfCare,
    String? startDate,
    required List<String> languages,
    required String salaryAmount,
    String? preferredGender,
    String? preferredReligion,
    required String careDuration,
  }) =>
      {
        'care_receiver': careReceiver.toJson(),
        'city': city,
        if (area != null && area.isNotEmpty) 'area': area,
        if (description != null && description.isNotEmpty)
          'description': description,
        'duty_type': dutyType,
        'frequency_of_care': frequencyOfCare,
        if (startDate != null) 'start_date': startDate,
        'languages': languages,
        'salary_amount': salaryAmount,
        if (preferredGender != null) 'preferred_gender': preferredGender,
        if (preferredReligion != null) 'preferred_religion': preferredReligion,
        'care_duration': careDuration,
      };

  Future<void> create({
    required CareReceiverInput careReceiver,
    required String city,
    String? area,
    String? description,
    required String dutyType,
    required String frequencyOfCare,
    String? startDate,
    required List<String> languages,
    required String salaryAmount,
    String? preferredGender,
    String? preferredReligion,
    required String careDuration,
  }) async {
    try {
      await _dio.post(
        '/admin/jobs',
        data: _jobPayload(
          careReceiver: careReceiver,
          city: city,
          area: area,
          description: description,
          dutyType: dutyType,
          frequencyOfCare: frequencyOfCare,
          startDate: startDate,
          languages: languages,
          salaryAmount: salaryAmount,
          preferredGender: preferredGender,
          preferredReligion: preferredReligion,
          careDuration: careDuration,
        ),
      );
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Full edit of an existing job (and its care receiver), same job id and
  /// application history. If the job was `closed`, the backend also reposts
  /// it (status flips back to `active`, "New Job" push re-broadcasts).
  Future<void> update(
    String jobId, {
    required CareReceiverInput careReceiver,
    required String city,
    String? area,
    String? description,
    required String dutyType,
    required String frequencyOfCare,
    String? startDate,
    required List<String> languages,
    required String salaryAmount,
    String? preferredGender,
    String? preferredReligion,
    required String careDuration,
  }) async {
    try {
      await _dio.patch(
        '/admin/jobs/$jobId',
        data: _jobPayload(
          careReceiver: careReceiver,
          city: city,
          area: area,
          description: description,
          dutyType: dutyType,
          frequencyOfCare: frequencyOfCare,
          startDate: startDate,
          languages: languages,
          salaryAmount: salaryAmount,
          preferredGender: preferredGender,
          preferredReligion: preferredReligion,
          careDuration: careDuration,
        ),
      );
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Admin-only personal/internal note about this job.
  Future<void> upsertNotes(String jobId, String? notes) async {
    try {
      await _dio.post('/admin/jobs/$jobId/notes', data: {'notes': notes});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> close(String jobId) async {
    try {
      await _dio.patch('/admin/jobs/$jobId/close');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> reopen(String jobId) async {
    try {
      await _dio.patch('/admin/jobs/$jobId/reopen');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> remind(String jobId) async {
    try {
      await _dio.post('/admin/jobs/$jobId/remind');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Only valid from pending_review — approves a NurseNow individual's
  /// requirement as-is, no edit required. Same legitimacy-review
  /// activation as saving an unchanged edit from pending_review, just a
  /// direct one-click action.
  Future<void> approve(String jobId) async {
    try {
      await _dio.patch('/admin/jobs/$jobId/approve');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Valid from any status except pending_review itself — hides the job from
  /// caregivers until it is approved again.
  Future<void> moveToPendingReview(String jobId) async {
    try {
      await _dio.patch('/admin/jobs/$jobId/pending-review');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Only valid from pending_review — declines a NurseNow individual's
  /// requirement, which never goes live. [reason] is shown to the
  /// individual on their own requirement view.
  Future<void> reject(String jobId, String reason) async {
    try {
      await _dio.patch('/admin/jobs/$jobId/reject', data: {'reason': reason});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Admin decision on a specific applicant — 'accepted' closes the job and
  /// assigns the caregiver; 'rejected' on a previously-accepted application
  /// reopens the job and un-assigns the caregiver; 'rejected' on a still-
  /// applied application just declines it.
  Future<void> decideApplication(
      String jobId, String applicationId, String status) async {
    try {
      await _dio.patch('/admin/jobs/$jobId/applications/$applicationId',
          data: {'status': status});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
