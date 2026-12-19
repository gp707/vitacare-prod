import 'package:dio/dio.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import '../../../core/network/api_exception.dart';

class AdminOrganisationListItem {
  final String userId;
  final int? orgNumber;
  final String fullName;
  final String phone;
  final String organisationName;
  final String organisationType;
  final String city;
  // Nullable — RegisterOrganisationDto.area is optional at registration, so
  // a real account can have a null area (see CLAUDE.md's "NurseNow" org
  // registration section). Casting this as a non-null String here used to
  // throw inside fromJson for exactly those accounts, which aborted the
  // whole list's .map(...).toList() and silently left admin-web showing
  // zero organisations rather than just the ones with no area set.
  final String? area;
  final bool isActive;
  final bool isJobPostingBlocked;
  final String? blockReason;
  final String createdAt;
  // Admin's internal note — returned by both the list and the detail endpoint.
  final String? notes;
  // Short-lived signed link to the registration / licence / proof document (detail endpoint only; null = none uploaded).
  final String? registrationDocumentSignedUrl;

  const AdminOrganisationListItem({
    required this.userId,
    this.orgNumber,
    required this.fullName,
    required this.phone,
    required this.organisationName,
    required this.organisationType,
    required this.city,
    this.area,
    required this.isActive,
    required this.isJobPostingBlocked,
    this.blockReason,
    required this.createdAt,
    this.notes,
    this.registrationDocumentSignedUrl,
  });

  factory AdminOrganisationListItem.fromJson(Map<String, dynamic> json) =>
      AdminOrganisationListItem(
        userId: json['user_id'] as String,
        orgNumber: json['org_number'] as int?,
        fullName: json['full_name'] as String,
        phone: json['phone'] as String,
        organisationName: json['organisation_name'] as String,
        organisationType: json['organisation_type'] as String,
        city: json['city'] as String,
        area: json['area'] as String?,
        isActive: json['is_active'] as bool,
        isJobPostingBlocked: json['is_job_posting_blocked'] as bool,
        blockReason: json['block_reason'] as String?,
        createdAt: json['created_at'] as String,
        notes: json['notes'] as String?,
        registrationDocumentSignedUrl: json['registration_document_signed_url'] as String?,
      );
}

class AdminOrganisationsListResult {
  final List<AdminOrganisationListItem> items;
  final PaginationMeta meta;

  const AdminOrganisationsListResult({required this.items, required this.meta});
}

/// All fields optional/null = no filter applied for that field.
/// [blockStatus] is one of 'active' | 'job_posting_blocked' | 'blocked'.
class OrganisationListFilters {
  final String? search;
  final String? blockStatus;
  /// Only these accounts (user ids).
  final List<String>? userIds;
  final String? organisationType;
  final String? city;
  final String sort;
  final String order;

  const OrganisationListFilters(
      {this.search,
      this.blockStatus,
      this.userIds,
      this.organisationType,
      this.city,
      this.sort = 'created_at',
      this.order = 'desc'});

  Map<String, dynamic> toQueryParameters() => {
        'sort': sort,
        'order': order,
        if (search != null && search!.isNotEmpty) 'search': search,
        if (blockStatus != null) 'block_status': blockStatus,
        if (userIds != null && userIds!.isNotEmpty) 'user_ids': userIds!.join(','),
        if (organisationType != null) 'organisation_type': organisationType,
        if (city != null) 'city': city,
      };
}

/// Mirrors AdminIndividualsRepository exactly.
class AdminOrganisationsRepository {
  final Dio _dio;

  AdminOrganisationsRepository(this._dio);

  Future<AdminOrganisationsListResult> list({
    int page = 1,
    int limit = 20,
    OrganisationListFilters filters = const OrganisationListFilters(),
  }) async {
    try {
      final res = await _dio.get(
        '/admin/organisations',
        queryParameters: {
          'page': page,
          'limit': limit,
          ...filters.toQueryParameters()
        },
      );
      final items = (res.data['data'] as List)
          .map((json) =>
              AdminOrganisationListItem.fromJson(json as Map<String, dynamic>))
          .toList();
      final meta =
          PaginationMeta.fromJson(res.data['meta'] as Map<String, dynamic>);
      return AdminOrganisationsListResult(items: items, meta: meta);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Same shape as a list item — GET /admin/organisations/:id returns the
  /// identical fields, just for one account.
  Future<AdminOrganisationListItem> getDetail(String userId) async {
    try {
      final res = await _dio.get('/admin/organisations/$userId');
      return AdminOrganisationListItem.fromJson(
          res.data['data'] as Map<String, dynamic>);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Any subset of fields — only non-null entries in [fields] are sent.
  Future<void> editProfile(String userId, Map<String, dynamic> fields) async {
    try {
      await _dio.put('/admin/organisations/$userId', data: fields);
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Admin-initiated PIN reset — no old-code verification, same as the
  /// organisation's own self-service change.
  Future<void> resetCode(String userId, String code) async {
    try {
      await _dio.post('/admin/organisations/$userId/reset-code',
          data: {'code': code});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Admin-only personal/internal note about this organisation account.
  Future<void> upsertNotes(String userId, String? notes) async {
    try {
      await _dio
          .post('/admin/organisations/$userId/notes', data: {'notes': notes});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// [level] is 'job_posting' (blocks only new postings) or 'full' (login
  /// lockout, reuses users.is_active).
  Future<void> block(String userId, String level, String reason) async {
    try {
      await _dio.patch('/admin/organisations/$userId/block',
          data: {'level': level, 'reason': reason});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<void> unblock(String userId, String level) async {
    try {
      await _dio.patch('/admin/organisations/$userId/unblock',
          data: {'level': level});
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }
}
