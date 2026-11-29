import 'package:nursenow_app/patient_hospital/features/individual/widgets/accepted_card_colors.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import 'package:vitacare_ui/vitacare_ui.dart';
import '../../../app/text_zoom_button.dart';
import '../../../app/whatsapp_help_button.dart';
import '../../../core/network/api_exception.dart';
import 'package:nursenow_app/analytics/analytics.dart';

/// Read-only "who applied" view for an individual/organisation reviewing a
/// caregiver applicant — the full profile, same data CaregiverService
/// .getApplicantProfile returns server-side, including email and
/// Aadhaar/qualification/other-document links.
class CaregiverProfileViewScreen extends StatefulWidget {
  final Future<CaregiverProfileModel> Function() fetchProfile;

  /// Opens the phone's dialer / WhatsApp. Injectable for widget tests —
  /// defaults to the real url_launcher call.
  final Future<bool> Function(Uri uri)? launcher;

  /// Extra section shown under Call/WhatsApp — the patient flow puts its own feedback about this
  /// caregiver here. Organisations pass nothing.
  final WidgetBuilder? feedbackBuilder;

  const CaregiverProfileViewScreen({super.key, required this.fetchProfile, this.launcher, this.feedbackBuilder});

  @override
  State<CaregiverProfileViewScreen> createState() => _CaregiverProfileViewScreenState();
}

class _CaregiverProfileViewScreenState extends State<CaregiverProfileViewScreen> {
  CaregiverProfileModel? _profile;
  String? _errorMessage;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      final profile = await widget.fetchProfile();
      if (mounted) setState(() => _profile = profile);
    } on ApiException catch (e) {
      if (mounted) setState(() => _errorMessage = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(Uri uri, String failureMessage) async {
    bool launched;
    try {
      launched = widget.launcher != null
          ? await widget.launcher!(uri)
          : await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched && mounted) showVitaErrorBanner(context, failureMessage);
  }

  void _call(CaregiverProfileModel profile) {
    Analytics.tapHere('call_caregiver');
    _open(Uri(scheme: 'tel', path: profile.phone), 'Could not open the dialer. Call ${profile.phone} directly.');
  }

  void _whatsApp(CaregiverProfileModel profile) {
    Analytics.tapHere('whatsapp_caregiver');
    final digits = profile.phone.replaceAll(RegExp(r'[^0-9]'), '');
    _open(Uri.parse('https://wa.me/$digits'), 'Could not open WhatsApp. Message ${profile.phone} directly.');
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    return Scaffold(
      appBar: VitaAppBar(
        title: profile?.fullName ?? 'Caregiver Profile',
        actions: const [TextZoomButton(), WhatsAppHelpButton()],
      ),
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _loading
            ? const Center(child: VitaLoadingIndicator())
            : _errorMessage != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Text(_errorMessage!, style: const TextStyle(color: AppColors.error)),
                    ),
                  )
                : profile == null
                    ? const SizedBox.shrink()
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          children: [
                            // Her overall rating as stars in an arc over her picture (none until she is rated).
                            VitaRatingArcAvatar(
                              avatar: _Avatar(url: profile.selfiePhotoUrl),
                              avatarRadius: 48,
                              // Always drawn here: empty stars until she has been rated.
                              rating: profile.overallRating ?? 0,
                              starSize: 24,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              profile.overallRating != null
                                  ? 'Overall rating: ${profile.overallRating!.toStringAsFixed(1)} / 5'
                                  : 'Not rated yet',
                              key: const Key('overall-rating-text'),
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: profile.overallRating != null ? Colors.amber.shade800 : AppColors.textSecondary),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              profile.fullName,
                              style: const TextStyle(fontSize: AppTypography.heading, fontWeight: FontWeight.bold),
                              textAlign: TextAlign.center,
                            ),
                            if (caregiverDisplayId(profile.caregiverNumber) != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                caregiverDisplayId(profile.caregiverNumber)!,
                                style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.md),
                            // Reach the caregiver straight from their profile.
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: () => _call(profile),
                                    icon: const Icon(Icons.call, size: 18),
                                    label: const Text('Call'),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _whatsApp(profile),
                                    icon: Icon(Icons.chat, size: 18, color: kAcceptedGreen),
                                    label: const Text('WhatsApp'),
                                  ),
                                ),
                              ],
                            ),
                            if (widget.feedbackBuilder != null) ...[
                              const SizedBox(height: AppSpacing.md),
                              widget.feedbackBuilder!(context),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            _InfoCard(profile: profile),
                            const SizedBox(height: AppSpacing.md),
                            _DocumentsCard(profile: profile),
                            if (profile.preferredCities.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.md),
                              _PreferencesCard(profile: profile),
                            ],
                          ],
                        ),
                      ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String? url;

  const _Avatar({required this.url});

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: 48,
      backgroundColor: AppColors.primaryLight,
      backgroundImage: url != null ? NetworkImage(url!) : null,
      child: url == null ? const Icon(Icons.person, size: 48, color: AppColors.primary) : null,
    );
  }
}

class _InfoCard extends StatelessWidget {
  final CaregiverProfileModel profile;

  const _InfoCard({required this.profile});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.06),
        border: Border.all(color: AppColors.error, width: 2.5),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InfoRow(Icons.phone, 'Phone', profile.phone),
          if (profile.email != null) _InfoRow(Icons.email, 'Email', profile.email!),
          _InfoRow(Icons.cake, 'Age', '${profile.age} yrs'),
          _InfoRow(Icons.wc, 'Gender', capitalize(profile.gender)),
          if (profile.highestQualification != null)
            _InfoRow(
              Icons.school,
              'Qualification',
              Qualification.displayNames[profile.highestQualification!] ?? profile.highestQualification!,
            ),
          if (profile.religion != null)
            _InfoRow(Icons.diversity_3, 'Religion', Religion.displayNames[profile.religion!] ?? profile.religion!),
          if (profile.languages.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            const Row(
              children: [
                Icon(Icons.language, size: 14, color: AppColors.primaryDark),
                SizedBox(width: 4),
                Text('Languages', style: TextStyle(color: AppColors.textSecondary, fontSize: AppTypography.small)),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final language in profile.languages)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(AppSpacing.sm),
                    ),
                    child: Text(Language.displayNames[language] ?? language, style: const TextStyle(fontSize: AppTypography.small)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoRow(this.icon, this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.only(right: AppSpacing.xs),
            decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(7)),
            child: Icon(icon, size: 13, color: AppColors.primaryDark),
          ),
          SizedBox(
            width: 92,
            child: Text(label,
                style: const TextStyle(
                    color: AppColors.success, fontWeight: FontWeight.bold, fontSize: AppTypography.small)),
          ),
          Expanded(
              child: Text(value,
                  style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.bold))),
        ],
      ),
    );
  }
}

class _DocumentsCard extends StatelessWidget {
  final CaregiverProfileModel profile;

  const _DocumentsCard({required this.profile});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.06),
        border: Border.all(color: AppColors.error, width: 2.5),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Documents',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTypography.body, color: AppColors.success)),
          const SizedBox(height: AppSpacing.xs),
          _DocumentLink(Icons.credit_card, 'Aadhaar Card', profile.aadhaarDocumentUrl),
          _DocumentLink(Icons.description, 'Qualification Document', profile.qualificationDocumentUrl),
          for (var i = 0; i < profile.otherDocumentUrls.length; i++)
            _DocumentLink(Icons.attach_file, 'Other Document ${i + 1}', profile.otherDocumentUrls[i]),
        ],
      ),
    );
  }
}

class _DocumentLink extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? url;

  const _DocumentLink(this.icon, this.label, this.url);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.only(right: AppSpacing.xs),
            decoration: BoxDecoration(
              color: url != null ? AppColors.success.withValues(alpha: 0.15) : AppColors.primaryLight,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(icon, size: 13, color: url != null ? AppColors.success : AppColors.primaryDark),
          ),
          SizedBox(
            width: 142,
            child: Text(label,
                style: const TextStyle(
                    color: AppColors.success, fontWeight: FontWeight.bold, fontSize: AppTypography.small)),
          ),
          Expanded(
            child: url == null
                ? const Text('Not uploaded', style: TextStyle(color: AppColors.textSecondary))
                : TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                    onPressed: () => launchUrl(Uri.parse(url!), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('View'),
                  ),
          ),
        ],
      ),
    );
  }
}

class _PreferencesCard extends StatelessWidget {
  final CaregiverProfileModel profile;

  const _PreferencesCard({required this.profile});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.06),
        border: Border.all(color: AppColors.error, width: 2.5),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Preferred Cities',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTypography.body, color: AppColors.success)),
          const SizedBox(height: AppSpacing.xs),
          Text(profile.preferredCities.map((c) => City.displayNames[c] ?? c).join(', '),
              style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

String capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
