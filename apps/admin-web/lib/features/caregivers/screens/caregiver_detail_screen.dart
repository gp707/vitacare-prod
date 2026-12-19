import '../../../shared/widgets/contact_actions.dart';
import '../../../shared/state/sidebar_badge_counts_notifier.dart';
import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import 'package:vitacare_ui/vitacare_ui.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import '../../../shared/widgets/app_shell.dart';
import '../../../shared/widgets/reset_pin_dialog.dart';
import '../../audit_logs/data/audit_log_models.dart';
import '../../audit_logs/screens/audit_logs_screen.dart' show formatAuditValue;
import '../../audit_logs/widgets/audit_entry_cells.dart';
import '../../audit_logs/widgets/scoped_audit_history_section.dart';
import '../../auth/state/session_notifier.dart';
import '../../auth/state/session_state.dart';
import '../data/admin_caregiver_models.dart';
import '../../../shared/widgets/action_help.dart';
import '../../../shared/widgets/hide_for_read_only.dart';
import '../../../shared/state/read_only_admin.dart';
import '../../../shared/widgets/confirm_action.dart';

/// Allowed status action buttons per SPEC.md 13.3 — every field (including
/// what used to be "Advanced Details") is now collected at registration, so
/// admin approves or rejects directly from pending_call in a single step.
const Map<String, List<String>> _statusActions = {
  'pending_call': ['available', 'rejected'],
};

class CaregiverDetailScreen extends ConsumerStatefulWidget {
  final String profileId;

  const CaregiverDetailScreen({super.key, required this.profileId});

  @override
  ConsumerState<CaregiverDetailScreen> createState() =>
      _CaregiverDetailScreenState();
}

class _CaregiverDetailScreenState extends ConsumerState<CaregiverDetailScreen> {
  AdminCaregiverDetail? _detail;
  bool _loading = true;
  String? _errorMessage;
  bool _actionInFlight = false;

  /// Which document slot ('selfie', 'qualification', 'aadhaar', 'other') is
  /// currently uploading, or null if none. Only one upload at a time.
  String? _uploadingDocType;

  final _internalNotesController = TextEditingController();
  final _remarksController = TextEditingController();

  bool _editMode = false;
  bool _savingEdits = false;
  final _fullNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _ageController = TextEditingController();
  String? _editGender;
  String? _editQualification;
  String? _editReligion;
  List<String> _editPreferredCities = [];
  List<String> _editLanguages = [];

  // Admin status override — unrestricted, any status from any status
  // (see PATCH /admin/caregivers/:id/status; no transition-matrix check).
  String? _overrideStatus;
  final _overrideRejectionController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _internalNotesController.dispose();
    _remarksController.dispose();
    _fullNameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    _overrideRejectionController.dispose();
    super.dispose();
  }

  /// [silent] refreshes the data in place — no full-screen spinner, so the open tab and scroll
  /// position stay put (used after replacing a document) and unsaved note text is left alone.
  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }
    try {
      final detail = await ref
          .read(adminCaregiversRepositoryProvider)
          .getDetail(widget.profileId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        if (!silent) {
          _internalNotesController.text = detail.adminNotes.internalNotes ?? '';
          _remarksController.text = detail.adminNotes.availabilityRemarks ?? '';
        }
      });
    } on ApiException catch (e) {
      if (mounted && !silent) setState(() => _errorMessage = e.message);
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  Future<void> _updateStatus(String status, {String? rejectionMessage}) async {
    if (status == 'available') {
      final ok = await confirmAction(
        context,
        title: 'Set this caregiver to available?',
        message:
            'They are marked verified and available for work, and are notified. Use this after the verification call and document check.',
        confirmLabel: 'Set available',
      );
      if (!ok) return;
    }
    setState(() => _actionInFlight = true);
    try {
      await ref.read(adminCaregiversRepositoryProvider).updateStatus(
          widget.profileId, status,
          rejectionMessage: rejectionMessage);
      // The sidebar's pending-caregivers badge is loaded once at app start;
      // without this it keeps counting a just-approved/rejected caregiver.
      ref.read(sidebarBadgeCountsProvider.notifier).load();
      await _load();
    } on ApiException catch (e) {
      if (mounted) _showSnackBar(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _actionInFlight = false);
    }
  }

  Future<void> _saveNotes() async {
    setState(() => _actionInFlight = true);
    try {
      await ref.read(adminCaregiversRepositoryProvider).upsertNotes(
            widget.profileId,
            internalNotes: _internalNotesController.text.trim().isEmpty
                ? null
                : _internalNotesController.text.trim(),
            availabilityRemarks: _remarksController.text.trim().isEmpty
                ? null
                : _remarksController.text.trim(),
          );
      if (mounted) _showSnackBar('Notes saved');
    } on ApiException catch (e) {
      if (mounted) _showSnackBar(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _actionInFlight = false);
    }
  }

  void _enterEditMode(AdminCaregiverDetail detail) {
    _fullNameController.text = detail.fullName;
    _phoneController.text = detail.phone;
    _ageController.text = detail.age.toString();
    setState(() {
      _editGender = detail.gender;
      _editQualification = detail.highestQualification;
      _editReligion = detail.religion;
      _editPreferredCities = List.from(detail.preferredCities);
      _editLanguages = List.from(detail.languages);
      _editMode = true;
    });
  }

  Future<void> _saveProfileEdits(AdminCaregiverDetail detail) async {
    try {
      final fields = <String, dynamic>{};

      final fullName = _fullNameController.text.trim();
      if (fullName.isNotEmpty && fullName != detail.fullName) {
        fields['full_name'] = fullName;
      }
      final phone = _phoneController.text.trim();
      if (phone.isNotEmpty && phone != detail.phone) {
        fields['phone'] = phone;
      }
      if (_editGender != null && _editGender != detail.gender) {
        fields['gender'] = _editGender;
      }
      final age = int.tryParse(_ageController.text.trim());
      if (age != null && age != detail.age) fields['age'] = age;
      if (_editQualification != detail.highestQualification) {
        fields['highest_qualification'] = _editQualification;
      }
      if (_editReligion != detail.religion) fields['religion'] = _editReligion;
      final sortedNewLangs = [..._editLanguages]..sort();
      final sortedOldLangs = [...detail.languages]..sort();
      if (sortedNewLangs.join(',') != sortedOldLangs.join(',')) {
        fields['languages'] = _editLanguages;
      }
      final sortedNewCities = [..._editPreferredCities]..sort();
      final sortedOldCities = [...detail.preferredCities]..sort();
      if (sortedNewCities.join(',') != sortedOldCities.join(',')) {
        fields['preferred_cities'] = _editPreferredCities;
      }

      if (fields.isNotEmpty) {
        final ok = await confirmAction(
          context,
          title: 'Save changes to this profile?',
          message: 'These will be saved and recorded in the audit log:',
          details: fields.keys.map((k) => k.replaceAll('_', ' ')).toList(),
          confirmLabel: 'Save changes',
        );
        if (!ok) return;
        setState(() => _savingEdits = true);
        await ref
            .read(adminCaregiversRepositoryProvider)
            .editProfile(widget.profileId, fields);
      }

      if (mounted) {
        setState(() => _editMode = false);
        _showSnackBar('Profile updated');
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) _showSnackBar(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _savingEdits = false);
    }
  }

  /// True (and shows a friendly snackbar) if [sizeBytes] exceeds the shared
  /// 10MB limit — checked immediately on pick so an oversized file never
  /// even reaches the upload step, rather than failing later with the
  /// backend's own less specific error.
  bool _rejectIfTooLarge(int sizeBytes) {
    if (sizeBytes <= Validation.fileMaxSizeBytes) return false;
    _showSnackBar(
        'That file is larger than ${Validation.fileMaxSizeMb}MB. Please choose a smaller file.',
        isError: true);
    return true;
  }

  Future<void> _pickAndUploadSelfie() async {
    final result = await FilePickerPlatform.instance.pickFiles();
    if (result.isEmpty) return;
    final picked = result.single;
    final pickedBytes = await picked.readAsBytes();
    if (_rejectIfTooLarge(pickedBytes.length)) return;

    setState(() => _uploadingDocType = 'selfie');
    try {
      await ref
          .read(adminCaregiversRepositoryProvider)
          .uploadSelfie(widget.profileId, pickedBytes, picked.name);
      if (mounted) _showSnackBar('Selfie uploaded');
      await _load(silent: true);
    } on ApiException catch (e) {
      if (mounted) _showSnackBar(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _uploadingDocType = null);
    }
  }

  Future<void> _pickAndUploadDocument(String documentType) async {
    final result = await FilePickerPlatform.instance.pickFiles();
    if (result.isEmpty) return;
    final picked = result.single;
    final pickedBytes = await picked.readAsBytes();
    if (_rejectIfTooLarge(pickedBytes.length)) return;

    setState(() => _uploadingDocType = documentType);
    try {
      await ref.read(adminCaregiversRepositoryProvider).uploadDocument(
          widget.profileId, pickedBytes, picked.name, documentType);
      if (mounted) _showSnackBar('Document uploaded');
      await _load(silent: true);
    } on ApiException catch (e) {
      if (mounted) _showSnackBar(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _uploadingDocType = null);
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.error : null),
    );
  }

  Future<void> _showRejectDialog() async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reject caregiver'),
        content: TextField(
          controller: controller,
          maxLength: 1000,
          maxLines: 4,
          decoration:
              const InputDecoration(labelText: 'Rejection message (optional)'),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(false),
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.check, size: 16),
            label: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _updateStatus(
        'rejected',
        rejectionMessage:
            controller.text.trim().isEmpty ? null : controller.text.trim(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      current: AppShellSection.caregivers,
      child: SafeArea(
        child: _loading
            ? const Center(child: VitaLoadingIndicator())
            : _errorMessage != null
                ? Center(
                    child: Text(_errorMessage!,
                        style: const TextStyle(color: AppColors.error)))
                : _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    final detail = _detail!;
    return DefaultTabController(
      length: 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back),
                ),
                const SizedBox(width: AppSpacing.sm),
                // Her overall rating as stars in an arc over her picture (nothing until she is rated).
                if (detail.overallRating != null) ...[
                  VitaRatingArcAvatar(
                    key: const Key('caregiver-rating-arc'),
                    avatarRadius: 30,
                    rating: detail.overallRating,
                    starSize: 16,
                    avatar: CircleAvatar(
                      radius: 30,
                      backgroundColor: AppColors.primaryLight,
                      backgroundImage: detail.selfiePhotoUrl != null ? NetworkImage(detail.selfiePhotoUrl!) : null,
                      child: detail.selfiePhotoUrl == null ? const Icon(Icons.person, color: AppColors.primary) : null,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(detail.fullName,
                          style: const TextStyle(
                              fontSize: AppTypography.heading,
                              fontWeight: FontWeight.bold)),
                      if (caregiverDisplayId(detail.caregiverNumber) != null)
                        Text(caregiverDisplayId(detail.caregiverNumber)!,
                            style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600)),
                    PhoneWithContact(phone: detail.phone),
                      if (detail.overallRating != null)
                        Text('Overall rating: ${detail.overallRating!.toStringAsFixed(1)} / 5',
                            key: const Key('caregiver-overall-rating-text'),
                            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.amber.shade800)),
                    ],
                  ),
                ),
                VitaStatusBadge(status: detail.verificationStatus, previouslyApproved: detail.verifiedAt != null, previouslyRejected: detail.rejectedAt != null),
                const SizedBox(width: AppSpacing.md),
                Text('Registered ${detail.createdAt.split('T').first}'),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: _buildActionButtons(detail),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
            child: HideForReadOnly(child: _buildStatusOverride()),
          ),
          const SizedBox(height: AppSpacing.md),
          const TabBar(
            isScrollable: true,
            labelColor: AppColors.primary,
            tabs: [
              Tab(text: 'Profile', icon: Icon(Icons.person, size: 18)),
              Tab(text: 'Documents', icon: Icon(Icons.folder, size: 18)),
              Tab(text: 'Notes', icon: Icon(Icons.notes, size: 18)),
              Tab(text: 'Audit History', icon: Icon(Icons.history, size: 18)),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildProfileTab(detail),
                _buildDocumentsTab(detail),
                _buildNotesTab(),
                _buildAuditTab(detail),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons(AdminCaregiverDetail detail) {
    final buttons = <Widget>[];
    // A read-only admin can only approve a caregiver waiting for review — no
    // Reject, no assigning/unassigning (the API enforces the same), plus Reset PIN below.
    final actions = ref.watch(isReadOnlyAdminProvider)
        ? (detail.verificationStatus == VerificationStatus.pendingCall ? const ['available'] : const <String>[])
        : (_statusActions[detail.verificationStatus] ?? []);
    for (final action in actions) {
      if (action == 'rejected') {
        buttons.add(ActionHelp(
          message: AdminHelp.caregiverReject,
          child: OutlinedButton.icon(
            onPressed: _actionInFlight ? null : _showRejectDialog,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              side: const BorderSide(color: AppColors.error),
            ),
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Reject'),
          ),
        ));
      } else if (action == 'available') {
        buttons.add(ActionHelp(
          message: AdminHelp.caregiverApprove,
          child: ElevatedButton.icon(
            onPressed: _actionInFlight ? null : () => _updateStatus('available'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.check, size: 16),
            label: const Text('Approve'),
          ),
        ));
      }
    }
    buttons.add(ActionHelp(
      message: AdminHelp.resetPin,
      child: OutlinedButton.icon(
        onPressed: () => _resetPin(detail),
        icon: const Icon(Icons.password, size: 16),
        label: const Text('Reset PIN'),
      ),
    ));
    return Wrap(spacing: AppSpacing.sm, children: buttons);
  }

  Future<void> _resetPin(AdminCaregiverDetail detail) async {
    final newCode =
        await showResetPinDialog(context, accountLabel: detail.fullName);
    if (newCode == null) return;
    try {
      await ref
          .read(adminCaregiversRepositoryProvider)
          .resetCode(widget.profileId, newCode);
      if (mounted) _showSnackBar('PIN reset');
    } on ApiException catch (e) {
      if (mounted) _showSnackBar(e.message, isError: true);
    }
  }

  /// Free-form override, separate from the curated quick-action buttons
  /// above — any status, from any status, no transition-matrix check
  /// (matches the backend's deliberately-unrestricted endpoint).
  Widget _buildStatusOverride() {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: [
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.admin_panel_settings,
                  size: 16, color: AppColors.primaryDark),
              SizedBox(width: 4),
              Text('Admin Override:',
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: AppTypography.small)),
            ],
          ),
          DropdownButton<String>(
            value: _overrideStatus,
            hint: const Text('Set status to...'),
            items: VerificationStatus.all
                .map((s) =>
                    DropdownMenuItem(value: s, child: Text(_statusLabel(s))))
                .toList(),
            onChanged: _actionInFlight
                ? null
                : (value) => setState(() => _overrideStatus = value),
          ),
          if (_overrideStatus == VerificationStatus.rejected)
            SizedBox(
              width: 260,
              child: TextField(
                controller: _overrideRejectionController,
                decoration: const InputDecoration(
                    labelText: 'Rejection message (optional)', isDense: true),
              ),
            ),
          ActionHelp(
            message: AdminHelp.setStatus,
            child: ElevatedButton.icon(
              onPressed: (_actionInFlight || _overrideStatus == null)
                  ? null
                  : () {
                      final status = _overrideStatus!;
                      final rejectionMessage = status == VerificationStatus.rejected
                          ? (_overrideRejectionController.text.trim().isEmpty
                                ? null
                                : _overrideRejectionController.text.trim())
                          : null;
                      setState(() {
                        _overrideStatus = null;
                        _overrideRejectionController.clear();
                      });
                      _updateStatus(status, rejectionMessage: rejectionMessage);
                    },
              icon: const Icon(Icons.check, size: 16),
              label: const Text('Set Status'),
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(String status) => status
      .split('_')
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
      .join(' ');

  Widget _buildProfileTab(AdminCaregiverDetail detail) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (detail.engagements.isNotEmpty) ...[
            _buildEngagements(detail),
            const SizedBox(height: AppSpacing.md),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: _editMode
                ? TextButton.icon(
                    onPressed: _savingEdits
                        ? null
                        : () => setState(() => _editMode = false),
                    icon: const Icon(Icons.close, size: 16),
                    label: const Text('Cancel'),
                  )
                : HideForReadOnly(
                    child: ActionHelp(
                      message: AdminHelp.editProfile,
                      child: OutlinedButton.icon(
                        onPressed: () => _enterEditMode(detail),
                        icon: const Icon(Icons.edit, size: 16),
                        label: const Text('Edit'),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_editMode)
            _buildProfileEditForm(detail)
          else
            _buildProfileReadOnly(detail),
        ],
      ),
    );
  }

  /// Who this caregiver is working for, with start dates: every accepted job
  /// or organisation requirement (active ones first), plus completed ones
  /// greyed out as history.
  Widget _buildEngagements(AdminCaregiverDetail detail) {
    final active = detail.engagements.where((e) => e.isActive).length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Colors.green.withValues(alpha: 0.06),
        border: Border.all(color: Colors.green.shade600, width: 1.5),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            active == 0
                ? 'Accepted work (none active)'
                : 'Currently accepted by ($active)',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final e in detail.engagements) _buildEngagementCard(e),
        ],
      ),
    );
  }

  String _formatEngagementDate(String? iso) {
    if (iso == null) return '-';
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return iso;
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  Widget _buildEngagementCard(CaregiverEngagement e) {
    final poster = [
      if (e.posterDisplayId != null) e.posterDisplayId!,
      if (e.posterName != null) e.posterName!,
    ].join(' · ');
    final place = [e.area, e.city].whereType<String>().where((v) => v.isNotEmpty).join(', ');
    final started = e.startDate == null
        ? 'Not set (organisation requirement)'
        : _formatEngagementDate(e.startDate);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: e.isActive ? Colors.white : Colors.grey.withValues(alpha: 0.08),
        border: Border.all(color: e.isActive ? Colors.green.shade300 : Colors.grey.shade400),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(e.jobId ?? 'Job',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Chip(
                label: Text(e.isActive ? 'Active' : 'Completed',
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                backgroundColor: e.isActive ? Colors.green.shade700 : Colors.grey.shade600,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: EdgeInsets.zero,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('Start date: $started',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          if (e.dutyType != null)
            Text('Shift: ${DutyType.displayNames[e.dutyType] ?? e.dutyType}'),
          if (poster.isNotEmpty) Text('Accepted by: $poster'),
          if (e.posterPhone != null) Text('Phone: ${e.posterPhone}'),
          if (e.patientName != null && e.patientName != e.posterName)
            Text('Patient: ${e.patientName}'),
          if (place.isNotEmpty) Text('Location: $place'),
          Text(
            'Accepted on ${_formatEngagementDate(e.acceptedAt)}'
            '${e.acceptedByName != null ? ' by ${e.acceptedByName}' : ''}'
            '${e.completedAt != null ? ' · Closed ${_formatEngagementDate(e.completedAt)}' : ''}',
            style: const TextStyle(color: Colors.black54, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileReadOnly(AdminCaregiverDetail detail) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _field('Gender', detail.gender),
        _field('Age', '${detail.age}'),
        _field('Languages', detail.languages.join(', ')),
        _field(
            'Qualification',
            Qualification.displayNames[detail.highestQualification] ??
                detail.highestQualification ??
                '-'),
        _field('Religion', detail.religion ?? '-'),
        _field(
            'Preferred City',
            detail.preferredCities.isEmpty
                ? '-'
                : detail.preferredCities.join(', ')),
        _field('Terms Accepted', detail.termsAccepted ? 'Yes' : 'No'),
        _field('Has Pending Edits', detail.hasPendingEdits ? 'Yes' : 'No'),
        if (detail.rejectionMessage != null)
          _field('Rejection Message', detail.rejectionMessage!),
      ],
    );
  }

  Widget _buildProfileEditForm(AdminCaregiverDetail detail) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _fullNameController,
                decoration: const InputDecoration(
                    labelText: 'Full Name', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            SizedBox(
              width: 140,
              child: TextField(
                controller: _ageController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Age', border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _phoneController,
          decoration: const InputDecoration(
            labelText: 'Phone',
            helperText:
                'Same account, same profile/jobs — this only changes the login number.',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SizedBox(
          width: 240,
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _editGender,
            decoration: const InputDecoration(
                labelText: 'Gender', border: OutlineInputBorder()),
            items: Gender.all
                .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                .toList(),
            onChanged: (value) => setState(() => _editGender = value),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const Text('Languages', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpacing.xs),
        VitaMultiSelectChips(
          options: Language.all,
          labels: Language.displayNames,
          selected: _editLanguages,
          onChanged: (next) => setState(() => _editLanguages = next),
        ),
        const SizedBox(height: AppSpacing.md),
        const Text('Preferred City',
            style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpacing.xs),
        VitaMultiSelectChips(
          options: City.all,
          labels: City.displayNames,
          selected: _editPreferredCities,
          onChanged: (next) => setState(() => _editPreferredCities = next),
        ),
        const SizedBox(height: AppSpacing.lg),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          children: [
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue: _editQualification,
                decoration: const InputDecoration(
                    labelText: 'Qualification', border: OutlineInputBorder()),
                items: Qualification.all
                    .map((q) => DropdownMenuItem<String?>(
                        value: q,
                        child: Text(Qualification.displayNames[q] ?? q)))
                    .toList(),
                onChanged: (value) =>
                    setState(() => _editQualification = value),
              ),
            ),
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue: _editReligion,
                decoration: const InputDecoration(
                    labelText: 'Religion', border: OutlineInputBorder()),
                items: Religion.all
                    .map((r) => DropdownMenuItem<String?>(
                        value: r, child: Text(Religion.displayNames[r] ?? r)))
                    .toList(),
                onChanged: (value) => setState(() => _editReligion = value),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        ActionHelp(
          message: AdminHelp.saveChanges,
          child: ElevatedButton.icon(
            onPressed: _savingEdits ? null : () => _saveProfileEdits(detail),
            icon: _savingEdits
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check, size: 16),
            label: const Text('Save Changes'),
          ),
        ),
      ],
    );
  }

  Widget _buildDocumentsTab(AdminCaregiverDetail detail) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Text(
              'Each file must be under ${Validation.fileMaxSizeMb}MB',
              style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppTypography.small),
            ),
          ),
          _documentRow('Selfie', detail.selfiePhotoUrl,
              onUpload: _pickAndUploadSelfie,
              isUploading: _uploadingDocType == 'selfie',
              documentType: 'selfie'),
          _documentRow(
            'Qualification Document',
            detail.qualificationDocumentUrl,
            onUpload: () => _pickAndUploadDocument(DocumentType.qualification),
            isUploading: _uploadingDocType == DocumentType.qualification,
            documentType: DocumentType.qualification,
          ),
          _documentRow(
            'Aadhaar Card',
            detail.aadhaarDocumentUrl,
            onUpload: () => _pickAndUploadDocument(DocumentType.aadhaar),
            isUploading: _uploadingDocType == DocumentType.aadhaar,
            documentType: DocumentType.aadhaar,
          ),
          for (var i = 0; i < detail.otherDocumentUrls.length; i++)
            _documentRow(
              'Other Document ${i + 1}',
              detail.otherDocumentUrls[i],
              documentType: DocumentType.other,
              slotIndex: i + 1,
            ),
          if (detail.otherDocumentUrls.length <
              Validation.maxOtherDocuments) ...[
            const SizedBox(height: AppSpacing.sm),
            _uploadingDocType == DocumentType.other
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: VitaLoadingIndicator(size: 20))
                : HideForReadOnly(
                    child: ActionHelp(
                      message: AdminHelp.addOtherDocument,
                      child: OutlinedButton.icon(
                        onPressed: () => _pickAndUploadDocument(DocumentType.other),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Other Document'),
                      ),
                    ),
                  ),
          ],
        ],
      ),
    );
  }

  /// [onUpload] is omitted for already-full "other document" slots, which
  /// are add-only (a new slot each time, not replaceable in place).
  /// [documentType]/[slotIndex] scope the "History" button — replacing a
  /// document never deletes the previous file (see document versioning),
  /// so every past version stays available here, not just the current one.
  Widget _documentRow(String label, String? url,
      {VoidCallback? onUpload,
      bool isUploading = false,
      String? documentType,
      int? slotIndex}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          SizedBox(
              width: 200,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(
            child: url == null
                ? const Text('Not uploaded',
                    style: TextStyle(color: AppColors.textSecondary))
                : ActionHelp(
                  message: AdminHelp.viewDownload,
                  child: TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse(url), webOnlyWindowName: '_blank'),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('View / Download'),
                  ),
                ),
          ),
          if (url != null && documentType != null) ...[
            ActionHelp(
              message: AdminHelp.documentHistory,
              child: TextButton.icon(
                onPressed: () => _showDocumentHistory(label, documentType, slotIndex),
                icon: const Icon(Icons.history, size: 16),
                label: const Text('History'),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          if (onUpload != null)
            if (isUploading)
              const SizedBox(
                  height: 20, width: 20, child: VitaLoadingIndicator(size: 20))
            else
              HideForReadOnly(
                child: OutlinedButton.icon(
                  onPressed: onUpload,
                  icon: const Icon(Icons.upload_file, size: 16),
                  label: Text(url == null ? 'Upload' : 'Replace'),
                ),
              ),
        ],
      ),
    );
  }

  /// Every past version of one document (selfie/qualification/aadhaar, or
  /// one specific "other" slot) — a replace never deletes the previous
  /// file, so this is the only place to reach anything but the current
  /// one. Super_admins additionally get a Delete action per version, to
  /// permanently reclaim storage space (never offered for whichever
  /// version is still current — the server enforces that too).
  void _showDocumentHistory(String label, String documentType, int? slotIndex) {
    showDialog<void>(
      context: context,
      builder: (_) => _DocumentHistoryDialog(
        profileId: widget.profileId,
        label: label,
        documentType: documentType,
        slotIndex: slotIndex,
      ),
    );
  }

  Widget _buildNotesTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _internalNotesController,
            maxLines: 4,
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.notes),
                labelText: 'Internal Notes',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _remarksController,
            maxLines: 2,
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.event_available),
                labelText: 'Availability Remarks',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: AppSpacing.lg),
          ActionHelp(
            message:
                'Saves the internal notes and availability remarks. Only admins see them; they are never shown to the caregiver or to employers.',
            child: ElevatedButton.icon(
              onPressed: _actionInFlight ? null : _saveNotes,
              icon: const Icon(Icons.check, size: 16),
              label: const Text('Save'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuditTab(AdminCaregiverDetail detail) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: ActionHelp(
              message: AdminHelp.viewFullAuditLog,
              child: TextButton.icon(
                onPressed: () => Navigator.of(
                  context,
                ).pushNamed('/audit-logs', arguments: detail.userId),
                icon: const Icon(Icons.history, size: 16),
                label: const Text('View full audit log'),
              ),
            ),
          ),
          ScopedAuditHistorySection(
            targetUserId: detail.userId,
            itemBuilder: _buildAuditEntryCard,
          ),
        ],
      ),
    );
  }

  Widget _buildAuditEntryCard(BuildContext context, AuditLogEntry entry) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(entry.action,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    entry.createdAt.replaceFirst('T', ' ').split('.').first,
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppTypography.small),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text('By: ${entry.userName ?? 'system'}'),
              if (entry.beforeValue != null)
                Text('Before: ${formatAuditValue(entry.beforeValue)}'),
              if (entry.afterValue != null)
                Text('After: ${formatAuditValue(entry.afterValue)}'),
              if (entry.jobId != null || entry.requirementNumber != null) ...[
                const SizedBox(height: AppSpacing.xs),
                buildJobOrRequirementCell(context, entry),
              ],
              if (buildAuditReasonLine(entry) != null) ...[
                const SizedBox(height: AppSpacing.xs),
                buildAuditReasonLine(entry)!,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 220,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

/// Own StatefulWidget (not just a FutureBuilder in a showDialog builder)
/// because deleting a version needs to refetch and redraw this same
/// dialog in place, not just close it.
class _DocumentHistoryDialog extends ConsumerStatefulWidget {
  final String profileId;
  final String label;
  final String documentType;
  final int? slotIndex;

  const _DocumentHistoryDialog({
    required this.profileId,
    required this.label,
    required this.documentType,
    required this.slotIndex,
  });

  @override
  ConsumerState<_DocumentHistoryDialog> createState() =>
      _DocumentHistoryDialogState();
}

class _DocumentHistoryDialogState
    extends ConsumerState<_DocumentHistoryDialog> {
  late Future<List<CaregiverDocumentVersion>> _future;
  String? _deletingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _future = ref
        .read(adminCaregiversRepositoryProvider)
        .getDocumentHistory(widget.profileId);
  }

  Future<void> _deleteVersion(CaregiverDocumentVersion version) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this version?'),
        content: const Text(
          'This permanently removes the file from storage. This cannot be undone.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _deletingId = version.id);
    try {
      await ref
          .read(adminCaregiversRepositoryProvider)
          .deleteDocumentVersion(widget.profileId, version.id);
      if (mounted) setState(_load);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final isSuperAdmin =
        session is AdminSessionAuthenticated && session.isSuperAdmin;

    return FutureBuilder<List<CaregiverDocumentVersion>>(
      future: _future,
      builder: (context, snapshot) {
        Widget content;
        if (snapshot.connectionState == ConnectionState.waiting) {
          content = const SizedBox(
              height: 80, child: Center(child: VitaLoadingIndicator()));
        } else if (snapshot.hasError) {
          content = Text(
            snapshot.error is ApiException
                ? (snapshot.error as ApiException).message
                : 'Failed to load history',
            style: const TextStyle(color: AppColors.error),
          );
        } else {
          final versions = snapshot.data!
              .where((v) =>
                  v.documentType == widget.documentType &&
                  v.slotIndex == widget.slotIndex)
              .toList();
          content = versions.isEmpty
              ? const Text('No history recorded for this document.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final v in versions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(v.createdAt
                                      .replaceFirst('T', ' ')
                                      .split('.')
                                      .first),
                                  Text(
                                    v.uploadedByRole == 'admin'
                                        ? 'Uploaded by admin${v.uploadedByName != null ? ' — ${v.uploadedByName}' : ''}'
                                        : 'Uploaded by caregiver',
                                    style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: AppTypography.small),
                                  ),
                                ],
                              ),
                            ),
                            ActionHelp(
                              message: AdminHelp.viewDownload,
                              child: TextButton.icon(
                                onPressed: () =>
                                    launchUrl(Uri.parse(v.signedUrl), webOnlyWindowName: '_blank'),
                                icon: const Icon(Icons.open_in_new, size: 16),
                                label: const Text('View'),
                              ),
                            ),
                            // Deleting the current version is refused
                            // server-side (UPLOAD_007) — offered here
                            // regardless, rather than trying to predict
                            // which one is current client-side, since the
                            // resulting error message already explains why.
                            if (isSuperAdmin)
                              _deletingId == v.id
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: VitaLoadingIndicator(size: 20))
                                  : IconButton(
                                      onPressed: () => _deleteVersion(v),
                                      icon: const Icon(Icons.delete_outline,
                                          size: 18, color: AppColors.error),
                                      tooltip: AdminHelp.deleteVersion,
                                    ),
                          ],
                        ),
                      ),
                  ],
                );
        }
        return AlertDialog(
          title: Text('${widget.label} — Version History'),
          content: SizedBox(width: context.dialogWidth(420), child: content),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}
