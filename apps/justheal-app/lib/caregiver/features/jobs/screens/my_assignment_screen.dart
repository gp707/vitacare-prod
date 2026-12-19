import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import 'package:vitacare_ui/vitacare_ui.dart';
import '../../../app/caregiver_bottom_nav.dart';
import '../../../app/logout_helper.dart';
import '../../../app/messages_bell.dart';
import '../../../app/route_for_status.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import '../../../core/utils/auto_refresh.dart';
import '../utils/live_again.dart';
import '../widgets/agreed_terms_box.dart';
import '../widgets/feedback_widgets.dart';
import '../widgets/job_detail_card.dart';
import '../widgets/job_poster_contact_card.dart';
import '../../../app/tab_back_scope.dart';
import '../widgets/job_progress_stepper.dart';
import '../widgets/job_status_chip.dart';
import 'package:nursenow_app/analytics/analytics.dart';
import 'package:nursenow_app/share/share_app_card.dart';
import 'package:nursenow_app/share/share_messages.dart';
import 'package:nursenow_app/share/share_service.dart';

/// "My Jobs" — every job/requirement this caregiver has ever gone for,
/// split into 3 sub-tabs matching the stage of that application: Applied
/// (waiting on a decision), Selected (currently accepted), and Past
/// (closed duty, rejected, or not selected). Exactly the same three
/// MyApplicationModel states CLAUDE.md documents (applied/accepted/
/// completed/rejected, decided_by_admin, applied_at) — only the layout is
/// new, split across tabs instead of one long mixed list; see
/// job_status_chip.dart/job_progress_stepper.dart for the one place that
/// derivation happens.
///
/// Data sources, one per tab:
///  - Applied: the same active-listing endpoints jobs_screen.dart (Find
///    Jobs) uses, filtered to myApplication.status == applied. A pending
///    application is still just a row on an ACTIVE job/requirement, so
///    there's no separate "my applications" endpoint for it.
///  - Selected: GET /caregiver/jobs/assigned + .../organisation-requirements/
///    assigned, filtered to status == accepted (completed rows are shown
///    on the Past tab instead, not duplicated here).
///  - Past: the new GET /caregiver/jobs/history + .../organisation-
///    requirements/history (added for this redesign so a closed job
///    doesn't silently disappear from every list once it's no longer
///    active), filtered to completed, or to rejected WITH an appliedAt
///    (i.e. a real past application, not a plain pre-apply "not
///    interested" decline — those stay only in Find Jobs' own collapsed
///    section, so they're not shown twice).
class MyAssignmentScreen extends ConsumerStatefulWidget {
  const MyAssignmentScreen({super.key});

  @override
  ConsumerState<MyAssignmentScreen> createState() => _MyAssignmentScreenState();
}

class _MyAssignmentScreenState extends ConsumerState<MyAssignmentScreen> with AutoRefresh<MyAssignmentScreen> {
  List<JobModel> _activeJobs = [];
  List<OrganisationRequirementModel> _activeRequirements = [];
  List<JobModel> _assignedJobs = [];
  List<OrganisationRequirementModel> _assignedRequirements = [];
  List<JobModel> _jobHistory = [];
  List<OrganisationRequirementModel> _requirementHistory = [];

  bool _loading = true;
  String? _errorMessage;
  final Set<String> _busyId = {};
  // Needed to decide whether a Past-tab row is still "Reapply"-eligible
  // (see _canReapply) — gender is locked from self-edit, so one fetch at
  // launch is enough; no need to re-fetch on every pull-to-refresh.
  String? _myGender;
  // The reference design's own 4 Past-tab filter chips (All/Closed Duty/
  // Not selected/Rejected — "Rejected" was originally "Withdrawn", renamed
  // so the caregiver-initiated post-apply decline uses the same term as
  // the pre-apply one), plus a 5th ("Not interested") added once plain
  // pre-apply declines moved from Find Jobs' own collapsed section into
  // this tab — the explicit way to list just those.
  String _pastFilter = _kPastAll;

  static const _kPastAll = 'all';
  static const _kPastCompleted = 'completed';
  static const _kPastNotSelected = 'not_selected';
  static const _kPastRejected = 'rejected_by_you';
  static const _kPastNotInterested = 'not_interested';

  @override
  void initState() {
    super.initState();
    _load();
    unawaited(_loadMyGender());
    startAutoRefresh();
  }

  @override
  void dispose() {
    stopAutoRefresh();
    super.dispose();
  }

  @override
  Future<void> onAutoRefresh() async {
    if (_loading || _busyId.isNotEmpty) return;
    await _load(silent: true);
  }

  Future<void> _loadMyGender() async {
    try {
      final profile = await ref.read(profileRepositoryProvider).getProfile();
      if (mounted) setState(() => _myGender = profile.gender);
    } on ApiException {
      // Fails open — see _canReapply, which just skips the Reapply action
      // when gender isn't known yet rather than blocking the whole Past
      // tab on this one extra, non-essential fetch.
    }
  }

  /// [silent]: refresh in place (no spinner, errors ignored) — used by the auto-refresh.
  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }
    try {
      final activeJobs = await ref.read(jobsRepositoryProvider).listActiveJobs();
      final activeRequirements = await ref.read(organisationOpeningsRepositoryProvider).listActive();
      final assignedJobs = await ref.read(jobsRepositoryProvider).getAssignedJobs();
      final assignedRequirements = await ref.read(organisationOpeningsRepositoryProvider).getAssigned();
      final jobHistory = await ref.read(jobsRepositoryProvider).getJobHistory();
      final requirementHistory = await ref.read(organisationOpeningsRepositoryProvider).getHistory();
      if (mounted) {
        setState(() {
          _activeJobs = activeJobs;
          _activeRequirements = activeRequirements;
          _assignedJobs = assignedJobs;
          _assignedRequirements = assignedRequirements;
          _jobHistory = jobHistory;
          _requirementHistory = requirementHistory;
        });
      }
    } on ApiException catch (e) {
      if (mounted && !silent) setState(() => _errorMessage = e.message);
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  /// Rejecting a still-pending application — same backend call as
  /// declining a job before ever applying (POST .../apply with
  /// status=rejected), the only difference being this one already has an
  /// appliedAt, which is exactly the signal job_status_chip.dart uses to
  /// label it "Rejected" rather than "Not interested". "Withdraw" is
  /// deliberately not used anywhere in this flow — both the pre-apply and
  /// post-apply self-declines are called "Reject"/"Rejected" now, so the
  /// Past tab's tag and filter chip name match exactly.
  Future<void> _rejectJob(JobModel job) async {
    Analytics.tap('caregiver', 'my_jobs', 'reject_job');
    if (!await _confirmReject(jobDisplayId(job))) return;
    setState(() => _busyId.add(job.id));
    try {
      await ref.read(jobsRepositoryProvider).applyToJob(job.id, JobApplicationStatus.rejected);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showVitaErrorBanner(context, e.message);
    } finally {
      if (mounted) setState(() => _busyId.remove(job.id));
    }
  }

  Future<void> _rejectRequirement(OrganisationRequirementModel requirement) async {
    Analytics.tap('caregiver', 'my_jobs', 'reject_requirement');
    if (!await _confirmReject(organisationJobDisplayId(requirement))) return;
    setState(() => _busyId.add(requirement.id));
    try {
      await ref.read(organisationOpeningsRepositoryProvider).apply(requirement.id, JobApplicationStatus.rejected);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showVitaErrorBanner(context, e.message);
    } finally {
      if (mounted) setState(() => _busyId.remove(requirement.id));
    }
  }

  Future<bool> _confirmReject(String displayId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reject this application?'),
        content: Text('You are rejecting your application to $displayId. You can apply again later if it\'s still open.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Reject')),
        ],
      ),
    );
    return confirmed == true;
  }

  /// Any Past-tab row — rejected, not interested, not selected, or even a
  /// closed-duty (completed) one, since completing a job reopens it to
  /// `active` server-side (see CLAUDE.md's "Closing an accepted job") and
  /// the caregiver may well want to take the same, now-reopened job again
  /// — is offered a "Reapply" action whenever the underlying job/
  /// requirement is both still open and still something this caregiver
  /// would actually see on Find Jobs today: status == active (not closed/
  /// cancelled), and its own preferred_gender either unset or matching
  /// this caregiver's gender — the same eligibility rule
  /// JobsRepository.listActiveForCaregiver/OrganisationRequirementsRepository's
  /// own equivalent already enforce at browse time (see CLAUDE.md). The
  /// history record itself carries the job's/requirement's CURRENT
  /// status/preferredGender (not a frozen snapshot), so no second fetch is
  /// needed beyond the caregiver's own gender (_loadMyGender).
  bool _canReapplyToJob(JobModel job) =>
      job.status == JobStatus.active && (job.preferredGender == null || job.preferredGender == _myGender);

  bool _canReapplyToRequirement(OrganisationRequirementModel requirement) =>
      requirement.status == JobStatus.active &&
      (requirement.preferredGender == null || requirement.preferredGender == _myGender);

  Future<void> _reapplyToJob(JobModel job) async {
    setState(() => _busyId.add(job.id));
    try {
      await ref.read(jobsRepositoryProvider).applyToJob(job.id, JobApplicationStatus.applied);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showVitaErrorBanner(context, e.message);
    } finally {
      if (mounted) setState(() => _busyId.remove(job.id));
    }
  }

  Future<void> _reapplyToRequirement(OrganisationRequirementModel requirement) async {
    setState(() => _busyId.add(requirement.id));
    try {
      await ref.read(organisationOpeningsRepositoryProvider).apply(requirement.id, JobApplicationStatus.applied);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showVitaErrorBanner(context, e.message);
    } finally {
      if (mounted) setState(() => _busyId.remove(requirement.id));
    }
  }

  /// Closing an accepted job is the only exit from `assigned` for it — same
  /// server call as the old "Mark Complete" (job_applications.status ->
  /// completed). Labeled "Close", not "Reject" — the resulting status is
  /// 'completed' (work done).
  Future<void> _completeJob(JobModel job) async {
    Analytics.tap('caregiver', 'my_jobs', 'close_job');
    final reason = await _showCloseReasonDialog(
      title: 'Close this job?',
      message:
          "This marks ${jobDisplayId(job)} as closed — work completed. You can apply again later if it's still "
          "open. If you don't have any other accepted jobs, you'll be shown as available for new ones again.",
      confirmLabel: 'Close Duty',
    );
    if (reason == null || !mounted) return;

    setState(() => _busyId.add(job.id));
    try {
      final stillAssigned = await ref.read(jobsRepositoryProvider).completeJob(job.id, closeReason: reason);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              stillAssigned
                  ? '${jobDisplayId(job)} closed.'
                  : "${jobDisplayId(job)} closed. You're now available for new jobs.",
            ),
          ),
        );
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) showVitaErrorBanner(context, e.message);
    } finally {
      if (mounted) setState(() => _busyId.remove(job.id));
    }
  }

  /// Same as [_completeJob], for an organisation requirement.
  Future<void> _completeRequirement(OrganisationRequirementModel requirement) async {
    Analytics.tap('caregiver', 'my_jobs', 'close_requirement');
    final reason = await _showCloseReasonDialog(
      title: 'Close this requirement?',
      message:
          "This marks ${organisationJobDisplayId(requirement)} as closed — work completed. You can apply again "
          "later if it's still open. If you don't have any other accepted jobs or requirements, you'll be shown "
          "as available for new ones again.",
      confirmLabel: 'Close Duty',
    );
    if (reason == null || !mounted) return;

    setState(() => _busyId.add(requirement.id));
    try {
      final verificationStatus =
          await ref.read(organisationOpeningsRepositoryProvider).complete(requirement.id, closeReason: reason);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              verificationStatus == VerificationStatus.assigned
                  ? '${organisationJobDisplayId(requirement)} closed.'
                  : "${organisationJobDisplayId(requirement)} closed. You're now available for new jobs.",
            ),
          ),
        );
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) showVitaErrorBanner(context, e.message);
    } finally {
      if (mounted) setState(() => _busyId.remove(requirement.id));
    }
  }

  /// Shared confirmation dialog for closing an accepted job/requirement —
  /// a fixed dropdown of reasons, defaulting to CaregiverCloseReason.
  /// noReason so a caregiver who confirms without picking anything else
  /// still always submits a real, explicit value.
  Future<String?> _showCloseReasonDialog({
    required String title,
    required String message,
    required String confirmLabel,
  }) {
    String selectedReason = CaregiverCloseReason.noReason;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              const SizedBox(height: AppSpacing.md),
              const Text('Reason for closing', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: AppSpacing.xs),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: selectedReason,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: CaregiverCloseReason.all
                    .map((r) => DropdownMenuItem(value: r, child: Text(CaregiverCloseReason.displayNames[r] ?? r)))
                    .toList(),
                onChanged: (value) => setDialogState(() => selectedReason = value ?? selectedReason),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.of(dialogContext).pop(selectedReason), child: Text(confirmLabel)),
          ],
        ),
      ),
    );
  }

  /// What the family rated you (stars only), on its own: separate from your own feedback below.
  Widget? _feedbackFor(JobModel job) {
    final app = job.myApplication;
    if (app == null || job.jobPoster?.isFamily != true || app.theirFeedback == null) return null;
    return FeedbackSection(aboutLabel: 'family', mine: null, received: app.theirFeedback, eligible: false);
  }

  /// "Write feedback about the family", inside the Posted by box, once the work has started (and your
  /// own feedback with an Edit button once written). Null for organisations (no feedback for them yet),
  /// admin-posted jobs, and before the work has started.
  Widget? _feedbackAboutPoster(JobModel job) {
    final app = job.myApplication;
    if (app == null || job.jobPoster?.isFamily != true) return null;
    final eligible = feedbackEligible(acceptedAt: app.acceptedAt, agreedStartDate: app.agreedStartDate);
    if (app.myFeedback == null && !eligible) return null;
    return FeedbackSection(
      aboutLabel: 'family',
      leaveLabel: 'Write feedback about the family',
      mineTitle: 'Your feedback about the family',
      mine: app.myFeedback,
      received: null,
      eligible: eligible,
      onLeave: () => _leaveFeedback(job),
      onEdit: () => _leaveFeedback(job),
    );
  }

  /// Rate the family, or change the feedback already left (the sheet opens filled in).
  Future<void> _leaveFeedback(JobModel job) async {
    final existing = job.myApplication?.myFeedback;
    Analytics.tap('caregiver', 'my_jobs', existing == null ? 'leave_feedback' : 'edit_feedback');
    final saved = await showFeedbackSheet(
      context,
      title: existing == null ? 'Rate the family' : 'Your feedback about the family',
      existing: existing,
      canChangeLater: true,
      onSubmit: (rating, comment) => existing == null
          ? ref.read(jobsRepositoryProvider).submitFeedback(job.id, rating, comment)
          : ref.read(jobsRepositoryProvider).updateFeedback(job.id, rating, comment),
    );
    if (!saved || !mounted) return;
    if (existing != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Your feedback was updated.')));
    } else {
      // A good moment to ask: one tap on the snackbar opens WhatsApp with the invite typed.
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('Thank you for your feedback.'),
        action: SnackBarAction(
          label: 'Share JustHeal',
          onPressed: () => shareViaWhatsApp(context, ref, appInviteMessage(ShareAudience.caregiver),
              flow: 'caregiver', screen: 'my_jobs', action: 'share_app_after_feedback'),
        ),
      ));
    }
    await _load();
  }

  Widget? _agreementFor(JobModel job) {
    final application = job.myApplication;
    final salary = application?.agreedSalary;
    final startDate = application?.agreedStartDate;
    if (salary == null || startDate == null) return null;
    return AgreedTermsBox(
      salary: salary,
      perUnit: switch (application?.agreedSalaryUnit) {
        'daily' => 'day',
        'monthly' => 'month',
        _ => job.frequencyOfCare == FrequencyOfCare.daily ? 'day' : 'month',
      },
      startDate: startDate,
    );
  }

  /// What the organisation agreed with this caregiver (the final salary and start date), once entered.
  Widget? _agreementForRequirement(OrganisationRequirementModel requirement) {
    final application = requirement.myApplication;
    final salary = application?.agreedSalary;
    final startDate = application?.agreedStartDate;
    if (salary == null || startDate == null) return null;
    return AgreedTermsBox(
      title: 'Agreed with the organisation',
      salary: salary,
      perUnit: switch (application?.agreedSalaryUnit) {
        'daily' => 'day',
        'monthly' => 'month',
        _ => requirement.salaryUnit == 'daily' ? 'day' : 'month',
      },
      startDate: startDate,
    );
  }

  List<JobModel> get _appliedJobs =>
      _activeJobs.where((j) => j.myApplication?.status == JobApplicationStatus.applied).toList();
  List<OrganisationRequirementModel> get _appliedRequirements =>
      _activeRequirements.where((r) => r.myApplication?.status == JobApplicationStatus.applied).toList();

  List<JobModel> get _selectedJobs =>
      _assignedJobs.where((j) => j.myApplication?.status == JobApplicationStatus.accepted).toList();
  List<OrganisationRequirementModel> get _selectedRequirements =>
      _assignedRequirements.where((r) => r.myApplication?.status == JobApplicationStatus.accepted).toList();

  // Every completed or rejected row belongs on Past now, including a plain
  // pre-apply "not interested" decline (rejected, never applied) — that
  // used to stay behind in Find Jobs' own collapsed section; now marking
  // a job not interested removes it from Find Jobs entirely, same as
  // applying does, so Past is the only place it's visible afterward (see
  // jobs_screen.dart's own class doc comment).
  bool _isPastRow(String status) =>
      status == JobApplicationStatus.completed || status == JobApplicationStatus.rejected;

  bool _matchesPastFilter(String status, bool decidedByAdmin, bool hasAppliedAt) {
    switch (_pastFilter) {
      case _kPastCompleted:
        return status == JobApplicationStatus.completed;
      case _kPastNotSelected:
        return status == JobApplicationStatus.rejected && decidedByAdmin;
      // hasAppliedAt is what actually distinguishes a genuine rejection
      // (applied, then rejected it) from a plain not-interested decline
      // below — decidedByAdmin is false for both, since both are the
      // caregiver's own action.
      case _kPastRejected:
        return status == JobApplicationStatus.rejected && !decidedByAdmin && hasAppliedAt;
      case _kPastNotInterested:
        return status == JobApplicationStatus.rejected && !hasAppliedAt;
      default:
        return true;
    }
  }

  // A job that is live again (it is in the live list she can apply from, and went live after her last
  // action on it) belongs on Find Jobs, not here — whether she applied or just marked it not interested.
  bool _movedToFindJobs(String id, String postedAt, MyApplicationModel app, Set<String> liveIds) =>
      liveIds.contains(id) && isLiveAgain(postedAt: postedAt, application: app);

  List<JobModel> get _pastJobs => _jobHistory.where((j) {
        final app = j.myApplication;
        if (app == null) return false;
        if (!_isPastRow(app.status)) return false;
        if (_movedToFindJobs(j.id, j.postedAt, app, _activeJobs.map((a) => a.id).toSet())) return false;
        return _matchesPastFilter(app.status, app.decidedByAdmin, app.appliedAt != null);
      }).toList();

  List<OrganisationRequirementModel> get _pastRequirements => _requirementHistory.where((r) {
        final app = r.myApplication;
        if (app == null) return false;
        if (!_isPastRow(app.status)) return false;
        if (_movedToFindJobs(r.id, r.postedAt, app, _activeRequirements.map((a) => a.id).toSet())) return false;
        return _matchesPastFilter(app.status, app.decidedByAdmin, app.appliedAt != null);
      }).toList();

  @override
  Widget build(BuildContext context) {
    // Lets a caller (routeForStatus/routeArgumentsForStatus at login, or
    // CaregiverSessionWatcher's own live mid-session redirect) land
    // straight on the Selected tab instead of always defaulting to Applied
    // — see MyAssignmentScreenArgs. Reached via the bottom nav's own tab
    // tap, settings.arguments is null and this falls back to tab 0, same
    // as before.
    final args = ModalRoute.of(context)?.settings.arguments;
    final initialTabIndex = args is MyAssignmentScreenArgs ? args.initialTabIndex : 0;
    return DefaultTabController(
      length: 3,
      initialIndex: initialTabIndex,
      child: Builder(builder: (tabContext) => TabBackScope(
        backRoute: '/caregiver/jobs',
        // Past -> Selected -> Applied, then Back leaves for Jobs.
        onBackFirst: () {
          final tabs = DefaultTabController.of(tabContext);
          if (tabs.index == 0) return false;
          tabs.animateTo(tabs.index - 1);
          return true;
        },
        child: Scaffold(
        appBar: VitaAppBar(
          title: 'My Jobs',
          onTripleTap: () => logoutAndNavigateToLogin(context, ref),
          actions: caregiverAppBarActions(showBell: true),
          bottom: const TabBar(
            tabs: [Tab(text: 'Applied'), Tab(text: 'Selected'), Tab(text: 'Past')],
          ),
        ),
        backgroundColor: AppColors.background,
        bottomNavigationBar: const CaregiverBottomNav(currentIndex: 2),
        body: SafeArea(
          child: _loading
              ? const Center(child: VitaLoadingIndicator())
              : Column(
                  children: [
                    Expanded(
                      child: TabBarView(
                        children: [
                          _buildAppliedTab(),
                          _buildSelectedTab(),
                          _buildPastTab(),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ))),
    );
  }

  Widget _buildAppliedTab() {
    final jobs = _appliedJobs;
    final requirements = _appliedRequirements;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          if (_errorMessage != null) Text(_errorMessage!, style: const TextStyle(color: AppColors.error)),
          if (jobs.isEmpty && requirements.isEmpty && _errorMessage == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
              child: Text(
                "You haven't applied to anything yet. Find jobs on the Find Jobs tab.",
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final job in jobs) ...[
            _ApplicationCard(
              title: JobDetailCard(job: job),
              stepperStage: jobStepperStage(applicationStatus: JobApplicationStatus.applied, startDate: job.startDate),
              status: jobCardStatus(status: JobApplicationStatus.applied, decidedByAdmin: false, hasAppliedAt: true),
              timeline: job.myApplication != null ? ApplicationTimeline(job.myApplication!) : null,
              actionLabel: 'Reject',
              busy: _busyId.contains(job.id),
              onAction: () => _rejectJob(job),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          for (final requirement in requirements) ...[
            _ApplicationCard(
              title: _RequirementSummary(requirement: requirement),
              stepperStage: jobStepperStage(applicationStatus: JobApplicationStatus.applied, startDate: null),
              status: jobCardStatus(status: JobApplicationStatus.applied, decidedByAdmin: false, hasAppliedAt: true),
              timeline: requirement.myApplication != null ? ApplicationTimeline(requirement.myApplication!, agreedBy: 'the organisation') : null,
              actionLabel: 'Reject',
              busy: _busyId.contains(requirement.id),
              onAction: () => _rejectRequirement(requirement),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
        ],
      ),
    );
  }

  Widget _buildSelectedTab() {
    final jobs = _selectedJobs;
    final requirements = _selectedRequirements;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          if (_errorMessage != null) Text(_errorMessage!, style: const TextStyle(color: AppColors.error)),
          if (jobs.isEmpty && requirements.isEmpty && _errorMessage == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
              child: Text(
                "You haven't been selected for anything yet.",
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final job in jobs) ...[
            _ApplicationCard(
              title: JobDetailCard(job: job),
              stepperStage: jobStepperStage(applicationStatus: JobApplicationStatus.accepted, startDate: job.startDate),
              status: jobCardStatus(
                status: JobApplicationStatus.accepted,
                decidedByAdmin: job.myApplication?.decidedByAdmin ?? true,
                hasAppliedAt: true,
                onDuty: (jobStepperStage(applicationStatus: JobApplicationStatus.accepted, startDate: job.startDate) ?? 1) >= 2,
              ),
              timeline: job.myApplication != null ? ApplicationTimeline(job.myApplication!) : null,
              agreement: _agreementFor(job),
              feedback: _feedbackFor(job),
              contactCard: job.jobPoster != null ? JobPosterContactCard(poster: job.jobPoster!, feedback: _feedbackAboutPoster(job)) : null,
              actionLabel: 'Close Duty',
              busy: _busyId.contains(job.id),
              onAction: () => _completeJob(job),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          for (final requirement in requirements) ...[
            _ApplicationCard(
              title: _RequirementSummary(requirement: requirement),
              stepperStage: jobStepperStage(applicationStatus: JobApplicationStatus.accepted, startDate: null),
              status: jobCardStatus(
                status: JobApplicationStatus.accepted,
                decidedByAdmin: requirement.myApplication?.decidedByAdmin ?? true,
                hasAppliedAt: true,
              ),
              timeline: requirement.myApplication != null ? ApplicationTimeline(requirement.myApplication!, agreedBy: 'the organisation') : null,
              agreement: _agreementForRequirement(requirement),
              contactCard: requirement.organisationPhone != null
                  ? JobPosterContactCard(
                      poster: JobPosterModel(
                        fullName: requirement.organisationName ?? 'Organisation',
                        phone: requirement.organisationPhone!,
                      ),
                    )
                  : null,
              actionLabel: 'Close Duty',
              busy: _busyId.contains(requirement.id),
              onAction: () => _completeRequirement(requirement),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          // Being selected is the happiest moment: invite a friend who is also looking for work.
          if (jobs.isNotEmpty || requirements.isNotEmpty)
            const ShareAppCard(
              audience: ShareAudience.caregiver,
              flow: 'caregiver',
              screen: 'my_jobs',
              compact: true,
            ),
        ],
      ),
    );
  }

  Widget _buildPastTab() {
    final jobs = _pastJobs;
    final requirements = _pastRequirements;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          if (_errorMessage != null) Text(_errorMessage!, style: const TextStyle(color: AppColors.error)),
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              _PastFilterChip(label: 'All', value: _kPastAll, selected: _pastFilter, onSelected: _setPastFilter),
              _PastFilterChip(
                  label: 'Closed Duty', value: _kPastCompleted, selected: _pastFilter, onSelected: _setPastFilter),
              _PastFilterChip(
                  label: 'Not selected', value: _kPastNotSelected, selected: _pastFilter, onSelected: _setPastFilter),
              _PastFilterChip(
                  label: 'Rejected', value: _kPastRejected, selected: _pastFilter, onSelected: _setPastFilter),
              _PastFilterChip(
                  label: 'Not interested',
                  value: _kPastNotInterested,
                  selected: _pastFilter,
                  onSelected: _setPastFilter),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (jobs.isEmpty && requirements.isEmpty && _errorMessage == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.xxl),
              child: Text(
                'Nothing here yet.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          for (final job in jobs) ...[
            _ApplicationCard(
              title: JobDetailCard(job: job),
              stepperStage: jobStepperStage(applicationStatus: job.myApplication!.status, startDate: job.startDate),
              status: jobCardStatus(
                status: job.myApplication!.status,
                decidedByAdmin: job.myApplication!.decidedByAdmin,
                hasAppliedAt: job.myApplication!.appliedAt != null,
              ),
              timeline: ApplicationTimeline(job.myApplication!),
              feedback: _feedbackFor(job),
              contactCard: job.jobPoster != null ? JobPosterContactCard(poster: job.jobPoster!, showPhone: false, feedback: _feedbackAboutPoster(job)) : null,
              actionLabel: _canReapplyToJob(job) ? 'Reapply' : null,
              busy: _busyId.contains(job.id),
              onAction: _canReapplyToJob(job) ? () => _reapplyToJob(job) : null,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          for (final requirement in requirements) ...[
            _ApplicationCard(
              title: _RequirementSummary(requirement: requirement),
              stepperStage: jobStepperStage(applicationStatus: requirement.myApplication!.status, startDate: null),
              status: jobCardStatus(
                status: requirement.myApplication!.status,
                decidedByAdmin: requirement.myApplication!.decidedByAdmin,
                hasAppliedAt: requirement.myApplication!.appliedAt != null,
              ),
              timeline: ApplicationTimeline(requirement.myApplication!, agreedBy: 'the organisation'),
              contactCard: requirement.organisationPhone != null
                  ? JobPosterContactCard(
                      poster: JobPosterModel(
                        fullName: requirement.organisationName ?? 'Organisation',
                        phone: requirement.organisationPhone!,
                      ),
                      showPhone: false,
                    )
                  : null,
              actionLabel: _canReapplyToRequirement(requirement) ? 'Reapply' : null,
              busy: _busyId.contains(requirement.id),
              onAction: _canReapplyToRequirement(requirement) ? () => _reapplyToRequirement(requirement) : null,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
        ],
      ),
    );
  }

  void _setPastFilter(String value) => setState(() => _pastFilter = value);
}

class _PastFilterChip extends StatelessWidget {
  final String label;
  final String value;
  final String selected;
  final void Function(String) onSelected;

  const _PastFilterChip({required this.label, required this.value, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected == value,
      onSelected: (_) => onSelected(value),
    );
  }
}

/// A single card shared by all 3 My Jobs tabs — the job/requirement's own
/// summary widget up top, then the stepper (when applicable), status
/// chip, timeline, an optional "Call coordinator" contact card, and an
/// optional single action button at the bottom. Every one of these pieces
/// is either reused as-is from elsewhere (JobDetailCard/
/// JobPosterContactCard/ApplicationTimeline) or newly built purely as a
/// display layer over existing data (JobProgressStepper/JobStatusChip) —
/// nothing here is a new backend concept.
class _ApplicationCard extends StatelessWidget {
  final Widget title;
  final int? stepperStage;
  final JobCardStatus status;
  final Widget? timeline;
  final Widget? contactCard;
  /// "Agreed with the family" box (Selected tab, jobs only), once the patient has set it.
  final Widget? agreement;
  /// Overall feedback about the family (jobs posted by a patient/family, once work started).
  final Widget? feedback;
  final String? actionLabel;
  final bool busy;
  final VoidCallback? onAction;

  const _ApplicationCard({
    required this.title,
    required this.stepperStage,
    required this.status,
    this.timeline,
    this.contactCard,
    this.agreement,
    this.feedback,
    this.actionLabel,
    this.busy = false,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: status.color, width: 2.5),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          const SizedBox(height: AppSpacing.sm),
          if (stepperStage != null) ...[
            JobProgressStepper(currentStage: stepperStage!),
            const SizedBox(height: AppSpacing.sm),
          ],
          JobStatusChip(status: status),
          if (status.explanation != null) ...[
            const SizedBox(height: 2),
            Text(status.explanation!, style: const TextStyle(color: AppColors.textSecondary, fontSize: AppTypography.small)),
          ],
          if (timeline != null) ...[
            const SizedBox(height: AppSpacing.sm),
            timeline!,
          ],
          if (agreement != null) ...[
            const SizedBox(height: AppSpacing.md),
            agreement!,
          ],
          if (feedback != null) ...[
            const SizedBox(height: AppSpacing.md),
            feedback!,
          ],
          if (contactCard != null) ...[
            const SizedBox(height: AppSpacing.md),
            contactCard!,
          ],
          if (actionLabel != null) ...[
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              width: double.infinity,
              child: _ActionButton(label: actionLabel!, busy: busy, onPressed: onAction),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  const _ActionButton({required this.label, required this.busy, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final isReject = label == 'Reject';
    final isReapply = label == 'Reapply';
    return OutlinedButton.icon(
      onPressed: busy ? null : onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: isReject ? AppColors.error : AppColors.success,
        side: BorderSide(color: isReject ? AppColors.error : AppColors.success),
      ),
      icon: busy
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: isReject ? AppColors.error : AppColors.success,
              ),
            )
          : Icon(isReject ? Icons.close : (isReapply ? Icons.replay : Icons.task_alt), size: 18),
      label: Text(label),
    );
  }
}

/// A compact, read-only summary of an organisation requirement — the same
/// identity/location/tags block jobs_screen.dart's own requirement card
/// shows, minus the Apply button (every My Jobs tab supplies its own
/// single action at the card's own level instead).
class _RequirementSummary extends StatelessWidget {
  final OrganisationRequirementModel requirement;

  const _RequirementSummary({required this.requirement});

  String get _typeOfNurseText => requirement.typeOfNurse == TypeOfNurse.others && requirement.typeOfNurseOther != null
      ? requirement.typeOfNurseOther!
      : TypeOfNurse.displayNames[requirement.typeOfNurse] ?? requirement.typeOfNurse;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          organisationJobDisplayId(requirement),
          style: const TextStyle(fontSize: AppTypography.small, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
        ),
        const SizedBox(height: 2),
        Text(
          requirement.organisationName ?? '',
          style: const TextStyle(fontSize: AppTypography.subtitle, fontWeight: FontWeight.bold),
        ),
        Text(_typeOfNurseText, style: const TextStyle(color: AppColors.textSecondary)),
        if (salaryRangeLabel(requirement) != null) ...[
          const SizedBox(height: AppSpacing.xs),
          SalaryRangeLine(label: salaryRangeLabel(requirement)!, negotiateWith: negotiationPartner(requirement)),
        ],
        const SizedBox(height: AppSpacing.xs),
        InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => RequirementFullDetailScreen(requirement: requirement)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'View Full Details',
                  style: TextStyle(fontSize: AppTypography.small, fontWeight: FontWeight.bold, color: AppColors.primary),
                ),
              ),
              Icon(Icons.open_in_full, size: 15, color: AppColors.primary),
            ],
          ),
        ),
      ],
    );
  }
}
