import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import '../../../core/network/api_exception.dart';
import 'organisation_model.dart';

/// An organisation may post many simultaneous requirements — no
/// one-live-at-a-time limit like Individual. See "NurseNow" in CLAUDE.md.
class OrganisationRepository {
  final Dio _dio;

  OrganisationRepository(this._dio);

  Future<OrganisationModel> getMe() async {
    try {
      final res = await _dio.get(ApiRoutes.organisationMe);
      return OrganisationModel.fromJson(res.data['data'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Registration / licence / proof document (photo, image or PDF) — uploaded right after registering.
  Future<void> uploadRegistrationDocument(Uint8List bytes, String filename) async {
    try {
      final formData = FormData.fromMap({'file': MultipartFile.fromBytes(bytes, filename: filename)});
      await _dio.post(ApiRoutes.organisationRegistrationDocument, data: formData);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// The "exclusive" org posting form — no About Patient, no city/area/
  /// duty_type (inherited from the org's own registered location). Admin
  /// never sets anything on this requirement at all — approval is a pure
  /// approve/reject click, no frequency_of_care/salary_amount/schedule.
  Future<OrganisationRequirementModel> createRequirement({
    required String typeOfNurse,
    String? typeOfNurseOther,
    required bool accommodationProvided,
    required bool foodProvided,
    String? specialSkills,
    int? numberOfVacancies,
    String? preferredGender,
    String? experienceRequired,
    String? employmentType,
    int? salaryMin,
    int? salaryMax,
    String? salaryUnit,
  }) async {
    try {
      final res = await _dio.post(ApiRoutes.organisationRequirements, data: {
        'type_of_nurse': typeOfNurse,
        if (typeOfNurseOther != null && typeOfNurseOther.isNotEmpty) 'type_of_nurse_other': typeOfNurseOther,
        'accommodation_provided': accommodationProvided,
        'food_provided': foodProvided,
        if (specialSkills != null && specialSkills.isNotEmpty) 'special_skills': specialSkills,
        if (numberOfVacancies != null) 'number_of_vacancies': numberOfVacancies,
        if (preferredGender != null) 'preferred_gender': preferredGender,
        if (experienceRequired != null) 'experience_required': experienceRequired,
        if (employmentType != null) 'employment_type': employmentType,
        if (salaryMin != null && salaryMax != null && salaryUnit != null) ...{
          'salary_min': salaryMin,
          'salary_max': salaryMax,
          'salary_unit': salaryUnit,
        },
      });
      return OrganisationRequirementModel.fromJson(res.data['data'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Sets or changes the salary range — allowed at any time, even once caregivers have applied
  /// (the rest of the requirement is locked then).
  Future<OrganisationRequirementModel> setSalaryRange(
    String requirementId, {
    required int salaryMin,
    required int salaryMax,
    required String salaryUnit,
  }) async {
    try {
      final res = await _dio.put(ApiRoutes.organisationRequirementSalaryRange(requirementId), data: {
        'salary_min': salaryMin,
        'salary_max': salaryMax,
        'salary_unit': salaryUnit,
      });
      return OrganisationRequirementModel.fromJson(res.data['data'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// The final salary and start date agreed with an accepted caregiver (the caregiver is told).
  Future<void> setAgreement(
    String requirementId,
    String applicationId, {
    required int salary,
    required String salaryUnit,
    required String startDate,
  }) async {
    try {
      await _dio.put(ApiRoutes.organisationRequirementApplicationAgreement(requirementId, applicationId), data: {
        'agreed_salary': salary,
        'agreed_salary_unit': salaryUnit,
        'agreed_start_date': startDate,
      });
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Edits any org-owned field of the org's own requirement in place — no
  /// status change, no admin re-review required. Mirrors
  /// IndividualRepository.editRequirement.
  Future<OrganisationRequirementModel> editRequirement(
    String requirementId, {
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
      final res = await _dio.patch(ApiRoutes.organisationRequirement(requirementId), data: {
        'type_of_nurse': typeOfNurse,
        if (typeOfNurseOther != null && typeOfNurseOther.isNotEmpty) 'type_of_nurse_other': typeOfNurseOther,
        'accommodation_provided': accommodationProvided,
        'food_provided': foodProvided,
        if (specialSkills != null && specialSkills.isNotEmpty) 'special_skills': specialSkills,
        'number_of_vacancies': numberOfVacancies,
        if (preferredGender != null) 'preferred_gender': preferredGender,
        if (experienceRequired != null) 'experience_required': experienceRequired,
        if (employmentType != null) 'employment_type': employmentType,
      });
      return OrganisationRequirementModel.fromJson(res.data['data'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Cancels the org's own requirement — allowed at any point in its
  /// lifecycle. Mirrors IndividualRepository.cancelRequirement.
  Future<void> cancelRequirement(String requirementId) async {
    try {
      await _dio.post(ApiRoutes.organisationRequirementCancel(requirementId));
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Brings a requirement the org previously cancelled back to active — no
  /// admin re-review needed (only valid from a cancelled requirement,
  /// JOB_017 otherwise).
  Future<OrganisationRequirementModel> reactivateRequirement(String requirementId) async {
    try {
      final res = await _dio.post(ApiRoutes.organisationRequirementReactivate(requirementId));
      return OrganisationRequirementModel.fromJson(res.data['data'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Full requirement history — an org can have many simultaneously, so
  /// unlike Individual this realistically returns more than one/zero.
  Future<List<OrganisationRequirementModel>> listMyRequirements() async {
    try {
      final res = await _dio.get(ApiRoutes.organisationRequirements);
      final items = res.data['data'] as List;
      return items.map((item) => OrganisationRequirementModel.fromJson(item as Map<String, dynamic>)).toList();
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<List<OrganisationRequirementApplicationModel>> listApplications(String requirementId) async {
    try {
      final res = await _dio.get(ApiRoutes.organisationRequirementApplications(requirementId));
      final items = res.data['data'] as List;
      return items
          .map((item) => OrganisationRequirementApplicationModel.fromJson(item as Map<String, dynamic>))
          .toList();
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Full profile of one applicant — same trimmed shape as Individual's
  /// equivalent (see IndividualRepository.getApplicantProfile). Since
  /// Organisation's review is a free list, this can be called for any/
  /// every applicant, not just the one candidate currently under review.
  Future<CaregiverProfileModel> getApplicantProfile(String requirementId, String applicationId) async {
    try {
      final res = await _dio.get(ApiRoutes.organisationRequirementApplicantProfile(requirementId, applicationId));
      return CaregiverProfileModel.fromJson(res.data['data'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// [status] is 'accepted' or 'rejected' — has the exact same effect as
  /// admin deciding on it. Unlike admin's own reject flow, rejecting here
  /// requires a [reason] (JOB_012, server-side backstop) — mirrors
  /// IndividualRepository.decideApplication.
  Future<void> decideApplication(String requirementId, String applicationId, String status, {String? reason}) async {
    try {
      await _dio.patch(
        ApiRoutes.organisationRequirementApplicationDecide(requirementId, applicationId),
        data: {
          'status': status,
          if (reason != null) 'reason': reason,
        },
      );
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Self-service edit of every org-owned profile field (contact person
  /// name, organisation name, type, city, area) — previously only admin
  /// could change these. Any field left null is left untouched server-side.
  Future<void> updateProfile({
    String? fullName,
    String? organisationName,
    String? organisationType,
    String? city,
    String? area,
  }) async {
    try {
      await _dio.patch(ApiRoutes.organisationProfile, data: {
        if (fullName != null) 'full_name': fullName,
        if (organisationName != null) 'organisation_name': organisationName,
        if (organisationType != null) 'organisation_type': organisationType,
        if (city != null) 'city': city,
        if (area != null) 'area': area,
      });
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> updatePhone(String phone) async {
    try {
      await _dio.patch(ApiRoutes.organisationProfilePhone, data: {'phone': phone});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> updateCode(String code) async {
    try {
      await _dio.patch(ApiRoutes.organisationProfileCode, data: {'code': code});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Irreversible — re-enters the PIN as a re-auth step before the backend
  /// anonymizes and deactivates the account (see CLAUDE.md's "Account
  /// Deletion" section). Throws AUTH_008 via [ApiException] on a wrong PIN.
  Future<void> deleteAccount(String code) async {
    try {
      await _dio.delete(ApiRoutes.organisationAccount, data: {'code': code});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> updateFcmToken(String token) async {
    try {
      await _dio.put(ApiRoutes.organisationProfileFcmToken, data: {'token': token});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Called on logout so this device stops receiving this account's pushes.
  Future<void> removeFcmToken(String token) async {
    try {
      await _dio.delete(ApiRoutes.organisationProfileFcmToken, data: {'token': token});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
