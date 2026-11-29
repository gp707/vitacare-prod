import 'package:nursenow_app/patient_hospital/features/individual/widgets/accepted_card_colors.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import 'package:vitacare_ui/vitacare_ui.dart';

/// Shown once a caregiver has been accepted onto a job (MyJobs tab) — lets
/// them reach out to whoever posted it, by phone call or WhatsApp. Only
/// ever rendered when GET /caregiver/jobs/assigned returns a job_poster —
/// this contact info isn't shared before an actual accepted engagement.
class JobPosterContactCard extends StatelessWidget {
  final JobPosterModel poster;

  /// Once the caregiver closes the job themselves, the phone number (and
  /// Call/WhatsApp actions) disappear — there's no ongoing engagement left
  /// to contact them about — but the poster's name stays, so the historical
  /// record still shows who the job was for.
  final bool showPhone;

  /// Injectable for widget tests — defaults to the real url_launcher call.
  final Future<bool> Function(Uri uri)? launcher;

  /// The caregiver's own feedback about whoever posted the job ("Write feedback about the family"),
  /// shown inside this box. Null when there is none to show (organisations, or work not started).
  final Widget? feedback;

  const JobPosterContactCard({super.key, required this.poster, this.showPhone = true, this.launcher, this.feedback});

  Future<void> _open(BuildContext context, Uri uri, String failureMessage) async {
    bool launched;
    try {
      launched = launcher != null
          ? await launcher!(uri)
          : await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched && context.mounted) {
      showVitaErrorBanner(context, failureMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final digits = poster.phone.replaceAll(RegExp(r'[^0-9]'), '');
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.06),
        // Red while there's an ongoing engagement to contact them about,
        // grey once the caregiver has closed the job (showPhone is false).
        border: Border.all(color: showPhone ? AppColors.error : AppColors.textSecondary, width: 2.5),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Posted by',
            style: TextStyle(
                fontSize: AppTypography.small,
                fontWeight: FontWeight.bold,
                color: showPhone ? AppColors.success : AppColors.textSecondary),
          ),
          const SizedBox(height: 2),
          Text(poster.fullName,
              style: TextStyle(
                  fontSize: AppTypography.subtitle,
                  fontWeight: FontWeight.bold,
                  color: showPhone ? AppColors.success : AppColors.textSecondary)),
          if (showPhone) ...[
            Text(poster.phone, style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.bold)),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _open(
                      context,
                      Uri(scheme: 'tel', path: poster.phone),
                      'Could not open the dialer. Call ${poster.phone} directly.',
                    ),
                    icon: const Icon(Icons.call, size: 18),
                    label: const Text('Call'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _open(
                      context,
                      Uri.parse('https://wa.me/$digits'),
                      'Could not open WhatsApp. Message ${poster.phone} directly.',
                    ),
                    icon: Icon(Icons.chat, size: 18, color: kAcceptedGreen),
                    label: const Text('WhatsApp'),
                  ),
                ),
              ],
            ),
          ],
          if (feedback != null) ...[
            const SizedBox(height: AppSpacing.sm),
            feedback!,
          ],
        ],
      ),
    );
  }
}
