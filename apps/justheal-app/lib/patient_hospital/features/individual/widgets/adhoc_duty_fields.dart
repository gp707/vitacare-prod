import 'package:flutter/material.dart';
import 'package:vitacare_shared/vitacare_shared.dart';
import 'package:vitacare_ui/vitacare_ui.dart';

/// Shown under "Hours Care Needed" once **AdHoc** is picked: how many hours (1, 2, 4 or 8) and the time of
/// day the visit starts. [time] is "HH:MM" (24-hour), the same text the API takes as `adhoc_time`.
class AdhocDutyFields extends StatelessWidget {
  final int? hours;
  final String? time;
  final ValueChanged<int> onHoursChanged;
  final ValueChanged<String> onTimeChanged;
  final bool showErrors;

  const AdhocDutyFields({
    super.key,
    required this.hours,
    required this.time,
    required this.onHoursChanged,
    required this.onTimeChanged,
    this.showErrors = false,
  });

  /// Both pieces are needed for an ad-hoc visit.
  static bool isComplete(int? hours, String? time) => hours != null && time != null;

  static TimeOfDay? _parse(String? hhmm) {
    if (hhmm == null || hhmm.length < 5) return null;
    final h = int.tryParse(hhmm.substring(0, 2));
    final m = int.tryParse(hhmm.substring(3, 5));
    return h == null || m == null ? null : TimeOfDay(hour: h, minute: m);
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showTimePicker(context: context, initialTime: _parse(time) ?? const TimeOfDay(hour: 9, minute: 0));
    if (picked == null) return;
    onTimeChanged('${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
  }

  @override
  Widget build(BuildContext context) {
    final hoursMissing = showErrors && hours == null;
    final timeMissing = showErrors && time == null;
    return Container(
      key: const Key('adhoc-fields'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(AppSpacing.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How many hours? (Mandatory)',
              style: TextStyle(fontWeight: FontWeight.w600, color: hoursMissing ? AppColors.error : null)),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final h in DutyType.adhocHours)
                ChoiceChip(
                  key: Key('adhoc-hours-$h'),
                  label: Text('$h ${h == 1 ? 'Hr' : 'Hrs'}'),
                  selected: hours == h,
                  onSelected: (_) => onHoursChanged(h),
                ),
            ],
          ),
          if (hoursMissing)
            const Text('Please choose how many hours', style: TextStyle(color: AppColors.error, fontSize: AppTypography.small)),
          const SizedBox(height: AppSpacing.md),
          Text('Time of the day (Mandatory)',
              style: TextStyle(fontWeight: FontWeight.w600, color: timeMissing ? AppColors.error : null)),
          const SizedBox(height: AppSpacing.xs),
          OutlinedButton.icon(
            key: const Key('adhoc-time-button'),
            onPressed: () => _pickTime(context),
            icon: const Icon(Icons.schedule),
            label: Text(formatClockTime(time) ?? 'Choose the time the visit starts'),
          ),
          if (timeMissing)
            const Text('Please choose a time of the day', style: TextStyle(color: AppColors.error, fontSize: AppTypography.small)),
        ],
      ),
    );
  }
}
