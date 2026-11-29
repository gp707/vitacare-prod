import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import 'package:vitacare_ui/vitacare_ui.dart';
import 'package:nursenow_app/share/share_app_card.dart';
import 'package:nursenow_app/share/share_messages.dart';
import '../../../app/scope_of_work_button.dart';
import '../../../app/duty_requirements_button.dart';
import '../../../core/providers.dart';

String formatDate(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// dd/mm/yy — scoped to the Start Date badge only (BlinkingStartDateBadge
/// below), not a replacement for [formatDate] itself, which stays
/// yyyy-mm-dd for every other date on this card (Posted date, the
/// application timeline's formatDateTime) since those weren't asked for.
String formatStartDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${(date.year % 100).toString().padLeft(2, '0')}';

// Seconds are included (not just hours:minutes) so two actions taken within
// the same minute — e.g. one caregiver applying right after another — still
// display in a visibly distinguishable, correctly ordered sequence. The
// underlying DateTime already carries full precision from the backend
// (Postgres timestamptz); this only affects what's shown, not how anything
// is sorted (sorting already compares full DateTime/ISO values).
String formatDateTime(DateTime date) =>
    '${formatDate(date)} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}:'
    '${date.second.toString().padLeft(2, '0')}';

String capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

class SectionLabel extends StatelessWidget {
  final String text;

  const SectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
          fontSize: AppTypography.small,
          fontWeight: FontWeight.bold,
          color: AppColors.success),
    );
  }
}

class Tag extends StatelessWidget {
  final String label;
  // Marks a tag as highlighter-pen yellow instead of the default neutral
  // pill — used to call out the gender fields specifically (patient's own
  // gender, and the caregiver-preferred gender) so they stand out at a
  // glance among the rest of the About Patient/Requirement tags.
  final bool highlighted;

  const Tag(this.label, {super.key, this.highlighted = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          const EdgeInsets.only(right: AppSpacing.xs, bottom: AppSpacing.xs),
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
        decoration: BoxDecoration(
          color: highlighted ? Colors.yellow : AppColors.primaryLight,
          borderRadius: BorderRadius.circular(AppSpacing.sm),
        ),
        child:
            Text(label, style: const TextStyle(fontSize: AppTypography.small)),
      ),
    );
  }
}

/// The salary figure — always the most important number on a card, so it
/// gets its own green banner rather than reading as just another field.
/// Shared by JobDetailCard (jobs) and _RequirementCard in jobs_screen.dart
/// (organisation requirements), which carry the same amount/frequency shape.
class SalaryBadge extends StatelessWidget {
  final String amount;
  final String? frequencyOfCare;

  /// Who the caregiver can negotiate with, for the note in the popup ("the family").
  final String negotiateWith;

  const SalaryBadge(
      {super.key, required this.amount, required this.frequencyOfCare, this.negotiateWith = 'the family'});

  // Tapping shows the same figure again, just in a dialog with room to
  // never truncate — the badge itself stays compact for the collapsed card
  // header, same reasoning as BlinkingStartDateBadge's own popup.
  void _showDetail(BuildContext context) {
    final frequencyLabel = FrequencyOfCare.displayNames[frequencyOfCare];
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Salary'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              frequencyLabel != null ? '₹$amount ($frequencyLabel)' : '₹$amount',
              style: const TextStyle(
                  fontSize: AppTypography.title,
                  fontWeight: FontWeight.bold,
                  color: AppColors.success),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'This is a range, you can negotiate directly with $negotiateWith.',
              key: const Key('salary-negotiate-note'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'))
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Daily rate keeps its tiny "Daily" caption-size suffix next to the
    // amount, unchanged. Monthly shows the amount alone, no "PM" suffix at
    // all — this also means the monthly figure is just the one bold span
    // at AppTypography.title - 2, the same size BlinkingStartDateBadge's
    // label renders at, so the two badges read consistently next to each
    // other. The icon's own circle/gap stay trimmed down so a long range
    // (e.g. "₹26,000 - 30,000") still has room to render in full rather
    // than getting ellipsized.
    final isDaily = frequencyOfCare == FrequencyOfCare.daily;
    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.sm),
      onTap: () => _showDetail(context),
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs, vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          color: AppColors.success.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppSpacing.sm),
          border: Border.all(color: AppColors.success),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 16,
              height: 16,
              decoration: const BoxDecoration(
                  color: AppColors.success, shape: BoxShape.circle),
              child: const Icon(Icons.currency_rupee,
                  size: 10, color: Colors.white),
            ),
            const SizedBox(width: 2),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: amount,
                      style: const TextStyle(
                          fontSize: AppTypography.title - 2,
                          fontWeight: FontWeight.bold,
                          color: AppColors.success),
                    ),
                    if (isDaily)
                      const TextSpan(
                        text: ' Daily',
                        style: TextStyle(
                            fontSize: AppTypography.caption,
                            fontWeight: FontWeight.w600,
                            color: AppColors.success),
                      ),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A single at-a-glance fact (duty hours, location, ...) paired with a fixed
/// icon rather than relying on a caregiver reading the English label — the
/// icon marks the category (a clock always means timing, a pin always means
/// place), the text still carries the actual value. Used on the collapsed
/// job card header only, where a caregiver decides whether to even open a
/// listing; the expanded detail section below still uses plain [Tag] chips.
class IconField extends StatelessWidget {
  final IconData icon;
  final String text;

  const IconField({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(icon, size: 13, color: AppColors.primaryDark),
        ),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            text,
            style: const TextStyle(
                fontSize: AppTypography.body,
                fontWeight: FontWeight.bold,
                color: AppColors.success),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

// _fieldValueStyle/_fieldLinkStyle style _FieldLine's own plain/clickable
// value text (e.g. "What You Provide"/"What You Get") — bold dark green,
// underlined when clickable. Matches nursenow-app's own job card field
// lines.
const _fieldValueStyle = TextStyle(
    fontSize: AppTypography.body,
    color: AppColors.success,
    fontWeight: FontWeight.bold);
const _fieldLinkStyle = TextStyle(
    fontSize: AppTypography.body,
    color: AppColors.success,
    fontWeight: FontWeight.w700,
    decoration: TextDecoration.underline);

/// A single clickable or plain phrase — [isLink] styles it as a tappable
/// link (opening whatever [onTap] shows, e.g. the Scope Of Work or Duty
/// Requirements popup).
class _FieldLine extends StatelessWidget {
  final String value;
  final bool isLink;
  final VoidCallback? onTap;

  const _FieldLine({required this.value, this.isLink = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final text = Text.rich(
      TextSpan(
        children: [
          TextSpan(
              text: value, style: isLink ? _fieldLinkStyle : _fieldValueStyle),
        ],
      ),
    );
    if (onTap == null) return text;
    return InkWell(onTap: onTap, child: text);
  }
}

/// Job header (display id, urgency, salary), the About Patient / About
/// Nurse-Caregiver Requirement sections, and the free-text description —
/// everything about a job except caregiver-action
/// controls. Shared between the Jobs list card (which appends Apply/Reject)
/// and the MyJobs tab (which appends an "Accepted" status
/// instead), so the same care-needs picture renders identically wherever a
/// caregiver sees a job.
///
/// Collapsed by default: with many jobs in the list, cards full of identical
/// tag sections were hard to tell apart at a glance. Only the header (job
/// number, urgency, salary, duty type + city, posted date) shows
/// up front; the patient/requirement detail is a tap away, one card at a
/// time, so scanning the list stays fast.
class JobDetailCard extends ConsumerWidget {
  final JobModel job;

  /// Show "Share this job on WhatsApp" (the browse list; not once the caregiver is already on the job).
  final bool showShare;

  const JobDetailCard({super.key, required this.job, this.showShare = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _JobHeaderContent(job: job),
        const SizedBox(height: AppSpacing.xs),
        // Pushes a dedicated full-screen page rather than expanding inline —
        // on a small phone the About Patient/Requirement tags and free-text
        // description used to wrap into a cramped card-width column; a full
        // screen gives them room to breathe. Getting back out is just the
        // standard AppBar back button there (see JobFullDetailScreen).
        InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => JobFullDetailScreen(job: job)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'View Full Details about Patient Requirements',
                  style: TextStyle(
                    fontSize: AppTypography.body,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
              Icon(Icons.open_in_full, size: 15, color: AppColors.primary),
            ],
          ),
        ),
        if (showShare)
          ShareJobButton(message: jobShareMessage(job), screen: 'jobs'),
      ],
    );
  }
}

/// The header content every job listing shows up front — display id,
/// salary, duty type + city, posted date — shared between
/// the collapsed [JobDetailCard] (a preview, so a caregiver can
/// decide whether to open the full page) and [JobFullDetailScreen] (a
/// self-contained full page, so it doesn't read as missing the basics
/// once you're actually on it).
class _JobHeaderContent extends ConsumerWidget {
  final JobModel job;

  const _JobHeaderContent({required this.job});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                color: Colors.yellow,
                child: Text(
                  'Job in ${jobPostedByLabel(job)}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppTypography.body,
                    fontWeight: FontWeight.bold,
                    color: AppColors.error,
                  ),
                ),
              ),
            ),
            // Only present on the browse list (GET /caregiver/jobs) — null
            // on the assigned/MyJobs list, where this doesn't apply.
            // Placed right next to the "Job in <poster>" header — same
            // prominence as an organisation requirement's own "N applied"
            // line, which sits right at the top too.
            if (job.applicantCount != null) ...[
              const SizedBox(width: AppSpacing.xs),
              Text(
                '${job.applicantCount} applied',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: AppTypography.small,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary),
              ),
            ],
          ],
        ),
        // The start date is not shown on the card for now, so the salary
        // takes the whole row.
        if (job.salaryAmount != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Expanded(
                  child: SalaryBadge(
                      amount: job.salaryAmount!,
                      frequencyOfCare: job.frequencyOfCare)),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconField(
                icon: Icons.access_time,
                text: job.dutyLabel),
            // Only ever set on a NurseNow individual's own posting — null
            // for an admin-posted job, so this tag doesn't show there. The
            // info icon opens the exact same DutyRequirementsDialog as the
            // "Patient Provides" field further down (same dutyType-keyed
            // content) — just a second, more discoverable entry point
            // right next to the duration text itself.
            if (job.careDuration != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconField(
                    icon: Icons.date_range,
                    text: CareDuration.displayNames[job.careDuration!] ??
                        job.careDuration!,
                  ),
                  const SizedBox(width: 2),
                  // No standing list of what to arrange for an ad-hoc visit, so no info icon.
                  if (job.dutyType != DutyType.adhoc)
                  InkWell(
                    borderRadius: BorderRadius.circular(AppSpacing.sm),
                    onTap: () => showDialog(
                      context: context,
                      builder: (_) => DutyRequirementsDialog(
                        dutyType: job.dutyType,
                        repository:
                            ref.read(dutyRequirementsRepositoryProvider),
                      ),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.info_outline,
                          size: 16, color: AppColors.primaryDark),
                    ),
                  ),
                ],
              ),
            IconField(
              icon: Icons.location_on,
              text: [
                City.displayNames[job.city] ?? job.city,
                if (job.area != null && job.area!.isNotEmpty) job.area!,
              ].join(' · '),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // Two single-phrase hyperlinks side by side, from the caregiver's
        // own perspective: "What You Provide" opens Scope Of Work (the
        // caregiving tasks this tier involves — re-derived fresh every
        // build from the job's own live careReceiver data, not cached, so
        // the popup always matches whatever tier this job currently
        // derives to), "What You Get" opens Duty Requirements (what the
        // patient/family must arrange for the nurse under this job's own
        // duty type — same dialog the info icon next to the Care Duration
        // tag above also opens, just a second, more discoverable entry
        // point for it). Scope Of Work only applies once there's a
        // careReceiver to derive a tier from; Duty Requirements always
        // applies, since every job has a duty_type.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (job.careReceiver != null) ...[
              Expanded(
                child: _FieldLine(
                  value: 'What You Provide',
                  isLink: true,
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => ScopeOfWorkDialog(
                      tier: deriveCareTier(job.careReceiver!),
                      repository: ref.read(scopeOfWorkRepositoryProvider),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
            ],
            if (job.dutyType != DutyType.adhoc)
            Expanded(
              child: _FieldLine(
                value: 'What You Get',
                isLink: true,
                onTap: () => showDialog(
                  context: context,
                  builder: (_) => DutyRequirementsDialog(
                    dutyType: job.dutyType,
                    repository: ref.read(dutyRequirementsRepositoryProvider),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          'Posted: ${formatDate(DateTime.parse(job.postedAt))} · ${jobDisplayId(job)}',
          style: const TextStyle(
              fontSize: AppTypography.small, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// The full-screen "everything about this job" page — reached by tapping
/// "View Full Details" on the (deliberately compact) [JobDetailCard]. Full
/// width and free to scroll as long as it needs, so the About Patient /
/// About Nurse-Caregiver Requirement tag sections and the free-text
/// description — the parts most likely to wrap awkwardly in a card on a
/// small phone — have room to read clearly. Getting back out is just the
/// AppBar's own standard back button, same as leaving any other screen in
/// this app.
class JobFullDetailScreen extends StatelessWidget {
  final JobModel job;

  const JobFullDetailScreen({super.key, required this.job});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(jobDisplayId(job))),
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _JobHeaderContent(job: job),
              if (job.careReceiver != null) ...[
                const SizedBox(height: AppSpacing.md),
                const Divider(height: 1),
                const SizedBox(height: AppSpacing.sm),
                const SectionLabel('About Patient'),
                const SizedBox(height: AppSpacing.xs),
                // Older rows predate this field and have it null — shown
                // only once set, same convention as every other optional
                // "Other ..." free-text line on this card.
                if (job.careReceiver!.patientName != null &&
                    job.careReceiver!.patientName!.isNotEmpty) ...[
                  Text(
                    job.careReceiver!.patientName!,
                    style: const TextStyle(
                        fontSize: AppTypography.subtitle,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                Wrap(
                  children: [
                    Tag('${job.careReceiver!.age} yrs'),
                    Tag(capitalize(job.careReceiver!.gender),
                        highlighted: true),
                    Tag('${job.careReceiver!.weightKg} kg'),
                    Tag(FeedingType
                            .displayNames[job.careReceiver!.feedingType] ??
                        job.careReceiver!.feedingType),
                    for (final t in job.careReceiver!.toiletAssistance)
                      Tag('Toilet: ${ToiletAssistance.displayNames[t] ?? t}'),
                    if (job.careReceiver!.hasMedicalCondition)
                      for (final c in job.careReceiver!.medicalConditions)
                        Tag('Medical Condition: ${MedicalCondition.displayNames[c] ?? c}')
                    else
                      const Tag('Medical Condition: None'),
                    if (job.careReceiver!.requiresVitalMonitoring)
                      for (final v in job.careReceiver!.vitalMonitoringTypes)
                        Tag('Monitor: ${VitalMonitoringType.displayNames[v] ?? v}'),
                  ],
                ),
                if (job.careReceiver!.medicalConditionOther != null &&
                    job.careReceiver!.medicalConditionOther!.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Other condition: ${job.careReceiver!.medicalConditionOther!}',
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppTypography.small,
                        fontStyle: FontStyle.italic),
                  ),
                ],
                if (job.careReceiver!.toiletAssistanceOther != null &&
                    job.careReceiver!.toiletAssistanceOther!.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Other toilet assistance: ${job.careReceiver!.toiletAssistanceOther!}',
                    style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: AppTypography.small,
                        fontStyle: FontStyle.italic),
                  ),
                ],
              ],
              const SizedBox(height: AppSpacing.md),
              const Divider(height: 1),
              const SizedBox(height: AppSpacing.sm),
              const SectionLabel('About Nurse/Caregiver Requirement'),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                children: [
                  // Only ever set on a NurseNow individual's own posting —
                  // null for an admin-posted job.
                  if (job.careDuration != null)
                    Tag(CareDuration.displayNames[job.careDuration!] ??
                        job.careDuration!),
                  for (final lang in job.languages)
                    Tag(Language.displayNames[lang] ?? lang),
                  if (job.preferredGender != null)
                    Tag('Preferred Gender: ${capitalize(job.preferredGender!)}',
                        highlighted: true),
                  if (job.preferredReligion != null)
                    Tag('Preferred Religion: ${Religion.displayNames[job.preferredReligion] ?? job.preferredReligion!}'),
                ],
              ),
              if (job.description != null && job.description!.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                const SectionLabel('More Details'),
                const SizedBox(height: AppSpacing.xs),
                Text(job.description!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The organisation-requirement equivalent of [JobFullDetailScreen] — a
/// dedicated page rather than an inline expansion, since Special Skills can
/// be a genuinely long free-text block (up to
/// Validation.specialSkillsMaxLength characters) that would otherwise blow
/// out the card's fixed-height layout on the browse list/MyJobs.
/// The salary range an organisation offers on a requirement ("₹20,000 – ₹30,000 per month"),
/// highlighted the way a job's salary is, so it is the first thing a caregiver sees.
class SalaryRangeLine extends StatelessWidget {
  final String label;

  /// Who the caregiver can negotiate with ("the hospital", "the clinic", ...), for the popup note.
  final String negotiateWith;

  const SalaryRangeLine({super.key, required this.label, this.negotiateWith = 'the organisation'});

  void _showDetail(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Salary range'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                  fontSize: AppTypography.title, fontWeight: FontWeight.bold, color: AppColors.success),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'This is a range, you can negotiate directly with $negotiateWith.',
              key: const Key('salary-negotiate-note'),
            ),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const Key('org-salary-range-tap'),
      borderRadius: BorderRadius.circular(AppSpacing.sm),
      onTap: () => _showDetail(context),
      child: Container(
        key: const Key('org-salary-range'),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          color: AppColors.success.withValues(alpha: 0.08),
          border: Border.all(color: AppColors.success),
          borderRadius: BorderRadius.circular(AppSpacing.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.payments_outlined, size: 18, color: AppColors.success),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.success),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "the hospital" / "the clinic" / "the rehab" / "the agency" — who a caregiver negotiates a posted
/// salary range with; "the organisation" when the type is unknown.
String negotiationPartner(OrganisationRequirementModel requirement) {
  final type = requirement.organisationType;
  final name = type == null ? null : OrganisationType.displayNames[type];
  return name == null ? 'the organisation' : 'the ${name.toLowerCase()}';
}

class RequirementFullDetailScreen extends StatelessWidget {
  final OrganisationRequirementModel requirement;

  const RequirementFullDetailScreen({super.key, required this.requirement});

  /// The plain "Type of Nurse/Caregiver Needed" text as filled on
  /// nursenow's own posting form — free text when 'others', else the
  /// enum's display name.
  String get _typeOfNurseText =>
      requirement.typeOfNurse == TypeOfNurse.others &&
              requirement.typeOfNurseOther != null
          ? requirement.typeOfNurseOther!
          : TypeOfNurse.displayNames[requirement.typeOfNurse] ??
              requirement.typeOfNurse;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(organisationJobDisplayId(requirement))),
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                requirement.organisationName ?? '',
                style: const TextStyle(
                    fontSize: AppTypography.subtitle,
                    fontWeight: FontWeight.bold),
              ),
              if (requirement.organisationType != null ||
                  requirement.city != null)
                Text(
                  [
                    if (requirement.organisationType != null)
                      OrganisationType
                              .displayNames[requirement.organisationType] ??
                          requirement.organisationType!,
                    if (requirement.city != null)
                      City.displayNames[requirement.city] ?? requirement.city!,
                    if (requirement.area != null &&
                        requirement.area!.isNotEmpty)
                      requirement.area!,
                  ].join(' · '),
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              if (salaryRangeLabel(requirement) != null) ...[
                const SizedBox(height: AppSpacing.sm),
                SalaryRangeLine(label: salaryRangeLabel(requirement)!, negotiateWith: negotiationPartner(requirement)),
              ],
              const SizedBox(height: AppSpacing.md),
              const Divider(height: 1),
              const SizedBox(height: AppSpacing.sm),
              const SectionLabel('About Nurse/Caregiver Requirement'),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                children: [
                  Tag(_typeOfNurseText),
                  Tag(requirement.accommodationProvided
                      ? 'Accommodation provided'
                      : 'No accommodation'),
                  Tag(requirement.foodProvided ? 'Food provided' : 'No food'),
                  Tag('Vacancies: ${requirement.numberOfVacancies}'),
                  if (requirement.experienceRequired != null)
                    Tag(ExperienceRequired
                            .displayNames[requirement.experienceRequired] ??
                        requirement.experienceRequired!),
                  if (requirement.employmentType != null)
                    Tag(EmploymentType
                            .displayNames[requirement.employmentType] ??
                        requirement.employmentType!),
                  // Always shown, even when there's no preference — never a
                  // blank gap, same convention as the job/requirement's
                  // other preference fields elsewhere in the app.
                  Tag(
                    'Preferred Gender: ${requirement.preferredGender != null ? (Gender.displayNames[requirement.preferredGender] ?? requirement.preferredGender!) : 'No Preference'}',
                    highlighted: true,
                  ),
                ],
              ),
              if (requirement.specialSkills != null &&
                  requirement.specialSkills!.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                const SectionLabel('Special Skills Required'),
                const SizedBox(height: AppSpacing.xs),
                Text(requirement.specialSkills!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The caregiver's own full action history on a job/requirement — every
/// transition with who did it and exactly when, newest first: applied,
/// re-applied, accepted, and now closed (a caregiver-initiated completion
/// of an accepted engagement) or declined. Shared between the Jobs list
/// (still-undecided/declined applications) and MyJobs (accepted/closed
/// ones) so the same timeline renders identically wherever a caregiver's
/// own application shows up — "you" always means an action taken here in
/// NurseJobs; "employer" covers whoever posted the job/requirement
/// deciding on it (admin, or the NurseNow patient/organisation themselves
/// — decidedByAdmin, despite the name, covers both, since there's no way
/// to tell those two apart from this flag alone).
class ApplicationTimeline extends StatefulWidget {
  final MyApplicationModel application;

  /// Who enters the salary and start date: "the family" for a patient's job, "the organisation" for
  /// an organisation's requirement.
  final String agreedBy;

  const ApplicationTimeline(this.application, {super.key, this.agreedBy = 'the family'});

  @override
  State<ApplicationTimeline> createState() => _ApplicationTimelineState();
}

class _ApplicationTimelineState extends State<ApplicationTimeline> {
  static const _fontSize = 13.0;

  /// Collapsed by default: the log opens only when the caregiver asks for it.
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final application = widget.application;
    // title: what happened and when; detail: an optional second line (a reason, or the new salary
    // and start date); emphasis: the detail is the point of the entry (salary changes).
    final entries = <_LogEntry>[];
    if (application.appliedAt != null) {
      final at = DateTime.parse(application.appliedAt!).toLocal();
      entries.add(_LogEntry(at, 'Applied by you: ${formatDateTime(at)}'));
    }
    // Marks the moment a fresh apply overwrote a previously rejected/completed row — shown
    // alongside (not instead of) that prior event's own entry, since re-applying no longer clears it.
    if (application.reappliedAt != null) {
      final at = DateTime.parse(application.reappliedAt!).toLocal();
      entries.add(_LogEntry(at, 'Re-applied by you: ${formatDateTime(at)}'));
    }
    if (application.acceptedAt != null) {
      final at = DateTime.parse(application.acceptedAt!).toLocal();
      entries.add(_LogEntry(at, 'Accepted by employer: ${formatDateTime(at)}'));
    }
    // A caregiver-initiated close of an accepted job — the only path to 'completed', so always "by you".
    // Shown whenever completedAt is set, whatever the CURRENT status, as history.
    if (application.completedAt != null) {
      final at = DateTime.parse(application.completedAt!).toLocal();
      entries.add(_LogEntry(
        at,
        'Closed by you: ${formatDateTime(at)}',
        detail: application.closeReason == null
            ? null
            : 'Reason: ${CaregiverCloseReason.displayNames[application.closeReason] ?? application.closeReason}',
      ));
    }
    // Shown whenever rejectedAt is set, whatever the CURRENT status, so a declined-then-accepted-anyway
    // (or re-applied) candidate's rejection stays visible as history.
    if (application.rejectedAt != null) {
      final at = DateTime.parse(application.rejectedAt!).toLocal();
      final label = application.decidedByAdmin
          ? 'Declined by employer'
          : 'Declined by you';
      final reason = application.declineReason;
      entries.add(_LogEntry(
        at,
        '$label: ${formatDateTime(at)}',
        detail:
            (reason != null && reason.isNotEmpty) ? 'Reason: $reason' : null,
      ));
    }
    // Every time the family entered or changed the salary and start date, so an edit never overwrites
    // the story: the first entry is "entered", the rest are "changed". The new figures get their own
    // bold line so the change is the first thing read.
    for (var i = 0; i < application.agreementHistory.length; i++) {
      final change = application.agreementHistory[i];
      final at = DateTime.parse(change.at).toLocal();
      final verb = i == 0 ? 'entered' : 'changed';
      entries.add(_LogEntry(
        at,
        'Salary and start date $verb by ${widget.agreedBy}: ${formatDateTime(at)}',
        detail: change.summary,
        emphasis: true,
      ));
    }
    if (entries.isEmpty) return const SizedBox.shrink();

    // Newest first — the current status is the one worth seeing without having to look for it.
    entries.sort((a, b) => b.at.compareTo(a.at));

    // Every entry is shown in full (no inner scrolling box, which clipped and overlapped the two-line
    // entries), with a very thin line between two entries.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          key: const Key('timeline-toggle'),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _expanded ? 'Hide Activity Log' : 'Show Activity Log',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.bold,
                      fontSize: _fontSize,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
                Icon(_expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18, color: AppColors.primary),
              ],
            ),
          ),
        ),
        if (_expanded)
          Column(
            key: const Key('application-timeline'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < entries.length; i++) ...[
                if (i > 0)
                  Divider(
                    key: Key('timeline-separator-$i'),
                    height: 13,
                    thickness: 0.5,
                    color: AppColors.border.withValues(alpha: 0.7),
                  ),
                Text(
                  entries[i].title,
                  style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontStyle: FontStyle.italic,
                      fontSize: _fontSize),
                ),
                if (entries[i].detail != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      entries[i].detail!,
                      style: entries[i].emphasis
                          ? const TextStyle(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: _fontSize + 1)
                          : const TextStyle(
                              color: AppColors.textSecondary,
                              fontStyle: FontStyle.italic,
                              fontSize: _fontSize),
                    ),
                  ),
              ],
            ],
          ),
      ],
    );
  }
}

class _LogEntry {
  final DateTime at;
  final String title;
  final String? detail;
  final bool emphasis;

  const _LogEntry(this.at, this.title, {this.detail, this.emphasis = false});
}

/// Pulses continuously to draw the eye to the schedule, alongside the
/// salary, at the top of every job card — same treatment on the Jobs list
/// and MyJobs (JobDetailCard is shared between both), and reused for
/// organisation-requirement cards in jobs_screen.dart/my_assignment_screen.dart.
/// Takes an already-formatted [label] (e.g. "Start: 2026-09-01" for a job,
/// or the date-range/specific-days text from `organisationScheduleLabel`
/// for an org requirement) rather than a raw date, since the two callers'
/// text isn't the same shape.
class BlinkingStartDateBadge extends StatefulWidget {
  final String label;

  const BlinkingStartDateBadge({super.key, required this.label});

  @override
  State<BlinkingStartDateBadge> createState() => _BlinkingStartDateBadgeState();
}

class _BlinkingStartDateBadgeState extends State<BlinkingStartDateBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 700))
      ..repeat(reverse: true);
    _opacity = Tween<double>(begin: 0.35, end: 1.0).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Shows the same already-formatted label again, just in a dialog with
  // room to never truncate — same reasoning as SalaryBadge's own popup.
  // Reusing widget.label (not a raw DateTime) means this works unchanged
  // for both this widget's callers, job cards and organisation-requirement
  // cards, which hand it differently-shaped text.
  void _showDetail(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Preferred Start Date'),
        content: Text(
          widget.label,
          style: const TextStyle(
              fontSize: AppTypography.title,
              fontWeight: FontWeight.bold,
              color: AppColors.error),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'))
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.sm),
        onTap: () => _showDetail(context),
        child: Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            color: AppColors.error.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(AppSpacing.sm),
            border: Border.all(color: AppColors.error, width: 1.5),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  widget.label,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppTypography.title - 2,
                    fontWeight: FontWeight.bold,
                    color: AppColors.error,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
