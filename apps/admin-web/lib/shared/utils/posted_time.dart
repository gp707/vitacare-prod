const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "19 Dec 2026, 4:25 PM" in the admin's own time zone, from a server timestamp (ISO 8601, UTC).
/// Used for "Posted" on every job and organisation requirement. Returns the raw text if it can't be parsed.
String formatPostedDateTime(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final d = parsed.toLocal();
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = d.minute.toString().padLeft(2, '0');
  return '${d.day} ${_months[d.month - 1]} ${d.year}, $hour:$minute ${d.hour < 12 ? 'AM' : 'PM'}';
}
