import 'package:vitacare_shared/vitacare_shared.dart' show City, DutyType, organisationDisplayId, patientDisplayId;

export 'package:vitacare_shared/vitacare_shared.dart' show PaginationMeta;

/// One job / organisation requirement a caregiver is currently accepted onto (list endpoint, only
/// for an `assigned` caregiver).
class CaregiverAssignment {
  final bool isRequirement;
  final String jobId;
  /// ADMIN-JOB-n / PAT-JOB-n / ORG-JOB-n.
  final String label;
  /// The poster's account (user) id, to open that account in the Patients/Family or Rehab/Hospitals list.
  final String? posterId;
  final String? posterName;
  final String? posterRole;
  final int? posterNumber;
  final String? city;
  final String? shift;
  final String? acceptedAt;

  const CaregiverAssignment({
    required this.isRequirement,
    required this.jobId,
    required this.label,
    this.posterId,
    this.posterName,
    this.posterRole,
    this.posterNumber,
    this.city,
    this.shift,
    this.acceptedAt,
  });

  /// PAT-/ORG- id of the poster ("-" for an admin-posted job).
  String? get posterDisplayLabel => switch (posterRole) {
        'individual' => patientDisplayId(posterNumber),
        'organisation' => organisationDisplayId(posterNumber),
        _ => null,
      };

  /// "Hansa · PAT-625" — who she is assigned to (a patient/family or an organisation); an admin-posted job has no
  /// such account, so it reads "Admin-posted job (ADMIN-JOB-n)".
  String get assignedToLine {
    final id = posterDisplayLabel;
    if (posterName == null && id == null) return 'Admin-posted job ($label)';
    return [if (posterName != null) posterName!, if (id != null) id].join(' · ');
  }

  bool get hasAccount => posterId != null && (posterRole == 'individual' || posterRole == 'organisation');

  /// One line for the hover card / list: "PAT-JOB-539 · Hansa PAT-625 · Bangalore · 24Hrs - Live In".
  String get summaryLine => [
        label,
        if (posterName != null) '$posterName ${posterDisplayLabel ?? ''}'.trim(),
        if (city != null) City.displayNames[city] ?? city!,
        if (shift != null) DutyType.displayNames[shift] ?? shift!,
      ].join(' · ');

  factory CaregiverAssignment.fromJson(Map<String, dynamic> json) => CaregiverAssignment(
        isRequirement: json['kind'] == 'organisation_requirement',
        jobId: json['job_id'] as String,
        label: json['label'] as String,
        posterId: json['poster_id'] as String?,
        posterName: json['poster_name'] as String?,
        posterRole: json['poster_role'] as String?,
        posterNumber: (json['poster_number'] as num?)?.toInt(),
        city: json['city'] as String?,
        shift: json['shift'] as String?,
        acceptedAt: json['accepted_at'] as String?,
      );
}

class AdminCaregiverListItem {
  final String userId;
  final String profileId;
  final int? caregiverNumber;
  final String fullName;
  final String phone;
  final String gender;
  final int age;
  final String? highestQualification;
  final String verificationStatus;
  final String createdAt;

  /// When an admin first/last approved them; set means they were approved before.
  final String? verifiedAt;

  /// When an admin last rejected them (cleared on approval); set while pending_call = resubmitted.
  final String? rejectedAt;

  /// Admin's internal note (list endpoint only).
  final String? notes;

  /// What an `assigned` caregiver is currently accepted onto. null = the server did not say (an API
  /// that predates this field): nothing may be claimed about it. An empty list means the server said
  /// there is nothing (also the value for every caregiver who is not `assigned`).
  final List<CaregiverAssignment>? assignments;

  const AdminCaregiverListItem({
    required this.userId,
    required this.profileId,
    this.caregiverNumber,
    required this.fullName,
    required this.phone,
    required this.gender,
    required this.age,
    this.highestQualification,
    required this.verificationStatus,
    required this.createdAt,
    this.verifiedAt,
    this.rejectedAt,
    this.notes,
    this.assignments,
  });

  /// Hover text for the Status cell of an assigned caregiver.
  String get assignmentHoverText {
    final list = assignments;
    // Not sent by the server: say nothing about jobs, just offer the profile.
    if (list == null) return 'Assigned\nClick to open the profile';
    if (list.isEmpty) {
      return 'Marked as assigned, but not accepted onto any job or requirement right now.\nClick to open the profile';
    }
    // One caregiver can hold several in parallel: list each patient (or organisation) by name and id.
    final withAccount = list.any((a) => a.hasAccount);
    return [
      list.length == 1 ? 'Assigned to:' : 'Assigned to ${list.length} (in parallel):',
      for (final a in list) '• ${a.assignedToLine}',
      withAccount ? 'Click to see them' : 'Click to open the job',
    ].join('\n');
  }

  factory AdminCaregiverListItem.fromJson(Map<String, dynamic> json) =>
      AdminCaregiverListItem(
        userId: json['user_id'] as String,
        profileId: json['profile_id'] as String,
        caregiverNumber: json['caregiver_number'] as int?,
        fullName: json['full_name'] as String,
        phone: json['phone'] as String,
        gender: json['gender'] as String,
        age: json['age'] as int,
        highestQualification: json['highest_qualification'] as String?,
        verificationStatus: json['verification_status'] as String,
        createdAt: json['created_at'] as String,
        verifiedAt: json['verified_at'] as String?,
        rejectedAt: json['rejected_at'] as String?,
        notes: json['notes'] as String?,
        assignments: json['assignments'] is List
            ? (json['assignments'] as List)
                .map((a) => CaregiverAssignment.fromJson(a as Map<String, dynamic>))
                .toList()
            : null,
      );
}

class AdminNotes {
  final String? internalNotes;
  final String? availabilityRemarks;

  const AdminNotes({
    this.internalNotes,
    this.availabilityRemarks,
  });

  factory AdminNotes.fromJson(Map<String, dynamic> json) => AdminNotes(
        internalNotes: json['internal_notes'] as String?,
        availabilityRemarks: json['availability_remarks'] as String?,
      );
}

class AdminCaregiverDetail {
  final String userId;
  final String profileId;
  final int? caregiverNumber;
  final String fullName;
  final String phone;
  final String? email;
  final String gender;
  final int age;
  final String? selfiePhotoUrl;
  /// Overall rating (average of patients' ratings + 1.5 stars, max 5); null when nobody has rated the caregiver.
  final double? overallRating;
  final List<String> languages;
  final String? highestQualification;
  final String? religion;
  final String? qualificationDocumentUrl;
  final String? aadhaarDocumentUrl;
  final List<String> otherDocumentUrls;
  final bool termsAccepted;
  final String verificationStatus;
  final String? rejectionMessage;
  final bool hasPendingEdits;
  final List<String> preferredCities;
  final AdminNotes adminNotes;
  final List<CaregiverEngagement> engagements;
  final String createdAt;
  final String? verifiedAt;
  final String? rejectedAt;

  const AdminCaregiverDetail({
    required this.userId,
    required this.profileId,
    this.caregiverNumber,
    required this.fullName,
    required this.phone,
    this.email,
    required this.gender,
    required this.age,
    this.selfiePhotoUrl,
    this.overallRating,
    required this.languages,
    this.highestQualification,
    this.religion,
    this.qualificationDocumentUrl,
    this.aadhaarDocumentUrl,
    required this.otherDocumentUrls,
    required this.termsAccepted,
    required this.verificationStatus,
    this.rejectionMessage,
    required this.hasPendingEdits,
    required this.preferredCities,
    required this.adminNotes,
    this.engagements = const [],
    required this.createdAt,
    this.verifiedAt,
    this.rejectedAt,
  });

  factory AdminCaregiverDetail.fromJson(Map<String, dynamic> json) =>
      AdminCaregiverDetail(
        userId: json['user_id'] as String,
        profileId: json['profile_id'] as String,
        caregiverNumber: json['caregiver_number'] as int?,
        fullName: json['full_name'] as String,
        phone: json['phone'] as String,
        email: json['email'] as String?,
        gender: json['gender'] as String,
        age: json['age'] as int,
        selfiePhotoUrl: json['selfie_photo_url'] as String?,
        overallRating: (json['overall_rating'] as num?)?.toDouble(),
        languages: List<String>.from(json['languages'] as List? ?? const []),
        highestQualification: json['highest_qualification'] as String?,
        religion: json['religion'] as String?,
        qualificationDocumentUrl: json['qualification_document_url'] as String?,
        aadhaarDocumentUrl: json['aadhaar_document_url'] as String?,
        otherDocumentUrls:
            List<String>.from(json['other_document_urls'] as List? ?? const []),
        termsAccepted: json['terms_accepted'] as bool? ?? false,
        verificationStatus: json['verification_status'] as String,
        rejectionMessage: json['rejection_message'] as String?,
        hasPendingEdits: json['has_pending_edits'] as bool? ?? false,
        preferredCities:
            List<String>.from(json['preferred_cities'] as List? ?? const []),
        adminNotes: AdminNotes.fromJson(
            json['admin_notes'] as Map<String, dynamic>? ?? const {}),
        engagements: (json['engagements'] as List? ?? const [])
            .map((e) => CaregiverEngagement.fromJson(e as Map<String, dynamic>))
            .toList(),
        createdAt: json['created_at'] as String,
        verifiedAt: json['verified_at'] as String?,
        rejectedAt: json['rejected_at'] as String?,
      );
}

/// A job or organisation requirement this caregiver is (or was) accepted
/// onto — shown on the caregiver detail screen so admin can see exactly who
/// they are working for and from when.
class CaregiverEngagement {
  final bool isRequirement;
  final String status; // accepted | completed
  final int? adminJobNumber;
  final int? patientJobNumber;
  final int? requirementNumber;
  final String? posterName;
  final String? posterPhone;
  final String? posterRole;
  final int? posterNumber;
  final String? patientName;
  final String? city;
  final String? area;
  final String? dutyType;
  final String? startDate; // YYYY-MM-DD; null for organisation requirements
  final String? acceptedAt;
  final String? completedAt;
  final String? acceptedByName;

  const CaregiverEngagement({
    required this.isRequirement,
    required this.status,
    this.adminJobNumber,
    this.patientJobNumber,
    this.requirementNumber,
    this.posterName,
    this.posterPhone,
    this.posterRole,
    this.posterNumber,
    this.patientName,
    this.city,
    this.area,
    this.dutyType,
    this.startDate,
    this.acceptedAt,
    this.completedAt,
    this.acceptedByName,
  });

  bool get isActive => status == 'accepted';

  /// ADMIN-JOB-n / PAT-JOB-n / ORG-JOB-n, same as every other screen.
  String? get jobId {
    if (isRequirement) return requirementNumber == null ? null : 'ORG-JOB-$requirementNumber';
    if (patientJobNumber != null) return 'PAT-JOB-$patientJobNumber';
    if (adminJobNumber != null) return 'ADMIN-JOB-$adminJobNumber';
    return null;
  }

  /// PAT-n / ORG-n of whoever posted it (none for an admin-posted job).
  String? get posterDisplayId => posterRole == 'organisation'
      ? organisationDisplayId(posterNumber)
      : posterRole == 'individual'
          ? patientDisplayId(posterNumber)
          : null;

  factory CaregiverEngagement.fromJson(Map<String, dynamic> json) => CaregiverEngagement(
        isRequirement: json['kind'] == 'organisation_requirement',
        status: json['status'] as String,
        adminJobNumber: json['admin_job_number'] as int?,
        patientJobNumber: json['patient_job_number'] as int?,
        requirementNumber: json['requirement_number'] as int?,
        posterName: json['poster_name'] as String?,
        posterPhone: json['poster_phone'] as String?,
        posterRole: json['poster_role'] as String?,
        posterNumber: json['poster_number'] as int?,
        patientName: json['patient_name'] as String?,
        city: json['city'] as String?,
        area: json['area'] as String?,
        dutyType: json['duty_type'] as String?,
        startDate: json['start_date'] as String?,
        acceptedAt: json['accepted_at'] as String?,
        completedAt: json['completed_at'] as String?,
        acceptedByName: json['accepted_by_name'] as String?,
      );
}

/// One previously-uploaded version of a document — selfie/qualification/
/// aadhaar/other are never overwritten in storage on replace, so every
/// upload ever made shows up here, newest first within its own document
/// type/slot. [signedUrl] is generated fresh per request (never persisted),
/// same as every other document link in this app.
class CaregiverDocumentVersion {
  final String id;
  final String documentType;
  final int? slotIndex;
  final String signedUrl;
  final String? uploadedByName;
  final String uploadedByRole;
  final String createdAt;

  const CaregiverDocumentVersion({
    required this.id,
    required this.documentType,
    this.slotIndex,
    required this.signedUrl,
    this.uploadedByName,
    required this.uploadedByRole,
    required this.createdAt,
  });

  factory CaregiverDocumentVersion.fromJson(Map<String, dynamic> json) =>
      CaregiverDocumentVersion(
        id: json['id'] as String,
        documentType: json['document_type'] as String,
        slotIndex: json['slot_index'] as int?,
        signedUrl: json['signed_url'] as String,
        uploadedByName: json['uploaded_by_name'] as String?,
        uploadedByRole: json['uploaded_by_role'] as String,
        createdAt: json['created_at'] as String,
      );
}
