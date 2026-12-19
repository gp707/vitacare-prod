import 'package:dio/dio.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import '../../../core/network/api_exception.dart';

class AdminOrganisationRequirement {
  final String id;
  final int requirementNumber;
  final String postedBy;
  final String typeOfNurse;
  /// Free text elaboration, only ever non-null when [typeOfNurse] is
  /// 'others' — org-owned, admin never sets this, only ever sees/forwards
  /// it unchanged on approve/edit.
  final String? typeOfNurseOther;
  final bool accommodationProvided;
  final bool foodProvided;
  final String? specialSkills;
  /// Org-set at creation, 1-49, defaults to 1 — how many caregivers this
  /// one requirement is looking to fill. Org-owned, same as above.
  final int numberOfVacancies;
  /// Org-set at creation. Null = no preference. Org-owned, same as above.
  final String? preferredGender;
  /// Org-set, optional. Org-owned, same as above.
  final String? experienceRequired;
  /// Org-set, optional. Org-owned, same as above.
  final String? employmentType;
  /// The salary range the organisation gave (per day / per month), if any.
  final int? salaryMin;
  final int? salaryMax;
  final String? salaryUnit;
  final String status;
  final String? rejectionReason;
  final String postedAt;
  final String? organisationName;
  final String? organisationType;
  final String? city;
  final String? area;
  /// The org's own contact person name (users.full_name) and phone —
  /// present on both the list and detail responses, mirrors
  /// AdminJobModel's posted_by_name/posted_by_phone for an individual-
  /// posted job.
  final String? contactPersonName;
  final String? organisationPhone;

  /// The organisation's internal note (list endpoint only).
  final String? notes;
  /// List responses only: applicant tally with who rejected.
  final ApplicantSummary? applicantSummary;

  const AdminOrganisationRequirement({
    required this.id,
    required this.requirementNumber,
    required this.postedBy,
    required this.typeOfNurse,
    this.typeOfNurseOther,
    required this.accommodationProvided,
    required this.foodProvided,
    this.specialSkills,
    required this.numberOfVacancies,
    this.preferredGender,
    this.experienceRequired,
    this.employmentType,
    this.salaryMin,
    this.salaryMax,
    this.salaryUnit,
    required this.status,
    this.rejectionReason,
    required this.postedAt,
    this.organisationName,
    this.organisationType,
    this.city,
    this.area,
    this.contactPersonName,
    this.organisationPhone,
    this.notes,
    this.applicantSummary,
  });

  factory AdminOrganisationRequirement.fromJson(Map<String, dynamic> json) =>
      AdminOrganisationRequirement(
        id: json['id'] as String,
        requirementNumber: json['requirement_number'] as int,
        postedBy: json['posted_by'] as String,
        typeOfNurse: json['type_of_nurse'] as String,
        typeOfNurseOther: json['type_of_nurse_other'] as String?,
        accommodationProvided: json['accommodation_provided'] as bool,
        foodProvided: json['food_provided'] as bool,
        specialSkills: json['special_skills'] as String?,
        numberOfVacancies: json['number_of_vacancies'] as int,
        preferredGender: json['preferred_gender'] as String?,
        experienceRequired: json['experience_required'] as String?,
        employmentType: json['employment_type'] as String?,
        salaryMin: json['salary_min'] as int?,
        salaryMax: json['salary_max'] as int?,
        salaryUnit: json['salary_unit'] as String?,
        status: json['status'] as String,
        rejectionReason: json['rejection_reason'] as String?,
        postedAt: json['posted_at'] as String,
        organisationName: json['organisation_name'] as String?,
        organisationType: json['organisation_type'] as String?,
        city: json['city'] as String?,
        area: json['area'] as String?,
        contactPersonName: json['contact_person_name'] as String?,
        organisationPhone: json['organisation_phone'] as String?,
        notes: json['notes'] as String?,
        applicantSummary: json['applicant_summary'] == null
            ? null
            : ApplicantSummary.fromJson(json['applicant_summary'] as Map<String, dynamic>),
      );
}

/// Mirrors AdminJobsRepository's shape for the pieces that apply here —
/// admin never *creates* an organisation requirement (the org posts its
/// own), only approves/edits/rejects and decides on applicants.
/// All fields optional/null = no filter applied for that field. `postedBy`
/// is a specific organisation's user id — used by the merged Jobs screen's
/// "View Jobs" redirect from a single Rehab/Hospitals row, not surfaced as
/// its own dropdown (unlike jobs' Job Poster picker).
class OrganisationRequirementListFilters {
  final String? status;
  final String? postedBy;
  final String? organisationType;
  final String? city;
  final String? search;

  /// Leaves closed requirements out; the server ignores it when [status] is given.
  final bool excludeClosed;

  const OrganisationRequirementListFilters({
    this.status,
    this.excludeClosed = false,
    this.postedBy,
    this.organisationType,
    this.city,
    this.search,
  });

  Map<String, dynamic> toQueryParameters() => {
        'limit': 100,
        if (status != null) 'status': status,
        if (excludeClosed) 'exclude_closed': true,
        if (postedBy != null) 'posted_by': postedBy,
        if (organisationType != null) 'organisation_type': organisationType,
        if (city != null) 'city': city,
        if (search != null && search!.isNotEmpty) 'search': search,
      };
}

class AdminOrganisationRequirementsRepository {
  final Dio _dio;

  AdminOrganisationRequirementsRepository(this._dio);

  Future<List<AdminOrganisationRequirement>> list({
    OrganisationRequirementListFilters filters =
        const OrganisationRequirementListFilters(),
  }) async {
    try {
      final res = await _dio.get(
        '/admin/organisation-requirements',
        queryParameters: filters.toQueryParameters(),
      );
      final items = res.data['data'] as List;
      return items
          .map((item) => AdminOrganisationRequirement.fromJson(
              item as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Applications here are organisation_requirement_applications rows
  /// (requirement_id, not job_id) — OrganisationRequirementApplicationModel
  /// is the correctly-shaped model for this, NOT JobApplicationModel.
  Future<
      (
        AdminOrganisationRequirement,
        List<OrganisationRequirementApplicationModel>
      )> getDetail(String id) async {
    try {
      final res = await _dio.get('/admin/organisation-requirements/$id');
      final data = res.data['data'] as Map<String, dynamic>;
      final requirement = AdminOrganisationRequirement.fromJson(data);
      final applications = (data['applications'] as List)
          .map((item) => OrganisationRequirementApplicationModel.fromJson(
              item as Map<String, dynamic>))
          .toList();
      return (requirement, applications);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Admin can edit any org-owned field, always called with the full
  /// current form state from EditRequirementDialog (never a bare/partial
  /// call) — [typeOfNurseOther]/[specialSkills]/[preferredGender] are sent
  /// explicitly as `null` when cleared, not omitted, since the backend's
  /// merge treats an omitted key as "leave unchanged" but an explicit
  /// `null` as "clear it". Saving from pending_review (or a previously-
  /// closed requirement) also activates it; saving an already-active one
  /// just persists the field changes.
  Future<void> edit(
    String id, {
    required String typeOfNurse,
    String? typeOfNurseOther,
    required bool accommodationProvided,
    required bool foodProvided,
    String? specialSkills,
    required int numberOfVacancies,
    String? preferredGender,
    String? experienceRequired,
    String? employmentType,
  }) async {
    try {
      await _dio.patch(
        '/admin/organisation-requirements/$id',
        data: {
          'type_of_nurse': typeOfNurse,
          'type_of_nurse_other': typeOfNurseOther,
          'accommodation_provided': accommodationProvided,
          'food_provided': foodProvided,
          'special_skills': specialSkills,
          'number_of_vacancies': numberOfVacancies,
          'preferred_gender': preferredGender,
          'experience_required': experienceRequired,
          'employment_type': employmentType,
        },
      );
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Approve with an empty PATCH — what a read-only admin uses, since the API
  /// refuses any request that carries fields from that role. The server treats
  /// a bare body as a pure approve (pending_review/closed -> active).
  Future<void> approveWithoutChanges(String id) async {
    try {
      await _dio.patch('/admin/organisation-requirements/$id', data: <String, dynamic>{});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// One-click approve — there's no dedicated backend approve endpoint for
  /// organisation requirements (unlike admin-posted jobs' own
  /// PATCH /admin/jobs/:id/approve); per CLAUDE.md, the existing edit
  /// endpoint already treats any save from pending_review (or closed) as
  /// an activation, with a bare/unchanged body being a valid "pure
  /// approve". This just calls [edit] with every field taken as-is from
  /// [requirement] — a real PATCH, but with zero actual field changes, so
  /// the only effect is the status transition.
  Future<void> approve(AdminOrganisationRequirement requirement) => edit(
        requirement.id,
        typeOfNurse: requirement.typeOfNurse,
        typeOfNurseOther: requirement.typeOfNurseOther,
        accommodationProvided: requirement.accommodationProvided,
        foodProvided: requirement.foodProvided,
        specialSkills: requirement.specialSkills,
        numberOfVacancies: requirement.numberOfVacancies,
        preferredGender: requirement.preferredGender,
        experienceRequired: requirement.experienceRequired,
        employmentType: requirement.employmentType,
      );

  Future<void> moveToPendingReview(String id) async {
    try {
      await _dio.patch('/admin/organisation-requirements/$id/pending-review');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> remind(String id) async {
    try {
      await _dio.post('/admin/organisation-requirements/$id/remind');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> close(String id) async {
    try {
      await _dio.patch('/admin/organisation-requirements/$id/close');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> reopen(String id) async {
    try {
      await _dio.patch('/admin/organisation-requirements/$id/reopen');
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> reject(String id, String reason) async {
    try {
      await _dio.patch('/admin/organisation-requirements/$id/reject',
          data: {'reason': reason});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> decideApplication(
      String requirementId, String applicationId, String status) async {
    try {
      await _dio.patch(
        '/admin/organisation-requirements/$requirementId/applications/$applicationId',
        data: {'status': status},
      );
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
