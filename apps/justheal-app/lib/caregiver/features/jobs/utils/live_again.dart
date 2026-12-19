import 'package:vitacare_shared/vitacare_shared.dart';

/// Whether a posting she dealt with before has come back, so it belongs on Find Jobs again instead of
/// under Past. Only ever asked about a rejected / closed-duty application on a posting that is live
/// right now. "Again" is the point: a job she declined (or was rejected from) that has simply stayed
/// live is NOT back — it returns only when it went live again after her last action:
///  - it was reposted (patient unhid it, admin approved/reposted it): `postedAt` is later than her
///    last action on it; or
///  - she had been accepted and the engagement ended (she closed duty, or the family un-accepted
///    her): the job was reopened at that moment.
bool isLiveAgain({required String postedAt, required MyApplicationModel application}) {
  if (application.status == JobApplicationStatus.completed) return true;
  if (application.status == JobApplicationStatus.rejected && application.acceptedAt != null) return true;
  final posted = DateTime.tryParse(postedAt);
  if (posted == null) return false;
  DateTime? latest;
  for (final raw in [application.appliedAt, application.reappliedAt, application.rejectedAt, application.completedAt]) {
    final t = raw == null ? null : DateTime.tryParse(raw);
    if (t != null && (latest == null || t.isAfter(latest))) latest = t;
  }
  return latest == null || posted.isAfter(latest);
}
