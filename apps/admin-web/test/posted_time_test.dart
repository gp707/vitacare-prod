import 'package:flutter_test/flutter_test.dart';
import 'package:admin_web/shared/utils/posted_time.dart';

void main() {
  test('shows the posted date and time in 12-hour form', () {
    expect(formatPostedDateTime('2026-12-19T16:25:00'), '19 Dec 2026, 4:25 PM');
    expect(formatPostedDateTime('2026-01-05T00:07:00'), '5 Jan 2026, 12:07 AM');
    expect(formatPostedDateTime('2026-03-09T12:00:00'), '9 Mar 2026, 12:00 PM');
  });

  test('returns the text unchanged when it is not a timestamp', () {
    expect(formatPostedDateTime('not a date'), 'not a date');
  });
}
