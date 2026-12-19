import 'package:nursenow_app/caregiver/core/utils/auto_refresh.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import 'package:vitacare_ui/vitacare_ui.dart';
import '../../../app/logout_helper.dart';
import '../../../app/messages_bell.dart';
import '../../../app/nursenow_bottom_nav.dart';
import '../../../app/scope_of_work_button.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import '../../caregiver_profile/screens/caregiver_profile_view_screen.dart';
import '../data/individual_repository.dart';
import '../widgets/salary_actions.dart';
import '../widgets/applicant_timeline.dart';
import '../widgets/caregiver_summary_card.dart';
import '../widgets/profile_feedback.dart';
import '../widgets/call_tap.dart';
import '../widgets/area_char_limit_note.dart';
import '../widgets/duty_requirements_button.dart';
import '../widgets/section_box.dart';
import 'package:nursenow_app/analytics/analytics.dart';
import 'package:nursenow_app/share/share_app_card.dart';
import 'package:nursenow_app/share/share_messages.dart';
import '../widgets/adhoc_duty_fields.dart';
import '../widgets/accepted_card_colors.dart';

// A UI-only sentinel — never sent to the backend as-is. Mutually exclusive
// with every real language: picking a real language drops this, picking
// this drops every real language. Translated to an empty `languages: []`
// array at submission time, which the backend treats as "No Preference"
// (see UpdateIndividualRequirementDto).
const _noPreferenceLanguage = 'no_preference';

// A UI-only sentinel — never sent to the backend as-is. Mutually exclusive
// with every real condition: picking a real condition drops this, picking
// this drops every real condition. Translated to
// `has_medical_condition: false` (and no `medical_conditions`) at
// submission time — the mandatory-but-can-be-none equivalent of
// _noPreferenceLanguage above.
const _noneMedicalCondition = 'none';
const _noneMedicalConditionLabel = 'None';

// UI-only "None" for Toilet Assistance / Feeding — same sentinels as
// registration_screen.dart. Saved as ToiletAssistance.independent /
// FeedingType.oralFeeding, so a stored value of either reads back as None.
const _noneToiletAssistance = 'none';
const _noneToiletAssistanceLabel = 'None';
const _noneFeedingType = 'none';
const _noneFeedingTypeLabel = 'None';

String _toiletToUi(String stored) => stored == ToiletAssistance.independent ? _noneToiletAssistance : stored;
String? _feedingToUi(String? stored) => stored == FeedingType.oralFeeding ? _noneFeedingType : stored;

class _MandatoryField {
  final GlobalKey key;
  final bool isValid;
  final FocusNode? focusNode;

  const _MandatoryField(this.key, this.isValid, {this.focusNode});
}

/// Full requirement history for this account — every past posting stays
/// visible (pending review / live / rejected / closed), not just the
/// current one, so a patient/family can always see who was accepted on a
/// past requirement even after it's closed. There is no "post a new
/// requirement" action anywhere in this screen any more — posting only
/// ever happens once, as part of registration itself (RegistrationScreen),
/// so every individual account has exactly one requirement in its history.
class JobsPostedScreen extends ConsumerStatefulWidget {
  const JobsPostedScreen({super.key});

  @override
  ConsumerState<JobsPostedScreen> createState() => _JobsPostedScreenState();
}

class _JobsPostedScreenState extends ConsumerState<JobsPostedScreen> with AutoRefresh<JobsPostedScreen> {
  bool _loading = true;
  String? _error;
  List<JobModel> _requirements = [];
  Map<String, List<JobApplicationModel>> _applicationsByJobId = {};
  final Set<String> _decidingApplicationId = {};

  @override
  void initState() {
    super.initState();
    _load();
    startAutoRefresh();
  }

  @override
  void dispose() {
    stopAutoRefresh();
    super.dispose();
  }

  @override
  Future<void> onAutoRefresh() async {
    if (_loading || _decidingApplicationId.isNotEmpty) return;
    await _load(silent: true);
  }

  /// [silent]: refresh in place (no spinner, errors ignored) — used by the auto-refresh so a change
  /// made elsewhere (e.g. an admin editing the salary) shows up without leaving the screen.
  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final repo = ref.read(individualRepositoryProvider);
      final requirements = await repo.listMyRequirements();
      // pending_review can never have applications yet — skip the request
      // for those, fetch for every other requirement (active AND closed,
      // so a past requirement's accepted/declined applicants stay visible
      // after it closes, not just while it's live).
      final withApplications = requirements
          .where((r) => r.status != JobStatus.pendingReview)
          .toList();
      final applicationLists = await Future.wait(
          withApplications.map((r) => repo.listApplications(r.id)));
      if (!mounted) return;
      setState(() {
        _requirements = requirements;
        _applicationsByJobId = {
          for (var i = 0; i < withApplications.length; i++)
            withApplications[i].id: applicationLists[i],
        };
      });
    } on ApiException catch (e) {
      if (mounted && !silent) setState(() => _error = e.message);
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  Future<void> _accept(String jobId, String applicationId) async {
    Analytics.tap('individual', 'requirement_posted', 'accept_candidate');
    setState(() => _decidingApplicationId.add(applicationId));
    var accepted = false;
    try {
      await ref.read(individualRepositoryProvider).decideApplication(
          jobId, applicationId, JobApplicationStatus.accepted);
      accepted = true;
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        showVitaErrorBanner(context, e.message);
      }
    } finally {
      if (mounted) setState(() => _decidingApplicationId.remove(applicationId));
    }
    // Right after the job closes: ask for the agreed salary and start date,
    // which are sent to the caregiver. "Fill later" leaves an
    // "Add agreed salary & start date" button on the accepted candidate.
    if (accepted && mounted) await _openAgreement(jobId, applicationId);
  }

  // ── Salary: the agreement popup after Accept, and each caregiver's own page ──

  /// The popup to confirm / edit the agreed salary and start date (also shown right
  /// after accepting a caregiver). Reloads on save.
  Future<void> _openAgreement(String jobId, String applicationId) async {
    final requirement = _requirements.where((r) => r.id == jobId).firstOrNull;
    final application = (_applicationsByJobId[jobId] ?? const <JobApplicationModel>[])
        .where((a) => a.id == applicationId)
        .firstOrNull;
    if (requirement == null || application == null || !mounted) return;
    final saved = await openAgreementFlow(context, ref,
        jobId: jobId, requirement: requirement, application: application);
    if (saved && mounted) await _load();
  }

  /// A reason is mandatory (JOB_012 is the server-side backstop) — the
  /// dialog's Confirm button stays disabled until something is typed, so
  /// there's no way to submit a reject without one.
  Future<void> _rejectWithReason(String jobId, String applicationId) async {
    Analytics.tap('individual', 'requirement_posted', 'reject_candidate');
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Decline this candidate'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 1000,
            maxLines: 3,
            onChanged: (_) => setDialogState(() {}),
            decoration: const InputDecoration(
                labelText: 'Reason (required, shown to no one but you)'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel')),
            ElevatedButton(
              onPressed: controller.text.trim().isEmpty
                  ? null
                  : () =>
                      Navigator.of(dialogContext).pop(controller.text.trim()),
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
    if (reason == null || reason.isEmpty) return;

    setState(() => _decidingApplicationId.add(applicationId));
    try {
      await ref.read(individualRepositoryProvider).decideApplication(
          jobId, applicationId, JobApplicationStatus.rejected,
          reason: reason);
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        showVitaErrorBanner(context, e.message);
      }
    } finally {
      if (mounted) setState(() => _decidingApplicationId.remove(applicationId));
    }
  }

  /// The single candidate currently under review, per the forced
  /// one-at-a-time flow — see _ApplicantsSection.
  void _viewProfile(String jobId, String applicationId) {
    final application = (_applicationsByJobId[jobId] ?? const <JobApplicationModel>[])
        .where((a) => a.id == applicationId)
        .firstOrNull;
    Analytics.tap('individual', 'requirement_posted', 'view_candidate_profile');
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CaregiverProfileViewScreen(
          fetchProfile: () => ref
              .read(individualRepositoryProvider)
              .getApplicantProfile(jobId, applicationId),
          // The patient writes (or changes) their feedback about this caregiver right on the profile.
          feedbackBuilder: application == null
              ? null
              : (_) => ProfileFeedback(jobId: jobId, application: application, onSaved: _load),
        ),
      ),
    );
  }

  /// Allowed at any point in the requirement's lifecycle — regardless of
  /// applications, and regardless of whether it's already closed by an
  /// acceptance (see the backend's JOB_015, which only blocks cancelling
  /// something already rejected/cancelled). Confirmed first since it's
  /// irreversible and, when candidates are involved, notifies them by
  /// rejecting their application.
  /// "Make it live again" (offered while a caregiver is accepted and the job is
  /// closed): the job goes back in front of caregivers so more can apply. Nobody
  /// already accepted or applied is rejected.
  Future<void> _makeLiveAgain(JobModel requirement) async {
    Analytics.tap('individual', 'requirement_posted', 'make_live_again');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Unhide and Make it Live?'),
        content: Text(
          'Caregivers will see this job again and can apply. '
          'Caregivers you have already accepted stay accepted.'
          '${requirement.isCancelled ? ' Candidates who were rejected when you hid the job can apply again.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Yes, unhide it'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(individualRepositoryProvider).makeLiveAgain(requirement.id);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('The job is live again.')),
        );
      }
    } on ApiException catch (e) {
      if (mounted) showVitaErrorBanner(context, e.message);
    }
  }

  Future<void> _cancelRequirement(JobModel requirement) async {
    Analytics.tap('individual', 'requirement_posted', 'cancel_requirement');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hide this job for new applications?'),
        content: const Text(
          'The job will be hidden and caregivers will no longer see it. Candidates who applied '
          'but are not accepted will be rejected. Caregivers you have already accepted stay '
          'accepted. You can unhide it and make it live again at any time.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('No, keep it live')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Yes, hide it',
                style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref
          .read(individualRepositoryProvider)
          .cancelRequirement(requirement.id);
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        showVitaErrorBanner(context, e.message);
      }
    }
  }

  /// An individual account only ever has one requirement in its whole
  /// history (see "Registration IS posting" in CLAUDE.md), so there is no
  /// reason to hide anything behind a toggle — every requirement found is
  /// always shown directly.
  Widget _buildCard(JobModel requirement) {
    return _RequirementCard(
      requirement: requirement,
      applications: _applicationsByJobId[requirement.id] ?? const [],
      decidingApplicationId: _decidingApplicationId,
      onAccept: (applicationId) => _accept(requirement.id, applicationId),
      onReject: (applicationId) =>
          _rejectWithReason(requirement.id, applicationId),
      onViewProfile: (applicationId) =>
          _viewProfile(requirement.id, applicationId),
      onSetAgreement: (applicationId) =>
          _openAgreement(requirement.id, applicationId),
      onCancel: () => _cancelRequirement(requirement),
      onMakeLive: () => _makeLiveAgain(requirement),
      onSaved: _load,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: VitaAppBar(
        title: 'Requirement Posted',
        onTripleTap: () => logoutAndNavigateToLogin(context, ref),
        actions: individualAppBarActions(showBell: true),
      ),
      backgroundColor: AppColors.background,
      bottomNavigationBar: const NurseNowBottomNav(currentIndex: 1),
      // Change 1: default text on this page is dark green (explicit colours, buttons and the app bar are untouched).
      body: DefaultTextStyle.merge(
        style: kGreenTextChange1 ? const TextStyle(color: kGreenText) : const TextStyle(),
        child: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: _loading
              ? const Center(child: VitaLoadingIndicator())
              : ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    if (_error != null)
                      Text(_error!,
                          style: const TextStyle(color: AppColors.error)),
                    if (_requirements.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                        child: Text(
                          "You don't have any requirements posted yet.",
                          textAlign: TextAlign.center,
                          style: TextStyle(color: kPageMutedText),
                        ),
                      )
                    else
                      for (final requirement in _requirements) ...[
                        _buildCard(requirement),
                        const SizedBox(height: AppSpacing.md),
                      ],
                    // Once candidates are applying, the app is clearly working: a gentle
                    // reminder that a friend or relative could use it too.
                    if (_applicationsByJobId.values.any((applications) => applications.isNotEmpty))
                      const ShareAppCard(
                        audience: ShareAudience.individual,
                        flow: 'individual',
                        screen: 'requirement_posted',
                        compact: true,
                      ),
                  ],
                ),
        ),
        ),
      ),
    );
  }
}

String _capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);


class _RequirementCard extends ConsumerStatefulWidget {
  final JobModel requirement;
  final List<JobApplicationModel> applications;
  final Set<String> decidingApplicationId;
  final void Function(String applicationId) onAccept;
  final void Function(String applicationId) onReject;
  final void Function(String applicationId) onViewProfile;
  final void Function(String applicationId) onSetAgreement;
  final VoidCallback onCancel;
  final VoidCallback onMakeLive;
  final VoidCallback onSaved;

  const _RequirementCard({
    required this.requirement,
    required this.applications,
    required this.decidingApplicationId,
    required this.onAccept,
    required this.onReject,
    required this.onViewProfile,
    required this.onSetAgreement,
    required this.onCancel,
    required this.onMakeLive,
    required this.onSaved,
  });

  @override
  ConsumerState<_RequirementCard> createState() => _RequirementCardState();
}

class _RequirementCardState extends ConsumerState<_RequirementCard> {
  // --- Inline edit state, pre-filled from widget.requirement in initState
  // and submitted via editRequirement on Save — replaces the old
  // standalone EditRequirementScreen entirely; every field is always shown
  // and always editable right here on the card (disabled, not hidden,
  // while locked — see _hasActiveApplication). Field set/order/validation
  // mirrors the old PostRequirementScreen/EditRequirementScreen exactly. ---
  final _patientNameController = TextEditingController();
  final _ageController = TextEditingController();
  String? _gender;
  final _weightController = TextEditingController();
  String? _feedingType;
  final List<String> _medicalConditions = [_noneMedicalCondition];
  final _medicalConditionOtherController = TextEditingController();
  final List<String> _toiletAssistance = [];
  final _toiletAssistanceOtherController = TextEditingController();
  String? _city;
  final _areaController = TextEditingController();
  String? _dutyType;
  // Only used when AdHoc is picked under Hours Care Needed.
  int? _adhocHours;
  String? _adhocTime;
  String? _careDuration;
  final List<String> _languages = [_noPreferenceLanguage];
  String? _preferredGender;
  String? _preferredReligion;
  final _salaryController = TextEditingController();
  /// A saved salary someone else set (see _classifySavedSalary); null while the salary is the system's own suggestion.
  String? _customSalaryFloor;
  String? _lastAutoSuggestedSalary;
  List<RateCardModel> _rateCards = const [];

  bool _saving = false;
  String? _error;

  final _patientNameFocusNode = FocusNode();
  final _ageFocusNode = FocusNode();
  final _weightFocusNode = FocusNode();
  final _areaFocusNode = FocusNode();

  final _patientDetailsSectionKey = GlobalKey();
  final _carePreferencesSectionKey = GlobalKey();
  final _patientNameKey = GlobalKey();
  final _ageKey = GlobalKey();
  final _genderKey = GlobalKey();
  final _weightKey = GlobalKey();
  final _cityKey = GlobalKey();
  final _areaKey = GlobalKey();
  final _dutyTypeKey = GlobalKey();
  final _careDurationKey = GlobalKey();
  final _toiletAssistanceKey = GlobalKey();
  final _feedingTypeKey = GlobalKey();
  final _salaryKey = GlobalKey();

  bool _showValidationErrors = false;

  // Collapsed by default — the card already shows status/applicants/salary
  // up front; these two sections are opened on demand rather than always
  // taking up the full height of every field at once. A mandatory-field
  // validation failure force-expands whichever section the invalid field
  // lives in before focusing/scrolling to it (see _handleSavePressed) —
  // otherwise that field wouldn't be mounted for Scrollable.ensureVisible
  // to find.
  bool _patientDetailsExpanded = false;
  bool _carePreferencesExpanded = false;

  bool _isPatientDetailsField(GlobalKey key) =>
      key == _patientNameKey ||
      key == _ageKey ||
      key == _genderKey ||
      key == _weightKey ||
      key == _cityKey ||
      key == _areaKey;

  @override
  void initState() {
    super.initState();
    _populateFromRequirement();
    _loadRateCards();
  }

  @override
  void didUpdateWidget(covariant _RequirementCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Salary is read-only on this card, so a different saved value (e.g. the admin changed it and the
    // screen refreshed) is shown straight away.
    final saved = widget.requirement.salaryAmount;
    if (saved != null && saved != oldWidget.requirement.salaryAmount && saved != _salaryController.text) {
      setState(() {
        _salaryController.text = saved;
        _lastAutoSuggestedSalary = null;
        _customSalaryFloor = null;
        _classifySavedSalary(saved);
      });
    }
  }

  /// Fills every field from [widget.requirement] — called once from
  /// initState. Per-field reverts (the cross button next to whichever
  /// field was touched — see _revertAge/_revertGender/etc.) only reset
  /// that one field, not the whole form; there's no "discard everything"
  /// action any more.
  void _populateFromRequirement() {
    final job = widget.requirement;
    final cr = job.careReceiver;
    _medicalConditions
      ..clear()
      ..add(_noneMedicalCondition);
    _toiletAssistance.clear();
    _languages
      ..clear()
      ..add(_noPreferenceLanguage);
    if (cr != null) {
      _patientNameController.text = cr.patientName ?? '';
      _ageController.text = cr.age.toString();
      _gender = cr.gender;
      _weightController.text = cr.weightKg.toString();
      _feedingType = _feedingToUi(cr.feedingType);
      if (cr.hasMedicalCondition && cr.medicalConditions.isNotEmpty) {
        _medicalConditions
          ..clear()
          ..addAll(cr.medicalConditions);
      }
      _medicalConditionOtherController.text = cr.medicalConditionOther ?? '';
      _toiletAssistance.addAll(cr.toiletAssistance.map(_toiletToUi));
      _toiletAssistanceOtherController.text = cr.toiletAssistanceOther ?? '';
    } else {
      _patientNameController.clear();
      _ageController.clear();
      _gender = null;
      _weightController.clear();
      _feedingType = null;
      _medicalConditionOtherController.clear();
      _toiletAssistanceOtherController.clear();
    }
    _city = job.city;
    _areaController.text = job.area ?? '';
    _dutyType = job.dutyType;
    _adhocHours = job.adhocHours;
    _adhocTime = (job.startTime != null && job.startTime!.length >= 5) ? job.startTime!.substring(0, 5) : null;
    _careDuration = job.careDuration;
    if (job.languages.isNotEmpty) {
      _languages
        ..clear()
        ..addAll(job.languages);
    }
    _preferredGender = job.preferredGender;
    _preferredReligion = job.preferredReligion;
    _salaryController.text = job.salaryAmount ?? '';
  }

  // --- Per-field dirty checks + reverts, each field compared only against
  // its own original value on widget.requirement — these back the inline
  // tick/cross controls shown right next to whichever field was actually
  // touched (see _fieldControls), rather than one consolidated Save/Discard
  // pair far below a long form. The tick on every field triggers the same
  // _handleSavePressed (there's no partial-field save endpoint — Save
  // always submits the form's full current state); the cross only reverts
  // that one field. ---
  bool get _isPatientNameDirty {
    final cr = widget.requirement.careReceiver;
    return cr != null && _patientNameController.text != (cr.patientName ?? '');
  }

  void _revertPatientName() => setState(() {
        final cr = widget.requirement.careReceiver;
        if (cr != null) _patientNameController.text = cr.patientName ?? '';
      });

  bool get _isAgeDirty {
    final cr = widget.requirement.careReceiver;
    return cr != null && _ageController.text != cr.age.toString();
  }

  void _revertAge() => setState(() {
        final cr = widget.requirement.careReceiver;
        if (cr != null) _ageController.text = cr.age.toString();
      });

  bool get _isGenderDirty {
    final cr = widget.requirement.careReceiver;
    return cr != null && _gender != cr.gender;
  }

  void _revertGender() => setState(() => _gender = widget.requirement.careReceiver?.gender);

  bool get _isWeightDirty {
    final cr = widget.requirement.careReceiver;
    return cr != null && _weightController.text != cr.weightKg.toString();
  }

  void _revertWeight() => setState(() {
        final cr = widget.requirement.careReceiver;
        if (cr != null) _weightController.text = cr.weightKg.toString();
      });

  bool get _isCityDirty => _city != widget.requirement.city;

  void _revertCity() => setState(() => _city = widget.requirement.city);

  bool get _isAreaDirty => _areaController.text != (widget.requirement.area ?? '');

  void _revertArea() => setState(() => _areaController.text = widget.requirement.area ?? '');

  bool get _isMedicalConditionDirty {
    final cr = widget.requirement.careReceiver;
    if (cr == null) return false;
    final original = cr.hasMedicalCondition && cr.medicalConditions.isNotEmpty
        ? cr.medicalConditions.toSet()
        : {_noneMedicalCondition};
    return !setEquals(_medicalConditions.toSet(), original) ||
        _medicalConditionOtherController.text != (cr.medicalConditionOther ?? '');
  }

  void _revertMedicalCondition() => setState(() {
        final cr = widget.requirement.careReceiver;
        _medicalConditions.clear();
        if (cr != null && cr.hasMedicalCondition && cr.medicalConditions.isNotEmpty) {
          _medicalConditions.addAll(cr.medicalConditions);
        } else {
          _medicalConditions.add(_noneMedicalCondition);
        }
        _medicalConditionOtherController.text = cr?.medicalConditionOther ?? '';
        _refreshSuggestedSalary();
      });

  String? get _savedAdhocTime {
    final t = widget.requirement.startTime;
    return (t != null && t.length >= 5) ? t.substring(0, 5) : null;
  }

  bool get _isDutyTypeDirty =>
      _dutyType != widget.requirement.dutyType ||
      (_dutyType == DutyType.adhoc &&
          (_adhocHours != widget.requirement.adhocHours || _adhocTime != _savedAdhocTime));

  void _revertDutyType() => setState(() {
        _dutyType = widget.requirement.dutyType;
        _adhocHours = widget.requirement.adhocHours;
        _adhocTime = _savedAdhocTime;
      });

  bool get _isCareDurationDirty => _careDuration != widget.requirement.careDuration;

  void _revertCareDuration() => setState(() {
        _careDuration = widget.requirement.careDuration;
        _refreshSuggestedSalary();
      });

  bool get _isToiletAssistanceDirty {
    final cr = widget.requirement.careReceiver;
    if (cr == null) return false;
    return !setEquals(_toiletAssistance.toSet(), cr.toiletAssistance.map(_toiletToUi).toSet()) ||
        _toiletAssistanceOtherController.text != (cr.toiletAssistanceOther ?? '');
  }

  void _revertToiletAssistance() => setState(() {
        final cr = widget.requirement.careReceiver;
        _toiletAssistance.clear();
        if (cr != null) _toiletAssistance.addAll(cr.toiletAssistance.map(_toiletToUi));
        _toiletAssistanceOtherController.text = cr?.toiletAssistanceOther ?? '';
        _refreshSuggestedSalary();
      });

  bool get _isFeedingTypeDirty {
    final cr = widget.requirement.careReceiver;
    return cr != null && _feedingType != _feedingToUi(cr.feedingType);
  }

  void _revertFeedingType() => setState(() {
        _feedingType = _feedingToUi(widget.requirement.careReceiver?.feedingType);
        _refreshSuggestedSalary();
      });

  bool get _isPreferredGenderDirty => _effectivePreferredGender != widget.requirement.preferredGender;

  void _revertPreferredGender() => setState(() => _preferredGender = widget.requirement.preferredGender);

  /// Compact tick/cross pair shown right next to a field once it differs
  /// from what's actually saved — null (nothing rendered) otherwise. Tick
  /// always runs the same full-form [_handleSavePressed]; cross reverts
  /// only this one field via [onRevert].
  Widget? _fieldControls(String fieldName, bool dirty, VoidCallback onRevert) {
    if (!dirty) return null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: Key('$fieldName-save'),
          icon: const Icon(Icons.check_circle, color: AppColors.success),
          tooltip: 'Save changes',
          visualDensity: VisualDensity.compact,
          onPressed: _saving ? null : _handleSavePressed,
        ),
        IconButton(
          key: Key('$fieldName-discard'),
          icon: const Icon(Icons.cancel, color: AppColors.error),
          tooltip: 'Discard this change',
          visualDensity: VisualDensity.compact,
          onPressed: _saving ? null : onRevert,
        ),
      ],
    );
  }

  @override
  void dispose() {
    _patientNameController.dispose();
    _ageController.dispose();
    _weightController.dispose();
    _medicalConditionOtherController.dispose();
    _toiletAssistanceOtherController.dispose();
    _areaController.dispose();
    _salaryController.dispose();
    _patientNameFocusNode.dispose();
    _ageFocusNode.dispose();
    _weightFocusNode.dispose();
    _areaFocusNode.dispose();
    super.dispose();
  }

  /// Fire-and-forget, called once from initState — fetches the Rate Card.
  /// The saved salary_amount is never replaced by it (an admin may have changed it);
  /// the suggestion only fills an empty field. Fails open: a network error just leaves
  /// the saved salary untouched. After this, further care-need changes go through
  /// _refreshSuggestedSalary, which only re-derives a salary that is still the system's own suggestion.
  Future<void> _loadRateCards() async {
    try {
      final rateCards = await ref.read(rateCardRepositoryProvider).get();
      if (!mounted) return;
      setState(() => _rateCards = rateCards);
      final careReceiver = _careReceiverForTierDerivation;
      final careDuration = _careDuration;
      if (careReceiver == null || careDuration == null) return;
      final tier = deriveCareTier(careReceiver);
      final frequency = frequencyForCareDuration(careDuration);
      final suggestion = suggestedRate(_rateCards, tier, frequency);
      if (suggestion != null) {
        setState(() {
          // The saved salary wins — it may have been set by an admin, so the Rate Card must not
          // replace it. The suggestion only fills an empty field, and when the saved salary IS the
          // suggestion it is remembered as such so later care-need changes can still re-derive it.
          if (_salaryController.text.isEmpty) {
            _salaryController.text = suggestion;
            _lastAutoSuggestedSalary = suggestion;
          } else {
            _classifySavedSalary(_salaryController.text);
          }
        });
      }
    } catch (_) {
      // Fail open — see doc comment above.
    }
  }

  /// The Rate Card figure for the care needs currently on the card (null until the Rate Card is loaded).
  String? _currentSuggestion() {
    final careReceiver = _careReceiverForTierDerivation;
    final careDuration = _careDuration;
    if (careReceiver == null || careDuration == null) return null;
    return suggestedRate(_rateCards, deriveCareTier(careReceiver), frequencyForCareDuration(careDuration));
  }

  /// Decides whether the saved salary is the system's own suggestion (re-derived freely as care needs
  /// change) or one somebody else set (e.g. an admin) — which becomes a floor: it is kept, and only
  /// raised when the care needs call for a higher rate, never lowered.
  void _classifySavedSalary(String saved) {
    final suggestion = _currentSuggestion();
    if (suggestion == null || saved.isEmpty) return;
    if (saved == suggestion) {
      _lastAutoSuggestedSalary = suggestion;
      _customSalaryFloor = null;
    } else {
      _customSalaryFloor = saved;
      _lastAutoSuggestedSalary = null;
    }
  }

  void _refreshSuggestedSalary() {
    final careDuration = _careDuration;
    final suggestion = _currentSuggestion();
    if (careDuration == null || suggestion == null) return;
    final frequency = frequencyForCareDuration(careDuration);
    // A salary in a different unit (per day vs per month, because the care duration changed) can't be
    // compared, so it is simply re-derived.
    final sameUnit = widget.requirement.frequencyOfCare == frequency;
    final floor = _customSalaryFloor;
    if (floor != null && sameUnit) {
      final floorAmount = _salaryAmount(floor);
      final suggestedAmount = _salaryAmount(suggestion);
      final higher = floorAmount != null && suggestedAmount != null && suggestedAmount > floorAmount;
      _salaryController.text = higher ? suggestion : floor;
      return;
    }
    if (floor != null) _customSalaryFloor = null;
    if (_salaryController.text.isEmpty || _salaryController.text == _lastAutoSuggestedSalary || !sameUnit) {
      _salaryController.text = suggestion;
      _lastAutoSuggestedSalary = suggestion;
    }
  }

  /// The first number in a salary text ("26000 pm/867 per day..." -> 26000, "1,800" -> 1800); null if none.
  static int? _salaryAmount(String text) {
    final match = RegExp(r'\d[\d,]*').firstMatch(text);
    return match == null ? null : int.tryParse(match.group(0)!.replaceAll(',', ''));
  }

  /// Rebuilds a CareReceiverModel from whatever's currently live-edited on
  /// this card (toilet assistance, feeding type, medical condition), mixed
  /// with the field this card never edits (vitals monitoring) preserved
  /// from the original — so the derived tier always reflects the latest
  /// in-progress edits, not a stale snapshot from when first posted.
  // The dropdown's "None" is never sent anywhere — it means the same as
  // independent toileting / oral feeding.
  String get _effectiveFeedingType =>
      _feedingType == null || _feedingType == _noneFeedingType ? FeedingType.oralFeeding : _feedingType!;
  List<String> get _effectiveToiletAssistance =>
      _toiletAssistance.contains(_noneToiletAssistance) ? const [ToiletAssistance.independent] : _toiletAssistance;

  CareReceiverModel? get _careReceiverForTierDerivation {
    final cr = widget.requirement.careReceiver;
    if (cr == null) return null;
    return CareReceiverModel(
      id: cr.id,
      age: cr.age,
      gender: cr.gender,
      weightKg: cr.weightKg,
      feedingType: _effectiveFeedingType,
      hasMedicalCondition: !_medicalConditions.contains(_noneMedicalCondition),
      medicalConditions: _medicalConditions.contains(_noneMedicalCondition) ? [] : _medicalConditions,
      toiletAssistance: _effectiveToiletAssistance,
      requiresVitalMonitoring: cr.requiresVitalMonitoring,
      vitalMonitoringTypes: cr.vitalMonitoringTypes,
    );
  }

  String? get _derivedFrequencyOfCare =>
      _careDuration == null ? null : frequencyForCareDuration(_careDuration!);

  int? get _age => int.tryParse(_ageController.text.trim());
  int? get _weightKg => int.tryParse(_weightController.text.trim());

  bool get _isPatientNameValid => Validators.isValidName(_patientNameController.text.trim());
  bool get _isAgeValid => _age != null && _age! >= 1 && _age! <= 120;
  bool get _isGenderValid => _gender != null;
  bool get _isWeightValid => _weightKg != null && _weightKg! >= 1 && _weightKg! <= 300;
  bool get _isCityValid => _city != null;
  bool get _isAreaValid => _areaController.text.trim().isNotEmpty;
  bool get _isDutyTypeValid =>
      _dutyType != null && (_dutyType != DutyType.adhoc || AdhocDutyFields.isComplete(_adhocHours, _adhocTime));
  bool get _isCareDurationValid => _careDuration != null;
  bool get _isToiletAssistanceValid => _toiletAssistance.isNotEmpty;
  bool get _isFeedingTypeValid => _feedingType != null;
  bool get _isSalaryValid => _salaryController.text.trim().isNotEmpty;

  bool get _showGenderMismatchWarning => _gender == Gender.male && _effectivePreferredGender == Gender.female;
  bool get _showShortTermDurationWarning =>
      _careDuration == CareDuration.fewDays || _careDuration == CareDuration.fewWeeks;

  bool get _canSave =>
      !_saving &&
      _isPatientNameValid &&
      _isAgeValid &&
      _isGenderValid &&
      _isWeightValid &&
      _isCityValid &&
      _isAreaValid &&
      _isDutyTypeValid &&
      _isCareDurationValid &&
      _isToiletAssistanceValid &&
      _isFeedingTypeValid &&
      _isSalaryValid;

  List<_MandatoryField> get _mandatoryFieldsInOrder => [
        _MandatoryField(_patientNameKey, _isPatientNameValid, focusNode: _patientNameFocusNode),
        _MandatoryField(_ageKey, _isAgeValid, focusNode: _ageFocusNode),
        _MandatoryField(_genderKey, _isGenderValid),
        _MandatoryField(_weightKey, _isWeightValid, focusNode: _weightFocusNode),
        _MandatoryField(_cityKey, _isCityValid),
        _MandatoryField(_areaKey, _isAreaValid, focusNode: _areaFocusNode),
        _MandatoryField(_dutyTypeKey, _isDutyTypeValid),
        _MandatoryField(_careDurationKey, _isCareDurationValid),
        _MandatoryField(_toiletAssistanceKey, _isToiletAssistanceValid),
        _MandatoryField(_feedingTypeKey, _isFeedingTypeValid),
        _MandatoryField(_salaryKey, _isSalaryValid),
      ];

  // Pregnancy/Japa care is always by a female caregiver (and is always
  // Critical Care — see deriveCareTier), so the Preferred Caregiver Gender
  // field is forced to Female and locked while it is selected.
  bool get _isPregnancyJapa => _medicalConditions.contains(MedicalCondition.pregnancyJapa);
  String? get _effectivePreferredGender => _isPregnancyJapa ? Gender.female : _preferredGender;

  void _applyMedicalConditionSelection(List<String> next) {
    final added = next.where((c) => !_medicalConditions.contains(c));
    final removed = _medicalConditions.where((c) => !next.contains(c));
    if (added.contains(_noneMedicalCondition)) {
      _medicalConditions
        ..clear()
        ..add(_noneMedicalCondition);
    } else if (added.isNotEmpty) {
      _medicalConditions
        ..clear()
        ..addAll(next.where((c) => c != _noneMedicalCondition));
    } else if (removed.isNotEmpty) {
      final remaining = next.where((c) => c != _noneMedicalCondition).toList();
      _medicalConditions
        ..clear()
        ..addAll(remaining.isEmpty ? [_noneMedicalCondition] : remaining);
    }
  }

  Future<void> _handleSavePressed() async {
    if (_saving) return;
    if (!_canSave) {
      setState(() => _showValidationErrors = true);
      _MandatoryField? firstInvalid;
      for (final field in _mandatoryFieldsInOrder) {
        if (!field.isValid) {
          firstInvalid = field;
          break;
        }
      }
      if (firstInvalid != null) {
        final target = firstInvalid;
        // Force open whichever section the invalid field lives in — a
        // collapsed section's fields aren't mounted, so the focus/scroll
        // below would otherwise find nothing. setState here lands in the
        // same frame the addPostFrameCallback below fires after.
        if (_isPatientDetailsField(target.key)) {
          if (!_patientDetailsExpanded) setState(() => _patientDetailsExpanded = true);
        } else if (!_carePreferencesExpanded) {
          setState(() => _carePreferencesExpanded = true);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          target.focusNode?.requestFocus();
          if (target.focusNode != null) {
            await Future.delayed(const Duration(milliseconds: 300));
          }
          final ctx = target.key.currentContext;
          if (ctx != null && ctx.mounted) {
            await Scrollable.ensureVisible(
              ctx,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
              alignment: 0.1,
            );
          }
        });
      }
      return;
    }
    if (_hasActiveApplication) {
      final confirmed = await _confirmModifyWithActiveApplicants();
      if (!confirmed) return;
    }
    await _save();
  }

  /// Shown only once the edit is otherwise valid and ready to save, and
  /// only when a candidate has already applied/been accepted — editing is
  /// always allowed (no backend lock any more), but changing the
  /// requirement out from under an existing candidate deserves a deliberate
  /// confirmation, with a nudge to actually talk to them about it first.
  Future<bool> _confirmModifyWithActiveApplicants() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Modify this requirement?'),
        content: const Text(
          'There are candidates who applied based on the current details. Are you sure you '
          'want to modify this requirement? We recommend discussing any changes with the '
          'candidates directly before saving.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('No, keep it as is'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Yes, modify'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _save() async {
    Analytics.tap('individual', 'requirement_posted', 'save_requirement_edit');
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(individualRepositoryProvider).editRequirement(
            widget.requirement.id,
            careReceiver: CareReceiverInput(
              patientName: _patientNameController.text.trim(),
              age: _age!,
              gender: _gender!,
              weightKg: _weightKg!,
              feedingType: _feedingType == null ? null : _effectiveFeedingType,
              hasMedicalCondition: !_medicalConditions.contains(_noneMedicalCondition),
              medicalConditions: _medicalConditions.contains(_noneMedicalCondition) ? null : _medicalConditions,
              medicalConditionOther: _medicalConditionOtherController.text.trim(),
              toiletAssistance: _toiletAssistance.isEmpty ? null : _effectiveToiletAssistance,
              toiletAssistanceOther: _toiletAssistanceOtherController.text.trim(),
            ),
            city: _city!,
            area: _areaController.text.trim(),
            dutyType: _dutyType!,
            adhocHours: _dutyType == DutyType.adhoc ? _adhocHours : null,
            adhocTime: _dutyType == DutyType.adhoc ? _adhocTime : null,
            careDuration: _careDuration!,
            languages: _languages.contains(_noPreferenceLanguage) ? [] : _languages,
            preferredGender: _effectivePreferredGender,
            preferredReligion: _preferredReligion,
            frequencyOfCare: _derivedFrequencyOfCare!,
            salaryAmount: _salaryController.text.trim(),
          );
      if (mounted) widget.onSaved();
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// "Edit this job": opens Patient Details and Care Preferences together and scrolls to them.
  void _editThisJob() {
    Analytics.tap('individual', 'requirement_posted', 'edit_this_job');
    setState(() {
      _patientDetailsExpanded = true;
      _carePreferencesExpanded = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = (_patientDetailsSectionKey.currentContext ?? _carePreferencesSectionKey.currentContext);
      if (ctx == null) return;
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
    });
  }

  bool get _hasAcceptedApplicant =>
      widget.applications.any((a) => a.status == JobApplicationStatus.accepted);

  /// "Hide Job for New Applications" is offered only while the job is live or in review. A closed job
  /// (accepted caregiver, or already hidden) is already off the caregivers' list, so only "Unhide and
  /// Make it Live" is shown there. The server would still accept it (JOB_015 only blocks an already
  /// cancelled or admin-rejected job).
  bool get _canCancel =>
      widget.requirement.status != JobStatus.closed &&
      !widget.requirement.isCancelled &&
      widget.requirement.rejectionReason == null;

  /// Any closed job can be put back live — closed by an acceptance or cancelled — unless the admin
  /// rejected it (mirrors the backend's JOB_015).
  bool get _canMakeLive =>
      widget.requirement.status == JobStatus.closed && widget.requirement.rejectionReason == null;

  /// Mirrors the backend's own JOB_014 check (job_applications.status IN
  /// ('applied', 'accepted')) — editing is blocked once a caregiver has
  /// responded, regardless of the requirement's own status. Rejected/
  /// completed applications never count. Every field still renders (see
  /// "show all details by default") but is disabled (IgnorePointer +
  /// reduced opacity below), not hidden.
  bool get _hasActiveApplication => widget.applications.any((a) =>
      a.status == JobApplicationStatus.applied ||
      a.status == JobApplicationStatus.accepted);

  String get _statusLabel {
    switch (widget.requirement.status) {
      case JobStatus.pendingReview:
        return 'Pending admin review';
      case JobStatus.active:
        return 'Live — visible to caregivers';
      case JobStatus.closed:
        if (widget.requirement.isCancelled) {
          return _hasAcceptedApplicant ? 'Hidden — caregiver assigned' : 'Hidden';
        }
        if (widget.requirement.rejectionReason != null) return 'Rejected';
        return _hasAcceptedApplicant ? 'Closed — caregiver assigned' : 'Closed';
      default:
        return widget.requirement.status;
    }
  }

  Color get _statusColor {
    switch (widget.requirement.status) {
      case JobStatus.pendingReview:
        return AppColors.warning;
      case JobStatus.active:
        return AppColors.success;
      case JobStatus.closed:
        if (widget.requirement.isCancelled) return AppColors.textSecondary;
        return widget.requirement.rejectionReason != null
            ? AppColors.error
            : AppColors.textSecondary;
      default:
        return AppColors.textSecondary;
    }
  }

  /// The card's own outer border — red while the job is genuinely live
  /// (active, visible to caregivers right now), grey once it's cancelled
  /// or closed in any way (including pending_review, which isn't yet
  /// visible to caregivers). A different signal from [_statusColor], which
  /// colors the status pill itself.
  Color get _cardBorderColor =>
      widget.requirement.status == JobStatus.active ? AppColors.error : AppColors.textSecondary;

  @override
  Widget build(BuildContext context) {
    final requirement = widget.requirement;
    final careReceiver = requirement.careReceiver;
    // A fixed menu, always offered — each item individually disabled (not
    // hidden) when its own precondition doesn't hold. No Edit action here
    // any more — every field is already editable directly on the card
    // below. The one slot is Reactivate (not Cancel) once the requirement
    // is cancelled — cancelling an already-cancelled one makes no sense,
    // but bringing it back does.
    final menuActions = <_MenuAction>[
      // Opens Patient Details and Care Preferences together and scrolls to them.
      _MenuAction(label: 'Edit this job', enabled: true, onSelected: _editThisJob),
      if (!_canCancel && !_canMakeLive)
        // Admin-rejected: the patient can neither cancel nor revive it.
        _MenuAction(label: 'Hide Job for New Applications (Unavailable)', enabled: false, destructive: true, onSelected: widget.onCancel)
      else ...[
        // Closed — because a caregiver was accepted, or because the patient cancelled — can
        // be made live again at any time; nobody already accepted is ever rejected by it.
        if (_canMakeLive) _MenuAction(label: 'Unhide and Make it Live', enabled: true, onSelected: widget.onMakeLive),
        // Live (or still in review, or closed by an acceptance) can be cancelled at any time:
        // candidates still waiting are rejected, accepted caregivers are left alone.
        if (_canCancel)
          _MenuAction(label: 'Hide Job for New Applications', enabled: true, destructive: true, onSelected: widget.onCancel),
      ],
    ];

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      // A wide border on a light green shade — easier for a senior citizen
      // to see and tell apart from the page background/other cards than
      // the default thin light-grey outline used elsewhere. Red while the
      // job is genuinely live (see _cardBorderColor), grey once it's
      // cancelled or closed — so the border itself signals whether this
      // posting still needs attention.
      decoration: BoxDecoration(
        // A light green wash over the whole requirement rectangle: calm and clinical,
        // like a medical form.
        color: kMedicalGreenCard,
        border: Border.all(color: _cardBorderColor, width: 2.5),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The status badge sits right next to the Job Id (small
              // margin between them) in a Wrap, not squeezed into a
              // Flexible sharing the row with the menu button — a Wrap
              // moves the badge onto its own second line when the row
              // genuinely has no room, rather than truncating a long label
              // like "Live — visible to caregivers" with "…".
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    _JobIdLine(requirement: requirement),
                    _StatusBadge(
                      label: _statusLabel,
                      color: _statusColor,
                      blink: requirement.status == JobStatus.active,
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_MenuAction>(
                icon: const Icon(Icons.more_vert),
                tooltip: 'More options',
                onSelected: (action) => action.onSelected(),
                itemBuilder: (context) => [
                  for (final action in menuActions)
                    PopupMenuItem<_MenuAction>(
                      value: action,
                      enabled: action.enabled,
                      child: Text(
                        action.label,
                        style: action.destructive && action.enabled
                            ? const TextStyle(color: AppColors.error)
                            : null,
                      ),
                    ),
                ],
              ),
            ],
          ),
          if (requirement.status == JobStatus.closed &&
              requirement.rejectionReason != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text('Reason: ${requirement.rejectionReason}',
                style: const TextStyle(color: AppColors.error)),
          ],
          const SizedBox(height: AppSpacing.sm),
          if (careReceiver != null)
            _FieldLine(
              label: 'Type Of Care',
              value: () {
                final live = _careReceiverForTierDerivation ?? careReceiver;
                final tier = deriveCareTier(live);
                return CareTier.displayNames[tier] ?? tier;
              }(),
            ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (careReceiver != null) ...[
                Expanded(
                  child: _FieldLine(
                    value: 'What You Get',
                    isLink: true,
                    onTap: () => showDialog(
                      context: context,
                      builder: (_) => ScopeOfWorkDialog(
                        tier: deriveCareTier(_careReceiverForTierDerivation ?? careReceiver),
                        repository: ref.read(scopeOfWorkRepositoryProvider),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
              ],
              Expanded(
                child: _FieldLine(
                  value: 'What You Provide',
                  isLink: true,
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => DutyRequirementsDialog(
                      dutyType: _dutyType ?? requirement.dutyType,
                      repository: ref.read(dutyRequirementsRepositoryProvider),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(height: 1),
          const SizedBox(height: AppSpacing.sm),
          // Candidates surface immediately, above the editable Patient
          // Details/Care Preferences form below — a patient/family opening
          // this card cares most about who's applied and their status, not
          // re-reading the requirement they themselves posted. Only shown
          // once the requirement has actually left pending_review (an
          // admin-unapproved posting was never visible to caregivers, so
          // it can't have any applicants yet).
          if (requirement.status != JobStatus.pendingReview) ...[
            _ApplicantsSection(
                applications: widget.applications,
                decidingApplicationId: widget.decidingApplicationId,
                onAccept: widget.onAccept,
                onReject: widget.onReject,
                onViewProfile: widget.onViewProfile,
                onSetAgreement: widget.onSetAgreement,
                perUnit: widget.requirement.frequencyOfCare == FrequencyOfCare.daily ? 'day' : 'month',
              ),
            const SizedBox(height: AppSpacing.md),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.sm),
          ],
          // Every field is always directly editable — no lock any more
          // (see "Registration IS posting" in CLAUDE.md for the Individual
          // JOB_014 relaxation). Tapping Save while a candidate has an
          // active application shows a confirmation first instead (see
          // _confirmModifyWithActiveApplicants).
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (careReceiver != null) ...[
                    SectionBox(
                      key: _patientDetailsSectionKey,
                      icon: Icons.person,
                      title: 'Patient Details',
                      collapsible: true,
                      expanded: _patientDetailsExpanded,
                      onToggle: () => setState(() => _patientDetailsExpanded = !_patientDetailsExpanded),
                      compact: true,
                      children: [
                        TextField(
                          key: _patientNameKey,
                          controller: _patientNameController,
                          focusNode: _patientNameFocusNode,
                          maxLength: Validation.nameMaxLength,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.badge),
                            labelText: "Patient's Name (Mandatory)",
                            border: const OutlineInputBorder(),
                            errorText: _showValidationErrors && !_isPatientNameValid
                                ? 'Enter the patient\'s name (letters only, max ${Validation.nameMaxLength} characters)'
                                : null,
                            suffixIcon: _fieldControls('patientName', _isPatientNameDirty, _revertPatientName),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextField(
                          key: _ageKey,
                          controller: _ageController,
                          focusNode: _ageFocusNode,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.cake),
                            labelText: "Patient's Age (Mandatory)",
                            border: const OutlineInputBorder(),
                            errorText: _showValidationErrors && !_isAgeValid ? 'Age is required (1-120)' : null,
                            suffixIcon: _fieldControls('age', _isAgeDirty, _revertAge),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        DropdownButtonFormField<String>(
                          key: _genderKey,
                          isExpanded: true,
                          initialValue: _gender,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.wc),
                            labelText: "Patient's Gender (Mandatory)",
                            border: const OutlineInputBorder(),
                            errorText: _showValidationErrors && !_isGenderValid ? 'Please select a gender' : null,
                            suffixIcon: _fieldControls('gender', _isGenderDirty, _revertGender),
                          ),
                          items: Gender.all.map((g) => DropdownMenuItem(value: g, child: Text(_capitalize(g)))).toList(),
                          onChanged: (value) => setState(() => _gender = value),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextField(
                          key: _weightKey,
                          controller: _weightController,
                          focusNode: _weightFocusNode,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.monitor_weight_outlined),
                            labelText: "Patient's Weight (kg) (Mandatory)",
                            border: const OutlineInputBorder(),
                            errorText: _showValidationErrors && !_isWeightValid ? 'Weight is required (1-300 kg)' : null,
                            suffixIcon: _fieldControls('weight', _isWeightDirty, _revertWeight),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        DropdownButtonFormField<String>(
                          key: _cityKey,
                          isExpanded: true,
                          initialValue: _city,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.location_city),
                            labelText: 'City (Mandatory)',
                            border: const OutlineInputBorder(),
                            errorText: _showValidationErrors && !_isCityValid ? 'Please select a city' : null,
                            suffixIcon: _fieldControls('city', _isCityDirty, _revertCity),
                          ),
                          items: City.all.map((c) => DropdownMenuItem(value: c, child: Text(City.displayNames[c] ?? c))).toList(),
                          onChanged: (value) => setState(() => _city = value),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        TextField(
                          key: _areaKey,
                          controller: _areaController,
                          focusNode: _areaFocusNode,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.location_on),
                            labelText: 'Area (Mandatory)',
                            border: const OutlineInputBorder(),
                            errorText: _showValidationErrors && !_isAreaValid ? 'Area is required' : null,
                            suffixIcon: _fieldControls('area', _isAreaDirty, _revertArea),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        AreaCharLimitNote(currentLength: _areaController.text.length),
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          children: [
                            const Icon(Icons.medical_information, size: 18, color: AppColors.primaryDark),
                            const SizedBox(width: AppSpacing.xs),
                            const Flexible(
                              child: Text('Medical Condition (Mandatory)', style: SectionBox.fieldGroupLabelStyle),
                            ),
                            const Spacer(),
                            if (_isMedicalConditionDirty)
                              _fieldControls('medicalCondition', true, _revertMedicalCondition)!,
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        VitaMultiSelectChips(
                          options: [_noneMedicalCondition, ...MedicalCondition.all],
                          labels: {_noneMedicalCondition: _noneMedicalConditionLabel, ...MedicalCondition.displayNames},
                          selected: _medicalConditions,
                          onChanged: (next) => setState(() {
                            _applyMedicalConditionSelection(next);
                            _refreshSuggestedSalary();
                          }),
                        ),
                        if (_medicalConditions.contains(MedicalCondition.other)) ...[
                          const SizedBox(height: AppSpacing.sm),
                          TextField(
                            controller: _medicalConditionOtherController,
                            decoration: const InputDecoration(
                              labelText: 'Please describe the other condition',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  SectionBox(
                    key: _carePreferencesSectionKey,
                    icon: Icons.tune,
                    title: 'Care Preferences',
                    collapsible: true,
                    expanded: _carePreferencesExpanded,
                    onToggle: () => setState(() => _carePreferencesExpanded = !_carePreferencesExpanded),
                    compact: true,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              key: _dutyTypeKey,
                              isExpanded: true,
                              initialValue: _dutyType,
                              decoration: InputDecoration(
                                prefixIcon: const Icon(Icons.access_time),
                                labelText: 'Hours Care Needed (Mandatory)',
                                border: const OutlineInputBorder(),
                                errorText: _showValidationErrors && _dutyType == null ? 'Please select duty hours' : null,
                                suffixIcon: _fieldControls('dutyType', _isDutyTypeDirty, _revertDutyType),
                              ),
                              items: DutyType.all
                                  .map((d) => DropdownMenuItem(value: d, child: Text(DutyType.displayNames[d] ?? d)))
                                  .toList(),
                              onChanged: (value) => setState(() => _dutyType = value),
                            ),
                          ),
                          DutyRequirementsInfoButton(dutyType: _dutyType),
                        ],
                      ),
                      if (_dutyType == DutyType.adhoc)
                        AdhocDutyFields(
                          hours: _adhocHours,
                          time: _adhocTime,
                          showErrors: _showValidationErrors,
                          onHoursChanged: (h) => setState(() => _adhocHours = h),
                          onTimeChanged: (t) => setState(() => _adhocTime = t),
                        ),
                      const SizedBox(height: AppSpacing.md),
                      DropdownButtonFormField<String>(
                        key: _careDurationKey,
                        isExpanded: true,
                        initialValue: _careDuration,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.timelapse),
                          labelText: 'How long you need the care for? (Mandatory)',
                          border: const OutlineInputBorder(),
                          errorText:
                              _showValidationErrors && !_isCareDurationValid ? 'Please select how long care is needed' : null,
                          suffixIcon: _fieldControls('careDuration', _isCareDurationDirty, _revertCareDuration),
                        ),
                        items: CareDuration.all
                            .map((d) => DropdownMenuItem(value: d, child: Text(CareDuration.displayNames[d] ?? d)))
                            .toList(),
                        onChanged: (value) => setState(() {
                          _careDuration = value;
                          _refreshSuggestedSalary();
                        }),
                      ),
                      if (_showShortTermDurationWarning) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.1),
                            border: Border.all(color: AppColors.warning),
                            borderRadius: BorderRadius.circular(AppSpacing.sm),
                          ),
                          child: const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.warning_amber, color: AppColors.warning, size: 20),
                              SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Short-term requirement',
                                      style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.bold),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Many nurses do not accept short-term assignments. You can '
                                      'continue with this requirement, but you may receive fewer '
                                      "or no applicants. If you don't find a suitable nurse, you "
                                      'may edit this to "Need for minimum a month".',
                                      style: TextStyle(color: AppColors.warning),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      DropdownButtonFormField<String>(
                        key: _toiletAssistanceKey,
                        isExpanded: true,
                        initialValue: _toiletAssistance.isEmpty ? null : _toiletAssistance.first,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.wash),
                          labelText: 'Toilet Assistance (Mandatory)',
                          border: const OutlineInputBorder(),
                          errorText:
                              _showValidationErrors && !_isToiletAssistanceValid ? 'Please select toilet assistance' : null,
                          suffixIcon: _fieldControls('toiletAssistance', _isToiletAssistanceDirty, _revertToiletAssistance),
                        ),
                        items: [
                          const DropdownMenuItem(value: _noneToiletAssistance, child: Text(_noneToiletAssistanceLabel)),
                          ...ToiletAssistance.all
                              .map((t) => DropdownMenuItem(value: t, child: Text(ToiletAssistance.displayNames[t] ?? t))),
                        ],
                        onChanged: (value) => setState(() {
                          _toiletAssistance
                            ..clear()
                            ..add(value!);
                          _refreshSuggestedSalary();
                        }),
                      ),
                      if (_toiletAssistance.contains(ToiletAssistance.others)) ...[
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: _toiletAssistanceOtherController,
                          decoration: const InputDecoration(
                            labelText: 'Please describe the other toilet assistance',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      DropdownButtonFormField<String>(
                        key: _feedingTypeKey,
                        isExpanded: true,
                        initialValue: _feedingType,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.restaurant),
                          labelText: 'Feeding/Medicine Assistance (Mandatory)',
                          border: const OutlineInputBorder(),
                          errorText:
                              _showValidationErrors && !_isFeedingTypeValid ? 'Please select feeding/medicine assistance' : null,
                          suffixIcon: _fieldControls('feedingType', _isFeedingTypeDirty, _revertFeedingType),
                        ),
                        items: [
                          const DropdownMenuItem(value: _noneFeedingType, child: Text(_noneFeedingTypeLabel)),
                          ...FeedingType.all
                              .map((f) => DropdownMenuItem(value: f, child: Text(FeedingType.displayNames[f] ?? f))),
                        ],
                        onChanged: (value) => setState(() {
                          _feedingType = value;
                          _refreshSuggestedSalary();
                        }),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      DropdownButtonFormField<String>(
                        key: ValueKey('preferredGender-$_isPregnancyJapa'),
                        isExpanded: true,
                        initialValue: _effectivePreferredGender,
                        decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.people_outline),
                            labelText: 'Preferred Caregiver Gender',
                            helperText:
                                _isPregnancyJapa ? 'Pregnancy/Japa care is always by a female caregiver.' : null,
                            border: const OutlineInputBorder(),
                            suffixIcon: _fieldControls('preferredGender', _isPreferredGenderDirty, _revertPreferredGender)),
                        items: const [
                          DropdownMenuItem(value: null, child: Text('No preference')),
                          DropdownMenuItem(value: Gender.male, child: Text('Male')),
                          DropdownMenuItem(value: Gender.female, child: Text('Female')),
                        ],
                        onChanged: _isPregnancyJapa ? null : (value) => setState(() => _preferredGender = value),
                      ),
                      if (_showGenderMismatchWarning) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Container(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.1),
                            border: Border.all(color: AppColors.warning),
                            borderRadius: BorderRadius.circular(AppSpacing.sm),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.warning_amber, color: AppColors.warning, size: 20),
                              SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: Text(
                                  'Requesting a female caregiver for a male patient reduces your chances of '
                                  'getting matched by about 90%.',
                                  style: TextStyle(color: AppColors.warning),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  // The yellow salary guidance (Rate Card figure + care tier) always sits at the
                  // bottom of the requirement, whether or not a salary was agreed with a caregiver.
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: Colors.amber,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'This is just a guidance, you must discuss it directly '
                          'with caregivers. Fees are paid directly to the '
                          'Nurse/Caregivers.',
                          style: TextStyle(
                              color: kPageText,
                              fontSize: AppTypography.caption,
                              fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        // Read-only — bold standout text, never user-typed,
                        // same as the registration form's own salary
                        // display (deliberate — see CLAUDE.md's "Account
                        // Deletion"-adjacent Connectivity Banner section
                        // and the salary-bar note under "NurseNow" for
                        // why). Still auto-filled/refreshed from the Rate
                        // Card suggestion (see _refreshSuggestedSalary,
                        // triggered on every Toilet Assistance/Feeding
                        // Type/Medical Condition/Duration change) and still
                        // what gets submitted as salary_amount on Save.
                        SizedBox(
                          key: _salaryKey,
                          width: double.infinity,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Salary (₹/${_derivedFrequencyOfCare == FrequencyOfCare.daily ? 'day' : 'month'}) — Guidance only',
                                style: const TextStyle(
                                    fontSize: AppTypography.small,
                                    fontWeight: FontWeight.w600,
                                    color: kPageText),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _salaryController.text.isEmpty ? '—' : _salaryController.text,
                                style: const TextStyle(
                                    fontSize: AppTypography.heading,
                                    fontWeight: FontWeight.w700,
                                    color: kPageText),
                              ),
                              if (_showValidationErrors && !_isSalaryValid) ...[
                                const SizedBox(height: 2),
                                const Text(
                                  'Salary is required',
                                  style: TextStyle(color: AppColors.error, fontSize: AppTypography.caption),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (careReceiver != null) ...[
                          const SizedBox(height: AppSpacing.xs),
                          _buildDerivedTierLine(),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, style: const TextStyle(color: AppColors.error)),
          ],
          // No consolidated Save/Discard bar any more — the tick/cross
          // controls are inline, right next to whichever field was
          // actually touched (see _fieldControls), so they're visible
          // without scrolling to the bottom of a long card. This is just
          // the saving spinner, shown wherever a save triggered from any
          // field is in flight.
          if (_saving) ...[
            const SizedBox(height: AppSpacing.sm),
            const Row(
              children: [
                SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: AppSpacing.sm),
                Text('Saving…', style: TextStyle(color: kPageMutedText)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// "Based on the requirements you entered, this appears to be a
  /// `<tier>`." with the tier name itself tappable — opens the Scope of
  /// Work dialog for the exact tier deriveCareTier derives from the card's
  /// current (possibly in-progress-edited) selections.
  Widget _buildDerivedTierLine() {
    final careReceiver = _careReceiverForTierDerivation;
    if (careReceiver == null) return const SizedBox.shrink();
    final tier = deriveCareTier(careReceiver);
    final tierLabel = CareTier.displayNames[tier] ?? tier;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          'Based on the requirements you entered, this appears to be a ',
          style: TextStyle(color: kPageText, fontSize: AppTypography.small),
        ),
        GestureDetector(
          onTap: () => showDialog(
            context: context,
            builder: (_) => ScopeOfWorkDialog(
              tier: tier,
              repository: ref.read(scopeOfWorkRepositoryProvider),
            ),
          ),
          child: Text(
            tierLabel,
            style: const TextStyle(
              color: kPageText,
              fontSize: AppTypography.small,
              fontWeight: FontWeight.bold,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
        const Text('.', style: TextStyle(color: kPageText, fontSize: AppTypography.small)),
      ],
    );
  }
}

/// A prominent, plain-language, color-coded status pill — the single most
/// important thing to communicate at a glance, especially for a senior
/// citizen scanning the card quickly.
/// [blink] is only ever true while the job is genuinely live (active,
/// visible to caregivers right now) — same "needs attention" signal as
/// the card's own red border (_cardBorderColor) and JobDetailCard's
/// BlinkingStartDateBadge on the caregiver-facing side.
class _StatusBadge extends StatefulWidget {
  final String label;
  final Color color;
  final bool blink;

  const _StatusBadge({required this.label, required this.color, this.blink = false});

  @override
  State<_StatusBadge> createState() => _StatusBadgeState();
}

class _StatusBadgeState extends State<_StatusBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    _opacity = Tween<double>(begin: 0.35, end: 1.0).animate(_controller);
    if (widget.blink) _controller.repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      padding:
          const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 4),
      decoration: BoxDecoration(
        color: widget.color.withValues(alpha: 0.12),
        border: Border.all(color: widget.color, width: 1.5),
        borderRadius: BorderRadius.circular(999),
      ),
      // No overflow/ellipsis — a status label wraps onto a second line
      // rather than ever being truncated with "…"; the pill's own
      // rounded-rect background grows with it (borderRadius 999 still
      // reads as fully rounded ends on a short one-line label, and as a
      // softly rounded rectangle on a wrapped two-line one).
      child: Text(widget.label,
          style: TextStyle(
              color: widget.color, fontWeight: FontWeight.bold, fontSize: AppTypography.subtitle)),
    );
    if (!widget.blink) return badge;
    return FadeTransition(opacity: _opacity, child: badge);
  }
}

/// A single "More options" menu action — [enabled] mirrors the same
/// preconditions the old primary-button/secondary-menu split used to
/// enforce (JOB_014 for editing, the one-live-requirement rule for Post
/// Similar, JOB_015 for cancelling), just always rendered as one of a
/// fixed 3-item menu rather than conditionally shown/hidden.
class _MenuAction {
  final String label;
  final bool enabled;
  final bool destructive;
  final VoidCallback onSelected;

  const _MenuAction({
    required this.label,
    required this.enabled,
    this.destructive = false,
    required this.onSelected,
  });
}

// The label portion (before the colon) of every field line — "Job Id",
// "Type Of Care", "Salary Guidance Range", "Scope Of Work", "Duty
// Requirements" — is bold black, distinct from the dark green value that
// follows it.
const _fieldLabelStyle = TextStyle(
    fontSize: AppTypography.body, color: kPageText, fontWeight: FontWeight.bold);
const _fieldValueStyle = TextStyle(
    fontSize: AppTypography.body, color: kPageText, fontWeight: FontWeight.bold);
const _fieldLinkStyle = TextStyle(
    fontSize: AppTypography.body,
    color: kPageText,
    fontWeight: FontWeight.w700,
    decoration: TextDecoration.underline);

/// The card's primary identifier — the job's real display id, set apart
/// from the "Job Id" label (bold black, like every other field label) in
/// its own larger bold green, same visual weight a hospital chart gives a
/// record/MRN number.
class _JobIdLine extends StatelessWidget {
  final JobModel requirement;

  const _JobIdLine({required this.requirement});

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'Job Id: ', style: _fieldLabelStyle),
          TextSpan(
            text: jobDisplayId(requirement),
            style: const TextStyle(
                fontSize: AppTypography.subtitle, fontWeight: FontWeight.bold, color: kPageText),
          ),
        ],
      ),
    );
  }
}

/// A single, uniformly-styled "Label: Value" record line — the value is
/// either plain text or, when [isLink] is set, a tappable "Click Here"
/// styled like a link, opening whatever [onTap] shows (the derived Scope
/// of Work or Duty Requirements popup). Consistent font size/weight/color
/// across every line of this shape, so the card reads like a clean record
/// rather than a mix of ad hoc chip styles.
class _FieldLine extends StatelessWidget {
  /// Null renders just [value] on its own (no "label: " prefix) — used for
  /// the Scope Of Work/Duty Requirements links, which are now a single
  /// clickable phrase ("What You Get"/"What You Provide") rather than a
  /// label followed by a separate "Click Here".
  final String? label;
  final String value;
  final bool isLink;
  final VoidCallback? onTap;

  const _FieldLine({
    this.label,
    required this.value,
    this.isLink = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final baseValueStyle = isLink ? _fieldLinkStyle : _fieldValueStyle;
    final text = Text.rich(
      TextSpan(
        children: [
          if (label != null) TextSpan(text: '$label: ', style: _fieldLabelStyle),
          TextSpan(text: value, style: baseValueStyle),
        ],
      ),
    );
    if (onTap == null) return text;
    return InkWell(onTap: onTap, child: text);
  }
}

/// Shows the total applicant count up front, then every applicant — no
/// candidate's profile/phone is ever hidden, whichever side rejected them
/// (or if the caregiver closed an accepted engagement themselves): the
/// patient/family can always look them up and reconsider. At most one
/// candidate can be `accepted` at a time (JOB_016 backstops this
/// server-side) — the accepted one is pinned to the top; while anyone is
/// accepted, no other candidate offers an Accept action (not even a
/// candidate this account or the caregiver had previously rejected) until
/// that acceptance is undone. Rejecting (declining an undecided candidate,
/// or undoing an acceptance) always requires a reason — see
/// _rejectWithReason.
class _ApplicantsSection extends StatefulWidget {
  final List<JobApplicationModel> applications;
  final Set<String> decidingApplicationId;
  final void Function(String applicationId) onAccept;
  final void Function(String applicationId) onReject;
  final void Function(String applicationId) onViewProfile;
  final void Function(String applicationId) onSetAgreement;
  final String perUnit;

  const _ApplicantsSection({
    required this.applications,
    required this.decidingApplicationId,
    required this.onAccept,
    required this.onReject,
    required this.onViewProfile,
    required this.onSetAgreement,
    required this.perUnit,
  });

  @override
  State<_ApplicantsSection> createState() => _ApplicantsSectionState();
}

class _ApplicantsSectionState extends State<_ApplicantsSection> {
  /// Rejected candidates are collapsed behind one row until the patient taps it.
  bool _showRejected = false;

  /// One candidate's tile plus the gap under it.
  List<Widget> _tile(JobApplicationModel application, bool hasAccepted) {
    return [
      _ApplicantTile(
        application: application,
        isDeciding: widget.decidingApplicationId.contains(application.id),
        // Several caregivers can be accepted on one job, so anyone not already
        // accepted can be accepted — "Accept Anyway" for a previously rejected or
        // completed candidate. Not once the job is permanently cancelled.
        canAccept: application.status != JobApplicationStatus.accepted,
        // An undecided candidate can always be declined; an accepted one can always
        // be rejected (ending that engagement).
        canReject: application.status == JobApplicationStatus.applied ||
            application.status == JobApplicationStatus.accepted,
        onAccept: () => widget.onAccept(application.id),
        onReject: () => widget.onReject(application.id),
        onViewProfile: () => widget.onViewProfile(application.id),
        onSetAgreement: () => widget.onSetAgreement(application.id),
        perUnit: widget.perUnit,
      ),
      const SizedBox(height: AppSpacing.sm),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final hasAccepted = widget.applications
        .any((a) => a.status == JobApplicationStatus.accepted);
    final awaitingCount = widget.applications
        .where((a) => a.status == JobApplicationStatus.applied)
        .length;

    // Accepted candidate first (the one engagement that matters most right
    // now), then everyone else by most recent activity.
    final sorted = List<JobApplicationModel>.of(widget.applications)
      ..sort((a, b) {
        final aAccepted = a.status == JobApplicationStatus.accepted;
        final bAccepted = b.status == JobApplicationStatus.accepted;
        if (aAccepted != bAccepted) return aAccepted ? -1 : 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });

    final rejected =
        sorted.where((a) => a.status == JobApplicationStatus.rejected).toList();
    final waiting = sorted.where((a) => a.status == JobApplicationStatus.applied).toList();
    // Accepted caregivers head the list, each as a card with their own salary and start date.
    // The earliest accepted comes first.
    final defaultUnit = widget.perUnit == 'day' ? 'daily' : 'monthly';
    final accepted = sorted.where((a) => a.status == JobApplicationStatus.accepted).toList()
      // Earliest accepted first; the name breaks a tie.
      ..sort((a, b) {
        final da = a.acceptedAt;
        final db = b.acceptedAt;
        if (da == null && db == null) return a.fullName.compareTo(b.fullName);
        if (da == null) return 1;
        if (db == null) return -1;
        final byTime = da.compareTo(db);
        return byTime != 0 ? byTime : a.fullName.compareTo(b.fullName);
      });
    final completedOnes = sorted.where((a) => a.status == JobApplicationStatus.completed).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
            '${widget.applications.length} candidate${widget.applications.length == 1 ? '' : 's'} applied in total',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: AppSpacing.sm),
        if (widget.applications.isEmpty)
          const Text('No applicants yet.',
              style: TextStyle(color: kPageMutedText))
        else ...[
          if (awaitingCount > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                awaitingCount == 1
                    ? '1 candidate awaiting your decision'
                    : '$awaitingCount candidates awaiting your decision',
                style: const TextStyle(color: kPageText, fontWeight: FontWeight.w600),
              ),
            ),
          for (final application in accepted) ...[
            CaregiverSummaryCard(
              // Keyed per caregiver so each card keeps its own folded/unfolded state across reloads.
              key: ValueKey('caregiver-summary-${application.id}'),
              application: application,
              defaultUnit: defaultUnit,
              isDeciding: widget.decidingApplicationId.contains(application.id),
              onAddAgreement: () => widget.onSetAgreement(application.id),
              onViewProfile: () => widget.onViewProfile(application.id),
              onReject: () => widget.onReject(application.id),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (waiting.isEmpty && rejected.isEmpty && completedOnes.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text('No other candidates waiting.', key: Key('no-other-candidates'), style: TextStyle(color: kPageMutedText)),
            ),
          for (final application in [...waiting, ...completedOnes]) ..._tile(application, hasAccepted),
          // Rejected candidates stay one tap away (their profile and phone are never
          // hidden), but are tucked behind a single row so they don't crowd the screen.
          if (rejected.isNotEmpty) ...[
            InkWell(
              key: const Key('rejected-toggle'),
              onTap: () => setState(() => _showRejected = !_showRejected),
              borderRadius: BorderRadius.circular(AppSpacing.sm),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
                // The same red as a rejected candidate's own tile (and the Reject button), so
                // the row that holds them reads as "the rejected ones" at a glance.
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.1),
                  border: Border.all(color: AppColors.error.withValues(alpha: 0.45)),
                  borderRadius: BorderRadius.circular(AppSpacing.sm),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.cancel_outlined, size: 18, color: AppColors.error),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Rejected candidates (${rejected.length})',
                        style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.error),
                      ),
                    ),
                    Icon(_showRejected ? Icons.expand_less : Icons.expand_more,
                        color: AppColors.error),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (_showRejected)
              for (final application in rejected)
                ..._tile(application, hasAccepted),
          ],
        ],
      ],
    );
  }
}

class _ApplicantTile extends StatelessWidget {
  final JobApplicationModel application;
  final bool isDeciding;
  final bool canAccept;
  final bool canReject;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onViewProfile;
  final VoidCallback onSetAgreement;
  final String perUnit;

  const _ApplicantTile({
    required this.application,
    required this.isDeciding,
    required this.canAccept,
    required this.canReject,
    required this.onAccept,
    required this.onReject,
    required this.onViewProfile,
    required this.onSetAgreement,
    required this.perUnit,
  });

  bool get _isAccepted => application.status == JobApplicationStatus.accepted;
  bool get _isApplied => application.status == JobApplicationStatus.applied;
  bool get _isCompleted => application.status == JobApplicationStatus.completed;
  bool get _isRejected => application.status == JobApplicationStatus.rejected;

  /// A rejected application with no decider is a caregiver's own
  /// withdrawal (closing a job they applied to before being accepted) —
  /// same `decided_by IS NULL` convention used everywhere else to tell a
  /// self-action apart from the patient's own decision.
  bool get _isRejectedByCaregiver =>
      _isRejected && application.decidedBy == null;

  /// What was agreed with this caregiver. While
  /// nothing is agreed yet (accepted caregiver), the button that opens the same popup
  /// shown after accepting. A caregiver no longer on the job keeps their past details.
  Widget _buildAgreement() {
    final salary = application.agreedSalary;
    final startDate = application.agreedStartDate;
    if (salary == null || startDate == null) {
      if (!_isAccepted) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: onSetAgreement,
            style: _compactButtonStyle,
            icon: const Icon(Icons.handshake_outlined, size: 14),
            label: const Text('Enter salary and start date'),
          ),
        ),
      );
    }
    final unit = application.agreedSalaryUnit == 'daily'
        ? 'day'
        : application.agreedSalaryUnit == 'monthly'
            ? 'month'
            : perUnit; // older rows: follow the job
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isAccepted ? 'Agreed: ₹${formatRupees(salary)} per $unit' : 'Agreed (past): ₹${formatRupees(salary)} per $unit',
            style: TextStyle(
                fontWeight: FontWeight.w600,
                color: _isAccepted ? AppColors.success : AppColors.textSecondary),
          ),
          Text(
            'Starts ${formatLongDate(startDate)}',
            // Same size as the salary line above it (it used to be the small 12 pt text).
            style: const TextStyle(color: kPageMutedText),
          ),
          // Only a caregiver still on the job can have it changed; a past one is a read-only record.
          if (_isAccepted) ...[
            const SizedBox(height: AppSpacing.xs),
            OutlinedButton.icon(
              key: const Key('tile-edit-agreement'),
              onPressed: onSetAgreement,
              style: _compactButtonStyle,
              icon: const Icon(Icons.edit_outlined, size: 14),
              label: const Text('Edit salary and start date'),
            ),
          ],
        ],
      ),
    );
  }

  String get _statusLabel {
    if (_isAccepted) return 'Accepted';
    if (_isApplied) return 'Awaiting your decision';
    if (_isCompleted) return 'Closed by Caregiver';
    if (_isRejectedByCaregiver) return 'Rejected by Caregiver';
    return _capitalize(application.status);
  }

  Color get _statusColor {
    if (_isAccepted) return AppColors.success;
    if (_isApplied) return AppColors.warning;
    if (_isRejected) return AppColors.error;
    return AppColors.textSecondary;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        // Accepted = the green of the "Accepted" text; rejected = the red of the Reject button
        // (same 10% tint), so a decided candidate reads at a glance.
        color: _isAccepted
            ? AppColors.success.withValues(alpha: 0.1)
            : _isApplied
                ? AppColors.warning.withValues(alpha: 0.08)
                : (_isRejected ? AppColors.error.withValues(alpha: 0.1) : null),
        // Amber/highlighted with a wider border — a candidate waiting on a
        // decision stands out from a plain grey/green/red decided tile at
        // a glance.
        border: Border.all(
          color: _isApplied
              ? AppColors.warning
              : _isRejected
                  ? AppColors.error.withValues(alpha: 0.45)
                  : (_statusColor == AppColors.textSecondary ? AppColors.border : _statusColor),
          width: _isApplied ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    // Tapping the name opens that person's profile (the number below opens the dialer).
                    Flexible(
                      child: InkWell(
                        key: Key('applicant-name-${application.id}'),
                        onTap: onViewProfile,
                        child: Text(application.fullName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                                decorationColor: AppColors.textSecondary)),
                      ),
                    ),
                    if (_isAccepted) ...[
                      const SizedBox(width: AppSpacing.xs),
                      const Icon(Icons.check_circle,
                          color: AppColors.success, size: 16),
                    ] else if (_isApplied) ...[
                      const SizedBox(width: AppSpacing.xs),
                      const Icon(Icons.hourglass_top,
                          color: AppColors.warning, size: 16),
                    ] else if (_isRejected) ...[
                      const SizedBox(width: AppSpacing.xs),
                      const Icon(Icons.cancel,
                          color: AppColors.error, size: 16),
                    ],
                  ],
                ),
              ),
              // Capped (not a competing-flex Expanded/Flexible) so it's
              // processed as a plain trailing child — Row gives the
              // Expanded name above ALL remaining space once this is
              // subtracted, which pins the status flush to the tile's
              // right edge rather than splitting the row 50/50. The cap
              // itself is what keeps this safe on a narrow tile: without
              // one, a long label (e.g. "Awaiting your decision") has no
              // bound at all in a Row and can overflow outright.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  _statusLabel,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: _statusColor,
                    fontWeight: (_isAccepted || _isRejected)
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ),
            ],
          ),
          // Agreed salary / start date (or the button to add them) sits right
          // under the name + Accepted row so it is the first thing seen.
          if (!isDeciding && (_isAccepted || application.agreedSalary != null)) _buildAgreement(),
          // Roomier rows: name -> phone -> activity log -> profile each get a clear gap.
          const SizedBox(height: AppSpacing.md),
          // The phone number and profile stay visible no matter the
          // outcome — rejected (by either side) or completed candidates
          // are never hidden, so the patient/family can always look them
          // up again and reconsider.
          PhoneContactRow(phone: application.phone, name: application.fullName),
          const SizedBox(height: AppSpacing.md),
          ApplicantTimeline(application),
          const SizedBox(height: AppSpacing.md),
          if (isDeciding)
            const Padding(
              padding: EdgeInsets.only(top: AppSpacing.xs),
              child: SizedBox(height: 20, width: 20, child: VitaLoadingIndicator(size: 20)),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: onViewProfile,
                  style: _compactButtonStyle,
                  icon: const Icon(Icons.person_outline, size: 14),
                  label: const Text('View Profile'),
                ),
                // Expanded + Align(centerRight), not a Spacer()+Flexible
                // pair — a Spacer and a Flexible are BOTH flex children, so
                // Flutter splits the leftover space 50/50 between them
                // regardless of how little the button group actually
                // needs, leaving it short of the tile's true right edge
                // (the same bug the status label above had before it was
                // fixed). A single Expanded absorbing everything, with
                // Align pinning its child to that region's right edge,
                // lines this group up with the status label directly above
                // it. Align also gives the Wrap inside a real bounded
                // width, so it still drops Accept/Reject to their own
                // second line rather than overflow if the tile is too
                // narrow to fit everything on one line — but Accept and
                // Reject are deliberately the same Wrap "run" (same
                // spacing, no forced break between them), so the common
                // case keeps them sitting directly next to each other on
                // one compact line rather than each button getting its own
                // row.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        if (canAccept)
                          FilledButton.icon(
                            onPressed: onAccept,
                            style: _compactButtonStyle.copyWith(
                              backgroundColor: WidgetStateProperty.all(AppColors.success),
                              foregroundColor: WidgetStateProperty.all(Colors.white),
                            ),
                            icon: const Icon(Icons.check, size: 14),
                            label: Text(
                              (_isRejected || _isCompleted) ? 'Accept Anyway' : 'Accept',
                              softWrap: false,
                              overflow: TextOverflow.visible,
                            ),
                          ),
                        if (canReject)
                          FilledButton.icon(
                            onPressed: onReject,
                            style: _compactButtonStyle.copyWith(
                              // White on red, the counterpart of Accept's white on green.
                              backgroundColor: WidgetStateProperty.all(AppColors.error),
                              foregroundColor: WidgetStateProperty.all(Colors.white),
                            ),
                            icon: const Icon(Icons.close, size: 14),
                            label: const Text('Reject'),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Shared compact styling for View Profile/Accept/Reject — the default
/// Material button padding/minimum tap target made this row (and the
/// overall applicant tile) taller than it needed to be, especially on a
/// freshly-applied candidate where both Accept and Reject are shown.
/// Shrinking padding/tap target/visual density here is what lets Accept
/// and Reject actually sit right next to each other on one line instead
/// of wrapping to a second row in the common case.
final _compactButtonStyle = ButtonStyle(
  padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 0)),
  minimumSize: WidgetStateProperty.all(Size.zero),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.compact,
);

