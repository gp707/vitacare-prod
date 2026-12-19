import '../../../shared/widgets/contact_actions.dart';
import 'package:flutter/material.dart';
import '../../../shared/utils/posted_time.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import 'package:vitacare_ui/vitacare_ui.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import '../data/admin_organisation_requirements_repository.dart';
import '../../audit_logs/screens/audit_logs_screen.dart';
import '../../../shared/widgets/action_help.dart';
import '../../../shared/widgets/applicant_summary_line.dart';
import '../../../shared/widgets/confirm_action.dart';
import '../../../shared/widgets/inline_notes_panel.dart';
import '../../../shared/widgets/hide_for_read_only.dart';

/// "{role} — {name} · {phone}", tolerating either name or phone being
/// absent — mirrors admin_jobs_screen.dart's own _PosterLine/
/// job_read_only_detail_dialog.dart's _posterValueText construction.
String _posterValueText({required String role, String? name, String? phone}) {
  final roleAndName = name != null ? '$role — $name' : role;
  return phone != null ? '$roleAndName · $phone' : roleAndName;
}

/// Row/dialog widgets for an organisation requirement, extracted out of the
/// former standalone AdminOrganisationRequirementsScreen so AdminJobsScreen
/// can render organisation requirements merged into its single Jobs list.
/// Kept as a distinct set of widgets (not unified with _JobRow/_JobFormDialog
/// in admin_jobs_screen.dart) since organisation_requirements is a wholly
/// separate table/model from jobs (see "NurseNow" in CLAUDE.md) — only the
/// browse/list view is merged, not the underlying create/edit shapes.
class RequirementRow extends StatelessWidget {
  final AdminOrganisationRequirement requirement;
  final VoidCallback onTap;

  /// Always offered, regardless of status — admin can edit any org-owned
  /// field at any point in the requirement's lifecycle; saving from
  /// pending_review (or closed) also approves/reposts it (see
  /// EditRequirementDialog). [onApprove] is the one-click shortcut for the
  /// common case of approving with no field changes, so admin doesn't have
  /// to open the full Edit dialog and re-save every field unchanged just to
  /// activate it — same reasoning as admin-posted jobs' own Approve button.
  final VoidCallback onEdit;

  /// Only supplied for a pending_review requirement — same one-click
  /// activation admin-posted jobs' own Approve button offers.
  final VoidCallback onNotes;
  final Future<void> Function(String notes) onSaveNotes;
  final VoidCallback? onApprove;

  /// Only supplied for a pending_review requirement — declines it, same as
  /// admin-posted jobs' own Reject action.
  final VoidCallback? onReject;

  /// Only supplied for an active requirement — re-pushes it to caregivers,
  /// same as admin-posted jobs' own Remind button.
  final VoidCallback? onRemind;

  /// Only supplied for an active requirement — stops new applications (applicants untouched).
  final VoidCallback? onClose;

  /// Only supplied for a closed (not rejected) requirement — makes it live again.
  final VoidCallback? onReopen;

  /// Supplied for every status except pending_review — sends it back to
  /// admin review.
  final VoidCallback? onMovePendingReview;
  final VoidCallback onViewApplicants;

  const RequirementRow({
    super.key,
    required this.requirement,
    required this.onTap,
    required this.onEdit,
    required this.onNotes,
    required this.onSaveNotes,
    required this.onApprove,
    required this.onReject,
    required this.onRemind,
    required this.onMovePendingReview,
    required this.onViewApplicants,
    this.onClose,
    this.onReopen,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.sm),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(AppSpacing.sm),
          ),
          child: NotesSideLayout(
            panel: InlineNotesPanel(
              subject: 'this organisation',
              notes: requirement.notes,
              onSave: onSaveNotes,
            ),
            main: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(requirementDisplayId(requirement),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    RequirementStatusBadge(status: requirement.status),
                  ],
                ),
                const SizedBox(height: 2),
                Text(requirement.organisationName ?? '',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                InkWell(
                  onTap: () => Navigator.of(context).pushNamed(
                      '/organisation-detail',
                      arguments: requirement.postedBy),
                  child: Text(
                    _posterValueText(
                      role: 'Posted by',
                      name: requirement.contactPersonName,
                      phone: requirement.organisationPhone,
                    ),
                    style: const TextStyle(
                      color: AppColors.primaryDark,
                      fontSize: AppTypography.small,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
                if (requirement.rejectionReason != null)
                  Text('Reason: ${requirement.rejectionReason}',
                      style: const TextStyle(color: AppColors.error)),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  children: [
                    Text(TypeOfNurse.displayNames[requirement.typeOfNurse] ??
                        requirement.typeOfNurse),
                    if (requirement.experienceRequired != null)
                      Text(
                        '· ${ExperienceRequired.displayNames[requirement.experienceRequired] ?? requirement.experienceRequired}',
                      ),
                    if (requirement.employmentType != null)
                      Text(
                        '· ${EmploymentType.displayNames[requirement.employmentType] ?? requirement.employmentType}',
                      ),
                    Text(
                        '· ${requirement.accommodationProvided ? 'Accommodation' : 'No accommodation'}'),
                    Text('· ${requirement.foodProvided ? 'Food' : 'No food'}'),
                    Text('· Vacancies: ${requirement.numberOfVacancies}'),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Posted: ${formatPostedDateTime(requirement.postedAt)}',
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: AppTypography.small),
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  children: [
                    ActionHelp(
                      message: JobActionHelp.applicants,
                      child: TextButton(
                          onPressed: onViewApplicants,
                          child: const Text('Applicants')),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs, vertical: AppSpacing.sm),
                      child: ApplicantSummaryLine(
                          summary: requirement.applicantSummary),
                    ),
                    HideForReadOnly(
                      child: ActionHelp(
                        message: JobActionHelp.editRequirement(
                            pendingReview:
                                requirement.status == JobStatus.pendingReview,
                            closed: requirement.status == JobStatus.closed),
                        child: TextButton(
                            onPressed: onEdit, child: const Text('Edit')),
                      ),
                    ),
                    ActionHelp(
                      message: JobActionHelp.notesOrganisation,
                      child: TextButton.icon(
                        onPressed: onNotes,
                        icon: const Icon(Icons.sticky_note_2_outlined, size: 16),
                        label: const Text('Notes'),
                      ),
                    ),
                    if (onRemind != null)
                      ActionHelp(
                        message: JobActionHelp.remindRequirement,
                        child: TextButton.icon(
                          onPressed: onRemind,
                          icon: const Icon(Icons.notifications_active_outlined,
                              size: 16),
                          label: const Text('Remind'),
                        ),
                      ),
                    if (onClose != null)
                      ActionHelp(
                        message: JobActionHelp.close,
                        child: TextButton.icon(
                          onPressed: onClose,
                          icon: const Icon(Icons.lock_outline, size: 16),
                          label: const Text('Close'),
                        ),
                      ),
                    if (onReopen != null)
                      ActionHelp(
                        message: JobActionHelp.reopen,
                        child: TextButton.icon(
                          onPressed: onReopen,
                          style: TextButton.styleFrom(foregroundColor: AppColors.success),
                          icon: const Icon(Icons.lock_open, size: 16),
                          label: const Text('Reopen'),
                        ),
                      ),
                    if (onMovePendingReview != null)
                      ActionHelp(
                        message: JobActionHelp.movePendingReview,
                        child: TextButton.icon(
                          onPressed: onMovePendingReview,
                          icon: const Icon(Icons.undo, size: 16),
                          label: const Text('Move to Pending Review'),
                        ),
                      ),
                    if (onApprove != null)
                      ActionHelp(
                        message: JobActionHelp.approve,
                        child: TextButton.icon(
                          onPressed: onApprove,
                          style: TextButton.styleFrom(
                              foregroundColor: AppColors.success),
                          icon: const Icon(Icons.check, size: 16),
                          label: const Text('Approve'),
                        ),
                      ),
                    if (onReject != null)
                      ActionHelp(
                        message: JobActionHelp.reject,
                        child: TextButton(
                            onPressed: onReject, child: const Text('Reject')),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RequirementStatusBadge extends StatelessWidget {
  final String status;

  const RequirementStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      JobStatus.pendingReview => Colors.orange,
      JobStatus.active => AppColors.success,
      _ => AppColors.textSecondary,
    };
    final label = switch (status) {
      JobStatus.pendingReview => 'Pending Review',
      JobStatus.active => 'Active',
      JobStatus.closed => 'Closed',
      _ => status,
    };
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(label,
          style: TextStyle(
              color: color,
              fontSize: AppTypography.small,
              fontWeight: FontWeight.w600)),
    );
  }
}

/// Admin can edit any org-owned field on a requirement — every field the
/// org itself can edit via its own self-edit screen — reversing the
/// original "admin's role is a pure approve/reject click" design on
/// explicit follow-up request. Saving from pending_review (or a
/// previously-closed requirement) also approves/reposts it, exactly like
/// admin-web's own _JobFormDialog does for jobs; saving an already-active
/// requirement just persists the field changes. [onSubmit] is called with
/// every field's current value (a full-form resubmit, same convention the
/// org's own edit screen and admin's own job edit form both use), so the
/// caller never needs to diff what actually changed.
class EditRequirementDialog extends StatefulWidget {
  final AdminOrganisationRequirement requirement;
  final Future<void> Function({
    required String typeOfNurse,
    String? typeOfNurseOther,
    required bool accommodationProvided,
    required bool foodProvided,
    String? specialSkills,
    required int numberOfVacancies,
    String? preferredGender,
    String? experienceRequired,
    String? employmentType,
  }) onSubmit;

  const EditRequirementDialog(
      {super.key, required this.requirement, required this.onSubmit});

  @override
  State<EditRequirementDialog> createState() => _EditRequirementDialogState();
}

class _EditRequirementDialogState extends State<EditRequirementDialog> {
  late String? _typeOfNurse = widget.requirement.typeOfNurse;
  late final _typeOfNurseOtherController =
      TextEditingController(text: widget.requirement.typeOfNurseOther ?? '');
  late bool _accommodationProvided = widget.requirement.accommodationProvided;
  late bool _foodProvided = widget.requirement.foodProvided;
  late final _specialSkillsController =
      TextEditingController(text: widget.requirement.specialSkills ?? '');
  late final _numberOfVacanciesController = TextEditingController(
      text: widget.requirement.numberOfVacancies.toString());
  late String? _preferredGender = widget.requirement.preferredGender;
  late String? _experienceRequired = widget.requirement.experienceRequired;
  late String? _employmentType = widget.requirement.employmentType;

  bool _submitting = false;
  String? _error;
  bool _showValidationErrors = false;

  bool get _isTypeOfNurseValid => _typeOfNurse != null;
  bool get _isTypeOfNurseOtherValid =>
      _typeOfNurse != TypeOfNurse.others ||
      _typeOfNurseOtherController.text.trim().isNotEmpty;
  bool get _isNumberOfVacanciesValid {
    final value = int.tryParse(_numberOfVacanciesController.text.trim());
    return value != null && value > 0 && value < 50;
  }

  bool get _canSubmit =>
      !_submitting &&
      _isTypeOfNurseValid &&
      _isTypeOfNurseOtherValid &&
      _isNumberOfVacanciesValid;

  @override
  void dispose() {
    _typeOfNurseOtherController.dispose();
    _specialSkillsController.dispose();
    _numberOfVacanciesController.dispose();
    super.dispose();
  }

  Future<void> _handleSavePressed() async {
    if (!_canSubmit) {
      setState(() => _showValidationErrors = true);
      return;
    }
    final status = widget.requirement.status;
    final ok = await confirmAction(
      context,
      title: 'Save changes?',
      message: status == JobStatus.pendingReview
          ? 'This posting is waiting for review. Saving APPROVES it: it goes live and caregivers are notified.'
          : status == JobStatus.closed
              ? 'This requirement is closed. Saving REOPENS it and caregivers are notified.'
              : 'It stays live. Caregivers who applied are told if a key detail changed.',
      confirmLabel: 'Save changes',
    );
    if (!ok || !mounted) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onSubmit(
        typeOfNurse: _typeOfNurse!,
        typeOfNurseOther: _typeOfNurse == TypeOfNurse.others
            ? _typeOfNurseOtherController.text.trim()
            : null,
        accommodationProvided: _accommodationProvided,
        foodProvided: _foodProvided,
        specialSkills: _specialSkillsController.text.trim(),
        numberOfVacancies: int.parse(_numberOfVacanciesController.text.trim()),
        preferredGender: _preferredGender,
        experienceRequired: _experienceRequired,
        employmentType: _employmentType,
      );
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Edit ${requirementDisplayId(widget.requirement)}'),
      content: SizedBox(
        width: context.dialogWidth(420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _typeOfNurse,
                decoration: InputDecoration(
                  labelText: 'Type of Nurse/Caregiver (Mandatory)',
                  border: const OutlineInputBorder(),
                  errorText: _showValidationErrors && !_isTypeOfNurseValid
                      ? 'Please select a type'
                      : null,
                ),
                items: TypeOfNurse.all
                    .map((t) => DropdownMenuItem(
                        value: t,
                        child: Text(TypeOfNurse.displayNames[t] ?? t)))
                    .toList(),
                onChanged: (value) => setState(() => _typeOfNurse = value),
              ),
              if (_typeOfNurse == TypeOfNurse.others) ...[
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _typeOfNurseOtherController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Please specify (Mandatory)',
                    border: const OutlineInputBorder(),
                    errorText:
                        _showValidationErrors && !_isTypeOfNurseOtherValid
                            ? 'Please specify the type of nurse/caregiver'
                            : null,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _numberOfVacanciesController,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Number of Vacancies (Mandatory)',
                  border: const OutlineInputBorder(),
                  errorText: _showValidationErrors && !_isNumberOfVacanciesValid
                      ? 'Enter a number between 1 and 49'
                      : null,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _experienceRequired,
                decoration: const InputDecoration(
                  labelText: 'Experience Required',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                      value: null, child: Text('No preference')),
                  ...ExperienceRequired.all.map(
                    (e) => DropdownMenuItem(
                        value: e,
                        child: Text(ExperienceRequired.displayNames[e] ?? e)),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _experienceRequired = value),
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _employmentType,
                decoration: const InputDecoration(
                  labelText: 'Employment Type',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                      value: null, child: Text('No preference')),
                  ...EmploymentType.all.map(
                    (e) => DropdownMenuItem(
                        value: e,
                        child: Text(EmploymentType.displayNames[e] ?? e)),
                  ),
                ],
                onChanged: (value) => setState(() => _employmentType = value),
              ),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _preferredGender,
                decoration: const InputDecoration(
                  labelText: 'Preferred Caregiver Gender',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: null, child: Text('No preference')),
                  DropdownMenuItem(value: Gender.male, child: Text('Male')),
                  DropdownMenuItem(value: Gender.female, child: Text('Female')),
                ],
                onChanged: (value) => setState(() => _preferredGender = value),
              ),
              const SizedBox(height: AppSpacing.md),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Accommodation provided?'),
                value: _accommodationProvided,
                onChanged: (value) =>
                    setState(() => _accommodationProvided = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Food provided?'),
                value: _foodProvided,
                onChanged: (value) => setState(() => _foodProvided = value),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _specialSkillsController,
                maxLines: 4,
                maxLength: Validation.specialSkillsMaxLength,
                decoration: const InputDecoration(
                  labelText: 'Special skills required (optional)',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(_error!, style: const TextStyle(color: AppColors.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _submitting ? null : _handleSavePressed,
          child: _submitting
              ? const SizedBox(
                  height: 16, width: 16, child: VitaLoadingIndicator(size: 16))
              : const Text('Save Changes'),
        ),
      ],
    );
  }
}

class RequirementApplicantsDialog extends StatefulWidget {
  final AdminOrganisationRequirement requirement;
  final List<OrganisationRequirementApplicationModel> applications;
  final Future<void> Function(String applicationId, String status) onDecide;

  const RequirementApplicantsDialog({
    super.key,
    required this.requirement,
    required this.applications,
    required this.onDecide,
  });

  @override
  State<RequirementApplicantsDialog> createState() =>
      _RequirementApplicantsDialogState();
}

class _RequirementApplicantsDialogState
    extends State<RequirementApplicantsDialog> {
  String? _decidingId;

  Future<void> _decide(String applicationId, String status) async {
    setState(() => _decidingId = applicationId);
    await widget.onDecide(applicationId, status);
    if (mounted) Navigator.of(context).pop();
  }

  void _viewProfile(OrganisationRequirementApplicationModel application) {
    Navigator.of(context)
        .pushNamed('/caregiver-detail', arguments: application.profileId);
  }

  int get _acceptedCount => widget.applications
      .where((a) => a.status == JobApplicationStatus.accepted)
      .length;

  @override
  Widget build(BuildContext context) {
    final vacancies = widget.requirement.numberOfVacancies;
    return AlertDialog(
      title: Text(
        'Applicants — ${requirementDisplayId(widget.requirement)} '
        '($_acceptedCount / $vacancies vacanc${vacancies == 1 ? 'y' : 'ies'} filled)',
      ),
      content: SizedBox(
        width: context.dialogWidth(400),
        child: widget.applications.isEmpty
            ? const Text('No applicants yet.')
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final application in widget.applications)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(application.fullName,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                PhoneWithContact(phone: application.phone),
                              ],
                            ),
                          ),
                          if (_decidingId == application.id)
                            const SizedBox(
                                height: 20,
                                width: 20,
                                child: VitaLoadingIndicator(size: 20))
                          else ...[
                            TextButton(
                              onPressed: () => _viewProfile(application),
                              child: const Text('Profile'),
                            ),
                            if (application.status ==
                                JobApplicationStatus.applied) ...[
                              HideForReadOnly(
                                child: TextButton(
                                  onPressed: () => _decide(application.id,
                                      JobApplicationStatus.accepted),
                                  child: const Text('Accept'),
                                ),
                              ),
                              HideForReadOnly(
                                child: TextButton(
                                  onPressed: () => _decide(application.id,
                                      JobApplicationStatus.rejected),
                                  child: const Text('Reject'),
                                ),
                              ),
                            ] else
                              Text(application.status),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close')),
      ],
    );
  }
}

/// Same wording as the shared organisationJobDisplayId() helper — kept as
/// a local copy since AdminOrganisationRequirement is admin-web's own
/// model (not the shared OrganisationRequirementModel that helper expects).
String requirementDisplayId(AdminOrganisationRequirement requirement) =>
    'ORG-JOB-${requirement.requirementNumber}';

/// Read-only detail view opened by tapping a requirement row — every field
/// as plain text, with an Edit button (always offered, any status) handing
/// off to EditRequirementDialog.
class RequirementReadOnlyDialog extends StatelessWidget {
  final AdminOrganisationRequirement requirement;
  final VoidCallback onEdit;

  const RequirementReadOnlyDialog(
      {super.key, required this.requirement, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(requirementDisplayId(requirement)),
          const SizedBox(width: AppSpacing.sm),
          RequirementStatusBadge(status: requirement.status),
        ],
      ),
      content: SizedBox(
        width: context.dialogWidth(420),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailRow('Organisation', requirement.organisationName ?? '—'),
              _DetailRow(
                'Contact Person',
                requirement.organisationPhone != null
                    ? '${requirement.contactPersonName ?? '—'} · ${requirement.organisationPhone}'
                    : requirement.contactPersonName ?? '—',
                onTap: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).pushNamed('/organisation-detail',
                      arguments: requirement.postedBy);
                },
              ),
              _DetailRow(
                'Type',
                OrganisationType.displayNames[requirement.organisationType] ??
                    requirement.organisationType ??
                    '—',
              ),
              _DetailRow(
                'Location',
                [
                  if (requirement.city != null)
                    City.displayNames[requirement.city] ?? requirement.city!,
                  if (requirement.area != null && requirement.area!.isNotEmpty)
                    requirement.area!,
                ].join(', '),
              ),
              const Divider(height: AppSpacing.lg),
              _DetailRow(
                  'Type of Nurse',
                  requirement.typeOfNurse == TypeOfNurse.others &&
                          requirement.typeOfNurseOther != null
                      ? '${TypeOfNurse.displayNames[requirement.typeOfNurse]}: ${requirement.typeOfNurseOther}'
                      : TypeOfNurse.displayNames[requirement.typeOfNurse] ??
                          requirement.typeOfNurse),
              _DetailRow('Number of Vacancies',
                  requirement.numberOfVacancies.toString()),
              _DetailRow(
                'Preferred Caregiver Gender',
                requirement.preferredGender != null
                    ? Gender.displayNames[requirement.preferredGender] ??
                        requirement.preferredGender!
                    : 'No preference',
              ),
              _DetailRow(
                'Experience Required',
                requirement.experienceRequired != null
                    ? ExperienceRequired
                            .displayNames[requirement.experienceRequired] ??
                        requirement.experienceRequired!
                    : '—',
              ),
              _DetailRow(
                'Employment Type',
                requirement.employmentType != null
                    ? EmploymentType.displayNames[requirement.employmentType] ??
                        requirement.employmentType!
                    : '—',
              ),
              _DetailRow('Salary Range', _salaryRangeText(requirement)),
              _DetailRow(
                  'Accommodation',
                  requirement.accommodationProvided
                      ? 'Provided'
                      : 'Not provided'),
              _DetailRow('Food',
                  requirement.foodProvided ? 'Provided' : 'Not provided'),
              if (requirement.specialSkills != null &&
                  requirement.specialSkills!.isNotEmpty)
                _DetailRow('Special Skills', requirement.specialSkills!),
              if (requirement.rejectionReason != null)
                _DetailRow('Rejection Reason', requirement.rejectionReason!),
              const Divider(height: AppSpacing.lg),
              _DetailRow('Posted', formatPostedDateTime(requirement.postedAt)),
              const Divider(height: AppSpacing.lg),
              _OrganisationNotesSection(
                  organisationUserId: requirement.postedBy),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
            Navigator.of(context).pushNamed(
              '/audit-logs',
              arguments: AuditLogsRouteArgs(requirementId: requirement.id),
            );
          },
          child: const Text('View Activity Log'),
        ),
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close')),
        HideForReadOnly(
          child: ElevatedButton(onPressed: onEdit, child: const Text('Edit')),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  /// When provided, [value] becomes a tappable, underlined link (e.g. to
  /// the organisation's own profile screen) instead of plain text.
  final VoidCallback? onTap;

  const _DetailRow(this.label, this.value, {this.onTap});

  @override
  Widget build(BuildContext context) {
    final valueText = Text(
      value,
      style: onTap != null
          ? const TextStyle(
              color: AppColors.primaryDark,
              decoration: TextDecoration.underline)
          : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(label,
                style: const TextStyle(color: AppColors.textSecondary)),
          ),
          Expanded(
              child: onTap != null
                  ? InkWell(onTap: onTap, child: valueText)
                  : valueText),
        ],
      ),
    );
  }
}

/// Admin-only internal note, shown on every one of an organisation's jobs.
/// An organisation posts many jobs, so there is no per-job note: this is the
/// organisation account's own note (organisation_admin_notes, the same one
/// on its Rehab/Hospitals detail screen) surfaced here, so reading or
/// editing it from either place changes the one value. Never shown to the
/// organisation or to caregivers.
class _OrganisationNotesSection extends ConsumerStatefulWidget {
  final String organisationUserId;

  const _OrganisationNotesSection({required this.organisationUserId});

  @override
  ConsumerState<_OrganisationNotesSection> createState() =>
      _OrganisationNotesSectionState();
}

class _OrganisationNotesSectionState
    extends ConsumerState<_OrganisationNotesSection> {
  final _controller = TextEditingController();
  String _saved = '';
  bool _loading = true;
  bool _editing = false;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final org = await ref
          .read(adminOrganisationsRepositoryProvider)
          .getDetail(widget.organisationUserId);
      if (!mounted) return;
      setState(() {
        _saved = org.notes ?? '';
        _controller.text = _saved;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.message;
        _loading = false;
      });
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.error),
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final text = _controller.text.trim();
      await ref
          .read(adminOrganisationsRepositoryProvider)
          .upsertNotes(widget.organisationUserId, text);
      if (!mounted) return;
      setState(() {
        _saved = text;
        _editing = false;
      });
    } on ApiException catch (e) {
      if (mounted) _showError(e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Notes', style: TextStyle(fontWeight: FontWeight.bold)),
            if (!_editing && !_loading && _loadError == null)
              TextButton.icon(
                onPressed: () => setState(() => _editing = true),
                icon: const Icon(Icons.edit, size: 16),
                label: const Text('Edit'),
              ),
          ],
        ),
        const Text(
          'Shared with the organisation\'s own page. Never shown to the organisation or caregivers.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(AppSpacing.sm),
            child: SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_loadError != null)
          Text(_loadError!, style: const TextStyle(color: AppColors.error))
        else if (_editing)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _controller,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Internal notes about this organisation',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  ElevatedButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.check, size: 16),
                    label: const Text('Save'),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  TextButton.icon(
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              _editing = false;
                              _controller.text = _saved;
                            }),
                    icon: const Icon(Icons.close, size: 16),
                    label: const Text('Cancel'),
                  ),
                ],
              ),
            ],
          )
        else
          Text(
            _saved.isNotEmpty ? _saved : 'No notes yet.',
            style: TextStyle(
                color: _saved.isNotEmpty ? null : AppColors.textSecondary),
          ),
      ],
    );
  }
}

/// "₹20,000 – ₹30,000 per month" (or per day), or a dash when the organisation gave no range.
String _salaryRangeText(AdminOrganisationRequirement requirement) {
  final min = requirement.salaryMin;
  final max = requirement.salaryMax;
  final unit = requirement.salaryUnit;
  if (min == null || max == null || unit == null) return '—';
  final per = unit == 'daily' ? 'day' : 'month';
  return min == max ? '₹${formatRupees(min)} per $per' : '₹${formatRupees(min)} – ₹${formatRupees(max)} per $per';
}
