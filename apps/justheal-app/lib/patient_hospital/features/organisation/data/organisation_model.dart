/// Mirrors GET /organisation/me.
class OrganisationModel {
  final String userId;
  /// Human-friendly sequential id, e.g. 500 — display as "ORG-500" via
  /// organisationDisplayId().
  final int? orgNumber;
  final String organisationName;
  final String contactPersonName;
  final String organisationType;
  final String city;
  // Nullable — RegisterOrganisationDto.area is optional at registration, so
  // a real account can have no area set.
  final String? area;
  final String phone;
  final bool isJobPostingBlocked;
  /// Whether the registration / licence / proof document has been uploaded (older accounts: false).
  final bool hasRegistrationDocument;

  const OrganisationModel({
    required this.userId,
    this.orgNumber,
    required this.organisationName,
    required this.contactPersonName,
    required this.organisationType,
    required this.city,
    this.area,
    required this.phone,
    required this.isJobPostingBlocked,
    this.hasRegistrationDocument = false,
  });

  factory OrganisationModel.fromJson(Map<String, dynamic> json) => OrganisationModel(
        userId: json['user_id'] as String,
        orgNumber: json['org_number'] as int?,
        organisationName: json['organisation_name'] as String,
        contactPersonName: json['contact_person_name'] as String,
        organisationType: json['organisation_type'] as String,
        city: json['city'] as String,
        area: json['area'] as String?,
        phone: json['phone'] as String,
        isJobPostingBlocked: json['is_job_posting_blocked'] as bool,
        hasRegistrationDocument: json['has_registration_document'] as bool? ?? false,
      );
}
